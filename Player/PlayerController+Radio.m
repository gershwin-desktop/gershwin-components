/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerController.h"
#import "PlayerController+Private.h"
#import "PlayerMenu.h"
#import "RadioStation.h"
#import "AppearanceMetrics.h"

@implementation PlayerController (Radio)

- (void)createRadioViews
{
    NSSearchField *field = [[[NSSearchField alloc] initWithFrame:NSZeroRect] autorelease];
    [[field cell] setPlaceholderString:NSLocalizedString(@"Search Radio Stations", nil)];
    [field setTarget:self];
    [field setAction:@selector(radioSearch:)];
    [field setHidden:YES];
    // Lives in the radio screen's toolbar (PlayerToolbars), not the content
    searchField = field;

    statusLabel = [self labelWithFont:METRICS_FONT_SYSTEM_BOLD_13];
    [statusLabel setAlignment:NSCenterTextAlignment];
    [statusLabel setHidden:YES];

    radioTextLabel = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [radioTextLabel setAlignment:NSCenterTextAlignment];
    [radioTextLabel setHidden:YES];
}

#pragma mark - Mode switching

- (IBAction)toggleRadioMode:(id)sender
{
    [self requestMode:PlayerModeRequestToggleRadio];
}

// Entering the radio, from -switchToMode:resuming: only
- (void)setUpRadioModeResuming:(BOOL)resume
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    RadioManager *radio = [RadioManager sharedManager];
    [radio setDelegate:self];
    [radio setVolume:[self volume]];
    [radio setMuted:[session muted]];

    // Back where it was left (the same search, the same station) only when
    // resuming at launch; switching modes within a running session starts
    // the search box clean, same as Podcasts
    NSString *query = resume ? ([defaults stringForKey:PlayerDefaultsRadioSearch] ?: @"") : @"";
    [searchField setStringValue:query];
    [restoredRadioStation release];
    restoredRadioStation = [[RadioStation stationWithPropertyList:
        [defaults dictionaryForKey:PlayerDefaultsRadioStation]] retain];
    resumeRadioPlayback = resume && restoredRadioStation != nil
        && [defaults boolForKey:PlayerDefaultsRadioPlaying];

    [self setRadioStatus:NSLocalizedString(@"Loading stations...", nil)];
    [radioTextLabel setStringValue:@""];
    [flowView reloadData];
    if (!resume) {
        // Manual switch: the search box just went blank, so show local
        // stations fresh rather than whatever an earlier search left loaded
        [radio loadLocalStations];
    } else if ([[radio stations] count] == 0) {
        if ([query length] > 0) {
            [radio searchStations:query];
        } else {
            [radio loadLocalStations];
        }
    } else {
        [self radioManagerDidUpdateStations:radio];
    }
}

// Leaving the radio, from -switchToMode:resuming: only
- (void)tearDownRadioMode
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(playPendingStation)
                                               object:nil];
    [pendingRadioStation release];
    pendingRadioStation = nil;
    [[RadioManager sharedManager] stop];
    [self rememberRadioPlaying:NO];
}

#pragma mark - Layout

// Search in the toolbar, stations in the middle, then what plays, the
// transport and the volume at the bottom.
- (void)layoutRadioMode
{
    NSRect bounds = [contentView bounds];
    CGFloat W = NSWidth(bounds);
    CGFloat H = NSHeight(bounds);
    CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat right = W - METRICS_CONTENT_SIDE_MARGIN;


    // As in the local mode: transport at the bottom in the middle, volume
    // above it
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    [self layoutTransportCenteredAt:NSMidX(bounds) y:y];
    y += 24 + METRICS_SPACE_12;

    [self layoutVolumeCenteredAt:NSMidX(bounds) y:y];
    y += METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;

    [radioTextLabel setFrame:NSMakeRect(left, y, right - left, 15)];
    y += 15 + 4;
    [statusLabel setFrame:NSMakeRect(left, y, right - left, 17)];
    [self placeRadioSpinner];
    y += 17 + METRICS_SPACE_12;

    // The search field is in the toolbar above, so the stations reach the
    // top of the content
    [self setPictureFrame:NSMakeRect(0, y, W, H - y)];
}

