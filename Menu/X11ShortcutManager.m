/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "X11ShortcutManager.h"
#import "GTKActionTarget.h"
#import "AppMenuWidget.h"
#import "DBusMenuShortcutParser.h"
#import "DBusConnection.h"
#import "WindowMonitor.h"
#import "MenuUtils.h"
#import "ActionSearch.h"
#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/Xproto.h>
#import <X11/XKBlib.h>
#import <X11/keysym.h>
#import <X11/XF86keysym.h>
#import <dispatch/dispatch.h>
#import <sys/select.h>
#import <errno.h>
#import <string.h>

/* Marks the value of a grabbed XF86 hardware key in _grabbedKeys, so it can
   be told apart from shortcuts that belong to an application menu. */
static NSString * const kXF86GrabPrefix = @"xf86_";

// Global variable to track X11 errors during key grabbing
static BOOL x11_grab_error_occurred = NO;

/* The grabs of a batch that the server refused, by request serial.  Written
   only by the error handler, which Xlib calls under its display lock. */
#define kMaxRefusedGrabs 64
static Display *grab_batch_display = NULL;
static unsigned long refused_grab_serials[kMaxRefusedGrabs];
static int refused_grab_count = 0;
static BOOL refused_grabs_overflowed = NO;

// X11 error handler for key grabbing
static int handleX11GrabError(Display *display, XErrorEvent *event)
{
    if (display == grab_batch_display && event->request_code == X_GrabKey) {
        if (refused_grab_count < kMaxRefusedGrabs) {
            refused_grab_serials[refused_grab_count++] = event->serial;
        } else {
            refused_grabs_overflowed = YES;
        }
    }

    if (event->error_code == BadAccess) {
        x11_grab_error_occurred = YES;
        NSLog(@"X11ShortcutManager: X11 BadAccess error - key already grabbed by another application");
    } else {
        NSLog(@"X11ShortcutManager: X11 error during key grab: error_code=%d, request_code=%d", 
              event->error_code, event->request_code);
        x11_grab_error_occurred = YES;
    }
    return 0;
}

@implementation X11ShortcutManager {
    // X11 globals for shortcut handling
    Display *_display;
    NSMutableDictionary *_grabbedKeys;          // maps "keycode_modifier" -> menuItem key
    NSMutableDictionary *_menuItemKeyToTag;     // maps menuItem key -> tag
    NSMapTable *_menuItemKeyToItem;             // maps menuItem key -> the item (weak), for the title blink
    NSMutableArray *_registeredShortcuts;       // array of shortcut strings
    NSMutableDictionary *_shortcutToMenuItemMap; // maps keycodeModifierKey -> menuItemKey
    
    // DBus connection info for menu actions
    NSMutableDictionary *_menuItemToServiceMap;
    NSMutableDictionary *_menuItemToObjectPathMap;
    NSMutableDictionary *_menuItemToConnectionMap;
    NSMutableDictionary *_menuItemToActionNameMap;  // maps menuItemKey -> action name
    
    NSThread *_eventMonitorThread;
    BOOL _shouldStopEventMonitoring;
    BOOL _swapCtrlAlt;
    BOOL _grabsSuspended;  // flag to temporarily suspend key grabs
    /* "keycode_modifier" keys released by the last menu but still grabbed at
       the X server until the next run loop turn: the menu that follows on an
       application switch takes most of them over without any X request. */
    NSMutableSet *_pendingUngrabs;
    BOOL _ungrabFlushScheduled;
    /* Between beginGrabBatch and endGrabBatch grabs go out without a round
       trip each: one entry per grab, @[first serial, last serial, key]. */
    NSInteger _grabBatchDepth;
    NSMutableArray *_batchGrabs;
    int (*_batchOldErrorHandler)(Display *, XErrorEvent *);
    
    // Lock key masks
    unsigned int _numlock_mask;
    unsigned int _capslock_mask;
    unsigned int _scrolllock_mask;
    
    // XF86 special key shortcuts (volume, brightness, etc.)
    NSMutableDictionary *_xf86Actions;  // keysym NSNumber -> @{@"target": id, @"action": NSString}
    NSMutableDictionary *_xf86ReleaseActions;  // keysym NSNumber -> @{@"target": id, @"action": NSString}
    unsigned int _alt_mask;      // detected mask for Alt (Mod1/Mod2/..)
    unsigned int _super_mask;    // detected mask for Super/Cmd (Mod4/..)
}

+ (instancetype)sharedManager
{
    static X11ShortcutManager *sharedInstance = nil;
    if (!sharedInstance) {
        sharedInstance = [[X11ShortcutManager alloc] init];
    }
    return sharedInstance;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _grabbedKeys = [[NSMutableDictionary alloc] init];
        _pendingUngrabs = [[NSMutableSet alloc] init];
        _batchGrabs = [[NSMutableArray alloc] init];
        _menuItemKeyToTag = [[NSMutableDictionary alloc] init];
        _menuItemKeyToItem = [NSMapTable strongToWeakObjectsMapTable];
        _registeredShortcuts = [[NSMutableArray alloc] init];
        _shortcutToMenuItemMap = [[NSMutableDictionary alloc] init];
        _menuItemToServiceMap = [[NSMutableDictionary alloc] init];
        _menuItemToObjectPathMap = [[NSMutableDictionary alloc] init];
        _menuItemToConnectionMap = [[NSMutableDictionary alloc] init];
        _menuItemToActionNameMap = [[NSMutableDictionary alloc] init];
        _xf86Actions = [[NSMutableDictionary alloc] init];
        _xf86ReleaseActions = [[NSMutableDictionary alloc] init];
        
        // Initialize X11 display for shortcuts
        _display = XOpenDisplay(NULL);
        if (!_display) {
            NSLog(@"X11ShortcutManager: Warning: Failed to open X11 display for shortcuts");
        } else {
            // Initialize lock masks for comprehensive key grabbing
            [self detectLockMasks];
        }
        
        // Set default value for Ctrl/Alt swapping (enabled by default)
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if ([defaults objectForKey:@"GershwinSwapCtrlAlt"] == nil) {
            [defaults setBool:YES forKey:@"GershwinSwapCtrlAlt"];
            [defaults synchronize];
        }
        _swapCtrlAlt = [defaults boolForKey:@"GershwinSwapCtrlAlt"];
    }
    return self;
}

