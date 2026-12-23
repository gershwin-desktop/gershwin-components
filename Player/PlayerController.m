/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerController.h"
#import "PlayerController+Private.h"
#import "PlayerMenu.h"
#import "AppearanceMetrics.h"
#import "PlayerMediaInfo.h"
#import "PlayerAsync.h"
#import "GSMediaControl.h"
#import "Podcast.h"
#import "AudiobookLibrary.h"
#import "AudiobookPlayback.h"

NSString *const PlayerDefaultsVolume = @"PlayerVolume";
NSString *const PlayerDefaultsMuted = @"PlayerMuted";
NSString *const PlayerDefaultsRepeat = @"PlayerRepeatEnabled";
NSString *const PlayerDefaultsShuffle = @"PlayerShuffleEnabled";
NSString *const PlayerDefaultsMode = @"PlayerMode";
NSString *const PlayerDefaultsRadioSearch = @"PlayerRadioSearch";
NSString *const PlayerDefaultsRadioStation = @"PlayerRadioStation";
NSString *const PlayerDefaultsRadioPlaying = @"PlayerRadioPlaying";
NSString *const PlayerDefaultsPodcastSearch = @"PlayerPodcastSearch";
NSString *const PlayerDefaultsPodcastShow = @"PlayerPodcastShow";
NSString *const PlayerDefaultsPodcastEpisode = @"PlayerPodcastEpisode";
NSString *const PlayerDefaultsPodcastPosition = @"PlayerPodcastPosition";
NSString *const PlayerDefaultsPodcastPlaying = @"PlayerPodcastPlaying";
NSString *const PlayerDefaultsPlaylist = @"PlayerPlaylist";
NSString *const PlayerDefaultsAudiobook = @"PlayerAudiobook";
NSString *const PlayerDefaultsAudiobookPlaying = @"PlayerAudiobookPlaying";

// Content size the window opens with
static const CGFloat kDefaultWidth = 520.0;
static const CGFloat kDefaultHeight = 560.0;
// The smallest content size, the width of five standard buttons, which
// the window has always kept.  Not METRICS_WIN_MIN_WIDTH: that is only a
// few points, so that a user can shrink any window, and leaves the
// minima to each program.
static const CGFloat kMinWidth = 500.0;
static const CGFloat kMinHeight = 400.0;

// Rows below the cover art, top to bottom
static const CGFloat kTitleHeight = 17.0;
static const CGFloat kInfoLineHeight = 14.0;
static const CGFloat kTimeRowHeight = 16.0;
static const CGFloat kTimeLabelWidth = 48.0;
static const CGFloat kTransportButtonWidth = 40.0;
static const CGFloat kTransportButtonHeight = 24.0;
static const CGFloat kVolumeSliderWidth = 120.0;
// The stream screens' lines above the volume: the radio text in the small
// system font, the gap under the status, and the status in bold
static const CGFloat kRadioTextHeight = 15.0;
static const CGFloat kRadioTextGap = 4.0;
static const CGFloat kStatusHeight = 17.0;
// How much higher the bottom edge is at the sides than in the middle, and
// how round its corners are
static const CGFloat kBottomCurveDepth = 18.0;
static const CGFloat kBottomCornerRadius = 10.0;

// Arrow keys move this far through a track
static const NSTimeInterval kSkipSeconds = 5.0;
static const float kVolumeStep = 0.05f;
// How long browsing the covers must rest before the track under the
// cursor plays, so flicking through them does not start every track
static const NSTimeInterval kBrowseDelay = 0.5;

@implementation PlayerController

@synthesize mainWindow;

#pragma mark - Init

- (instancetype)init
{
    self = [super init];
    if (self) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        // Earlier versions kept one volume per mode; the local one wins
        [defaults registerDefaults:@{PlayerDefaultsVolume:
            [defaults objectForKey:@"PlayerLocalVolume"] ?: @0.8f}];

        StreamPlayer *media = [[[StreamPlayer alloc] init] autorelease];
        session = [[PlayerSession alloc] initWithMedia:media];
        [session setDelegate:self];
        [session setMediaFactory:^id<MediaPlayback>(void) {
            return [[[StreamPlayer alloc] init] autorelease];
        }];
        [session setVolume:[defaults floatForKey:PlayerDefaultsVolume]];
        [session setMuted:[defaults boolForKey:PlayerDefaultsMuted]];
        [[session playlist] setRepeat:[defaults boolForKey:PlayerDefaultsRepeat]];
        [[session playlist] setShuffle:[defaults boolForKey:PlayerDefaultsShuffle]];

        // The files of a book follow each other without a cross-fade, as
        // the parts of one recording
        bookSession = [[PlayerSession alloc] initWithMedia:[[[StreamPlayer alloc] init] autorelease]];
        [bookSession setDelegate:self];
        [bookSession setCrossfadeDuration:0];
        [bookSession setVolume:[session volume]];
        [bookSession setMuted:[session muted]];
        bookPlayback = [[AudiobookPlayback alloc] initWithSession:bookSession
                                                          library:[AudiobookLibrary sharedLibrary]];

        [self applyFadePreference];
        /* Preferences stays open while playing, so a fade setting takes
           effect as soon as it is changed there */
        [[NSNotificationCenter defaultCenter]
            addObserver:self
               selector:@selector(applyFadePreference)
                   name:PlayerFadePreferenceDidChangeNotification
                 object:nil];

        coverImages = [[NSMutableDictionary alloc] init];
        streamTitles = [[NSMutableDictionary alloc] init];
        pendingFlowIndex = NSNotFound;
        playerMode = PlayerModeLocal;

        ytdlpBackend = [[YTDLPBackend alloc] init];
        [ytdlpBackend setDelegate:self];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [positionTimer invalidate];
    [fadeTimer invalidate];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [session setDelegate:nil];
    [session release];
    [bookSaveTimer invalidate];
    [bookSession setDelegate:nil];
    [bookSession release];
    [bookPlayback release];
    [shownBook release];
    [bookCovers release];
    [coverImages release];
    [streamTitles release];
    [currentItemName release];
    [currentItemDetails release];
    [playImage release];
    [pauseImage release];
    [pendingRadioStation release];
    [restoredRadioStation release];
    [currentPlayingEpisode release];
    [currentPlayingPodcast release];
    [pendingResumeEpisodeIdentifier release];
    [ytdlpBackend setDelegate:nil];
    [ytdlpBackend release];
    [preferencesController release];
    [fadeStartDate release];
    [mediaRemoteConnection release];
    [mediaRemote release];
    [mainWindow setToolbar:nil];
    [toolbars invalidate];
    [toolbars release];
    [mainWindow release];
    [super dealloc];
}

#pragma mark - Application delegate

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    NSArray *args = [[NSProcessInfo processInfo] arguments];
    if ([args containsObject:@"-h"] || [args containsObject:@"--help"]) {
        printf("Usage: Player [file-or-folder ...]\n\n"
               "Plays the given media files, or all media files in the given\n"
               "folders, one after the other.\n");
        exit(0);
    }

    [NSApp setMainMenu:[PlayerMenu mainMenuWithTarget:self]];
    [self createWindow];
    [self render];
    [self updateTrackInfo];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    // Serve the media remote so other programs in this session can pause
    // playback while they need the sound (Whisper, while recording).
    // Requests arrive on this run loop, so they may talk to us directly.
    mediaRemote = [[PlayerMediaRemote alloc] initWithPlayer:self];
    NSConnection *conn = [[NSConnection alloc] init];
    [conn setRootObject:mediaRemote];
    @try {
        if ([conn registerName:GSMediaPlayer2PlayerServiceName]) {
            // Also while an alert or a menu is open, so neither stalls a
            // client that asked for silence. NSRunLoopCommonModes would not
            // do it: GNUstep runs no loop in that mode. Connections from
            // clients take over these modes.
            [conn addRequestMode:NSModalPanelRunLoopMode];
            [conn addRequestMode:NSEventTrackingRunLoopMode];
            mediaRemoteConnection = conn;
            // Menu looks for a player only now and then while none
            // runs, so it is told that one is there now.
            [GSMediaControlProxy() refresh];
        } else {
            NSLog(@"Player: cannot register %@, remote control is off",
                  GSMediaPlayer2PlayerServiceName);
            [conn release];
        }
    } @catch (NSException *e) {
        NSLog(@"Player: cannot register %@: %@",
              GSMediaPlayer2PlayerServiceName, e);
        [conn release];
    }

    // Files given at launch were opened already and take precedence over
    // the list and the radio mode of the last run.
    if ([[session playlist] count] == 0) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [session restoreState:[defaults dictionaryForKey:PlayerDefaultsPlaylist]];
        [self playlistDidChange];
        NSInteger mode = [defaults integerForKey:PlayerDefaultsMode];
        if (mode == PlayerModeRadio || mode == PlayerModePodcast || mode == PlayerModeAudiobook) {
            [self switchToMode:(PlayerMode)mode resuming:YES];
        }
    }
    // Outlined before it shows, so it never appears as a rectangle first
    [self updateWindowShape];
    [mainWindow makeKeyAndOrderFront:self];
    [mainWindow makeFirstResponder:contentView];
}

