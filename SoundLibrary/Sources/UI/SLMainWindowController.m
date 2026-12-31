/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlayerWindow.h"
#import "SLMainWindowController+Private.h"
#import "PodcastQueue.h"
#import "SLEpisodeList.h"
#import "Podcast.h"
#import "PlayerAsync.h"
#import "SLUndo.h"
#import "SLLibraryStore.h"
#import "SLLibrary.h"
#import "SLPlaylist.h"
#import "SLSmartRules.h"
#import "SLTrack.h"
#import "SLPlaybackController.h"
#import "SLImporter.h"
#import "SLGlyphs.h"
#import "SLImageTextCell.h"
#import "SLInfoPanel.h"
#import "SLTrash.h"
#import "SLPlaylistFiles.h"
#import "SLPrintView.h"
#import "SLLibraryFormat.h"
#import "SLSmartPlaylistEditor.h"
#import "SLPodcastCenter.h"
#import "PodcastManager.h"
#import "SLLayout.h"
#import "SLCovers.h"

NSString *const SLTrackIDsPboardType = @"io.github.gershwin-desktop.SoundLibrary.TrackIDs";
NSString *const SLUpNextRowsPboardType = @"io.github.gershwin-desktop.SoundLibrary.UpNextRows";
NSString *const SLPlaylistsPboardType = @"io.github.gershwin-desktop.SoundLibrary.Playlists";

// The bar's buttons with METRICS_SPACE_8 / 2 above and below
static const CGFloat kBottomBarHeight = METRICS_BEVEL_BUTTON_HEIGHT + METRICS_SPACE_8;
static const CGFloat kSourceWidth = 190.0;
static const CGFloat kWindowMinWidth = 840.0;
static NSString *const kViewModesKey = @"SoundLibraryViewModes";
// The album and the artist under the covers, a row of the system font each
static const CGFloat kFlowCaptionHeight = 2 * METRICS_ROW_HEIGHT;
static NSString *const kPaneFractionsKey = @"SoundLibraryPaneFractions";
static const CGFloat kPaneDividerHeight = 8;
// The least the covers above the divider and the list below it keep
static const CGFloat kMinFlowHeight = 160;
static const CGFloat kMinGridHeight = 190;
static const CGFloat kMinShowsHeight = 60;
static const CGFloat kMinListHeight = 80;
static const CGFloat kBrowserHeight = 150.0;
// The status display's width until the toolbar sizes it, and its height:
// a toolbar shows no view taller than 32 points
static const CGFloat kDisplayWidth = 400.0;
static const CGFloat kDisplayHeight = 32.0;
// The round buttons, play the largest, as tall as the toolbar allows
static const CGFloat kPlayDiameter = 32.0;
static const CGFloat kSkipDiameter = 26.0;
static const CGFloat kVolumeSliderWidth = 84.0;
// The view switcher: one segment per view, each wide enough for its icon
static const NSInteger kViewModeCount = 4;
static const CGFloat kViewSegmentWidth = 30.0;
// The switcher's frame around its segments
static const CGFloat kViewModeWidth = 126.0;
static const CGFloat kExportPopUpWidth = 220.0;
static const CGFloat kEpisodeFilterWidth = 120.0;
static const NSTimeInterval kSubtitleInterval = 3.0;

@implementation SLSourceItem
@end

// The colors the theme draws toolbars with, so the bottom bar and the
// divider match the toolbar above them
static NSColor *SLBarGradientBottomColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.82 alpha:1.0];
}

static NSColor *SLBarGradientTopColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.92 alpha:1.0];
}

@implementation SLBottomBarView

- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)rect
{
    NSRect b = [self bounds];
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:SLBarGradientBottomColor()
                                                  endingColor:SLBarGradientTopColor()];
    [g drawInRect:b angle:90.0];
    [[NSColor gridColor] set];
    NSRectFill(_hairlineAtTop ? NSMakeRect(0, NSMaxY(b) - 1, NSWidth(b), 1)
                              : NSMakeRect(0, 0, NSWidth(b), 1));
}

@end

@implementation SLPaneDivider

- (void)drawRect:(NSRect)rect
{
    NSRect b = [self bounds];
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:SLBarGradientBottomColor()
                                                  endingColor:SLBarGradientTopColor()];
    [g drawInRect:b angle:90.0];
    [[NSColor gridColor] set];
    NSRectFill(NSMakeRect(0, 0, NSWidth(b), 1));
    NSRectFill(NSMakeRect(0, NSMaxY(b) - 1, NSWidth(b), 1));
    // A dimple in the middle says it can be dragged
    [[NSColor colorWithCalibratedWhite:0.45 alpha:1] set];
    NSRectFill(NSMakeRect(floor(NSMidX(b)) - 1, floor(NSMidY(b)) - 1, 3, 3));
}

- (void)resetCursorRects
{
    [self addCursorRect:[self bounds] cursor:[NSCursor resizeUpDownCursor]];
}

- (void)mouseDragged:(NSEvent *)event
{
    if (_moved) {
        NSPoint p = [[self superview] convertPoint:[event locationInWindow] fromView:nil];
        _moved(p.y - NSHeight([self bounds]) / 2);
    }
}

@end

@implementation SLFlowView

- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (void)mouseDown:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    CGFloat width = NSWidth([self bounds]);
    BOOL front = p.x >= width * 0.35 && p.x <= width * 0.65;
    [[self window] makeFirstResponder:self];
    if (front && [event clickCount] == 2 && _played) {
        _played([self selectedIndex]);
        return;
    }
    [super mouseDown:event];
}

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    if ((c == NSCarriageReturnCharacter || c == NSEnterCharacter) && _played) {
        _played([self selectedIndex]);
        return;
    }
    if (c == 0x1b && _escaped) {
        _escaped();
        return;
    }
    [super keyDown:event];
}

@end

/// Laid out from the top down.
@interface SLFlippedView : NSView
@end

@implementation SLFlippedView
- (BOOL)isFlipped
{
    return YES;
}
@end

