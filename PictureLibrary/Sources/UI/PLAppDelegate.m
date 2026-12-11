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
    addItem(app, @"About PictureLibrary", @selector(orderFrontStandardAboutPanel:), nil);
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, @"Preferences...", @selector(showPreferences:), @",");
    [app addItem:[NSMenuItem separatorItem]];
    addItem(app, @"Hide PictureLibrary", @selector(hide:), @"h");
    addItem(app, @"Quit PictureLibrary", @selector(terminate:), @"q");

    NSMenu *file = addSubmenu(main, @"File");
    addItemWithModifiers(file, @"Import...", @selector(importPhotos:), @"i", shift);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, @"New Album", @selector(newAlbum:), @"n");
    addItemWithModifiers(file, @"New Album from Selection", @selector(newAlbumFromSelection:), @"n", shift);
    addItemWithModifiers(file, @"New Smart Album...", @selector(newSmartAlbum:), @"n", option);
    addItem(file, @"New Folder", @selector(newFolder:), nil);
    addItem(file, @"Edit Smart Album...", @selector(editSmartAlbum:), nil);
    addItem(file, @"Rename Album", @selector(renameAlbum:), nil);
    addItem(file, @"Delete Album", @selector(deleteAlbum:), nil);
    [file addItem:[NSMenuItem separatorItem]];
    addItemWithModifiers(file, @"Export...", @selector(exportPhotos:), @"e", shift);
    [file addItem:[NSMenuItem separatorItem]];
    addItem(file, @"Close Window", @selector(performClose:), @"w");

    NSMenu *edit = addSubmenu(main, @"Edit");
    addItem(edit, @"Cut", @selector(cut:), @"x");
    addItem(edit, @"Copy", @selector(copy:), @"c");
    addItem(edit, @"Paste", @selector(paste:), @"v");
    addItem(edit, @"Select All", @selector(selectAll:), @"a");
    [edit addItem:[NSMenuItem separatorItem]];
    addItem(edit, @"Find", @selector(focusSearch:), @"f");

    NSMenu *photos = addSubmenu(main, @"Photos");
    addItem(photos, @"Show Info", @selector(toggleInfo:), @"i");
    addItem(photos, @"Edit Photo", @selector(editPhoto:), @"e");
    [photos addItem:[NSMenuItem separatorItem]];
    addItem(photos, @"Rotate Right", @selector(rotateRight:), @"r");
    addItemWithModifiers(photos, @"Rotate Left", @selector(rotateLeft:), @"r", shift);
    addItemWithModifiers(photos, @"Crop", @selector(cropPhoto:), @"k", NSCommandKeyMask);
    addItemWithModifiers(photos, @"Adjust...", @selector(toggleAdjust:), @"a", option);
    addItem(photos, @"Revert to Original", @selector(revertToOriginal:), nil);
    [photos addItem:[NSMenuItem separatorItem]];
    NSMenu *rating = addSubmenu(photos, @"Rating");
    NSArray *ratings = @[@"None", @"1 Star", @"2 Stars", @"3 Stars", @"4 Stars", @"5 Stars"];
    for (NSUInteger i = 0; i < [ratings count]; i++) {
        item = addItem(rating, ratings[i], @selector(setRatingFromMenu:),
                       [NSString stringWithFormat:@"%lu", (unsigned long)i]);
        [item setTag:(NSInteger)i];
    }
    [photos addItem:[NSMenuItem separatorItem]];
    addItem(photos, @"Make Key Photo", @selector(makeKeyPhoto:), nil);
    addItem(photos, @"Rename Event...", @selector(renameEvent:), nil);
    addItem(photos, @"Merge Events", @selector(mergeEvents:), nil);
    [photos addItem:[NSMenuItem separatorItem]];
    addItem(photos, @"Move to Trash", @selector(delete:),
            [NSString stringWithFormat:@"%C", (unichar)NSBackspaceCharacter]);
    addItem(photos, @"Put Back", @selector(putBack:), nil);
    addItem(photos, @"Empty Trash...", @selector(emptyTrash:), nil);

    NSMenu *view = addSubmenu(main, @"View");
    addItemWithModifiers(view, @"Events", @selector(showEvents:), @"1", option);
    addItemWithModifiers(view, @"Photos", @selector(showAllPhotos:), @"2", option);
    addItem(view, @"Back to Events", @selector(closeEvent:), nil);
    addItem(view, @"Back to Photos", @selector(closeViewerClicked:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, @"Previous Photo", @selector(showPreviousPhoto:), nil);
    addItem(view, @"Next Photo", @selector(showNextPhoto:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItem(view, @"Larger", @selector(zoomIn:), @"+");
    addItem(view, @"Smaller", @selector(zoomOut:), @"-");
    addItem(view, @"Titles", @selector(toggleTitles:), nil);
    addItem(view, @"Ratings", @selector(toggleRatings:), nil);
    [view addItem:[NSMenuItem separatorItem]];
    addItemWithModifiers(view, @"Play Slideshow", @selector(startSlideshow:), @"s", option);
    [view addItem:[NSMenuItem separatorItem]];
    // The window names it Hide or Show Toolbar as the toolbar is
    addItemWithModifiers(view, @"Hide Toolbar", @selector(toggleToolbarShown:), @"t", option);

    NSMenu *window = addSubmenu(main, @"Window");
    addItem(window, @"Minimize", @selector(performMiniaturize:), @"m");
    addItem(window, @"Library Window", @selector(showMainWindow:), nil);
    [NSApp setWindowsMenu:window];

    NSMenu *help = addSubmenu(main, @"Help");
    addItem(help, @"PictureLibrary Help", @selector(showLibraryHelp:), @"?");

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
        NSRunAlertPanel(@"The library folder cannot be made",
                        @"%@\n\n%@", @"Quit", nil, nil, [_folder path],
                        [error localizedDescription] ?: @"");
        return NO;
    }
    _database = [PLDatabase databaseAtPath:[_folder databasePath] error:&error];
    _library = [_database readLibrary:&error];
    if (_database == nil || _library == nil) {
        NSRunAlertPanel(@"The library cannot be opened",
                        @"%@\n\n%@", @"Quit", nil, nil, [_folder databasePath],
                        [error localizedDescription] ?: @"The database could not be read.");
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
    NSRunAlertPanel(@"Changes could not be saved",
                    @"%@\n\nPictureLibrary keeps the changes and tries again with the next ones.",
                    @"OK", nil, nil, [error localizedDescription] ?: @"Writing the library failed.");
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
        NSInteger answer = NSRunAlertPanel(@"Photos are being imported",
                                           @"Quitting now stops the import; the photos imported so far "
                                           @"are not added.", @"Quit", @"Cancel", nil);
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
