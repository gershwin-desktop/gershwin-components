/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLAppDelegate.h"
#import "PlayerAsync.h"
#import "SLLibraryStore.h"
#import "SLLibrary.h"
#import "SLLibraryFormat.h"
#import "SLTrack.h"
#import "SLFileIdentity.h"
#import "SLPlaybackController.h"
#import "SLImporter.h"
#import "SLMainWindowController.h"
#import "SLEqualizerWindow.h"
#import "SLLoudnessAnalyzer.h"
#import "SLPreferencesWindow.h"
#import "SLComingUpWindow.h"
#import "SLOrganizer.h"
#import "SLPrompt.h"
#import "SLTagSync.h"
#import "SLTagWriter.h"
#import "SLTagMapping.h"
#import "SLConverter.h"
#import "PlayerMediaRemote.h"

@interface SLAppDelegate () <SLPlaybackControllerDelegate, SLImporterDelegate, PlayerMediaRemoteTarget>
@end

@implementation SLAppDelegate {
    SLLibraryStore *_store;
    SLPlaybackController *_playback;
    SLImporter *_importer;
    SLMainWindowController *_mainWindow;
    SLEqualizerWindow *_equalizer;
    SLLoudnessAnalyzer *_loudness;
    SLPreferencesWindow *_preferences;
    SLComingUpWindow *_comingUp;
    PlayerMediaRemote *_mediaRemote;
    NSConnection *_mediaRemoteConnection;
    NSArray *_pendingFiles;
    NSMenu *_chaptersMenu;
    BOOL _launched;
    BOOL _checkingFiles;
    // Old paths of missing songs already searched for, so becoming active
    // again does not search the same folders each time
    NSMutableSet *_searchedMissing;
    BOOL _organizing;
    BOOL _writingTags;
    BOOL _converting;
    // Quitting waits for the sound to fade out
    NSTimer *_quitFade;
    NSDate *_quitFadeStart;
    BOOL _quittingAfterFade;
}

#pragma mark - Menus

static NSMenuItem *addItem(NSMenu *menu, NSString *title, SEL action, NSString *key)
{
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:key ?: @""];
    return item;
}