// A playlist's name as a file name
static NSString *SLSafeExportName(NSString *name)
{
    NSString *s = [name length] > 0 ? name : @"Playlist";
    return [s stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
}

@implementation SLMainWindowController
{
    NSTimer *_subtitleTimer;
    SLInfoPanel *_infoPanel;
    SLSmartPlaylistEditor *_smartEditor;
}

- (instancetype)initWithStore:(SLLibraryStore *)store
                     playback:(SLPlaybackController *)playback
                     importer:(SLImporter *)importer
{
    self = [super init];
    if (self) {
        _store = store;
        _playback = playback;
        _importer = importer;
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        _viewModes = [[defaults dictionaryForKey:kViewModesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
        // The one view all sources shared before each had its own
        if (_viewModes[@"Music"] == nil && [defaults objectForKey:@"SoundLibraryViewMode"]) {
            _viewModes[@"Music"] = @([defaults integerForKey:@"SoundLibraryViewMode"]);
        }
        _viewMode = SLStoredViewMode(_viewModes, @"Music", SLViewModeList);
        _paneFractions = [[defaults dictionaryForKey:kPaneFractionsKey] mutableCopy]
            ?: [NSMutableDictionary dictionary];
        _browserWanted = [defaults boolForKey:@"SoundLibraryShowsBrowser"];
        _artworkWanted = [defaults objectForKey:@"SoundLibraryShowsArtwork"]
            ? [defaults boolForKey:@"SoundLibraryShowsArtwork"] : YES;
        _showsRemaining = [defaults boolForKey:@"SoundLibraryShowsRemaining"];
        self.browserShowsComposer = [defaults boolForKey:@"SoundLibraryBrowserShowsComposer"];
        _sortKey = SLColumnArtist;
        _sortAscending = YES;
        [self buildWindow];
        [self buildSourceList];
        [self selectSourceItem:[[_sourceGroups firstObject] children][0]];
        _subtitleTimer = [NSTimer scheduledTimerWithTimeInterval:kSubtitleInterval target:self
                                                        selector:@selector(nextSubtitle:)
                                                        userInfo:nil repeats:YES];
    }
    return self;
}

- (void)dealloc
{
    [_subtitleTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (SLLibrary *)library
{
    return [_store library];
}

- (void)showWindow
{
    [_window makeKeyAndOrderFront:nil];
}

#pragma mark - Building

- (NSButton *)barButtonWithGlyph:(NSString *)glyph action:(SEL)action toolTip:(NSString *)tip
{
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BEVEL_BUTTON_WIDTH,
                                                             METRICS_BEVEL_BUTTON_HEIGHT)];
    [b setButtonType:NSMomentaryPushInButton];
    [b setBezelStyle:NSRegularSquareBezelStyle];
    [b setImage:[SLGlyphs imageNamed:glyph size:METRICS_BEVEL_ICON_SIDE color:nil]];
    [b setImagePosition:NSImageOnly];
    [b setTarget:self];
    [b setAction:action];
    [b setToolTip:tip];
    return b;
}

- (NSButton *)transportButton:(NSString *)glyph diameter:(CGFloat)d action:(SEL)action
                      toolTip:(NSString *)tip
{
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, d, d)];
    [b setButtonType:NSMomentaryChangeButton];
    [b setBordered:NO];
    [b setImagePosition:NSImageOnly];
    [b setImage:[SLGlyphs transportImage:glyph diameter:d pressed:NO]];
    [b setAlternateImage:[SLGlyphs transportImage:glyph diameter:d pressed:YES]];
    [b setTarget:self];
    [b setAction:action];
    [b setToolTip:tip];
    return b;
}

- (NSScrollView *)scrollViewWithTable:(NSTableView *)table
{
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    [scroll setBorderType:NSNoBorder];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [scroll setDocumentView:table];
    return scroll;
}

- (void)buildWindow
{
    NSRect frame = NSMakeRect(80, 80, 1000, 640);
    SLPlayerWindow *window = [[SLPlayerWindow alloc] initWithContentRect:frame
                                          styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                    | NSMiniaturizableWindowMask | NSResizableWindowMask
                                            backing:NSBackingStoreBuffered defer:NO];
    [window setPlayPauseTarget:self];
    _window = window;
    [_window setTitle:@"SoundLibrary"];
    // Narrow enough to keep beside other work, wide enough for every
    // toolbar item with the status display at its narrowest
    [_window setMinSize:NSMakeSize(kWindowMinWidth, 420)];
    [_window setDelegate:self];
    [_window setReleasedWhenClosed:NO];
    [_window setFrameAutosaveName:@"SoundLibraryMainWindow"];
    NSView *content = [_window contentView];
    NSRect b = [content bounds];

    [self buildToolbarControls];
    [_window setToolbar:[self makeToolbar]];
    b = [content bounds];
    [self buildBottomBarIn:content bounds:b];

    _splitView = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, kBottomBarHeight, NSWidth(b),
                                                               NSHeight(b) - kBottomBarHeight)];
    [_splitView setVertical:YES];
    [_splitView setDelegate:self];
    [_splitView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [content addSubview:_splitView];

    _sourcePane = [[SLFlippedView alloc] initWithFrame:NSMakeRect(0, 0, kSourceWidth, NSHeight([_splitView bounds]))];
    _contentPane = [[SLFlippedView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(b) - kSourceWidth - 1,
                                                                    NSHeight([_splitView bounds]))];
    [_splitView addSubview:_sourcePane];
    [_splitView addSubview:_contentPane];
    [_sourcePane setPostsFrameChangedNotifications:YES];
    [_contentPane setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(paneFrameChanged:)
                                                 name:NSViewFrameDidChangeNotification object:_sourcePane];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(paneFrameChanged:)
                                                 name:NSViewFrameDidChangeNotification object:_contentPane];

    _sourceList = [[SLSourceListView alloc] initWithFrame:NSMakeRect(0, 0, kSourceWidth, 300)];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"source"];
    [col setEditable:YES];
    SLImageTextCell *sourceCell = [[SLImageTextCell alloc] initTextCell:@""];
    // Word wrapping would drop the last words of a long playlist name
    // onto a line the row does not show
    [sourceCell setLineBreakMode:NSLineBreakByTruncatingTail];
    [col setDataCell:sourceCell];
    [col setWidth:kSourceWidth - 4];
    [_sourceList addTableColumn:col];
    [_sourceList setOutlineTableColumn:col];
    [_sourceList setHeaderView:nil];
    [_sourceList setRowHeight:METRICS_ROW_HEIGHT];
    [_sourceList setIndentationPerLevel:6];
    NSColor *sourceColor = [NSColor colorWithCalibratedRed:0.87 green:0.89 blue:0.92 alpha:1];
    [_sourceList setBackgroundColor:sourceColor];
    [_sourceList setUsesAlternatingRowBackgroundColors:NO];
    [_sourceList setDataSource:(id)self];
    [_sourceList setDelegate:(id)self];
    [_sourceList setTarget:self];
    [_sourceList setDoubleAction:@selector(sourceDoubleClicked:)];
    [_sourceList setMenu:[self sourceListMenu]];
    [_sourceList registerForDraggedTypes:@[SLTrackIDsPboardType, NSFilenamesPboardType, SLPlaylistsPboardType]];
    _sourceScroll = [[NSScrollView alloc] initWithFrame:[_sourcePane bounds]];
    [_sourceScroll setHasVerticalScroller:YES];
    [_sourceScroll setBorderType:NSNoBorder];
    [_sourceScroll setAutohidesScrollers:YES];
    [_sourceScroll setBackgroundColor:sourceColor];
    [_sourceScroll setDrawsBackground:YES];
    [_sourceScroll setDocumentView:_sourceList];
    [_sourcePane addSubview:_sourceScroll];

    _artworkView = [[SLArtworkView alloc] initWithFrame:NSMakeRect(0, 0, kSourceWidth, kSourceWidth)];
    [_artworkView setImageScaling:NSImageScaleProportionallyUpOrDown];
    [_artworkView setImageFrameStyle:NSImageFrameNone];
    // A click on the artwork opens it large
    [_artworkView setTarget:self];
    [_artworkView setAction:@selector(showNowPlaying:)];
    [_artworkView setEditable:NO];
    [_sourcePane addSubview:_artworkView];

    [self buildSongViews];
    [self buildStreamViews];
    [self layoutContent];
}

// The controls of the toolbar; its items show them (see +Toolbar)
- (void)buildToolbarControls
{
    _previousButton = [self transportButton:@"previous" diameter:kSkipDiameter action:@selector(previousTrack:)
                                    toolTip:NSLocalizedString(@"Previous song", nil)];
    _playButton = [self transportButton:@"play" diameter:kPlayDiameter action:@selector(playPause:)
                                toolTip:NSLocalizedString(@"Play", nil)];
    _nextButton = [self transportButton:@"next" diameter:kSkipDiameter action:@selector(nextTrack:)
                                toolTip:NSLocalizedString(@"Next song", nil)];

    _volumeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, kVolumeSliderWidth, METRICS_SLIDER_HEIGHT)];
    [[_volumeSlider cell] setControlSize:NSSmallControlSize];
    [_volumeSlider setMinValue:0];
    [_volumeSlider setMaxValue:1];
    [_volumeSlider setFloatValue:[_playback volume]];
    [_volumeSlider setTarget:self];
    [_volumeSlider setAction:@selector(volumeChanged:)];
    [_volumeSlider setContinuous:YES];
    [_volumeSlider setToolTip:NSLocalizedString(@"Volume", nil)];

    _display = [[SLStatusDisplay alloc] initWithFrame:NSMakeRect(0, 0, kDisplayWidth, kDisplayHeight)];
    [_display setSlim:YES];
    [_display setDelegate:self];

    // Its toolbar item gives it its width
    _searchField = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BUTTON_MIN_WIDTH,
                                                                   METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_searchField setTarget:self];
    [_searchField setAction:@selector(searchChanged:)];
    [_searchField setDelegate:self];
    [[_searchField cell] setPlaceholderString:NSLocalizedString(@"Search", nil)];
    [[_searchField cell] setSearchMenuTemplate:[self searchMenu]];

    _viewModeControl = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, kViewModeWidth,
                                                                            METRICS_BEVEL_BUTTON_HEIGHT)];
    [_viewModeControl setSegmentCount:kViewModeCount];
    NSArray *glyphs = @[@"viewList", @"viewAlbum", @"viewGrid", @"viewFlow"];
    NSArray *tips = @[NSLocalizedString(@"As a list", nil), NSLocalizedString(@"As a list by album", nil), NSLocalizedString(@"As album covers", nil), NSLocalizedString(@"In Album Flow", nil)];
    NSInteger i;
    for (i = 0; i < kViewModeCount; i++) {
        [_viewModeControl setImage:[SLGlyphs imageNamed:glyphs[i] size:METRICS_BEVEL_ICON_SIDE color:nil]
                        forSegment:i];
        [_viewModeControl setWidth:kViewSegmentWidth forSegment:i];
        [[_viewModeControl cell] setToolTip:tips[i] forSegment:i];
    }
    [_viewModeControl setTarget:self];
    [_viewModeControl setAction:@selector(viewModeChanged:)];
}

