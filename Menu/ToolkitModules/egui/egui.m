/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menus of an egui program that has a control server: newline-delimited
 * JSON on the loopback interface.  egui has no main loop to run code on and no
 * menu objects to ask, so the poller gets a loop of its own here and learns
 * everything about the menus from the server. */

#import "menu.h"
#include "xwindows.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>
#include <xcb/xcbext.h>

#define TICK_MS 500
/* How long the user has to pause for the program to be asked in between, and
   the time after which an unused program is asked again: it doubles from the
   first to the last value. */
#define PAUSE_MS 400
#define FIRST_LOOK_MS 2000
#define LAST_LOOK_MS 60000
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
static const GadEguiProgram *gProgram;
static const char *gToken;
static void (*gAuthenticated)(void);
static int gShowsStart;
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
  NSMutableDictionary *request = [@{ @"id" : @(++gRequest), @"method" : method, @"params" : params } mutableCopy];
  NSMutableData *line;
  const char *bytes;
  size_t left;
  NSData *answer;
  id reply;

  if (GadEguiNeedsToken(gProgram))
    {
      [request setObject:[NSString stringWithUTF8String:gToken] forKey:@"token"];
    }
  line = [[NSJSONSerialization dataWithJSONObject:request options:0 error:NULL] mutableCopy];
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
      || (GadEguiNeedsToken(gProgram) && !succeeded(call(@"auth", @{ @"token" : [NSString stringWithUTF8String:gToken] }))))
    {
      hang_up();
      return NO;
    }
  /* The program has read the token file by now. */
  gAuthenticated();
  return YES;
}

static NSDictionary *ask(NSDictionary *request)
{
  return call([request objectForKey:@"method"], [request objectForKey:@"params"]);
}

static void report(NSDictionary *request, NSDictionary *reply)
{
  if (reply != nil && !succeeded(reply))
    {
      fprintf(stderr, "egui-appmenu-do: %s %s: %s\n", [[request objectForKey:@"method"] UTF8String],
              [[[request objectForKey:@"params"] description] UTF8String], [[[reply objectForKey:@"error"] description] UTF8String]);
    }
}

/* Once, before the user can have done anything in the window. */
static void show_start(void)
{
  NSDictionary *request = gShowsStart ? GadEguiStartRequest(gProgram) : nil;
  if (request != nil && connected())
    {
      report(request, ask(request));
    }
  gShowsStart = 0;
}

#pragma mark Windows

static xcb_connection_t *gX;
static xcb_window_t gRoot;
/* The program's main window, the first it shows; its further ones hold a
   document and no menu bar. */
static xcb_window_t gMain;

/* Milliseconds since the user last pressed a key or moved the pointer, which
   the X server knows from its screen saver.  The one request is written out
   here, as its library is not on every system that has libxcb.  UINT32_MAX when
   the server does not know it. */
static uint32_t since_input(void)
{
  static xcb_extension_t extension = { "MIT-SCREEN-SAVER", 0 };
  struct { uint8_t major, minor; uint16_t length; uint32_t drawable; } request = { 0, 1, 2, gRoot };
  struct { uint8_t type, state; uint16_t sequence; uint32_t length, window, until, since; } *reply;
  xcb_protocol_request_t protocol = { 2, &extension, 1, 0 };
  struct iovec parts[4];
  uint32_t since = UINT32_MAX;

  /* A request of an extension the server lacks ends the connection. */
  if (!xcb_get_extension_data(gX, &extension)->present)
    {
      return since;
    }
  parts[2].iov_base = &request;
  parts[2].iov_len = sizeof request;
  parts[3].iov_base = NULL;
  parts[3].iov_len = 0;
  reply = xcb_wait_for_reply(gX, xcb_send_request(gX, XCB_REQUEST_CHECKED, parts + 2, &protocol), NULL);
  if (reply != NULL)
    {
      since = reply->since;
    }
  free(reply);
  return since;
}

