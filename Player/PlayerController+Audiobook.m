/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerController.h"
#import "PlayerController+Private.h"
#import "PlayerMenu.h"
#import "PlayerAsync.h"
#import "PlayerMediaInfo.h"
#import "PlayerResumeStore.h"
#import "AppearanceMetrics.h"
#import "Audiobook.h"
#import "AudiobookLibrary.h"

// While a book plays its place is kept this often, so a crash or a power
// cut loses no more than that
static const NSTimeInterval kBookSaveInterval = 15.0;
static const CGFloat kBookRowHeight = 44.0;
static const CGFloat kBookmarksHeight = 88.0;
static const float kSpeedStep = 0.25f;

/// The time left of a book, with a thin bar of how much is heard below it.
@interface AudiobookProgressCell : NSTextFieldCell
{
    double _progress;
}
@property (nonatomic, assign) double progress;
@end

@implementation AudiobookProgressCell

@synthesize progress = _progress;

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    NSRect text = frame;
    text.size.height = MIN(NSHeight(frame), 17.0);
    text.origin.y = [view isFlipped] ? NSMinY(frame) + floor((NSHeight(frame) - 24.0) / 2.0)
                                     : NSMaxY(frame) - floor((NSHeight(frame) - 24.0) / 2.0) - 17.0;
    [super drawInteriorWithFrame:text inView:view];

    NSRect bar = NSInsetRect(frame, 3.0, 0);
    bar.size.height = 3.0;
    bar.origin.y = [view isFlipped] ? NSMinY(text) + 19.0 : NSMinY(text) - 5.0;
    [[NSColor colorWithCalibratedWhite:0.0 alpha:0.15] set];
    NSRectFill(bar);
    bar.size.width = floor(NSWidth(bar) * MAX(0.0, MIN(1.0, _progress)));
    [[NSColor selectedControlColor] set];
    NSRectFill(bar);
}

@end

@implementation PlayerController (Audiobook)

#pragma mark - Views

- (NSScrollView *)scrollViewWithTable:(NSTableView *)table
{
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSZeroRect] autorelease];
    [scroll setDocumentView:table];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    [scroll setBorderType:NSBezelBorder];
    [scroll setHidden:YES];
    [contentView addSubview:scroll];
    return scroll;
}

- (NSTableView *)tableWithColumns:(NSArray *)columns doubleAction:(SEL)action
{
    NSTableView *table = [[[NSTableView alloc] initWithFrame:NSZeroRect] autorelease];
    [table setUsesAlternatingRowBackgroundColors:YES];
    for (NSArray *spec in columns) {
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:[spec objectAtIndex:0]] autorelease];
        [[column headerCell] setStringValue:[spec objectAtIndex:1]];
        [column setWidth:[[spec objectAtIndex:2] doubleValue]];
        [column setEditable:NO];
        [table addTableColumn:column];
    }
    [table setDataSource:self];
    [table setDelegate:self];
    [table setTarget:self];
    [table setDoubleAction:action];
    [table setAllowsEmptySelection:YES];
    [table setAllowsMultipleSelection:NO];
    // The last column takes what the window gives or takes, so nothing
    // is cut off at the right
    [table setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
    return table;
}

- (NSButton *)audiobookButtonWithTitle:(NSString *)title action:(SEL)action
{
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTitle:title];
    [button setTarget:self];
    [button setAction:action];
    [button setRefusesFirstResponder:YES];
    [button setHidden:YES];
    [contentView addSubview:button];
    return button;
}

