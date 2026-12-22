/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerController.h"
#import "PlayerController+Private.h"
#import "PlayerMenu.h"
#import "AppearanceMetrics.h"
#import "Podcast.h"
#import "PodcastEpisode.h"
#import "PodcastChapter.h"
#import "PodcastNotesText.h"
#import "PodcastPlaybackMemory.h"
#import "PodcastQueue.h"
#import "PodcastOPML.h"
#import "PodcastSharedFile.h"
#import "PlayerResumeStore.h"
#import "StreamPlayer.h"

@implementation PlayerController (Podcast)

- (void)createPodcastViews
{
    NSSearchField *field = [[[NSSearchField alloc] initWithFrame:NSZeroRect] autorelease];
    [[field cell] setPlaceholderString:NSLocalizedString(@"Search Podcasts", @"")];
    [field setTarget:self];
    [field setAction:@selector(podcastSearch:)];
    [field setHidden:YES];
    // The search field, Subscribe and Back live in the podcast screens'
    // toolbars (PlayerToolbars), not the content
    podcastSearchField = field;

    subscribeButton = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [subscribeButton setBezelStyle:NSRoundedBezelStyle];
    [subscribeButton setTitle:NSLocalizedString(@"Subscribe", @"")];
    [subscribeButton setTarget:self];
    [subscribeButton setAction:@selector(toggleSubscribe:)];
    [subscribeButton setRefusesFirstResponder:YES];
    [subscribeButton setHidden:YES];

    backButton = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [backButton setBezelStyle:NSRoundedBezelStyle];
    [backButton setTitle:NSLocalizedString(@"< Shows", @"")];
    [backButton setTarget:self];
    [backButton setAction:@selector(backToShows:)];
    [backButton setRefusesFirstResponder:YES];
    [backButton setHidden:YES];

    episodeTableView = [[[NSTableView alloc] initWithFrame:NSZeroRect] autorelease];
    [episodeTableView setUsesAlternatingRowBackgroundColors:YES];
    // A dot for what was not heard yet, as SoundLibrary shows it
    NSTableColumn *playedColumn = [[[NSTableColumn alloc] initWithIdentifier:@"played"] autorelease];
    [[playedColumn headerCell] setStringValue:@""];
    [playedColumn setWidth:18];
    [episodeTableView addTableColumn:playedColumn];
    NSTableColumn *titleColumn = [[[NSTableColumn alloc] initWithIdentifier:@"title"] autorelease];
    [[titleColumn headerCell] setStringValue:NSLocalizedString(@"Title", @"")];
    [titleColumn setWidth:300];
    [episodeTableView addTableColumn:titleColumn];

    NSTableColumn *dateColumn = [[[NSTableColumn alloc] initWithIdentifier:@"date"] autorelease];
    [[dateColumn headerCell] setStringValue:NSLocalizedString(@"Date", @"")];
    [dateColumn setWidth:140];
    [episodeTableView addTableColumn:dateColumn];

    NSTableColumn *durationColumn = [[[NSTableColumn alloc] initWithIdentifier:@"duration"] autorelease];
    [[durationColumn headerCell] setStringValue:NSLocalizedString(@"Duration", @"")];
    [durationColumn setWidth:70];
    [episodeTableView addTableColumn:durationColumn];

    // A double click plays; the list is not for editing
    for (NSTableColumn *column in [episodeTableView tableColumns]) {
        [column setEditable:NO];
    }
    [episodeTableView setDataSource:self];
    [episodeTableView setDelegate:self];
    [episodeTableView setTarget:self];
    [episodeTableView setDoubleAction:@selector(playSelectedEpisode:)];
    [episodeTableView setAllowsEmptySelection:YES];

    episodeScrollView = [[[NSScrollView alloc] initWithFrame:NSZeroRect] autorelease];
    [episodeScrollView setDocumentView:episodeTableView];
    [episodeScrollView setHasVerticalScroller:YES];
    [episodeScrollView setAutohidesScrollers:YES];
    [episodeScrollView setBorderType:NSBezelBorder];
    [episodeScrollView setHidden:YES];
    [contentView addSubview:episodeScrollView];

    // Built in the order ODLogWindowController/MarkdownReader's AppController
    // use for a programmatic wrapping NSTextView in an NSScrollView: size
    // the scroll view first and read its real contentSize back, then give
    // the text view an explicit -setMaxSize: and container size matching
    // it. Skipping -setMaxSize: leaves it capped at the view's small
    // creation-time frame, which produces a negative, warned-about
    // container width once -layoutPodcastMode later resizes it larger.
    showNotesScrollView = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 80)] autorelease];
    [showNotesScrollView setHasVerticalScroller:YES];
    [showNotesScrollView setAutohidesScrollers:YES];
    [showNotesScrollView setBorderType:NSBezelBorder];

    NSSize notesContentSize = [showNotesScrollView contentSize];
    showNotesTextView = [[[NSTextView alloc]
        initWithFrame:NSMakeRect(0, 0, notesContentSize.width, notesContentSize.height)] autorelease];
    [showNotesTextView setMinSize:NSMakeSize(0.0, notesContentSize.height)];
    [showNotesTextView setMaxSize:NSMakeSize(FLT_MAX, FLT_MAX)];
    [showNotesTextView setVerticallyResizable:YES];
    [showNotesTextView setHorizontallyResizable:NO];
    [showNotesTextView setAutoresizingMask:NSViewWidthSizable];
    [showNotesTextView setEditable:NO];
    [showNotesTextView setSelectable:YES];
    [showNotesTextView setDrawsBackground:YES];
    [showNotesTextView setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [showNotesTextView setTextContainerInset:NSMakeSize(4.0, 4.0)];
    [[showNotesTextView textContainer] setContainerSize:NSMakeSize(notesContentSize.width, FLT_MAX)];
    [[showNotesTextView textContainer] setWidthTracksTextView:YES];

    [showNotesScrollView setDocumentView:showNotesTextView];
    [showNotesScrollView setHidden:YES];
    [contentView addSubview:showNotesScrollView];

    // Played in SoundLibrary meanwhile
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sharedPodcastFilesDidChange:)
                                                 name:PodcastManagerFilesDidChangeNotification object:nil];

    podcastTimelineView = [[[PlayerTimelineView alloc] initWithFrame:NSZeroRect] autorelease];
    [podcastTimelineView setTarget:self];
    [podcastTimelineView setAction:@selector(podcastTimelineSeek:)];
    [podcastTimelineView setEnabled:NO];
    [podcastTimelineView setHidden:YES];
    [contentView addSubview:podcastTimelineView];
}

