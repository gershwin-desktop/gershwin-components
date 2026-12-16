/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What plays, and steering it.  The item asks the media hub of the Menu
 * that loads it (MenuNext's Media module, or the old Menu's MediaHub;
 * both answer the same names), so there is one MPRIS client and one
 * native player connection per session, not one more here.  The hub is
 * found by name at run time: the bundle links nothing of Menu's.  With no
 * player the item takes no room on the bar. */

#import <AppKit/AppKit.h>
#import "StatusBar.h"
#import "StatusItemRefresh.h"

/* What the hub answers the item, on the main thread. */
@protocol MediaStatusPlayer
- (NSString *)identifier;
- (NSString *)identity;
- (NSString *)playbackStatus;
- (NSString *)title;
- (NSString *)artist;
@end

@protocol MediaStatusHub
+ (id)sharedHub;
- (NSArray *)knownPlayers;
- (id<MediaStatusPlayer>)currentPlayer;
- (BOOL)usePlayerWithIdentifier:(NSString *)identifier;
- (BOOL)playPause;
- (BOOL)stop;
- (BOOL)next;
- (BOOL)previous;
- (void)refresh;
@end

static NSString *const HubChanged = @"MediaHubChangedNotification";
static NSString *const Playing = @"Playing";
static NSString *const Paused = @"Paused";
static NSString *const Stopped = @"Stopped";
/* How long the bar shows the state a command asked for before only what
   the player says counts (ARCHITECTURE "Timers": Media expected state). */
static const NSTimeInterval ExpectedStateWait = 2.0;
/* A menu item has less height than the bar: its icons are drawn a little
   smaller than the bar's 18 points. */
static const CGFloat MenuIconSize = 16.0;

@interface MediaStatusItem : NSObject
@end

@implementation MediaStatusItem
{
    NSStatusItem *_item;
    BOOL _filling;
    /* The program's hub class: the hub itself may start after the
       status items load (MenuNext starts it later), so it is asked for
       each time. */
    Class _hubClass;
    /* The state a command just asked for, until the player says what it
       did or ExpectedStateWait is over. */
    NSString *_expected;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        Class hub = NSClassFromString(@"MediaHub");
        if (bar == nil || ![hub respondsToSelector:@selector(sharedHub)]) {
            NSLog(@"Media: no media hub in this program, the item is left out");
            return nil;
        }
        _hubClass = hub;
        _item = [bar statusItemWithLength:0];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Media", nil)];
        [menu setAutoenablesItems:NO];
        /* GNUstep declares every delegate method required; only
           menuNeedsUpdate: is used. */
        [menu setDelegate:(id<NSMenuDelegate>)self];
        [_item setMenu:menu];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(hubChanged:)
                                                     name:HubChanged object:nil];
        [self show];
    }
    return self;
}

- (id<MediaStatusHub>)hub
{
    return [(Class<MediaStatusHub>)_hubClass sharedHub];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

/* The bar is a readout of what the player does, not a button saying what
   a press would do: playing wears the play symbol, paused the pause
   symbol, stopped the stop symbol.  No player, no room on the bar (a
   zero length; visibility stays the person's choice). */
- (void)show
{
    /* The hub posts on every change of any player, most of which leave
       the icon as it is; the bar is laid out again on every change the
       button is given, so only real changes are passed on. */
    id<MediaStatusPlayer> player = [[self hub] currentPlayer];
    NSImage *image = nil;
    NSString *tip = nil;
    if (player != nil) {
        NSString *status = _expected ?: [player playbackStatus];
        NSString *name = [status isEqualToString:Playing] ? @"media-play"
                       : [status isEqualToString:Stopped] ? @"media-stop" : @"media-pause";
        image = StatusItemImage([self class], name);
        tip = [player identity];
    }
    NSStatusBarButton *button = [_item button];
    if ([button image] != image) {
        [button setImage:image];
    }
    if (tip != nil && ![[button toolTip] isEqualToString:tip]) {
        [button setToolTip:tip];
    }
    CGFloat length = player != nil ? NSVariableStatusItemLength : 0;
    if ([_item length] != length) {
        [_item setLength:length];
    }
}

- (void)hubChanged:(NSNotification *)notification
{
    /* The player did what was asked, so its own word counts from now. */
    if ([_expected isEqualToString:[[[self hub] currentPlayer] playbackStatus]]) {
        _expected = nil;
    }
    [self show];
}

- (void)expect:(NSString *)status
{
    _expected = status;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(giveUpExpected)
                                               object:nil];
    if (status != nil) {
        [self performSelector:@selector(giveUpExpected) withObject:nil
                   afterDelay:ExpectedStateWait
                      inModes:@[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]];
    }
    [self show];
    [[self hub] refresh];
}

