/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The desktop's notification server and its bell on the bar.  Programs
 * that send a notification over D-Bus (org.freedesktop.Notifications)
 * have it shown as a bubble at the top right; the bell's menu turns Do
 * Not Disturb and Hide Automatically on and off and lists what was shown
 * lately.  The server, the bubbles and their rules are the old extra's,
 * compiled unchanged; this class only puts them on the bar as a status
 * item.  When another notification server already runs, this one leaves
 * it alone and says so in its menu. */

#import <AppKit/AppKit.h>
#import "StatusBar.h"
#import "NotificationBus.h"
#import "NotificationCenter.h"
#import "NotificationPresenter.h"

static NSString *const DoNotDisturbKey = @"GWNotificationsDoNotDisturb";
static NSString *const HideAutomaticallyKey = @"GWNotificationsHideAutomatically";
static const NSUInteger HistoryInMenu = 10;
static const NSUInteger TitleLength = 48;

/* The bell, drawn as vectors into the image's cache at the pixel size the
   screen needs, so it is as sharp at every scale factor as the icons from
   files (a custom image rep is never cached and drew through an offscreen
   window on every redraw).  It takes the theme's text color. */
@interface NotificationsBellRep : NSImageRep
@property (nonatomic) BOOL silenced;
@end

@implementation NotificationsBellRep

- (instancetype)init
{
    self = [super init];
    if (self) {
        CGFloat scale = MAX(1.0, [[NSScreen mainScreen] userSpaceScaleFactor]);
        [self setSize:NSMakeSize(18, 18)];
        [self setPixelsWide:(NSInteger)ceil(18 * scale)];
        [self setPixelsHigh:(NSInteger)ceil(18 * scale)];
        [self setAlpha:YES];
        [self setOpaque:NO];
    }
    return self;
}

- (BOOL)draw
{
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    [context saveGraphicsState];
    [[NSColor controlTextColor] set];
    if (_silenced) {
        /* Struck through as the muted speaker is: the bell is drawn through
           a clip that leaves a band two points wide clear on either side of
           the line (an even-odd fill of the image minus the band; clearing
           pixels does not work in an image without alpha of its own). */
        NSBezierPath *clip = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 18, 18)];
        const CGFloat d = 2.0 * 0.70710678;
        NSBezierPath *band = [NSBezierPath bezierPath];
        [band moveToPoint:NSMakePoint(-d, 18.0 - d)];
        [band lineToPoint:NSMakePoint(18.0 - d, -d)];
        [band lineToPoint:NSMakePoint(18.0 + d, d)];
        [band lineToPoint:NSMakePoint(d, 18.0 + d)];
        [band closePath];
        [clip appendBezierPath:band];
        [clip setWindingRule:NSEvenOddWindingRule];
        [clip addClip];
    }
    NSBezierPath *bell = [NSBezierPath bezierPath];
    [bell moveToPoint:NSMakePoint(2.5, 4.5)];
    [bell curveToPoint:NSMakePoint(4.5, 7.5) controlPoint1:NSMakePoint(3.8, 5.8)
         controlPoint2:NSMakePoint(4.5, 6.5)];
    [bell lineToPoint:NSMakePoint(4.5, 9.0)];
    [bell curveToPoint:NSMakePoint(9.0, 14.5) controlPoint1:NSMakePoint(4.5, 12.0)
         controlPoint2:NSMakePoint(6.4, 14.5)];
    [bell curveToPoint:NSMakePoint(13.5, 9.0) controlPoint1:NSMakePoint(11.6, 14.5)
         controlPoint2:NSMakePoint(13.5, 12.0)];
    [bell lineToPoint:NSMakePoint(13.5, 7.5)];
    [bell curveToPoint:NSMakePoint(15.5, 4.5) controlPoint1:NSMakePoint(13.5, 6.5)
         controlPoint2:NSMakePoint(14.2, 5.8)];
    [bell closePath];
    [bell fill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(7.0, 1.5, 4.0, 2.5)] fill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(8.2, 14.4, 1.6, 1.6)] fill];
    [context restoreGraphicsState];
    if (_silenced) {
        NSBezierPath *slash = [NSBezierPath bezierPath];
        [slash moveToPoint:NSMakePoint(2.0, 16.0)];
        [slash lineToPoint:NSMakePoint(16.0, 2.0)];
        [slash setLineWidth:1.5];
        [slash setLineCapStyle:NSRoundLineCapStyle];
        [[NSColor controlTextColor] set];
        [slash stroke];
    }
    return YES;
}

@end

@interface NotificationsStatusItem : NSObject
@end

