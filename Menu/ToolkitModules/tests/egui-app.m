/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Stands in for a program with a control server: one X window, no toolkit, and
   the requests the egui module makes.  Its file name decides which program it
   is: "wordcraft" and "gridcraft" list ribbon commands, "photocraft" menus, "soundcraft" and "solvecraft"
   ask for no token, any other name is a program the preload has to leave alone.  "gridcraft" writes its
   token to a file of its own, as GridCraft does. */

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <xcb/xcb.h>

static xcb_connection_t *gX;
static BOOL gRulers;
static xcb_window_t gWindow;

static void set_property(xcb_window_t window, const char *name, xcb_atom_t type, uint32_t value)
{
  xcb_intern_atom_reply_t *atom
      = xcb_intern_atom_reply(gX, xcb_intern_atom(gX, 0, (uint16_t)strlen(name), name), NULL);
  xcb_change_property(gX, XCB_PROP_MODE_REPLACE, window, atom->atom, type, 32, 1, &value);
  free(atom);
}

/* There is no window manager in the test, so the lists it keeps are set here. */
static void open_window(void)
{
  xcb_screen_t *screen = xcb_setup_roots_iterator(xcb_get_setup(gX)).data;
  xcb_window_t window = gWindow = xcb_generate_id(gX);
  uint32_t events = XCB_EVENT_MASK_KEY_PRESS;
  xcb_create_window(gX, XCB_COPY_FROM_PARENT, window, screen->root, 0, 0, 200, 100, 0,
                    XCB_WINDOW_CLASS_INPUT_OUTPUT, screen->root_visual, XCB_CW_EVENT_MASK, &events);
  set_property(window, "_NET_WM_PID", XCB_ATOM_CARDINAL, (uint32_t)getpid());
  set_property(screen->root, "_NET_CLIENT_LIST", XCB_ATOM_WINDOW, window);
  set_property(screen->root, "_NET_ACTIVE_WINDOW", XCB_ATOM_WINDOW, window);
  xcb_map_window(gX, window);
  xcb_flush(gX);
}

/* What a window manager would hide at the top of the window. */
static uint32_t hidden_top(void)
{
  static const char name[] = "_GERSHWIN_CROP_TOP";
  xcb_intern_atom_reply_t *atom
      = xcb_intern_atom_reply(gX, xcb_intern_atom(gX, 0, sizeof name - 1, name), NULL);
  xcb_get_property_reply_t *reply = xcb_get_property_reply(
      gX, xcb_get_property(gX, 0, gWindow, atom->atom, XCB_ATOM_CARDINAL, 0, 1), NULL);
  uint32_t value = xcb_get_property_value_length(reply) == 4 ? *(uint32_t *)xcb_get_property_value(reply) : 0;
  free(reply);
  free(atom);
  return value;
}

static void print_keys(void)
{
  xcb_generic_event_t *event;
  while ((event = xcb_poll_for_event(gX)) != NULL)
    {
      if ((event->response_type & 0x7f) == XCB_KEY_PRESS)
        {
          xcb_key_press_event_t *key = (xcb_key_press_event_t *)event;
          xcb_get_keyboard_mapping_reply_t *map = xcb_get_keyboard_mapping_reply(
              gX, xcb_get_keyboard_mapping(gX, key->detail, 1), NULL);
          printf("KEY %x STATE %d\n", xcb_get_keyboard_mapping_keysyms(map)[0], key->state);
          free(map);
        }
      free(event);
    }
}

/* Read at the time of asking, as Rust programs do: Foundation keeps a copy from
   before the preload has run. */
static NSString *Variable(NSString *name)
{
  const char *value = getenv([name UTF8String]);
  return value ? [NSString stringWithUTF8String:value] : nil;
}

static NSArray *Menus(void)
{
  NSNull *none = [NSNull null];
  return @[
    @{ @"id" : @"file.open", @"label" : @"Open…", @"path" : @[ @"File" ], @"shortcut" : @"Cmd+O",
       @"enabled" : @YES, @"checked" : none },
    @{ @"id" : @"", @"label" : @"---", @"path" : @[ @"File" ] },
    @{ @"id" : @"file.save", @"label" : @"Save", @"path" : @[ @"File" ], @"shortcut" : @"Cmd+S",
       @"enabled" : @NO, @"checked" : none },
    @{ @"id" : @"view.rulers", @"label" : @"Rulers", @"path" : @[ @"View", @"Show" ],
       @"shortcut" : none, @"enabled" : @YES, @"checked" : @(gRulers) },
  ];
}