- (void)createAudiobookViews
{
    bookCovers = [[NSMutableDictionary alloc] init];
    shownChapterIndex = NSNotFound;

    bookTableView = [self tableWithColumns:@[
        @[@"cover", @"", @(kBookRowHeight + 4)],
        @[@"title", NSLocalizedString(@"Title", @""), @170],
        @[@"author", NSLocalizedString(@"Author", @""), @110],
        @[@"progress", NSLocalizedString(@"Progress", @""), @150]]
                              doubleAction:@selector(openSelectedBook:)];
    [bookTableView setRowHeight:kBookRowHeight];
    NSImageCell *coverCell = [[[NSImageCell alloc] init] autorelease];
    [coverCell setImageScaling:NSImageScaleProportionallyUpOrDown];
    [[bookTableView tableColumnWithIdentifier:@"cover"] setDataCell:coverCell];
    AudiobookProgressCell *progressCell = [[[AudiobookProgressCell alloc] init] autorelease];
    [progressCell setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [[bookTableView tableColumnWithIdentifier:@"progress"] setDataCell:progressCell];
    bookScrollView = [self scrollViewWithTable:bookTableView];

    chapterTableView = [self tableWithColumns:@[
        @[@"number", @"", @32],
        @[@"title", NSLocalizedString(@"Chapter", @""), @300],
        @[@"length", NSLocalizedString(@"Length", @""), @70]]
                                 doubleAction:@selector(playSelectedChapter:)];
    [[[chapterTableView tableColumnWithIdentifier:@"length"] dataCell] setAlignment:NSRightTextAlignment];
    chapterScrollView = [self scrollViewWithTable:chapterTableView];

    bookmarkTableView = [self tableWithColumns:@[
        @[@"time", NSLocalizedString(@"Bookmark", @""), @70],
        @[@"chapter", NSLocalizedString(@"Chapter", @""), @150],
        @[@"note", NSLocalizedString(@"Note", @""), @200]]
                                  doubleAction:@selector(playSelectedBookmark:)];
    bookmarkScrollView = [self scrollViewWithTable:bookmarkTableView];
    NSMenu *bookmarkMenu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    [[bookmarkMenu addItemWithTitle:NSLocalizedString(@"Remove Bookmark", @"")
                             action:@selector(removeBookmark:) keyEquivalent:@""] setTarget:self];
    [bookmarkTableView setMenu:bookmarkMenu];

    booksBackButton = [self audiobookButtonWithTitle:NSLocalizedString(@"< Audiobooks", @"")
                                              action:@selector(backToBooks:)];
    addBookmarkButton = [self audiobookButtonWithTitle:NSLocalizedString(@"Add Bookmark", @"")
                                                action:@selector(addBookmark:)];

    speedPopUp = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
    int i;
    for (i = 0; i < PlayerMenuSpeedTagCount; i++) {
        int tag = PlayerMenuSpeedTags[i];
        [speedPopUp addItemWithTitle:[NSString stringWithFormat:@"%gx", tag / 100.0]];
        [[speedPopUp lastItem] setTag:tag];
    }
    [speedPopUp setTarget:self];
    [speedPopUp setAction:@selector(setPlaybackSpeed:)];
    [speedPopUp setToolTip:NSLocalizedString(@"Speed", @"")];
    [speedPopUp setRefusesFirstResponder:YES];
    [speedPopUp setHidden:YES];
    [contentView addSubview:speedPopUp];

    bookTimelineView = [[[PlayerTimelineView alloc] initWithFrame:NSZeroRect] autorelease];
    [bookTimelineView setTarget:self];
    [bookTimelineView setAction:@selector(bookTimelineSeek:)];
    [bookTimelineView setHidden:YES];
    [contentView addSubview:bookTimelineView];
}

#pragma mark - Mode

- (AudiobookLibrary *)library
{
    return [AudiobookLibrary sharedLibrary];
}

- (IBAction)toggleBrowseAudiobooks:(id)sender
{
    [self requestMode:PlayerModeRequestToggleAudiobooks];
}

- (void)setUpAudiobookModeResuming:(BOOL)resume
{
    [self setRadioStatus:@""];
    [self showBook:nil];
    [bookTableView reloadData];
    [self rebuildAudiobookMenu];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    Audiobook *last = [[self library] bookWithIdentifier:[defaults stringForKey:PlayerDefaultsAudiobook]];
    if (resume && last) {
        [self selectBookInList:last];
        [self showBook:last];
        if ([defaults boolForKey:PlayerDefaultsAudiobookPlaying]) {
            [self playBook:last atTime:[[self library] resumePositionOfBook:last]];
        }
    } else if ([[[self library] books] count] == 0) {
        [self setRadioStatus:NSLocalizedString(@"Add audiobooks with File > Add Audiobook..., or drop them here.", @"")];
    }
}

- (void)tearDownAudiobookMode
{
    [self keepBookPosition];
    [bookSession stop];
    [self runBookSaveTimer:NO];
    [self runPositionTimer:NO];
}

- (void)saveAudiobookStateForQuit
{
    PlayerPlaybackState state = [bookSession state];
    [self keepBookPosition];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:[currentBook identifier] ?: @"" forKey:PlayerDefaultsAudiobook];
    [defaults setBool:state == PlayerPlaybackPlaying || state == PlayerPlaybackOpening
               forKey:PlayerDefaultsAudiobookPlaying];
}

#pragma mark - Layout

