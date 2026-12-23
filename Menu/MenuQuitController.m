/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuQuitController.h"
#import "MenuProcessLiveness.h"
#import "MenuQuitPolicy.h"
#import "MenuDesktopEntryNames.h"
#import "MenuInstanceTakeover.h"
#include <unistd.h>
#import "MenuUtils.h"
#import "X11ShortcutManager.h"
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import <X11/Xatom.h>

@interface MenuQuitController ()
@property (nonatomic, readwrite) MenuQuitArming arming;
/* The window and program the added menu and its key are for: set in the
   states that quit through quitFrontApplication:, else 0 and nil. */
@property (nonatomic, assign) unsigned long windowId;
@property (nonatomic, copy) NSDictionary *armedFront;
/* The program's own Quit (and a separator) moved from its first menu into
   the application menu Menu added, put back when that menu goes. */
@property (nonatomic, copy) NSArray *takenQuit;
@end

/* A signature of files that change rarely (the application list, the
   desktop entry directories): their paths, sizes and modification dates. */
static NSString *FilesSignature(NSArray *paths)
{
    NSMutableString *signature = [NSMutableString string];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in paths) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
        [signature appendFormat:@"%@|%llu|%f\n", path, [attrs fileSize],
                                [[attrs fileModificationDate] timeIntervalSinceReferenceDate]];
    }
    return signature;
}

static NSString *AppListPath(void)
{
    NSArray *library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
    if ([library count] == 0) {
        return nil;
    }
    return [[[library objectAtIndex:0] stringByAppendingPathComponent:@"Services"]
             stringByAppendingPathComponent:@".GNUstepAppList"];
}

/* Installed bundles by the classes of their programs, as the Dock knows
   them (make_services' list, the bundles' GSX11WindowClass). */
static NSDictionary *BundleNamesByClass(void)
{
    static NSDictionary *names = nil;
    static NSString *signature = nil;
    NSString *listPath = AppListPath();
    NSString *now = FilesSignature(listPath ? @[ listPath ] : @[]);
    if (names != nil && [now isEqualToString:signature]) {
        return names;
    }
    NSData *data = listPath ? [NSData dataWithContentsOfFile:listPath] : nil;
    id list = data ? [NSDeserializer deserializePropertyListFromData:data mutableContainers:NO] : nil;
    NSMutableDictionary *hints = [NSMutableDictionary dictionary];
    if ([list isKindOfClass:[NSDictionary class]]) {
        for (id path in [list allValues]) {
            if (![path isKindOfClass:[NSString class]]) {
                continue;
            }
            /* Read directly: NSBundle would keep every bundle it opened. */
            for (NSString *plist in @[ @"Resources/Info-gnustep.plist", @"Resources/Info.plist",
                                       @"Contents/Info.plist" ]) {
                NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                                       [path stringByAppendingPathComponent:plist]];
                if (info != nil) {
                    NSArray *classes = MenuQuitClassHintsInInfo(info);
                    if ([classes count] > 0) {
                        [hints setObject:classes forKey:path];
                    }
                    break;
                }
            }
        }
    }
    names = MenuQuitBundleNamesByClass([list isKindOfClass:[NSDictionary class]] ? list : @{}, hints);
    signature = now;
    return names;
}

/* The desktop entries of the system's menus, the user's first. */
static NSArray *DesktopEntries(void)
{
    static NSArray *entries = nil;
    static NSString *signature = nil;
    NSArray *dirs = MenuDesktopEntryDirectories([[NSProcessInfo processInfo] environment], NSHomeDirectory());
    NSString *now = FilesSignature(dirs);
    if (entries != nil && [now isEqualToString:signature]) {
        return entries;
    }
    NSMutableArray *found = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in dirs) {
        NSDirectoryEnumerator *e = [fm enumeratorAtPath:dir];
        NSString *relative;
        while ((relative = [e nextObject]) != nil) {
            if (![[relative pathExtension] isEqualToString:@"desktop"]) {
                continue;
            }
            NSString *text = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:relative]
                                                       encoding:NSUTF8StringEncoding error:NULL];
            NSMutableDictionary *fields = [MenuDesktopEntryFields(text) mutableCopy];
            if (fields != nil) {
                [fields setObject:[[relative lastPathComponent] stringByDeletingPathExtension] forKey:@"file"];
                [found addObject:fields];
            }
        }
    }
    entries = found;
    signature = now;
    return entries;
}