- (void)registerShortcutForMenuItem:(NSMenuItem *)menuItem
                        serviceName:(NSString *)serviceName
                         objectPath:(NSString *)objectPath
                     dbusConnection:(GNUDBusConnection *)dbusConnection
{
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot register shortcut - no X11 display");
        return;
    }
    
    NSString *keyEquivalent = [menuItem keyEquivalent];
    NSUInteger modifierMask = [menuItem keyEquivalentModifierMask];
    
    if (![DBusMenuShortcutParser shouldRegisterGlobalShortcutForKey:keyEquivalent
                                                         modifiers:modifierMask]) {
        return;
    }
    
    // Create a stable key based on menu item properties instead of memory address
    // This ensures cached menus work correctly when shortcuts are re-registered
    // Include tag to ensure uniqueness since many items may have same service/title
    // Include objectPath so different windows (same service, different paths) get unique entries
    NSString *menuItemKey = [NSString stringWithFormat:@"%@_%@_%@_%@_%ld", 
                            serviceName ?: @"unknown", 
                            objectPath ?: @"unknown",
                            [menuItem title] ?: @"untitled",
                            [menuItem keyEquivalent] ?: @"none",
                            [menuItem tag]];
    
    // Store the menu item tag and DBus connection info
    [_menuItemKeyToTag setObject:[NSNumber numberWithLong:[menuItem tag]] forKey:menuItemKey];
    [_menuItemKeyToItem setObject:menuItem forKey:menuItemKey];
    [_menuItemToServiceMap setObject:serviceName forKey:menuItemKey];
    [_menuItemToObjectPathMap setObject:objectPath forKey:menuItemKey];
    [_menuItemToConnectionMap setObject:dbusConnection forKey:menuItemKey];
    
    // Convert key to X11 KeySym and KeyCode
    KeySym keysym = [self parseKeyString:keyEquivalent];
    if (keysym == NoSymbol) {
        NSLog(@"X11ShortcutManager: Failed to convert key '%@' to X11 KeySym", keyEquivalent);
        return;
    }
    
    KeyCode keycode = XKeysymToKeycode(_display, keysym);
    if (keycode == 0) {
        NSLog(@"X11ShortcutManager: Failed to convert KeySym to KeyCode for '%@'", keyEquivalent);
        return;
    }
    
    // Prepare shortcut strings and modifiers
    NSString *originalShortcut = [self createShortcutStringFromKey:keyEquivalent modifiers:modifierMask];
    unsigned int originalX11Modifier = [self convertToX11Modifier:modifierMask];
    
    // For <Primary> shortcuts (Control from DBus, displayed as Command in menus)
    // Skip registering the original and only register Alt+key for cross-platform menu access
    // Note: DBusMenuParser converts Control→Command for display, so we check for BOTH
    BOOL isControlShortcut = (modifierMask & NSControlKeyMask) != 0 || (modifierMask & NSCommandKeyMask) != 0;
    BOOL registeredOriginal = NO;
    BOOL registeredAlt = NO;
    
    if (!isControlShortcut) {
        // Not a Control/Command shortcut - register normally
        registeredOriginal = [self registerSingleShortcut:keycode 
                                                  modifier:originalX11Modifier 
                                               menuItemKey:menuItemKey 
                                            shortcutString:originalShortcut];
    } else {
        NSDebugLog(@"X11ShortcutManager: Skipping %@ (preserving app's internal shortcut)", originalShortcut);
    }
    
    // For Control/Command shortcuts, register Alt+key for our menu system
    if (isControlShortcut) {
        // Replace Control OR Command with Alt
        NSUInteger altModifierMask = (modifierMask & ~(NSControlKeyMask | NSCommandKeyMask)) | NSAlternateKeyMask;
        NSString *altShortcut = [self createShortcutStringFromKey:keyEquivalent modifiers:altModifierMask];
        unsigned int altX11Modifier = [self convertToX11Modifier:altModifierMask];
        
        registeredAlt = [self registerSingleShortcut:keycode 
                                             modifier:altX11Modifier 
                                          menuItemKey:menuItemKey 
                                       shortcutString:altShortcut];
        
        if (registeredAlt) {
            NSDebugLog(@"X11ShortcutManager: Registered Alt+%@ for cross-platform menu access", keyEquivalent);
        }
    }
    
    // Legacy: If Ctrl/Alt swapping is enabled for other shortcuts
    if (_swapCtrlAlt && !isControlShortcut && (modifierMask & (NSControlKeyMask | NSAlternateKeyMask))) {
        NSUInteger swappedModifierMask = [self getSwappedModifierMask:modifierMask];
        NSString *swappedShortcut = [self createShortcutStringFromKey:keyEquivalent modifiers:swappedModifierMask];
        unsigned int swappedX11Modifier = [self convertToX11Modifier:swappedModifierMask];
        
        BOOL registeredSwapped = [self registerSingleShortcut:keycode 
                                                      modifier:swappedX11Modifier 
                                                   menuItemKey:menuItemKey 
                                                shortcutString:swappedShortcut];
        
        if (registeredOriginal || registeredSwapped) {
            NSDebugLog(@"X11ShortcutManager: Registered swapped shortcuts for menu item '%@': original=%@(%s), swapped=%@(%s)", 
                  [menuItem title], originalShortcut, registeredOriginal ? "OK" : "FAILED",
                  swappedShortcut, registeredSwapped ? "OK" : "FAILED");
        }
    } else if (registeredOriginal || registeredAlt) {
        NSString *registeredShortcuts = registeredOriginal ? originalShortcut : 
                                       registeredAlt ? [self createShortcutStringFromKey:keyEquivalent 
                                                                               modifiers:(modifierMask & ~NSControlKeyMask) | NSAlternateKeyMask] : @"none";
        NSDebugLog(@"X11ShortcutManager: Registered shortcut for menu item '%@': %@", 
              [menuItem title], registeredShortcuts);
    }
    
    // Debug: Check the state after registration
    NSDebugLog(@"X11ShortcutManager: After registration - _grabbedKeys count: %lu, _eventMonitorThread: %@", 
          (unsigned long)[_grabbedKeys count], _eventMonitorThread ? @"EXISTS" : @"nil");
    
    // Start X11 event monitoring if this is the first shortcut
    if ([_grabbedKeys count] > 0 && !_eventMonitorThread) {
        NSLog(@"X11ShortcutManager: Starting event monitoring - have %lu grabbed keys", 
              (unsigned long)[_grabbedKeys count]);
        [self startX11EventMonitoring];
    } else {
        NSDebugLog(@"X11ShortcutManager: Not starting event monitoring - count: %lu, thread: %@", 
              (unsigned long)[_grabbedKeys count], _eventMonitorThread ? @"EXISTS" : @"nil");
    }
}

- (void)registerShortcutForMenuItem:(NSMenuItem *)menuItem
                        serviceName:(NSString *)serviceName
                         objectPath:(NSString *)objectPath
                         actionName:(NSString *)actionName
                     dbusConnection:(GNUDBusConnection *)dbusConnection
{
    // Call the original method to handle key registration
    [self registerShortcutForMenuItem:menuItem
                          serviceName:serviceName
                           objectPath:objectPath
                       dbusConnection:dbusConnection];
    
    // Additionally store the action name for protocol detection.
    // The key MUST use the same format as registerShortcutForMenuItem:… above
    // (including objectPath) so that triggerMenuActionForKey: can find it.
    NSString *menuItemKey = [NSString stringWithFormat:@"%@_%@_%@_%@_%ld", 
                            serviceName ?: @"unknown",
                            objectPath ?: @"unknown",
                            [menuItem title] ?: @"untitled",
                            [menuItem keyEquivalent] ?: @"none",
                            (long)[menuItem tag]];
    if (actionName) {
        [_menuItemToActionNameMap setObject:actionName forKey:menuItemKey];
        NSDebugLog(@"X11ShortcutManager: Stored action name '%@' for menu item '%@' with key '%@'", 
              actionName, [menuItem title], menuItemKey);
    }
}

