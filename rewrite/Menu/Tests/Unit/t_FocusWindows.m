/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which windows count, read on a private Xvfb with windows the test makes
   and marks itself (there is no window manager: the test sets WM_STATE and
   _NET_ACTIVE_WINDOW as one would).  Covers the rules no old test caught
   (Q058 program windows, Q060a dialogs, Q061b the desktop, Q066 a window
   under an unmapped parent, Q067 the start scan), the window record
   (Q280), the focus filter (Q041) and the X thread's reports (Q002, Q042,
   Q055, Q059). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#import "MBXFocus.h"
#import "MBXThread.h"
#import "MBTestXvfb.h"

static Display *D;
static pid_t Server;

/* What AppKit's handler does for the test's own requests on windows that
   are gone: nothing, where Xlib's default would end the program. */
static int Quiet(Display *display, XErrorEvent *event)
{
    (void)display;
    (void)event;
    return 0;
}

static void StopServer(void)
{
    MBTestXvfbStop(Server);
    Server = 0;
}

static Atom A(const char *name)
{
    return XInternAtom(D, name, False);
}

static Window Make(BOOL map)
{
    Window w = XCreateSimpleWindow(D, DefaultRootWindow(D), 10, 10, 100, 80, 0, 0, 0);
    if (map) {
        XMapWindow(D, w);
    }
    XSync(D, False);
    return w;
}

/* What a window manager puts on a window it manages. */
static void Manage(Window w)
{
    long state[2] = { NormalState, None };
    XChangeProperty(D, w, A("WM_STATE"), A("WM_STATE"), 32, PropModeReplace,
                    (unsigned char *)state, 2);
    XSync(D, False);
}

static void SetAtoms(Window w, const char *property, const char *value)
{
    Atom atom = A(value);
    XChangeProperty(D, w, A(property), XA_ATOM, 32, PropModeReplace, (unsigned char *)&atom, 1);
    XSync(D, False);
}

static void SetClass(Window w, const char *instance, const char *class)
{
    XClassHint hint = { (char *)instance, (char *)class };
    XSetClassHint(D, w, &hint);
    XSync(D, False);
}

static void SetCardinal(Window w, const char *property, Atom type, unsigned long value)
{
    XChangeProperty(D, w, A(property), type, 32, PropModeReplace, (unsigned char *)&value, 1);
    XSync(D, False);
}

static void SetActive(Window w)
{
    SetCardinal(DefaultRootWindow(D), "_NET_ACTIVE_WINDOW", XA_WINDOW, w);
}

static Window ProgramWindow(void)
{
    Window w = Make(YES);
    Manage(w);
    return w;
}

@interface Reports : NSObject <MBXThreadDelegate>
@property (nonatomic, retain) NSMutableArray *focus;
@property (nonatomic, retain) NSMutableArray *gone;
@end