static NSArray *GridCommands(void)
{
  NSNull *none = [NSNull null];
  return @[
    @{ @"id" : @"view.gridlines", @"label" : @"Gridlines", @"menu" : @[ @"View", @"Show" ],
       @"shortcut" : none, @"params" : @"{on?}", @"enabled" : @YES },
    @{ @"id" : @"view.zoom", @"label" : @"Zoom", @"menu" : @[ @"View", @"Zoom" ],
       @"shortcut" : none, @"params" : @"{percent: 10..400}", @"enabled" : @YES },
  ];
}

static NSArray *SoundMenus(void)
{
  return @[ @{ @"command" : @"session.open", @"path" : @"File > Open > Session..." },
            @{ @"command" : @"window.transport", @"path" : @"Window > Transport" } ];
}

static NSArray *SoundCommands(void)
{
  return @[ @{ @"id" : @"session.open", @"shortcut" : @"Cmd+O", @"enabled" : @YES },
            @{ @"id" : @"window.transport", @"shortcut" : [NSNull null], @"enabled" : @YES } ];
}

static NSArray *SolveCommands(void)
{
  return @[ @{ @"id" : @"edit.undo", @"label" : @"Undo", @"tab" : @"", @"panel" : @"", @"params" : @"",
               @"shortcut" : @"Ctrl+Z", @"enabled" : @YES } ];
}

static NSArray *Commands(void)
{
  return @[
    @{ @"id" : @"format.bold", @"label" : @"Bold", @"location" : @"Home \u203a Font",
       @"shortcut" : @"Mod+B", @"params" : @"{\"value\"?: bool}", @"enabled" : @YES },
    @{ @"id" : @"format.clear", @"label" : @"Clear Formatting", @"location" : @"Home \u203a Font",
       @"shortcut" : @"", @"params" : @"{}", @"enabled" : @YES },
  ];
}