/* _NET_WM_NAME, else WM_NAME. */
static NSString *WindowTitle(Display *display, Window window)
{
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    NSString *title = nil;
    if (XGetWindowProperty(display, window, XInternAtom(display, "_NET_WM_NAME", False),
                           0, 256, False, XInternAtom(display, "UTF8_STRING", False),
                           &actualType, &actualFormat, &nitems, &bytesAfter, &prop) == Success
        && prop != NULL) {
        if (actualFormat == 8 && nitems > 0) {
            title = [[NSString alloc] initWithBytes:prop length:nitems encoding:NSUTF8StringEncoding];
        }
        XFree(prop);
    }
    if ([title length] == 0) {
        XTextProperty name;
        if (XGetWMName(display, window, &name) != 0) {
            if (name.value != NULL && name.format == 8) {
                title = [[NSString alloc] initWithBytes:name.value length:name.nitems
                                               encoding:NSUTF8StringEncoding];
            }
            if (name.value != NULL) {
                XFree(name.value);
            }
        }
    }
    return title;
}

/* What MenuQuitWindowsToClose needs to know of one window. */
static NSDictionary *WindowRecord(Display *display, Window window)
{
    XWindowAttributes attrs;
    if (XGetWindowAttributes(display, window, &attrs) == 0) {
        return nil;
    }
    NSMutableDictionary *record = [NSMutableDictionary dictionary];
    [record setObject:@((unsigned long)window) forKey:@"window"];

    Atom pidAtom = XInternAtom(display, "_NET_WM_PID", False);
    Atom type;
    int format;
    unsigned long count, after;
    unsigned char *data = NULL;
    long pid = 0;
    if (XGetWindowProperty(display, window, pidAtom, 0, 1, False, XA_CARDINAL, &type, &format,
                           &count, &after, &data) == Success && data != NULL) {
        if (count == 1 && format == 32) {
            pid = *(long *)data;
        }
        XFree(data);
    }
    [record setObject:@(MenuProcessNamedByWindow((pid_t)pid)) forKey:@"pid"];

    XTextProperty machine;
    if (XGetWMClientMachine(display, window, &machine) != 0) {
        if (machine.value != NULL) {
            NSString *name = [[NSString alloc] initWithBytes:machine.value
                                                      length:machine.nitems
                                                    encoding:NSUTF8StringEncoding];
            if ([name length] > 0) {
                [record setObject:name forKey:@"machine"];
            }
            XFree(machine.value);
        }
    }

    XClassHint hint = {NULL, NULL};
    if (XGetClassHint(display, window, &hint) != 0) {
        if (hint.res_class != NULL) {
            [record setObject:[NSString stringWithUTF8String:hint.res_class] forKey:@"class"];
            XFree(hint.res_class);
        }
        if (hint.res_name != NULL) {
            [record setObject:[NSString stringWithUTF8String:hint.res_name] forKey:@"instance"];
            XFree(hint.res_name);
        }
    }

    Window owner = None;
    [record setObject:@(XGetTransientForHint(display, window, &owner) != 0 && owner != None)
               forKey:@"transient"];

    Atom deleteAtom = XInternAtom(display, "WM_DELETE_WINDOW", False);
    Atom *protocols = NULL;
    int protocolCount = 0;
    BOOL deletable = NO;
    if (XGetWMProtocols(display, window, &protocols, &protocolCount) != 0) {
        for (int i = 0; i < protocolCount; i++) {
            if (protocols[i] == deleteAtom) {
                deletable = YES;
            }
        }
        XFree(protocols);
    }
    [record setObject:@(deletable) forKey:@"deletable"];

    /* GNUstep programs hand Menu their menus before they show a window. */
    Atom gnustepAtom = XInternAtom(display, "_GNUSTEP_WM_ATTR", True);
    BOOL gnustep = NO;
    if (gnustepAtom != None) {
        data = NULL;
        if (XGetWindowProperty(display, window, gnustepAtom, 0, 0, False, AnyPropertyType, &type,
                               &format, &count, &after, &data) == Success) {
            gnustep = (type != None);
            if (data != NULL) {
                XFree(data);
            }
        }
    }
    [record setObject:@(gnustep) forKey:@"gnustep"];
    return record;
}