- (void)buildBottomBarIn:(NSView *)content bounds:(NSRect)b
{
    SLBottomBarView *bar = [[SLBottomBarView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(b), kBottomBarHeight)];
    [bar setHairlineAtTop:YES];
    [bar setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    _bottomBar = bar;
    [content addSubview:bar];

    _addPlaylistButton = [self barButtonWithGlyph:@"plus" action:@selector(newPlaylist:)
                                          toolTip:NSLocalizedString(@"New playlist", nil)];
    _shuffleButton = [self barButtonWithGlyph:@"shuffle" action:@selector(toggleShuffle:)
                                      toolTip:NSLocalizedString(@"Shuffle", nil)];
    [_shuffleButton setButtonType:NSPushOnPushOffButton];
    _repeatButton = [self barButtonWithGlyph:@"repeat" action:@selector(cycleRepeat:)
                                     toolTip:NSLocalizedString(@"Repeat", nil)];
    [_repeatButton setButtonType:NSPushOnPushOffButton];
    _artworkButton = [self barButtonWithGlyph:@"artwork" action:@selector(toggleArtwork:)
                                      toolTip:NSLocalizedString(@"Show or hide the artwork", nil)];
    [_artworkButton setButtonType:NSPushOnPushOffButton];
    NSArray *left = @[_addPlaylistButton, _shuffleButton, _repeatButton, _artworkButton];
    // Bar buttons go METRICS_SPACE_8 apart and from the window's edges, like
    // toolbar buttons
    CGFloat buttonY = floor((kBottomBarHeight - METRICS_BEVEL_BUTTON_HEIGHT) / 2);
    CGFloat x = METRICS_SPACE_8;
    for (NSButton *button in left) {
        [button setFrameOrigin:NSMakePoint(x, buttonY)];
        [bar addSubview:button];
        x += METRICS_BEVEL_BUTTON_WIDTH + METRICS_SPACE_8;
    }
    CGFloat leftEnd = x - METRICS_SPACE_8;

    _browserButton = [self barButtonWithGlyph:@"browser" action:@selector(toggleBrowser:)
                                      toolTip:NSLocalizedString(@"Show or hide the column browser", nil)];
    [_browserButton setButtonType:NSPushOnPushOffButton];
    [_browserButton setFrameOrigin:NSMakePoint(NSWidth(b) - METRICS_SPACE_8 - METRICS_BEVEL_BUTTON_WIDTH, buttonY)];
    [_browserButton setAutoresizingMask:NSViewMinXMargin];
    [bar addSubview:_browserButton];
    _fullScreenButton = [self barButtonWithGlyph:@"fullScreen" action:@selector(toggleFullScreen:)
                                         toolTip:NSLocalizedString(@"Show the covers on the full screen", nil)];
    [_fullScreenButton setFrameOrigin:NSMakePoint(NSMinX([_browserButton frame]) - METRICS_SPACE_8
                                                  - METRICS_BEVEL_BUTTON_WIDTH, buttonY)];
    [_fullScreenButton setAutoresizingMask:NSViewMinXMargin];
    [bar addSubview:_fullScreenButton];

    // Podcasts have no browser, so Subscribe takes its place at the right;
    // Show All Songs stands left of the browser button
    CGFloat pushY = floor((kBottomBarHeight - METRICS_BUTTON_HEIGHT) / 2);
    _subscribeButton = SLMakePushButton(NSLocalizedString(@"Subscribe", nil), self, @selector(subscribeToPodcast:));
    [_subscribeButton setFrameOrigin:NSMakePoint(NSMinX([_fullScreenButton frame]) - METRICS_SPACE_12
                                                 - NSWidth([_subscribeButton frame]), pushY)];
    _episodeFilterPopUp = SLMakePopUp(@[NSLocalizedString(@"All Episodes", nil), NSLocalizedString(@"Unplayed", nil),
                                        NSLocalizedString(@"Downloaded", nil), NSLocalizedString(@"Up Next", nil)],
                                      kEpisodeFilterWidth, self, @selector(episodeFilterChosen:));
    SLFitPopUpToTitles(_episodeFilterPopUp);
    // As far from Subscribe as push and pop-up buttons go
    [_episodeFilterPopUp setFrameOrigin:NSMakePoint(NSMinX([_subscribeButton frame]) - METRICS_SPACE_12
                                                    - NSWidth([_episodeFilterPopUp frame]),
                                                    floor((kBottomBarHeight - NSHeight([_episodeFilterPopUp frame])) / 2))];
    [_episodeFilterPopUp setAutoresizingMask:NSViewMinXMargin];
    [_episodeFilterPopUp setHidden:YES];
    [_episodeFilterPopUp selectItemAtIndex:[[NSUserDefaults standardUserDefaults] integerForKey:@"SoundLibraryPodcastFilter"]];
    [bar addSubview:_episodeFilterPopUp];
    _showAllButton = SLMakePushButton(NSLocalizedString(@"Show All Songs", nil), self, @selector(toggleDuplicates:));
    [_showAllButton setFrameOrigin:NSMakePoint(NSMinX([_fullScreenButton frame]) - METRICS_SPACE_12
                                               - NSWidth([_showAllButton frame]), pushY)];
    for (NSButton *button in @[_subscribeButton, _showAllButton]) {
        [button setAutoresizingMask:NSViewMinXMargin];
        [button setHidden:YES];
        [bar addSubview:button];
    }

    // Centered in the bar, clear of the buttons on either side
    CGFloat inset = leftEnd + METRICS_SPACE_12;
    _statusLabel = SLMakeLabel(@"", METRICS_FONT_SYSTEM_REGULAR_11);
    [[_statusLabel cell] setWraps:NO];
    CGFloat labelHeight = NSHeight([_statusLabel frame]);
    [_statusLabel setFrame:NSMakeRect(inset, floor((kBottomBarHeight - labelHeight) / 2),
                                      NSWidth(b) - 2 * inset, labelHeight)];
    [_statusLabel setAlignment:NSCenterTextAlignment];
    [_statusLabel setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [_statusLabel setAutoresizingMask:NSViewWidthSizable];
    [bar addSubview:_statusLabel];
}

#pragma mark - Layout

- (void)paneFrameChanged:(NSNotification *)n
{
    [self layoutContent];
}

- (void)layoutContent
{
    NSRect src = [_sourcePane bounds];
    BOOL artwork = _viewState ? [_viewState showsArtwork] : _artworkWanted;
    CGFloat art = artwork ? NSWidth(src) : 0;
    [_sourceScroll setFrame:NSMakeRect(0, 0, NSWidth(src), NSHeight(src) - art)];
    [_artworkView setFrame:NSMakeRect(0, NSHeight(src) - art, NSWidth(src), art)];
    [_artworkView setHidden:!artwork];
    [[_sourceList tableColumns][0] setWidth:MAX(60, NSWidth(src) - 20)];

    NSRect b = [_contentPane bounds];
    CGFloat y = [self paneTop];
    BOOL browser = [_viewState showsBrowser];
    [_browserPane setHidden:!browser];
    if (browser) {
        [_browserPane setFrame:NSMakeRect(0, 0, NSWidth(b), kBrowserHeight)];
        NSArray *order = [self browserColumnOrder];
        NSUInteger n = [order count];
        CGFloat w = floor(NSWidth(b) / n);
        for (NSTableView *t in _browserTables) {
            [[t enclosingScrollView] setHidden:YES];
        }
        NSUInteger i;
        for (i = 0; i < n; i++) {
            NSScrollView *scroll = [_browserTables[[order[i] integerValue]] enclosingScrollView];
            CGFloat width = i == n - 1 ? NSWidth(b) - (n - 1) * w : w - 1;
            [scroll setFrame:NSMakeRect(i * w, 0, width, kBrowserHeight - 1)];
            [scroll setHidden:NO];
        }
    }

    // The covers (or the podcasts' list) above the divider, the list below
    NSString *top = [self paneAboveDivider];
    NSView *list = [self listBelowDivider];
    CGFloat rest = NSHeight(b) - y;
    CGFloat coverHeight = 0;
    if (top && list) {
        coverHeight = SLCoverPaneHeight(rest - kPaneDividerHeight, [_paneFractions[top] doubleValue],
                                        [self minimumHeightAbove:top], kMinListHeight);
    } else if (top) {
        coverHeight = rest;
    }
    BOOL flow = [top isEqual:@"Flow"];
    NSRect flowFrame = NSMakeRect(-2, -2, 1, 1);
    if (flow) {
        flowFrame = NSMakeRect(0, y, NSWidth(b), MAX(1, coverHeight - kFlowCaptionHeight));
        [_flowCaption setFrame:NSMakeRect(0, y + NSHeight(flowFrame), NSWidth(b), kFlowCaptionHeight)];
    }
    [_flowCaption setHidden:!flow];
    [self setFlowFrame:flowFrame];
    BOOL grid = [top isEqual:@"Grid"];
    [_gridScroll setHidden:!grid];
    if (grid) {
        [_gridScroll setFrame:NSMakeRect(0, y, NSWidth(b), coverHeight)];
        [_gridView fitToScrollView];
    }
    BOOL shows = [top isEqual:@"Shows"];
    [_showScroll setHidden:!shows];
    if (shows) {
        [_showScroll setFrame:NSMakeRect(0, y, NSWidth(b), coverHeight)];
    }
    y += coverHeight;
    [_paneDivider setHidden:!(top && list)];
    if (top && list) {
        [_paneDivider setFrame:NSMakeRect(0, y, NSWidth(b), kPaneDividerHeight)];
        y += kPaneDividerHeight;
    }
    NSRect below = NSMakeRect(0, y, NSWidth(b), MAX(0, NSHeight(b) - y));
    for (NSView *v in @[_songScroll, _stationScroll, _episodeScroll]) {
        [v setHidden:v != list];
    }
    [list setFrame:below];
}

/// Where the panes start: below the browser when it is shown.
- (CGFloat)paneTop
{
    return [_viewState showsBrowser] ? kBrowserHeight : 0;
}

/// What sits above the divider: Album Flow, the grid, the podcasts' list.
- (NSString *)paneAboveDivider
{
    if ([_viewState showsFlow]) {
        return @"Flow";
    }
    if ([_viewState showsGrid]) {
        return @"Grid";
    }
    if (_selectedSource.kind == SLSourcePodcasts && ![_viewState showsAlbums]) {
        return @"Shows";
    }
    return nil;
}

/// The list below the divider, nil where the covers fill the pane.
- (NSView *)listBelowDivider
{
    switch (_selectedSource.kind) {
    case SLSourceRadio:
        // The station grid fills the pane; the flow has the list below
        return [_viewState showsGrid] ? nil : _stationScroll;
    case SLSourcePodcasts:
        return _episodeScroll;
    default:
        // Below the grid, the songs of the albums chosen there
        return _songScroll;
    }
}

- (CGFloat)minimumHeightAbove:(NSString *)top
{
    if ([top isEqual:@"Flow"]) {
        return kMinFlowHeight;
    }
    return [top isEqual:@"Grid"] ? kMinGridHeight : kMinShowsHeight;
}

- (void)paneDividerMovedTo:(CGFloat)y
{
    NSString *top = [self paneAboveDivider];
    CGFloat rest = NSHeight([_contentPane bounds]) - [self paneTop] - kPaneDividerHeight;
    if (top == nil || rest <= 0) {
        return;
    }
    double fraction = MAX(0.05, MIN(0.95, (y - [self paneTop]) / rest));
    _paneFractions[top] = @(fraction);
    [[NSUserDefaults standardUserDefaults] setObject:_paneFractions forKey:kPaneFractionsKey];
    [self layoutContent];
}

// The carousel draws into an X window of its own that stays on screen
// when the view is hidden: it is parked outside the window instead
- (void)setFlowFrame:(NSRect)frame
{
    // In full screen the covers are on the stage, which places them itself
    if (self.fullScreen) {
        return;
    }
    if (NSEqualRects([_flowView frame], frame)) {
        return;
    }
    [_flowView setFrame:frame];
    NSOpenGLContext *gl = [_flowView openGLContext];
    if ([gl view] == _flowView) {
        [gl makeCurrentContext];
        [_flowView update];
        [_flowView reshape];
    }
    [_flowView setNeedsDisplay:YES];
}

- (CGFloat)splitView:(NSSplitView *)split constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
    return 140;
}

- (CGFloat)splitView:(NSSplitView *)split constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
    return 340;
}