#pragma mark - Controls

// A station is being tuned in from the moment it is chosen until it plays
// or fails, including the short wait while the choice may still change.
- (BOOL)radioTuning
{
    return pendingRadioStation != nil || [[RadioManager sharedManager] isConnecting];
}

- (void)setRadioStatus:(NSString *)status
{
    [statusLabel setStringValue:status];
    [self placeRadioSpinner];
}

// The spinner sits just before the centered status text
- (void)placeRadioSpinner
{
    NSRect frame = [statusLabel frame];
    CGFloat textWidth = MIN(NSWidth(frame), [[statusLabel cell] cellSize].width);
    CGFloat x = floor(NSMidX(frame) - textWidth / 2.0) - METRICS_SPACE_8 - 16;
    [progressIndicator setFrameOrigin:NSMakePoint(MAX(NSMinX(frame), x),
                                                  floor(NSMidY(frame) - 8))];
}

- (void)radioPlayPause
{
    RadioManager *radio = [RadioManager sharedManager];
    if ([radio state] == PlayerPlaybackPaused) {
        // Paused only when the audio output went away: try again
        [radio togglePause];
    } else if ([radio isPlaying] || [self radioTuning]) {
        // A live stream cannot resume where it paused; pausing stops it
        [self radioStop];
    } else {
        [self radioSelectStationAtIndex:[flowView selectedIndex]];
    }
}

- (void)radioStop
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(playPendingStation)
                                               object:nil];
    [pendingRadioStation release];
    pendingRadioStation = nil;
    [[RadioManager sharedManager] stop];
    // Stopped by the user; quitting stops the sound too, but the radio is
    // to play again at the next start then
    [self rememberRadioPlaying:NO];
    [self render];
}

- (void)rememberRadioPlaying:(BOOL)playing
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:playing forKey:PlayerDefaultsRadioPlaying];
    [defaults synchronize];
}

- (void)radioStepBy:(NSInteger)delta
{
    NSUInteger count = [[[RadioManager sharedManager] stations] count];
    if (count < 2) {
        return;
    }
    NSUInteger index = [flowView selectedIndex];
    if (index >= count) {
        index = 0;
    }
    index = (index + count + delta) % count;
    suppressFlowSelection = YES;
    [flowView setSelectedIndex:index];
    suppressFlowSelection = NO;
    [self radioSelectStationAtIndex:index];
}

- (void)radioNextStation
{
    [self radioStepBy:1];
}

- (void)radioPreviousStation
{
    [self radioStepBy:-1];
}

// Stations are tuned in only once the selection rests, so stepping through
// them does not open a connection for each.
// Only a handful of a long station list is ever looked at, so the icons
// are fetched around the station being browsed instead of for the list.
- (void)prepareRadioIconsAround:(NSUInteger)index
{
    RadioManager *radio = [RadioManager sharedManager];
    NSUInteger count = [[radio stations] count];
    if (count == 0) {
        return;
    }
    NSUInteger first = index > 12 ? index - 12 : 0;
    NSUInteger last = MIN(count, index + 13);
    for (NSUInteger i = first; i < last; i++) {
        [radio prefetchIconForStationAtIndex:i];
    }
    [flowView updateTexturesForIndices:
        [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(first, last - first)]];
}