#pragma mark - Mode switching

- (IBAction)toggleBrowsePodcasts:(id)sender
{
    [self requestMode:PlayerModeRequestTogglePodcasts];
}

// Entering podcasts, from -switchToMode:resuming: only
- (void)setUpPodcastModeResuming:(BOOL)resume
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    RadioManager *radio = [RadioManager sharedManager];
    [radio setDelegate:self];
    [radio setVolume:[self volume]];
    [radio setMuted:[session muted]];

    PodcastManager *podcasts = [PodcastManager sharedManager];
    [podcasts setDelegate:self];
    [podcasts clearSelectedShow];

    // Back where it was left only when resuming at launch; switching modes
    // within a running session starts the search box, and the Subscribe
    // button it drives, clean
    NSString *query = resume ? ([defaults stringForKey:PlayerDefaultsPodcastSearch] ?: @"") : @"";
    [podcastSearchField setStringValue:query];
    [subscribeButton setTitle:NSLocalizedString(@"Subscribe", @"")];
    [subscribeButton setEnabled:NO];

    Podcast *restoredShow = resume
        ? [Podcast podcastWithPropertyList:[defaults dictionaryForKey:PlayerDefaultsPodcastShow]]
        : nil;
    if (restoredShow) {
        [pendingResumeEpisodeIdentifier release];
        pendingResumeEpisodeIdentifier = [[defaults stringForKey:PlayerDefaultsPodcastEpisode] copy];
        pendingResumePosition = [defaults doubleForKey:PlayerDefaultsPodcastPosition];
        pendingResumeShouldPlay = [defaults boolForKey:PlayerDefaultsPodcastPlaying];
        [self setRadioStatus:NSLocalizedString(@"Loading episodes...", @"")];
        [podcasts selectShow:restoredShow];
    } else {
        [self setRadioStatus:NSLocalizedString(@"Loading...", @"")];
        [flowView reloadData];
        [podcasts searchPodcasts:query];
    }
}

// Leaving podcasts, from -switchToMode:resuming: only
- (void)tearDownPodcastMode
{
    [[RadioManager sharedManager] stop];
    [[PodcastManager sharedManager] clearSelectedShow];
    [currentPlayingEpisode release];
    currentPlayingEpisode = nil;
    [currentPlayingPodcast release];
    currentPlayingPodcast = nil;
    [self runPositionTimer:NO];
}

// Called from -applicationShouldTerminate: while the episode is still
// playing (or sitting where it was stopped), so -currentTime reads the
// real position rather than whatever it was left at by a later -stop.
- (void)savePodcastPlaybackStateForQuit
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (currentPlayingPodcast) {
        [defaults setObject:[currentPlayingPodcast propertyList] forKey:PlayerDefaultsPodcastShow];
    }
    NSString *identifier = [currentPlayingEpisode identifier];
    [defaults setObject:identifier ?: @"" forKey:PlayerDefaultsPodcastEpisode];
    [defaults setDouble:[[RadioManager sharedManager] currentTime] forKey:PlayerDefaultsPodcastPosition];
    [defaults setBool:[[RadioManager sharedManager] isPlaying] forKey:PlayerDefaultsPodcastPlaying];
    RadioManager *radio = [RadioManager sharedManager];
    [podcastMemory noteBeforeQuittingState:[radio state] position:[radio currentTime]];
}

#pragma mark - Layout

// Shows screen: the same carousel + search field idiom as Radio, with a
// Subscribe/Unsubscribe button beside the search field in the toolbar.
// Episodes screen: a Back button in the toolbar where the search field
// was, and a table in place of the carousel - episodes share one artwork,
// so a table of title/date/duration carries more information than a row
// of identical covers.
- (void)layoutPodcastMode
{
    NSRect bounds = [contentView bounds];
    CGFloat W = NSWidth(bounds);
    CGFloat H = NSHeight(bounds);
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat right = W - METRICS_CONTENT_SIDE_MARGIN;
    BOOL showingEpisodes = [self podcastShowsEpisodeList];


    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    [self layoutTransportCenteredAt:NSMidX(bounds) y:y];
    y += 24 + METRICS_SPACE_12;

    [self layoutVolumeCenteredAt:NSMidX(bounds) y:y];
    y += METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;

    // Same vertical rhythm as Radio even without the radio-text line, so
    // the status row lands in the same place in both modes
    y += 15 + 4;
    [statusLabel setFrame:NSMakeRect(left, y, right - left, 17)];
    [self placeRadioSpinner];
    y += 17 + METRICS_SPACE_12;

    // The search field, Subscribe and Back are in the toolbar above, so
    // the content below starts right at its top
    if (showingEpisodes) {
        // Bottom-up, under the toolbar: the timeline sits right above
        // the transport cluster (it is about current playback, so it
        // belongs with the controls below it), show notes above that, and
        // the episode table - the primary content - takes whatever space
        // is left at the top.
        CGFloat timelineRowHeight = 16.0;
        [self layoutTimelineRowFrom:left to:right y:y];
        CGFloat afterTimeline = y + timelineRowHeight + METRICS_SPACE_12;

        CGFloat notesHeight = 80.0;
        [showNotesScrollView setFrame:NSMakeRect(left, afterTimeline, right - left, notesHeight)];
        CGFloat afterNotes = afterTimeline + notesHeight + METRICS_SPACE_12;

        [episodeScrollView setFrame:NSMakeRect(left, afterNotes, right - left, H - afterNotes)];
        // The carousel draws through its own X subwindow, which -setHidden:
        // above does not unmap - it has to be parked at zero size, same as
        // when video replaces it (setPictureFrame:'s own doc comment)
        [self setPictureFrame:NSZeroRect];
    } else {
        [self setPictureFrame:NSMakeRect(0, y, W, H - y)];
    }
}