- (void)splitView:(NSSplitView *)split resizeSubviewsWithOldSize:(NSSize)oldSize
{
    // The sources keep their width; the songs take what the window gains
    NSRect b = [split bounds];
    CGFloat divider = [split dividerThickness];
    CGFloat left = MIN(NSWidth([_sourcePane frame]), NSWidth(b) - 200);
    [_sourcePane setFrame:NSMakeRect(0, 0, left, NSHeight(b))];
    [_contentPane setFrame:NSMakeRect(left + divider, 0, NSWidth(b) - left - divider, NSHeight(b))];
}

#pragma mark - State

- (SLViewInputs *)viewInputs
{
    SLViewInputs *in = [[SLViewInputs alloc] init];
    SLPlaybackController *p = _playback;
    in.playbackState = [p state];
    in.pausePending = [p pausePending];
    in.buffering = [p buffering];
    in.hasNext = [p hasNext];
    in.hasPrevious = [p hasPrevious];
    in.episode = [p playingEpisode];
    in.hasNextEpisode = [[self.podcastQueue items] count] > 0;
    in.errorText = [p errorText];
    SLTrack *current = [p currentTrack];
    if ([p streaming]) {
        in.nowPlayingTitle = [p streamTitle];
        in.nowPlayingArtist = [p streamSubtitle];
        in.live = [p live];
    } else if (current) {
        in.nowPlayingTitle = [current displayName];
        in.nowPlayingArtist = current.artist;
        in.nowPlayingAlbum = current.album;
    }
    in.position = [p position];
    in.duration = [p duration];
    in.showsRemaining = _showsRemaining;
    in.subtitleTick = _subtitleTick;
    in.source = _selectedSource.kind;
    in.sourceName = _selectedSource.title;
    in.viewMode = _viewMode;
    in.browserWanted = _browserWanted;
    in.artworkWanted = _artworkWanted;
    in.searchText = [_searchField stringValue];
    in.searchScope = self.searchScope;
    BOOL streams = _selectedSource.kind == SLSourceRadio || _selectedSource.kind == SLSourcePodcasts;
    if (streams) {
        in.rowCount = (NSUInteger)[self streamRowCount];
        in.sourceCount = in.rowCount;
        if (_selectedSource.kind == SLSourcePodcasts && ![self searchingPodcasts]) {
            in.shownBytes = [self.podcastCenter downloadSize];
        }
    } else {
        in.rowCount = [_displayedTracks count];
        in.sourceCount = [_sourceTracks count];
        NSTimeInterval seconds = 0;
        long long bytes = 0;
        for (SLTrack *t in _displayedTracks) {
            seconds += t.totalTime / 1000.0;
            bytes += t.size;
        }
        in.shownSeconds = seconds;
        in.shownBytes = bytes;
    }
    in.coversChosen = [[_gridView selectedIndexes] count] > 0;
    in.hasSelection = [[_songTable selectedRowIndexes] count] > 0 || ([self listsChosenCovers] && in.coversChosen);
    in.shuffle = [p shuffle];
    in.repeatMode = [p repeatMode];
    return in;
}

- (void)updateView
{
    SLViewState *old = _viewState;
    SLViewState *s = [SLViewState stateWithInputs:[self viewInputs]];
    _viewState = s;

    NSString *glyph = s.playShowsPause ? @"pause" : @"play";
    [_playButton setImage:[SLGlyphs transportImage:glyph diameter:kPlayDiameter pressed:NO]];
    [_playButton setAlternateImage:[SLGlyphs transportImage:glyph diameter:kPlayDiameter pressed:YES]];
    [_playButton setToolTip:s.playTitle];
    [_playButton setEnabled:s.playEnabled];
    [_nextButton setEnabled:s.nextEnabled];
    [_previousButton setEnabled:s.previousEnabled];
    // While an episode plays the buttons skip within it
    BOOL episode = [_playback playingEpisode];
    [_previousButton setToolTip:episode ? NSLocalizedString(@"Skip back 15 seconds", nil) : NSLocalizedString(@"Previous song", nil)];
    [_nextButton setToolTip:episode ? NSLocalizedString(@"Skip forward 30 seconds", nil) : NSLocalizedString(@"Next song", nil)];

    [_display setTitle:s.displayTitle];
    [_display setSubtitle:s.displaySubtitle];
    [_display setElapsedText:s.elapsedText];
    [_display setRemainingText:s.remainingText];
    [_display setShowsPosition:s.showsPosition];
    [_display setSeekEnabled:s.seekEnabled];
    [_display setMaxValue:s.seekMax];
    [_display setValue:s.seekValue];
    [self updateMiniPlayer:s];
    [self updateNowPlaying:s];
    [self updateFullScreen:s];

    [_songTable setEmptyMessage:s.listEmptyMessage];
    [_songTable setUsesAlternatingRowBackgroundColors:s.listAlternatingRows];
    [_gridView setEmptyMessage:s.emptyMessage];
    [_stationTable setEmptyMessage:s.emptyMessage];
    [_showTable setEmptyMessage:s.emptyMessage];
    [_stationTable setUsesAlternatingRowBackgroundColors:s.alternatingRows];
    [_showTable setUsesAlternatingRowBackgroundColors:s.alternatingRows];
    [_statusLabel setStringValue:_importStatus ?: s.statusLine];
    if (![[[_searchField cell] placeholderString] isEqual:s.searchPlaceholder]) {
        [[_searchField cell] setPlaceholderString:s.searchPlaceholder];
        // The cell does not ask for a redraw of its own
        [_searchField setNeedsDisplay:YES];
    }

    [_viewModeControl setEnabled:s.viewModesEnabled];
    [_viewModeControl setEnabled:s.albumViewEnabled forSegment:1];
    [_viewModeControl setSelectedSegment:s.showsAlbums ? 1 : s.showsGrid ? 2 : s.showsFlow ? 3 : 0];
    [_browserButton setEnabled:s.browserEnabled];
    [_browserButton setState:s.showsBrowser ? NSOnState : NSOffState];
    [_artworkButton setState:s.showsArtwork ? NSOnState : NSOffState];
    [_shuffleButton setState:s.shuffleOn ? NSOnState : NSOffState];
    [_repeatButton setState:s.repeatMode == SLRepeatOff ? NSOffState : NSOnState];
    [_repeatButton setImage:[SLGlyphs imageNamed:s.repeatMode == SLRepeatOne ? @"repeatOne" : @"repeat"
                                             size:14 color:nil]];
    [_repeatButton setToolTip:s.repeatToolTip];
    BOOL podcasts = _selectedSource.kind == SLSourcePodcasts;
    [_subscribeButton setHidden:!podcasts];
    [_episodeFilterPopUp setHidden:!podcasts];
    [_showAllButton setHidden:!self.showingDuplicates];
    [_browserButton setHidden:podcasts];

    [self updateArtwork];
    if (old == nil || old.showsBrowser != s.showsBrowser || old.showsFlow != s.showsFlow
        || old.showsGrid != s.showsGrid || old.showsAlbums != s.showsAlbums
        || old.showsArtwork != s.showsArtwork) {
        [self layoutContent];
    }
    // Each source has its own view: the columns follow the source too
    [self showAlbumColumn:s.showsAlbums && !podcasts];
    [self showGroupColumn:s.showsAlbums && podcasts inTable:_episodeTable title:NSLocalizedString(@"Podcast", nil)];
    [_songTable setNeedsDisplay:YES];
}

