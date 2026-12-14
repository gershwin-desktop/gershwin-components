/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationsExtra.h"

#import "GSMenuExtraContext.h"

#import "NotificationBus.h"
#import "NotificationCenter.h"
#import "NotificationPresenter.h"

static NSString *const kDoNotDisturbDefault = @"GWNotificationsDoNotDisturb";
static NSString *const kHideAutomaticallyDefault = @"GWNotificationsHideAutomatically";
static const NSUInteger kMenuHistoryCount = 10;
static const NSUInteger kMenuTitleLength = 48;

@interface GWBellImageRep : NSObject
+ (void)drawBell:(id)unused;
+ (void)drawSilencedBell:(id)unused;
+ (void)drawBellShape;
@end

@implementation GWBellImageRep

/* Drawn in code, as vectors, so that it is as sharp at every scale factor
   as the bundled icons are, without another file to carry along. */
+ (void)drawBell:(id)unused
{
    [self drawBellShape];
}

/* Struck through the way the muted speaker is: the line has clear space cut
   out of the glyph on either side of it, so it reads at any size. */
+ (void)drawSilencedBell:(id)unused
{
    NSBezierPath *slash = [NSBezierPath bezierPath];
    [slash moveToPoint:NSMakePoint(2.0, 16.0)];
    [slash lineToPoint:NSMakePoint(16.0, 2.0)];

    /* The bell is drawn through a clip that leaves out a band two points
       wide on either side of the line, so the line has clear space around
       it.  The clip is made by an even-odd fill of the whole image minus
       the band; clearing pixels instead does not work in an image that has
       no alpha of its own. */
    NSBezierPath *clip = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 18, 18)];
    const CGFloat d = 2.0 * 0.70710678;
    NSBezierPath *band = [NSBezierPath bezierPath];
    [band moveToPoint:NSMakePoint(0.0 - d, 18.0 - d)];
    [band lineToPoint:NSMakePoint(18.0 - d, 0.0 - d)];
    [band lineToPoint:NSMakePoint(18.0 + d, 0.0 + d)];
    [band lineToPoint:NSMakePoint(0.0 + d, 18.0 + d)];
    [band closePath];
    [clip appendBezierPath:band];
    [clip setWindingRule:NSEvenOddWindingRule];

    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    [context saveGraphicsState];
    [clip addClip];
    [self drawBellShape];
    [context restoreGraphicsState];

    [[NSColor blackColor] set];
    [slash setLineWidth:1.5];
    [slash setLineCapStyle:NSRoundLineCapStyle];
    [slash stroke];
}

+ (void)drawBellShape
{
    [[NSColor blackColor] set];
    NSBezierPath *bell = [NSBezierPath bezierPath];
    [bell moveToPoint:NSMakePoint(2.5, 4.5)];
    [bell curveToPoint:NSMakePoint(4.5, 7.5)
         controlPoint1:NSMakePoint(3.8, 5.8) controlPoint2:NSMakePoint(4.5, 6.5)];
    [bell lineToPoint:NSMakePoint(4.5, 9.0)];
    [bell curveToPoint:NSMakePoint(9.0, 14.5)
         controlPoint1:NSMakePoint(4.5, 12.0) controlPoint2:NSMakePoint(6.4, 14.5)];
    [bell curveToPoint:NSMakePoint(13.5, 9.0)
         controlPoint1:NSMakePoint(11.6, 14.5) controlPoint2:NSMakePoint(13.5, 12.0)];
    [bell lineToPoint:NSMakePoint(13.5, 7.5)];
    [bell curveToPoint:NSMakePoint(15.5, 4.5)
         controlPoint1:NSMakePoint(13.5, 6.5) controlPoint2:NSMakePoint(14.2, 5.8)];
    [bell closePath];
    [bell fill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(7.0, 1.5, 4.0, 2.5)] fill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(8.2, 14.4, 1.6, 1.6)] fill];
}

@end

/* The bell as an image rep of its own rather than an NSCustomImageRep:
   GNUstep never caches a custom rep, so the menu bar drew the bell through a
   new offscreen X window on every redraw.  This one is drawn once into the
   image's cache, at the pixel size the screen needs, like the icons that
   come from files. */
@interface GWBellRep : NSImageRep
{
    SEL _drawSelector;
}
- (instancetype)initWithDrawSelector:(SEL)selector;
@end

@implementation GWBellRep