/* The windows the window manager manages, minimized ones included. */
static NSArray *ManagedWindows(Display *display)
{
    NSMutableArray *windows = [NSMutableArray array];
    Atom listAtom = XInternAtom(display, "_NET_CLIENT_LIST", False);
    Atom type;
    int format;
    unsigned long count, after;
    unsigned char *data = NULL;
    if (XGetWindowProperty(display, DefaultRootWindow(display), listAtom, 0, 4096, False,
                           XA_WINDOW, &type, &format, &count, &after, &data) == Success
        && data != NULL) {
        if (format == 32) {
            Window *list = (Window *)data;
            for (unsigned long i = 0; i < count; i++) {
                [windows addObject:@((unsigned long)list[i])];
            }
        }
        XFree(data);
    }
    return windows;
}

static NSDictionary *FrontRecord(Display *display, unsigned long windowId)
{
    if (windowId == 0) {
        return nil;
    }
    return WindowRecord(display, (Window)windowId);
}

/* The key stays grabbed for a moment after another program comes to the
   front; it must not close that one's windows. */
static BOOL SameProgram(NSDictionary *front, NSDictionary *armed)
{
    if (armed == nil) {
        return NO;
    }
    long pid = [[front objectForKey:@"pid"] longValue];
    if (pid > 0 && [[armed objectForKey:@"pid"] longValue] > 0) {
        return pid == [[armed objectForKey:@"pid"] longValue];
    }
    NSString *class = [front objectForKey:@"class"];
    return class != nil && [class isEqualToString:[armed objectForKey:@"class"]];
}

@implementation MenuQuitController

+ (instancetype)sharedController
{
    static MenuQuitController *controller = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        controller = [[MenuQuitController alloc] init];
    });
    return controller;
}

/* The program's name as the Dock shows it: its installed bundle's; else
   the name of its desktop entry, as short as a menu title is; else the
   tidied window class (com.anthropic.Claude: Claude). */
- (NSString *)applicationNameForRecord:(NSDictionary *)front
{
    NSString *instance = [front objectForKey:@"instance"];
    NSString *class = [front objectForKey:@"class"];
    NSString *bundle = MenuQuitBundleNameForWindow(instance, class, BundleNamesByClass());
    if ([bundle length] > 0) {
        return bundle;
    }
    NSDictionary *entry = MenuDesktopEntryForWindow(instance, class, DesktopEntries());
    if (entry != nil) {
        return MenuDesktopEntryShortName([entry objectForKey:@"Name"], @[ class ?: @"", instance ?: @"" ]);
    }
    return MenuQuitFallbackName(front);
}

/* The one place the state changes. */
- (void)enterArming:(MenuQuitArming)arming window:(unsigned long)windowId
             record:(NSDictionary *)front
{
    self.arming = arming;
    self.windowId = windowId;
    self.armedFront = front;
}

- (void)forgetApplicationMenu
{
    MenuQuitPutBack(self.takenQuit);
    self.takenQuit = nil;
    [self enterArming:MenuQuitArmingNone window:0 record:nil];
    [[X11ShortcutManager sharedManager] unregisterAddedMenuShortcuts];
}

/* The window's record when its program may get Quit from Menu, else nil. */
/* The front window's title and its process's executable, which name a
   program that has no class worth showing.  Read for that one window only. */
- (NSDictionary *)recordWithNamesForWindow:(unsigned long)windowId
                                    record:(NSDictionary *)record
                                   display:(Display *)display
{
    NSMutableDictionary *named = [record mutableCopy];
    NSString *title = WindowTitle(display, (Window)windowId);
    if ([title length] > 0) {
        [named setObject:title forKey:@"title"];
    }
    pid_t pid = (pid_t)[[record objectForKey:@"pid"] intValue];
    NSString *machine = [record objectForKey:@"machine"];
    char host[256] = {0};
    BOOL local = (machine == nil);
    if (!local && gethostname(host, sizeof(host) - 1) == 0) {
        local = [machine isEqualToString:[NSString stringWithUTF8String:host]];
    }
    /* A process number of another computer names nothing here. */
    if (pid > 0 && local) {
        NSString *executable = MenuExecutablePathForProcess(pid);
        if ([executable length] > 0) {
            [named setObject:executable forKey:@"executable"];
        }
    }
    return named;
}

/* The window's record, with what names its program, when Menu may add an
   application menu for it, else nil. */
- (NSDictionary *)menuRecordForWindow:(unsigned long)windowId
{
    if (windowId == 0) {
        return nil;
    }
    Display *display = [MenuUtils probeDisplay];
    if (display == NULL) {
        return nil;
    }
    NSDictionary *front = FrontRecord(display, windowId);
    if (front != nil) {
        front = [self recordWithNamesForWindow:windowId record:front display:display];
    }
    [MenuUtils releaseProbeDisplay:display];
    if (!MenuQuitAddsMenuForRecord(front)) {
        return nil;
    }
    return front;
}