#pragma mark - Shows screen

- (NSArray *)podcastShowsList
{
    PodcastManager *podcasts = [PodcastManager sharedManager];
    if ([[podcastSearchField stringValue] length] > 0) {
        return [podcasts searchResults];
    }
    return [podcasts subscriptions];
}

- (void)updatePodcastSubscribeButton
{
    NSArray *shows = [self podcastShowsList];
    NSUInteger index = [flowView selectedIndex];
    if (index >= [shows count]) {
        [subscribeButton setEnabled:NO];
        return;
    }
    Podcast *show = [shows objectAtIndex:index];
    BOOL subscribed = [[PodcastManager sharedManager] isSubscribed:show];
    [subscribeButton setTitle:subscribed ? NSLocalizedString(@"Unsubscribe", @"") : NSLocalizedString(@"Subscribe", @"")];
    [subscribeButton setEnabled:YES];
}

- (void)prefetchPodcastArtworkAround:(NSUInteger)index
{
    PodcastManager *podcasts = [PodcastManager sharedManager];
    NSArray *shows = [self podcastShowsList];
    NSUInteger count = [shows count];
    if (count == 0) {
        return;
    }
    NSUInteger first = index > 12 ? index - 12 : 0;
    NSUInteger last = MIN(count, index + 13);
    for (NSUInteger i = first; i < last; i++) {
        [podcasts prefetchArtworkForPodcast:[shows objectAtIndex:i] atIndex:i];
    }
    [flowView updateTexturesForIndices:
        [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(first, last - first)]];
}

// Browsing the carousel (mouse or arrow keys) only updates what is on
// screen here - the Subscribe button's state and which artwork is loaded.
// It does NOT open the show: unlike Radio (where resting plays a preview
// at once), opening a podcast's episode list is a deliberate step, taken
// by pressing Play/Space (-podcastPlayPause) or choosing a subscription
// from the Podcasts menu (-podcastShowChosen:).
- (void)podcastBrowseToShowAtIndex:(NSUInteger)index
{
    NSArray *shows = [self podcastShowsList];
    if (index >= [shows count]) {
        return;
    }
    [self prefetchPodcastArtworkAround:index];
    [self updatePodcastSubscribeButton];
}

- (void)podcastSearch:(id)sender
{
    NSString *query = [[sender stringValue] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceCharacterSet]];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:query forKey:PlayerDefaultsPodcastSearch];
    [defaults synchronize];
    [[PodcastManager sharedManager] searchPodcasts:query];
}

- (IBAction)toggleSubscribe:(id)sender
{
    NSArray *shows = [self podcastShowsList];
    NSUInteger index = [flowView selectedIndex];
    if (index >= [shows count]) {
        return;
    }
    Podcast *show = [shows objectAtIndex:index];
    PodcastManager *podcasts = [PodcastManager sharedManager];
    if ([podcasts isSubscribed:show]) {
        [podcasts unsubscribeFromPodcast:show];
    } else {
        [podcasts subscribeToPodcast:show];
    }
    [self updatePodcastSubscribeButton];
}

#pragma mark - Episodes screen

- (IBAction)backToShows:(id)sender
{
    showingUpNext = NO;
    [[PodcastManager sharedManager] clearSelectedShow];
    [flowView reloadData];
    [self render];
    [mainWindow makeFirstResponder:podcastSearchField];
}

- (void)playPodcastEpisodeAtIndex:(NSUInteger)index
{
    NSArray *episodes = [self podcastListEpisodes];
    if (index >= [episodes count]) {
        return;
    }
    [self playEpisode:[episodes objectAtIndex:index] ofShow:[self showOfListRow:(NSInteger)index]
                atRow:(NSInteger)index];
}