- (instancetype)initWithDrawSelector:(SEL)selector
{
    self = [super init];
    if (self != nil) {
        _drawSelector = selector;
        CGFloat scale = [[NSScreen mainScreen] userSpaceScaleFactor];
        if (scale < 1.0) {
            scale = 1.0;
        }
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
    Class drawer = [GWBellImageRep class];
    void (*drawBell)(id, SEL, id) = (void (*)(id, SEL, id))[drawer methodForSelector:_drawSelector];
    drawBell(drawer, _drawSelector, nil);
    return YES;
}

@end

@implementation NotificationsExtra
{
    GWNotificationCenter *_center;
    GWNotificationPresenter *_presenter;
    GWNotificationBus *_bus;
    NSString *_serverProblem;
    NSImage *_image;
    NSImage *_silencedImage;
    GSMenuExtraContext *_context;
}

- (void)dealloc
{
    [self menuExtraWillUnload];
}

#pragma mark - GSMenuExtra

/* A program that sends a notification expects somebody to show it, so this
   belongs in the menu bar from the first time it is installed. */
- (BOOL)enabledByDefault
{
    return YES;
}

- (void)menuExtraDidLoad
{
    _center = [[GWNotificationCenter alloc] init];
    [_center setDoNotDisturb:[[NSUserDefaults standardUserDefaults] boolForKey:kDoNotDisturbDefault]];
    [_center setHidesAutomatically:[[NSUserDefaults standardUserDefaults] boolForKey:kHideAutomaticallyDefault]];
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
        NSLog(@"NotificationsExtra: not serving notifications: %@", problem);
    }
}

- (void)menuExtraWillUnload
{
    [_bus stop];
    [_presenter removeAllPanels];
    _bus = nil;
    _presenter = nil;
    _center = nil;
}

+ (NSImage *)bellImageDrawnBy:(SEL)selector
{
    GWBellRep *rep = [[GWBellRep alloc] initWithDrawSelector:selector];
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(18, 18)];
    [image addRepresentation:rep];
    return image;
}

/* The bell is struck through while Do Not Disturb is on, as the speaker is
   while muted, so the state can be read without opening the menu. */
- (NSImage *)image
{
    if ([_center doNotDisturb]) {
        if (_silencedImage == nil) {
            _silencedImage = [NotificationsExtra bellImageDrawnBy:@selector(drawSilencedBell:)];
        }
        return _silencedImage;
    }
    if (_image == nil) {
        _image = [NotificationsExtra bellImageDrawnBy:@selector(drawBell:)];
    }
    return _image;
}

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

- (NSString *)title
{
    return @"";
}

#pragma mark - The menu

- (NSMenuItem *)disabledItem:(NSString *)title
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    [item setEnabled:NO];
    return item;
}

- (NSMenu *)menu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Notifications", nil)];

    if (_serverProblem != nil) {
        [menu addItem:[self disabledItem:NSLocalizedString(@"Notifications Are Not Shown", @"Notifications extra: the server could not start")]];
        [menu addItem:[self disabledItem:_serverProblem]];
        return menu;
    }

    NSMenuItem *quiet = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Do Not Disturb", @"Notifications extra: hold back notifications")
                                                   action:@selector(toggleDoNotDisturb:)
                                            keyEquivalent:@""];
    [quiet setTarget:self];
    [quiet setState:[_center doNotDisturb] ? NSOnState : NSOffState];
    [menu addItem:quiet];

    NSMenuItem *hide = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Hide Automatically", @"Notifications extra: notifications expire on their own")
                                                  action:@selector(toggleHideAutomatically:)
                                           keyEquivalent:@""];
    [hide setTarget:self];
    [hide setState:[_center hidesAutomatically] ? NSOnState : NSOffState];
    [menu addItem:hide];
    [menu addItem:[NSMenuItem separatorItem]];

    NSArray<GWNotification *> *history = [_center history];
    if ([history count] == 0) {
        [menu addItem:[self disabledItem:NSLocalizedString(@"No Recent Notifications", @"Notifications extra: empty history")]];
    }
    for (NSUInteger i = 0; i < [history count] && i < kMenuHistoryCount; i++) {
        GWNotification *notification = [history objectAtIndex:i];
        NSString *title = [notification summary];
        if ([title length] > kMenuTitleLength) {
            title = [[title substringToIndex:kMenuTitleLength - 1] stringByAppendingString:@"..."];
        }
        NSMenuItem *item = [self disabledItem:title];
        [item setToolTip:[notification appName]];
        [menu addItem:item];
    }

    if ([history count] > 0) {
        [menu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *clear = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Clear History", @"Notifications extra: forget the shown notifications")

                                                       action:@selector(clearHistory:)
                                                keyEquivalent:@""];
        [clear setTarget:self];
        [menu addItem:clear];
    }
    return menu;
}

- (void)toggleDoNotDisturb:(id)sender
{
    BOOL on = ![_center doNotDisturb];
    [_center setDoNotDisturb:on];
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kDoNotDisturbDefault];
    [_context invalidatePresentation];
}

- (void)toggleHideAutomatically:(id)sender
{
    BOOL on = ![_center hidesAutomatically];
    [_center setHidesAutomatically:on];
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kHideAutomaticallyDefault];
    [_presenter expiryPolicyChanged];
}

- (void)clearHistory:(id)sender
{
    [_center clearHistory];
}

@end