- (void)application:(NSApplication *)application openFiles:(NSArray *)filenames
{
    [self openPaths:filenames];
    [application replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}

- (BOOL)application:(NSApplication *)application openFile:(NSString *)filename
{
    return [self openPaths:@[filename]];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return YES;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    if (quittingAfterFade) {
        return NSTerminateNow;
    }
    // Kept before the fade-out below stops the playback
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:[session stateToRemember] forKey:PlayerDefaultsPlaylist];
    if (playerMode == PlayerModePodcast && currentPlayingEpisode != nil) {
        [self savePodcastPlaybackStateForQuit];
    }
    if (playerMode == PlayerModeAudiobook) {
        [self saveAudiobookStateForQuit];
    }
    [defaults synchronize];

    BOOL radioPlaying = [[RadioManager sharedManager] isPlaying]
        || [bookSession state] == PlayerPlaybackPlaying;
    if (([session state] != PlayerPlaybackPlaying && !radioPlaying)
        || [PreferencesController fadeDuration] <= 0) {
        return NSTerminateNow;
    }

    // Fade the sound out behind the scenes instead of cutting it off
    [[NSApp windows] makeObjectsPerformSelector:@selector(orderOut:) withObject:nil];
    fadeStartVolume = [self volume];
    [fadeStartDate release];
    fadeStartDate = [[NSDate alloc] init];
    fadeTimer = [NSTimer scheduledTimerWithTimeInterval:0.02
                                                 target:self
                                               selector:@selector(fadeOutTick:)
                                               userInfo:nil
                                                repeats:YES];
    return NSTerminateLater;
}

- (void)fadeOutTick:(NSTimer *)timer
{
    CGFloat t = MIN(1.0, -[fadeStartDate timeIntervalSinceNow] / [PreferencesController fadeDuration]);
    // Smoothstep, so the fade starts and ends gently
    CGFloat remaining = 1.0 - t * t * (3.0 - 2.0 * t);
    [self applyVolume:fadeStartVolume * remaining];

    if (t >= 1.0) {
        [fadeTimer invalidate];
        fadeTimer = nil;
        [session stop];
        [bookSession stop];
        [[RadioManager sharedManager] stop];
        quittingAfterFade = YES;
        [NSApp replyToApplicationShouldTerminate:YES];
    }
}

#pragma mark - Window

- (NSTextField *)labelWithFont:(NSFont *)font
{
    NSTextField *label = PlayerMakeLabel(font);
    [contentView addSubview:label];
    return label;
}

// Buttons do not take the keyboard focus, so Space always plays and
// pauses instead of pressing the button clicked last.
- (NSButton *)iconButtonWithImage:(NSImage *)image title:(NSString *)title
                           action:(SEL)action
{
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setImage:image];
    // The title is not drawn; it names the button for tooltips and tools
    [button setTitle:title];
    [button setToolTip:title];
    [button setImagePosition:NSImageOnly];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setRefusesFirstResponder:YES];
    [button setTarget:self];
    [button setAction:action];
    [contentView addSubview:button];
    return button;
}

- (void)createWindow
{
    NSRect frame = NSMakeRect(0, 0, kDefaultWidth, kDefaultHeight);
    mainWindow = [[PlayerWindow alloc] initWithContentRect:frame
                                                 styleMask:NSTitledWindowMask
                                                         | NSClosableWindowMask
                                                         | NSMiniaturizableWindowMask
                                                         | NSResizableWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
    [mainWindow setTitle:NSLocalizedString(@"Player", nil)];
    [mainWindow setDelegate:self];
    // Owned by the controller, whose timers keep updating its views until
    // the app quits: closing the window (title bar) ends the app with the
    // same fade-out as quitting, and must not free it before that
    [mainWindow setReleasedWhenClosed:NO];
    [mainWindow setContentMinSize:NSMakeSize(kMinWidth, kMinHeight)];

    contentView = [[[PlayerContentView alloc] initWithFrame:frame controller:self] autorelease];
    [mainWindow setContentView:contentView];
    [mainWindow setInitialFirstResponder:contentView];

    flowView = [[[ItemFlowView alloc] initWithFrame:NSZeroRect] autorelease];
    [flowView setDataSource:self];
    [flowView setDelegate:self];
    [contentView addSubview:flowView];

    videoView = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    [videoView setHidden:YES];
    [contentView addSubview:videoView];
    videoRenderView = [[[VideoRenderView alloc] initWithFrame:NSZeroRect] autorelease];
    [videoRenderView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [videoView addSubview:videoRenderView];


    // Small, beside text: over the covers the carousel's GL subwindow would
    // hide it
    progressIndicator = [[[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 16, 16)] autorelease];
    [progressIndicator setControlSize:NSSmallControlSize];
    [progressIndicator setStyle:NSProgressIndicatorSpinningStyle];
    [progressIndicator setDisplayedWhenStopped:NO];
    [contentView addSubview:progressIndicator];

    titleLabel = [self labelWithFont:METRICS_FONT_SYSTEM_BOLD_13];
    artistLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];
    albumLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];
    detailsLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [detailsLabel setTextColor:[NSColor disabledControlTextColor]];

    currentTimeLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [currentTimeLabel setAlignment:NSRightTextAlignment];
    timeSlider = [[[NSSlider alloc] initWithFrame:NSZeroRect] autorelease];
    [timeSlider setMinValue:0.0];
    [timeSlider setMaxValue:1.0];
    // Seek once, when the knob is let go; decoding restarts at every seek
    [timeSlider setContinuous:NO];
    [timeSlider setTarget:self];
    [timeSlider setAction:@selector(seekToTime:)];
    [timeSlider setRefusesFirstResponder:YES];
    [contentView addSubview:timeSlider];
    totalTimeLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];

    playImage = [[self iconPlay] retain];
    pauseImage = [[self iconPause] retain];
    previousButton = [self iconButtonWithImage:[self iconPrevious] title:NSLocalizedString(@"Previous", @"")
                                        action:@selector(previousTrack:)];
    playButton = [self iconButtonWithImage:playImage title:NSLocalizedString(@"Play", @"")
                                    action:@selector(playPause:)];
    stopButton = [self iconButtonWithImage:[self iconStop] title:NSLocalizedString(@"Stop", @"")
                                    action:@selector(stop:)];
    nextButton = [self iconButtonWithImage:[self iconNext] title:NSLocalizedString(@"Next", @"")
                                    action:@selector(nextTrack:)];

    volumeLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [volumeLabel setStringValue:NSLocalizedString(@"Volume:", @"")];
    [volumeLabel setAlignment:NSRightTextAlignment];
    volumeSlider = [[[NSSlider alloc] initWithFrame:NSZeroRect] autorelease];
    [volumeSlider setMinValue:0.0];
    [volumeSlider setMaxValue:1.0];
    [volumeSlider setFloatValue:[self volume]];
    [volumeSlider setContinuous:YES];
    [volumeSlider setTarget:self];
    [volumeSlider setAction:@selector(volumeChanged:)];
    [volumeSlider setRefusesFirstResponder:YES];
    [contentView addSubview:volumeSlider];

    muteCheckbox = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [muteCheckbox setButtonType:NSSwitchButton];
    [muteCheckbox setTitle:NSLocalizedString(@"Mute", @"")];
    // Small, like the Volume: label it shares the row with
    [[muteCheckbox cell] setControlSize:NSSmallControlSize];
    [muteCheckbox setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [muteCheckbox setState:[session muted] ? NSOnState : NSOffState];
    [muteCheckbox setRefusesFirstResponder:YES];
    [muteCheckbox setTarget:self];
    [muteCheckbox setAction:@selector(toggleMute:)];
    [contentView addSubview:muteCheckbox];

    [self createRadioViews];
    [self createPodcastViews];
    [self createAudiobookViews];
    toolbars = [[PlayerToolbars alloc] initWithRadioSearchField:searchField
                                             podcastSearchField:podcastSearchField
                                                subscribeButton:subscribeButton
                                                     backButton:backButton];

    // Restoring the frame resizes the window, which lays out all views, so
    // they must all exist by now
    if (![mainWindow setFrameUsingName:@"PlayerWindow"]) {
        [mainWindow center];
    }
    [mainWindow setFrameAutosaveName:@"PlayerWindow"];
    [self layoutSubviews];
}

