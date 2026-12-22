/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menus of an egui program that has a control server: newline-delimited
 * JSON on the loopback interface.  egui has no main loop to run code on and no
 * menu objects to ask, so the poller gets a loop of its own here and learns
 * everything about the menus from the server.
 *
 * xcb and not Xlib: an error on a window that just closed goes to the
 * connection that caused it, never to the error handler of the program. */

#import "menu.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
#include <xcb/xcb.h>

#define TICK_MS 500
#define REPLY_TIMEOUT_S 3
#define MAX_WINDOWS 256

#pragma mark Loop

typedef struct Task
{
  int (*fn)(void *);
  void *data;
  struct Task *next;
} Task;

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gWake = PTHREAD_COND_INITIALIZER;
static Task *gFirst, **gLast = &gFirst;
static int (*gTick)(void *);

static unsigned idle_add(int (*fn)(void *), void *data)
{
  Task *task = calloc(1, sizeof *task);
  if (task == NULL)
    {
      return 0;
    }
  task->fn = fn;
  task->data = data;
  pthread_mutex_lock(&gLock);
  *gLast = task;
  gLast = &task->next;
  pthread_cond_signal(&gWake);
  pthread_mutex_unlock(&gLock);
  return 1;
}

static unsigned timeout_add(unsigned ms, int (*fn)(void *), void *data)
{
  (void)ms;
  (void)data;
  gTick = fn;
  return 1;
}

static void run_loop(void)
{
  struct timespec due;
  clock_gettime(CLOCK_REALTIME, &due);
  for (;;)
    {
      Task *task = NULL;
      int timed_out = 0;
      pthread_mutex_lock(&gLock);
      while (gFirst == NULL && !timed_out)
        {
          timed_out = pthread_cond_timedwait(&gWake, &gLock, &due) != 0;
        }
      if (gFirst != NULL)
        {
          task = gFirst;
          gFirst = task->next;
          if (gFirst == NULL)
            {
              gLast = &gFirst;
            }
        }
      pthread_mutex_unlock(&gLock);
      @autoreleasepool
        {
          if (task != NULL)
            {
              task->fn(task->data);
              free(task);
            }
          else
            {
              gTick(NULL);
              clock_gettime(CLOCK_REALTIME, &due);
              due.tv_nsec += TICK_MS * 1000000L;
              if (due.tv_nsec >= 1000000000L)
                {
                  due.tv_nsec -= 1000000000L;
                  due.tv_sec++;
                }
            }
        }
    }
}

#pragma mark Control server

static int gPort;
static NSString *gListMethod, *gRunMethod;
static const char *gToken;
static void (*gAuthenticated)(void);
static int gSocket = -1;
static long gRequest;
static NSMutableData *gInput;

static void hang_up(void)
{
  if (gSocket >= 0)
    {
      close(gSocket);
      gSocket = -1;
    }
}

