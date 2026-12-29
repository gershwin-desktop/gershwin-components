/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationPresenter.h"

#import "NotificationActivator.h"
#import "NotificationIcon.h"
#import "NotificationShape.h"
#import "NotificationStackLayout.h"
#import "NotificationText.h"

/* The look is a light banner: a nearly opaque white rounded rectangle with a
   hairline border, the application name in bold over the summary in smaller
   bold over the body in gray, the icon on the left.  It is deliberately its
   own look and not the theme's, so that a notification stands out from the
   windows it appears over. */
static const CGFloat kPanelWidth = 320.0;
static const CGFloat kPadding = 12.0;
static const CGFloat kIconSide = 36.0;
static const CGFloat kIconGap = 10.0;
static const CGFloat kRowGap = 2.0;
static const CGFloat kCornerRadius = 7.0;
/* The window manager casts the shadow, along the rounded outline it is
   given, so the gap is wide enough for one panel's shadow not to dim the
   banner next to it. */
static const CGFloat kStackGap = 14.0;
static const CGFloat kScreenMargin = 12.0;
static const NSUInteger kMaxBodyLines = 3;
/* A height of 0 would be taken as a limit and measure nothing at all. */
static const CGFloat kUnlimitedHeight = 10000.0;
static const NSTimeInterval kEnterDuration = 0.28;
static const NSTimeInterval kEnterFadeDuration = 0.2;
static const NSTimeInterval kExitDuration = 0.22;
static const NSTimeInterval kShiftDuration = 0.3;
static const NSTimeInterval kFrameInterval = 1.0 / 60.0;

#pragma mark - The view

@interface GWNotificationView : NSView
@property (nonatomic, strong) GWNotification *notification;
@property (nonatomic, copy) void (^clickHandler)(void);
/** The height of the banner this notification needs at kPanelWidth. */
+ (CGFloat)heightForNotification:(GWNotification *)notification;
@end

@implementation GWNotificationView
{
    NSImage *_icon;
}

+ (NSDictionary *)appNameAttributes
{
    return @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:13.0],
              NSForegroundColorAttributeName: [GWNotificationPresenter textColorForRow:0] };
}

+ (NSDictionary *)summaryAttributes
{
    return @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:11.0],
              NSForegroundColorAttributeName: [GWNotificationPresenter textColorForRow:1] };
}

+ (NSDictionary *)bodyAttributes
{
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setLineBreakMode:NSLineBreakByWordWrapping];
    return @{ NSFontAttributeName: [NSFont systemFontOfSize:11.0],
              NSForegroundColorAttributeName: [GWNotificationPresenter textColorForRow:2],
              NSParagraphStyleAttributeName: style };
}

+ (BOOL)hasIconForNotification:(GWNotification *)notification
{
    return [notification icon] != nil;
}

+ (CGFloat)textLeftForNotification:(GWNotification *)notification
{
    return kPadding + ([self hasIconForNotification:notification] ? kIconSide + kIconGap : 0);
}

+ (CGFloat)textWidthForNotification:(GWNotification *)notification
{
    return kPanelWidth - [self textLeftForNotification:notification] - kPadding;
}

/* The height of text at the width the panel allows, at most maxLines of it;
   0 for no text. */
+ (CGFloat)heightOfText:(NSString *)text
             attributes:(NSDictionary *)attributes
                  width:(CGFloat)width
               maxLines:(NSUInteger)maxLines
{
    if ([text length] == 0) {
        return 0;
    }
    NSRect box = [text boundingRectWithSize:NSMakeSize(width, kUnlimitedHeight)
                                    options:NSStringDrawingUsesLineFragmentOrigin
                                 attributes:attributes];
    NSFont *font = [attributes objectForKey:NSFontAttributeName];
    return MIN(ceil(box.size.height), [font defaultLineHeightForFont] * maxLines);
}

+ (CGFloat)appNameHeightForNotification:(GWNotification *)n
{
    return [self heightOfText:[n appName] attributes:[self appNameAttributes]
                        width:[self textWidthForNotification:n] maxLines:1];
}

+ (CGFloat)summaryHeightForNotification:(GWNotification *)n
{
    return [self heightOfText:[n summary] attributes:[self summaryAttributes]
                        width:[self textWidthForNotification:n] maxLines:2];
}

+ (NSString *)bodyTextForNotification:(GWNotification *)n
{
    return [GWNotificationText plainTextFromMarkup:[n body]];
}