static NSMenu *addSubmenu(NSMenu *main, NSString *title)
{
    NSMenuItem *item = (NSMenuItem *)[main addItemWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    [main setSubmenu:menu forItem:item];
    return menu;
}

- (void)buildMenus
{
    NSMenu *main = [[NSMenu alloc] initWithTitle:@"SoundLibrary"];
    NSString *left = [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey];
    NSString *right = [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
    NSString *up = [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey];
    NSString *down = [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey];
    NSMenuItem *item;

    NSMenu *app = addSubmenu(main, @"SoundLibrary");
    addItem(app, NSLocalizedString(@"About SoundLibrary", nil), @selector(orderFrontStandardAboutPanel:), nil);
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, NSLocalizedString(@"Preferences...", nil), @selector(showPreferences:), @",");
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, NSLocalizedString(@"Hide SoundLibrary", nil), @selector(hide:), @"h");
    addItem(app, NSLocalizedString(@"Quit SoundLibrary", nil), @selector(terminate:), @"q");

    NSMenu *file = addSubmenu(main, NSLocalizedString(@"File", nil));
    addItem(file, NSLocalizedString(@"New Playlist", nil), @selector(newPlaylist:), @"n");
    item = addItem(file, NSLocalizedString(@"New Playlist from Selection", nil), @selector(newPlaylistFromSelection:), @"n");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
    item = addItem(file, NSLocalizedString(@"New Smart Playlist...", nil), @selector(newSmartPlaylist:), @"n");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    addItem(file, NSLocalizedString(@"New Folder", nil), @selector(newPlaylistFolder:), nil);
    addItem(file, NSLocalizedString(@"Edit Smart Playlist...", nil), @selector(editSmartPlaylist:), nil);
    addItem(file, NSLocalizedString(@"Rename Playlist", nil), @selector(renamePlaylist:), nil);
    addItem(file, NSLocalizedString(@"Delete Playlist", nil), @selector(deletePlaylist:), nil);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Add to Library...", nil), @selector(addToLibrary:), @"o");
    addItem(file, NSLocalizedString(@"Import Library...", nil), @selector(importLibrary:), nil);
    addItem(file, NSLocalizedString(@"Export Library...", nil), @selector(exportLibrary:), nil);
    addItem(file, NSLocalizedString(@"Export Playlist...", nil), @selector(exportPlaylist:), nil);
    addItem(file, NSLocalizedString(@"Organize Library...", nil), @selector(organizeLibrary:), nil);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Get Info", nil), @selector(getInfo:), @"i");
    addItem(file, NSLocalizedString(@"Subscribe to Podcast...", nil), @selector(subscribeToPodcastFeed:), nil);
    addItem(file, NSLocalizedString(@"Import Podcasts...", nil), @selector(importPodcasts:), nil);
    addItem(file, NSLocalizedString(@"Export Podcasts...", nil), @selector(exportPodcasts:), nil);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Print...", nil), @selector(printSongList:), @"p");
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Close Window", nil), @selector(performClose:), @"w");

    NSMenu *edit = addSubmenu(main, NSLocalizedString(@"Edit", nil));
    addItem(edit, NSLocalizedString(@"Undo", nil), @selector(undo:), @"z");
    item = addItem(edit, NSLocalizedString(@"Redo", nil), @selector(redo:), @"z");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
    [edit addItem:[NSMenuItem separatorItem]];
    addItem(edit, NSLocalizedString(@"Cut", nil), @selector(cut:), @"x");
    addItem(edit, NSLocalizedString(@"Copy", nil), @selector(copy:), @"c");
    addItem(edit, NSLocalizedString(@"Paste", nil), @selector(paste:), @"v");
    item = addItem(edit, NSLocalizedString(@"Delete", nil), @selector(delete:), [NSString stringWithFormat:@"%C", (unichar)NSBackspaceCharacter]);
    [item setKeyEquivalentModifierMask:0];
    addItem(edit, NSLocalizedString(@"Select All", nil), @selector(selectAll:), @"a");
    [edit addItem:[NSMenuItem separatorItem]];
    addItem(edit, NSLocalizedString(@"Find", nil), @selector(focusSearch:), @"f");
    NSMenu *scopes = addSubmenu(edit, NSLocalizedString(@"Search In", nil));
    NSArray *scopeTitles = @[NSLocalizedString(@"All", nil), NSLocalizedString(@"Artists", nil), NSLocalizedString(@"Albums", nil), NSLocalizedString(@"Composers", nil), NSLocalizedString(@"Songs", nil)];
    for (NSUInteger i = 0; i < [scopeTitles count]; i++) {
        item = addItem(scopes, scopeTitles[i], @selector(setSearchScopeFromMenu:), nil);
        [item setTag:(NSInteger)i];
    }

    NSMenu *view = addSubmenu(main, NSLocalizedString(@"View", nil));
    item = addItem(view, NSLocalizedString(@"as List", nil), @selector(showAsList:), @"3");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    item = addItem(view, NSLocalizedString(@"as Album", nil), @selector(showAsAlbums:), @"4");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    item = addItem(view, NSLocalizedString(@"as Grid", nil), @selector(showAsGrid:), @"5");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    item = addItem(view, NSLocalizedString(@"as Album Flow", nil), @selector(showAsFlow:), @"6");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, NSLocalizedString(@"Show Column Browser", nil), @selector(toggleBrowser:), @"b");
    addItem(view, NSLocalizedString(@"Show Composer in Browser", nil), @selector(toggleBrowserComposer:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, NSLocalizedString(@"Show Duplicates", nil), @selector(toggleDuplicates:), nil);
    addItem(view, NSLocalizedString(@"Show Artwork", nil), @selector(toggleArtwork:), @"g");
    [view addItem:[NSMenuItem separatorItem]];
    NSArray *filters = @[NSLocalizedString(@"Show All Episodes", nil), NSLocalizedString(@"Show Unplayed Episodes", nil),
                         NSLocalizedString(@"Show Downloaded Episodes", nil), NSLocalizedString(@"Show Up Next", nil)];
    for (NSUInteger i = 0; i < [filters count]; i++) {
        item = addItem(view, filters[i], @selector(setEpisodeFilterFromMenu:), nil);
        [item setTag:(NSInteger)i];
    }
    [view addItem:[NSMenuItem separatorItem]];
    // Command-F is Find
    item = addItem(view, NSLocalizedString(@"Enter Full Screen", nil), @selector(toggleFullScreen:), @"f");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSControlKeyMask];
    [view addItem:[NSMenuItem separatorItem]];
    // The window names it Hide or Show Toolbar as the toolbar is
    item = addItem(view, NSLocalizedString(@"Hide Toolbar", nil), @selector(toggleToolbarShown:), @"t");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];

    NSMenu *controls = addSubmenu(main, NSLocalizedString(@"Controls", nil));
    addItem(controls, NSLocalizedString(@"Play", nil), @selector(playPause:), nil);
    addItem(controls, NSLocalizedString(@"Stop", nil), @selector(stopPlayback:), @".");
    addItem(controls, NSLocalizedString(@"Next Song", nil), @selector(nextFromMenu:), right);
    addItem(controls, NSLocalizedString(@"Previous Song", nil), @selector(previousFromMenu:), left);
    addItem(controls, NSLocalizedString(@"Go to Current Song", nil), @selector(goToCurrentSong:), @"l");
    [controls addItem:[NSMenuItem separatorItem]];
    item = addItem(controls, NSLocalizedString(@"Skip Back 15 Seconds", nil), @selector(skipBack:), left);
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    item = addItem(controls, NSLocalizedString(@"Skip Forward 30 Seconds", nil), @selector(skipForward:), right);
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    addItem(controls, NSLocalizedString(@"Previous Chapter", nil), @selector(previousChapter:), nil);
    addItem(controls, NSLocalizedString(@"Next Chapter", nil), @selector(nextChapter:), nil);
    NSMenu *chapters = addSubmenu(controls, NSLocalizedString(@"Chapters", nil));
    [chapters setDelegate:(id)self];
    _chaptersMenu = chapters;
    NSMenu *speed = addSubmenu(controls, NSLocalizedString(@"Speed", nil));
    for (NSNumber *tag in [SLMainWindowController episodeSpeedTags]) {
        NSString *title = [NSString stringWithFormat:NSLocalizedString(@"%@x", nil),
                           [NSString stringWithFormat:@"%g", [tag doubleValue] / 100.0]];
        item = addItem(speed, title, @selector(setEpisodeSpeedFromMenu:), nil);
        [item setTag:[tag integerValue]];
    }
    [controls addItem:[NSMenuItem separatorItem]];
    addItem(controls, NSLocalizedString(@"Play Next", nil), @selector(playNext:), nil);
    addItem(controls, NSLocalizedString(@"Add to Coming Up", nil), @selector(addToComingUp:), nil);
    [controls addItem:[NSMenuItem separatorItem]];
    addItem(controls, NSLocalizedString(@"Increase Volume", nil), @selector(increaseVolume:), up);
    addItem(controls, NSLocalizedString(@"Decrease Volume", nil), @selector(decreaseVolume:), down);
    [controls addItem:[NSMenuItem separatorItem]];
    addItem(controls, NSLocalizedString(@"Shuffle", nil), @selector(toggleShuffle:), nil);
    NSMenu *repeat = addSubmenu(controls, NSLocalizedString(@"Repeat", nil));
    addItem(repeat, NSLocalizedString(@"Off", nil), @selector(setRepeatOff:), nil);
    addItem(repeat, NSLocalizedString(@"All", nil), @selector(setRepeatAll:), nil);
    addItem(repeat, NSLocalizedString(@"One", nil), @selector(setRepeatOne:), nil);
    addItem(controls, NSLocalizedString(@"Level Loudness", nil), @selector(toggleLeveling:), nil);
    NSMenu *rating = addSubmenu(controls, NSLocalizedString(@"Rating", nil));
    NSArray *ratings = @[NSLocalizedString(@"None", nil), NSLocalizedString(@"1 Star", nil), NSLocalizedString(@"2 Stars", nil), NSLocalizedString(@"3 Stars", nil), NSLocalizedString(@"4 Stars", nil), NSLocalizedString(@"5 Stars", nil)];
    for (NSUInteger i = 0; i < [ratings count]; i++) {
        item = addItem(rating, ratings[i], @selector(setRatingFromMenu:), nil);
        [item setTag:(NSInteger)i];
    }

    NSMenu *advanced = addSubmenu(main, NSLocalizedString(@"Advanced", nil));
    addItem(advanced, NSLocalizedString(@"Convert Selection", nil), @selector(convertSelection:), nil);
    [advanced addItem:[NSMenuItem separatorItem]];
    addItem(advanced, NSLocalizedString(@"Refresh Podcast", nil), @selector(refreshPodcast:), nil);
    addItem(advanced, NSLocalizedString(@"Refresh All Podcasts", nil), @selector(refreshAllPodcasts:), nil);
    addItem(advanced, NSLocalizedString(@"Podcast Settings...", nil), @selector(podcastSettings:), nil);

    NSMenu *window = addSubmenu(main, NSLocalizedString(@"Window", nil));
    addItem(window, NSLocalizedString(@"Minimize", nil), @selector(performMiniaturize:), @"m");
    addItem(window, @"SoundLibrary", @selector(showMainWindow:), @"1");
    item = addItem(window, NSLocalizedString(@"Mini Player", nil), @selector(toggleMiniPlayer:), @"m");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
    addItem(window, NSLocalizedString(@"Now Playing", nil), @selector(showNowPlaying:), nil);
    addItem(window, NSLocalizedString(@"Coming Up", nil), @selector(showComingUp:), nil);
    item = addItem(window, NSLocalizedString(@"Equalizer", nil), @selector(showEqualizer:), @"e");
    [item setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
    [NSApp setWindowsMenu:window];

    [NSApp setMainMenu:main];
}