#pragma mark - Icons

- (NSImage *)iconOfSize:(NSSize)size drawing:(void (^)(void))drawBlock
{
    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image lockFocus];
    [[NSColor controlTextColor] set];
    drawBlock();
    [image unlockFocus];
    return [image autorelease];
}

- (NSImage *)iconPrevious
{
    return [self iconOfSize:NSMakeSize(12, 10) drawing:^{
        NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 2, 10)];
        [p moveToPoint:NSMakePoint(12, 0)];
        [p lineToPoint:NSMakePoint(3, 5)];
        [p lineToPoint:NSMakePoint(12, 10)];
        [p closePath];
        [p fill];
    }];
}

- (NSImage *)iconPlay
{
    return [self iconOfSize:NSMakeSize(10, 10) drawing:^{
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(1, 0)];
        [p lineToPoint:NSMakePoint(10, 5)];
        [p lineToPoint:NSMakePoint(1, 10)];
        [p closePath];
        [p fill];
    }];
}

- (NSImage *)iconPause
{
    return [self iconOfSize:NSMakeSize(10, 10) drawing:^{
        NSRectFill(NSMakeRect(1, 0, 3, 10));
        NSRectFill(NSMakeRect(6, 0, 3, 10));
    }];
}

- (NSImage *)iconStop
{
    return [self iconOfSize:NSMakeSize(10, 10) drawing:^{
        NSRectFill(NSMakeRect(1, 1, 8, 8));
    }];
}

- (NSImage *)iconNext
{
    return [self iconOfSize:NSMakeSize(12, 10) drawing:^{
        NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSMakeRect(10, 0, 2, 10)];
        [p moveToPoint:NSMakePoint(0, 0)];
        [p lineToPoint:NSMakePoint(9, 5)];
        [p lineToPoint:NSMakePoint(0, 10)];
        [p closePath];
        [p fill];
    }];
}

#pragma mark - Layout

- (void)windowDidResize:(NSNotification *)notification
{
    // -showToolbar: lays out once the window has its frame back
    if (switchingToolbar) {
        return;
    }
    [self layoutSubviews];
    [self updateWindowShape];
}

// The bottom edge curves gently, like the case of a device; in full screen
// the picture fills the screen to its corners
- (void)updateWindowShape
{
    [mainWindow setBottomCurveDepth:isFullscreen ? 0 : kBottomCurveDepth
                       cornerRadius:kBottomCornerRadius];
}

- (void)layoutSubviews
{
    [self showScreen:[self viewState]];
}

// The views of a screen, as the view state says, then their geometry.
// Views are shown and hidden here and nowhere else.
- (void)showScreen:(PlayerViewState)view
{
    PlayerViewVisibility v = view.visible;
    [flowView setHidden:!v.carousel];
    [videoView setHidden:!v.video];
    [self setViews:[self trackInfoViews] hidden:!v.trackInfo];
    [timeSlider setHidden:!v.positionSlider];
    [self setViews:@[currentTimeLabel, totalTimeLabel] hidden:!(v.positionSlider || v.timeline)];
    [searchField setHidden:!v.radioSearch];
    [radioTextLabel setHidden:!v.radioText];
    [statusLabel setHidden:!v.status];
    [self setViews:@[podcastSearchField, subscribeButton] hidden:!v.podcastSearch];
    [self setViews:@[backButton, episodeScrollView, showNotesScrollView] hidden:!v.episodes];
    [bookScrollView setHidden:!v.audiobooks];
    [self setViews:@[booksBackButton, addBookmarkButton, speedPopUp, chapterScrollView,
                     bookmarkScrollView] hidden:!v.bookDetail];
    // Both use the time labels; only a book's screen has its timeline
    [bookTimelineView setHidden:!(v.timeline && v.bookDetail)];
    [podcastTimelineView setHidden:!(v.timeline && !v.bookDetail)];
    [self showToolbar:v.toolbar ? [toolbars toolbarForScreen:view.screen] : nil];
    [self setViews:[self transportViews] hidden:!v.transport];
    [self setViews:[self volumeViews] hidden:!v.volume];
    [contentView setBlackBackground:isFullscreen];
    if (!isFullscreen) {
        [flowView setUncoveredRects:nil];
    }

    if (isFullscreen) {
        [self layoutFullscreen];
    } else if (view.screen == PlayerViewScreenRadio) {
        [self layoutRadioMode];
    } else if (view.screen == PlayerViewScreenPodcastShows
               || view.screen == PlayerViewScreenPodcastEpisodes) {
        [self layoutPodcastMode];
    } else if (view.screen == PlayerViewScreenAudiobooks
               || view.screen == PlayerViewScreenAudiobookChapters) {
        [self layoutAudiobookMode];
    } else {
        [self layoutLocalMode];
    }
    shownScreen = view.screen;
    shownFullscreen = isFullscreen;
    shownVideo = v.video;
    screenShown = YES;
    [contentView setNeedsDisplay:YES];
}

// A screen's toolbar, or none. The window keeps its frame, so the toolbar
// takes its room from the content, as the bar drawn in the content did,
// and switching screens does not make the window jump.
- (void)showToolbar:(NSToolbar *)toolbar
{
    if ([mainWindow toolbar] == toolbar) {
        return;
    }
    NSRect frame = [mainWindow frame];
    switchingToolbar = YES;
    [mainWindow setToolbar:toolbar];
    [mainWindow setFrame:frame display:YES];
    switchingToolbar = NO;
}

- (void)setViews:(NSArray *)views hidden:(BOOL)hidden
{
    for (NSView *view in views) {
        [view setHidden:hidden];
    }
}

- (NSArray *)trackInfoViews
{
    return @[titleLabel, artistLabel, albumLabel, detailsLabel];
}

- (NSArray *)positionViews
{
    return @[currentTimeLabel, timeSlider, totalTimeLabel];
}

- (NSArray *)transportViews
{
    return @[previousButton, playButton, stopButton, nextButton];
}

- (NSArray *)volumeViews
{
    return @[volumeLabel, volumeSlider, muteCheckbox];
}

- (void)layoutTransportCenteredAt:(CGFloat)midX y:(CGFloat)y
{
    // The buttons touch, so they read as one control
    NSArray *buttons = [self transportViews];
    CGFloat x = floor(midX - [buttons count] * kTransportButtonWidth / 2.0);
    for (NSButton *button in buttons) {
        [button setFrame:NSMakeRect(x, y, kTransportButtonWidth, kTransportButtonHeight)];
        x += kTransportButtonWidth;
    }
}

// Volume label, slider and Mute as one centered group
- (void)layoutVolumeCenteredAt:(CGFloat)midX y:(CGFloat)y
{
    PlayerLayoutVolumeRow(volumeLabel, volumeSlider, muteCheckbox, kVolumeSliderWidth, midX, y);
}

// Radio, Podcasts and Audiobooks share the rows at the bottom: the
// transport, the volume, the radio text's line (kept free where there is
// none, so the status stays put when switching) and the status. Returns
// where the content above them starts.
- (CGFloat)layoutStreamControlsFrom:(CGFloat)left to:(CGFloat)right
{
    NSRect bounds = [contentView bounds];
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    [self layoutTransportCenteredAt:NSMidX(bounds) y:y];
    y += kTransportButtonHeight + METRICS_SPACE_12;

    [self layoutVolumeCenteredAt:NSMidX(bounds) y:y];
    y += METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;

    [radioTextLabel setFrame:NSMakeRect(left, y, right - left, kRadioTextHeight)];
    y += kRadioTextHeight + kRadioTextGap;
    [statusLabel setFrame:NSMakeRect(left, y, right - left, kStatusHeight)];
    [self placeRadioSpinner];
    return y + kStatusHeight + METRICS_SPACE_12;
}

// The height of the row -layoutTimelineRowFrom:to:y: lays out
- (CGFloat)timelineRowHeight
{
    return kTimeRowHeight;
}

- (void)layoutPositionRowFrom:(CGFloat)left to:(CGFloat)right y:(CGFloat)y
{
    [currentTimeLabel setFrame:NSMakeRect(left, y, kTimeLabelWidth, kTimeRowHeight)];
    CGFloat sliderX = left + kTimeLabelWidth + METRICS_SPACE_8;
    CGFloat sliderRight = right - kTimeLabelWidth - METRICS_SPACE_8;
    [timeSlider setFrame:NSMakeRect(sliderX, y, sliderRight - sliderX, kTimeRowHeight)];
    [totalTimeLabel setFrame:NSMakeRect(sliderRight + METRICS_SPACE_8, y,
                                        kTimeLabelWidth, kTimeRowHeight)];
}