- (void)playEpisode:(PodcastEpisode *)episode ofShow:(Podcast *)show atRow:(NSInteger)row
{
    if ([[episode streamURL] length] == 0) {
        return;
    }
    [episode retain];
    [currentPlayingEpisode release];
    currentPlayingEpisode = episode;
    [show retain];
    [currentPlayingPodcast release];
    currentPlayingPodcast = show;
    if ([episode feedURL] == nil) {
        [episode setFeedURL:[show feedURL]];
    }
    // Taken from Up Next once it plays, as in SoundLibrary
    PodcastQueue *queue = [self podcastQueue];
    if ([queue containsEpisode:episode]) {
        [queue removeEpisode:episode];
        [queue save];
        if (showingUpNext) {
            [episodeTableView reloadData];
            row = -1;
        }
    }
    [podcastTimelineView setDuration:0];
    [podcastTimelineView setCurrentTime:0];
    [self loadChaptersForEpisode:episode];
    // The position saved at the last quit applies once, to whichever
    // episode is played first after launch - auto-played, or the restored
    // row the user pressed Play on - and only if it is that episode
    // It goes on where it was left, in either program, at its show's speed
    if (podcastMemory == nil) {
        podcastMemory = [[PodcastPlaybackMemory alloc] initWithStore:[PlayerResumeStore sharedStore]];
    }
    NSTimeInterval start = [podcastMemory startEpisode:episode duration:[episode durationSeconds] atDate:[NSDate date]];
    if (pendingResumeEpisodeIdentifier) {
        NSString *identifier = [episode identifier];
        if (start <= 0 && [identifier isEqualToString:pendingResumeEpisodeIdentifier]) {
            start = pendingResumePosition;
        }
        [pendingResumeEpisodeIdentifier release];
        pendingResumeEpisodeIdentifier = nil;
    }
    RadioManager *radio = [RadioManager sharedManager];
    [radio setDelegate:self];
    [radio playURL:[episode streamURL] displayName:[episode title] startingAt:start > 0 ? start : -1.0];
    if ([show feedURL]) {
        [radio setPlaybackRate:[[PlayerResumeStore sharedStore] speedForKey:PodcastShowSpeedKey([show feedURL])]];
    }
    if (row >= 0) {
        [episodeTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
    }
    [self updateShowNotesForSelection];
    [self render];
}

- (void)applyChapters:(NSArray *)chapters toTimeline:(PlayerTimelineView *)timeline
{
    NSMutableArray *times = [NSMutableArray arrayWithCapacity:[chapters count]];
    NSMutableArray *titles = [NSMutableArray arrayWithCapacity:[chapters count]];
    for (PodcastChapter *chapter in chapters) {
        [times addObject:@([chapter startTime])];
        [titles addObject:[chapter title] ?: @""];
    }
    [timeline setChapterTimes:times titles:titles];
}

// Chapters come either inline from the feed (Podlove Simple Chapters,
// already parsed) or, when the feed only pointed at a separate JSON file
// (Podcast Namespace <podcast:chapters url>), fetched here the first time
// the episode is actually played - not for every episode in the list.
- (void)loadChaptersForEpisode:(PodcastEpisode *)episode
{
    NSArray *chapters = [episode chapters];
    if ([chapters count] > 0) {
        [self applyChapters:chapters toTimeline:podcastTimelineView];
        return;
    }
    [podcastTimelineView setChapterTimes:nil titles:nil];

    NSString *url = [episode chaptersURL];
    if ([url length] == 0) {
        return;
    }
    [PodcastChapter fetchChaptersFromURL:url completion:^(NSArray *fetched, NSError *error) {
        if (self->currentPlayingEpisode != episode || [fetched count] == 0) {
            return;   // a different episode started meanwhile, or nothing came back
        }
        [episode setChapters:fetched];
        [self applyChapters:fetched toTimeline:self->podcastTimelineView];
    }];
}

- (void)playSelectedEpisode:(id)sender
{
    NSInteger row = [episodeTableView clickedRow];
    if (row < 0) {
        row = [episodeTableView selectedRow];
    }
    if (row < 0) {
        return;
    }
    [self playPodcastEpisodeAtIndex:(NSUInteger)row];
}

#pragma mark - Controls

- (void)podcastPlayPause
{
    PodcastManager *podcasts = [PodcastManager sharedManager];
    RadioManager *radio = [RadioManager sharedManager];
    PlayerPlaybackState state = [radio state];
    if (state == PlayerPlaybackPlaying && [radio duration] <= 0) {
        // A live stream cannot resume where it paused; pausing stops it
        [self podcastStop];
        return;
    }
    if (state == PlayerPlaybackOpening || state == PlayerPlaybackPlaying
        || state == PlayerPlaybackPaused) {
        // An episode pauses and goes on where it was; one still opening
        // lands paused
        [radio togglePause];
        return;
    }
    if (![self podcastShowsEpisodeList]) {
        // Shows screen: Play is the explicit "open this show" action -
        // browsing the carousel itself never opens the episode list
        NSArray *shows = [self podcastShowsList];
        NSUInteger index = [flowView selectedIndex];
        if (index < [shows count]) {
            [podcasts selectShow:[shows objectAtIndex:index]];
        }
        return;
    }
    NSInteger row = [episodeTableView selectedRow];
    if (row < 0 && [[self podcastListEpisodes] count] > 0) {
        row = 0;
    }
    if (row >= 0) {
        [self playPodcastEpisodeAtIndex:(NSUInteger)row];
    }
}

- (void)podcastStop
{
    [[RadioManager sharedManager] stop];
    [self render];
}

- (void)podcastStepEpisodeBy:(NSInteger)delta
{
    NSInteger count = (NSInteger)[[self podcastListEpisodes] count];
    if (count < 2) {
        return;
    }
    NSInteger current = [episodeTableView selectedRow];
    if (current < 0) {
        current = 0;
    }
    NSInteger newIndex = ((current + delta) % count + count) % count;
    [self playPodcastEpisodeAtIndex:(NSUInteger)newIndex];
}

- (void)podcastNextEpisode
{
    [self podcastStepEpisodeBy:1];
}

- (void)podcastPreviousEpisode
{
    [self podcastStepEpisodeBy:-1];
}

#pragma mark - Podcasts menu

- (void)rebuildPodcastSubscriptionMenu
{
    NSMenu *menu = [[[NSApp mainMenu] itemWithTag:PlayerMenuPodcastsMenuTag] submenu];
    NSInteger separator = [menu indexOfItemWithTag:PlayerMenuSubscriptionListTag];
    if (separator < 0) {
        return;
    }
    while ([menu numberOfItems] > separator + 1) {
        [menu removeItemAtIndex:[menu numberOfItems] - 1];
    }
    for (Podcast *show in [[PodcastManager sharedManager] subscriptions]) {
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:[show name] ?: NSLocalizedString(@"Unknown Podcast", @"")
                                           action:@selector(podcastShowChosen:)
                                    keyEquivalent:@""];
        [item setTarget:self];
        [item setRepresentedObject:show];
    }
}