#pragma mark - Launching and quitting

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    // Random picks (smart playlists, new persistent IDs) differ per run
    srandom((unsigned)time(NULL) ^ (unsigned)getpid());
    [self buildMenus];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    _store = [[SLLibraryStore alloc] init];
    _playback = [[SLPlaybackController alloc] init];
    [_playback setDelegate:self];
    _importer = [[SLImporter alloc] initWithLibrary:[_store library]];
    [_importer setDelegate:self];
    [self updateCopyFolder];
    _loudness = [[SLLoudnessAnalyzer alloc] initWithLibrary:[_store library]];
    _mainWindow = [[SLMainWindowController alloc] initWithStore:_store playback:_playback importer:_importer];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(libraryDidChange:)
                                                 name:SLLibraryDidChangeNotification
                                               object:[_store library]];
    [_mainWindow showWindow];
    [_mainWindow restoreMiniPlayer];
    [self serveMediaRemote];
    _launched = YES;
    if ([_store loadProblem]) {
        NSRunAlertPanel(NSLocalizedString(@"The library could not be read", nil),
                        [[_store library] count] > 0
                            ? NSLocalizedString(@"%@\n\nSoundLibrary started with the backup copy.", nil)
                            : NSLocalizedString(@"%@\n\nSoundLibrary started with an empty library.", nil),
                        NSLocalizedString(@"OK", nil), nil, nil, [_store loadProblem]);
    }
    if (_pendingFiles) {
        [_importer addPaths:_pendingFiles toPlaylist:nil];
        _pendingFiles = nil;
    }
    if ([_playback levelsLoudness]) {
        [_loudness start];
    }
    [self checkForMissingFiles];
}

- (void)applicationDidBecomeActive:(NSNotification *)notification
{
    // Files are often moved while the application is in the background
    if (_launched) {
        [self checkForMissingFiles];
    }
}

// The search for moved files stays short: so many entries looked at,
// so many folders deep
static const NSUInteger kMovedFileScanLimit = 20000;
static const NSUInteger kMovedFileScanDepth = 8;

// Looking at thousands of files can take a while on a slow disk, so it
// runs in the background; the marks are set on the main thread.  Each
// file found has its identity noted (it may have changed since); for
// those not found, the folders around them are searched next.
- (void)checkForMissingFiles
{
    if (_checkingFiles) {
        return;
    }
    NSMutableArray *tracks = [NSMutableArray array];
    NSMutableArray *paths = [NSMutableArray array];
    for (SLTrack *t in [[_store library] tracks]) {
        NSString *path = [t path];
        if (path != nil) {
            [tracks addObject:t];
            [paths addObject:path];
        }
    }
    _checkingFiles = YES;
    PlayerRunInBackground(^{
        NSMutableArray *files = [NSMutableArray arrayWithCapacity:[paths count]];
        for (NSString *path in paths) {
            [files addObject:[SLFileRecord recordOfFileAtPath:path] ?: (id)[NSNull null]];
        }
        PlayerRunOnMainThread(^{
            [self noteFiles:files ofTracks:tracks];
        });
    });
}

