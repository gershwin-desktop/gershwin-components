/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLAppDelegate.h"
#import "PLLibrary.h"
#import "PLLibraryFolder.h"
#import "PLDatabase.h"
#import "PLLibraryWriter.h"
#import "PLThumbnailCache.h"
#import "PLMainWindowController.h"
#import "PLPreferencesWindow.h"
#import "PLHelpWindow.h"

@implementation PLAppDelegate {
    PLLibraryFolder *_folder;
    PLDatabase *_database;
    PLLibrary *_library;
    PLLibraryWriter *_writer;
    PLThumbnailCache *_thumbnails;
    PLMainWindowController *_mainWindow;
    PLPreferencesWindow *_preferences;
    PLHelpWindow *_help;
    NSArray *_pendingFiles;
    BOOL _writeFailureShown;
}

#pragma mark - Menus

static NSMenuItem *addItem(NSMenu *menu, NSString *title, SEL action, NSString *key)
{
    return (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:key ?: @""];
}

static NSMenuItem *addItemWithModifiers(NSMenu *menu, NSString *title, SEL action, NSString *key,
                                        NSUInteger modifiers)
{
    NSMenuItem *item = addItem(menu, title, action, key);
    [item setKeyEquivalentModifierMask:modifiers];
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
    NSMenu *main = [[NSMenu alloc] initWithTitle:@"PictureLibrary"];
    NSUInteger shift = NSCommandKeyMask | NSShiftKeyMask;
    NSUInteger option = NSCommandKeyMask | NSAlternateKeyMask;
    NSMenuItem *item;

    NSMenu *app = addSubmenu(main, @"PictureLibrary");
    addItem(app, NSLocalizedString(@"About PictureLibrary", nil), @selector(orderFrontStandardAboutPanel:), nil);
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, NSLocalizedString(@"Preferences...", nil), @selector(showPreferences:), @",");
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, NSLocalizedString(@"Hide PictureLibrary", nil), @selector(hide:), @"h");
    addItem(app, NSLocalizedString(@"Quit PictureLibrary", nil), @selector(terminate:), @"q");

    NSMenu *file = addSubmenu(main, NSLocalizedString(@"File", nil));
    addItemWithModifiers(file, NSLocalizedString(@"Import...", nil), @selector(importPhotos:), @"i", shift);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"New Album", nil), @selector(newAlbum:), @"n");
    addItemWithModifiers(file, NSLocalizedString(@"New Album from Selection", nil), @selector(newAlbumFromSelection:), @"n", shift);
    addItemWithModifiers(file, NSLocalizedString(@"New Smart Album...", nil), @selector(newSmartAlbum:), @"n", option);
    addItem(file, NSLocalizedString(@"New Folder", nil), @selector(newFolder:), nil);
    addItem(file, NSLocalizedString(@"Edit Smart Album...", nil), @selector(editSmartAlbum:), nil);
    addItem(file, NSLocalizedString(@"Rename Album", nil), @selector(renameAlbum:), nil);
    addItem(file, NSLocalizedString(@"Delete Album", nil), @selector(deleteAlbum:), nil);
    [file addItem:[NSMenuItem separatorItem]];
    addItemWithModifiers(file, NSLocalizedString(@"Export...", nil), @selector(exportPhotos:), @"e", shift);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, NSLocalizedString(@"Close Window", nil), @selector(performClose:), @"w");

    NSMenu *edit = addSubmenu(main, NSLocalizedString(@"Edit", nil));
    addItem(edit, NSLocalizedString(@"Cut", nil), @selector(cut:), @"x");
    addItem(edit, NSLocalizedString(@"Copy", nil), @selector(copy:), @"c");
    addItem(edit, NSLocalizedString(@"Paste", nil), @selector(paste:), @"v");
    addItem(edit, NSLocalizedString(@"Select All", nil), @selector(selectAll:), @"a");
    [edit addItem:[NSMenuItem separatorItem]];
    addItem(edit, NSLocalizedString(@"Find", nil), @selector(focusSearch:), @"f");

    NSMenu *photos = addSubmenu(main, NSLocalizedString(@"Photos", nil));
    addItem(photos, NSLocalizedString(@"Show Info", nil), @selector(toggleInfo:), @"i");
    addItem(photos, NSLocalizedString(@"Edit Photo", nil), @selector(editPhoto:), @"e");
    [photos addItem:[NSMenuItem separatorItem]];
    addItem(photos, NSLocalizedString(@"Rotate Right", nil), @selector(rotateRight:), @"r");
    addItemWithModifiers(photos, NSLocalizedString(@"Rotate Left", nil), @selector(rotateLeft:), @"r", shift);
    addItemWithModifiers(photos, NSLocalizedString(@"Crop", nil), @selector(cropPhoto:), @"k", NSCommandKeyMask);
    addItemWithModifiers(photos, NSLocalizedString(@"Adjust...", nil), @selector(toggleAdjust:), @"a", option);
    addItem(photos, NSLocalizedString(@"Revert to Original", nil), @selector(revertToOriginal:), nil);
    [photos addItem:[NSMenuItem separatorItem]];
    NSMenu *rating = addSubmenu(photos, NSLocalizedString(@"Rating", nil));
    NSArray *ratings = @[NSLocalizedString(@"None", nil), NSLocalizedString(@"1 Star", nil), NSLocalizedString(@"2 Stars", nil), NSLocalizedString(@"3 Stars", nil), NSLocalizedString(@"4 Stars", nil), NSLocalizedString(@"5 Stars", nil)];
    for (NSUInteger i = 0; i < [ratings count]; i++) {
        item = addItem(rating, ratings[i], @selector(setRatingFromMenu:),
                       [NSString stringWithFormat:@"%lu", (unsigned long)i]);
        [item setTag:(NSInteger)i];
    }
    [photos addItem:[NSMenuItem separatorItem]];
    addItem(photos, NSLocalizedString(@"Make Key Photo", nil), @selector(makeKeyPhoto:), nil);
    addItem(photos, NSLocalizedString(@"Rename Event...", nil), @selector(renameEvent:), nil);
    addItem(photos, NSLocalizedString(@"Merge Events", nil), @selector(mergeEvents:), nil);
    [photos addItem:[NSMenuItem separatorItem]];
    addItem(photos, NSLocalizedString(@"Move to Trash", nil), @selector(delete:),
            [NSString stringWithFormat:@"%C", (unichar)NSBackspaceCharacter]);
    addItem(photos, NSLocalizedString(@"Put Back", nil), @selector(putBack:), nil);
    addItem(photos, NSLocalizedString(@"Empty Trash...", nil), @selector(emptyTrash:), nil);

    NSMenu *view = addSubmenu(main, NSLocalizedString(@"View", nil));
    addItemWithModifiers(view, NSLocalizedString(@"Events", nil), @selector(showEvents:), @"1", option);
    addItemWithModifiers(view, NSLocalizedString(@"Photos", nil), @selector(showAllPhotos:), @"2", option);
    addItem(view, NSLocalizedString(@"Back to Events", nil), @selector(closeEvent:), nil);
    addItem(view, NSLocalizedString(@"Back to Photos", nil), @selector(closeViewerClicked:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, NSLocalizedString(@"Previous Photo", nil), @selector(showPreviousPhoto:), nil);
    addItem(view, NSLocalizedString(@"Next Photo", nil), @selector(showNextPhoto:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, NSLocalizedString(@"Larger", nil), @selector(zoomIn:), @"+");
    addItem(view, NSLocalizedString(@"Smaller", nil), @selector(zoomOut:), @"-");
    addItem(view, NSLocalizedString(@"Titles", nil), @selector(toggleTitles:), nil);
    addItem(view, NSLocalizedString(@"Ratings", nil), @selector(toggleRatings:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItemWithModifiers(view, NSLocalizedString(@"Play Slideshow", nil), @selector(startSlideshow:), @"s", option);
    [view addItem:[NSMenuItem separatorItem]];
    // The window names it Hide or Show Toolbar as the toolbar is
    addItemWithModifiers(view, NSLocalizedString(@"Hide Toolbar", nil), @selector(toggleToolbarShown:), @"t", option);

    NSMenu *window = addSubmenu(main, NSLocalizedString(@"Window", nil));
    addItem(window, NSLocalizedString(@"Minimize", nil), @selector(performMiniaturize:), @"m");
    addItem(window, NSLocalizedString(@"Library Window", nil), @selector(showMainWindow:), nil);
    [NSApp setWindowsMenu:window];

    NSMenu *help = addSubmenu(main, NSLocalizedString(@"Help", nil));
    addItem(help, NSLocalizedString(@"PictureLibrary Help", nil), @selector(showLibraryHelp:), @"?");

    [NSApp setMainMenu:main];
}

#pragma mark - Launching and quitting

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    PLRegisterDefaults();
    [self buildMenus];
}

- (BOOL)openLibrary
{
    _folder = [[PLLibraryFolder alloc] initWithPath:[PLLibraryFolder defaultPath]];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:[_folder path] withIntermediateDirectories:YES
                                                    attributes:nil error:&error]) {
        NSRunAlertPanel(NSLocalizedString(@"The library folder cannot be made", nil),
                        @"%@\n\n%@", NSLocalizedString(@"Quit", nil), nil, nil, [_folder path],
                        [error localizedDescription] ?: @"");
        return NO;
    }
    _database = [PLDatabase databaseAtPath:[_folder databasePath] error:&error];
    _library = [_database readLibrary:&error];
    if (_database == nil || _library == nil) {
        NSRunAlertPanel(NSLocalizedString(@"The library cannot be opened", nil),
                        @"%@\n\n%@", NSLocalizedString(@"Quit", nil), nil, nil, [_folder databasePath],
                        [error localizedDescription] ?: NSLocalizedString(@"The database could not be read.", nil));
        return NO;
    }
    _writer = [[PLLibraryWriter alloc] initWithLibrary:_library database:_database];
    __weak PLAppDelegate *weakSelf = self;
    _writer.failureHandler = ^(NSError *failure) {
        [weakSelf writeFailed:failure];
    };
    return YES;
}