/* The same, when Command-Q may quit the program too. */
- (NSDictionary *)quittableRecordForWindow:(unsigned long)windowId
{
    NSDictionary *front = [self menuRecordForWindow:windowId];
    return MenuQuitAddsQuitForRecord(front) ? front : nil;
}

- (BOOL)addsApplicationMenuForWindow:(unsigned long)windowId
{
    return [self menuRecordForWindow:windowId] != nil;
}

- (NSMenuItem *)quitItemForName:(NSString *)name
{
    NSMenuItem *quit = [[NSMenuItem alloc]
        initWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", @"Quit item Menu adds for a program without one"), name]

               action:@selector(quitFrontApplication:)
        keyEquivalent:@"q"];
    [quit setKeyEquivalentModifierMask:NSCommandKeyMask];
    [quit setTarget:self];
    return quit;
}

- (void)armQuitItem:(NSMenuItem *)quit forWindow:(unsigned long)windowId
            record:(NSDictionary *)front arming:(MenuQuitArming)arming
{
    [self enterArming:arming window:windowId record:front];
    /* Command-Q (Alt-Q on a PC keyboard) belongs to this program while the
       bar is for it: a new reading of the program's own menus keeps the
       grab, the next menu the bar shows releases it. */
    [[X11ShortcutManager sharedManager] registerAddedMenuShortcutForMenuItem:quit
                                                                      target:self
                                                                      action:@selector(quitFrontApplication:)
                                                                  identifier:@"quit"];
}

- (void)armForWindowAwaitingMenu:(unsigned long)windowId
{
    [self forgetApplicationMenu];
    NSDictionary *front = [self quittableRecordForWindow:windowId];
    NSDebugLLog(@"gwcomp", @"MenuQuitController: window 0x%lx awaits its menus: %@",
                windowId, front);
    if (front == nil) {
        return;
    }
    NSString *name = [self applicationNameForRecord:front];
    [self armQuitItem:[self quitItemForName:name] forWindow:windowId record:front
               arming:MenuQuitArmingKeyWhileAwaitingMenus];
}

/* A program whose first menu is "File" or the like with Quit in it
   (GIMP): the Quit moves to a menu named after the program, where it is in
   every other program.  The item keeps its action. */
- (NSMenuItem *)applicationMenuItemMovingQuitForWindow:(unsigned long)windowId menu:(NSMenu *)menu
{
    NSMenuItem *first = MenuQuitFirstApplicationMenuItem(menu);
    if (first == nil) {
        return nil;
    }
    NSDictionary *front = [self quittableRecordForWindow:windowId];
    if (front == nil) {
        return nil;
    }
    NSString *name = [self applicationNameForRecord:front];
    NSArray *names = @[ name, [front objectForKey:@"class"] ?: @"",
                        [front objectForKey:@"instance"] ?: @"" ];
    if (MenuQuitTitleNamesApplication([first title], names)) {
        return nil;
    }
    NSArray *taken = MenuQuitTakeQuitFromMenu([first submenu]);
    if (taken == nil) {
        return nil;
    }
    self.takenQuit = taken;
    /* The moved item keeps the program's own action. */
    [self enterArming:MenuQuitArmingQuitMovedIntoAddedMenu window:0 record:nil];
    NSMenuItem *quit = [[taken objectAtIndex:0] objectForKey:@"item"];
    if (MenuQuitGiveQuitKey(quit)) {
        [[X11ShortcutManager sharedManager] registerAddedMenuShortcutForMenuItem:quit
                                                                          target:self
                                                                          action:@selector(chooseMovedQuit:)
                                                                      identifier:@"quit"];
    }
    [quit setTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", @"Quit item Menu adds for a program without one"), name]];

    NSMenu *applicationMenu = [[NSMenu alloc] initWithTitle:name];
    [applicationMenu setAutoenablesItems:NO];
    [applicationMenu addItem:quit];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:name action:nil keyEquivalent:@""];
    [item setRepresentedObject:MenuQuitAddedMenuMarker];
    [item setSubmenu:applicationMenu];
    return item;
}

- (void)chooseMovedQuit:(id)sender
{
    (void)sender;
    NSMenuItem *quit = [[self.takenQuit firstObject] objectForKey:@"item"];
    if ([quit isEnabled]) {
        [NSApp sendAction:[quit action] to:[quit target] from:quit];
    }
}