// Same row geometry as -layoutPositionRowFrom:to:y:, but for Podcast mode's
// chapter-marked timeline in place of the plain slider.
- (void)layoutTimelineRowFrom:(CGFloat)left to:(CGFloat)right y:(CGFloat)y
{
    [currentTimeLabel setFrame:NSMakeRect(left, y, kTimeLabelWidth, kTimeRowHeight)];
    CGFloat timelineX = left + kTimeLabelWidth + METRICS_SPACE_8;
    CGFloat timelineRight = right - kTimeLabelWidth - METRICS_SPACE_8;
    [podcastTimelineView setFrame:NSMakeRect(timelineX, y, timelineRight - timelineX, kTimeRowHeight)];
    [totalTimeLabel setFrame:NSMakeRect(timelineRight + METRICS_SPACE_8, y,
                                        kTimeLabelWidth, kTimeRowHeight)];
}

// Laid out from the bottom up: bottom row, transport, position, track
// info; the cover art takes whatever height is left at the top.
- (void)layoutLocalMode
{
    NSRect bounds = [contentView bounds];
    CGFloat W = NSWidth(bounds);
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat right = W - METRICS_CONTENT_SIDE_MARGIN;

    // The transport sits at the bottom in the middle, where the curved
    // bottom edge is lowest
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    [self layoutTransportCenteredAt:NSMidX(bounds) y:y];
    y += kTransportButtonHeight + METRICS_SPACE_12;

    [self layoutVolumeCenteredAt:NSMidX(bounds) y:y];
    y += METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;

    [self layoutPositionRowFrom:left to:right y:y];
    y += kTimeRowHeight + METRICS_SPACE_12;

    // Title on top, then artist, album and the details line
    CGFloat infoWidth = right - left;
    [detailsLabel setFrame:NSMakeRect(left, y, infoWidth, kInfoLineHeight)];
    y += kInfoLineHeight + 2;
    [albumLabel setFrame:NSMakeRect(left, y, infoWidth, kInfoLineHeight)];
    y += kInfoLineHeight + 2;
    [artistLabel setFrame:NSMakeRect(left, y, infoWidth, kInfoLineHeight)];
    y += kInfoLineHeight + 2;
    [titleLabel setFrame:NSMakeRect(left, y, infoWidth - 16 - METRICS_SPACE_8, kTitleHeight)];
    [progressIndicator setFrameOrigin:NSMakePoint(right - 16, y)];
    y += kTitleHeight + METRICS_SPACE_12;

    NSRect cover = NSMakeRect(0, y, W, NSHeight(bounds) - y);
    [self setPictureFrame:cover];
}

// The carousel draws in an X subwindow of its own (OpenGL) that stays on
// screen when the view is hidden; while video plays it is parked outside
// the window instead, or it would cover the picture, and so it is when it
// has no room (audiobooks, podcast episodes): X refuses a window of no size.
- (void)setPictureFrame:(NSRect)frame
{
    [flowView setFrame:PlayerSubwindowFrame(frame, ![videoView isHidden])];
    // NSOpenGLView does not always follow its frame: not before it has
    // drawn, and not when only the window around it changed size.  Until
    // the context is attached (it never is at a scale factor other than
    // 1) there is no subwindow to move, and making it current would raise.
    NSOpenGLContext *gl = [flowView openGLContext];
    if ([gl view] == flowView) {
        [gl makeCurrentContext];
        [flowView update];
        [flowView reshape];
    }
    [flowView setNeedsDisplay:YES];
    [videoView setFrame:frame];
    [videoRenderView setFrame:[videoView bounds]];
    [self updateVideoOutputSize];
}

// Frames are converted to the size they are shown at, in device pixels
- (void)updateVideoOutputSize
{
    NSSize size = [videoRenderView bounds].size;
    NSWindow *window = [videoRenderView window];
    CGFloat scale = 1.0;
    if ([window respondsToSelector:@selector(backingScaleFactor)]) {
        scale = MAX(1.0, [window backingScaleFactor]);
    }
    [session setVideoOutputSize:NSMakeSize(ceil(size.width * scale),
                                           ceil(size.height * scale))];
}

- (void)layoutFullscreen
{
    NSRect bounds = [contentView bounds];
    // Only the buttons (PlayerViewState): their bezels fill what the
    // picture gives up for them, while a text would stand on a black patch
    // The picture has the whole screen
    [self setPictureFrame:bounds];
    [self layoutTransportCenteredAt:NSMidX(bounds) y:METRICS_SPACE_16];

    // The picture is drawn in a window of its own that would cover the
    // buttons: it is cut away where they are, so they show on it
    NSRect transport = NSUnionRect([previousButton frame], [nextButton frame]);
    [flowView setUncoveredRects:@[[NSValue valueWithRect:
        [flowView convertRect:transport fromView:contentView]]]];
}

#pragma mark - Full screen

- (IBAction)toggleFullscreen:(id)sender
{
    if (isFullscreen) {
        [self exitFullscreen];
    } else {
        [self enterFullscreen];
    }
}

- (void)setOverlayTextColor:(NSColor *)color
{
    [currentTimeLabel setTextColor:color];
    [totalTimeLabel setTextColor:color];
    [statusLabel setTextColor:color];
}

- (void)enterFullscreen
{
    if (isFullscreen) {
        return;
    }
    isFullscreen = YES;
    // Nothing to resize with in full screen
    [mainWindow setShowsResizeIndicator:NO];
    PlayerSetWindowFullScreen(mainWindow, YES);
    [self setOverlayTextColor:[NSColor whiteColor]];
    [self layoutSubviews];
    [self revalidateMenu];
}

- (void)exitFullscreen
{
    if (!isFullscreen) {
        return;
    }
    isFullscreen = NO;
    [mainWindow setShowsResizeIndicator:YES];
    [flowView setUncoveredRects:nil];
    [self setOverlayTextColor:[NSColor controlTextColor]];
    PlayerSetWindowFullScreen(mainWindow, NO);
    [self layoutSubviews];
    [self revalidateMenu];
}

#pragma mark - Keyboard and drops

- (BOOL)handleKeyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    if ([chars length] == 0) {
        return NO;
    }
    if ([event modifierFlags] & (NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask)) {
        return NO;
    }

    switch ([chars characterAtIndex:0]) {
    case ' ':
        [self playPause:nil];
        return YES;
    case 0x1b:  // Escape
        if (isFullscreen) {
            [self exitFullscreen];
            return YES;
        }
        return NO;
    case NSLeftArrowFunctionKey:
        if (playerMode == PlayerModeAudiobook) {
            [self audiobookSkipBy:-kSkipSeconds];
            return YES;
        }
        [session skipBy:-kSkipSeconds];
        [self renderPosition];
        return YES;
    case NSRightArrowFunctionKey:
        if (playerMode == PlayerModeAudiobook) {
            [self audiobookSkipBy:kSkipSeconds];
            return YES;
        }
        [session skipBy:kSkipSeconds];
        [self renderPosition];
        return YES;
    case NSUpArrowFunctionKey:
        [self increaseVolume:nil];
        return YES;
    case NSDownArrowFunctionKey:
        [self decreaseVolume:nil];
        return YES;
    default:
        return NO;
    }
}

- (void)contentViewDragEntered:(BOOL)entered
{
    dragHover = entered;
    [self render];
}

- (void)handleDroppedFiles:(NSArray *)paths
{
    // On the audiobooks screens what is dropped is a book to add
    if (playerMode == PlayerModeAudiobook) {
        [self addAudiobookPaths:paths];
        return;
    }
    NSArray *files = [self mediaFilesInPaths:paths];
    if ([files count] == 0) {
        [self showNoMediaAlert];
        return;
    }
    [self requestMode:PlayerModeRequestLocalItems];
    [session addItems:files];
    [self playlistDidChange];
}

#pragma mark - Opening

- (NSArray *)mediaExtensions
{
    return @[@"mp3", @"wav", @"aiff", @"aif", @"m4a", @"aac", @"flac", @"ogg", @"oga",
             @"opus", @"wma", @"mp4", @"m4v", @"mov", @"avi", @"mkv", @"webm", @"flv",
             @"wmv", @"mpg", @"mpeg"];
}

- (BOOL)isMediaFile:(NSString *)path
{
    return [[self mediaExtensions] containsObject:[[path pathExtension] lowercaseString]];
}

// Files in the order given; folders are searched and contribute their
// media files sorted by path, so albums play in track order.
- (NSArray *)mediaFilesInPaths:(NSArray *)paths
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in paths) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:path isDirectory:&isDir]) {
            continue;
        }
        if (!isDir) {
            if ([self isMediaFile:path]) {
                [result addObject:path];
            }
            continue;
        }
        NSMutableArray *found = [NSMutableArray array];
        for (NSString *sub in [fm enumeratorAtPath:path]) {
            NSString *full = [path stringByAppendingPathComponent:sub];
            if ([self isMediaFile:full]
                && [fm fileExistsAtPath:full isDirectory:&isDir] && !isDir) {
                [found addObject:full];
            }
        }
        [found sortUsingSelector:@selector(localizedStandardCompare:)];
        [result addObjectsFromArray:found];
    }
    return result;
}

