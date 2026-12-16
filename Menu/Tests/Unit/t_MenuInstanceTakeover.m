/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Which process a starting Menu may terminate, and that a Menu whose
   selection another one takes is told so.  The second part needs an X
   display and says so when there is none. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../MenuInstanceTakeover.h"
#include <X11/Xlib.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

/* A copy that took the display over: exits 7 when told it lost the
   selection, 3 when not told within 5 s, 4 without the display. */
static pid_t StartOwner(void)
{
  pid_t pid = fork();
  if (pid == 0)
    {
      if (!MenuTakeOverDisplay())
        {
          _exit(4);
        }
      MenuWatchDisplayTakeover(^{ _exit(7); });
      sleep(5);
      _exit(3);
    }
  return pid;
}

static Window OwnerOf(Display *dpy, Atom selection, double seconds)
{
  Window owner = None;
  for (int i = 0; i < (int)(seconds * 100) && owner == None; i++)
    {
      owner = XGetSelectionOwner(dpy, selection);
      if (owner == None)
        {
          usleep(10000);
        }
    }
  return owner;
}

static NSString *const ownExe = @"/System/Library/CoreServices/Applications/Menu.app/Menu";

int main(void)
{
  XInitThreads();
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* Two Menus of the same user: pid 100 serves another display, pid 300 owned
     the selection on our own display. */
  NSDictionary *processes = @{ @100: ownExe, @300: ownExe, @400: @"/usr/bin/xterm" };
  NSString *(^exe)(pid_t) = ^NSString *(pid_t pid) { return processes[@(pid)]; };

  PASS(MenuPreviousInstanceToTerminate(300, 200, ownExe, exe) == 300,
       "the Menu that owned the selection on our display is terminated");
  PASS(MenuPreviousInstanceToTerminate(0, 200, ownExe, exe) == 0,
       "no selection owner on our display: the Menu on another display is left alone");
  PASS(MenuPreviousInstanceToTerminate(200, 200, ownExe, exe) == 0,
       "we never terminate ourselves");
  PASS(MenuPreviousInstanceToTerminate(400, 200, ownExe, exe) == 0,
       "a process running another program is never signalled");
  PASS(MenuPreviousInstanceToTerminate(500, 200, ownExe, exe) == 0,
       "a process that is gone or unreadable is not signalled");
  PASS(MenuPreviousInstanceToTerminate(300, 200, nil, exe) == 0,
       "without our own executable nothing can be matched");

  NSString *mine = MenuExecutablePathForProcess(getpid());
  PASS(mine != nil && [mine hasSuffix: @"t_MenuInstanceTakeover"],
       "the executable of a live process is found");

  /* Updating Menu replaces its binary; the running copy's link then reads
     "... (deleted)" and must still count as the same program. */
  PASS([MenuExecutablePathFromLink(@"/System/Menu.app/Menu (deleted)")
        isEqualToString:@"/System/Menu.app/Menu"],
       "a replaced binary still names its program");
  PASS([MenuExecutablePathFromLink(@"/System/Menu.app/Menu")
        isEqualToString:@"/System/Menu.app/Menu"],
       "a current binary is named as it is");
  PASS(MenuExecutablePathFromLink(nil) == nil, "no link, no program");

  /* Menu and MenuNext are the same program for the takeover, wherever
     each is installed or built. */
  NSString *next = @"/System/Library/CoreServices/Applications/MenuNext.app/MenuNext";
  NSString *built = @"/home/user/src/gershwin-components/Menu/Menu.app/Menu";
  NSDictionary *family = @{ @300: next, @301: built, @302: @"/usr/bin/Menu",
                            @303: @"/opt/Menu.app/MenuNext" };
  NSString *(^familyExe)(pid_t) = ^NSString *(pid_t pid) { return family[@(pid)]; };
  PASS(MenuPreviousInstanceToTerminate(300, 200, ownExe, familyExe) == 300,
       "a MenuNext serving our display is terminated by Menu");
  PASS(MenuPreviousInstanceToTerminate(300, 200, built, familyExe) == 300,
       "and by a Menu built elsewhere");
  PASS(MenuPreviousInstanceToTerminate(301, 200, next, familyExe) == 301,
       "a Menu in another folder is terminated by MenuNext");
  PASS(MenuPreviousInstanceToTerminate(302, 200, ownExe, familyExe) == 0,
       "a program merely called Menu outside a Menu.app is not");
  PASS(MenuPreviousInstanceToTerminate(303, 200, ownExe, familyExe) == 0,
       "nor one whose bundle does not match its name");
  PASS(MenuIsSameProgram(@"/usr/bin/xterm", @"/usr/bin/xterm"), "a program is itself");
  PASS(!MenuIsSameProgram(@"/usr/bin/xterm", nil), "nothing is no program");

  Display *dpy = getenv("DISPLAY") ? XOpenDisplay(NULL) : NULL;
  if (dpy == NULL)
    {
      printf("No X display: the selection checks are skipped.\n");
      [arp release];
      return 0;
    }
  START_SET("another Menu takes the selection")
    char name[32];
    snprintf(name, sizeof(name), "_MENU_S%d", DefaultScreen(dpy));
    Atom selection = XInternAtom(dpy, name, False);
    Window mine = XCreateSimpleWindow(dpy, DefaultRootWindow(dpy), 0, 0, 1, 1, 0, 0, 0);

    pid_t owner = StartOwner();
    PASS(OwnerOf(dpy, selection, 3.0) != None, "the Menu owns the selection");
    usleep(200000);
    XSetSelectionOwner(dpy, selection, mine, CurrentTime);
    XSync(dpy, False);
    int status = 0;
    waitpid(owner, &status, 0);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 7,
         "the Menu that loses the selection is told so");

    /* Taken before the watch starts: the news waits on the connection. */
    XSetSelectionOwner(dpy, selection, None, CurrentTime);
    XSync(dpy, False);
    pid_t late = fork();
    if (late == 0)
      {
        if (!MenuTakeOverDisplay())
          {
            _exit(4);
          }
        sleep(1);
        MenuWatchDisplayTakeover(^{ _exit(7); });
        sleep(5);
        _exit(3);
      }
    PASS(OwnerOf(dpy, selection, 3.0) != None && XGetSelectionOwner(dpy, selection) != mine,
         "a second Menu owns the selection");
    XSetSelectionOwner(dpy, selection, mine, CurrentTime);
    XSync(dpy, False);
    waitpid(late, &status, 0);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 7,
         "a selection taken before the watch started is noticed too");
    XSetSelectionOwner(dpy, selection, None, CurrentTime);
    XDestroyWindow(dpy, mine);
    XCloseDisplay(dpy);
  END_SET("another Menu takes the selection")

  [arp release];
  return 0;
}