+ (CGFloat)bodyHeightForNotification:(GWNotification *)n
{
    return [self heightOfText:[self bodyTextForNotification:n] attributes:[self bodyAttributes]
                        width:[self textWidthForNotification:n] maxLines:kMaxBodyLines];
}

+ (CGFloat)heightForNotification:(GWNotification *)n
{
    CGFloat rows[3] = { [self appNameHeightForNotification:n], [self summaryHeightForNotification:n],
                        [self bodyHeightForNotification:n] };
    CGFloat text = 0;
    for (int i = 0; i < 3; i++) {
        if (rows[i] > 0) {
            text += (text > 0 ? kRowGap : 0) + rows[i];
        }
    }
    /* Never shorter than the icon would be, so a panel keeps its size
       whether or not the notification has one. */
    return MAX(text, kIconSide) + 2 * kPadding;
}

- (instancetype)initWithNotification:(GWNotification *)notification
{
    NSRect frame = NSMakeRect(0, 0, kPanelWidth, [GWNotificationView heightForNotification:notification]);
    self = [super initWithFrame:frame];
    if (self != nil) {
        _notification = notification;
        _icon = [notification icon];
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

- (NSRect)bannerRect
{
    return [self bounds];
}

- (NSColor *)backgroundColor
{
    return [GWNotificationPresenter backgroundColorForUrgency:[_notification urgency]];
}

- (void)drawRect:(NSRect)dirty
{
    NSRect banner = [self bannerRect];

    /* The window is a plain opaque rectangle: the window manager cuts the
       rounded corners out of it, with an antialiased edge and its own
       shadow.  Only the hairline border follows the corners, drawn inside
       the cut. */
    [[self backgroundColor] set];
    NSRectFill(banner);
    NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(banner, 0.5, 0.5)
                                                           xRadius:kCornerRadius
                                                           yRadius:kCornerRadius];
    [[[NSColor textColor] colorWithAlphaComponent:0.28] set];
    [border setLineWidth:1.0];
    [border stroke];

    CGFloat left = NSMinX(banner) + [GWNotificationView textLeftForNotification:_notification];
    if (_icon != nil) {
        NSRect iconRect = NSMakeRect(NSMinX(banner) + kPadding, NSMinY(banner) + kPadding, kIconSide, kIconSide);
        [_icon drawInRect:iconRect
                 fromRect:NSZeroRect
                operation:NSCompositeSourceOver
                 fraction:1.0
           respectFlipped:YES
                    hints:nil];
    }

    CGFloat width = [GWNotificationView textWidthForNotification:_notification];
    CGFloat y = NSMinY(banner) + kPadding;
    NSString *rows[3] = { [_notification appName], [_notification summary],
                          [GWNotificationView bodyTextForNotification:_notification] };
    NSDictionary *attributes[3] = { [GWNotificationView appNameAttributes],
                                    [GWNotificationView summaryAttributes],
                                    [GWNotificationView bodyAttributes] };
    CGFloat heights[3] = { [GWNotificationView appNameHeightForNotification:_notification],
                           [GWNotificationView summaryHeightForNotification:_notification],
                           [GWNotificationView bodyHeightForNotification:_notification] };
    for (int i = 0; i < 3; i++) {
        if (heights[i] <= 0) {
            continue;
        }
        [rows[i] drawWithRect:NSMakeRect(left, y, width, heights[i])
                      options:NSStringDrawingUsesLineFragmentOrigin
                   attributes:attributes[i]];
        y += heights[i] + kRowGap;
    }

}

- (void)mouseDown:(NSEvent *)event
{
    if (_clickHandler != nil) {
        _clickHandler();
    }
}

@end

#pragma mark - One panel on screen

/* A value on its way from one number to another. */
typedef struct {
    CGFloat from;
    CGFloat to;
    NSTimeInterval start;
    NSTimeInterval duration;
    BOOL easeIn;
} GWTween;

static GWTween TweenResting(CGFloat value)
{
    GWTween tween = { value, value, 0, 0, NO };
    return tween;
}

static CGFloat TweenValue(GWTween tween, NSTimeInterval now)
{
    if (tween.duration <= 0 || now >= tween.start + tween.duration) {
        return tween.to;
    }
    CGFloat progress = (now - tween.start) / tween.duration;
    CGFloat eased = tween.easeIn ? [GWNotificationStackLayout easeIn:progress]
                                 : [GWNotificationStackLayout easeOut:progress];
    return tween.from + (tween.to - tween.from) * eased;
}

static BOOL TweenRunning(GWTween tween, NSTimeInterval now)
{
    return tween.duration > 0 && now < tween.start + tween.duration;
}

/* A new tween that starts from wherever the old one has got to, so that a
   panel that is redirected mid-motion carries on without a jump. */
static GWTween TweenToward(GWTween old, CGFloat to, NSTimeInterval duration, BOOL easeIn,
                           NSTimeInterval now)
{
    GWTween tween = { TweenValue(old, now), to, now, duration, easeIn };
    return tween;
}

@interface GWNotificationSlot : NSObject
{
@public
    /* Top of the banner measured down from the top of the column, how far
       it is pushed out to the right, and its opacity. */
    GWTween top;
    GWTween offset;
    GWTween alpha;
}
@property (nonatomic, strong) NSPanel *panel;
@property (nonatomic, strong) GWNotificationView *view;
@property (nonatomic, strong) NSTimer *expiryTimer;
@property (nonatomic, assign) uint32_t identifier;
@property (nonatomic, assign) CGFloat bannerHeight;
@property (nonatomic, assign) BOOL leaving;
@end

@implementation GWNotificationSlot
@end

#pragma mark - The presenter

@implementation GWNotificationPresenter
{
    GWNotificationCenter *_center;
    /* In the order they are stacked, topmost first; a panel that is leaving
       keeps its place until it is gone, so nothing slides under it. */
    NSMutableArray<GWNotificationSlot *> *_slots;
    NSTimer *_frameTimer;
    /* The work area while panels move: asking for it costs a round trip to
       the X server, too much for every frame. */
    NSRect _area;
}

/* The theme's colors, read each time a banner is drawn, so a dark theme
   gives dark banners with light text (QUIRKS S42).  A color that has no RGB form
   (a pattern) is kept as it is. */
static NSColor *GWBlend(NSColor *from, CGFloat fraction, NSColor *to)
{
    NSColor *a = [from colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    NSColor *b = [to colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    if (a == nil || b == nil) {
        return from;
    }
    CGFloat keep = 1.0 - fraction;
    return [NSColor colorWithCalibratedRed:keep * [a redComponent] + fraction * [b redComponent]
                                     green:keep * [a greenComponent] + fraction * [b greenComponent]
                                      blue:keep * [a blueComponent] + fraction * [b blueComponent]
                                     alpha:[a alphaComponent]];
}

+ (NSColor *)backgroundColorForUrgency:(NSInteger)urgency
{
    NSColor *base = [NSColor textBackgroundColor];
    switch (urgency) {
    case GWNotificationUrgencyLow:
        return GWBlend(base, 0.05, [NSColor textColor]);
    case GWNotificationUrgencyCritical:
        return GWBlend(base, 0.12, [NSColor redColor]);
    default:
        return base;
    }
}

+ (NSColor *)textColorForRow:(NSUInteger)row
{
    NSColor *text = [NSColor textColor];
    CGFloat toBackground = row == 0 ? 0.0 : (row == 1 ? 0.15 : 0.3);
    return toBackground > 0 ? GWBlend(text, toBackground, [NSColor textBackgroundColor]) : text;
}

- (instancetype)initWithCenter:(GWNotificationCenter *)center
{
    self = [super init];
    if (self != nil) {
        _center = center;
        _slots = [[NSMutableArray alloc] init];
        [_center setDelegate:self];
    }
    return self;
}

- (void)dealloc
{
    [self removeAllPanels];
}

- (GWNotificationSlot *)slotForIdentifier:(uint32_t)identifier
{
    for (GWNotificationSlot *slot in _slots) {
        if ([slot identifier] == identifier && ![slot leaving]) {
            return slot;
        }
    }
    return nil;
}

- (void)scheduleTimer:(NSTimer *)timer
{
    /* A menu that is open runs the loop in the tracking mode; the timer
       has to fire there as well or a panel would outlive its time. */
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSEventTrackingRunLoopMode];
}

/* The area the panels may use: below the menu bar, which the work area of
   the primary screen already leaves out. */
- (NSRect)usableFrame
{
    NSScreen *screen = [[NSScreen screens] firstObject];
    return [screen visibleFrame];
}

- (CGFloat)offscreenOffset
{
    return kPanelWidth + kScreenMargin;
}

#pragma mark - Layout and motion

/* The resting top of every panel in the column, leaving ones included. */
- (NSArray<NSNumber *> *)restingTops
{
    NSMutableArray *heights = [NSMutableArray array];
    for (GWNotificationSlot *slot in _slots) {
        [heights addObject:@([slot bannerHeight])];
    }
    return [GWNotificationStackLayout restingTopsForHeights:heights gap:kStackGap];
}

/* Sends every panel to its resting place, easing from where it is now. */
- (void)relayout
{
    NSArray *tops = [self restingTops];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    for (NSUInteger i = 0; i < [_slots count]; i++) {
        GWNotificationSlot *slot = [_slots objectAtIndex:i];
        CGFloat target = [[tops objectAtIndex:i] doubleValue];
        if (fabs(slot->top.to - target) > 0.01) {
            slot->top = TweenToward(slot->top, target, kShiftDuration, NO, now);
        }
    }
    [self startFrameTimer];
}

- (void)startFrameTimer
{
    if (_frameTimer != nil) {
        return;
    }
    _area = [self usableFrame];
    __weak GWNotificationPresenter *weakSelf = self;
    _frameTimer = [NSTimer timerWithTimeInterval:kFrameInterval repeats:YES block:^(NSTimer *t) {
        [weakSelf frame];
    }];
    [self scheduleTimer:_frameTimer];
}

- (void)stopFrameTimer
{
    [_frameTimer invalidate];
    _frameTimer = nil;
}

/* Puts every panel where its motion has got to.  The tops are separated
   afterwards, so that a panel that is still on its way never runs into the
   one above it, whatever the others are doing. */
- (void)place
{
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (_frameTimer == nil) {
        _area = [self usableFrame];
    }
    NSRect area = _area;
    NSMutableArray *tops = [NSMutableArray array];
    NSMutableArray *heights = [NSMutableArray array];
    for (GWNotificationSlot *slot in _slots) {
        [tops addObject:@(TweenValue(slot->top, now))];
        [heights addObject:@([slot bannerHeight])];
    }
    NSArray *separated = [GWNotificationStackLayout separatedTopsForTops:tops heights:heights gap:kStackGap];
    for (NSUInteger i = 0; i < [_slots count]; i++) {
        GWNotificationSlot *slot = [_slots objectAtIndex:i];
        NSPanel *panel = [slot panel];
        /* The work area and window frames are device pixels while the
           column is laid out in points, so the panel's own pixel size and
           scale factor turn one into the other. */
        NSRect frame = [GWNotificationStackLayout panelFrameInArea:area
                                                         panelSize:[panel frame].size
                                                               top:[[separated objectAtIndex:i] doubleValue]
                                                            offset:TweenValue(slot->offset, now)
                                                            margin:kScreenMargin
                                                             scale:[panel userSpaceScaleFactor]];
        [panel setFrameOrigin:frame.origin];
        [panel setAlphaValue:TweenValue(slot->alpha, now)];
    }
}

- (void)frame
{
    [self place];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

    /* A panel that has finished leaving is taken out, and the ones below
       it close up into the space. */
    BOOL removed = NO;
    for (GWNotificationSlot *slot in [_slots copy]) {
        if ([slot leaving] && !TweenRunning(slot->offset, now)) {
            [[slot panel] orderOut:nil];
            [_slots removeObject:slot];
            removed = YES;
        }
    }
    if (removed) {
        [self relayout];
        return;
    }

    BOOL moving = NO;
    for (GWNotificationSlot *slot in _slots) {
        moving = moving || TweenRunning(slot->top, now) || TweenRunning(slot->offset, now) ||
                 TweenRunning(slot->alpha, now);
    }
    if (!moving) {
        [self stopFrameTimer];
    }
}

#pragma mark - Panels

- (void)attachView:(GWNotificationView *)view toSlot:(GWNotificationSlot *)slot
{
    __weak GWNotificationPresenter *weakSelf = self;
    uint32_t identifier = [slot identifier];
    [view setClickHandler:^{
        GWNotificationPresenter *me = weakSelf;
        GWNotification *shown = [[me slotForIdentifier:identifier] view].notification;
        if (shown == nil) {
            return;
        }
        /* The click is for the program that sent it, whether or not it
           offered a default action to run: it comes to the front. */
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *name in @[ [shown desktopEntry] ?: @"", [shown appName] ?: @"" ]) {
            if ([name length] > 0) {
                [names addObject:name];
            }
        }
        [GWNotificationActivator activateProgramWithPid:[shown senderPid] names:names];
        if ([shown hasDefaultAction]) {
            [me->_center invokeAction:@"default" identifier:identifier];
        } else {
            [me->_center closeIdentifier:identifier reason:GWNotificationClosedDismissed];
        }
    }];
    [slot setView:view];
}

- (GWNotificationView *)viewForNotification:(GWNotification *)notification
{
    [notification setIcon:[GWNotificationIcon iconForNotification:notification]];
    return [[GWNotificationView alloc] initWithNotification:notification];
}

- (void)armExpiryForSlot:(GWNotificationSlot *)slot notification:(GWNotification *)notification
{
    [[slot expiryTimer] invalidate];
    [slot setExpiryTimer:nil];
    NSTimeInterval interval = [_center expiryIntervalForNotification:notification];
    if (interval <= 0) {
        return;
    }
    __weak GWNotificationPresenter *weakSelf = self;
    uint32_t identifier = [notification identifier];
    NSTimer *timer = [NSTimer timerWithTimeInterval:interval repeats:NO block:^(NSTimer *t) {
        GWNotificationPresenter *me = weakSelf;
        [me->_center closeIdentifier:identifier reason:GWNotificationClosedExpired];
    }];
    [slot setExpiryTimer:timer];
    [self scheduleTimer:timer];
}

#pragma mark - GWNotificationCenterDelegate

- (void)notificationCenter:(GWNotificationCenter *)center didShow:(GWNotification *)notification
{
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    GWNotificationSlot *slot = [self slotForIdentifier:[notification identifier]];
    GWNotificationView *view = [self viewForNotification:notification];
    CGFloat bannerHeight = [GWNotificationView heightForNotification:notification];

    if (slot != nil) {
        /* The same notification, replaced: its panel keeps its place and
           takes the new content, and the ones below make room if the
           height changed. */
        [slot setBannerHeight:bannerHeight];
        [self attachView:view toSlot:slot];
        [[slot panel] setContentSize:[view frame].size];
        [[slot panel] setContentView:view];
        [self relayout];
    } else {
        slot = [[GWNotificationSlot alloc] init];
        [slot setIdentifier:[notification identifier]];
        [slot setBannerHeight:bannerHeight];
        [self attachView:view toSlot:slot];
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:[view frame]
                                                    styleMask:NSBorderlessWindowMask | NSNonactivatingPanelMask
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [panel setHasShadow:YES];
        [panel setLevel:NSStatusWindowLevel];
        [panel setFloatingPanel:YES];
        [panel setBecomesKeyOnlyIfNeeded:YES];
        [panel setReleasedWhenClosed:NO];
        [panel setContentView:view];
        [slot setPanel:panel];

        [_slots addObject:slot];
        CGFloat top = [[[self restingTops] lastObject] doubleValue];
        /* It slides in from the right edge into the free place at the
           bottom of the column, so it cannot meet any other panel. */
        slot->top = TweenResting(top);
        slot->offset = (GWTween){ [self offscreenOffset], 0, now, kEnterDuration, NO };
        slot->alpha = (GWTween){ 0, 1, now, kEnterFadeDuration, NO };
        [self place];
        [panel orderFrontRegardless];
        [GWNotificationShape roundCornersOfWindow:panel radius:kCornerRadius];
        [self startFrameTimer];
    }
    [self armExpiryForSlot:slot notification:notification];
}

- (void)notificationCenter:(GWNotificationCenter *)center
                  didClose:(GWNotification *)notification
                    reason:(uint32_t)reason
{
    GWNotificationSlot *slot = [self slotForIdentifier:[notification identifier]];
    if (slot != nil) {
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        [[slot expiryTimer] invalidate];
        [slot setExpiryTimer:nil];
        /* It slides out to the right and fades while it still holds its
           place; only when it is gone do the others close up, so nothing
           ever moves into a panel that is still showing. */
        [slot setLeaving:YES];
        slot->offset = TweenToward(slot->offset, [self offscreenOffset], kExitDuration, YES, now);
        slot->alpha = TweenToward(slot->alpha, 0, kExitDuration, YES, now);
        [self startFrameTimer];
    }
    if (_closedHandler != nil) {
        _closedHandler([notification identifier], reason);
    }
}

- (void)notificationCenter:(GWNotificationCenter *)center
           didInvokeAction:(NSString *)actionKey
           forNotification:(GWNotification *)notification
{
    if (_actionHandler != nil) {
        _actionHandler([notification identifier], actionKey);
    }
}

- (void)expiryPolicyChanged
{
    for (GWNotificationSlot *slot in _slots) {
        if (![slot leaving]) {
            [self armExpiryForSlot:slot notification:[slot view].notification];
        }
    }
}

- (void)removeAllPanels
{
    [self stopFrameTimer];
    for (GWNotificationSlot *slot in _slots) {
        [[slot expiryTimer] invalidate];
        [[slot panel] orderOut:nil];
    }
    [_slots removeAllObjects];
}

@end