/* A player that never confirms is not shown in a state it is not in. */
- (void)giveUpExpected
{
    _expected = nil;
    [self show];
}

- (NSMenuItem *)addTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action
                 icon:(NSString *)icon
{
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title ?: @"" action:action
                                              keyEquivalent:@""];
    [item setTarget:self];
    [item setEnabled:action != NULL];
    NSImage *image = icon != nil ? [StatusItemImage([self class], icon) copy] : nil;
    if (image != nil) {
        [image setSize:NSMakeSize(MenuIconSize, MenuIconSize)];
        [item setImage:image];
    }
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

- (void)fillMenu:(NSMenu *)menu
{
    [menu removeAllItems];
    NSArray *players = [[self hub] knownPlayers];
    id<MediaStatusPlayer> current = [[self hub] currentPlayer];
    if (current == nil) {
        /* The player may have quit since the item was clicked. */
        [self addTo:menu title:NSLocalizedString(@"No Media Player Running", @"Media extra: no player")
             action:NULL icon:nil];
        return;
    }
    /* "Title - Artist", the title alone, or the player's name. */
    NSString *playing = [current identity];
    if ([[current title] length] > 0) {
        playing = [[current artist] length] > 0
            ? [NSString stringWithFormat:@"%@ - %@", [current title], [current artist]]
            : [current title];
    }
    [self addTo:menu title:playing action:NULL icon:nil];
    [menu addItem:[NSMenuItem separatorItem]];

    /* Here the item says what it will do, so a paused player offers Play:
       the opposite of the bar's readout, on purpose. */
    BOOL isPlaying = [[current playbackStatus] isEqualToString:Playing];
    [self addTo:menu
          title:isPlaying ? NSLocalizedString(@"Pause", @"Media extra: pause playback")
                          : NSLocalizedString(@"Play", @"Media extra: start playback")
         action:@selector(playPause:) icon:isPlaying ? @"media-pause" : @"media-play"];
    [self addTo:menu title:NSLocalizedString(@"Next", @"Media extra: next track")
         action:@selector(next:) icon:@"media-next"];
    [self addTo:menu title:NSLocalizedString(@"Previous", @"Media extra: previous track")
         action:@selector(previous:) icon:@"media-previous"];
    [self addTo:menu title:NSLocalizedString(@"Stop", @"Media extra: stop playback")
         action:@selector(stop:) icon:@"media-stop"];
    if ([players count] < 2) {
        return;
    }
    [menu addItem:[NSMenuItem separatorItem]];
    for (id<MediaStatusPlayer> player in players) {
        NSMenuItem *item = [self addTo:menu title:[player identity]
                                action:@selector(usePlayer:) icon:nil];
        [item setRepresentedObject:[player identifier]];
        [item setState:[[player identifier] isEqualToString:[current identifier]]
                           ? NSOnState : NSOffState];
    }
}

- (void)playPause:(id)sender
{
    NSString *status = [[[self hub] currentPlayer] playbackStatus];
    if ([[self hub] playPause]) {
        [self expect:[status isEqualToString:Playing] ? Paused : Playing];
    }
}

- (void)next:(id)sender
{
    [[self hub] next];
    [[self hub] refresh];
}

- (void)previous:(id)sender
{
    [[self hub] previous];
    [[self hub] refresh];
}

/* Nothing plays after Stop, so the bar has nothing to promise. */
- (void)stop:(id)sender
{
    if ([[self hub] stop]) {
        [self expect:nil];
    }
}

- (void)usePlayer:(NSMenuItem *)sender
{
    /* The icon belongs to the player picked, not the one it replaces. */
    if ([[self hub] usePlayerWithIdentifier:[sender representedObject]]) {
        _expected = nil;
        [self show];
    }
}

@end