- (void)podcastShowChosen:(id)sender
{
    [self requestMode:PlayerModeRequestShow];
    [[PodcastManager sharedManager] selectShow:[sender representedObject]];
}

- (BOOL)validatePodcastMenuItem:(NSMenuItem *)item
{
    if ([self isPodcastMenuItem:item]) {
        return [self validatePodcastActionItem:item];
    }
    if ([item action] == @selector(toggleBrowsePodcasts:)) {
        [item setState:(playerMode == PlayerModePodcast) ? NSOnState : NSOffState];
        return YES;
    }
    Podcast *show = [item representedObject];
    if ([show isKindOfClass:[Podcast class]]) {
        Podcast *current = [[PodcastManager sharedManager] currentShow];
        BOOL on = playerMode == PlayerModePodcast && current != nil
            && [current isSamePodcastAs:show];
        [item setState:on ? NSOnState : NSOffState];
    }
    return YES;
}

#pragma mark - PodcastManagerDelegate

- (void)podcastManagerDidUpdateSearchResults:(PodcastManager *)manager
{
    if (playerMode != PlayerModePodcast || [manager currentShow] != nil) {
        return;
    }
    [flowView reloadData];
    NSArray *shows = [self podcastShowsList];
    // Done: what Loading... or Searching... said is over
    if ([[podcastSearchField stringValue] length] == 0) {
        [self setRadioStatus:[shows count] > 0 ? @""
            : NSLocalizedString(@"No subscriptions. Search above, or choose Podcasts > Subscribe to Podcast.", @"")];
    } else if ([shows count] == 0) {
        [self setRadioStatus:NSLocalizedString(@"No podcasts found.", @"")];
    } else {
        [self setRadioStatus:@""];
    }
    if ([shows count] > 0) {
        suppressFlowSelection = YES;
        [flowView setSelectedIndex:0];
        suppressFlowSelection = NO;
        [self prefetchPodcastArtworkAround:0];
    }
    [self updatePodcastSubscribeButton];
    [self render];
}

- (void)podcastManagerDidUpdateSubscriptions:(PodcastManager *)manager
{
    if (playerMode != PlayerModePodcast) {
        return;
    }
    [self rebuildPodcastSubscriptionMenu];
    if ([manager currentShow] == nil && [[podcastSearchField stringValue] length] == 0) {
        [flowView reloadData];
    }
    [self updatePodcastSubscribeButton];
}

- (void)podcastManager:(PodcastManager *)manager didUpdateEpisodesForShow:(Podcast *)show
   episodes:(NSArray *)episodes error:(NSString *)error
{
    if (playerMode != PlayerModePodcast) {
        return;
    }
    if (!episodes) {
        [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Cannot load episodes: %@", @""), error]];
        [manager clearSelectedShow];
        [self render];
        return;
    }
    [self render];
    [episodeTableView reloadData];
    [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"%tu episodes - %@", @""),
        [episodes count], [show name]]];

    // Opening a show never restarts something already underway: first, an
    // episode of this exact show still loaded from earlier this session
    // (Back doesn't stop playback, so reopening must not jump to a
    // different episode); second, the show/episode/position saved at the
    // last quit, restored at launch. Only once neither applies does Play
    // actually pick something - the newest episode, or the oldest one not
    // yet heard, per Preferences.
    NSString *continuingIdentifier = (currentPlayingEpisode != nil
        && currentPlayingPodcast != nil && [currentPlayingPodcast isSamePodcastAs:show])
        ? [currentPlayingEpisode identifier]
        : nil;
    NSUInteger continuingIndex = continuingIdentifier
        ? [self indexOfEpisodeMatchingIdentifier:continuingIdentifier inEpisodes:episodes]
        : NSNotFound;

    if (continuingIndex != NSNotFound) {
        [episodeTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:continuingIndex] byExtendingSelection:NO];
        [episodeTableView scrollRowToVisible:continuingIndex];
    } else {
        NSUInteger resumeIndex = pendingResumeEpisodeIdentifier
            ? [self indexOfEpisodeMatchingIdentifier:pendingResumeEpisodeIdentifier inEpisodes:episodes]
            : NSNotFound;
        if (resumeIndex != NSNotFound) {
            [episodeTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:resumeIndex] byExtendingSelection:NO];
            [episodeTableView scrollRowToVisible:resumeIndex];
            if (pendingResumeShouldPlay) {
                [self playPodcastEpisodeAtIndex:resumeIndex];
            }
            // Not auto-playing: pendingResumeEpisodeIdentifier stays armed
            // so the saved position is applied once the user presses Play
            // on the already-selected row (-podcastPlayPause plays the
            // selection)
        } else {
            if (pendingResumeEpisodeIdentifier) {
                // The saved episode is no longer in the feed; nothing to resume
                [pendingResumeEpisodeIdentifier release];
                pendingResumeEpisodeIdentifier = nil;
            }
            NSUInteger autoPlayIndex = [self indexOfAutoPlayEpisodeInEpisodes:episodes];
            if (autoPlayIndex != NSNotFound) {
                [self playPodcastEpisodeAtIndex:autoPlayIndex];
            }
        }
    }
    [self updateShowNotesForSelection];
    [self render];
    [mainWindow makeFirstResponder:episodeTableView];
}