static NSData *read_line(void)
{
  char chunk[65536];
  for (;;)
    {
      const char *bytes = [gInput bytes];
      const char *end = [gInput length] ? memchr(bytes, '\n', [gInput length]) : NULL;
      ssize_t got;
      if (end != NULL)
        {
          NSUInteger length = (NSUInteger)(end - bytes);
          NSData *line = [gInput subdataWithRange:NSMakeRange(0, length)];
          [gInput replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
          return line;
        }
      got = recv(gSocket, chunk, sizeof chunk, 0);
      if (got <= 0)
        {
          return nil;
        }
      [gInput appendBytes:chunk length:(NSUInteger)got];
    }
}

/* The reply, or nil when there is none in time; the connection is then given
   up, so that a late reply is never taken for the next one. */
static NSDictionary *call(NSString *method, NSDictionary *params)
{
  NSDictionary *request = @{ @"id" : @(++gRequest), @"method" : method, @"params" : params,
                             @"token" : [NSString stringWithUTF8String:gToken] };
  NSMutableData *line = [[NSJSONSerialization dataWithJSONObject:request options:0 error:NULL] mutableCopy];
  const char *bytes;
  size_t left;
  NSData *answer;
  id reply;

  [line appendBytes:"\n" length:1];
  bytes = [line bytes];
  left = [line length];
  while (left > 0)
    {
      ssize_t sent = send(gSocket, bytes, left, MSG_NOSIGNAL);
      if (sent <= 0)
        {
          hang_up();
          return nil;
        }
      bytes += sent;
      left -= (size_t)sent;
    }
  answer = read_line();
  reply = answer ? [NSJSONSerialization JSONObjectWithData:answer options:0 error:NULL] : nil;
  if (![reply isKindOfClass:[NSDictionary class]])
    {
      fprintf(stderr, "egui-appmenu-do: no reply to %s\n", [method UTF8String]);
      hang_up();
      return nil;
    }
  return reply;
}

static BOOL succeeded(NSDictionary *reply)
{
  return [[reply objectForKey:@"ok"] isKindOfClass:[NSNumber class]] && [[reply objectForKey:@"ok"] boolValue];
}

static BOOL connected(void)
{
  struct sockaddr_in address = { 0 };
  struct timeval timeout = { REPLY_TIMEOUT_S, 0 };

  if (gSocket >= 0)
    {
      return YES;
    }
  gSocket = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (gSocket < 0)
    {
      return NO;
    }
  address.sin_family = AF_INET;
  address.sin_port = htons((unsigned short)gPort);
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  setsockopt(gSocket, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
  setsockopt(gSocket, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout);
  gInput = [NSMutableData data];
  if (connect(gSocket, (struct sockaddr *)&address, sizeof address) != 0
      || !succeeded(call(@"auth", @{ @"token" : [NSString stringWithUTF8String:gToken] })))
    {
      hang_up();
      return NO;
    }
  /* The program has read the token file by now. */
  gAuthenticated();
  return YES;
}

static void report(NSString *method, NSDictionary *params, NSDictionary *reply)
{
  if (reply != nil && !succeeded(reply))
    {
      fprintf(stderr, "egui-appmenu-do: %s %s: %s\n", [method UTF8String],
              [[params description] UTF8String], [[[reply objectForKey:@"error"] description] UTF8String]);
    }
}

#pragma mark Windows

static xcb_connection_t *gX;
static xcb_window_t gRoot;
static xcb_atom_t gClientList, gActiveWindow, gWindowPid;

static xcb_atom_t atom(const char *name)
{
  xcb_intern_atom_reply_t *reply
      = xcb_intern_atom_reply(gX, xcb_intern_atom(gX, 0, (uint16_t)strlen(name), name), NULL);
  xcb_atom_t value = reply ? reply->atom : XCB_ATOM_NONE;
  free(reply);
  return value;
}

/* Reads up to max 32 bit values and returns how many there are. */
static int property(xcb_window_t window, xcb_atom_t name, uint32_t *values, int max)
{
  xcb_get_property_reply_t *reply = xcb_get_property_reply(
      gX, xcb_get_property(gX, 0, window, name, XCB_GET_PROPERTY_TYPE_ANY, 0, (uint32_t)max), NULL);
  int count = 0;
  if (reply != NULL && reply->format == 32)
    {
      count = xcb_get_property_value_length(reply) / 4;
      memcpy(values, xcb_get_property_value(reply), (size_t)count * 4);
    }
  free(reply);
  return count;
}

static int is_ours(xcb_window_t window)
{
  uint32_t pid;
  return property(window, gWindowPid, &pid, 1) == 1 && pid == (uint32_t)getpid();
}

static xcb_window_t active_window(void)
{
  uint32_t window;
  return property(gRoot, gActiveWindow, &window, 1) == 1 && window != 0 && is_ours(window) ? window : 0;
}

static void enumerate(void (*found)(void *bar, void *window, unsigned long xid, void *ctx), void *ctx)
{
  uint32_t windows[MAX_WINDOWS];
  int count = property(gRoot, gClientList, windows, MAX_WINDOWS);
  for (int i = 0; i < count; i++)
    {
      if (is_ours(windows[i]))
        {
          void *window = (void *)(uintptr_t)windows[i];
          found(window, window, windows[i], ctx);
        }
    }
}

#pragma mark Keys

static xcb_keycode_t keycode(uint32_t keysym)
{
  const xcb_setup_t *setup = xcb_get_setup(gX);
  uint8_t count = (uint8_t)(setup->max_keycode - setup->min_keycode + 1);
  xcb_get_keyboard_mapping_reply_t *map
      = xcb_get_keyboard_mapping_reply(gX, xcb_get_keyboard_mapping(gX, setup->min_keycode, count), NULL);
  xcb_keycode_t code = 0;
  if (map != NULL)
    {
      const xcb_keysym_t *symbols = xcb_get_keyboard_mapping_keysyms(map);
      for (int i = 0; i < count && code == 0; i++)
        {
          if (symbols[i * map->keysyms_per_keycode] == keysym)
            {
              code = (xcb_keycode_t)(setup->min_keycode + i);
            }
        }
    }
  free(map);
  return code;
}

static void send_key(xcb_window_t window, int press, xcb_keycode_t code, uint16_t state)
{
  xcb_key_press_event_t event = { 0 };
  event.response_type = press ? XCB_KEY_PRESS : XCB_KEY_RELEASE;
  event.detail = code;
  event.root = gRoot;
  event.event = window;
  event.state = state;
  event.same_screen = 1;
  xcb_send_event(gX, 1, window, press ? XCB_EVENT_MASK_KEY_PRESS : XCB_EVENT_MASK_KEY_RELEASE,
                 (const char *)&event);
}

/* Sent to the window itself: that needs no keyboard focus and does not reach
   the shortcuts Menu.app grabbed, which would choose the same item again. */
static void press_shortcut(xcb_window_t window, unsigned keyval, unsigned mods)
{
  static const struct { unsigned gdk; uint32_t keysym; uint16_t mask; } modifiers[] = {
    { GAD_GDK_CONTROL_MASK, 0xffe3, XCB_MOD_MASK_CONTROL },
    { GAD_GDK_SHIFT_MASK, 0xffe1, XCB_MOD_MASK_SHIFT },
    { GAD_GDK_MOD1_MASK, 0xffe9, XCB_MOD_MASK_1 },
  };
  uint32_t keysym = keyval >= 'A' && keyval <= 'Z' ? keyval + 32 : keyval;
  xcb_keycode_t key = keycode(keysym);
  uint16_t state = 0;

  if (key == 0)
    {
      fprintf(stderr, "egui-appmenu-do: the keyboard has no key for keysym 0x%x\n", keysym);
      return;
    }
  for (int i = 0; i < 3; i++)
    {
      if (mods & modifiers[i].gdk)
        {
          send_key(window, 1, keycode(modifiers[i].keysym), state);
          state |= modifiers[i].mask;
        }
    }
  send_key(window, 1, key, state);
  send_key(window, 0, key, state);
  for (int i = 2; i >= 0; i--)
    {
      if (mods & modifiers[i].gdk)
        {
          send_key(window, 0, keycode(modifiers[i].keysym), state);
          state &= (uint16_t)~modifiers[i].mask;
        }
    }
  xcb_flush(gX);
}

#pragma mark Toolkit

static NSArray *gRows;
static xcb_window_t gTarget;

static GadNode *build(void *bar, void *window, int mode, int *dynamic)
{
  (void)bar;
  /* The list is all there is, so using the menu bar asks for it again. */
  *dynamic = 1;
  /* Every request makes the program draw; one in the background is left alone,
     as its menu is asked for again as soon as it is used. */
  if (gRows == nil || mode != GAD_BUILD_PROBE || active_window() != 0)
    {
      NSDictionary *reply = connected() ? call(gListMethod, @{}) : nil;
      if (succeeded(reply))
        {
          gRows = [reply objectForKey:@"result"];
        }
      /* A program busy with a long task does not answer in time.  Its menus
         stay what they were, they are not gone. */
      else if (reply != nil || gRows == nil)
        {
          report(gListMethod, @{}, reply);
          return NULL;
        }
    }
  if (mode == GAD_BUILD_PLAIN)
    {
      gTarget = (xcb_window_t)(uintptr_t)window;
    }
  return GadEguiTreeForRows(gRows);
}

/* The programs draw the bar themselves and have no setting to leave it out. */
static int is_shown(void *bar, void *window)
{
  (void)bar;
  (void)window;
  return 0;
}

static void set_shown(void *bar, void *window, int shown)
{
  (void)bar;
  (void)window;
  (void)shown;
}

static void activate(void *widget)
{
  NSDictionary *row = GadEguiRowForWidget(widget);
  NSDictionary *params;
  unsigned keyval, mods;

  switch (GadEguiRouteForRow(row))
    {
      case GadEguiPressKeys:
        GadEguiShortcut(row, &keyval, &mods);
        press_shortcut(gTarget, keyval, mods);
        break;
      case GadEguiOpenMenu:
        for (NSString *title in [row objectForKey:@"path"])
          {
            params = @{ @"label" : title };
            report(@"ui.click", params, call(@"ui.click", params));
          }
        break;
      case GadEguiRunCommand:
        params = GadEguiInvokeParams(row);
        if (params != nil)
          {
            report(gRunMethod, params, call(gRunMethod, params));
          }
        break;
    }
}

static const GadToolkit gToolkit = { enumerate, build, is_shown, set_shown, activate };

/* Runs on the thread the preload made for it and does not return. */
__attribute__((visibility("default")))
void gad_egui_start(int port, int ribbon, const char *token, void (*authenticated)(void))
{
  int screen;
  xcb_screen_iterator_t screens;

  gPort = port;
  gListMethod = ribbon ? @"engine.commands" : @"ui.menu.list";
  gRunMethod = ribbon ? @"engine.execute" : @"ui.menu.invoke";
  gToken = token;
  gAuthenticated = authenticated;
  gX = xcb_connect(NULL, &screen);
  if (xcb_connection_has_error(gX))
    {
      fprintf(stderr, "egui-appmenu-do: cannot connect to the X server\n");
      return;
    }
  screens = xcb_setup_roots_iterator(xcb_get_setup(gX));
  while (screen-- > 0)
    {
      xcb_screen_next(&screens);
    }
  gRoot = screens.data->root;
  gClientList = atom("_NET_CLIENT_LIST");
  gActiveWindow = atom("_NET_ACTIVE_WINDOW");
  gWindowPid = atom("_NET_WM_PID");
  gad_poller_start(&gToolkit, idle_add, timeout_add, TICK_MS);
  run_loop();
}