- (void)unregisterAllShortcuts
{
    if ([_registeredShortcuts count] == 0 && [_grabbedKeys count] == 0) {
        return;
    }

    NSLog(@"X11ShortcutManager: Unregistering %lu X11 hotkeys (all)", 
          (unsigned long)[_registeredShortcuts count]);

    // Stop event monitoring
    if (_eventMonitorThread && !_shouldStopEventMonitoring) {
        _shouldStopEventMonitoring = YES;
        // Wait for the thread to finish, but NEVER unboundedly: the monitor
        // exits within ~1s (its select() timeout), so a longer wait means it
        // is wedged - give up waiting rather than stalling the menu bar.
        NSDate *joinDeadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
        while (_eventMonitorThread && ![_eventMonitorThread isFinished]
               && [joinDeadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
        _eventMonitorThread = nil;
    }

    // Unregister all X11 hotkeys
    if (_display) {
        XUngrabKey(_display, AnyKey, AnyModifier, DefaultRootWindow(_display));
        XSync(_display, False);
    }
    [_pendingUngrabs removeAllObjects];

    [_registeredShortcuts removeAllObjects];
    [_shortcutToMenuItemMap removeAllObjects];
    [_grabbedKeys removeAllObjects];
    [_menuItemKeyToTag removeAllObjects];
    [_menuItemKeyToItem removeAllObjects];
    [_menuItemToServiceMap removeAllObjects];
    [_menuItemToObjectPathMap removeAllObjects];
    [_menuItemToConnectionMap removeAllObjects];
    [_menuItemToActionNameMap removeAllObjects];
}

/* Menu's own shortcuts and the hardware keys belong to the desktop, not to
 * the application in front, so an application switch must not drop them. */
- (BOOL)isPersistentGrab:(NSString *)menuItemKey
{
    return [menuItemKey hasPrefix:@"direct_"] || [menuItemKey hasPrefix:kXF86GrabPrefix];
}

/* Menu's own additions to an application's menus (the Quit of a program
 * that has none) outlive a new reading of the program's D-Bus menu, which
 * releases the program's own grabs; Menu releases them itself when the
 * bar stops showing the addition. */
- (BOOL)isAddedMenuGrab:(NSString *)menuItemKey
{
    return [menuItemKey hasPrefix:@"added_"];
}

- (void)unregisterNonDirectShortcuts
{
    if ([_grabbedKeys count] == 0) {
        return;
    }

    NSDebugLLog(@"gwcomp", @"X11ShortcutManager: Unregistering non-direct (DBus) shortcuts, preserving direct shortcuts");
    [self unregisterGrabsWhere:^BOOL(NSString *menuItemKey) {
        return ![self isPersistentGrab:menuItemKey] && ![self isAddedMenuGrab:menuItemKey];
    }];
    NSDebugLLog(@"gwcomp", @"X11ShortcutManager: After unregisterNonDirectShortcuts - _grabbedKeys count: %lu", (unsigned long)[_grabbedKeys count]);
}

- (void)unregisterAddedMenuShortcuts
{
    [self unregisterGrabsWhere:^BOOL(NSString *menuItemKey) {
        return [self isAddedMenuGrab:menuItemKey];
    }];
}

- (void)unregisterGrabsWhere:(BOOL (^)(NSString *menuItemKey))shouldRemove
{
    if ([_grabbedKeys count] == 0) {
        return;
    }

    if (!_display) {
        // If no display, just remove entries from memory
        NSMutableArray *toRemove = [NSMutableArray array];
        for (NSString *key in _grabbedKeys) {
            NSString *menuItemKey = [_grabbedKeys objectForKey:key];
            if (shouldRemove(menuItemKey)) {
                [toRemove addObject:key];
            }
        }
        for (NSString *k in toRemove) {
            [_grabbedKeys removeObjectForKey:k];
        }
        return;
    }

    NSMutableArray *removedRegistered = [NSMutableArray array];
    NSMutableArray *keysToRemove = [NSMutableArray array];

    for (NSString *key in [_grabbedKeys allKeys]) {
        NSString *menuItemKey = [_grabbedKeys objectForKey:key];
        if (!shouldRemove(menuItemKey)) {
            continue;
        }

        // key is of format "<keycode>_<modifier>"
        NSArray *parts = [key componentsSeparatedByString:@"_"];
        if ([parts count] >= 2) {
            /* Released at the next run loop turn unless the next menu
               grabs the same key first. */
            [_pendingUngrabs addObject:key];

            [keysToRemove addObject:key];

            // Also remove string representations from registered shortcuts array (best-effort match)
            for (NSString *s in _registeredShortcuts) {
                if ([s containsString:@" "] || [s containsString:@"+"]) {
                    // simple heuristic; keep track
                    [removedRegistered addObject:s];
                }
            }
        }
    }

    if ([_pendingUngrabs count] > 0 && !_ungrabFlushScheduled) {
        _ungrabFlushScheduled = YES;
        [self performSelector:@selector(flushPendingUngrabs) withObject:nil afterDelay:0];
    }

    // Remove entries from internal maps
    for (NSString *k in keysToRemove) {
        NSString *mikey = [_grabbedKeys objectForKey:k];
        // Remove any matching entries in shortcutToMenuItemMap
        NSMutableArray *toRemoveKeys = [NSMutableArray array];
        for (NSString *sk in [_shortcutToMenuItemMap allKeys]) {
            NSString *val = [_shortcutToMenuItemMap objectForKey:sk];
            if ([val isEqualToString:mikey]) {
                [toRemoveKeys addObject:sk];
            }
        }
        for (NSString *rk in toRemoveKeys) {
            [_shortcutToMenuItemMap removeObjectForKey:rk];
        }

        [_grabbedKeys removeObjectForKey:k];
        // remove mapping from other maps
        // Find and remove matching entries in _menuItemKeyToTag and service/object maps
        [_menuItemKeyToTag removeObjectForKey:mikey];
        [_menuItemKeyToItem removeObjectForKey:mikey];
        [_menuItemToServiceMap removeObjectForKey:mikey];
        [_menuItemToObjectPathMap removeObjectForKey:mikey];
        [_menuItemToConnectionMap removeObjectForKey:mikey];
        [_menuItemToActionNameMap removeObjectForKey:mikey];
    }

    // Remove registered shortcuts strings if we found any that corresponded (best effort)
    for (NSString *r in removedRegistered) {
        [_registeredShortcuts removeObject:r];
    }

    // If we have no grabbed keys left, stop event monitoring thread gracefully
    if ([_grabbedKeys count] == 0 && _eventMonitorThread) {
        _shouldStopEventMonitoring = YES;
        /* Bounded join: same reasoning as unregisterAllShortcuts - never let
         * a wedged monitor thread stall the caller (this runs on the main
         * thread during every menu rebuild). */
        NSDate *joinDeadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
        while (_eventMonitorThread && ![_eventMonitorThread isFinished]
               && [joinDeadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
        _eventMonitorThread = nil;
    }
}

- (BOOL)shouldSwapCtrlAlt
{
    return _swapCtrlAlt;
}

- (void)setSwapCtrlAlt:(BOOL)swap
{
    _swapCtrlAlt = swap;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:swap forKey:@"GershwinSwapCtrlAlt"];
    [defaults synchronize];
    
    NSLog(@"X11ShortcutManager: Ctrl/Alt swapping %@", swap ? @"enabled" : @"disabled");
}

- (void)cleanup
{
    NSLog(@"X11ShortcutManager: Performing cleanup...");
    
    @try {
        [self unregisterAllShortcuts];
        [_xf86Actions removeAllObjects];
        [_xf86ReleaseActions removeAllObjects];
        
        if (_display) {
            XCloseDisplay(_display);
            _display = NULL;
        }
        
        NSLog(@"X11ShortcutManager: Cleanup completed successfully");
    } @catch (NSException *exception) {
        NSLog(@"X11ShortcutManager: Exception during cleanup: %@", exception);
    }
}

- (BOOL)registerXF86Key:(KeySym)keysym target:(id)target action:(SEL)action
{
    return [self registerXF86Key:keysym target:target action:action
                   releaseTarget:nil releaseAction:NULL];
}

- (BOOL)registerXF86Key:(KeySym)keysym
                 target:(id)target
                 action:(SEL)action
          releaseTarget:(id)releaseTarget
          releaseAction:(SEL)releaseAction
{
    if (!_display || keysym == NoSymbol) {
        return NO;
    }

    // Always register the action so keysym-based dispatch in the event handler
    // can find it, even when XKeysymToKeycode returns 0 (some keys like mute
    // may not have a dedicated keycode but still generate root-window events).
    NSNumber *ksNum = @((unsigned long)keysym);
    NSDictionary *actionDict = @{@"target": target,
                                 @"action": NSStringFromSelector(action)};
    [_xf86Actions setObject:actionDict forKey:ksNum];

    if (releaseTarget && releaseAction) {
        NSDictionary *releaseDict = @{@"target": releaseTarget,
                                      @"action": NSStringFromSelector(releaseAction)};
        [_xf86ReleaseActions setObject:releaseDict forKey:ksNum];
    }

    KeyCode keycode = XKeysymToKeycode(_display, keysym);
    if (keycode != 0) {
        // Grab with AnyModifier to capture regardless of NumLock etc.
        // The event handler filters out lock masks.
        for (unsigned int mods = 0; mods <= 2; mods++) {
            unsigned int mod = (mods == 0) ? AnyModifier :
                               (mods == 1) ? 0 :
                               _numlock_mask;
            XGrabKey(_display, keycode, mod, DefaultRootWindow(_display), True,
                     GrabModeAsync, GrabModeAsync);
        }
        XSync(_display, False);

        // Store in _grabbedKeys so suspend/resumeKeyGrabs can re-grab them
        NSString *keycodeModifierKey = [NSString stringWithFormat:@"%d_%u", keycode, AnyModifier];
        [_grabbedKeys setObject:[kXF86GrabPrefix stringByAppendingString:[ksNum stringValue]]
                         forKey:keycodeModifierKey];

        NSLog(@"X11ShortcutManager: Registered XF86 key 0x%lx with keycode %d", (unsigned long)keysym, keycode);
    } else {
        NSLog(@"X11ShortcutManager: Registered XF86 key 0x%lx (keysym-only, no keycode mapping)", (unsigned long)keysym);
    }

    // Start event monitoring if this is the first XF86 key
    if (!_eventMonitorThread) {
        [self startX11EventMonitoring];
    }

    return YES;
}

- (void)triggerXF86Action:(NSDictionary *)action
{
    id target = [action objectForKey:@"target"];
    NSString *actionName = [action objectForKey:@"action"];
    if (target && actionName) {
        SEL sel = NSSelectorFromString(actionName);
        if ([target respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [target performSelector:sel];
#pragma clang diagnostic pop
        }
    }
}

- (void)suspendKeyGrabs
{
    if (_grabsSuspended) {
        NSLog(@"X11ShortcutManager: Key grabs already suspended");
        return;
    }
    
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot suspend key grabs - no X11 display");
        return;
    }
    
    NSLog(@"X11ShortcutManager: Suspending all key grabs to allow text input");
    
    // Ungrab all keys temporarily
    XUngrabKey(_display, AnyKey, AnyModifier, DefaultRootWindow(_display));
    XSync(_display, False);
    [_pendingUngrabs removeAllObjects];
    
    _grabsSuspended = YES;
    NSLog(@"X11ShortcutManager: Key grabs suspended");
}

- (void)resumeKeyGrabs
{
    if (!_grabsSuspended) {
        NSLog(@"X11ShortcutManager: Key grabs not suspended, nothing to resume");
        return;
    }
    
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot resume key grabs - no X11 display");
        return;
    }
    
    NSLog(@"X11ShortcutManager: Resuming key grabs");
    
    // Re-register all grabbed keys
    Window root = DefaultRootWindow(_display);
    for (NSString *key in _grabbedKeys) {
        NSArray *parts = [key componentsSeparatedByString:@"_"];
        if ([parts count] >= 2) {
            KeyCode keycode = (KeyCode)[[parts objectAtIndex:0] intValue];
            unsigned int modifier = (unsigned int)[[parts objectAtIndex:1] intValue];
            
            XGrabKey(_display, keycode, modifier, root, False, GrabModeAsync, GrabModeAsync);
            
            // Also grab with lock key variants
            if (_numlock_mask) {
                XGrabKey(_display, keycode, modifier | _numlock_mask, root, False, GrabModeAsync, GrabModeAsync);
            }
            if (_capslock_mask) {
                XGrabKey(_display, keycode, modifier | _capslock_mask, root, False, GrabModeAsync, GrabModeAsync);
            }
        }
    }
    XSync(_display, False);
    
    _grabsSuspended = NO;
    NSLog(@"X11ShortcutManager: Key grabs resumed, %lu shortcuts active", (unsigned long)[_grabbedKeys count]);
}

- (BOOL)isShortcutAlreadyTaken:(NSString *)shortcutString
{
    /* The probe ungrabs what it grabbed, so a key still held for the next
       menu has to be released for real first. */
    [self flushPendingUngrabs];
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot check shortcut availability - no X11 display");
        return YES; // Assume taken if we can't check
    }
    
    // Parse the shortcut string (e.g., "ctrl+t", "alt+shift+n")
    NSArray *components = [shortcutString componentsSeparatedByString:@"+"];
    if ([components count] < 2) {
        NSLog(@"X11ShortcutManager: Invalid shortcut format: %@", shortcutString);
        return YES;
    }
    
    // Extract key and modifiers
    NSString *keyString = [components lastObject];
    NSMutableArray *modifierStrings = [NSMutableArray arrayWithArray:components];
    [modifierStrings removeLastObject];
    
    // Convert to X11 formats
    KeySym keysym = [self parseKeyString:keyString];
    if (keysym == NoSymbol) {
        NSLog(@"X11ShortcutManager: Cannot parse key '%@' in shortcut: %@", keyString, shortcutString);
        return YES;
    }
    
    KeyCode keycode = XKeysymToKeycode(_display, keysym);
    if (keycode == 0) {
        NSLog(@"X11ShortcutManager: Cannot convert key '%@' to keycode in shortcut: %@", keyString, shortcutString);
        return YES;
    }
    
    // Convert modifier strings to X11 modifier mask
    unsigned int modifierMask = 0;
    for (NSString *mod in modifierStrings) {
        if ([mod isEqualToString:@"ctrl"]) {
            modifierMask |= ControlMask;
        } else if ([mod isEqualToString:@"alt"]) {
            modifierMask |= Mod1Mask;
        } else if ([mod isEqualToString:@"shift"]) {
            modifierMask |= ShiftMask;
        } else if ([mod isEqualToString:@"cmd"] || [mod isEqualToString:@"super"]) {
            modifierMask |= Mod4Mask;
        }
    }
    
    // Try to temporarily grab the key to see if it's available
    Window root = DefaultRootWindow(_display);
    
    // Set up error handling
    x11_grab_error_occurred = NO;
    int (*oldHandler)(Display *, XErrorEvent *) = XSetErrorHandler(handleX11GrabError);
    
    // Attempt to grab the key
    XGrabKey(_display, keycode, modifierMask, root, False, GrabModeAsync, GrabModeAsync);
    XSync(_display, False);
    
    BOOL isAvailable = !x11_grab_error_occurred;
    
    // If we successfully grabbed it, immediately ungrab it
    if (isAvailable) {
        XUngrabKey(_display, keycode, modifierMask, root);
        // Also ungrab all lock mask variants 
        if (_numlock_mask) {
            XUngrabKey(_display, keycode, modifierMask | _numlock_mask, root);
        }
        if (_capslock_mask) {
            XUngrabKey(_display, keycode, modifierMask | _capslock_mask, root);
        }
        if (_scrolllock_mask) {
            XUngrabKey(_display, keycode, modifierMask | _scrolllock_mask, root);
        }
        XSync(_display, False);
    }
    
    // Restore error handler
    XSetErrorHandler(oldHandler);
    
    return !isAvailable; // Return YES if taken, NO if available
}

- (void)checkShortcutAvailability:(NSArray *)shortcuts
{
    NSLog(@"X11ShortcutManager: Checking availability of %lu shortcuts...", (unsigned long)[shortcuts count]);
    
    NSMutableArray *availableShortcuts = [NSMutableArray array];
    NSMutableArray *takenShortcuts = [NSMutableArray array];
    
    for (NSString *shortcut in shortcuts) {
        if ([self isShortcutAlreadyTaken:shortcut]) {
            [takenShortcuts addObject:shortcut];
        } else {
            [availableShortcuts addObject:shortcut];
        }
    }
    
    NSLog(@"X11ShortcutManager: Shortcut availability results:");
    NSLog(@"X11ShortcutManager: Available (%lu): %@", 
          (unsigned long)[availableShortcuts count], 
          [availableShortcuts componentsJoinedByString:@", "]);
    NSLog(@"X11ShortcutManager: Already taken (%lu): %@", 
          (unsigned long)[takenShortcuts count], 
          [takenShortcuts componentsJoinedByString:@", "]);
}

- (BOOL)isShortcutAlreadyTaken:(KeyCode)keycode modifier:(unsigned int)x11_modifier
{
    /* The probe ungrabs what it grabbed, so a key still held for the next
       menu has to be released for real first. */
    [self flushPendingUngrabs];
    if (!_display) {
        return YES; // Assume taken if we can't check
    }
    
    // Try to temporarily grab the key to see if it's available
    Window root = DefaultRootWindow(_display);
    
    // Set up error handling
    x11_grab_error_occurred = NO;
    int (*oldHandler)(Display *, XErrorEvent *) = XSetErrorHandler(handleX11GrabError);
    
    // Attempt to grab the key - try the base combination first
    BOOL grabbed_successfully = NO;
    
    // Try the basic combination
    XGrabKey(_display, keycode, x11_modifier, root, False, GrabModeAsync, GrabModeAsync);
    XSync(_display, False);
    
    if (!x11_grab_error_occurred) {
        grabbed_successfully = YES;
        XUngrabKey(_display, keycode, x11_modifier, root);
        
        // Try to grab all the lock combinations to see if any are taken
        // If any lock combination is taken, consider the shortcut unavailable
        
        // Test with numlock
        if (_numlock_mask && grabbed_successfully) {
            x11_grab_error_occurred = NO;
            XGrabKey(_display, keycode, x11_modifier | _numlock_mask, root, False, GrabModeAsync, GrabModeAsync);
            XSync(_display, False);
            if (!x11_grab_error_occurred) {
                XUngrabKey(_display, keycode, x11_modifier | _numlock_mask, root);
            } else {
                grabbed_successfully = NO;
            }
        }
        
        // Test with capslock
        if (_capslock_mask && grabbed_successfully) {
            x11_grab_error_occurred = NO;
            XGrabKey(_display, keycode, x11_modifier | _capslock_mask, root, False, GrabModeAsync, GrabModeAsync);
            XSync(_display, False);
            if (!x11_grab_error_occurred) {
                XUngrabKey(_display, keycode, x11_modifier | _capslock_mask, root);
            } else {
                grabbed_successfully = NO;
            }
        }
        
        XSync(_display, False);
    }
    
    // Restore error handler
    XSetErrorHandler(oldHandler);
    
    NSDebugLog(@"X11ShortcutManager: Availability check for keycode=%d modifier=%u: %s", 
          keycode, x11_modifier, grabbed_successfully ? "AVAILABLE" : "TAKEN");
    
    return !grabbed_successfully; // Return YES if taken, NO if available
}

/* Alt+Space is Menu.app's reserved global shortcut for the Action Search box.
   True when the (keycode, modifier) pair is the space key under the Alt/Mod1
   modifier - the X11 form of the Cmd+Space the user presses. */
- (BOOL)isReservedActionSearchShortcut:(KeyCode)keycode modifier:(unsigned int)x11_modifier
{
    if (!_display) return NO;

    KeySym space = XStringToKeysym("space");
    KeyCode spaceCode = (space != NoSymbol) ? XKeysymToKeycode(_display, space) : 0;
    if (spaceCode == 0) return NO;

    /* The command key maps to Alt (Mod1); the reserved combo is Alt+space.
       Ignore lock-key bits when comparing the modifier state. */
    unsigned int mod = x11_modifier & ~(_numlock_mask | _capslock_mask | _scrolllock_mask);
    return (keycode == spaceCode && (mod & Mod1Mask) != 0);
}

#pragma mark - Private Methods

- (NSUInteger)getSwappedModifierMask:(NSUInteger)modifierMask
{
    NSUInteger swappedMask = modifierMask;
    
    // Check if we have Ctrl or Alt, and swap them
    BOOL hasCtrl = (modifierMask & NSControlKeyMask) != 0;
    BOOL hasAlt = (modifierMask & NSAlternateKeyMask) != 0;
    
    if (hasCtrl || hasAlt) {
        // Remove both Ctrl and Alt
        swappedMask &= ~(NSControlKeyMask | NSAlternateKeyMask);
        
        // Add them back swapped
        if (hasCtrl) {
            swappedMask |= NSAlternateKeyMask;  // Ctrl becomes Alt
        }
        if (hasAlt) {
            swappedMask |= NSControlKeyMask;    // Alt becomes Ctrl
        }
    }
    
    return swappedMask;
}

- (BOOL)registerSingleShortcut:(KeyCode)keycode 
                      modifier:(unsigned int)x11_modifier 
                   menuItemKey:(NSString *)menuItemKey 
                shortcutString:(NSString *)shortcutString
{
    /* Alt+Space (Action Search) is reserved for Menu.app itself.  No app menu
       may claim it - otherwise the desktop's menu (or any Control/Command
       shortcut that maps to Alt+key) steals the global Action Search grab and
       Alt+Space stops opening the search box. */
    if ([self isReservedActionSearchShortcut:keycode modifier:x11_modifier]) {
        NSDebugLog(@"X11ShortcutManager: Refusing %@ - Alt+Space is reserved for Action Search",
              shortcutString);
        return NO;
    }

    /* The grab itself says whether another program holds the shortcut, so
       there is no separate trial grab.  Tried twice: the old ungrab from a
       window switch may not have reached the X server yet. */
    if (![self grabX11Key:keycode modifier:x11_modifier]) {
        XSync(_display, False);
        if (![self grabX11Key:keycode modifier:x11_modifier]) {
            NSDebugLog(@"X11ShortcutManager: Shortcut %@ is already taken - skipping", shortcutString);
            return NO;
        }
    }
    
    // Store the mapping from keycode+modifier to menu item
    NSString *keycodeModifierKey = [NSString stringWithFormat:@"%d_%u", keycode, x11_modifier];
    [_shortcutToMenuItemMap setObject:menuItemKey forKey:keycodeModifierKey];
    [_grabbedKeys setObject:menuItemKey forKey:keycodeModifierKey];
    [_registeredShortcuts addObject:shortcutString];
    
    NSDebugLog(@"X11ShortcutManager: Successfully registered shortcut: %@ (keycode=%d, modifier=%u)", 
          shortcutString, keycode, x11_modifier);
    
    return YES;
}

- (NSString *)createShortcutStringFromKey:(NSString *)key modifiers:(NSUInteger)modifiers
{
    if ([key length] == 0) {
        return nil;
    }
    
    NSMutableArray *modifierStrings = [NSMutableArray array];
    
    // Convert modifier mask to string components
    if (modifiers & NSControlKeyMask) {
        [modifierStrings addObject:@"ctrl"];
    }
    if (modifiers & NSAlternateKeyMask) {
        [modifierStrings addObject:@"alt"];
    }
    if (modifiers & NSShiftKeyMask) {
        [modifierStrings addObject:@"shift"];
    }
    if (modifiers & NSCommandKeyMask) {
        [modifierStrings addObject:@"cmd"];
    }
    
    // Convert key to the format used in the GlobalShortcuts defaults
    NSString *normalizedKey = [self normalizeKeyForGlobalShortcut:key];
    if (!normalizedKey) {
        return nil;
    }
    
    if ([modifierStrings count] > 0) {
        return [NSString stringWithFormat:@"%@+%@", 
               [modifierStrings componentsJoinedByString:@"+"], normalizedKey];
    } else {
        return normalizedKey;
    }
}

- (NSString *)normalizeKeyForGlobalShortcut:(NSString *)key
{
    if ([key length] == 0) {
        return nil;
    }
    
    // Convert special key codes back to readable format
    if ([key isEqualToString:@"\r"]) {
        return @"Return";
    } else if ([key isEqualToString:@"\t"]) {
        return @"Tab";
    } else if ([key isEqualToString:@" "]) {
        return @"space";
    } else if ([key isEqualToString:@"\033"]) {
        return @"Escape";
    } else if ([key isEqualToString:@"\b"]) {
        return @"BackSpace";
    } else if ([key isEqualToString:@"\177"]) {
        return @"Delete";
    } else if ([key length] == 1) {
        // For single characters, use lowercase (X11 expects lowercase letters with modifiers)
        return [key lowercaseString];
    }
    
    // For function keys and other special keys, return as-is
    return key;
}

- (KeySym)parseKeyString:(NSString *)keyStr
{
    return [DBusMenuShortcutParser keysymForKeyEquivalent:keyStr];
}

- (unsigned int)convertToX11Modifier:(NSUInteger)modifierMask
{
    unsigned int x11_modifier = 0;
    
    if (modifierMask & NSControlKeyMask) {
        x11_modifier |= ControlMask;
    }
    if (modifierMask & NSAlternateKeyMask) {
        x11_modifier |= (_alt_mask != 0) ? _alt_mask : Mod1Mask;  // Use detected Alt mask if available
    }
    if (modifierMask & NSShiftKeyMask) {
        x11_modifier |= ShiftMask;
    }
    if (modifierMask & NSCommandKeyMask) {
        x11_modifier |= (_super_mask != 0) ? _super_mask : Mod4Mask;  // Use detected Super/Cmd mask if available
    }
    
    return x11_modifier;
}

/* The modifier masks one shortcut is grabbed under: the shortcut's own
   modifiers with every combination of the lock keys, which X counts as
   modifiers too.  Answers how many it put into `masks` (at most 8). */
- (int)lockCombinationsOf:(unsigned int)modifier into:(unsigned int *)masks
{
    unsigned int locks[3] = { _numlock_mask, _capslock_mask, _scrolllock_mask };
    int count = 0;
    for (unsigned int combination = 0; combination < 8; combination++) {
        unsigned int mask = modifier;
        BOOL missing = NO;
        for (int lock = 0; lock < 3; lock++) {
            if (combination & (1u << lock)) {
                if (locks[lock] == 0) {
                    missing = YES;
                    break;
                }
                mask |= locks[lock];
            }
        }
        if (!missing) {
            masks[count++] = mask;
        }
    }
    return count;
}

- (void)beginGrabBatch
{
    if (!_display || _grabBatchDepth++ > 0) {
        return;
    }
    refused_grab_count = 0;
    refused_grabs_overflowed = NO;
    grab_batch_display = _display;
    /* Installed for the whole batch: the event thread may read a refusal
       off the connection before endGrabBatch does, and must hand it here. */
    _batchOldErrorHandler = XSetErrorHandler(handleX11GrabError);
}

- (void)endGrabBatch
{
    if (!_display || _grabBatchDepth == 0 || --_grabBatchDepth > 0) {
        return;
    }

    if ([_batchGrabs count] > 0) {
        XSync(_display, False);
    }

    NSMutableSet *refused = [NSMutableSet set];
    for (NSArray *grab in _batchGrabs) {
        unsigned long first = [[grab objectAtIndex:0] unsignedLongValue];
        unsigned long last = [[grab objectAtIndex:1] unsignedLongValue];
        BOOL wasRefused = refused_grabs_overflowed;
        for (int i = 0; i < refused_grab_count && !wasRefused; i++) {
            wasRefused = refused_grab_serials[i] >= first && refused_grab_serials[i] <= last;
        }
        if (wasRefused) {
            [refused addObject:[grab objectAtIndex:2]];
        }
    }
    [_batchGrabs removeAllObjects];

    if ([refused count] > 0) {
        /* Taken by another program: let go of the combinations that were
           ours, so no half of the shortcut stays grabbed, and forget it. */
        Window root = DefaultRootWindow(_display);
        for (NSString *key in refused) {
            NSArray *parts = [key componentsSeparatedByString:@"_"];
            KeyCode keycode = (KeyCode)[[parts objectAtIndex:0] intValue];
            unsigned int masks[8];
            int count = [self lockCombinationsOf:(unsigned int)[[parts objectAtIndex:1] intValue]
                                            into:masks];
            for (int i = 0; i < count; i++) {
                XUngrabKey(_display, keycode, masks[i], root);
            }
            [_grabbedKeys removeObjectForKey:key];
            [_shortcutToMenuItemMap removeObjectForKey:key];
            NSDebugLog(@"X11ShortcutManager: Shortcut %@ is already taken - skipping", key);
        }
        XSync(_display, False);
    }

    XSetErrorHandler(_batchOldErrorHandler);
    grab_batch_display = NULL;
}

/* Releases the keys no menu took over.  An ungrab never fails, so no
 * round trip is needed. */
- (void)flushPendingUngrabs
{
    _ungrabFlushScheduled = NO;
    if (!_display || [_pendingUngrabs count] == 0) {
        [_pendingUngrabs removeAllObjects];
        return;
    }

    Window root = DefaultRootWindow(_display);
    for (NSString *key in _pendingUngrabs) {
        NSArray *parts = [key componentsSeparatedByString:@"_"];
        if ([parts count] < 2) {
            continue;
        }
        KeyCode keycode = (KeyCode)[[parts objectAtIndex:0] intValue];
        unsigned int masks[8];
        int count = [self lockCombinationsOf:(unsigned int)[[parts objectAtIndex:1] intValue]
                                        into:masks];
        for (int i = 0; i < count; i++) {
            XUngrabKey(_display, keycode, masks[i], root);
        }
    }
    [_pendingUngrabs removeAllObjects];
    XFlush(_display);
}

- (BOOL)grabX11Key:(KeyCode)keycode modifier:(unsigned int)modifier
{
    if (!_display) {
        return NO;
    }
    
    // Don't grab keys while suspended (e.g., during text input in search popup)
    if (_grabsSuspended) {
        NSLog(@"X11ShortcutManager: Key grab skipped - grabs are suspended");
        return YES;  // Return YES so registration continues, will be grabbed on resume
    }

    /* Still ours from the menu shown before: keep it instead of an ungrab
       and a new grab. */
    NSString *grabKey = [NSString stringWithFormat:@"%d_%u", keycode, modifier];
    if ([_pendingUngrabs containsObject:grabKey]) {
        [_pendingUngrabs removeObject:grabKey];
        return YES;
    }

    Window root = DefaultRootWindow(_display);
    unsigned int masks[8];
    int count = [self lockCombinationsOf:modifier into:masks];

    if (_grabBatchDepth > 0) {
        /* Taken to be ours; endGrabBatch takes back what the server
           refused. */
        unsigned long first = NextRequest(_display);
        for (int i = 0; i < count; i++) {
            XGrabKey(_display, keycode, masks[i], root, False, GrabModeAsync, GrabModeAsync);
        }
        [_batchGrabs addObject:@[@(first), @(NextRequest(_display) - 1), grabKey]];
        return YES;
    }

    /* All grabs go out together and one round trip collects any refusal:
       a key another program holds answers BadAccess for that grab.  Every
       app switch grabs all the shortcuts of the new menu, and a round trip
       per grab made that hundreds of them. */
    x11_grab_error_occurred = NO;
    int (*oldHandler)(Display *, XErrorEvent *) = XSetErrorHandler(handleX11GrabError);
    for (int i = 0; i < count; i++) {
        XGrabKey(_display, keycode, masks[i], root, False, GrabModeAsync, GrabModeAsync);
    }
    XSync(_display, False);
    BOOL success = !x11_grab_error_occurred;
    if (!success) {
        /* Taken by someone else: let go of the combinations that were ours,
           so no half of the shortcut stays grabbed.  An ungrab only ever
           releases this connection's own grabs. */
        for (int i = 0; i < count; i++) {
            XUngrabKey(_display, keycode, masks[i], root);
        }
        XSync(_display, False);
    }
    XSetErrorHandler(oldHandler);
    
    NSDebugLog(@"X11ShortcutManager: Key grab result for keycode=%d modifier=0x%x: %s", 
          keycode, modifier, success ? "SUCCESS" : "FAILED");
    return success;
}

- (void)startX11EventMonitoring
{
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot start X11 event monitoring - no display");
        return;
    }
    
    if (_eventMonitorThread && !_shouldStopEventMonitoring) {
        NSLog(@"X11ShortcutManager: Event monitoring already running");
        return;
    }
    
    // Select KeyPress events on the root window - THIS IS CRITICAL!
    // Without this, XGrabKey won't deliver events to us
    Window root = DefaultRootWindow(_display);
    
    // Use KeyPressMask, KeyReleaseMask and also StructureNotifyMask for
    // better event handling.  KeyReleaseMask is needed for XF86 keys that
    // distinguish short from long press (e.g. the power key).
    XSelectInput(_display, root, KeyPressMask | KeyReleaseMask | StructureNotifyMask);
    XSync(_display, False);
    
    // Make sure the X11 connection is flushed
    XFlush(_display);
    
    NSLog(@"X11ShortcutManager: Selected KeyPress events on root window (window ID: %lu)", root);
    
    // Start the event monitoring thread
    _shouldStopEventMonitoring = NO;
    _eventMonitorThread = [[NSThread alloc] initWithTarget:self
                                                  selector:@selector(eventMonitorThreadMain)
                                                    object:nil];
    [_eventMonitorThread start];
    
    NSLog(@"X11ShortcutManager: Started X11 event monitoring thread");
}