- (void)noteFiles:(NSArray *)files ofTracks:(NSArray *)tracks
{
    BOOL changed = NO;
    BOOL identities = NO;
    NSMutableArray *missing = [NSMutableArray array];
    for (NSUInteger i = 0; i < [tracks count]; i++) {
        SLTrack *t = tracks[i];
        SLFileRecord *file = files[i];
        BOOL gone = (id)file == [NSNull null];
        if (t.missing != gone) {
            t.missing = gone;
            changed = YES;
        }
        if (gone) {
            [missing addObject:t];
        } else if (SLTrackTakeFileIdentity(t, file)) {
            identities = YES;
        }
    }
    if (identities) {
        // Not a change the listener made: written, but nothing redrawn
        [_store setNeedsWrite];
    }
    if (changed) {
        [_mainWindow missingFilesDidChange];
    }
    [self searchForMovedFilesOf:missing];
}

// Each missing song is looked for once a launch; the files of the
// library are never taken for another song's
- (void)searchForMovedFilesOf:(NSArray *)missing
{
    if (_searchedMissing == nil) {
        _searchedMissing = [NSMutableSet set];
    }
    NSMutableArray *tracks = [NSMutableArray array];
    NSMutableArray *wanted = [NSMutableArray array];
    for (SLTrack *t in missing) {
        if (![_searchedMissing containsObject:[t path]]) {
            [_searchedMissing addObject:[t path]];
            [tracks addObject:t];
            [wanted addObject:[SLFileRecord recordOfTrack:t]];
        }
    }
    if ([tracks count] == 0) {
        _checkingFiles = NO;
        return;
    }
    NSMutableSet *known = [NSMutableSet set];
    for (SLTrack *t in [[_store library] tracks]) {
        NSString *path = [t path];
        if (path) {
            [known addObject:path];
        }
    }
    NSMutableArray *roots = [NSMutableArray array];
    [roots addObject:[_store musicFolderPath]];
    [roots addObject:[NSHomeDirectory() stringByAppendingPathComponent:@"Music"]];
    PlayerRunInBackground(^{
        NSFileManager *fm = [[NSFileManager alloc] init];
        // The places the songs were first: a renamed folder is near
        NSMutableArray *folders = [NSMutableArray array];
        for (SLFileRecord *w in wanted) {
            [folders addObjectsFromArray:SLFoldersToSearchForMissingFile(w.path, ^BOOL(NSString *f) {
                return [fm fileExistsAtPath:f];
            })];
        }
        [folders addObjectsFromArray:roots];
        NSArray *candidates = SLScanFolders(folders, known, kMovedFileScanLimit, kMovedFileScanDepth);
        // By inode and by size, so each song is matched against a few
        // files, not all of them
        NSMutableDictionary *byInode = [NSMutableDictionary dictionary];
        NSMutableDictionary *bySize = [NSMutableDictionary dictionary];
        for (SLFileRecord *c in candidates) {
            NSString *key = [NSString stringWithFormat:@"%llu:%llu", c.device, c.inode];
            if (byInode[key] == nil) {
                byInode[key] = [NSMutableArray array];
            }
            [byInode[key] addObject:c];
            if (bySize[@(c.size)] == nil) {
                bySize[@(c.size)] = [NSMutableArray array];
            }
            [bySize[@(c.size)] addObject:c];
        }
        NSMutableArray *found = [NSMutableArray array];
        NSMutableSet *taken = [NSMutableSet set];
        [wanted enumerateObjectsUsingBlock:^(SLFileRecord *w, NSUInteger i, BOOL *stop) {
            NSString *key = [NSString stringWithFormat:@"%llu:%llu", w.device, w.inode];
            NSMutableArray *near = [NSMutableArray arrayWithArray:w.inode ? byInode[key] ?: @[] : @[]];
            for (SLFileRecord *c in bySize[@(w.size)]) {
                if ([near indexOfObjectIdenticalTo:c] == NSNotFound) {
                    [near addObject:c];
                }
            }
            SLFileRecord *match = SLMatchMovedFile(w, near, ^(SLFileRecord *c) {
                SLTrack *tags = [SLImporter trackForFile:c.path artwork:NULL];
                c.tagsRead = YES;
                c.duration = tags.totalTime;
                c.name = tags.name;
                c.artist = tags.artist;
                c.album = tags.album;
            });
            if (match && ![taken containsObject:match.path]) {
                [taken addObject:match.path];
                [found addObject:@[@(i), match]];
            }
        }];
        PlayerRunOnMainThread(^{
            [self relinkTracks:tracks toFiles:found];
        });
    });
}

- (void)relinkTracks:(NSArray *)tracks toFiles:(NSArray *)found
{
    _checkingFiles = NO;
    SLLibrary *library = [_store library];
    NSUInteger relinked = 0;
    [library beginChanges];
    for (NSArray *pair in found) {
        SLTrack *t = tracks[[pair[0] unsignedIntegerValue]];
        SLFileRecord *file = pair[1];
        // Removed, or found by the listener, while the search ran
        if ([library trackWithID:t.trackID] != t || !t.missing) {
            continue;
        }
        if ([library setLocation:[[NSURL fileURLWithPath:file.path] absoluteString] ofTrack:t]) {
            t.missing = NO;
            SLTrackTakeFileIdentity(t, file);
            relinked++;
        }
    }
    [library endChanges];
    if (relinked > 0) {
        NSLog(@"SoundLibrary: %lu moved files were found again", (unsigned long)relinked);
        [_mainWindow missingFilesDidChange];
    }
}