- (void)showNoMediaAlert
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:NSLocalizedString(@"No Audio or Video Files", @"")];
    [alert setInformativeText:NSLocalizedString(@"None of the items you opened is an audio or video file.", @"")];
    [alert runModal];
}

- (BOOL)openPaths:(NSArray *)paths
{
    NSArray *files = [self mediaFilesInPaths:paths];
    if ([files count] == 0) {
        [self showNoMediaAlert];
        return NO;
    }
    [self requestMode:PlayerModeRequestLocalItems];
    [session openItems:files];
    [self playlistDidChange];
    PlayerPlaybackState state = [session state];
    return state == PlayerPlaybackOpening || state == PlayerPlaybackPlaying;
}

- (IBAction)openFile:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseFiles:YES];
    [panel setCanChooseDirectories:YES];
    [panel setAllowsMultipleSelection:YES];
    [panel setAllowedFileTypes:[self mediaExtensions]];
    [panel setTitle:NSLocalizedString(@"Open", @"")];
    if ([panel runModal] != NSFileHandlingPanelOKButton) {
        return;
    }
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *url in [panel URLs]) {
        [paths addObject:[url path]];
    }
    [self openPaths:paths];
}

- (IBAction)openURL:(id)sender
{
    NSString *url = [self runURLDialog];
    if ([url length] == 0) {
        return;
    }
    NSString *lower = [url lowercaseString];
    BOOL web = [lower hasPrefix:@"http://"] || [lower hasPrefix:@"https://"];
    NSString *ext = [[[NSURL URLWithString:url] path] pathExtension];
    BOOL directMedia = [[self mediaExtensions] containsObject:[ext lowercaseString]]
        || [@[@"m3u8", @"m3u", @"pls"] containsObject:[ext lowercaseString]];

    // Web pages (YouTube and the like) need yt-dlp to find the media in
    // them; media URLs and other schemes (rtsp, mms) play directly.
    if (!web || directMedia) {
        [self playStreamURL:url title:nil];
        return;
    }
    [ytdlpBackend setYtdlpPath:[PreferencesController ytdlpPath]];
    if (![ytdlpBackend checkAvailability]) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText:NSLocalizedString(@"Playing Web Videos Requires yt-dlp", @"")];
        [alert setInformativeText:NSLocalizedString(@"To play videos from web pages, "
            @"install yt-dlp with your package manager, or set its location in Preferences.\n\n"
            @"Links to media files and radio streams play without it.", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Open Preferences", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Play Directly", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
        NSInteger answer = [alert runModal];
        if (answer == NSAlertFirstButtonReturn) {
            [self openPreferences:sender];
        } else if (answer == NSAlertSecondButtonReturn) {
            [self playStreamURL:url title:nil];
        }
        return;
    }
    [ytdlpBackend setFormatSpec:[PreferencesController selectedFormat]];
    [ytdlpBackend resolveURL:url];
    [self render];
}

- (void)playStreamURL:(NSString *)url title:(NSString *)title
{
    [self requestMode:PlayerModeRequestLocalItems];
    if ([title length] > 0) {
        [streamTitles setObject:title forKey:url];
    }
    [session openItems:@[url]];
    [self playlistDidChange];
}

- (NSString *)runURLDialog
{
    return [self runTextDialogTitled:NSLocalizedString(@"Open URL", @"")
                              prompt:NSLocalizedString(@"Address of a media file, radio stream, or video page:", @"")
                         placeholder:@"https://" okTitle:NSLocalizedString(@"Open", @"")];
}