- (void)eventMonitorThreadMain
{
    @autoreleasepool {
        NSLog(@"X11ShortcutManager: Event monitoring thread started");
        
        int x11Fd = ConnectionNumber(_display);
        
        while (!_shouldStopEventMonitoring && _display) {
            /* One pool per pass, not one for the whole loop: this thread runs
               until the session ends, so a pool around the loop would hold
               everything autoreleased for every key event for as long. */
            @autoreleasepool {
                @try {
                    /* Wait on the socket only while Xlib has no event queued.
                       The main thread grabs and syncs on this same connection
                       (XInitThreads makes that safe), and its XSync reads
                       whatever the server sent meanwhile, a key press
                       included, into Xlib's queue: the socket then has
                       nothing new, select() would not wake for that key, and
                       the shortcut did nothing. */
                    if (XEventsQueued(_display, QueuedAlready) == 0) {
                        fd_set readfds;
                        FD_ZERO(&readfds);
                        FD_SET(x11Fd, &readfds);
                        struct timeval timeout;
                        timeout.tv_sec = 1;
                        timeout.tv_usec = 0;

                        int selectResult = select(x11Fd + 1, &readfds, NULL, NULL, &timeout);
                        if (selectResult < 0) {
                            if (errno == EINTR) continue;
                            NSLog(@"X11ShortcutManager: select() error: %s", strerror(errno));
                            usleep(100000);
                            continue;
                        }
                    }
                    if (_shouldStopEventMonitoring) {
                        continue;
                    }
                
                    // Process all pending X11 events
                    while (XPending(_display) && !_shouldStopEventMonitoring) {
                        @try {
                            XEvent event;
                            XNextEvent(_display, &event);
                        
                            if (event.type == KeyPress) {
                                XKeyEvent *keyEvent = &event.xkey;
                            
                                // Filter out lock key masks so NumLock/CapsLock do not break matching
                                unsigned int filteredState = keyEvent->state;
                                filteredState &= ~(_numlock_mask | _capslock_mask | _scrolllock_mask);
                            
                                KeySym ks = XkbKeycodeToKeysym(_display, keyEvent->keycode, 0, 0);
                                const char *ksname = ks != NoSymbol ? XKeysymToString(ks) : "(none)";
                                /* Runtime-gated: this fires for EVERY grabbed key
                                 * event, including autorepeat floods; an
                                 * unconditional NSLog here turned key repeats into
                                 * a log-I/O burn. */
                                NSDebugLLog(@"gwcomp", @"X11ShortcutManager: KeyPress event - keycode=%d, keysym=%s, state=%u (filtered from %u), window=%lu",
                                      keyEvent->keycode, ksname, filteredState, keyEvent->state, keyEvent->window);
                            
                                // Create key for lookup using the filtered state (no swapping needed)
                                NSString *keycodeModifierKey = [NSString stringWithFormat:@"%d_%u", 
                                                              keyEvent->keycode, filteredState];
                            
                                /* Alt+Space always opens the Action Search - even if an app
                                   menu managed to claim the grab, dispatch toggleSearch:
                                   directly.  This is Menu.app's own reserved global key. */
                                if ([self isReservedActionSearchShortcut:keyEvent->keycode
                                                                 modifier:filteredState]) {
                                    NSDebugLog(@"X11ShortcutManager: Reserved Alt+Space - opening Action Search");
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                        [[ActionSearchController sharedController] toggleSearch:nil];
                                    });
                                    continue;
                                }
                            
                                // Find the menu item for this shortcut
                                NSString *menuItemKey = [_grabbedKeys objectForKey:keycodeModifierKey];
                                if (menuItemKey) {
                                    NSDebugLLog(@"gwcomp", @"X11ShortcutManager: Found matching shortcut for key: %@", keycodeModifierKey);
                                    // Trigger the menu action on the main thread
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                        [self triggerMenuActionForKey:menuItemKey];
                                    });
                                } else if (ks != NoSymbol && [_xf86Actions count] > 0) {
                                    // Check XF86 special keys (volume, brightness, etc.)
                                    NSNumber *ksNum = @((unsigned long)ks);
                                    NSDictionary *action = [_xf86Actions objectForKey:ksNum];
                                    if (action) {
                                        NSDebugLLog(@"gwcomp", @"X11ShortcutManager: Found XF86 key action for keysym 0x%lx (%s)", (unsigned long)ks, ksname);
                                        dispatch_async(dispatch_get_main_queue(), ^{
                                            [self triggerXF86Action:action];
                                        });
                                    } else {
                                        NSDebugLog(@"X11ShortcutManager: No matching shortcut found for key: %@", keycodeModifierKey);
                                    }
                                } else {
                                    NSDebugLog(@"X11ShortcutManager: No matching shortcut found for key: %@", keycodeModifierKey);
                                }
                            } else if (event.type == KeyRelease) {
                                // Dispatch XF86 key release actions (e.g. power key
                                // short/long-press detection needs the release event).
                                XKeyEvent *keyEvent = &event.xkey;
                                KeySym ks = XkbKeycodeToKeysym(_display, keyEvent->keycode, 0, 0);
                                if (ks != NoSymbol && [_xf86ReleaseActions count] > 0) {
                                    NSNumber *ksNum = @((unsigned long)ks);
                                    NSDictionary *action = [_xf86ReleaseActions objectForKey:ksNum];
                                    if (action) {
                                        NSDebugLLog(@"gwcomp", @"X11ShortcutManager: Found XF86 key release action for keysym 0x%lx (%s)", (unsigned long)ks, XKeysymToString(ks));
                                        dispatch_async(dispatch_get_main_queue(), ^{
                                            [self triggerXF86Action:action];
                                        });
                                    }
                                }
                            }
                        }
                        @catch (NSException *exception) {
                            NSLog(@"X11ShortcutManager: Exception processing X11 event: %@", exception);
                        }
                    }
                }
                @catch (NSException *exception) {
                    NSLog(@"X11ShortcutManager: Critical exception in event monitoring thread: %@", exception);
                    // Sleep on critical errors to prevent rapid error loops
                    usleep(500000); // 500ms
                }
                @catch (...) {
                    NSLog(@"X11ShortcutManager: Unknown exception in event monitoring thread");
                    usleep(500000); // 500ms
                }
            }
        }
    }
    
    NSLog(@"X11ShortcutManager: Event monitoring thread terminated");
}