- (void)updateCopyFolder
{
    BOOL copy = [[NSUserDefaults standardUserDefaults] boolForKey:@"SoundLibraryCopyFilesToFolder"];
    [_importer setManagedFolder:copy ? [_store musicFolderPath] : nil];
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    if (_quittingAfterFade) {
        return NSTerminateNow;
    }
    if (_quitFade) {
        // Quit again while fading: the fade already ends in quitting
        return NSTerminateCancel;
    }
    // How far the song got goes into the library before it is saved
    [_playback noteListeningBeforeQuitting];
    NSError *error = nil;
    if (_store && ![_store saveNow:&error]) {
        NSInteger answer = NSRunAlertPanel(NSLocalizedString(@"The library could not be saved", nil),
                                           @"%@", NSLocalizedString(@"Quit Anyway", nil), NSLocalizedString(@"Cancel", nil), nil,
                                           [error localizedDescription] ?: NSLocalizedString(@"Writing the file failed.", nil));
        if (answer != NSAlertDefaultReturn) {
            return NSTerminateCancel;
        }
    }
    [[NSUserDefaults standardUserDefaults] synchronize];

    if ([_playback state] != PlayerPlaybackPlaying || ![_playback fadesEnabled]) {
        return NSTerminateNow;
    }
    // As Player does: the sound fades out behind the scenes, everything
    // saved, instead of being cut off
    [[NSApp windows] makeObjectsPerformSelector:@selector(orderOut:) withObject:nil];
    _quitFadeStart = [NSDate date];
    _quitFade = [NSTimer timerWithTimeInterval:0.02 target:self selector:@selector(quitFadeTick:)
                                      userInfo:nil repeats:YES];
    // The run loop waits for the answer in the modal panel mode
    [[NSRunLoop currentRunLoop] addTimer:_quitFade forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:_quitFade forMode:NSModalPanelRunLoopMode];
    return NSTerminateLater;
}

- (void)quitFadeTick:(NSTimer *)timer
{
    double t = -[_quitFadeStart timeIntervalSinceNow] / SLFadeLength;
    [_playback setOutputLevel:(float)SLFadeOutLevel(t)];
    if (t < 1.0) {
        return;
    }
    [_quitFade invalidate];
    _quitFade = nil;
    [_playback stop];
    _quittingAfterFade = YES;
    [NSApp replyToApplicationShouldTerminate:YES];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    [_mainWindow notePodcastPositionBeforeQuitting];
    [_loudness stop];
    [_playback stop];
    [_store pruneArtwork];
    [_mediaRemoteConnection invalidate];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)filename
{
    [self application:sender openFiles:@[filename]];
    return YES;
}

- (void)application:(NSApplication *)sender openFiles:(NSArray *)filenames
{
    if (!_launched) {
        _pendingFiles = [(_pendingFiles ?: @[]) arrayByAddingObjectsFromArray:filenames];
        return;
    }
    [_importer addPaths:filenames toPlaylist:nil];
}

- (void)libraryDidChange:(NSNotification *)note
{
    [_mainWindow libraryDidChange];
    if ([_playback levelsLoudness]) {
        [_loudness start];
    }
    // A song's preset or volume adjustment may have changed
    [_playback soundSettingsDidChange];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(writeTagEdits) object:nil];
    [self performSelector:@selector(writeTagEdits) withObject:nil afterDelay:0.5];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"SoundLibraryKeepOrganized"]) {
        // Once a burst of changes (an import, a multiple edit) is over
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(keepOrganized) object:nil];
        [self performSelector:@selector(keepOrganized) withObject:nil afterDelay:0.5];
    }
}

#pragma mark - The music folder

static BOOL fileExists(NSString *path)
{
    return [[NSFileManager defaultManager] fileExistsAtPath:path];
}

// Edits go into the files in the background, one batch at a time; a
// file being rewritten is not moved meanwhile, nor rewritten while the
// library is being organized, or the song and its file would part
- (void)writeTagEdits
{
    if (_organizing || _writingTags) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(writeTagEdits) object:nil];
        [self performSelector:@selector(writeTagEdits) withObject:nil afterDelay:1.0];
        return;
    }
    NSArray *writes = SLTagSyncTakeWrites();
    if ([writes count] == 0 || !SLWritesTagsIntoFiles()) {
        return;
    }
    _writingTags = YES;
    PlayerRunInBackground(^{
        NSUInteger failed = 0;
        for (NSArray *w in writes) {
            NSError *error = nil;
            if (![SLTagWriter writeTags:w[1] toFile:w[0] error:&error]) {
                NSLog(@"SoundLibrary: the song information was not written into %@: %@",
                      w[0], [error localizedDescription]);
                failed++;
            }
        }
        PlayerRunOnMainThread(^{
            self->_writingTags = NO;
            if (failed > 0) {
                [self->_mainWindow showNotice:failed == 1
                    ? NSLocalizedString(@"The song information could not be written into 1 file.", nil)
                    : [NSString stringWithFormat:NSLocalizedString(@"The song information could not be written into %lu files.", nil),
                                                 (unsigned long)failed]];
            }
            [self keepOrganized];
        });
    });
}

// Renames within the music folder are quick, so they happen right away
- (void)keepOrganized
{
    if (_organizing || _writingTags || ![[NSUserDefaults standardUserDefaults] boolForKey:@"SoundLibraryKeepOrganized"]) {
        return;
    }
    NSString *folder = [_store musicFolderPath];
    NSArray *plan = SLPlanFileMoves([[_store library] tracks], folder, YES, NO,
                                    ^BOOL(NSString *p) { return fileExists(p); });
    if ([plan count] > 0) {
        SLApplyFileMoves([_store library], SLPerformFileMoves(plan, folder));
    }
}