- (NSString *)runTextDialogTitled:(NSString *)title prompt:(NSString *)prompt
                      placeholder:(NSString *)placeholder okTitle:(NSString *)okTitle
{
    // Laid out as SoundLibrary's prompts, which ask for the same things
    // (a podcast's address): the prompt wraps instead of being cut, the
    // field METRICS_SPACE_8 under it, the buttons METRICS_SPACE_16 under
    // the field and as wide as their titles need
    CGFloat width = METRICS_ALERT_MIN_WIDTH;
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat inner = width - 2 * left;
    NSTextField *message = PlayerMakeLabel(METRICS_FONT_SYSTEM_REGULAR_13);
    [[message cell] setWraps:YES];
    [[message cell] setLineBreakMode:NSLineBreakByWordWrapping];
    [message setStringValue:prompt];
    CGFloat messageHeight = PlayerLabelHeight(message, inner);
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + messageHeight + METRICS_SPACE_8
        + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT
        + METRICS_CONTENT_BOTTOM_MARGIN;
    NSPanel *panel = [[[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                 styleMask:NSTitledWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO] autorelease];
    [panel setTitle:title];
    NSView *cv = [panel contentView];

    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - messageHeight;
    [message setFrame:NSMakeRect(left, y, inner, messageHeight)];
    [cv addSubview:message];

    y -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    NSTextField *input = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(left, y, inner, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [input setEditable:YES];
    [input setSelectable:YES];
    [input setBezeled:YES];
    [input setDrawsBackground:YES];
    if (placeholder) {
        [[input cell] setPlaceholderString:placeholder];
    }
    [cv addSubview:input];

    // The default button at the lower right, Cancel to its left
    NSButton *ok = PlayerMakePushButton(okTitle);
    [ok setKeyEquivalent:@"\r"];
    [ok setTarget:NSApp];
    [ok setAction:@selector(stopModal)];
    NSButton *cancel = PlayerMakePushButton(NSLocalizedString(@"Cancel", @""));
    [cancel setKeyEquivalent:@"\e"];
    [cancel setTarget:NSApp];
    [cancel setAction:@selector(abortModal)];
    CGFloat x = width - left;
    for (NSButton *button in @[ok, cancel]) {
        x -= NSWidth([button frame]);
        [button setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
        [cv addSubview:button];
        x -= METRICS_BUTTON_HORIZ_INTERSPACE;
    }

    [panel setInitialFirstResponder:input];
    PlayerPlaceDialog(panel, mainWindow);
    NSInteger response = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    if (response != NSRunStoppedResponse) {
        return nil;
    }
    return [[input stringValue] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (IBAction)openPreferences:(id)sender
{
    if (!preferencesController) {
        preferencesController = [[PreferencesController alloc] init];
    }
    [preferencesController showPreferencesWindow:mainWindow];
}

- (void)applyFadePreference
{
    NSTimeInterval duration = [PreferencesController fadeDuration];
    [session setFadeDuration:duration];
    [bookSession setFadeDuration:duration];
    [[RadioManager sharedManager] setFadeDuration:duration];
}

#pragma mark - YTDLPBackendDelegate

- (void)ytdlpBackend:(YTDLPBackend *)backend didResolveURL:(NSString *)streamURL
               title:(NSString *)title thumbnail:(NSString *)thumbnailURL
            duration:(NSTimeInterval)duration
{
    [self playStreamURL:streamURL title:title];
}

- (void)ytdlpBackend:(YTDLPBackend *)backend didFailWithError:(NSString *)error
{
    [self render];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert setMessageText:NSLocalizedString(@"Nothing to Play on This Page", @"")];
    [alert setInformativeText:error ?: @""];
    [alert runModal];
}

- (void)ytdlpBackendDidCancel:(YTDLPBackend *)backend
{
    [self render];
}

#pragma mark - Playback commands

- (IBAction)playPause:(id)sender
{
    if (playerMode == PlayerModeRadio) {
        [self radioPlayPause];
    } else if (playerMode == PlayerModePodcast) {
        [self podcastPlayPause];
    } else if (playerMode == PlayerModeAudiobook) {
        [self audiobookPlayPause];
    } else {
        [session togglePlayPause];
    }
}

- (IBAction)stop:(id)sender
{
    if (playerMode == PlayerModeRadio) {
        [self radioStop];
    } else if (playerMode == PlayerModePodcast) {
        [self podcastStop];
    } else if (playerMode == PlayerModeAudiobook) {
        [self audiobookStop];
    } else {
        [session stop];
    }
}

- (IBAction)nextTrack:(id)sender
{
    if (playerMode == PlayerModeRadio) {
        [self radioNextStation];
    } else if (playerMode == PlayerModePodcast) {
        [self podcastNextEpisode];
    } else if (playerMode == PlayerModeAudiobook) {
        [self nextChapter:sender];
    } else {
        [session next];
    }
}

- (IBAction)previousTrack:(id)sender
{
    if (playerMode == PlayerModeRadio) {
        [self radioPreviousStation];
    } else if (playerMode == PlayerModePodcast) {
        [self podcastPreviousEpisode];
    } else if (playerMode == PlayerModeAudiobook) {
        [self previousChapter:sender];
    } else {
        [session previous];
    }
}

- (IBAction)seekToTime:(id)sender
{
    [session seekToTime:[timeSlider doubleValue]];
    [self renderPosition];
}

- (IBAction)toggleRepeat:(id)sender
{
    PlayerPlaylist *playlist = [session playlist];
    [playlist setRepeat:![playlist repeat]];
    [[NSUserDefaults standardUserDefaults] setBool:[playlist repeat] forKey:PlayerDefaultsRepeat];
    [self render];
}

- (IBAction)toggleShuffle:(id)sender
{
    PlayerPlaylist *playlist = [session playlist];
    [playlist setShuffle:![playlist shuffle]];
    [[NSUserDefaults standardUserDefaults] setBool:[playlist shuffle] forKey:PlayerDefaultsShuffle];
    [self render];
}

#pragma mark - PlayerMediaRemoteTarget

// What the media remote asks of us.  Every command is idempotent ("make
// it play", not "toggle"), so PlayerMediaRemote holds the pause bookkeeping
// above these (MediaRemote/PROTOCOL.md).

- (NSString *)mediaRemotePlaybackStatus
{
    switch ([self shownState]) {
        // Opening counts as playing - it is audible at once and a pause has
        // to silence it all the same - unless a pause is pending already
        case PlayerPlaybackOpening:
            return [self shownPausePending] ? GSMediaPlayer2Paused : GSMediaPlayer2Playing;
        case PlayerPlaybackPlaying:
            return GSMediaPlayer2Playing;
        case PlayerPlaybackPaused:
            return GSMediaPlayer2Paused;
        default:
            return GSMediaPlayer2Stopped;
    }
}

- (void)mediaRemotePlay
{
    PlayerPlaybackState state = [self shownState];
    BOOL pausedOrPending = state == PlayerPlaybackPaused
        || (state == PlayerPlaybackOpening && [self shownPausePending]);
    if (pausedOrPending || state == PlayerPlaybackStopped || state == PlayerPlaybackEmpty) {
        [self playPause:nil];
    }
}

- (void)mediaRemotePause
{
    PlayerPlaybackState state = [self shownState];
    BOOL active = state == PlayerPlaybackPlaying
        || (state == PlayerPlaybackOpening && ![self shownPausePending]);
    if (!active) {
        return;
    }
    // The same as the button: what can pause pauses, a live stream stops,
    // which is silent all the same
    [self playPause:nil];
}

- (void)mediaRemoteStop
{
    if (playerMode != PlayerModeLocal) {
        [self stop:nil];
    } else {
        [session stop];
    }
}

- (void)mediaRemoteNext
{
    [self nextTrack:nil];
}

- (void)mediaRemotePrevious
{
    [self previousTrack:nil];
}

#pragma mark - Volume

- (float)volume
{
    return [session volume];
}

// Local playback and the radio share one volume
- (void)applyVolume:(float)volume
{
    [session setVolume:volume];
    [bookSession setVolume:volume];
    [[RadioManager sharedManager] setVolume:volume];
}

- (void)setVolume:(float)volume
{
    volume = MAX(0.0f, MIN(1.0f, volume));
    [self applyVolume:volume];
    [volumeSlider setFloatValue:volume];
    [[NSUserDefaults standardUserDefaults] setFloat:volume forKey:PlayerDefaultsVolume];
}

- (IBAction)volumeChanged:(id)sender
{
    [self setVolume:[volumeSlider floatValue]];
}

- (IBAction)increaseVolume:(id)sender
{
    [self setVolume:[self volume] + kVolumeStep];
}

- (IBAction)decreaseVolume:(id)sender
{
    [self setVolume:[self volume] - kVolumeStep];
}

- (IBAction)toggleMute:(id)sender
{
    // The checkbox has already flipped when it sends this
    BOOL muted = (sender == muteCheckbox) ? ([muteCheckbox state] == NSOnState) : ![session muted];
    [session setMuted:muted];
    [bookSession setMuted:muted];
    [[RadioManager sharedManager] setMuted:muted];
    [muteCheckbox setState:muted ? NSOnState : NSOffState];
    [[NSUserDefaults standardUserDefaults] setBool:muted forKey:PlayerDefaultsMuted];
}

#pragma mark - PlayerSessionDelegate

- (void)playerSessionDidChangeState:(PlayerSession *)aSession
{
    // Read before anything below changes anything, so the media remote can
    // tell whether this callback is a real transition or the same state
    // arriving twice.
    NSString *wasStatus = [mediaRemote playbackStatus];
    if (aSession == bookSession) {
        [self audiobookSessionDidChangeState];
        [mediaRemote notePlaybackChanged];
        [mediaRemote playbackStateDidChange:wasStatus];
        return;
    }
    if (playerMode == PlayerModeLocal) {
        [self runPositionTimer:[session state] == PlayerPlaybackPlaying];
    }
    if ([session state] == PlayerPlaybackStopped || [session state] == PlayerPlaybackEmpty) {
        [self showCoverArt];
    }
    [self render];
    // Playback moved for a reason of its own: a client's pause ends here
    [mediaRemote notePlaybackChanged];
    // ... and a subscriber that is showing this state is told, which is the
    // user pressing play in this window rather than somebody asking us to.
    [mediaRemote playbackStateDidChange:wasStatus];
}

- (void)playerSessionDidChangeTrack:(PlayerSession *)aSession
{
    if (aSession == bookSession) {
        [self audiobookSessionDidChangeTrack];
        return;
    }
    [videoRenderView clear];
    [self showCoverArt];
    [self updateTrackInfo];
    [self render];

    NSUInteger index = [[session playlist] currentIndex];
    if (index != NSNotFound && index != [flowView selectedIndex]) {
        suppressFlowSelection = YES;
        [flowView setSelectedIndex:index];
        suppressFlowSelection = NO;
    }
}

- (void)playerSession:(PlayerSession *)aSession didFailToOpenItem:(NSString *)item
                error:(NSError *)error userOpened:(BOOL)userOpened
{
    NSLog(@"Player: cannot play %@: %@", item, [error localizedDescription]);
    if (aSession == bookSession) {
        // The status line says so (lastError); a missing file of a book
        // is no reason to interrupt
        return;
    }
    // The window shows every failure (the session's lastError); only what
    // the user opened is worth interrupting them for
    if (!userOpened) {
        return;
    }
    NSString *message = [NSString stringWithFormat:NSLocalizedString(@"\"%@\" Cannot Be Played", @""),
                         [self displayNameForItem:item]];
    NSString *reason = [error localizedDescription] ?: @"";
    // Later, from the run loop: a modal alert spins it, and must not do so
    // inside the session's handling of the failure
    PlayerRunOnMainThread(^{
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setAlertStyle:NSWarningAlertStyle];
        [alert setMessageText:message];
        [alert setInformativeText:reason];
        [alert runModal];
    });
}

- (void)playerSession:(PlayerSession *)aSession didDiscoverVideoWithWidth:(int)width
               height:(int)height
{
    if (aSession == bookSession) {
        return;
    }
    showingVideo = YES;
    [self render];
}

- (void)playerSession:(PlayerSession *)aSession didDecodeVideoFrameData:(NSData *)data
                width:(int)width height:(int)height
{
    if (aSession == bookSession) {
        return;
    }
    if (![videoView isHidden]) {
        [videoRenderView setFrameData:data width:width height:height];
    }
}

- (void)showCoverArt
{
    if (showingVideo) {
        showingVideo = NO;
        [self render];
    }
}

#pragma mark - Showing state

- (void)positionTimerFired:(NSTimer *)timer
{
    if (playerMode == PlayerModePodcast) {
        [self notePodcastProgress];
    }
    [self renderPosition];
}

- (NSString *)formatTime:(NSTimeInterval)seconds
{
    return PlayerFormatTime(seconds);
}

#pragma mark - Mode

- (void)requestMode:(PlayerModeRequest)request
{
    [self switchToMode:PlayerModeAfterRequest(playerMode, request) resuming:NO];
}

// The one place the mode changes, on every path that starts local, radio or
// podcast playback; -render then shows the screen of the new mode.  Radio
// and podcasts play through the one RadioManager, so leaving either stops
// it, and the local session stops when either takes over.
- (void)switchToMode:(PlayerMode)mode resuming:(BOOL)resume
{
    if (mode == playerMode) {
        return;
    }
    if (playerMode == PlayerModeRadio) {
        [self tearDownRadioMode];
    } else if (playerMode == PlayerModePodcast) {
        [self tearDownPodcastMode];
    } else if (playerMode == PlayerModeAudiobook) {
        [self tearDownAudiobookMode];
    }
    if (mode != PlayerModeLocal) {
        [session stop];
        showingVideo = NO;
    }
    playerMode = mode;
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:PlayerDefaultsMode];
    if (mode == PlayerModeRadio) {
        [self setUpRadioModeResuming:resume];
    } else if (mode == PlayerModePodcast) {
        [self setUpPodcastModeResuming:resume];
    } else if (mode == PlayerModeAudiobook) {
        [self setUpAudiobookModeResuming:resume];
    } else {
        [self playlistDidChange];
    }
    [self render];
    [mainWindow makeFirstResponder:mode == PlayerModeRadio ? (NSResponder *)searchField
                                 : mode == PlayerModePodcast ? (NSResponder *)podcastSearchField
                                 : mode == PlayerModeAudiobook ? (NSResponder *)bookTableView
                                 : (NSResponder *)contentView];
}

// What the window shows as the playback state: the local session's, or
// that of the radio (stations and podcast episodes)
- (PlayerPlaybackState)shownState
{
    if (playerMode == PlayerModeLocal) {
        return [session state];
    }
    if (playerMode == PlayerModeAudiobook) {
        return [bookSession state];
    }
    RadioManager *radio = [RadioManager sharedManager];
    // A station chosen but not tuned in yet, or one being looked up, is
    // opening already for the user
    if (playerMode == PlayerModeRadio && [self radioTuning]
        && [radio state] != PlayerPlaybackOpening) {
        return PlayerPlaybackOpening;
    }
    return [radio state];
}

- (BOOL)shownPausePending
{
    if (playerMode == PlayerModeAudiobook) {
        return [bookSession isPausePending];
    }
    return playerMode == PlayerModeLocal ? [session isPausePending]
                                         : [[RadioManager sharedManager] isPausePending];
}

- (PlayerViewInputs)viewInputs
{
    if (playerMode == PlayerModeLocal) {
        PlayerViewInputs inputs = PlayerViewInputsMake(PlayerModeLocal);
        inputs.itemName = currentItemName;
        inputs.hasNext = [session canGoNext];
        inputs.hasPrevious = [session canGoPrevious];
        inputs.duration = [session duration];
        inputs.position = [session currentTime];
        inputs.lastError = [session lastError];
        inputs.pendingPause = [session isPausePending];
        inputs.resolving = [ytdlpBackend isRunning];
        inputs.dragHover = dragHover;
        inputs.buffering = [session isBuffering];
        inputs.fullscreen = isFullscreen;
        inputs.showsVideo = showingVideo;
        return inputs;
    }
    if (playerMode == PlayerModeAudiobook) {
        return [self audiobookViewInputs];
    }
    RadioManager *radio = [RadioManager sharedManager];
    PlayerViewInputs inputs = PlayerViewInputsMake(playerMode == PlayerModeRadio
        ? PlayerModeRadio : PlayerModePodcast);
    inputs.duration = [radio duration];
    inputs.position = [radio currentTime];
    inputs.lastError = [radio lastError];
    inputs.pendingPause = [radio isPausePending];
    inputs.buffering = [radio isBuffering];
    inputs.dragHover = dragHover;
    inputs.fullscreen = isFullscreen;
    if (playerMode == PlayerModeRadio) {
        NSUInteger count = [[radio stations] count];
        inputs.itemName = [pendingRadioStation name] ?: [radio currentStationName];
        inputs.hasItems = count > 0;
        inputs.hasNext = count > 1;
        inputs.hasPrevious = count > 1;
    } else {
        PodcastManager *podcasts = [PodcastManager sharedManager];
        NSUInteger episodes = [[podcasts episodes] count];
        inputs.browsingShows = ![self podcastShowsEpisodeList];
        inputs.itemName = [currentPlayingEpisode title];
        inputs.hasItems = inputs.browsingShows ? [[self podcastShowsList] count] > 0 : episodes > 0;
        inputs.hasNext = !inputs.browsingShows && episodes > 1;
        inputs.hasPrevious = inputs.hasNext;
    }
    return inputs;
}

- (PlayerViewState)viewState
{
    return PlayerViewStateMake([self shownState], [self viewInputs]);
}

// The window shows the model and nothing set by hand: every change of the
// playback state, the track or the inputs ends here, in every mode
- (void)render
{
    PlayerViewInputs inputs = [self viewInputs];
    PlayerPlaybackState state = [self shownState];
    PlayerViewState view = PlayerViewStateMake(state, inputs);
    if (!screenShown || view.screen != shownScreen || isFullscreen != shownFullscreen
        || view.visible.video != shownVideo) {
        [self showScreen:view];
    }
    NSImage *image = view.playShowsStop ? [stopButton image]
                   : view.playShowsPause ? pauseImage : playImage;
    [playButton setImage:image];
    [playButton setTitle:view.playTitle];
    [playButton setToolTip:view.playToolTip];
    [playButton setEnabled:view.playEnabled];
    [stopButton setEnabled:view.stopEnabled];
    [previousButton setEnabled:view.previousEnabled];
    [nextButton setEnabled:view.nextEnabled];
    if (view.spinning) {
        [progressIndicator startAnimation:self];
    } else {
        [progressIndicator stopAnimation:self];
    }
    [mainWindow setTitle:view.windowTitle];
    if (playerMode == PlayerModeLocal) {
        [detailsLabel setStringValue:view.errorText ?: (currentItemDetails ?: @"")];
    } else if (state == PlayerPlaybackPaused) {
        // Why it paused, if the audio output went away; failures to play
        // say so in the status line by themselves
        [self setRadioStatus:view.errorText ?: [NSString stringWithFormat:NSLocalizedString(@"%@ - Paused", @""),
                                                inputs.itemName ?: NSLocalizedString(@"Episode", @"")]];
    } else if (state == PlayerPlaybackPlaying && inputs.itemName) {
        [self setRadioStatus:inputs.itemName];
    }
    [self showPosition:view];
    [self revalidateMenu];
}

// Only the position, several times a second while playing; the rest of
// the window and the menu stay as they are
- (void)renderPosition
{
    [self showPosition:[self viewState]];
}

- (void)showPosition:(PlayerViewState)view
{
    [currentTimeLabel setStringValue:view.currentTime];
    [totalTimeLabel setStringValue:view.totalTime];
    if (playerMode == PlayerModeAudiobook) {
        [self showAudiobookPosition:view];
        return;
    }
    if (playerMode == PlayerModePodcast) {
        RadioManager *radio = [RadioManager sharedManager];
        [podcastTimelineView setEnabled:view.sliderEnabled];
        [podcastTimelineView setDuration:[radio duration]];
        [podcastTimelineView setCurrentTime:[radio currentTime]];
        return;
    }
    [timeSlider setEnabled:view.sliderEnabled];
    [timeSlider setMaxValue:view.sliderMax];
    [timeSlider setDoubleValue:view.sliderValue];
}

// The position moves only while something plays
- (void)runPositionTimer:(BOOL)run
{
    if (!run) {
        [positionTimer invalidate];
        positionTimer = nil;
        return;
    }
    if (!positionTimer) {
        positionTimer = [NSTimer scheduledTimerWithTimeInterval:0.25
                                                         target:self
                                                       selector:@selector(positionTimerFired:)
                                                       userInfo:nil
                                                        repeats:YES];
    }
}

// Titles, check marks and enabled state of the menu follow the player's
// state right away: the global menu bar shows them, and NSMenu -update
// validates only the submenus that are open on screen.
- (void)revalidateMenu
{
    for (NSMenuItem *item in [[NSApp mainMenu] itemArray]) {
        [[item submenu] update];
    }
}

- (NSString *)displayNameForItem:(NSString *)item
{
    NSString *title = [streamTitles objectForKey:item];
    if (title) {
        return title;
    }
    if ([item rangeOfString:@"://"].location != NSNotFound) {
        return item;
    }
    return [[item lastPathComponent] stringByDeletingPathExtension];
}

- (void)updateTrackInfo
{
    NSString *item = [[session playlist] currentItem];
    [currentItemName release];
    currentItemName = nil;
    [currentItemDetails release];
    currentItemDetails = nil;
    if (!item) {
        [titleLabel setStringValue:NSLocalizedString(@"No file loaded", @"")];
        [artistLabel setStringValue:NSLocalizedString(@"Open files, or drop them here.", @"")];
        [albumLabel setStringValue:@""];
        [self render];
        return;
    }

    PlayerMediaInfo *info = [PlayerMediaInfo infoForItem:item];
    currentItemName = [([info title] ?: [self displayNameForItem:item]) copy];
    [titleLabel setStringValue:currentItemName];
    [artistLabel setStringValue:[info artist] ?: @""];
    [albumLabel setStringValue:[info album] ?: @""];

    NSMutableArray *details = [NSMutableArray array];
    PlayerPlaylist *playlist = [session playlist];
    if ([playlist count] > 1) {
        [details addObject:[NSString stringWithFormat:NSLocalizedString(@"%lu of %lu", @""),
            (unsigned long)[playlist currentIndex] + 1, (unsigned long)[playlist count]]];
    }
    if ([item rangeOfString:@"://"].location != NSNotFound) {
        [details addObject:NSLocalizedString(@"Stream", @"")];
    }
    if ([info genre]) {
        [details addObject:[info genre]];
    }
    if ([info composer]) {
        [details addObject:[info composer]];
    }
    currentItemDetails = [[details componentsJoinedByString:@"  -  "] copy];
    [self render];
}

#pragma mark - Cover art

- (void)playlistDidChange
{
    [flowView reloadData];
    NSUInteger index = [[session playlist] currentIndex];
    if (index != NSNotFound) {
        suppressFlowSelection = YES;
        [flowView setSelectedIndex:index];
        suppressFlowSelection = NO;
    }
    [self loadCoverArt];
    [self updateTrackInfo];
    [self render];
}

// Covers are read on a thread of their own, a slow disk must not freeze
// the window.
- (void)loadCoverArt
{
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *item in [[session playlist] items]) {
        if (![coverImages objectForKey:item]) {
            [missing addObject:item];
        }
    }
    if ([missing count] > 0) {
        [NSThread detachNewThreadSelector:@selector(readCoverArt:) toTarget:self withObject:missing];
    }
    [self refreshCoverTextures];
}

- (void)readCoverArt:(NSArray *)items
{
    @autoreleasepool {
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        for (NSString *item in items) {
            NSData *data = [[PlayerMediaInfo infoForItem:item] artwork];
            if (data) {
                [found setObject:data forKey:item];
            }
        }
        [self performSelectorOnMainThread:@selector(coverArtRead:)
                               withObject:@[items, found]
                            waitUntilDone:NO];
    }
}

- (void)coverArtRead:(NSArray *)result
{
    NSArray *items = [result objectAtIndex:0];
    NSDictionary *found = [result objectAtIndex:1];
    for (NSString *item in items) {
        NSData *data = [found objectForKey:item];
        NSImage *image = data ? [[[NSImage alloc] initWithData:data] autorelease] : nil;
        [coverImages setObject:image ?: [self placeholderCoverForItem:item] forKey:item];
    }
    [self refreshCoverTextures];
}

// Tracks without artwork show their title on a plain sleeve, so the
// carousel tells them apart.
- (NSImage *)placeholderCoverForItem:(NSString *)item
{
    return [self placeholderCoverWithTitle:[[PlayerMediaInfo infoForItem:item] title]
        ?: [self displayNameForItem:item]];
}

- (NSImage *)placeholderCoverWithTitle:(NSString *)title
{
    NSSize size = NSMakeSize(256, 256);
    NSImage *image = [[[NSImage alloc] initWithSize:size] autorelease];

    [image lockFocus];
    NSGradient *gradient = [[[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithCalibratedWhite:0.35 alpha:1.0]
                  endingColor:[NSColor colorWithCalibratedWhite:0.15 alpha:1.0]] autorelease];
    [gradient drawInRect:NSMakeRect(0, 0, size.width, size.height) angle:90];

    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setAlignment:NSCenterTextAlignment];
    [style setLineBreakMode:NSLineBreakByWordWrapping];
    NSDictionary *attrs = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:22],
                            NSForegroundColorAttributeName: [NSColor whiteColor],
                            NSParagraphStyleAttributeName: style};
    // Vertically centered: as many lines as the wrapped title needs
    CGFloat width = size.width - 40;
    NSSize oneLine = [title sizeWithAttributes:attrs];
    CGFloat height = MIN(size.height - 40, ceil(oneLine.width / width) * oneLine.height);
    [title drawInRect:NSMakeRect(20, floor((size.height - height) / 2.0), width, height)
       withAttributes:attrs];
    [image unlockFocus];
    return image;
}