- (void)triggerMenuActionForKey:(NSString *)menuItemKey
{
    /* The menu bar highlights the title of the menu the item is in. */
    NSMenuItem *chosen = [_menuItemKeyToItem objectForKey:menuItemKey];
    if (chosen != nil) {
        [[NSNotificationCenter defaultCenter] postNotificationName:MenuShortcutDidChooseItemNotification
                                                            object:chosen];
    }

    // Find the menu item using the stored mappings
    NSString *serviceName = [_menuItemToServiceMap objectForKey:menuItemKey];
    NSString *objectPath = [_menuItemToObjectPathMap objectForKey:menuItemKey];
    id connectionOrTarget = [_menuItemToConnectionMap objectForKey:menuItemKey];
    NSNumber *tagNumber = [_menuItemKeyToTag objectForKey:menuItemKey];
    NSString *actionName = [_menuItemToActionNameMap objectForKey:menuItemKey];
    
    // Check if this is a direct action (target/action pattern)
    if (connectionOrTarget && ![connectionOrTarget isKindOfClass:[GNUDBusConnection class]]) {
        // This is a direct target/action call
        id target = connectionOrTarget;
        SEL action = NSSelectorFromString(objectPath); // objectPath stores the selector string
        
        NSLog(@"X11ShortcutManager: Triggering direct action %@ on target %@", objectPath, [target class]);
        
        if ([target respondsToSelector:action]) {
            // We need to create a temporary menu item to pass the window ID
            NSMenuItem *tempMenuItem = [[NSMenuItem alloc] initWithTitle:@"Close" action:action keyEquivalent:@""];
            // The window ID should be stored in the service name field for direct actions
            NSNumber *windowId = [NSNumber numberWithUnsignedLong:(unsigned long)[serviceName longLongValue]];
            [tempMenuItem setRepresentedObject:windowId];
            
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [target performSelector:action withObject:tempMenuItem];
#pragma clang diagnostic pop
            NSLog(@"X11ShortcutManager: Direct action succeeded");
        } else {
            NSLog(@"X11ShortcutManager: ERROR: Target %@ does not respond to selector %@", [target class], objectPath);
        }
        return;
    }
    
    // Continue with DBus handling for regular menu items
    GNUDBusConnection *dbusConnection = (GNUDBusConnection *)connectionOrTarget;
    
    if (!serviceName || !objectPath || !dbusConnection || !tagNumber) {
        NSLog(@"X11ShortcutManager: ERROR: Missing DBus info for shortcut trigger (service=%@, path=%@, tag=%@)", 
              serviceName, objectPath, tagNumber);
        return;
    }
    
    int menuItemId = [tagNumber intValue] & 0xFFFF;  // Tag encodes (modBits << 16) | itemId - extract only the item ID
    NSLog(@"X11ShortcutManager: Shortcut triggered for menu item ID=%d (service=%@, path=%@)", 
          menuItemId, serviceName, objectPath);
    
    // Try GTK Actions protocol first (modern apps like gedit)
    if (actionName && [self tryGTKAction:actionName 
                             serviceName:serviceName 
                              objectPath:objectPath 
                          dbusConnection:dbusConnection]) {
        NSLog(@"X11ShortcutManager: GTK Actions activation succeeded for action: %@", actionName);
        return;
    }
    
    // Fallback to Unity DBus menu protocol (older apps)
    if ([self tryUnityDBusMenu:menuItemId 
                   serviceName:serviceName 
                    objectPath:objectPath 
                dbusConnection:dbusConnection]) {
        NSLog(@"X11ShortcutManager: Unity DBus menu activation succeeded for menu item ID: %d", menuItemId);
        return;
    }
    
    NSLog(@"X11ShortcutManager: ERROR: Both GTK Actions and Unity DBus menu protocols failed");
}