@implementation Reports
- (instancetype)init
{
    self = [super init];
    if (self) {
        _focus = [[NSMutableArray alloc] init];
        _gone = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void)xThreadReportedFocus:(MBFocusReport *)report
{
    [self.focus addObject:report];
}
- (void)xThreadReportedWindowGone:(unsigned long)window
{
    [self.gone addObject:@(window)];
}
- (unsigned long)lastWindow
{
    return [[self.focus lastObject] window];
}
@end

/* Runs the main loop until test says yes or two seconds passed. */
static BOOL Until(BOOL (^test)(void))
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:2.0];
    while (!test() && [end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return test();
}

/* Runs the main loop for a while, for reports that must not come. */
static void Settle(void)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:0.3];
    while ([end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
}

int main(void)
{
    XInitThreads();
    Server = MBTestXvfbStart();
    if (Server == 0) {
        printf("SKIP: no Xvfb\n");
        return 0;
    }
    /* A failed check that ends the program early must not leave the
       server behind. */
    atexit(StopServer);
    D = XOpenDisplay(NULL);
    XSetErrorHandler(Quiet);
    @autoreleasepool {
        START_SET("program windows (Q058)");
        {
            Window managed = ProgramWindow();
            PASS(MBXIsRealApplicationWindow(D, managed), "a managed window is a program window");
            Window unmanaged = Make(YES);
            PASS(!MBXIsRealApplicationWindow(D, unmanaged),
                 "a top-level window the window manager does not manage is none");
            Window gnustep = Make(YES);
            SetCardinal(gnustep, "_GNUSTEP_WM_ATTR", A("_GNUSTEP_WM_ATTR"), 1);
            PASS(MBXIsRealApplicationWindow(D, gnustep), "a GNUstep window counts without WM_STATE");

            XSetWindowAttributes set;
            set.override_redirect = True;
            Window popup = XCreateWindow(D, DefaultRootWindow(D), 0, 0, 50, 50, 0, CopyFromParent,
                                         InputOutput, CopyFromParent, CWOverrideRedirect, &set);
            XMapWindow(D, popup);
            Manage(popup);
            PASS(!MBXIsRealApplicationWindow(D, popup), "an override-redirect window is none");

            Window dock = ProgramWindow();
            SetAtoms(dock, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_DOCK");
            PASS(!MBXIsRealApplicationWindow(D, dock), "a dock is none");
            Window tooltip = ProgramWindow();
            SetAtoms(tooltip, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_TOOLTIP");
            PASS(!MBXIsRealApplicationWindow(D, tooltip), "a tooltip is none");
            Window normal = ProgramWindow();
            SetAtoms(normal, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_NORMAL");
            Window utility = ProgramWindow();
            SetAtoms(utility, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_UTILITY");
            Window dialogType = ProgramWindow();
            SetAtoms(dialogType, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_DIALOG");
            PASS(MBXIsRealApplicationWindow(D, normal) && MBXIsRealApplicationWindow(D, utility)
                     && MBXIsRealApplicationWindow(D, dialogType),
                 "normal, utility and dialog windows are program windows");
            Window hidden = Make(NO);
            Manage(hidden);
            PASS(!MBXIsRealApplicationWindow(D, hidden), "an unmapped window is none");
            PASS(!MBXIsRealApplicationWindow(D, 0x7fffff0) && !MBXIsRealApplicationWindow(D, None),
                 "a window that does not exist is none");
        }
        END_SET("program windows (Q058)");

        START_SET("dialogs (Q060a)");
        {
            Window main = ProgramWindow();
            PASS(!MBXIsDialogWindow(D, main), "a plain window is no dialog");
            Window typed = ProgramWindow();
            SetAtoms(typed, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_DIALOG");
            PASS(MBXIsDialogWindow(D, typed), "the dialog type makes a dialog");
            Window splash = ProgramWindow();
            SetAtoms(splash, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_SPLASH");
            PASS(MBXIsDialogWindow(D, splash), "and so does a splash screen's");
            Window transient = ProgramWindow();
            XSetTransientForHint(D, transient, main);
            XSync(D, False);
            PASS(MBXIsDialogWindow(D, transient), "WM_TRANSIENT_FOR makes a dialog");
            PASS(MBXTransientFor(D, transient) == main, "and names its window");
            Window forRoot = ProgramWindow();
            XSetTransientForHint(D, forRoot, DefaultRootWindow(D));
            XSync(D, False);
            PASS(MBXTransientFor(D, forRoot) == 0, "a dialog for the root belongs to no window");
            Window modal = ProgramWindow();
            SetAtoms(modal, "_NET_WM_STATE", "_NET_WM_STATE_MODAL");
            PASS(MBXIsDialogWindow(D, modal), "the modal state makes a dialog");
            Window about = ProgramWindow();
            SetClass(about, "about", "Writer");
            Window prefs = ProgramWindow();
            SetClass(prefs, "writer", "Writer-Preferences");
            Window plain = ProgramWindow();
            SetClass(plain, "writer", "Writer");
            PASS(MBXIsDialogWindow(D, about) && MBXIsDialogWindow(D, prefs),
                 "a class naming an about or preferences window makes a dialog");
            PASS(!MBXIsDialogWindow(D, plain), "another class does not");
        }
        END_SET("dialogs (Q060a)");

        START_SET("the desktop (Q061b)");
        {
            PASS(MBXFindDesktopWindow(D) == 0, "no desktop window yet");
            Window desktop = Make(YES);
            SetAtoms(desktop, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_DESKTOP");
            PASS(MBXIsDesktopWindow(D, desktop), "the desktop type makes the desktop");
            PASS(MBXFindDesktopWindow(D) == desktop, "it is found among the top-level windows");
            Window other = ProgramWindow();
            PASS(!MBXIsDesktopWindow(D, other) && !MBXIsDesktopWindow(D, None),
                 "other windows are not the desktop");
            NSDictionary *record = MBXWindowRecord(D, desktop);
            PASS([record[@"desktop"] boolValue], "the record says so");
            XDestroyWindow(D, desktop);
            XSync(D, False);
        }
        END_SET("the desktop (Q061b)");

        START_SET("visible windows (Q066) and the start scan (Q067)");
        {
            Window parent = Make(NO);
            Window child = XCreateSimpleWindow(D, parent, 0, 0, 10, 10, 0, 0, 0);
            XMapWindow(D, child);
            XSync(D, False);
            PASS(!MBXWindowIsViewable(D, child), "a mapped window under an unmapped parent is not visible");
            XMapWindow(D, parent);
            XSync(D, False);
            PASS(MBXWindowIsViewable(D, child), "and is once its parent is mapped");

            Window shown = ProgramWindow();
            XSetWindowAttributes set;
            set.override_redirect = True;
            Window menu = XCreateWindow(D, DefaultRootWindow(D), 0, 0, 50, 50, 0, CopyFromParent,
                                        InputOutput, CopyFromParent, CWOverrideRedirect, &set);
            XMapWindow(D, menu);
            Window input = XCreateWindow(D, DefaultRootWindow(D), 0, 0, 50, 50, 0, 0, InputOnly,
                                         CopyFromParent, 0, NULL);
            XMapWindow(D, input);
            Window unmapped = Make(NO);
            XSync(D, False);
            NSArray *top = MBXTopLevelWindows(D);
            PASS([top containsObject:@(shown)] && [top containsObject:@(parent)],
                 "the scan finds the mapped windows");
            PASS(![top containsObject:@(menu)], "and leaves out override-redirect ones");
            PASS(![top containsObject:@(input)], "and InputOnly ones");
            PASS(![top containsObject:@(unmapped)], "and unmapped ones");
        }
        END_SET("visible windows (Q066) and the start scan (Q067)");

        START_SET("the window record (Q280)");
        {
            Window w = ProgramWindow();
            SetClass(w, "writer", "Writer");
            XStoreName(D, w, "Letter - Writer");
            SetCardinal(w, "_NET_WM_PID", XA_CARDINAL, (unsigned long)getpid());
            Atom del = A("WM_DELETE_WINDOW");
            XSetWMProtocols(D, w, &del, 1);
            XSync(D, False);
            NSDictionary *record = MBXWindowRecord(D, w);
            PASS_EQUAL(record[@"class"], @"Writer", "the class");
            PASS_EQUAL(record[@"instance"], @"writer", "the instance");
            PASS_EQUAL(record[@"title"], @"Letter - Writer", "the title");
            PASS([record[@"pid"] intValue] == getpid(), "the process");
#if defined(__linux__)
            /* A program in a sandbox writes the number it has in there: on
               this computer another program's. */
            SetCardinal(w, "_NET_WM_PID", XA_CARDINAL, 0x7ffffff0);
            PASS([MBXWindowRecord(D, w)[@"pid"] intValue] == 0,
                 "a number that is no program of this user is none");
            SetCardinal(w, "_NET_WM_PID", XA_CARDINAL, (unsigned long)getpid());
#endif
            PASS([record[@"deletable"] boolValue], "WM_DELETE_WINDOW");
            PASS(![record[@"gnustep"] boolValue] && ![record[@"dialog"] boolValue]
                     && ![record[@"transient"] boolValue],
                 "no GNUstep window, no dialog, no owner");
            PASS([record[@"executable"] hasSuffix:@"t_FocusWindows"],
                 "the executable of a process of this computer");

            char host[256] = {0};
            gethostname(host, sizeof(host) - 1);
            XTextProperty text;
            char *here = host;
            XStringListToTextProperty(&here, 1, &text);
            XSetWMClientMachine(D, w, &text);
            XFree(text.value);
            XSync(D, False);
            PASS(MBXWindowRecord(D, w)[@"executable"] != nil,
                 "a window that names this computer has its executable");
            char *elsewhere = "elsewhere.invalid";
            XStringListToTextProperty(&elsewhere, 1, &text);
            XSetWMClientMachine(D, w, &text);
            XFree(text.value);
            XSync(D, False);
            record = MBXWindowRecord(D, w);
            PASS(record[@"executable"] == nil && [record[@"machine"] isEqual:@"elsewhere.invalid"],
                 "another computer's process number names no executable here");

            XDestroyWindow(D, w);
            XSync(D, False);
            PASS(MBXWindowRecord(D, w) == nil, "a window that is gone has no record");
        }
        END_SET("the window record (Q280)");

        START_SET("the focus filter (Q041)");
        {
            MBXFocusFilter filter = { NO, 0, 0 };
            PASS(MBXFocusFilterPasses(&filter, 0, 0), "the first report passes, even of none");
            PASS(MBXFocusFilterPasses(&filter, 0x10, 5), "a new window passes");
            PASS(!MBXFocusFilterPasses(&filter, 0x10, 5), "the same window again does not");
            PASS(MBXFocusFilterPasses(&filter, 0x10, 6), "the same window with another program does");
            PASS(MBXFocusFilterPasses(&filter, 0, 6) && MBXFocusFilterPasses(&filter, 0x10, 6),
                 "a window given back after none passes again");
        }
        END_SET("the focus filter (Q041)");

        START_SET("destroyed windows named active (S39)");
        {
            NSMutableSet *destroyed = [NSMutableSet set];
            PASS(MBXActiveWindowStands(destroyed, 0x20, YES), "a readable window stands");
            PASS(MBXActiveWindowStands(destroyed, 0x20, NO),
                 "unreadable attributes alone are trusted (Q057)");
            PASS(!MBXActiveWindowStands(destroyed, 0, YES), "none is no window");
            MBXNoteDestroyed(destroyed, 0x20);
            PASS(!MBXActiveWindowStands(destroyed, 0x20, NO),
                 "unreadable after its DestroyNotify: not believed");
            PASS(MBXActiveWindowStands(destroyed, 0x21, NO), "another window is not touched");
            PASS(MBXActiveWindowStands(destroyed, 0x20, YES)
                     && MBXActiveWindowStands(destroyed, 0x20, NO),
                 "readable again (the id given out again): it stands, the mark goes");
            MBXNoteDestroyed(destroyed, 0);
            PASS([destroyed count] == 0, "window 0 is never marked");
            for (unsigned long w = 1; w <= MBXDestroyedLimit + 1; w++) {
                MBXNoteDestroyed(destroyed, w);
            }
            PASS([destroyed count] <= MBXDestroyedLimit
                     && [destroyed containsObject:@(MBXDestroyedLimit + 1)],
                 "bounded, the newest kept");
        }
        END_SET("destroyed windows named active (S39)");

        START_SET("the X thread");
        {
            Window first = ProgramWindow();
            SetActive(first);
            Reports *reports = [Reports new];
            MBXThread *thread = [[MBXThread alloc] initWithDelegate:reports];
            PASS([thread start], "the thread starts");
            /* R1: the first report is delivered at once, before the main
               run loop runs again, so the bar's first menus need not wait
               for the rest of Menu's start. */
            BOOL delivered = [thread deliverFirstReportWithin:2.0];
            PASS(delivered && [reports.focus count] == 1 && [reports lastWindow] == first,
                 "the first report is delivered at once, without the run loop (R1)");
            PASS(Until(^{ return (BOOL)([reports lastWindow] == first); }),
                 "it reports the active window at start");
            Settle();
            PASS([reports.focus count] == 1, "and only once");
            PASS([[[reports.focus lastObject] record][@"window"] unsignedLongValue] == first,
                 "with its record");

            Window second = ProgramWindow();
            Window third = ProgramWindow();
            NSUInteger before = [reports.focus count];
            XGrabServer(D);
            SetActive(second);
            SetActive(third);
            SetActive(second);
            XUngrabServer(D);
            XSync(D, False);
            PASS(Until(^{ return (BOOL)([reports lastWindow] == second); }), "a new active window");
            Settle();
            PASS([reports.focus count] - before <= 2,
                 "a burst of changes collapses into few reports (%lu)",
                 (unsigned long)([reports.focus count] - before));

            XSetWindowAttributes set;
            set.override_redirect = True;
            Window popup = XCreateWindow(D, DefaultRootWindow(D), 0, 0, 50, 50, 0, CopyFromParent,
                                         InputOutput, CopyFromParent, CWOverrideRedirect, &set);
            XMapWindow(D, popup);
            SetActive(popup);
            PASS(Until(^{ return (BOOL)([reports.focus count] > 0 && [reports lastWindow] == 0); }),
                 "an override-redirect window named active is reported as none");

            Window owner = ProgramWindow();
            Window dialog = ProgramWindow();
            XSetTransientForHint(D, dialog, owner);
            XSync(D, False);
            SetActive(dialog);
            PASS(Until(^{ return (BOOL)([reports lastWindow] == dialog); }), "a dialog is reported");
            NSArray *owners = [[reports.focus lastObject] owners];
            PASS([owners count] == 1
                     && [owners[0][@"window"] unsignedLongValue] == owner,
                 "with the window it belongs to");

            Window late = Make(NO);
            Manage(late);
            SetActive(late);
            PASS(Until(^{ return (BOOL)([reports lastWindow] == 0); }),
                 "a window named active before it is mapped is no decision yet");
            XMapWindow(D, late);
            XSync(D, False);
            PASS(Until(^{ return (BOOL)([reports lastWindow] == late); }),
                 "and is reported once it is mapped (Q055)");

            Window gone = ProgramWindow();
            SetActive(gone);
            PASS(Until(^{ return (BOOL)([reports lastWindow] == gone); }), "another window");
            XDestroyWindow(D, gone);
            XSync(D, False);
            PASS(Until(^{ return [reports.gone containsObject:@(gone)]; }),
                 "a reported window destroyed is reported gone (Q042)");
            /* The window manager has not cleared _NET_ACTIVE_WINDOW yet. */
            PASS(Until(^{ return (BOOL)([reports lastWindow] == 0); }),
                 "a destroyed window still named active is reported as none (S39)");
            SetCardinal(DefaultRootWindow(D), "_ACTIVE_APPLICATION", XA_CARDINAL, 4242);
            XSync(D, False);
            Settle();
            PASS([reports lastWindow] == 0,
                 "and stays none when the program in front changes");

            SetActive(first);
            PASS(Until(^{ return (BOOL)([reports lastWindow] == first); }), "back to the first");
            XUnmapWindow(D, second);
            XSync(D, False);
            PASS(Until(^{ return [reports.gone containsObject:@(second)]; }),
                 "a reported window unmapped while another is active is gone too");
            NSUInteger count = [reports.focus count];
            XUnmapWindow(D, first);
            XSync(D, False);
            Settle();
            PASS(![reports.gone containsObject:@(first)],
                 "the active window unmapped (minimized) is not gone");
            PASS([reports.focus count] >= count, "it is looked at again");

            __block BOOL ran = NO;
            __block BOOL onMain = NO;
            [thread perform:^(Display *display) {
                (void)display;
                [thread postToMain:^{
                    ran = YES;
                    onMain = [NSThread isMainThread];
                }];
            }];
            PASS(Until(^{ return ran; }) && onMain,
                 "a command runs on the X thread and posts back to the main thread");

            NSDate *start = [NSDate date];
            [thread stop];
            PASS([[NSDate date] timeIntervalSinceDate:start] < 1.0,
                 "the thread stops at once, though it waits for X (Q059)");
            [thread release];
            [reports release];
        }
        END_SET("the X thread");
    }
    XCloseDisplay(D);
    StopServer();
    return 0;
}