- (void)refreshCoverTextures
{
    if (playerMode != PlayerModeLocal) {
        return;
    }
    NSArray *items = [[session playlist] items];
    NSMutableIndexSet *indices = [NSMutableIndexSet indexSet];
    NSUInteger i;
    for (i = 0; i < [items count]; i++) {
        if ([coverImages objectForKey:[items objectAtIndex:i]]) {
            [indices addIndex:i];
        }
    }
    [flowView updateTexturesForIndices:indices];
}

#pragma mark - ItemFlowView

- (NSUInteger)numberOfItemsInItemFlowView:(ItemFlowView *)view
{
    if (playerMode == PlayerModeRadio) {
        return [[[RadioManager sharedManager] stations] count];
    }
    if (playerMode == PlayerModePodcast) {
        return [[self podcastShowsList] count];
    }
    return [[session playlist] count];
}

- (NSImage *)itemFlowView:(ItemFlowView *)view imageAtIndex:(NSUInteger)index
{
    if (playerMode == PlayerModeRadio) {
        RadioManager *radio = [RadioManager sharedManager];
        NSArray *stations = [radio stations];
        if (index >= [stations count]) {
            return nil;
        }
        // Drawn, so its icon is worth having
        [radio prefetchIconForStationAtIndex:index];
        return [radio imageForStation:[stations objectAtIndex:index]];
    }
    if (playerMode == PlayerModePodcast) {
        PodcastManager *podcasts = [PodcastManager sharedManager];
        NSArray *shows = [self podcastShowsList];
        if (index >= [shows count]) {
            return nil;
        }
        Podcast *show = [shows objectAtIndex:index];
        [podcasts prefetchArtworkForPodcast:show atIndex:index];
        return [podcasts imageForPodcast:show];
    }
    return [coverImages objectForKey:[[session playlist] itemAtIndex:index]];
}