- (void)updateArtwork
{
    if (![_viewState showsArtwork]) {
        return;
    }
    NSArray *selected = [self selectedTracks];
    BOOL podcasts = _selectedSource.kind == SLSourcePodcasts;
    NSInteger row = [self.showTable selectedRow];
    Podcast *chosen = podcasts && ![self searchingPodcasts] && row >= 0 && (NSUInteger)row < [self.podcastShows count]
        ? self.podcastShows[row] : nil;
    id subject = SLArtworkSubject(podcasts, chosen, [selected count] > 0 ? selected[0] : nil,
                                  [_playback currentTrack], self.playingEpisode ? self.playingShow : nil);
    NSImage *image = nil;
    if ([subject isKindOfClass:[Podcast class]]) {
        image = [self imageOfPodcast:subject];
    } else if (subject) {
        image = [_store artworkForTrack:subject];
    }
    image = image ?: [_store placeholderArtwork];
    if ([_artworkView image] != image) {
        [_artworkView setImage:image];
    }
}

- (void)nextSubtitle:(NSTimer *)timer
{
    _subtitleTick++;
    [self updateView];
}

- (void)missingFilesDidChange
{
    [_songTable setNeedsDisplay:YES];
}

- (void)playbackDidChange
{
    [self notePodcastProgress];
    // What is coming up moves on with every song
    if (_selectedSource.kind == SLSourceComingUp
        && ![[_playback upcomingTracks] isEqualToArray:_sourceTracks]) {
        [self reloadSongs];
    }
    [self updateView];
}

- (void)libraryDidChange
{
    [self reloadSources];
    [self reloadSongs];
}

- (void)importProgress:(NSUInteger)done of:(NSUInteger)total
{
    _importStatus = done < total
        ? [NSString stringWithFormat:NSLocalizedString(@"Adding songs: %lu of %lu", nil), (unsigned long)done, (unsigned long)total]
        : nil;
    [self updateView];
}

- (void)showActivity:(NSString *)activity
{
    _importStatus = [activity copy];
    [self updateView];
}

- (void)showNotice:(NSString *)notice
{
    [self showActivity:notice];
    PlayerRunOnMainThreadAfter(6.0, ^{
        // Unless something else is shown by now
        if ([self->_importStatus isEqual:notice]) {
            [self showActivity:nil];
        }
    });
}

- (void)stationsDidChange
{
    [self reloadStreams];
}

- (void)iconOfStationDidLoad:(NSUInteger)index
{
    if (_selectedSource.kind != SLSourceRadio) {
        return;
    }
    [_gridView reloadItemAtIndex:index];
    [_stationTable setNeedsDisplayInRect:[_stationTable rectOfRow:(NSInteger)index]];
    if ([_viewState showsFlow] && index < [_coverItems count]) {
        // As Player does: the carousel makes the new icon into a texture
        [self imageOfCoverItem:_coverItems[index]];
        [_flowView updateTexturesForIndices:[NSIndexSet indexSetWithIndex:index]];
    }
}

#pragma mark - Status display

- (void)statusDisplay:(SLStatusDisplay *)display seekTo:(double)value
{
    [_playback seekTo:value];
}

- (void)statusDisplayToggleRemaining:(SLStatusDisplay *)display
{
    _showsRemaining = !_showsRemaining;
    [[NSUserDefaults standardUserDefaults] setBool:_showsRemaining forKey:@"SoundLibraryShowsRemaining"];
    [self updateView];
}

#pragma mark - Transport

- (IBAction)playPause:(id)sender
{
    if ([_playback hasSomethingToPlay]) {
        [_playback togglePlayPause];
    } else {
        [self playSelectionOrList];
    }
}

- (IBAction)nextTrack:(id)sender
{
    [_playback next];
}

- (IBAction)previousTrack:(id)sender
{
    [_playback previous];
}

- (IBAction)stopPlayback:(id)sender
{
    [_playback stop];
}

- (IBAction)toggleShuffle:(id)sender
{
    [_playback setShuffle:![_playback shuffle]];
    [self updateView];
}

- (IBAction)cycleRepeat:(id)sender
{
    [_playback setRepeatMode:SLRepeatModeAfter([_playback repeatMode])];
    [self updateView];
}

- (IBAction)setRepeatOff:(id)sender
{
    [_playback setRepeatMode:SLRepeatOff];
    [self updateView];
}

- (IBAction)setRepeatAll:(id)sender
{
    [_playback setRepeatMode:SLRepeatAll];
    [self updateView];
}

- (IBAction)setRepeatOne:(id)sender
{
    [_playback setRepeatMode:SLRepeatOne];
    [self updateView];
}

- (void)volumeChanged:(id)sender
{
    [_playback setVolume:[sender floatValue]];
    [_volumeSlider setFloatValue:[_playback volume]];
    [_miniVolume setFloatValue:[_playback volume]];
}

- (IBAction)increaseVolume:(id)sender
{
    [_playback setVolume:[_playback volume] + 0.1f];
    [_volumeSlider setFloatValue:[_playback volume]];
    [_miniVolume setFloatValue:[_playback volume]];
}

- (IBAction)decreaseVolume:(id)sender
{
    [_playback setVolume:[_playback volume] - 0.1f];
    [_volumeSlider setFloatValue:[_playback volume]];
    [_miniVolume setFloatValue:[_playback volume]];
}

#pragma mark - Views

- (NSString *)viewModeKey
{
    return SLViewModeKey(_selectedSource.kind, _selectedSource.playlist.persistentID);
}

/// The view the newly chosen source was last seen in.
- (void)restoreViewModeOfSource
{
    _viewMode = SLStoredViewMode(_viewModes, [self viewModeKey], SLViewModeList);
}

- (void)setViewModeTo:(SLViewMode)mode
{
    BOOL regroup = (mode == SLViewModeAlbum) != (_viewMode == SLViewModeAlbum);
    BOOL wasGrid = [self listsChosenCovers];
    // What was chosen stays chosen: songs become their albums' covers in
    // the grid, and the grid's albums their songs in the other views
    NSArray *chosen = [self coversAreSongs] ? [self selectedTracks] : nil;
    _viewMode = mode;
    _viewModes[[self viewModeKey]] = @(mode);
    [[NSUserDefaults standardUserDefaults] setObject:_viewModes forKey:kViewModesKey];
    BOOL grid = [self listsChosenCovers];
    if (grid && !wasGrid) {
        [_gridView setItems:_coverItems];
        [_gridView selectIndexes:SLIndexesOfCoverItemsWithTracks(_coverItems, chosen)];
    }
    if (regroup || grid != wasGrid) {
        // The rows change: grouped by album or podcast, or no longer, or
        // only the chosen albums' songs
        if (_selectedSource.kind == SLSourcePodcasts) {
            [self reloadEpisodeRows];
        } else {
            [self refilter];
        }
    }
    if (wasGrid && !grid && [chosen count] > 0) {
        [self selectTracksInList:chosen];
        NSInteger first = [[_songTable selectedRowIndexes] firstIndex];
        if (first != NSNotFound) {
            [_songTable scrollRowToVisible:first];
        }
    }
    [self updateView];
    [self reloadCovers];
    if (grid) {
        [_gridView scrollSelectionToVisible];
    }
}

- (void)viewModeChanged:(id)sender
{
    // The segments run as the menu does; the raw modes as they were added
    static const SLViewMode modes[] = { SLViewModeList, SLViewModeAlbum, SLViewModeGrid, SLViewModeFlow };
    NSInteger segment = [_viewModeControl selectedSegment];
    [self setViewModeTo:segment >= 0 && segment < 4 ? modes[segment] : SLViewModeList];
}

- (IBAction)showAsList:(id)sender
{
    [self setViewModeTo:SLViewModeList];
}

- (IBAction)showAsAlbums:(id)sender
{
    [self setViewModeTo:SLViewModeAlbum];
}