- (IBAction)organizeLibrary:(id)sender
{
    NSString *folder = [_store musicFolderPath];
    NSMutableArray *checked = [NSMutableArray arrayWithObjects:@NO, @YES, nil];
    NSString *message = [NSString stringWithFormat:NSLocalizedString(@"Songs are put into %@, in folders by artist and album.", nil), folder];
    if (!SLAskForChoices([_mainWindow window], NSLocalizedString(@"Organize Library", nil), message,
                         @[NSLocalizedString(@"Copy songs kept elsewhere into the music folder", nil),
                           NSLocalizedString(@"Reorganize the files in the music folder", nil)],
                         checked, @"OK")) {
        return;
    }
    BOOL consolidate = [checked[0] boolValue];
    BOOL reorganize = [checked[1] boolValue];
    NSArray *plan = SLPlanFileMoves([[_store library] tracks], folder, reorganize, consolidate,
                                    ^BOOL(NSString *p) { return fileExists(p); });
    if ([plan count] == 0) {
        NSRunAlertPanel(NSLocalizedString(@"The library is organized", nil), NSLocalizedString(@"No file needs to move.", nil), @"OK", nil, nil);
        return;
    }
    // Copying a whole library takes a while; the work runs in the
    // background and the songs follow their files at the end
    _organizing = YES;
    [_mainWindow showActivity:[NSString stringWithFormat:NSLocalizedString(@"Organizing %lu files...", nil), (unsigned long)[plan count]]];
    PlayerRunInBackground(^{
        NSArray *done = SLPerformFileMoves(plan, folder);
        PlayerRunOnMainThread(^{
            self->_organizing = NO;
            NSUInteger applied = SLApplyFileMoves([self->_store library], done);
            [self->_mainWindow showActivity:nil];
            NSUInteger failed = [plan count] - [done count];
            NSRunAlertPanel(NSLocalizedString(@"The library is organized", nil),
                            failed > 0 ? NSLocalizedString(@"%lu files were put in place; %lu could not be.", nil) : NSLocalizedString(@"%lu files were put in place.", nil),
                            @"OK", nil, nil, (unsigned long)applied, (unsigned long)failed);
        });
    });
}

#pragma mark - Converting

// The new files go next to the songs they are made from (where keeping
// the music folder organized finds them a place of their own); they
// come into the library with the songs' information and pictures
- (IBAction)convertSelection:(id)sender
{
    SLAudioFormat format = [SLConverter preferredFormat];
    NSString *extension = [SLConverter extensionOfFormat:format];
    int kbps = [SLConverter preferredBitRate];
    NSMutableSet *planned = [NSMutableSet set];
    NSMutableArray *jobs = [NSMutableArray array];
    for (SLTrack *t in [_mainWindow selectedTracks]) {
        NSString *path = [t path];
        if (path == nil || t.missing
            || [[[path pathExtension] lowercaseString] isEqual:extension]) {
            continue;
        }
        NSString *base = [[path stringByDeletingPathExtension] stringByAppendingPathExtension:extension];
        NSString *destination = SLUniquePath(base, ^BOOL(NSString *p) {
            return [planned containsObject:p] || fileExists(p);
        });
        [planned addObject:destination];
        [jobs addObject:@{@"track": t, @"source": path, @"destination": destination,
                          @"tags": SLTagsForTrack(t)}];
    }
    NSString *name = [SLConverter nameOfFormat:format];
    if ([jobs count] == 0) {
        NSRunAlertPanel(NSLocalizedString(@"Nothing to convert", nil),
                        NSLocalizedString(@"The selected songs are %@ files already, or their files are not here.", nil),
                        @"OK", nil, nil, name);
        return;
    }
    _converting = YES;
    NSUInteger total = [jobs count];
    PlayerRunInBackground(^{
        NSMutableArray *made = [NSMutableArray array];
        NSString *firstError = nil;
        NSUInteger index = 0;
        for (NSDictionary *job in jobs) {
            index++;
            NSString *status = [NSString stringWithFormat:NSLocalizedString(@"Converting %lu of %lu to %@...", nil),
                                (unsigned long)index, (unsigned long)total, name];
            PlayerRunOnMainThread(^{
                [self->_mainWindow showActivity:status];
            });
            NSError *error = nil;
            if (![SLConverter convertFile:job[@"source"] toFile:job[@"destination"] format:format
                                  bitRate:kbps tags:job[@"tags"] error:&error]) {
                firstError = firstError ?: [error localizedDescription];
                continue;
            }
            SLTrack *track = [SLImporter trackForFile:job[@"destination"] artwork:NULL];
            if (track) {
                [made addObject:@[job[@"track"], track]];
            }
        }
        PlayerRunOnMainThread(^{
            self->_converting = NO;
            [self->_mainWindow showActivity:nil];
            [self addConvertedTracks:made];
            if ([made count] < total) {
                NSRunAlertPanel(NSLocalizedString(@"Some songs were not converted", nil),
                                NSLocalizedString(@"%lu of %lu songs could not be converted to %@: %@", nil),
                                @"OK", nil, nil, (unsigned long)(total - [made count]),
                                (unsigned long)total, name, firstError ?: NSLocalizedString(@"the new file could not be read.", nil));
            }
        });
    });
}