- (void)menuWasRefilled:(NSMenu *)menu
{
    NSDictionary *old = [self.takenQuit firstObject];
    if (menu == nil || [old objectForKey:@"menu"] != menu) {
        return;
    }
    NSArray *taken = MenuQuitTakeQuitFromMenu(menu);
    if (taken == nil) {
        return;
    }
    /* The new item carries where Quit is in the program's menus now. */
    NSMenuItem *oldQuit = [old objectForKey:@"item"];
    NSMenuItem *quit = [[taken objectAtIndex:0] objectForKey:@"item"];
    NSMenu *applicationMenu = [oldQuit menu];
    NSInteger index = [applicationMenu indexOfItem:oldQuit];
    [quit setTitle:[oldQuit title]];
    /* The grab for the key stays with the menu it was made for. */
    MenuQuitGiveQuitKey(quit);
    if (applicationMenu != nil && index >= 0) {
        [applicationMenu removeItemAtIndex:index];
        [applicationMenu insertItem:quit atIndex:index];
    }
    self.takenQuit = taken;
}

- (NSMenuItem *)applicationMenuItemForWindow:(unsigned long)windowId menu:(NSMenu *)menu
{
    [self forgetApplicationMenu];
    if (menu == nil) {
        return nil;
    }
    if (MenuQuitMenuHasQuit(menu)) {
        return [self applicationMenuItemMovingQuitForWindow:windowId menu:menu];
    }
    NSDictionary *front = [self menuRecordForWindow:windowId];
    if (front == nil) {
        return nil;
    }
    NSString *name = [self applicationNameForRecord:front];

    NSMenu *applicationMenu = [[NSMenu alloc] initWithTitle:name];
    NSMenuItem *quit = [self quitItemForName:name];
    [applicationMenu addItem:quit];

    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:name action:nil keyEquivalent:@""];
    [item setRepresentedObject:MenuQuitAddedMenuMarker];
    [item setSubmenu:applicationMenu];

    if (MenuQuitAddedQuitTakesKey(front, MenuQuitMenuHasProgramMenus(menu))) {
        [self armQuitItem:quit forWindow:windowId record:front
                   arming:MenuQuitArmingAddedMenuWithKey];
    } else {
        /* A terminal with menus of its own keeps Command-Q (Alt-Q); the
           item still quits it. */
        [quit setKeyEquivalent:@""];
        [quit setKeyEquivalentModifierMask:0];
        [self enterArming:MenuQuitArmingAddedMenuWithoutKey window:windowId record:front];
    }
    return item;
}

- (void)quitFrontApplication:(id)sender
{
    (void)sender;
    unsigned long windowId = [MenuUtils getActiveWindowFresh];
    if (windowId == 0) {
        windowId = self.windowId;
    }
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) {
        return;
    }
    NSDictionary *front = FrontRecord(display, windowId);
    /* A terminal with menus of its own never gets the key (armQuitItem
       is not called for it), so reaching here for one means its menu item
       was chosen. */
    if (front == nil || !SameProgram(front, self.armedFront)) {
        XCloseDisplay(display);
        return;
    }
    NSMutableArray *records = [NSMutableArray array];
    for (NSNumber *window in ManagedWindows(display)) {
        NSDictionary *record = WindowRecord(display, (Window)[window unsignedLongValue]);
        if (record != nil) {
            [records addObject:record];
        }
    }
    NSArray *toClose = MenuQuitWindowsToClose(records, front);
    NSDebugLLog(@"gwcomp", @"MenuQuitController: closing %lu windows of %@",
                (unsigned long)[toClose count], [front objectForKey:@"class"]);

    Atom protocolsAtom = XInternAtom(display, "WM_PROTOCOLS", False);
    Atom deleteAtom = XInternAtom(display, "WM_DELETE_WINDOW", False);
    for (NSNumber *window in toClose) {
        XEvent event;
        memset(&event, 0, sizeof event);
        event.xclient.type = ClientMessage;
        event.xclient.window = (Window)[window unsignedLongValue];
        event.xclient.message_type = protocolsAtom;
        event.xclient.format = 32;
        event.xclient.data.l[0] = (long)deleteAtom;
        event.xclient.data.l[1] = CurrentTime;
        XSendEvent(display, (Window)[window unsignedLongValue], False, NoEventMask, &event);
    }
    XCloseDisplay(display);
}

@end