- (void)writeFailed:(NSError *)error
{
    // Once: the changes are kept and written again with the next ones
    if (_writeFailureShown) {
        return;
    }
    _writeFailureShown = YES;
    NSRunAlertPanel(NSLocalizedString(@"Changes could not be saved", nil),
                    NSLocalizedString(@"%@\n\nPictureLibrary keeps the changes and tries again with the next ones.", nil),
                    @"OK", nil, nil, [error localizedDescription] ?: NSLocalizedString(@"Writing the library failed.", nil));
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    if (![self openLibrary]) {
        [NSApp terminate:nil];
        return;
    }
    _thumbnails = [[PLThumbnailCache alloc] initWithFolder:_folder];
    _mainWindow = [[PLMainWindowController alloc] initWithLibrary:_library folder:_folder
                                                      thumbnails:_thumbnails];
    [_mainWindow showWindow];
    if (_pendingFiles) {
        [_mainWindow importPaths:_pendingFiles];
        _pendingFiles = nil;
    }
}

- (void)application:(NSApplication *)sender openFiles:(NSArray *)files
{
    // Pictures named on the command line are imported
    if (_mainWindow) {
        [_mainWindow importPaths:files];
    } else {
        _pendingFiles = [files copy];
    }
    [sender replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)file
{
    [self application:sender openFiles:@[file]];
    return YES;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    if ([_mainWindow isImporting]) {
        NSInteger answer = NSRunAlertPanel(NSLocalizedString(@"Photos are being imported", nil),
                                           NSLocalizedString(@"Quitting now stops the import; the photos imported so far are not added.", nil), NSLocalizedString(@"Quit", nil), NSLocalizedString(@"Cancel", nil), nil);
        if (answer != NSAlertDefaultReturn) {
            return NSTerminateCancel;
        }
        [_mainWindow cancelImport];
    }
    [_thumbnails cancelAll];
    // Everything changed is in the database before the program ends
    [_writer finishWriting];
    [_writer stop];
    [_database close];
    [[NSUserDefaults standardUserDefaults] synchronize];
    return NSTerminateNow;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

#pragma mark - Windows

- (void)showMainWindow:(id)sender
{
    [_mainWindow showWindow];
}

- (void)showPreferences:(id)sender
{
    if (_preferences == nil) {
        _preferences = [[PLPreferencesWindow alloc] initWithLibraryPath:[_folder path]];
    }
    [_preferences show];
}

// Not -showHelp:, which NSApplication answers itself, before its delegate
- (void)showLibraryHelp:(id)sender
{
    if (_help == nil) {
        _help = [[PLHelpWindow alloc] init];
    }
    [_help show];
}

@end