// Play is what opens a show - the newest episode by default, or the
// oldest one Preferences says has not been played yet (scanning from the
// end of a newest-first feed). Everything already played falls back to
// the newest, same as the default.
- (NSUInteger)indexOfAutoPlayEpisodeInEpisodes:(NSArray *)episodes
{
    if ([episodes count] == 0) {
        return NSNotFound;
    }
    if (![PreferencesController podcastAutoPlayOldestUnplayed]) {
        return 0;
    }
    PodcastManager *podcasts = [PodcastManager sharedManager];
    for (NSInteger i = (NSInteger)[episodes count] - 1; i >= 0; i--) {
        if (![podcasts isEpisodePlayed:[episodes objectAtIndex:(NSUInteger)i]]) {
            return (NSUInteger)i;
        }
    }
    return 0;
}

- (NSUInteger)indexOfEpisodeMatchingIdentifier:(NSString *)identifier inEpisodes:(NSArray *)episodes
{
    for (NSUInteger i = 0; i < [episodes count]; i++) {
        PodcastEpisode *episode = [episodes objectAtIndex:i];
        NSString *episodeIdentifier = [episode identifier];
        if ([episodeIdentifier isEqualToString:identifier]) {
            return i;
        }
    }
    return NSNotFound;
}

- (void)podcastManagerDidUpdateStatus:(PodcastManager *)manager status:(NSString *)status
{
    if (playerMode != PlayerModePodcast) {
        return;
    }
    if ([status length] > 0) {
        [self setRadioStatus:status];
    }
}

- (void)podcastManager:(PodcastManager *)manager didLoadArtworkAtIndex:(NSUInteger)index
{
    if (playerMode == PlayerModePodcast && [manager currentShow] == nil) {
        [flowView updateTexturesForIndices:[NSIndexSet indexSetWithIndex:index]];
    }
}

#pragma mark - RadioManagerDelegate forwarding (called from PlayerController+Radio.m)

- (void)podcastDidStartPlayingEpisode
{
    [self setRadioStatus:currentPlayingEpisode ? [currentPlayingEpisode title] : NSLocalizedString(@"Playing", @"")];
    [self render];
    // The podcast started on its own: a client's pause ends here
    [mediaRemote notePlaybackChanged];
}

- (void)podcastDidStop
{
    // Stopping forgets the address first; an episode that ran out keeps it
    if (currentPlayingEpisode && [[RadioManager sharedManager] currentStreamURL] != nil) {
        [podcastMemory episodeEnded];
        [[PodcastManager sharedManager] markEpisodes:[NSArray arrayWithObject:currentPlayingEpisode] played:YES];
        [episodeTableView reloadData];
        // Up Next goes on, as in SoundLibrary
        PodcastQueueItem *next = [[self podcastQueue] popNext];
        if (next) {
            [[self podcastQueue] save];
            [self playEpisode:[next episode] ofShow:[self showOfQueueItem:next] atRow:-1];
            return;
        }
    }
    NSString *title = [currentPlayingEpisode title];
    [self setRadioStatus:title ? [NSString stringWithFormat:NSLocalizedString(@"%@ - Stopped", @""), title] : NSLocalizedString(@"Stopped", @"")];
    [self render];
}

- (void)podcastTimelineSeek:(id)sender
{
    [[RadioManager sharedManager] seekToTime:[podcastTimelineView currentTime]];
    [self renderPosition];
}

- (void)podcastDidFailWithError:(NSString *)errorMessage
{
    [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Cannot play: %@", @""), errorMessage]];
    [self render];
}

#pragma mark - Episode table (NSTableViewDataSource/Delegate)

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    if (tableView != episodeTableView) {
        return [self audiobookNumberOfRowsInTableView:tableView];
    }
    return (NSInteger)[[self podcastListEpisodes] count];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (tableView != episodeTableView) {
        return [self audiobookTableView:tableView objectValueForTableColumn:column row:row];
    }
    NSArray *episodes = [self podcastListEpisodes];
    if (row < 0 || (NSUInteger)row >= [episodes count]) {
        return nil;
    }
    PodcastEpisode *episode = [episodes objectAtIndex:row];
    NSString *identifier = [column identifier];
    if ([identifier isEqualToString:@"played"]) {
        if (currentPlayingEpisode && [[episode identifier] isEqual:[currentPlayingEpisode identifier]]) {
            return @"\u25B6";
        }
        return [[PodcastManager sharedManager] isEpisodePlayed:episode] ? @"" : @"\u2022";
    }
    if ([identifier isEqualToString:@"title"]) {
        return [episode title] ?: @"";
    }
    if ([identifier isEqualToString:@"date"]) {
        return [episode pubDateString] ?: @"";
    }
    if ([identifier isEqualToString:@"duration"]) {
        return [episode formattedDuration];
    }
    return nil;
}

// The cell's own opaque background would otherwise paint over the table's
// alternating row colors.
- (void)tableView:(NSTableView *)tableView willDisplayCell:(id)cell
   forTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
    if (tableView != episodeTableView) {
        [self audiobookTableView:tableView willDisplayCell:cell forTableColumn:tableColumn row:row];
        return;
    }
    if ([cell respondsToSelector:@selector(setDrawsBackground:)]) {
        [cell setDrawsBackground:NO];
    }
    if ([cell respondsToSelector:@selector(setTextColor:)]) {
        [cell setTextColor:[tableView isRowSelected:row]
            ? [NSColor selectedTextColor] : [NSColor controlTextColor]];
    }
}

#pragma mark - Show notes

// AppKit posts NSTableViewSelectionDidChangeNotification, which a delegate
// implementing this method receives automatically - no explicit observer
// registration needed.
- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    if ([notification object] != episodeTableView) {
        return;
    }
    [self updateShowNotesForSelection];
}