- (void)addConvertedTracks:(NSArray *)made
{
    SLLibrary *library = [_store library];
    NSMutableArray *added = [NSMutableArray array];
    [library beginChanges];
    for (NSArray *pair in made) {
        SLTrack *source = pair[0];
        // A file converted before, then removed, comes back to its song
        SLTrack *track = [library addTrack:pair[1]];
        track.missing = NO;
        [added addObject:track];
        // What the user set on the song, which no tag carries
        track.rating = source.rating;
        track.equalizer = source.equalizer;
        track.volumeAdjustment = source.volumeAdjustment;
        track.startTime = source.startTime;
        track.stopTime = source.stopTime;
        NSData *artwork = [_store artworkDataForTrack:source];
        if (artwork) {
            [_store storeArtwork:artwork forTrack:track];
        }
    }
    [library tracksDidChange:added];
    [library endChanges];
}

#pragma mark - Actions

- (IBAction)toggleLeveling:(id)sender
{
    BOOL on = ![_playback levelsLoudness];
    [_playback setLevelsLoudness:on];
    if (on) {
        [_loudness start];
    } else {
        [_loudness stop];
    }
}

- (IBAction)showComingUp:(id)sender
{
    if (_comingUp == nil) {
        _comingUp = [[SLComingUpWindow alloc] initWithPlayback:_playback];
    }
    [_comingUp show];
}

- (IBAction)showPreferences:(id)sender
{
    if (_preferences == nil) {
        _preferences = [[SLPreferencesWindow alloc] initWithPlayback:_playback store:_store];
        __weak SLAppDelegate *weakSelf = self;
        [_preferences setFolderChanged:^{
            [weakSelf updateCopyFolder];
            [weakSelf keepOrganized];
        }];
    }
    [_preferences show];
}

- (IBAction)showEqualizer:(id)sender
{
    if (_equalizer == nil) {
        _equalizer = [[SLEqualizerWindow alloc] initWithPlayback:_playback];
    }
    [_equalizer show];
}

- (IBAction)showMainWindow:(id)sender
{
    [_mainWindow showWindow];
}

- (IBAction)addToLibrary:(id)sender
{
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setTitle:NSLocalizedString(@"Add to Library", nil)];
    [open setAllowsMultipleSelection:YES];
    [open setCanChooseDirectories:YES];
    [open setCanChooseFiles:YES];
    if ([open runModal] != NSModalResponseOK) {
        return;
    }
    [self updateCopyFolder];
    [_importer addPaths:[open filenames] toPlaylist:nil];
}

- (IBAction)importLibrary:(id)sender
{
    NSOpenPanel *open = [NSOpenPanel openPanel];
    [open setTitle:NSLocalizedString(@"Import Library", nil)];
    [open setAllowsMultipleSelection:NO];
    [open setCanChooseDirectories:NO];
    if ([open runModalForTypes:@[@"xml"]] != NSModalResponseOK) {
        return;
    }
    NSString *path = [[open filenames] firstObject];
    NSError *error = nil;
    SLImportReport *report = [SLLibraryFormat importLibraryAtPath:path into:[_store library] error:&error];
    if (report == nil) {
        NSRunAlertPanel(NSLocalizedString(@"The library could not be imported", nil), @"%@", @"OK", nil, nil,
                        [error localizedDescription] ?: NSLocalizedString(@"The file is not a library.", nil));
        return;
    }
    NSMutableString *text = [NSMutableString stringWithFormat:
        NSLocalizedString(@"%lu songs added, %lu already in the library, %lu playlists added.", nil),
        (unsigned long)report.tracksAdded, (unsigned long)report.tracksMerged,
        (unsigned long)report.playlistsAdded];
    NSUInteger missing = [report.missingFiles count];
    if (missing > 0) {
        [text appendFormat:NSLocalizedString(@"\n\nThe files of %lu songs cannot be found; they are marked in the list until they are back:", nil), (unsigned long)missing];
        NSUInteger shown = MIN(missing, (NSUInteger)8);
        for (NSUInteger i = 0; i < shown; i++) {
            [text appendFormat:@"\n%@", report.missingFiles[i]];
        }
        if (missing > shown) {
            [text appendFormat:NSLocalizedString(@"\n(and %lu more)", nil), (unsigned long)(missing - shown)];
        }
    }
    NSRunAlertPanel(NSLocalizedString(@"Library imported", nil), @"%@", @"OK", nil, nil, text);
}

- (IBAction)exportLibrary:(id)sender
{
    NSSavePanel *save = [NSSavePanel savePanel];
    [save setTitle:NSLocalizedString(@"Export Library", nil)];
    [save setRequiredFileType:@"xml"];
    if ([save runModalForDirectory:nil file:@"Library.xml"] != NSModalResponseOK) {
        return;
    }
    NSError *error = nil;
    if (![SLLibraryFormat writeLibrary:[_store library] toPath:[save filename] backupPath:nil
                    applicationVersion:[SLLibraryStore applicationVersion] error:&error]) {
        NSRunAlertPanel(NSLocalizedString(@"The library could not be exported", nil), @"%@", @"OK", nil, nil,
                        [error localizedDescription] ?: NSLocalizedString(@"Writing the file failed.", nil));
    }
}