- (void)radioSelectStationAtIndex:(NSUInteger)index
{
    NSArray *stations = [[RadioManager sharedManager] stations];
    if (index >= [stations count]) {
        return;
    }
    [self prepareRadioIconsAround:index];
    RadioStation *station = [stations objectAtIndex:index];
    RadioManager *radio = [RadioManager sharedManager];
    if ([radio isPlaying] && [[radio currentStationName] isEqualToString:[station name]]) {
        // Back to the station that plays: forget a choice not tuned in yet
        [NSObject cancelPreviousPerformRequestsWithTarget:self
                                                 selector:@selector(playPendingStation)
                                                   object:nil];
        [pendingRadioStation release];
        pendingRadioStation = nil;
        [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Playing: %@", nil), [station name]]];
        [self render];
        return;
    }
    [pendingRadioStation release];
    pendingRadioStation = [station retain];
    [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Tuning in %@...", nil), [station name]]];
    [radioTextLabel setStringValue:@""];
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(playPendingStation)
                                               object:nil];
    [self performSelector:@selector(playPendingStation) withObject:nil afterDelay:0.3];
    [self render];
}

- (void)playPendingStation
{
    RadioStation *station = [pendingRadioStation autorelease];
    pendingRadioStation = nil;
    if (station && playerMode == PlayerModeRadio) {
        [[RadioManager sharedManager] playStation:station];
    }
    [self render];
}

- (void)radioSearch:(id)sender
{
    NSString *query = [[sender stringValue] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceCharacterSet]];
    [self setRadioStatus:NSLocalizedString(@"Searching...", nil)];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:query forKey:PlayerDefaultsRadioSearch];
    [defaults synchronize];
    if ([query length] == 0) {
        [[RadioManager sharedManager] loadLocalStations];
    } else {
        [[RadioManager sharedManager] searchStations:query];
    }
}

#pragma mark - Radio menu

- (void)rebuildRadioStationMenu
{
    NSMenu *menu = [[[NSApp mainMenu] itemWithTitle:NSLocalizedString(@"Radio", nil)] submenu];
    NSInteger separator = [menu indexOfItemWithTag:PlayerMenuStationListTag];
    if (separator < 0) {
        return;
    }
    while ([menu numberOfItems] > separator + 1) {
        [menu removeItemAtIndex:[menu numberOfItems] - 1];
    }
    for (RadioStation *station in [[RadioManager sharedManager] stations]) {
        NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:[station name] ?: NSLocalizedString(@"Unknown Station", nil)
                                           action:@selector(radioStationChosen:)
                                    keyEquivalent:@""];
        [item setTarget:self];
        [item setRepresentedObject:station];
    }
}

- (void)radioStationChosen:(id)sender
{
    [self requestMode:PlayerModeRequestStation];
    NSUInteger index = [[[RadioManager sharedManager] stations]
        indexOfObject:[sender representedObject]];
    if (index == NSNotFound) {
        return;
    }
    suppressFlowSelection = YES;
    [flowView setSelectedIndex:index];
    suppressFlowSelection = NO;
    [self radioSelectStationAtIndex:index];
}

- (BOOL)validateRadioMenuItem:(NSMenuItem *)item
{
    if ([item action] == @selector(toggleRadioMode:)) {
        [item setState:(playerMode == PlayerModeRadio) ? NSOnState : NSOffState];
        return YES;
    }
    RadioStation *station = [item representedObject];
    if ([station isKindOfClass:[RadioStation class]]) {
        RadioManager *radio = [RadioManager sharedManager];
        BOOL on = playerMode == PlayerModeRadio && [radio isPlaying]
            && [[station name] isEqualToString:[radio currentStationName]];
        [item setState:on ? NSOnState : NSOffState];
    }
    return YES;
}

#pragma mark - RadioManagerDelegate