// Bottom up like the podcast screens: transport, volume and status at the
// bottom; on a book's screen its timeline and bookmarks above them, the
// chapters taking the rest under a row with Back, the speed and Add
// Bookmark
- (void)layoutAudiobookMode
{
    NSRect bounds = [contentView bounds];
    CGFloat W = NSWidth(bounds);
    CGFloat H = NSHeight(bounds);
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat right = W - METRICS_CONTENT_SIDE_MARGIN;

    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    [self layoutTransportCenteredAt:NSMidX(bounds) y:y];
    y += 24 + METRICS_SPACE_12;
    [self layoutVolumeCenteredAt:NSMidX(bounds) y:y];
    y += METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
    [statusLabel setFrame:NSMakeRect(left, y, right - left, 17)];
    [self placeRadioSpinner];
    y += 17 + METRICS_SPACE_12;

    CGFloat top = H - METRICS_CONTENT_TOP_MARGIN;
    if (shownBook == nil) {
        [bookScrollView setFrame:NSMakeRect(left, y, right - left, top - y)];
    } else {
        [self layoutTimelineRowFrom:left to:right y:y];
        [bookTimelineView setFrame:[podcastTimelineView frame]];
        y += 16 + METRICS_SPACE_12;
        [bookmarkScrollView setFrame:NSMakeRect(left, y, right - left, kBookmarksHeight)];
        y += kBookmarksHeight + METRICS_SPACE_8;

        CGFloat rowY = top - METRICS_BUTTON_HEIGHT;
        [booksBackButton setFrame:NSMakeRect(left, rowY, 120, METRICS_BUTTON_HEIGHT)];
        CGFloat x = right - 120;
        [addBookmarkButton setFrame:NSMakeRect(x, rowY, 120, METRICS_BUTTON_HEIGHT)];
        x -= METRICS_SPACE_8 + 80;
        [speedPopUp setFrame:NSMakeRect(x, rowY, 80, METRICS_BUTTON_HEIGHT)];
        [chapterScrollView setFrame:NSMakeRect(left, y, right - left, rowY - METRICS_SPACE_8 - y)];
    }
    // The carousel's GL subwindow stays on screen when hidden
    [self setPictureFrame:NSZeroRect];
}

#pragma mark - The book that plays

- (NSTimeInterval)currentBookTime
{
    if (!currentBook) {
        return 0;
    }
    PlayerPlaybackState state = [bookSession state];
    NSUInteger index = [[bookSession playlist] currentIndex];
    if ((state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused) && index != NSNotFound) {
        return [currentBook bookTimeForFileIndex:index offset:[bookSession currentTime]];
    }
    // Opening or stopped: where it starts or was left
    return [[self library] positionOfBook:currentBook];
}

// Kept in the playback memory and written out: on pause, stop, quit,
// switching books and every little while as it plays
- (void)keepBookPosition
{
    if (!currentBook) {
        return;
    }
    PlayerPlaybackState state = [bookSession state];
    if (state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused) {
        [[self library] setPosition:[self currentBookTime] ofBook:currentBook];
    }
    [[self library] save];
}

- (void)bookSaveTimerFired:(NSTimer *)timer
{
    [self keepBookPosition];
    [bookTableView reloadData];
}

- (void)runBookSaveTimer:(BOOL)run
{
    if (!run) {
        [bookSaveTimer invalidate];
        bookSaveTimer = nil;
        return;
    }
    if (!bookSaveTimer) {
        bookSaveTimer = [NSTimer scheduledTimerWithTimeInterval:kBookSaveInterval target:self
                                                       selector:@selector(bookSaveTimerFired:)
                                                       userInfo:nil repeats:YES];
    }
}

- (void)playBook:(Audiobook *)book atTime:(NSTimeInterval)time
{
    if (!book) {
        return;
    }
    if (currentBook && ![[currentBook identifier] isEqualToString:[book identifier]]) {
        [self keepBookPosition];
    }
    [currentBook release];
    currentBook = [book retain];
    [[NSUserDefaults standardUserDefaults] setObject:[book identifier] forKey:PlayerDefaultsAudiobook];
    [bookSession setPlaybackRate:[[self library] speedOfBook:book]];
    [[self library] setPosition:time ofBook:book];
    NSTimeInterval offset = 0;
    NSUInteger index = [book fileIndexAtTime:time offset:&offset];
    if (index == NSNotFound) {
        return;
    }
    [bookSession playItems:[book files] fromIndex:index atTime:offset > 0 ? offset : -1];
    [self showBook:book];
    [self render];
}

// Within the file that is open a seek; otherwise that file opens there
- (void)seekBookTo:(NSTimeInterval)time
{
    if (!currentBook) {
        return;
    }
    time = MAX(0, MIN(time, [currentBook duration] - 0.5));
    NSTimeInterval offset = 0;
    NSUInteger index = [currentBook fileIndexAtTime:time offset:&offset];
    PlayerPlaybackState state = [bookSession state];
    BOOL open = state == PlayerPlaybackPlaying || state == PlayerPlaybackPaused;
    if (open && index == [[bookSession playlist] currentIndex]) {
        [bookSession seekToTime:offset];
    } else if (state == PlayerPlaybackStopped || state == PlayerPlaybackEmpty) {
        // Not playing: only where it goes on is moved
        [[self library] setPosition:time ofBook:currentBook];
    } else {
        [bookSession playItems:[currentBook files] fromIndex:index atTime:offset];
    }
    [self renderPosition];
}

- (Audiobook *)selectedListedBook
{
    NSInteger row = [bookTableView selectedRow];
    NSArray *books = [[self library] books];
    return row >= 0 && (NSUInteger)row < [books count] ? [books objectAtIndex:(NSUInteger)row] : nil;
}