- (void)updateShowNotesForSelection
{
    NSInteger row = [episodeTableView selectedRow];
    NSArray *episodes = [self podcastListEpisodes];
    NSString *html = nil;
    if (row >= 0 && (NSUInteger)row < [episodes count]) {
        PodcastEpisode *episode = [episodes objectAtIndex:row];
        html = [[episode notesHTML] length] > 0 ? [episode notesHTML] : [episode summary];
    }
    // Read the same way as everywhere else on the desktop, links kept
    NSDictionary *look = [NSDictionary dictionaryWithObjectsAndKeys:
        METRICS_FONT_SYSTEM_REGULAR_11, NSFontAttributeName,
        [NSColor textColor], NSForegroundColorAttributeName, nil];
    [[showNotesTextView textStorage] setAttributedString:PodcastNotesAttributedString(html, look)];
}

#pragma mark - What SoundLibrary does too

- (void)sharedPodcastFilesDidChange:(NSNotification *)note
{
    [episodeTableView reloadData];
}

- (BOOL)podcastShowsEpisodeList
{
    return showingUpNext || [[PodcastManager sharedManager] currentShow] != nil;
}

- (PodcastQueue *)podcastQueue
{
    if (podcastQueue == nil) {
        podcastQueue = [[PodcastQueue alloc] initWithFile:PodcastStorageFile(@"Up Next.plist")];
    }
    return podcastQueue;
}

/// The episodes the list shows: Up Next, or the show's
- (NSArray *)podcastListEpisodes
{
    if (showingUpNext) {
        return [[[self podcastQueue] items] valueForKey:@"episode"];
    }
    return [[PodcastManager sharedManager] episodes];
}

/// The show a queued episode belongs to: the subscription, else one made
/// from what Up Next kept
- (Podcast *)showOfQueueItem:(PodcastQueueItem *)item
{
    for (Podcast *p in [[PodcastManager sharedManager] subscriptions]) {
        if ([[p feedURL] isEqual:[item feedURL]]) {
            return p;
        }
    }
    NSMutableDictionary *plist = [NSMutableDictionary dictionary];
    [plist setValue:[item feedURL] forKey:@"feedURL"];
    [plist setValue:[item showName] forKey:@"name"];
    return [Podcast podcastWithPropertyList:plist];
}

- (Podcast *)showOfListRow:(NSInteger)row
{
    if (showingUpNext) {
        NSArray *items = [[self podcastQueue] items];
        return row >= 0 && (NSUInteger)row < [items count] ? [self showOfQueueItem:[items objectAtIndex:row]] : nil;
    }
    return [[PodcastManager sharedManager] currentShow];
}

- (NSArray *)chosenPodcastEpisodes
{
    NSArray *episodes = [self podcastListEpisodes];
    NSMutableArray *chosen = [NSMutableArray array];
    NSIndexSet *rows = [episodeTableView selectedRowIndexes];
    for (NSUInteger i = [rows firstIndex]; i != NSNotFound; i = [rows indexGreaterThanIndex:i]) {
        if (i < [episodes count]) {
            [chosen addObject:[episodes objectAtIndex:i]];
        }
    }
    return chosen;
}

- (void)notePodcastProgress
{
    RadioManager *radio = [RadioManager sharedManager];
    if (currentPlayingEpisode == nil || podcastMemory == nil) {
        return;
    }
    NSTimeInterval duration = [radio duration] > 0 ? [radio duration] : [currentPlayingEpisode durationSeconds];
    BOOL heard = [podcastMemory noteState:[radio state] position:[radio currentTime]
                                 duration:duration atDate:[NSDate date]];
    PodcastManager *podcasts = [PodcastManager sharedManager];
    if (heard && ![podcasts isEpisodePlayed:currentPlayingEpisode]) {
        [podcasts markEpisodes:[NSArray arrayWithObject:currentPlayingEpisode] played:YES];
        [episodeTableView reloadData];
    }
}

- (IBAction)subscribeToPodcastFeed:(id)sender
{
    NSString *typed = [self runTextDialogTitled:NSLocalizedString(@"Subscribe to Podcast", @"")
                                         prompt:NSLocalizedString(@"Address of the podcast's feed:", @"")
                                    placeholder:@"https://example.com/feed.xml"
                                        okTitle:NSLocalizedString(@"Subscribe", @"")];
    if ([typed length] == 0) {
        return;
    }
    [self requestMode:PlayerModeRequestShow];
    [self setRadioStatus:NSLocalizedString(@"Checking the feed...", @"")];
    [[PodcastManager sharedManager] subscribeToFeedAddress:typed
                                                completion:^(Podcast *show, NSArray *episodes, NSString *error) {
        if (show == nil) {
            [self setRadioStatus:@""];
            NSRunAlertPanel(NSLocalizedString(@"The podcast could not be subscribed to", @""), @"%@",
                            NSLocalizedString(@"OK", @""), nil, nil, error);
            return;
        }
        self->showingUpNext = NO;
        [[PodcastManager sharedManager] selectShow:show];
    }];
}

- (IBAction)unsubscribeFromPodcast:(id)sender
{
    Podcast *show = [[PodcastManager sharedManager] currentShow];
    if (show) {
        [[PodcastManager sharedManager] unsubscribeFromPodcast:show];
        [self updatePodcastSubscribeButton];
    }
}

- (IBAction)refreshAllPodcasts:(id)sender
{
    PodcastManager *podcasts = [PodcastManager sharedManager];
    [podcasts forgetReadEpisodes];
    Podcast *show = [podcasts currentShow];
    if (show) {
        [podcasts selectShow:show];
    }
}