- (IBAction)showAsGrid:(id)sender
{
    [self setViewModeTo:SLViewModeGrid];
}

- (IBAction)showAsFlow:(id)sender
{
    [self setViewModeTo:SLViewModeFlow];
}

- (IBAction)toggleBrowser:(id)sender
{
    _browserWanted = !_browserWanted;
    [[NSUserDefaults standardUserDefaults] setBool:_browserWanted forKey:@"SoundLibraryShowsBrowser"];
    if (!_browserWanted) {
        // Hidden, the browser must not keep narrowing the list
        for (NSTableView *t in _browserTables) {
            [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        }
    }
    [self refilter];
}

- (IBAction)toggleArtwork:(id)sender
{
    _artworkWanted = !_artworkWanted;
    [[NSUserDefaults standardUserDefaults] setBool:_artworkWanted forKey:@"SoundLibraryShowsArtwork"];
    [self updateView];
}

- (IBAction)goToCurrentSong:(id)sender
{
    SLTrack *current = [_playback currentTrack];
    if (current == nil) {
        return;
    }
    id source = [_playback playingSource];
    if ([source isKindOfClass:[SLSourceItem class]] && source != _selectedSource) {
        [self selectSourceItem:source];
    }
    [_searchField setStringValue:@""];
    _appliedSearch = @"";
    [self refilter];
    [self selectTrackInList:current];
}

- (NSMenu *)searchMenu
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Search", nil)];
    NSArray *titles = @[NSLocalizedString(@"All", nil), NSLocalizedString(@"Artists", nil), NSLocalizedString(@"Albums", nil), NSLocalizedString(@"Composers", nil), NSLocalizedString(@"Songs", nil)];
    NSUInteger i;
    for (i = 0; i < [titles count]; i++) {
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:titles[i]
                                                         action:@selector(setSearchScopeFromMenu:)
                                                  keyEquivalent:@""];
        [item setTag:(NSInteger)i];
        [item setTarget:self];
    }
    return menu;
}

- (IBAction)setSearchScopeFromMenu:(id)sender
{
    self.searchScope = (SLSearchScope)[sender tag];
    [self updateView];
    [self refilter];
}

- (IBAction)toggleDuplicates:(id)sender
{
    self.showingDuplicates = !self.showingDuplicates;
    if (self.showingDuplicates) {
        // Next to each other, so the copies are seen at once
        self.sortKey = SLColumnName;
        self.sortAscending = YES;
    }
    [self refilter];
}

- (IBAction)toggleBrowserComposer:(id)sender
{
    self.browserShowsComposer = !self.browserShowsComposer;
    [[NSUserDefaults standardUserDefaults] setBool:self.browserShowsComposer
                                            forKey:@"SoundLibraryBrowserShowsComposer"];
    [self layoutContent];
    [self refilter];
}

- (IBAction)focusSearch:(id)sender
{
    // The field is in the toolbar, which Find shows if it was hidden
    if (![[_window toolbar] isVisible]) {
        [[_window toolbar] setVisible:YES];
    }
    [_window makeFirstResponder:_searchField];
}

- (void)searchChanged:(id)sender
{
    if (_selectedSource.kind == SLSourceRadio || _selectedSource.kind == SLSourcePodcasts) {
        [self searchStreams:[_searchField stringValue]];
        return;
    }
    [self searchTextChanged];
}

// The field both sends its action and reports the change while typing;
// a large library is filtered once per change, not twice
- (void)searchTextChanged
{
    NSString *text = [_searchField stringValue] ?: @"";
    if ([text isEqual:_appliedSearch]) {
        return;
    }
    _appliedSearch = [text copy];
    [self refilter];
}

- (void)controlTextDidChange:(NSNotification *)n
{
    // Songs are searched while typing; radio and podcasts ask a server,
    // so they wait for Return
    if ([n object] == _searchField && _selectedSource.kind != SLSourceRadio
        && _selectedSource.kind != SLSourcePodcasts) {
        [self searchTextChanged];
    }
}

#pragma mark - Playlists

- (void)beginRenamingItem:(SLSourceItem *)item
{
    NSInteger row = [_sourceList rowForItem:item];
    if (row >= 0) {
        [_sourceList selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        [_sourceList editColumn:0 row:row withEvent:nil select:YES];
    }
}

- (SLPlaylist *)addPlaylistWithTracks:(NSArray *)tracks
{
    SLLibrary *lib = [self library];
    SLPlaylist *p = [lib addPlaylistNamed:[lib uniquePlaylistName:@"untitled playlist"] smartRules:nil];
    if ([tracks count] > 0) {
        [lib addTracks:tracks toPlaylist:p atIndex:NSNotFound];
    }
    SLUndoRegisterPlaylistCreation(lib, p, NSLocalizedString(@"New Playlist", nil));
    return p;
}

- (IBAction)newPlaylist:(id)sender
{
    SLPlaylist *p = [self addPlaylistWithTracks:nil];
    SLSourceItem *item = [self itemForPlaylist:p];
    [self selectSourceItem:item];
    [self beginRenamingItem:item];
}

- (IBAction)newPlaylistFolder:(id)sender
{
    // Made inside the folder chosen, as one more level of sorting
    SLLibrary *lib = [self library];
    SLPlaylist *f = [lib addFolderNamed:nil];
    SLPlaylist *selected = [self selectedPlaylist];
    if (selected.folder) {
        [lib movePlaylist:f intoFolder:selected];
    }
    SLUndoRegisterPlaylistCreation(lib, f, NSLocalizedString(@"New Folder", nil));
    SLSourceItem *item = [self itemForPlaylist:f];
    [self selectSourceItem:item];
    [self beginRenamingItem:item];
}

- (IBAction)newPlaylistFromSelection:(id)sender
{
    NSArray *tracks = [self selectedTracks];
    SLPlaylist *p = [self addPlaylistWithTracks:tracks];
    // Named after the album or artist they share, as people name such lists
    NSString *album = [[tracks valueForKey:@"album"] firstObject];
    NSSet *albums = [NSSet setWithArray:[tracks valueForKey:@"album"]];
    if ([tracks count] > 0 && [albums count] == 1 && [album isKindOfClass:[NSString class]]
        && [album length] > 0) {
        [[self library] renamePlaylist:p to:[[self library] uniquePlaylistName:album]];
    }
    SLSourceItem *item = [self itemForPlaylist:p];
    [self selectSourceItem:item];
    [self beginRenamingItem:item];
}

- (IBAction)newSmartPlaylist:(id)sender
{
    if (_smartEditor == nil) {
        _smartEditor = [[SLSmartPlaylistEditor alloc] init];
    }
    __weak SLMainWindowController *weakSelf = self;
    [_smartEditor editRules:nil name:[[self library] uniquePlaylistName:NSLocalizedString(@"untitled smart playlist", nil)]
                   inWindow:_window completion:^(SLSmartRules *rules, NSString *name) {
        SLMainWindowController *me = weakSelf;
        if (rules == nil || me == nil) {
            return;
        }
        SLPlaylist *p = [[me library] addPlaylistNamed:name smartRules:rules];
        SLUndoRegisterPlaylistCreation([me library], p, NSLocalizedString(@"New Smart Playlist", nil));
        [me selectSourceItem:[me itemForPlaylist:p]];
    }];
}

- (IBAction)editSmartPlaylist:(id)sender
{
    SLPlaylist *p = [self selectedPlaylist];
    if (![p isSmart]) {
        return;
    }
    if (_smartEditor == nil) {
        _smartEditor = [[SLSmartPlaylistEditor alloc] init];
    }
    __weak SLMainWindowController *weakSelf = self;
    [_smartEditor editRules:p.smartRules name:p.name inWindow:_window
                 completion:^(SLSmartRules *rules, NSString *name) {
        SLMainWindowController *me = weakSelf;
        if (rules == nil || me == nil) {
            return;
        }
        [[me library] renamePlaylist:p to:name];
        [[me library] setSmartRules:rules ofPlaylist:p];
    }];
}

// The format follows the choice in the panel; the name's extension
// follows the format
- (void)exportFormatChosen:(NSPopUpButton *)sender
{
    NSSavePanel *save = (NSSavePanel *)[sender window];
    NSArray *extensions = @[@"m3u", @"pls", @"xml"];
    [save setRequiredFileType:extensions[[sender indexOfSelectedItem]]];
}

- (IBAction)exportPlaylist:(id)sender
{
    SLPlaylist *p = [self selectedPlaylist];
    if (p == nil) {
        return;
    }
    NSSavePanel *save = [NSSavePanel savePanel];
    [save setTitle:NSLocalizedString(@"Export Playlist", nil)];
    // The format's label, METRICS_SPACE_8 from its pop-up button, with
    // METRICS_SPACE_8 above and below them
    NSTextField *label = SLMakeLabel(NSLocalizedString(@"Format:", nil), nil);
    NSPopUpButton *format = SLMakePopUp(@[NSLocalizedString(@"M3U playlist", nil), NSLocalizedString(@"PLS playlist", nil), NSLocalizedString(@"Library file (XML)", nil)],
                                        kExportPopUpWidth, self, @selector(exportFormatChosen:));
    CGFloat height = METRICS_BUTTON_HEIGHT + 2 * METRICS_SPACE_8;
    [label setFrameOrigin:NSMakePoint(0, floor((height - NSHeight([label frame])) / 2))];
    [format setFrameOrigin:NSMakePoint(NSMaxX([label frame]) + METRICS_SPACE_8, METRICS_SPACE_8)];
    NSView *accessory = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, NSMaxX([format frame]), height)];
    [accessory addSubview:label];
    [accessory addSubview:format];
    [save setAccessoryView:accessory];
    [save setRequiredFileType:@"m3u"];
    NSString *name = SLSafeExportName(p.name);
    if ([save runModalForDirectory:nil file:name] != NSModalResponseOK) {
        return;
    }
    NSString *path = [save filename];
    NSInteger chosen = [format indexOfSelectedItem];
    NSData *data = nil;
    if (chosen == 2) {
        data = [SLLibraryFormat dataForPlaylist:p ofLibrary:[self library]
                             applicationVersion:[SLLibraryStore applicationVersion]];
    } else {
        NSString *text = SLPlaylistFileText([[self library] tracksOfPlaylist:p],
                                            chosen == 0 ? SLPlaylistFileM3U : SLPlaylistFilePLS);
        data = [text dataUsingEncoding:NSUTF8StringEncoding];
    }
    if (![data writeToFile:path atomically:YES]) {
        NSRunAlertPanel(NSLocalizedString(@"The playlist could not be exported", nil), NSLocalizedString(@"%@ cannot be written.", nil),
                        @"OK", nil, nil, path);
    }
}