- (void)audiobookPlayPause
{
    PlayerPlaybackState state = [bookSession state];
    Audiobook *chosen = shownBook ?: [self selectedListedBook] ?: currentBook;
    BOOL sameBook = chosen && currentBook
        && [[chosen identifier] isEqualToString:[currentBook identifier]];
    if (state == PlayerPlaybackPlaying || state == PlayerPlaybackOpening) {
        if (!sameBook && shownBook == nil && chosen) {
            [self playBook:chosen atTime:[[self library] resumePositionOfBook:chosen]];
            return;
        }
        [bookSession togglePlayPause];
        [self keepBookPosition];
        return;
    }
    if (state == PlayerPlaybackPaused && (sameBook || !chosen)) {
        // After a long pause the last seconds are heard again
        NSTimeInterval here = [self currentBookTime];
        NSTimeInterval resume = [[self library] resumePositionOfBook:currentBook];
        [bookSession togglePlayPause];
        if (resume < here - 0.5) {
            [self seekBookTo:resume];
        }
        return;
    }
    if (chosen) {
        [self playBook:chosen atTime:[[self library] resumePositionOfBook:chosen]];
    }
}

- (void)audiobookStop
{
    [self keepBookPosition];
    [bookSession stop];
    [self render];
}

- (void)audiobookSkipBy:(NSTimeInterval)seconds
{
    [self seekBookTo:[self currentBookTime] + seconds];
}

- (IBAction)previousChapter:(id)sender
{
    if (currentBook) {
        [self seekBookTo:[currentBook previousChapterStartFromTime:[self currentBookTime]]];
    }
}

- (IBAction)nextChapter:(id)sender
{
    NSTimeInterval next = [currentBook nextChapterStartFromTime:[self currentBookTime]];
    if (currentBook && next >= 0) {
        [self seekBookTo:next];
    }
}

- (void)bookTimelineSeek:(id)sender
{
    [self seekBookTo:[bookTimelineView currentTime]];
}

#pragma mark - Speed

- (void)setSpeedOfCurrentBook:(float)speed
{
    Audiobook *book = shownBook ?: currentBook;
    if (!book) {
        return;
    }
    speed = [PlayerResumeStore clampedSpeed:speed];
    [[self library] setSpeed:speed ofBook:book];
    [[self library] save];
    if (currentBook && [[book identifier] isEqualToString:[currentBook identifier]]) {
        [bookSession setPlaybackRate:speed];
    }
    [self showSpeed];
    [bookTableView reloadData];
    [self revalidateMenu];
}

- (float)speedOfShownBook
{
    Audiobook *book = shownBook ?: currentBook;
    return book ? [[self library] speedOfBook:book] : 1.0f;
}

- (IBAction)setPlaybackSpeed:(id)sender
{
    NSInteger tag = [sender isKindOfClass:[NSPopUpButton class]] ? [[sender selectedItem] tag] : [sender tag];
    [self setSpeedOfCurrentBook:tag / 100.0f];
}

- (IBAction)increaseSpeed:(id)sender
{
    [self setSpeedOfCurrentBook:[self speedOfShownBook] + kSpeedStep];
}

- (IBAction)decreaseSpeed:(id)sender
{
    [self setSpeedOfCurrentBook:[self speedOfShownBook] - kSpeedStep];
}

// The pop-up shows the nearest of its speeds to the book's
- (void)showSpeed
{
    float speed = [self speedOfShownBook];
    NSInteger best = 0;
    float distance = INFINITY;
    NSInteger i;
    for (i = 0; i < [speedPopUp numberOfItems]; i++) {
        float d = fabsf([[speedPopUp itemAtIndex:i] tag] / 100.0f - speed);
        if (d < distance) {
            distance = d;
            best = i;
        }
    }
    [speedPopUp selectItemAtIndex:best];
}

#pragma mark - Screens