// Everything else the menus ask for is the window's business, also while
// a panel (Get Info) is the key window
- (BOOL)respondsToSelector:(SEL)selector
{
    return [super respondsToSelector:selector] || [_mainWindow respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector
{
    return [_mainWindow respondsToSelector:selector] ? _mainWindow : nil;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL action = [item action];
    if (action == @selector(addToLibrary:) || action == @selector(importLibrary:)
        || action == @selector(exportLibrary:) || action == @selector(showMainWindow:)
        || action == @selector(showEqualizer:) || action == @selector(showPreferences:)
        || action == @selector(showComingUp:)) {
        return YES;
    }
    if (action == @selector(organizeLibrary:)) {
        return !_organizing;
    }
    if (action == @selector(convertSelection:)) {
        [item setTitle:[NSString stringWithFormat:NSLocalizedString(@"Convert Selection to %@", nil),
                                 [SLConverter nameOfFormat:[SLConverter preferredFormat]]]];
        return !_converting && [[SLConverter availableFormats] count] > 0
            && [[_mainWindow selectedTracks] count] > 0;
    }
    if (action == @selector(toggleLeveling:)) {
        [item setState:[_playback levelsLoudness] ? NSOnState : NSOffState];
        return YES;
    }
    if ([_mainWindow respondsToSelector:@selector(validateMenuItem:)]) {
        return [(id)_mainWindow validateMenuItem:item];
    }
    return YES;
}

#pragma mark - Playback

- (void)playbackDidChange:(SLPlaybackController *)playback
{
    NSString *was = [_mediaRemote playbackStatus];
    [_mainWindow playbackDidChange];
    [_comingUp playbackDidChange];
    [_mediaRemote notePlaybackChanged];
    if (was) {
        [_mediaRemote playbackStateDidChange:was];
    }
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (menu == _chaptersMenu) {
        [_mainWindow fillChaptersMenu:menu];
    }
}

- (void)playbackEpisodeDidEnd:(SLPlaybackController *)playback
{
    [_mainWindow podcastEpisodeDidEnd];
}

- (void)playback:(SLPlaybackController *)playback trackDidStop:(SLTrack *)track
         outcome:(SLPlayOutcome)outcome bookmark:(NSInteger)bookmark
{
    SLLibrary *library = [_store library];
    // The song may have been removed while it played
    if (![[library tracks] containsObject:track]) {
        return;
    }
    if (track.bookmarkable && track.bookmarkTime != bookmark) {
        track.bookmarkTime = bookmark;
        [library tracksDidChange:@[track]];
    }
    if (outcome == SLPlayOutcomePlayed) {
        [library noteTrackPlayed:track at:[NSDate date]];
    } else if (outcome == SLPlayOutcomeSkipped) {
        [library noteTrackSkipped:track at:[NSDate date]];
    }
}

- (void)playbackStationsDidChange:(SLPlaybackController *)playback
{
    [_mainWindow stationsDidChange];
}

- (void)playback:(SLPlaybackController *)playback didLoadIconOfStationAtIndex:(NSUInteger)index
{
    [_mainWindow iconOfStationDidLoad:index];
}

#pragma mark - Importing

- (void)importer:(SLImporter *)importer didProgress:(NSUInteger)done of:(NSUInteger)total
{
    [_mainWindow importProgress:done of:total];
}

- (void)importer:(SLImporter *)importer didAddTracks:(NSArray *)tracks artwork:(NSDictionary *)artwork
{
    [artwork enumerateKeysAndObjectsUsingBlock:^(id persistentID, id data, BOOL *stop) {
        SLTrack *t = [[self->_store library] trackWithPersistentID:persistentID];
        if (t) {
            [self->_store storeArtwork:data forTrack:t];
        }
    }];
}

- (void)importerDidFinish:(SLImporter *)importer failures:(NSArray *)failures
{
    [_mainWindow importProgress:1 of:1];
    if ([failures count] == 0) {
        return;
    }
    NSMutableString *text = [NSMutableString stringWithFormat:
        NSLocalizedString(@"%lu files could not be read as music:", nil), (unsigned long)[failures count]];
    NSUInteger shown = MIN([failures count], (NSUInteger)8);
    for (NSUInteger i = 0; i < shown; i++) {
        [text appendFormat:@"\n%@", [failures[i] lastPathComponent]];
    }
    if ([failures count] > shown) {
        [text appendFormat:NSLocalizedString(@"\n(and %lu more)", nil), (unsigned long)([failures count] - shown)];
    }
    NSRunAlertPanel(NSLocalizedString(@"Some files were not added", nil), @"%@", @"OK", nil, nil, text);
}

#pragma mark - Media remote

// Serve the session's media remote (the menu bar's playback control, and
// programs that need silence for a moment) unless another player has it
- (void)serveMediaRemote
{
    _mediaRemote = [[PlayerMediaRemote alloc] initWithPlayer:self];
    NSConnection *conn = [[NSConnection alloc] init];
    [conn setRootObject:_mediaRemote];
    @try {
        if ([conn registerName:GSMediaPlayer2PlayerServiceName]) {
            [conn addRequestMode:NSModalPanelRunLoopMode];
            [conn addRequestMode:NSEventTrackingRunLoopMode];
            _mediaRemoteConnection = conn;
        } else {
            NSLog(@"SoundLibrary: %@ is taken, the remote control is off",
                  GSMediaPlayer2PlayerServiceName);
            _mediaRemote = nil;
        }
    } @catch (NSException *e) {
        NSLog(@"SoundLibrary: cannot register %@: %@", GSMediaPlayer2PlayerServiceName, e);
        _mediaRemote = nil;
    }
}

- (NSString *)mediaRemotePlaybackStatus
{
    switch ([_playback state]) {
        case PlayerPlaybackOpening:
            return [_playback pausePending] ? GSMediaPlayer2Paused : GSMediaPlayer2Playing;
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
    NSString *status = [self mediaRemotePlaybackStatus];
    if (![status isEqual:GSMediaPlayer2Playing]) {
        [_mainWindow playPause:nil];
    }
}

- (void)mediaRemotePause
{
    if ([[self mediaRemotePlaybackStatus] isEqual:GSMediaPlayer2Playing]) {
        [_playback togglePlayPause];
    }
}

- (void)mediaRemoteStop
{
    [_playback stop];
}

- (void)mediaRemoteNext
{
    [_playback next];
}

- (void)mediaRemotePrevious
{
    [_playback previous];
}

@end