- (void)itemFlowView:(ItemFlowView *)view didSelectItemAtIndex:(NSUInteger)index
{
    if (suppressFlowSelection) {
        return;
    }
    if (playerMode == PlayerModePodcast) {
        [self podcastBrowseToShowAtIndex:index];
        return;
    }
    // Plays once browsing rests on a cover
    pendingFlowIndex = index;
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(playBrowsedItem)
                                               object:nil];
    [self performSelector:@selector(playBrowsedItem) withObject:nil afterDelay:kBrowseDelay];
}

- (void)playBrowsedItem
{
    NSUInteger index = pendingFlowIndex;
    pendingFlowIndex = NSNotFound;
    if (index == NSNotFound) {
        return;
    }
    if (playerMode == PlayerModeRadio) {
        [self radioSelectStationAtIndex:index];
    } else {
        [session playItemAtIndex:index];
    }
}

#pragma mark - Menu validation

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL action = [item action];
    BOOL local = (playerMode == PlayerModeLocal);

    if (action == @selector(playPause:) || action == @selector(stop:)
        || action == @selector(nextTrack:) || action == @selector(previousTrack:)) {
        // The same view of the state the window shows, not a copy of it
        PlayerViewState view = [self viewState];
        if (action == @selector(playPause:)) {
            [item setTitle:view.playTitle];
            return view.playEnabled;
        }
        if (action == @selector(stop:)) {
            return view.stopEnabled;
        }
        return action == @selector(nextTrack:) ? view.nextEnabled : view.previousEnabled;
    }
    if (action == @selector(toggleRepeat:)) {
        [item setState:[[session playlist] repeat] ? NSOnState : NSOffState];
        return local;
    }
    if (action == @selector(toggleShuffle:)) {
        [item setState:[[session playlist] shuffle] ? NSOnState : NSOffState];
        return local;
    }
    if (action == @selector(toggleMute:)) {
        [item setState:[session muted] ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(increaseVolume:)) {
        return [self volume] < 1.0f;
    }
    if (action == @selector(decreaseVolume:)) {
        return [self volume] > 0.0f;
    }
    if (action == @selector(toggleFullscreen:)) {
        [item setTitle:isFullscreen ? NSLocalizedString(@"Exit Full Screen", @"") : NSLocalizedString(@"Enter Full Screen", @"")];
        return YES;
    }
    if ([self isAudiobookMenuItem:item]) {
        return [self validateAudiobookMenuItem:item];
    }
    if (action == @selector(toggleBrowsePodcasts:) || [[item representedObject] isKindOfClass:[Podcast class]]
        || [self isPodcastMenuItem:item]) {
        return [self validatePodcastMenuItem:item];
    }
    return [self validateRadioMenuItem:item];
}

@end