- (void)selectBookInList:(Audiobook *)book
{
    NSUInteger index = 0;
    for (Audiobook *listed in [[self library] books]) {
        if ([[listed identifier] isEqualToString:[book identifier]]) {
            [bookTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
            [bookTableView scrollRowToVisible:index];
            return;
        }
        index++;
    }
}

- (void)showBook:(Audiobook *)book
{
    if (book != shownBook) {
        [shownBook release];
        shownBook = [book retain];
    }
    shownChapterIndex = NSNotFound;
    [chapterTableView reloadData];
    [bookmarkTableView reloadData];
    if (book) {
        NSMutableArray *times = [NSMutableArray array];
        NSMutableArray *titles = [NSMutableArray array];
        for (AudiobookChapter *chapter in [book chapters]) {
            [times addObject:@([chapter bookStart])];
            [titles addObject:[chapter title]];
        }
        [bookTimelineView setChapterTimes:times titles:titles];
        [self showSpeed];
        [self updateCurrentChapterMark];
    }
    [self render];
    [mainWindow makeFirstResponder:book ? chapterTableView : bookTableView];
}

- (IBAction)backToBooks:(id)sender
{
    [self keepBookPosition];
    [bookTableView reloadData];
    [self showBook:nil];
    if (currentBook) {
        [self selectBookInList:currentBook];
    }
}

- (void)openSelectedBook:(id)sender
{
    NSInteger row = [bookTableView clickedRow];
    NSArray *books = [[self library] books];
    if (row < 0) {
        row = [bookTableView selectedRow];
    }
    if (row < 0 || (NSUInteger)row >= [books count]) {
        return;
    }
    [self openBook:[books objectAtIndex:(NSUInteger)row]];
}

// Opening a book plays it where it was left, unless it is the one
// playing already
- (void)openBook:(Audiobook *)book
{
    if (currentBook && [[currentBook identifier] isEqualToString:[book identifier]]
        && [bookSession state] != PlayerPlaybackStopped && [bookSession state] != PlayerPlaybackEmpty) {
        [self showBook:currentBook];
        return;
    }
    [self playBook:book atTime:[[self library] resumePositionOfBook:book]];
}

- (void)playSelectedChapter:(id)sender
{
    NSInteger row = [chapterTableView clickedRow];
    if (row < 0) {
        row = [chapterTableView selectedRow];
    }
    if (row < 0 || !shownBook) {
        return;
    }
    NSTimeInterval start = [shownBook startOfChapterAtIndex:(NSUInteger)row];
    if (currentBook == shownBook && [bookSession state] != PlayerPlaybackStopped
        && [bookSession state] != PlayerPlaybackEmpty) {
        [self seekBookTo:start];
        if ([bookSession state] == PlayerPlaybackPaused) {
            [bookSession togglePlayPause];
        }
    } else {
        [self playBook:shownBook atTime:start];
    }
}

- (NSArray *)shownBookmarks
{
    return shownBook ? [[[self library] store] bookmarksForKey:[shownBook identifier]] : @[];
}

- (void)playSelectedBookmark:(id)sender
{
    NSInteger row = [bookmarkTableView clickedRow];
    NSArray *marks = [self shownBookmarks];
    if (row < 0) {
        row = [bookmarkTableView selectedRow];
    }
    if (row < 0 || (NSUInteger)row >= [marks count]) {
        return;
    }
    NSTimeInterval time = [[marks objectAtIndex:(NSUInteger)row] time];
    if (currentBook == shownBook && [bookSession state] != PlayerPlaybackStopped
        && [bookSession state] != PlayerPlaybackEmpty) {
        [self seekBookTo:time];
        if ([bookSession state] == PlayerPlaybackPaused) {
            [bookSession togglePlayPause];
        }
    } else {
        [self playBook:shownBook atTime:time];
    }
}

- (void)updateCurrentChapterMark
{
    if (!shownBook || shownBook != currentBook) {
        return;
    }
    NSUInteger index = [currentBook chapterIndexAtTime:[self currentBookTime]];
    if (index == shownChapterIndex) {
        return;
    }
    shownChapterIndex = index;
    [chapterTableView reloadData];
    [chapterTableView scrollRowToVisible:index];
}

- (NSString *)titleOfCurrentChapter
{
    NSArray *chapters = [currentBook chapters];
    NSUInteger index = [currentBook chapterIndexAtTime:[self currentBookTime]];
    return index < [chapters count] ? [[chapters objectAtIndex:index] title] : nil;
}

#pragma mark - Showing state

- (PlayerViewInputs)audiobookViewInputs
{
    PlayerViewInputs inputs = PlayerViewInputsMake(PlayerModeAudiobook);
    inputs.browsingBooks = shownBook == nil;
    inputs.itemName = [currentBook title];
    inputs.duration = [currentBook duration];
    inputs.position = [self currentBookTime];
    inputs.lastError = [bookSession lastError];
    inputs.pendingPause = [bookSession isPausePending];
    inputs.buffering = [bookSession isBuffering];
    inputs.dragHover = dragHover;
    inputs.fullscreen = isFullscreen;
    inputs.hasItems = [[[self library] books] count] > 0;
    inputs.hasPrevious = currentBook != nil;
    inputs.hasNext = currentBook != nil && [currentBook nextChapterStartFromTime:inputs.position] >= 0;
    return inputs;
}

- (void)showAudiobookPosition:(PlayerViewState)view
{
    [bookTimelineView setEnabled:view.sliderEnabled];
    [bookTimelineView setDuration:[currentBook duration]];
    [bookTimelineView setCurrentTime:view.sliderEnabled ? view.sliderValue : 0];
    [self updateCurrentChapterMark];
    PlayerPlaybackState state = [bookSession state];
    NSString *chapter = [self titleOfCurrentChapter];
    if (state == PlayerPlaybackPlaying && chapter) {
        [self setRadioStatus:[NSString stringWithFormat:@"%@ - %@", [currentBook title], chapter]];
    }
}

- (void)audiobookSessionDidChangeState
{
    PlayerPlaybackState state = [bookSession state];
    BOOL playing = state == PlayerPlaybackPlaying;
    if (playerMode == PlayerModeAudiobook) {
        [self runPositionTimer:playing];
    }
    [self runBookSaveTimer:playing];
    if (state == PlayerPlaybackStopped && currentBook && [bookSession lastError] == nil
        && [[bookSession playlist] currentIndex] + 1 >= [[currentBook files] count]
        && [self currentBookTime] > [currentBook duration] - 60) {
        // It played to its end: heard, and the next Play starts over
        [[self library] setPosition:[currentBook duration] ofBook:currentBook];
    }
    if (state == PlayerPlaybackPaused || state == PlayerPlaybackStopped) {
        [self keepBookPosition];
        [bookTableView reloadData];
    }
    if (state == PlayerPlaybackStopped && currentBook) {
        NSError *error = [bookSession lastError];
        [self setRadioStatus:error
            ? [NSString stringWithFormat:NSLocalizedString(@"Cannot play: %@", @""), [error localizedDescription]]
            : [NSString stringWithFormat:NSLocalizedString(@"%@ - Stopped", @""), [currentBook title]]];
    }
    [self render];
}

- (void)audiobookSessionDidChangeTrack
{
    [self keepBookPosition];
    [self updateCurrentChapterMark];
    [self render];
}

#pragma mark - Adding and removing

- (IBAction)addAudiobook:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseFiles:YES];
    [panel setCanChooseDirectories:YES];
    [panel setAllowsMultipleSelection:YES];
    [panel setAllowedFileTypes:[Audiobook audioExtensions]];
    [panel setTitle:NSLocalizedString(@"Add Audiobook", @"")];
    if ([panel runModal] != NSFileHandlingPanelOKButton) {
        return;
    }
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *url in [panel URLs]) {
        [paths addObject:[url path]];
    }
    [self addAudiobookPaths:paths];
}