- (BOOL)tryGTKAction:(NSString *)actionName
         serviceName:(NSString *)serviceName
          objectPath:(NSString *)objectPath
      dbusConnection:(GNUDBusConnection *)dbusConnection
{
    if (!actionName) {
        return NO;
    }
    
    /* The same target a click on the item reaches (GTKActionHandler): the
       stored path is the menu's, where GTK exports no actions of its own. */
    NSString *menuPath = objectPath;
    NSString *applicationPath = nil;
    NSString *windowPath = nil;
    unsigned long activeWindowId = [[WindowMonitor sharedMonitor] currentActiveWindow];
    if (activeWindowId != 0) {
        NSString *freshBusName = [MenuUtils getWindowProperty:activeWindowId
                                                     atomName:@"_GTK_UNIQUE_BUS_NAME"];
        if ([freshBusName length] > 0) {
            serviceName = freshBusName;
        }
        NSString *freshMenuPath = [MenuUtils getWindowProperty:activeWindowId
                                                      atomName:@"_GTK_MENUBAR_OBJECT_PATH"];
        if ([freshMenuPath length] > 0) {
            menuPath = freshMenuPath;
        }
        applicationPath = [MenuUtils getWindowProperty:activeWindowId
                                              atomName:@"_GTK_APPLICATION_OBJECT_PATH"];
        windowPath = [MenuUtils getWindowProperty:activeWindowId
                                         atomName:@"_GTK_WINDOW_OBJECT_PATH"];
    }
    NSString *actualActionName = nil;
    NSString *actualObjectPath = nil;
    GTKActionTargetResolve(actionName, menuPath, applicationPath, windowPath,
                           &actualActionName, &actualObjectPath);

    // Prepare platform data for focus/activation context
    NSMutableDictionary *platformData = [NSMutableDictionary dictionary];
    [platformData setObject:@"" forKey:@"desktop-startup-id"];
    
    // Use empty parameter list for most actions
    NSArray *parameter = [NSArray array];
    
    // Call Activate method on org.gtk.Actions interface
    NSLog(@"X11ShortcutManager: Attempting GTK Activate: action='%@' on service=%@ path=%@", 
          actualActionName, serviceName, actualObjectPath);
    
    id result = [dbusConnection callGTKActivateMethod:actualActionName
                                            parameter:parameter
                                         platformData:platformData
                                            onService:serviceName
                                           objectPath:actualObjectPath];
    
    return result != nil;
}