static NSDictionary *Answer(NSDictionary *request, NSString *token, BOOL *authenticated)
{
  NSString *method = [request objectForKey:@"method"];
  NSDictionary *params = [request objectForKey:@"params"];
  NSString *program = [[NSProcessInfo processInfo] processName];
  BOOL sound = [program isEqualToString:@"soundcraft"], solve = [program isEqualToString:@"solvecraft"];
  id result = @{};

  if (sound || solve)
    {
      if ([method isEqualToString:@"auth"] || [request objectForKey:@"token"] != nil)
        {
          printf("AUTH ASKED\n");
          return @{ @"id" : [request objectForKey:@"id"], @"ok" : @NO, @"error" : @"unknown method `auth`" };
        }
      *authenticated = YES;
    }
  if ([method isEqualToString:@"auth"])
    {
      *authenticated = [[params objectForKey:@"token"] isEqualToString:token];
      printf("AUTH %d\n", *authenticated);
    }
  if (!*authenticated)
    {
      return @{ @"id" : [request objectForKey:@"id"], @"ok" : @NO, @"error" : @"unauthorized" };
    }
  if ([method isEqualToString:@"ui.menu.list"])
    {
      result = sound ? SoundMenus() : Menus();
    }
  else if ([method isEqualToString:@"engine.commands"])
    {
      result = sound ? SoundCommands() : solve ? SolveCommands()
          : [program isEqualToString:@"gridcraft"] ? GridCommands() : Commands();
    }
  else if ([method isEqualToString:@"ui.inspect"])
    {
      result = sound ? @{ @"ui" : @{ @"show_transport" : @(gRulers) } }
                     : @{ @"window" : @{ @"pixelsPerPoint" : @1.5 } };
    }
  else if ([[params objectForKey:@"command"] isEqual:@"format.state"])
    {
      result = @{ @"bold" : @YES };
    }
  else if ([@[ @"view.state", @"cell.get" ] containsObject:[params objectForKey:@"command"] ?: @""])
    {
      return @{ @"id" : [request objectForKey:@"id"], @"ok" : @NO, @"error" : @"no document" };
    }
  else if (![method isEqualToString:@"auth"])
    {
      printf("RUN %s %s\n", [method UTF8String],
             [([params objectForKey:@"id"] ?: [params objectForKey:@"command"] ?: [params objectForKey:@"name"]
                 ?: [params objectForKey:@"path"] ?: [[params objectForKey:@"open"] description]) UTF8String]);
      gRulers = !gRulers;
    }
  return @{ @"id" : [request objectForKey:@"id"], @"ok" : @YES, @"result" : result };
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      NSString *program = [[[NSString stringWithUTF8String:argv[0]]
          stringByResolvingSymlinksInPath] lastPathComponent];
      NSString *prefix = [[program uppercaseString] stringByAppendingString:@"_CONTROL_"];
      NSString *port = Variable([prefix stringByAppendingString:@"PORT"]);
      NSString *path = Variable([prefix stringByAppendingString:@"TOKEN_FILE"]);
      NSString *token;
      NSMutableData *input = [NSMutableData data];
      struct sockaddr_in address = { 0 };
      struct stat info;
      BOOL authenticated = NO;
      time_t end = time(NULL) + (argc > 1 ? atoi(argv[1]) : 8);
      int listener, client = -1;

      setvbuf(stdout, NULL, _IOLBF, 0);
      if (port == nil)
        {
          printf("NO SERVER\n");
          return 0;
        }
      /* PhotoCraft starts by executing itself again, with this environment. */
      if (getenv("EGUI_APP_AGAIN") == NULL)
        {
          setenv("EGUI_APP_AGAIN", "1", 1);
          printf("FIRST TOKEN %s\n", [path UTF8String]);
          execv(argv[0], argv);
          return 1;
        }
      if ([program isEqualToString:@"gridcraft"])
        {
          printf("GIVEN TOKEN FILE %s\n", path ? "YES" : "NO");
          const char *login = getenv("XDG_RUNTIME_DIR");
          path = [NSString stringWithFormat:@"%s/gridcraft/control-%@.token",
              login != NULL ? login : getenv("XDG_CACHE_HOME"), port];
          umask(077);
          [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
              withIntermediateDirectories:YES attributes:nil error:NULL];
          [[@"" stringByPaddingToLength:64 withString:@"0123456789abcdef" startingAtIndex:0]
              writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        }
      if (path == nil)
        {
          printf("NO TOKEN FILE\n");
          token = nil;
        }
      else
        {
          stat([path UTF8String], &info);
          printf("TOKEN MODE %o\n", (unsigned)(info.st_mode & 0777));
          token = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        }
      printf("CHILD VARIABLES\n");
      if (system("env | grep _CONTROL_") == 0)
        {
          printf("CHILD INHERITS\n");
        }

      address.sin_family = AF_INET;
      address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
      address.sin_port = htons((unsigned short)[port intValue]);
      listener = socket(AF_INET, SOCK_STREAM, 0);
      if (bind(listener, (struct sockaddr *)&address, sizeof address) != 0 || listen(listener, 4) != 0)
        {
          perror("listen");
          return 1;
        }
      gX = xcb_connect(NULL, NULL);
      open_window();

      BOOL told = NO;
      while (time(NULL) < end)
        {
          struct pollfd fds[2] = { { client >= 0 ? client : listener, POLLIN, 0 },
                                   { xcb_get_file_descriptor(gX), POLLIN, 0 } };
          poll(fds, 2, 200);
          print_keys();
          if (!told && hidden_top() > 0)
            {
              told = YES;
              printf("HIDDEN TOP %u\n", hidden_top());
            }
          if ((fds[0].revents & POLLIN) && client < 0)
            {
              client = accept(listener, NULL, NULL);
            }
          else if (fds[0].revents & (POLLIN | POLLHUP))
            {
              char chunk[4096];
              ssize_t got = read(client, chunk, sizeof chunk);
              if (got <= 0)
                {
                  close(client);
                  client = -1;
                  continue;
                }
              [input appendBytes:chunk length:(NSUInteger)got];
              if (chunk[got - 1] == '\n')
                {
                  NSDictionary *request = [NSJSONSerialization JSONObjectWithData:input options:0 error:NULL];
                  NSMutableData *line = [[NSJSONSerialization
                      dataWithJSONObject:Answer(request, token, &authenticated) options:0 error:NULL] mutableCopy];
                  [line appendBytes:"\n" length:1];
                  [input setLength:0];
                  if (write(client, [line bytes], [line length]) != (ssize_t)[line length])
                    {
                      return 1;
                    }
                }
            }
        }
      printf("HIDDEN AT THE END %u\n", hidden_top());
      printf("TOKEN FILE %s\n", path != nil && access([path UTF8String], F_OK) == 0 ? "LEFT" : "GONE");
    }
  return 0;
}