// Read on a thread of its own: a folder of a hundred files takes a while
- (void)addAudiobookPaths:(NSArray *)paths
{
    if ([paths count] == 0) {
        return;
    }
    [self requestMode:PlayerModeRequestBook];
    if (shownBook) {
        [self showBook:nil];
    }
    booksBeingAdded += [paths count];
    [self setRadioStatus:NSLocalizedString(@"Adding audiobook...", @"")];
    NSArray *kept = [[paths copy] autorelease];
    PlayerRunInBackground(^{
        for (NSString *path in kept) {
            Audiobook *book = [Audiobook audiobookWithContentsOfPath:path];
            PlayerRunOnMainThread(^{
                [self audiobookRead:book fromPath:path];
            });
        }
    });
}

- (void)audiobookRead:(Audiobook *)book fromPath:(NSString *)path
{
    booksBeingAdded = booksBeingAdded > 0 ? booksBeingAdded - 1 : 0;
    if (!book) {
        [self setRadioStatus:[NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" has no audio to play.", @""), [path lastPathComponent]]];
        return;
    }
    [bookCovers removeObjectForKey:[book identifier]];
    [[self library] addBook:book];
    [bookTableView reloadData];
    [self rebuildAudiobookMenu];
    if (booksBeingAdded == 0) {
        [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Added \"%@\"", @""), [book title]]];
        if (playerMode == PlayerModeAudiobook && shownBook == nil) {
            [self selectBookInList:book];
        }
    }
    [self render];
}

- (IBAction)removeAudiobook:(id)sender
{
    Audiobook *book = shownBook ?: [self selectedListedBook];
    if (!book) {
        return;
    }
    if (currentBook && [[currentBook identifier] isEqualToString:[book identifier]]) {
        [bookSession stop];
        [currentBook release];
        currentBook = nil;
    }
    [[self library] removeBook:book];
    [bookCovers removeObjectForKey:[book identifier]];
    [self showBook:nil];
    [bookTableView reloadData];
    [self rebuildAudiobookMenu];
    [self render];
}

#pragma mark - Bookmarks