- (BOOL)tryUnityDBusMenu:(int)menuItemId
             serviceName:(NSString *)serviceName
              objectPath:(NSString *)objectPath
          dbusConnection:(GNUDBusConnection *)dbusConnection
{
    // Send Event method call to activate the menu item using Unity protocol
    NSArray *arguments = [NSArray arrayWithObjects:
                         [NSNumber numberWithInt:menuItemId],   // menu item ID
                         @"clicked",                            // event type
                         @"",                                  // event data (empty)
                         [NSNumber numberWithUnsignedInt:0],    // timestamp
                         nil];
    
    NSLog(@"X11ShortcutManager: Attempting Unity DBus menu Event: ID=%d on service=%@ path=%@", 
          menuItemId, serviceName, objectPath);
    
    id result = [dbusConnection callMethod:@"Event"
                                 onService:serviceName
                                objectPath:objectPath
                                 interface:@"com.canonical.dbusmenu"
                                 arguments:arguments];
    
    return result != nil;
}

- (void)detectLockMasks
{
    if (!_display) {
        return;
    }
    
    XModifierKeymap *modmap;
    KeyCode nlock, slock;
    static int mask_table[8] = {
        ShiftMask, LockMask, ControlMask, Mod1Mask,
        Mod2Mask, Mod3Mask, Mod4Mask, Mod5Mask
    };
    
    // Initialize masks to zero
    _numlock_mask = 0;
    _scrolllock_mask = 0;
    _capslock_mask = LockMask;  // CapsLock is typically LockMask
    _alt_mask = 0;
    _super_mask = 0;

    nlock = XKeysymToKeycode(_display, XK_Num_Lock);
    slock = XKeysymToKeycode(_display, XK_Scroll_Lock);

    modmap = XGetModifierMapping(_display);

    if (modmap != NULL && modmap->max_keypermod > 0) {
        for (int i = 0; i < 8 * modmap->max_keypermod; i++) {
            KeyCode kc = modmap->modifiermap[i];
            unsigned int mask = mask_table[i / modmap->max_keypermod];

            if (kc == nlock && nlock != 0)
                _numlock_mask = mask;
            else if (kc == slock && slock != 0)
                _scrolllock_mask = mask;
            else if (kc != 0) {
                // Try to detect Alt and Super by looking up keysym for the keycode
                KeySym ks = XkbKeycodeToKeysym(_display, kc, 0, 0);
                if (ks == XK_Alt_L || ks == XK_Alt_R) {
                    _alt_mask = mask;
                } else if (ks == XK_Super_L || ks == XK_Super_R) {
                    _super_mask = mask;
                }
            }
        }
    }

    if (modmap)
        XFreeModifiermap(modmap);

    NSLog(@"X11ShortcutManager: Detected lock masks - NumLock: 0x%x, CapsLock: 0x%x, ScrollLock: 0x%x, Alt: 0x%x, Super: 0x%x",
          _numlock_mask, _capslock_mask, _scrolllock_mask, _alt_mask, _super_mask);
}