- (IBAction)printSongList:(id)sender
{
    NSPrintInfo *info = [[NSPrintInfo sharedPrintInfo] copy];
    // The view draws its own margins
    [info setTopMargin:0];
    [info setBottomMargin:0];
    [info setLeftMargin:0];
    [info setRightMargin:0];
    [info setVerticallyCentered:NO];
    [info setHorizontallyCentered:NO];

    NSString *title = _selectedSource.title ?: NSLocalizedString(@"Library", nil);
    SLPrintView *view = [[SLPrintView alloc] initWithTitle:title tracks:self.displayedTracks];
    NSPrintOperation *op = [NSPrintOperation printOperationWithView:view printInfo:info];
    // App-modal like the other panels here: the print sheet does not
    // reliably come up attached to the window
    [op setShowsPrintPanel:YES];
    [op setShowsProgressPanel:YES];
    [op runOperation];
}

- (IBAction)renamePlaylist:(id)sender
{
    if ([self selectedPlaylist]) {
        [self beginRenamingItem:_selectedSource];
    }
}

- (IBAction)deletePlaylist:(id)sender
{
    SLPlaylist *p = [self selectedPlaylist];
    if (p == nil) {
        return;
    }
    NSArray *inside = [[self library] descendantsOfPlaylist:p];
    NSAlert *alert = [[NSAlert alloc] init];
    if (p.folder) {
        if ([inside count] == 1) {
            [alert setMessageText:[NSString stringWithFormat:
                NSLocalizedString(@"Delete the folder \"%@\" and the playlist in it?", nil), p.name]];
        } else if ([inside count] > 1) {
            [alert setMessageText:[NSString stringWithFormat:
                NSLocalizedString(@"Delete the folder \"%@\" and the %lu playlists in it?", nil), p.name,
                (unsigned long)[inside count]]];
        } else {
            [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"Delete the folder \"%@\"?", nil),
                                                             p.name]];
        }
    } else {
        [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"Delete the playlist \"%@\"?", nil), p.name]];
    }
    [alert setInformativeText:NSLocalizedString(@"The songs stay in the library. Hold down Option while deleting to skip this question.", nil)];
    [alert addButtonWithTitle:NSLocalizedString(@"Delete", nil)];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
    // Option-Delete deletes without asking; undo can bring it back
    BOOL ask = ([[NSApp currentEvent] modifierFlags] & NSAlternateKeyMask) == 0;
    if (ask && [alert runModal] != NSAlertFirstButtonReturn) {
        return;
    }
    // One by one, so undo puts each back where it was
    [[self library] beginChanges];
    for (SLPlaylist *each in [inside arrayByAddingObject:p]) {
        SLUndoRegisterPlaylistDeletion([self library], each);
        [[self library] removePlaylist:each];
    }
    [[self library] endChanges];
    [SLUndoManager() setActionName:p.folder ? NSLocalizedString(@"Delete Folder", nil) : NSLocalizedString(@"Delete Playlist", nil)];
    [self selectSourceItem:[[_sourceGroups firstObject] children][0]];
}

#pragma mark - Songs

- (NSArray *)selectedTracks
{
    if (_selectedSource.kind == SLSourceRadio || _selectedSource.kind == SLSourcePodcasts) {
        return @[];
    }
    if ([self listsChosenCovers] && [[_gridView selectedIndexes] count] > 0
        && !([_window firstResponder] == _songTable && [[_songTable selectedRowIndexes] count] > 0)) {
        // In the grid the albums chosen are what is chosen, unless songs
        // of the list below are
        NSMutableArray *tracks = [NSMutableArray array];
        [[_gridView selectedIndexes] enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
            if (i < [self->_coverItems count]) {
                [tracks addObjectsFromArray:[self->_coverItems[i] tracks]];
            }
        }];
        return tracks;
    }
    return [self tracksForRows:[_songTable selectedRowIndexes]];
}

- (IBAction)getInfo:(id)sender
{
    if (_selectedSource.kind == SLSourcePodcasts) {
        [self showEpisodeInfo];
        return;
    }
    NSArray *tracks = [self selectedTracks];
    if ([tracks count] == 0) {
        return;
    }
    if (_infoPanel == nil) {
        _infoPanel = [[SLInfoPanel alloc] initWithStore:_store];
    }
    [_infoPanel setPresetNames:[[_playback allPresets] valueForKey:@"name"]];
    [_infoPanel showTracks:tracks];
}

- (IBAction)delete:(id)sender
{
    if ([_window firstResponder] == _sourceList && [self selectedPlaylist]) {
        [self deletePlaylist:sender];
        return;
    }
    [self songTableViewDeleteSelection:_songTable];
}

- (IBAction)selectAll:(id)sender
{
    [_songTable selectAll:sender];
}

- (IBAction)setRatingFromMenu:(id)sender
{
    NSArray *tracks = [self selectedTracks];
    SLUndoRegisterTrackEdit([self library], tracks, NSLocalizedString(@"Rating", nil));
    for (SLTrack *t in tracks) {
        [t setStars:[sender tag]];
    }
    [[self library] tracksDidChange:tracks];
}

- (void)songTableViewPlaySelection:(SLSongTableView *)table
{
    if ([self isStreamTable:table]) {
        [self streamTableDoubleClicked:table];
        return;
    }
    [self playSelectionOrList];
}

- (void)songTableView:(SLSongTableView *)table setStars:(NSInteger)stars forRow:(NSInteger)row
{
    NSArray *tracks = [self tracksForRows:[NSIndexSet indexSetWithIndex:row]];
    SLUndoRegisterTrackEdit([self library], tracks, NSLocalizedString(@"Rating", nil));
    for (SLTrack *t in tracks) {
        [t setStars:stars];
    }
    [[self library] tracksDidChange:tracks];
}