- (NSString *)runBookmarkNoteDialogAt:(NSString *)time
{
    NSRect frame = NSMakeRect(0, 0, 420, 132);
    NSPanel *panel = [[[NSPanel alloc] initWithContentRect:frame styleMask:NSTitledWindowMask
                                                   backing:NSBackingStoreBuffered defer:NO] autorelease];
    [panel setTitle:NSLocalizedString(@"Add Bookmark", @"")];
    NSView *cv = [panel contentView];
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat width = NSWidth(frame) - 2 * left;
    CGFloat y = NSHeight(frame) - METRICS_CONTENT_TOP_MARGIN - 17;

    NSTextField *message = PlayerMakeLabel(METRICS_FONT_SYSTEM_REGULAR_13);
    [message setFrame:NSMakeRect(left, y, width, 17)];
    [message setStringValue:[NSString stringWithFormat:
        NSLocalizedString(@"Bookmark at %@, with a note (optional):", @""), time]];
    [cv addSubview:message];

    y -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    NSTextField *input = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(left, y, width, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [input setEditable:YES];
    [input setBezeled:YES];
    [cv addSubview:input];

    CGFloat buttonX = NSWidth(frame) - left - METRICS_BUTTON_MIN_WIDTH;
    NSButton *ok = [[[NSButton alloc] initWithFrame:NSMakeRect(buttonX,
        METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
    [ok setTitle:NSLocalizedString(@"Add", @"")];
    [ok setBezelStyle:NSRoundedBezelStyle];
    [ok setKeyEquivalent:@"\r"];
    [ok setTarget:NSApp];
    [ok setAction:@selector(stopModal)];
    [cv addSubview:ok];

    buttonX -= METRICS_BUTTON_HORIZ_INTERSPACE + METRICS_BUTTON_MIN_WIDTH;
    NSButton *cancel = [[[NSButton alloc] initWithFrame:NSMakeRect(buttonX,
        METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
    [cancel setTitle:NSLocalizedString(@"Cancel", @"")];
    [cancel setBezelStyle:NSRoundedBezelStyle];
    [cancel setKeyEquivalent:@"\e"];
    [cancel setTarget:NSApp];
    [cancel setAction:@selector(abortModal)];
    [cv addSubview:cancel];

    [panel setInitialFirstResponder:input];
    [panel center];
    NSInteger response = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    if (response != NSRunStoppedResponse) {
        return nil;
    }
    return [[input stringValue] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (IBAction)addBookmark:(id)sender
{
    if (!currentBook) {
        return;
    }
    // Taken before the dialog, which may stay open while the book plays on
    NSTimeInterval time = [self currentBookTime];
    Audiobook *book = [[currentBook retain] autorelease];
    NSString *note = [self runBookmarkNoteDialogAt:PlayerFormatTime(time)];
    if (!note) {
        return;
    }
    [[[self library] store] addBookmarkAtTime:time note:note forKey:[book identifier]];
    [[self library] save];
    [bookmarkTableView reloadData];
    [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Bookmark added at %@", @""),
                          PlayerFormatTime(time)]];
}

- (void)removeBookmark:(id)sender
{
    NSInteger row = [bookmarkTableView clickedRow];
    if (row < 0) {
        row = [bookmarkTableView selectedRow];
    }
    NSArray *marks = [self shownBookmarks];
    if (row >= 0 && (NSUInteger)row < [marks count]) {
        [[[self library] store] removeBookmark:[marks objectAtIndex:(NSUInteger)row]
                                        forKey:[shownBook identifier]];
        [[self library] save];
        [bookmarkTableView reloadData];
    }
}

#pragma mark - Audiobooks menu

- (void)rebuildAudiobookMenu
{
    NSMenu *menu = [[[NSApp mainMenu] itemWithTag:PlayerMenuAudiobooksMenuTag] submenu];
    NSInteger separator = [menu indexOfItemWithTag:PlayerMenuAudiobookListTag];
    if (separator < 0) {
        return;
    }
    while ([menu numberOfItems] > separator + 1) {
        [menu removeItemAtIndex:[menu numberOfItems] - 1];
    }
    for (Audiobook *book in [[self library] books]) {
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:[book title]
                                                         action:@selector(audiobookChosen:)
                                                  keyEquivalent:@""];
        [item setTarget:self];
        [item setRepresentedObject:book];
    }
}

- (void)audiobookChosen:(id)sender
{
    Audiobook *book = [sender representedObject];
    [self requestMode:PlayerModeRequestBook];
    [self selectBookInList:book];
    [self openBook:book];
}

- (BOOL)isAudiobookMenuItem:(NSMenuItem *)item
{
    SEL action = [item action];
    return action == @selector(toggleBrowseAudiobooks:) || action == @selector(addAudiobook:)
        || action == @selector(removeAudiobook:) || action == @selector(previousChapter:)
        || action == @selector(nextChapter:) || action == @selector(addBookmark:)
        || action == @selector(increaseSpeed:) || action == @selector(decreaseSpeed:)
        || action == @selector(setPlaybackSpeed:) || action == @selector(audiobookChosen:);
}

- (BOOL)validateAudiobookMenuItem:(NSMenuItem *)item
{
    SEL action = [item action];
    BOOL inBooks = playerMode == PlayerModeAudiobook;
    Audiobook *book = shownBook ?: currentBook;
    if (action == @selector(toggleBrowseAudiobooks:)) {
        [item setState:inBooks ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(addAudiobook:)) {
        return YES;
    }
    if (action == @selector(audiobookChosen:)) {
        Audiobook *listed = [item representedObject];
        [item setState:inBooks && currentBook
            && [[listed identifier] isEqualToString:[currentBook identifier]] ? NSOnState : NSOffState];
        return YES;
    }
    if (action == @selector(removeAudiobook:)) {
        return inBooks && (shownBook != nil || [self selectedListedBook] != nil);
    }
    if (action == @selector(previousChapter:) || action == @selector(addBookmark:)) {
        return inBooks && currentBook != nil;
    }
    if (action == @selector(nextChapter:)) {
        return inBooks && currentBook != nil
            && [currentBook nextChapterStartFromTime:[self currentBookTime]] >= 0;
    }
    float speed = [self speedOfShownBook];
    if (action == @selector(setPlaybackSpeed:)) {
        [item setState:fabsf([item tag] / 100.0f - speed) < 0.01f ? NSOnState : NSOffState];
        return inBooks && book != nil;
    }
    if (action == @selector(increaseSpeed:)) {
        return inBooks && book != nil && speed < PlayerResumeMaximumSpeed;
    }
    return inBooks && book != nil && speed > PlayerResumeMinimumSpeed;
}

#pragma mark - Tables

- (NSImage *)coverOfBook:(Audiobook *)book
{
    NSImage *image = [bookCovers objectForKey:[book identifier]];
    if (image) {
        return image;
    }
    if ([book coverPath]) {
        image = [[[NSImage alloc] initWithContentsOfFile:[book coverPath]] autorelease];
    }
    if (!image && [book coverMediaPath]) {
        NSData *data = [[PlayerMediaInfo infoForItem:[book coverMediaPath]] artwork];
        image = data ? [[[NSImage alloc] initWithData:data] autorelease] : nil;
    }
    if (!image) {
        image = [self placeholderCoverWithTitle:[book title]];
    }
    [bookCovers setObject:image forKey:[book identifier]];
    return image;
}

- (NSInteger)audiobookNumberOfRowsInTableView:(NSTableView *)tableView
{
    if (tableView == bookTableView) {
        return (NSInteger)[[[self library] books] count];
    }
    if (tableView == chapterTableView) {
        return (NSInteger)[[shownBook chapters] count];
    }
    if (tableView == bookmarkTableView) {
        return (NSInteger)[[self shownBookmarks] count];
    }
    return 0;
}

- (id)audiobookTableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column
                     row:(NSInteger)row
{
    NSString *identifier = [column identifier];
    if (row < 0) {
        return nil;
    }
    if (tableView == bookTableView) {
        NSArray *books = [[self library] books];
        if ((NSUInteger)row >= [books count]) {
            return nil;
        }
        Audiobook *book = [books objectAtIndex:(NSUInteger)row];
        if ([identifier isEqualToString:@"cover"]) {
            return [self coverOfBook:book];
        }
        if ([identifier isEqualToString:@"title"]) {
            return [book title];
        }
        if ([identifier isEqualToString:@"author"]) {
            return [[book author] length] > 0 ? [book author] : NSLocalizedString(@"Unknown Author", @"");
        }
        NSString *text = [[self library] progressTextOfBook:book];
        float speed = [[self library] speedOfBook:book];
        return fabsf(speed - 1.0f) < 0.01f ? text : [NSString stringWithFormat:@"%@ (%gx)", text, speed];
    }
    if (tableView == chapterTableView) {
        NSArray *chapters = [shownBook chapters];
        if ((NSUInteger)row >= [chapters count]) {
            return nil;
        }
        AudiobookChapter *chapter = [chapters objectAtIndex:(NSUInteger)row];
        if ([identifier isEqualToString:@"number"]) {
            return [NSString stringWithFormat:@"%ld", (long)row + 1];
        }
        if ([identifier isEqualToString:@"title"]) {
            return [chapter title];
        }
        return PlayerFormatTime([chapter duration]);
    }
    if (tableView == bookmarkTableView) {
        NSArray *marks = [self shownBookmarks];
        if ((NSUInteger)row >= [marks count]) {
            return nil;
        }
        PlayerBookmark *mark = [marks objectAtIndex:(NSUInteger)row];
        if ([identifier isEqualToString:@"time"]) {
            return PlayerFormatTime([mark time]);
        }
        if ([identifier isEqualToString:@"chapter"]) {
            NSArray *chapters = [shownBook chapters];
            NSUInteger index = [shownBook chapterIndexAtTime:[mark time]];
            return index < [chapters count] ? [[chapters objectAtIndex:index] title] : @"";
        }
        return [mark note];
    }
    return nil;
}

// The chapter playing is drawn bold; cells draw no background of their
// own over the alternating rows
- (void)audiobookTableView:(NSTableView *)tableView willDisplayCell:(id)cell
            forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if ([cell respondsToSelector:@selector(setDrawsBackground:)]) {
        [cell setDrawsBackground:NO];
    }
    if ([cell respondsToSelector:@selector(setTextColor:)]) {
        [cell setTextColor:[tableView isRowSelected:row]
            ? [NSColor selectedTextColor] : [NSColor controlTextColor]];
    }
    if (tableView == bookTableView && [cell isKindOfClass:[AudiobookProgressCell class]]) {
        NSArray *books = [[self library] books];
        if (row >= 0 && (NSUInteger)row < [books count]) {
            [cell setProgress:[[self library] progressOfBook:[books objectAtIndex:(NSUInteger)row]]];
        }
    }
    if (tableView == chapterTableView && [cell respondsToSelector:@selector(setFont:)]) {
        BOOL current = shownBook == currentBook && (NSUInteger)row == shownChapterIndex;
        [cell setFont:current ? METRICS_FONT_SYSTEM_BOLD_13 : METRICS_FONT_SYSTEM_REGULAR_13];
    }
}

@end