- (IBAction)importPodcasts:(id)sender
{
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setCanChooseFiles:YES];
    [open setCanChooseDirectories:NO];
    [open setAllowsMultipleSelection:NO];
    [open setTitle:NSLocalizedString(@"Import Podcasts", @"")];
    if ([open runModalForDirectory:nil file:nil types:[NSArray arrayWithObjects:@"opml", @"xml", nil]] != NSOKButton) {
        return;
    }
    NSString *path = [[open filenames] firstObject];
    NSString *said = [[PodcastManager sharedManager] importPodcastsFromData:[NSData dataWithContentsOfFile:path]
                                                                      added:NULL];
    if (said == nil) {
        NSRunAlertPanel(NSLocalizedString(@"The podcasts could not be imported", @""),
                        NSLocalizedString(@"%@ is not an OPML file.", @""), NSLocalizedString(@"OK", @""), nil, nil,
                        [path lastPathComponent]);
        return;
    }
    [self setRadioStatus:said];
}

- (IBAction)exportPodcasts:(id)sender
{
    NSSavePanel *save = [NSSavePanel savePanel];
    [save setTitle:NSLocalizedString(@"Export Podcasts", @"")];
    [save setRequiredFileType:@"opml"];
    if ([save runModalForDirectory:nil file:NSLocalizedString(@"Podcasts", @"")] != NSOKButton) {
        return;
    }
    NSData *data = [PodcastOPML dataWithPodcasts:[[PodcastManager sharedManager] subscriptions]
                                           title:NSLocalizedString(@"Podcasts", @"")];
    if (![data writeToFile:[save filename] atomically:YES]) {
        NSRunAlertPanel(NSLocalizedString(@"The podcasts could not be exported", @""),
                        NSLocalizedString(@"%@ cannot be written.", @""), NSLocalizedString(@"OK", @""), nil, nil,
                        [save filename]);
    }
}

- (IBAction)showUpNext:(id)sender
{
    [self requestMode:PlayerModeRequestShow];
    showingUpNext = YES;
    [episodeTableView reloadData];
    [self updateShowNotesForSelection];
    [self render];
}

- (void)queueChosenEpisodesNext:(BOOL)next
{
    NSArray *chosen = [self chosenPodcastEpisodes];
    NSEnumerator *e = next ? [chosen reverseObjectEnumerator] : [chosen objectEnumerator];
    PodcastQueue *queue = [self podcastQueue];
    Podcast *show = [self showOfListRow:[episodeTableView selectedRow]];
    for (PodcastEpisode *episode in e) {
        [queue addEpisode:episode feedURL:[show feedURL] ?: [episode feedURL] showName:[show name] next:next];
    }
    [queue save];
    if (showingUpNext) {
        [episodeTableView reloadData];
    }
}

- (IBAction)playEpisodeNext:(id)sender
{
    [self queueChosenEpisodesNext:YES];
}

- (IBAction)playEpisodeLater:(id)sender
{
    [self queueChosenEpisodesNext:NO];
}

- (void)markChosenEpisodesPlayed:(BOOL)played
{
    [[PodcastManager sharedManager] markEpisodes:[self chosenPodcastEpisodes] played:played];
    [episodeTableView reloadData];
}

- (IBAction)markEpisodePlayed:(id)sender
{
    [self markChosenEpisodesPlayed:YES];
}

- (IBAction)markEpisodeUnplayed:(id)sender
{
    [self markChosenEpisodesPlayed:NO];
}

- (void)skipPodcastBy:(NSTimeInterval)delta
{
    RadioManager *radio = [RadioManager sharedManager];
    [radio seekToTime:PodcastSkipTarget([radio currentTime], delta, [radio duration])];
    [self renderPosition];
}

- (IBAction)skipBack:(id)sender
{
    [self skipPodcastBy:-PodcastSkipBackSeconds];
}

- (IBAction)skipForward:(id)sender
{
    [self skipPodcastBy:PodcastSkipForwardSeconds];
}

- (BOOL)isPodcastMenuItem:(NSMenuItem *)item
{
    SEL a = [item action];
    return a == @selector(subscribeToPodcastFeed:) || a == @selector(unsubscribeFromPodcast:)
        || a == @selector(refreshAllPodcasts:) || a == @selector(importPodcasts:)
        || a == @selector(exportPodcasts:) || a == @selector(showUpNext:)
        || a == @selector(playEpisodeNext:) || a == @selector(playEpisodeLater:)
        || a == @selector(markEpisodePlayed:) || a == @selector(markEpisodeUnplayed:)
        || a == @selector(skipBack:) || a == @selector(skipForward:);
}

- (BOOL)validatePodcastActionItem:(NSMenuItem *)item
{
    SEL a = [item action];
    PodcastManager *podcasts = [PodcastManager sharedManager];
    if (a == @selector(unsubscribeFromPodcast:)) {
        Podcast *show = [podcasts currentShow];
        return playerMode == PlayerModePodcast && !showingUpNext && show && [podcasts isSubscribed:show];
    }
    if (a == @selector(refreshAllPodcasts:)) {
        return playerMode == PlayerModePodcast;
    }
    if (a == @selector(exportPodcasts:)) {
        return [[podcasts subscriptions] count] > 0;
    }
    if (a == @selector(showUpNext:)) {
        [item setState:playerMode == PlayerModePodcast && showingUpNext ? NSOnState : NSOffState];
        return YES;
    }
    if (a == @selector(playEpisodeNext:) || a == @selector(playEpisodeLater:)
        || a == @selector(markEpisodePlayed:) || a == @selector(markEpisodeUnplayed:)) {
        return playerMode == PlayerModePodcast && [self podcastShowsEpisodeList]
            && [[episodeTableView selectedRowIndexes] count] > 0;
    }
    if (a == @selector(skipBack:) || a == @selector(skipForward:)) {
        RadioManager *radio = [RadioManager sharedManager];
        return playerMode == PlayerModePodcast && currentPlayingEpisode != nil && [radio duration] > 0
            && ([radio state] == PlayerPlaybackPlaying || [radio state] == PlayerPlaybackPaused);
    }
    return YES;
}

@end