- (void)radioManagerDidUpdateStations:(RadioManager *)manager
{
    if (playerMode != PlayerModeRadio) {
        return;
    }
    NSArray *stations = [manager stations];
    NSUInteger count = [stations count];
    NSUInteger selected = 0;
    RadioStation *restored = nil;
    for (NSUInteger i = 0; i < count && restoredRadioStation; i++) {
        if ([[stations objectAtIndex:i] isSameStationAs:restoredRadioStation]) {
            selected = i;
            restored = [stations objectAtIndex:i];
            break;
        }
    }
    [flowView reloadData];
    if (count > 0) {
        [self prepareRadioIconsAround:selected];
        suppressFlowSelection = YES;
        [flowView setSelectedIndex:selected];
        suppressFlowSelection = NO;
    }
    // It plays again even when the search no longer finds it
    if (resumeRadioPlayback && ![manager isPlaying] && ![self radioTuning]) {
        [manager playStation:restored ?: restoredRadioStation];
    }
    resumeRadioPlayback = NO;
    [restoredRadioStation release];
    restoredRadioStation = nil;
    if (![manager isPlaying]) {
        [self setRadioStatus:count > 0
            ? [NSString stringWithFormat:NSLocalizedString(@"%lu stations", nil), (unsigned long)count]
            : NSLocalizedString(@"No stations found", nil)];
    }
    [self rebuildRadioStationMenu];
    [self render];
}

- (void)radioManagerDidStartPlaying:(RadioManager *)manager station:(RadioStation *)station
{
    if (playerMode == PlayerModePodcast) {
        [self podcastDidStartPlayingEpisode];
        return;
    }
    if (station) {
        [[NSUserDefaults standardUserDefaults] setObject:[station propertyList]
                                                  forKey:PlayerDefaultsRadioStation];
    }
    [self rememberRadioPlaying:YES];
    [radioTextLabel setStringValue:@""];
    [self setRadioStatus:station ? [station name] : NSLocalizedString(@"Playing", nil)];
    NSUInteger index = [[manager stations] indexOfObject:station];
    if (index != NSNotFound && index != [flowView selectedIndex]) {
        suppressFlowSelection = YES;
        [flowView setSelectedIndex:index];
        suppressFlowSelection = NO;
    }
    [self render];
    // The radio started on its own: a client's pause ends here
    [mediaRemote notePlaybackChanged];
}

- (void)radioManagerDidStop:(RadioManager *)manager
{
    if (playerMode == PlayerModePodcast) {
        [self podcastDidStop];
        return;
    }
    [radioTextLabel setStringValue:@""];
    NSString *name = [manager currentStationName];
    [self setRadioStatus:name ? [NSString stringWithFormat:NSLocalizedString(@"%@ - Stopped", nil), name]
                                     : NSLocalizedString(@"Stopped", nil)];
    [self render];
}

- (void)radioManager:(RadioManager *)manager didFailWithError:(NSString *)errorMessage
{
    if (playerMode == PlayerModePodcast) {
        [self podcastDidFailWithError:errorMessage];
        return;
    }
    [self setRadioStatus:[NSString stringWithFormat:NSLocalizedString(@"Cannot play: %@", nil), errorMessage]];
    [self render];
}

- (void)radioManagerDidUpdateStatus:(RadioManager *)manager status:(NSString *)status
{
    if ([status length] > 0) {
        [self setRadioStatus:status];
    }
    [self render];
}

- (void)radioManager:(RadioManager *)manager didUpdateRadioText:(NSString *)radioText
{
    [radioTextLabel setStringValue:radioText ?: @""];
}

- (void)radioManager:(RadioManager *)manager didUpdateMetadata:(NSDictionary *)metadata
{
    NSString *title = [metadata objectForKey:@"StreamTitle"];
    if ([title length] > 0) {
        [radioTextLabel setStringValue:title];
    }
}

- (void)radioManagerDidChangeState:(RadioManager *)manager
{
    if (playerMode == PlayerModePodcast) {
        [self runPositionTimer:[manager state] == PlayerPlaybackPlaying];
    }
    [self render];
}

- (void)radioManager:(RadioManager *)manager didLoadIconAtIndex:(NSUInteger)index
{
    if (playerMode == PlayerModeRadio) {
        [flowView updateTexturesForIndices:[NSIndexSet indexSetWithIndex:index]];
    }
}

@end