- (void)songTableViewDeleteSelection:(SLSongTableView *)table
{
    if (table != _songTable) {
        return;
    }
    NSIndexSet *rows = [_songTable selectedRowIndexes];
    if ([rows count] == 0) {
        return;
    }
    SLPlaylist *playlist = [self selectedPlaylist];
    // What is coming up is the play order's, not a list of the library's
    if ((playlist && ([playlist isSmart] || playlist.folder)) || _selectedSource.kind == SLSourceComingUp) {
        NSBeep();
        return;
    }
    if (playlist) {
        // The rows of the playlist, which may name a song more than once
        NSMutableIndexSet *playlistRows = [NSMutableIndexSet indexSet];
        if ([self canReorderPlaylist]) {
            [playlistRows addIndexes:rows];
        } else {
            NSArray *tracks = [self tracksForRows:rows];
            NSArray *ids = [tracks valueForKey:@"trackID"];
            [playlist.trackIDs enumerateObjectsUsingBlock:^(id obj, NSUInteger i, BOOL *stop) {
                if ([ids containsObject:obj]) {
                    [playlistRows addIndex:i];
                }
            }];
        }
        SLUndoRegisterPlaylistChange([self library], playlist, NSLocalizedString(@"Remove from Playlist", nil));
        [[self library] removeRows:playlistRows fromPlaylist:playlist];
        [_songTable deselectAll:nil];
        return;
    }
    NSArray *tracks = [self tracksForRows:rows];
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[tracks count] == 1
        ? [NSString stringWithFormat:NSLocalizedString(@"Remove \"%@\" from the library?", nil), [tracks[0] displayName]]
        : [NSString stringWithFormat:NSLocalizedString(@"Remove %lu songs from the library?", nil), (unsigned long)[tracks count]]];
    NSMutableArray *paths = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (SLTrack *t in tracks) {
        if ([t path] != nil && [fm fileExistsAtPath:[t path]]) {
            [paths addObject:[t path]];
        }
    }
    if ([paths count] > 0) {
        [alert setInformativeText:NSLocalizedString(@"They are also removed from every playlist. The files can stay where they are or go to the Trash. Edit > Undo brings everything back.", nil)];
        [alert addButtonWithTitle:NSLocalizedString(@"Keep Files", nil)];
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
        [alert addButtonWithTitle:NSLocalizedString(@"Move to Trash", nil)];
    } else {
        [alert setInformativeText:NSLocalizedString(@"They are also removed from every playlist. Edit > Undo brings them back.", nil)];
        [alert addButtonWithTitle:NSLocalizedString(@"Remove", nil)];
        [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
    }
    NSInteger answer = [alert runModal];
    if (answer != NSAlertFirstButtonReturn && answer != NSAlertThirdButtonReturn) {
        return;
    }
    [_playback tracksWereRemoved:tracks];
    // Moved before the songs leave the library, so a file that cannot
    // move is never lost track of
    NSDictionary *trashed = nil;
    if (answer == NSAlertThirdButtonReturn) {
        trashed = SLMoveFilesToTrash(paths, SLTrashFolder());
    }
    // The pictures stay until quitting, for undo
    id removed = [[self library] removeTracksRemembering:tracks];
    SLUndoRegisterRemoval([self library], removed, trashed, [tracks count] == 1 ? NSLocalizedString(@"Remove Song", nil) : NSLocalizedString(@"Remove Songs", nil));
    if (trashed != nil && [trashed count] < [paths count]) {
        NSRunAlertPanel(NSLocalizedString(@"Some files could not be moved to the Trash", nil),
                        NSLocalizedString(@"%lu of %lu files stay where they were.", nil), @"OK", nil, nil,
                        (unsigned long)([paths count] - [trashed count]), (unsigned long)[paths count]);
    }
    [_songTable deselectAll:nil];
}

#pragma mark - Undo

- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window
{
    return SLUndoManager();
}

#pragma mark - Menu validation

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL action = [item action];
    BOOL songs = _selectedSource.kind != SLSourceRadio && _selectedSource.kind != SLSourcePodcasts;
    SLPlaylist *playlist = [self selectedPlaylist];
    if (action == @selector(downloadEpisode:) || action == @selector(deleteEpisodeDownload:)
        || action == @selector(markEpisodePlayed:) || action == @selector(markEpisodeUnplayed:)
        || action == @selector(playEpisodeNext:) || action == @selector(playEpisodeLater:)
        || action == @selector(removeFromUpNext:)) {
        return [self validateEpisodeItem:item];
    }
    if (action == @selector(printSongList:)) {
        return songs && [self.displayedTracks count] > 0;
    }
    if (action == @selector(toggleFullScreen:)) {
        [item setTitle:self.fullScreen ? NSLocalizedString(@"Exit Full Screen", nil) : NSLocalizedString(@"Enter Full Screen", nil)];
        return self.fullScreen || [self canShowFullScreen];
    }
    if (action == @selector(toggleMiniPlayer:)) {
        [item setState:[_miniWindow isVisible] ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(updatePodcasts:) || action == @selector(refreshAllPodcasts:)
        || action == @selector(refreshPodcast:) || action == @selector(unsubscribeFromPodcast:)
        || action == @selector(removePodcastDownloads:)
        || action == @selector(podcastSettings:)
        || action == @selector(markAllEpisodesPlayed:) || action == @selector(setEpisodeFilterFromMenu:)) {
        return [self validatePodcastItem:item];
    }
    if (action == @selector(playPause:)) {
        [item setTitle:[_viewState playShowsPause] ? NSLocalizedString(@"Pause", nil) : NSLocalizedString(@"Play", nil)];
        return [_viewState playEnabled];
    }
    if (action == @selector(nextFromMenu:)) {
        [item setTitle:[_viewState nextMenuTitle]];
        return [_viewState nextMenuEnabled];
    }
    if (action == @selector(previousFromMenu:)) {
        [item setTitle:[_viewState previousMenuTitle]];
        return [_viewState previousMenuEnabled];
    }
    if (action == @selector(nextTrack:)) {
        return [_viewState nextEnabled];
    }
    if (action == @selector(previousTrack:)) {
        return [_viewState previousEnabled];
    }
    if (action == @selector(toggleShuffle:)) {
        [item setState:[_playback shuffle] ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(setRepeatOff:) || action == @selector(setRepeatAll:)
        || action == @selector(setRepeatOne:)) {
        SLRepeatMode mode = action == @selector(setRepeatOff:) ? SLRepeatOff
            : action == @selector(setRepeatAll:) ? SLRepeatAll : SLRepeatOne;
        [item setState:[_playback repeatMode] == mode ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(skipBack:) || action == @selector(skipForward:)
        || action == @selector(previousChapter:) || action == @selector(nextChapter:)
        || action == @selector(setEpisodeSpeedFromMenu:)) {
        return [self validateListeningItem:item];
    }
    if (action == @selector(exportPodcasts:)) {
        return [[[PodcastManager sharedManager] subscriptions] count] > 0;
    }
    if (action == @selector(getInfo:) && _selectedSource.kind == SLSourcePodcasts) {
        return [self chosenEpisode] != nil;
    }
    if ((action == @selector(playNext:) || action == @selector(addToComingUp:))
        && _selectedSource.kind == SLSourcePodcasts) {
        return [[self chosenEpisodes] count] > 0;
    }
    if (action == @selector(getInfo:) || action == @selector(newPlaylistFromSelection:)
        || action == @selector(playNext:) || action == @selector(addToComingUp:)) {
        return songs && [[self selectedTracks] count] > 0;
    }
    if (action == @selector(setRatingFromMenu:)) {
        NSArray *tracks = [self selectedTracks];
        NSSet *stars = [NSSet setWithArray:[tracks valueForKey:@"stars"]];
        [item setState:[stars count] == 1 && [[stars anyObject] integerValue] == [item tag]
            ? NSOnState : NSOffState];
        return songs && [tracks count] > 0;
    }
    if (action == @selector(delete:)) {
        return ([_window firstResponder] == _sourceList && playlist)
            || (songs && [[_songTable selectedRowIndexes] count] > 0 && ![playlist isSmart] && !playlist.folder
                && _selectedSource.kind != SLSourceComingUp);
    }
    if (action == @selector(renamePlaylist:) || action == @selector(deletePlaylist:)
        || action == @selector(exportPlaylist:)) {
        return playlist != nil;
    }
    if (action == @selector(playSelectedPlaylist:)) {
        return playlist != nil && [self.displayedTracks count] > 0;
    }
    if (action == @selector(editSmartPlaylist:)) {
        return playlist.smartRules != nil || playlist.foreignSmart;
    }
    if (action == @selector(showAsList:) || action == @selector(showAsGrid:)
        || action == @selector(showAsFlow:) || action == @selector(showAsAlbums:)) {
        SLViewMode mode = action == @selector(showAsList:) ? SLViewModeList
            : action == @selector(showAsAlbums:) ? SLViewModeAlbum
            : action == @selector(showAsGrid:) ? SLViewModeGrid : SLViewModeFlow;
        [item setState:_viewState.viewMode == mode ? NSOnState : NSOffState];
        return mode == SLViewModeAlbum ? _viewState.albumViewEnabled : _viewState.viewModesEnabled;
    }
    if (action == @selector(toggleBrowser:)) {
        [item setTitle:[_viewState showsBrowser] ? NSLocalizedString(@"Hide Column Browser", nil) : NSLocalizedString(@"Show Column Browser", nil)];
        return songs;
    }
    if (action == @selector(setSearchScopeFromMenu:)) {
        [item setState:[item tag] == (NSInteger)self.searchScope ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(toggleDuplicates:)) {
        [item setTitle:self.showingDuplicates ? NSLocalizedString(@"Show All Songs", nil) : NSLocalizedString(@"Show Duplicates", nil)];
        return songs;
    }
    if (action == @selector(toggleBrowserComposer:)) {
        [item setState:self.browserShowsComposer ? NSOnState : NSOffState];
        return songs;
    }
    if (action == @selector(toggleArtwork:)) {
        [item setTitle:[_viewState showsArtwork] ? NSLocalizedString(@"Hide Artwork", nil) : NSLocalizedString(@"Show Artwork", nil)];
        return YES;
    }
    if (action == @selector(goToCurrentSong:)) {
        return [_playback currentTrack] != nil;
    }
    if (action == @selector(selectAll:)) {
        return songs && ![_viewState showsGrid];
    }

    return YES;
}

#pragma mark - Window

- (void)windowWillClose:(NSNotification *)n
{
    [self saveColumnSettings];
}

@end