- (BOOL)registerDirectShortcutForMenuItem:(NSMenuItem *)menuItem
                                   target:(id)target
                                   action:(SEL)action
{
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot register direct shortcut - no X11 display");
        return NO;
    }

    NSString *keyEquivalent = [menuItem keyEquivalent];
    NSUInteger modifierMask = [menuItem keyEquivalentModifierMask];

    if ([keyEquivalent length] == 0 || modifierMask == 0) {
        NSLog(@"X11ShortcutManager: Cannot register direct shortcut - no key equivalent or modifier");
        return NO;
    }

    // Create a stable key for direct shortcuts using window ID, title, and key
    NSNumber *windowId = [menuItem representedObject];
    NSString *windowIdString = windowId ? [windowId stringValue] : @"0";
    NSString *menuItemKey = [NSString stringWithFormat:@"direct_%@_%@_%@", 
                            windowIdString,
                            [menuItem title] ?: @"untitled",
                            [menuItem keyEquivalent] ?: @"none"];

    [_menuItemToServiceMap setObject:windowIdString forKey:menuItemKey]; // Store window ID
    [_menuItemToObjectPathMap setObject:NSStringFromSelector(action) forKey:menuItemKey]; // Store action selector
    [_menuItemToConnectionMap setObject:target forKey:menuItemKey]; // Store target

    // Convert key to X11 KeySym and KeyCode
    KeySym keysym = [self parseKeyString:keyEquivalent];
    if (keysym == NoSymbol) {
        NSLog(@"X11ShortcutManager: Failed to convert key '%@' to X11 KeySym", keyEquivalent);
        return NO;
    }

    KeyCode keycode = XKeysymToKeycode(_display, keysym);
    if (keycode == 0) {
        NSLog(@"X11ShortcutManager: Failed to convert KeySym to KeyCode for '%@'", keyEquivalent);
        return NO;
    }

    unsigned int x11_modifier = [self convertToX11Modifier:modifierMask];

    NSDebugLog(@"X11ShortcutManager: Registering direct shortcut %@ with modifier 0x%x (keycode %d) for window %@",
          keyEquivalent, x11_modifier, keycode, windowIdString);

    BOOL anyRegistered = NO;

    // Try primary modifier first
    if ([self grabX11Key:keycode modifier:x11_modifier]) {
        // Store the mapping for later lookup using the same format as existing shortcuts
        NSString *keycodeModifierKey = [NSString stringWithFormat:@"%d_%u", keycode, x11_modifier];
        [_shortcutToMenuItemMap setObject:menuItemKey forKey:keycodeModifierKey];
        [_grabbedKeys setObject:menuItemKey forKey:keycodeModifierKey];
        NSDebugLog(@"X11ShortcutManager: Successfully registered direct shortcut for %@ (modifier 0x%x)", keyEquivalent, x11_modifier);
        anyRegistered = YES;
    } else {
        NSLog(@"X11ShortcutManager: Failed to grab X11 key for direct shortcut %@ with modifier 0x%x", keyEquivalent, x11_modifier);
    }

    // If the requested modifier was Command (Super), also attempt an Alt fallback (many environments use Alt for menus)
    if ((modifierMask & NSCommandKeyMask)) {
        NSUInteger altModifierMask = (modifierMask & ~NSCommandKeyMask) | NSAlternateKeyMask;
        unsigned int altX11Modifier = [self convertToX11Modifier:altModifierMask];

        NSDebugLog(@"X11ShortcutManager: Attempting Alt fallback for direct shortcut %@ with modifier 0x%x", keyEquivalent, altX11Modifier);
        if ([self grabX11Key:keycode modifier:altX11Modifier]) {
            NSString *altKeycodeModifierKey = [NSString stringWithFormat:@"%d_%u", keycode, altX11Modifier];
            [_shortcutToMenuItemMap setObject:menuItemKey forKey:altKeycodeModifierKey];
            [_grabbedKeys setObject:menuItemKey forKey:altKeycodeModifierKey];
            NSDebugLog(@"X11ShortcutManager: Successfully registered direct shortcut for %@ (Alt fallback, modifier 0x%x)", keyEquivalent, altX11Modifier);
            anyRegistered = YES;
        } else {
            NSLog(@"X11ShortcutManager: Alt fallback failed to grab X11 key for direct shortcut %@", keyEquivalent);
        }
    }

    if (!anyRegistered) {
        // Nothing worked - return failure
        return NO;
    }

    // Debug: Check the state after registration
    NSDebugLog(@"X11ShortcutManager: After registration - _grabbedKeys count: %lu, _eventMonitorThread: %@", 
          (unsigned long)[_grabbedKeys count], _eventMonitorThread ? @"EXISTS" : @"nil");

    // Start X11 event monitoring if this is the first shortcut
    if ([_grabbedKeys count] > 0 && !_eventMonitorThread) {
        NSLog(@"X11ShortcutManager: Starting event monitoring for direct shortcuts - have %lu grabbed keys", 
              (unsigned long)[_grabbedKeys count]);
        [self startX11EventMonitoring];
    } else {
        NSDebugLog(@"X11ShortcutManager: Not starting event monitoring - count: %lu, thread: %@", 
              (unsigned long)[_grabbedKeys count], _eventMonitorThread ? @"EXISTS" : @"nil");
    }

    // Success - we registered at least one shortcut
    return YES;
}

/* Like registerDirectShortcutForMenuItem:, for the shortcuts of the frontmost
 * application's own menu: the grab is released by unregisterNonDirectShortcuts
 * when another application comes to the front.  identifier tells apart items
 * with the same key in different windows or menus. */
- (BOOL)registerAppShortcutForMenuItem:(NSMenuItem *)menuItem
                           target:(id)target
                           action:(SEL)action
                       identifier:(NSString *)identifier
{
    return [self registerShortcutForMenuItem:menuItem target:target action:action
                                  identifier:identifier kind:@"app"];
}

- (BOOL)registerAddedMenuShortcutForMenuItem:(NSMenuItem *)menuItem
                                      target:(id)target
                                      action:(SEL)action
                                  identifier:(NSString *)identifier
{
    return [self registerShortcutForMenuItem:menuItem target:target action:action
                                  identifier:identifier kind:@"added"];
}

- (BOOL)registerShortcutForMenuItem:(NSMenuItem *)menuItem
                             target:(id)target
                             action:(SEL)action
                         identifier:(NSString *)identifier
                               kind:(NSString *)kind
{
    if (!_display) {
        NSLog(@"X11ShortcutManager: Cannot register app shortcut - no X11 display");
        return NO;
    }

    NSString *keyEquivalent = [menuItem keyEquivalent];
    NSUInteger modifierMask = [menuItem keyEquivalentModifierMask];

    if ([keyEquivalent length] == 0 || modifierMask == 0) {
        NSLog(@"X11ShortcutManager: Cannot register app shortcut - no key equivalent or modifier");
        return NO;
    }

    // Create a stable key for app shortcuts using window ID, title, and key
    NSString *windowIdString = @"0";
    /* Not a "direct_" key: these grabs belong to one application and are
       dropped on an app switch, then made again for the next one. */
    NSString *menuItemKey = [NSString stringWithFormat:@"%@_%@_%@", kind, identifier ?: @"", [menuItem keyEquivalent] ?: @"none"];

    [_menuItemToServiceMap setObject:windowIdString forKey:menuItemKey]; // Store window ID
    [_menuItemToObjectPathMap setObject:NSStringFromSelector(action) forKey:menuItemKey]; // Store action selector
    [_menuItemToConnectionMap setObject:target forKey:menuItemKey]; // Store target

    // Convert key to X11 KeySym and KeyCode
    KeySym keysym = [self parseKeyString:keyEquivalent];
    if (keysym == NoSymbol) {
        NSLog(@"X11ShortcutManager: Failed to convert key '%@' to X11 KeySym", keyEquivalent);
        return NO;
    }

    KeyCode keycode = XKeysymToKeycode(_display, keysym);
    if (keycode == 0) {
        NSLog(@"X11ShortcutManager: Failed to convert KeySym to KeyCode for '%@'", keyEquivalent);
        return NO;
    }

    unsigned int x11_modifier = [self convertToX11Modifier:modifierMask];

    NSDebugLog(@"X11ShortcutManager: Registering app shortcut %@ with modifier 0x%x (keycode %d) for window %@",
          keyEquivalent, x11_modifier, keycode, windowIdString);

    BOOL anyRegistered = NO;

    // Try primary modifier first
    if ([self grabX11Key:keycode modifier:x11_modifier]) {
        // Store the mapping for later lookup using the same format as existing shortcuts
        NSString *keycodeModifierKey = [NSString stringWithFormat:@"%d_%u", keycode, x11_modifier];
        [_shortcutToMenuItemMap setObject:menuItemKey forKey:keycodeModifierKey];
        [_grabbedKeys setObject:menuItemKey forKey:keycodeModifierKey];
        NSDebugLog(@"X11ShortcutManager: Successfully registered app shortcut for %@ (modifier 0x%x)", keyEquivalent, x11_modifier);
        anyRegistered = YES;
    } else {
        NSLog(@"X11ShortcutManager: Failed to grab X11 key for app shortcut %@ with modifier 0x%x", keyEquivalent, x11_modifier);
    }

    // If the requested modifier was Command (Super), also attempt an Alt fallback (many environments use Alt for menus)
    if ((modifierMask & NSCommandKeyMask)) {
        NSUInteger altModifierMask = (modifierMask & ~NSCommandKeyMask) | NSAlternateKeyMask;
        unsigned int altX11Modifier = [self convertToX11Modifier:altModifierMask];

        NSDebugLog(@"X11ShortcutManager: Attempting Alt fallback for app shortcut %@ with modifier 0x%x", keyEquivalent, altX11Modifier);
        if ([self grabX11Key:keycode modifier:altX11Modifier]) {
            NSString *altKeycodeModifierKey = [NSString stringWithFormat:@"%d_%u", keycode, altX11Modifier];
            [_shortcutToMenuItemMap setObject:menuItemKey forKey:altKeycodeModifierKey];
            [_grabbedKeys setObject:menuItemKey forKey:altKeycodeModifierKey];
            NSDebugLog(@"X11ShortcutManager: Successfully registered app shortcut for %@ (Alt fallback, modifier 0x%x)", keyEquivalent, altX11Modifier);
            anyRegistered = YES;
        } else {
            NSLog(@"X11ShortcutManager: Alt fallback failed to grab X11 key for app shortcut %@", keyEquivalent);
        }
    }

    if (!anyRegistered) {
        // Nothing worked - return failure
        return NO;
    }

    // Debug: Check the state after registration
    NSDebugLog(@"X11ShortcutManager: After registration - _grabbedKeys count: %lu, _eventMonitorThread: %@", 
          (unsigned long)[_grabbedKeys count], _eventMonitorThread ? @"EXISTS" : @"nil");

    // Start X11 event monitoring if this is the first shortcut
    if ([_grabbedKeys count] > 0 && !_eventMonitorThread) {
        NSLog(@"X11ShortcutManager: Starting event monitoring for app shortcuts - have %lu grabbed keys", 
              (unsigned long)[_grabbedKeys count]);
        [self startX11EventMonitoring];
    } else {
        NSDebugLog(@"X11ShortcutManager: Not starting event monitoring - count: %lu, thread: %@", 
              (unsigned long)[_grabbedKeys count], _eventMonitorThread ? @"EXISTS" : @"nil");
    }

    // Success - we registered at least one shortcut
    return YES;
}

@end