static void enumerate(void (*found)(void *bar, void *window, unsigned long xid, void *ctx), void *ctx)
{
  xcb_window_t windows[MAX_WINDOWS];
  int count = gad_x_windows(windows, MAX_WINDOWS);
  if (gMain == 0 && count > 0)
    {
      gMain = windows[0];
    }
  for (int i = 0; i < count; i++)
    {
      void *window = (void *)(uintptr_t)windows[i];
      found(window, window, windows[i], ctx);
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
          /* The second one is the symbol with Shift, as in Ctrl+Shift+%. */
          if (symbols[i * map->keysyms_per_keycode] == keysym
              || (map->keysyms_per_keycode > 1 && symbols[i * map->keysyms_per_keycode + 1] == keysym))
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

static NSArray *gRows, *gStates;
static xcb_window_t gTarget;

static xcb_window_t gAskedFor; /* the window that was active then */
static int64_t gAskedAt;
static int64_t gNextLook = FIRST_LOOK_MS;

static int64_t now_ms(void)
{
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

/* Whether to ask although nobody uses the menu bar.  Every request makes the
   program draw its whole window, a third of a processor core at two a second
   without a graphics card.  Its menus change because the user did something,
   so it is asked when the user pauses, and ever more rarely for what it does
   by itself.  One in the background is left alone, as its menu is asked for
   again as soon as it is used. */
static BOOL worth_asking(void)
{
  xcb_window_t active = gad_x_active_window();
  int64_t age = now_ms() - gAskedAt;
  uint32_t idle;

  if (active == 0)
    {
      return NO;
    }
  if (active != gAskedFor)
    {
      gNextLook = FIRST_LOOK_MS;
      return YES;
    }
  idle = since_input();
  if (idle < age)
    {
      gNextLook = FIRST_LOOK_MS;
      return idle >= PAUSE_MS || age >= FIRST_LOOK_MS;
    }
  if (age < gNextLook)
    {
      return NO;
    }
  gNextLook = MIN(2 * gNextLook, LAST_LOOK_MS);
  return YES;
}

/* What the window manager is to hide at the top of it, and what it hides. */
static uint32_t gRedundant, gHidden;

/* The scale can change while the program runs, with its own settings. */
static void look_at_scale(void)
{
  NSDictionary *request = GadEguiScaleRequest(gProgram);
  NSDictionary *reply = request && connected() ? ask(request) : nil;
  if (succeeded(reply))
    {
      gRedundant = GadEguiRedundantTop(gProgram, [reply objectForKey:@"result"]);
    }
}

static void hide_top(uint32_t pixels)
{
  static const char name[] = "_GERSHWIN_CROP_TOP";
  xcb_intern_atom_reply_t *atom
      = xcb_intern_atom_reply(gX, xcb_intern_atom(gX, 0, sizeof name - 1, name), NULL);
  if (atom != NULL)
    {
      if (pixels > 0)
        {
          xcb_change_property(gX, XCB_PROP_MODE_REPLACE, gMain, atom->atom, XCB_ATOM_CARDINAL, 32, 1,
                              &pixels);
        }
      else
        {
          xcb_delete_property(gX, gMain, atom->atom);
        }
      xcb_flush(gX);
      gHidden = pixels;
    }
  free(atom);
}

/* A program without a document has no state to tell, which is no error. */
static NSArray *states(void)
{
  NSMutableArray *results = [NSMutableArray array];
  for (NSDictionary *request in GadEguiStateRequests(gProgram))
    {
      NSDictionary *reply = connected() ? ask(request) : nil;
      [results addObject:succeeded(reply) && [reply objectForKey:@"result"] ? [reply objectForKey:@"result"]
                                                                          : [NSNull null]];
    }
  return results;
}

static GadNode *build(void *bar, void *window, int mode, int *dynamic)
{
  (void)bar;
  /* The list is all there is, so using the menu bar asks for it again. */
  *dynamic = 1;
  if (gRows == nil || mode != GAD_BUILD_PROBE || worth_asking())
    {
      NSDictionary *request = GadEguiListRequest(gProgram);
      show_start();
      NSDictionary *reply = connected() ? ask(request) : nil;
      if (succeeded(reply))
        {
          gRows = [reply objectForKey:@"result"];
          gStates = states();
          look_at_scale();
          gAskedAt = now_ms();
          gAskedFor = gad_x_active_window();
        }
      /* A program busy with a long task does not answer in time.  Its menus
         stay what they were, they are not gone. */
      else if (reply != nil || gRows == nil)
        {
          report(request, reply);
          return NULL;
        }
    }
  if (mode == GAD_BUILD_PLAIN)
    {
      gTarget = (xcb_window_t)(uintptr_t)window;
    }
  return GadEguiTreeForRows(gProgram, gRows, gStates);
}

/* The programs draw the bar themselves and have no setting to leave it out, so
   the window manager hides the row it is in, where that loses nothing. */
static int is_shown(void *bar, void *window)
{
  (void)bar;
  return (xcb_window_t)(uintptr_t)window == gMain && gHidden != gRedundant;
}

static void set_shown(void *bar, void *window, int shown)
{
  (void)bar;
  if ((xcb_window_t)(uintptr_t)window == gMain)
    {
      hide_top(shown ? 0 : gRedundant);
    }
}

static void activate(void *widget)
{
  NSDictionary *row = GadEguiRowForWidget(widget);
  NSDictionary *request;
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
            request = @{ @"method" : @"ui.click", @"params" : @{ @"label" : title } };
            report(request, ask(request));
          }
        break;
      case GadEguiRunCommand:
        request = GadEguiRunRequest(gProgram, row);
        if (request != nil)
          {
            report(request, ask(request));
          }
        break;
    }
  /* The next look shows what the item changed. */
  gAskedFor = 0;
}

static const GadToolkit gToolkit = { enumerate, build, is_shown, set_shown, activate };

/* Runs on the thread the preload made for it and does not return. */
__attribute__((visibility("default")))
void gad_egui_start(int port, const char *program, const char *token, void (*authenticated)(void),
                    int shows_start)
{
  gPort = port;
  gProgram = GadEguiProgramNamed(program);
  if (gProgram == NULL)
    {
      fprintf(stderr, "egui-appmenu-do: %s is unknown\n", program);
      return;
    }
  gToken = token;
  gAuthenticated = authenticated;
  gShowsStart = shows_start;
  gX = gad_x_connect(&gRoot);
  if (gX == NULL)
    {
      return;
    }
  gad_poller_start(&gToolkit, idle_add, timeout_add, TICK_MS);
  run_loop();
}