@implementation NotificationsStatusItem
{
    NSStatusItem *_item;
    BOOL _filling;
    GWNotificationCenter *_center;
    GWNotificationPresenter *_presenter;
    GWNotificationBus *_bus;
    NSString *_serverProblem;
    NSImage *_bells[2];
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        if (bar == nil) {
            return nil;
        }
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        _center = [[GWNotificationCenter alloc] init];
        [_center setDoNotDisturb:[defaults boolForKey:DoNotDisturbKey]];
        [_center setHidesAutomatically:[defaults boolForKey:HideAutomaticallyKey]];
        _presenter = [[GWNotificationPresenter alloc] initWithCenter:_center];
        _bus = [[GWNotificationBus alloc] initWithCenter:_center];
        GWNotificationBus *bus = _bus;
        [_presenter setClosedHandler:^(uint32_t identifier, uint32_t reason) {
            [bus sendClosedForIdentifier:identifier reason:reason];
        }];
        [_presenter setActionHandler:^(uint32_t identifier, NSString *key) {
            [bus sendActionKey:key forIdentifier:identifier];
        }];
        NSString *problem = nil;
        if (![_bus start:&problem]) {
            _serverProblem = problem;
            NSLog(@"Notifications: not serving notifications: %@", problem);
        }

        _item = [bar statusItemWithLength:NSVariableStatusItemLength];
        [[_item button] setToolTip:NSLocalizedString(@"Notifications", nil)];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Notifications", nil)];
        [menu setAutoenablesItems:NO];
        /* GNUstep declares every delegate method required; only
           menuNeedsUpdate: is used. */
        [menu setDelegate:(id<NSMenuDelegate>)self];
        [_item setMenu:menu];
        [self showBell];
    }
    return self;
}

- (void)dealloc
{
    [_bus stop];
    [_presenter removeAllPanels];
}

/* Struck through while Do Not Disturb is on, as the speaker is while
   muted, so the state can be read without opening the menu. */
- (void)showBell
{
    NSUInteger silenced = [_center doNotDisturb] ? 1 : 0;
    if (_bells[silenced] == nil) {
        NotificationsBellRep *rep = [[NotificationsBellRep alloc] init];
        [rep setSilenced:silenced == 1];
        _bells[silenced] = [[NSImage alloc] initWithSize:NSMakeSize(18, 18)];
        [_bells[silenced] addRepresentation:rep];
    }
    [[_item button] setImage:_bells[silenced]];
}

- (NSMenuItem *)addTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action
{
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:@""];
    [item setTarget:self];
    [item setEnabled:action != NULL];
    return item;
}

/* The toolkit asks again whenever an item of the menu changes, filling
   it included: one filling at a time. */
- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (!_filling) {
        _filling = YES;
        [self fillMenu:menu];
        _filling = NO;
    }
}

/* Built as it opens: the history changes with every notification. */
- (void)fillMenu:(NSMenu *)menu
{
    [menu removeAllItems];
    if (_serverProblem != nil) {
        [self addTo:menu title:NSLocalizedString(@"Notifications Are Not Shown",
                                                 @"Notifications extra: the server could not start")
             action:NULL];
        [self addTo:menu title:_serverProblem action:NULL];
        return;
    }
    [[self addTo:menu title:NSLocalizedString(@"Do Not Disturb",
                                              @"Notifications extra: hold back notifications")
          action:@selector(toggleDoNotDisturb:)]
        setState:[_center doNotDisturb] ? NSOnState : NSOffState];
    [[self addTo:menu title:NSLocalizedString(@"Hide Automatically",
                                              @"Notifications extra: notifications expire on their own")
          action:@selector(toggleHideAutomatically:)]
        setState:[_center hidesAutomatically] ? NSOnState : NSOffState];
    [menu addItem:[NSMenuItem separatorItem]];

    NSArray *history = [_center history];
    if ([history count] == 0) {
        [self addTo:menu title:NSLocalizedString(@"No Recent Notifications",
                                                 @"Notifications extra: empty history")
             action:NULL];
        return;
    }
    for (NSUInteger i = 0; i < [history count] && i < HistoryInMenu; i++) {
        GWNotification *notification = history[i];
        NSString *title = [notification summary] ?: @"";
        if ([title length] > TitleLength) {
            title = [[title substringToIndex:TitleLength - 1] stringByAppendingString:@"..."];
        }
        [[self addTo:menu title:title action:NULL] setToolTip:[notification appName]];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [self addTo:menu title:NSLocalizedString(@"Clear History",
                                             @"Notifications extra: forget the shown notifications")
         action:@selector(clearHistory:)];
}

- (void)toggleDoNotDisturb:(id)sender
{
    BOOL on = ![_center doNotDisturb];
    [_center setDoNotDisturb:on];
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:DoNotDisturbKey];
    [self showBell];
}

- (void)toggleHideAutomatically:(id)sender
{
    BOOL on = ![_center hidesAutomatically];
    [_center setHidesAutomatically:on];
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:HideAutomaticallyKey];
    [_presenter expiryPolicyChanged];
}

- (void)clearHistory:(id)sender
{
    [_center clearHistory];
}

@end
