/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMImageSelectionStep.m
// Create Live Media Assistant - Image Selection Step
//

#import "CLMImageSelectionStep.h"
#import "CLMArchitecture.h"
#import "CLMImageListNames.h"
#import "CLMController.h"
#import "CLMConstants.h"
#import "CLMGitHubAPI.h"
#import "CLMStreamOperation.h"
#import <GSNetworkUtilities.h>
#import <GSDiskUtilities.h>
#import "GSAssistantFramework.h"
#import <AppearanceMetrics.h>

/* Table that says in gray, centered in its visible area, why it is empty */
@interface CLMHintTableView : NSTableView
@property (nonatomic, copy) NSString *hint;
@end


@implementation CLMHintTableView

/* The menu acts on the row under the pointer, so that row gets selected */
- (NSMenu *)menuForEvent:(NSEvent *)event
{
    NSInteger row = [self rowAtPoint:[self convertPoint:[event locationInWindow]
                                               fromView:nil]];
    if (row < 0) {
        return nil;
    }
    [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row]
      byExtendingSelection:NO];
    return [self menu];
}

- (void)setHint:(NSString *)hint
{
    if (_hint == hint || [_hint isEqualToString:hint]) {
        return;
    }
    _hint = [hint copy];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)rect
{
    [super drawRect:rect];
    if ([_hint length] == 0 || [self numberOfRows] > 0) {
        return;
    }

    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:NSCenterTextAlignment];
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont systemFontOfSize:13],
        NSForegroundColorAttributeName: [NSColor disabledControlTextColor],
        NSParagraphStyleAttributeName: style,
    };
    // Error hints run over more than one line, so they are measured wrapped
    NSRect bounds = [self visibleRect];
    CGFloat width = NSWidth(bounds) - 16.0;
    CGFloat height = ceil([_hint boundingRectWithSize:NSMakeSize(width, NSHeight(bounds))
                                              options:NSStringDrawingUsesLineFragmentOrigin
                                           attributes:attributes].size.height);
    [_hint drawInRect:NSMakeRect(NSMinX(bounds) + 8.0, NSMidY(bounds) - height / 2.0,
                                 width, height)
       withAttributes:attributes];
}

@end

@implementation CLMImageSelectionStep

@synthesize controller = _controller;

// Helper to notify the assistant window to refresh navigation buttons
- (void)requestNavigationUpdate
{
    NSWindow *window = [[self stepView] window];
    if (!window) {
        window = [NSApp keyWindow];
    }
    NSWindowController *wc = [window windowController];
    if ([wc isKindOfClass:[GSAssistantWindow class]]) {
        NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: requesting navigation button update");
        GSAssistantWindow *assistantWindow = (GSAssistantWindow *)wc;
        // Always call the public method - it should handle layout-specific logic
        [assistantWindow updateNavigationButtons];
    } else {
        NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: could not find GSAssistantWindow to update navigation (wc=%@)", wc);
    }
}

- (id)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: init");
        _availableReleases = [[NSMutableArray alloc] init];
        _isLoading = NO;
        [self setupView];
    }
    return self;
}

- (void)setupView
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: setupView");
    
    // Fit step view to installer card inner area
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 378, 258)];
    // The table takes whatever height the card leaves
    [_stepView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    
    /* The card already provides the window margins, so the page uses its
     * full width: right-aligned label, 8 point gap, then the control. */
    const CGFloat labelWidth = 80.0;
    const CGFloat controlX = labelWidth + 8.0;
    const CGFloat pageWidth = NSWidth([_stepView frame]);

    NSTextField *repoLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 226, labelWidth, 16)];
    [repoLabel setStringValue:NSLocalizedString(@"Source:", @"")];
    [repoLabel setAlignment:NSRightTextAlignment];
    [repoLabel setBezeled:NO];
    [repoLabel setDrawsBackground:NO];
    [repoLabel setEditable:NO];
    [repoLabel setSelectable:NO];
    [repoLabel setAutoresizingMask:NSViewMinYMargin];
    [_stepView addSubview:repoLabel];
    
    _repositoryPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(controlX, 223, pageWidth - controlX, 22)];
    [_repositoryPopUp addItemsWithTitles:CLMAvailableRepositoryNames()];
    [_repositoryPopUp addItemWithTitle:NSLocalizedString(@"Other...", @"")];
    [_repositoryPopUp addItemWithTitle:NSLocalizedString(@"Local ISO file...", @"")];
    [_repositoryPopUp setTarget:self];
    [_repositoryPopUp setAction:@selector(repositoryChanged:)];
    [_repositoryPopUp setAutoresizingMask:NSViewMinYMargin];
    [_stepView addSubview:_repositoryPopUp];
    
    // Prerelease checkbox
    _prereleaseCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(controlX, 200, 180, 18)];
    [_prereleaseCheckbox setButtonType:NSSwitchButton];
    [_prereleaseCheckbox setTitle:NSLocalizedString(@"Show test versions", @"")];
    [_prereleaseCheckbox setState:NSOffState];
    [_prereleaseCheckbox setTarget:self];
    [_prereleaseCheckbox setAction:@selector(prereleaseChanged:)];
    [_prereleaseCheckbox setAutoresizingMask:NSViewMinYMargin];
    [_stepView addSubview:_prereleaseCheckbox];
    
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 36, pageWidth, 156)];
    [scrollView setAutoresizingMask:NSViewHeightSizable];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHasHorizontalScroller:NO];
    [scrollView setBorderType:NSBezelBorder];
    
    _releaseTableView = [[CLMHintTableView alloc] init];
    [_releaseTableView setAllowsMultipleSelection:NO];
    [_releaseTableView setAllowsEmptySelection:YES];
    
    // Add columns
    NSTableColumn *nameColumn = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [[nameColumn headerCell] setStringValue:NSLocalizedString(@"Release", @"")];
    [nameColumn setWidth:pageWidth - 94];
    [_releaseTableView addTableColumn:nameColumn];
    
    NSTableColumn *sizeColumn = [[NSTableColumn alloc] initWithIdentifier:@"sizeFormatted"];
    [[sizeColumn headerCell] setStringValue:NSLocalizedString(@"Size", @"")];
    [sizeColumn setWidth:70];
    [_releaseTableView addTableColumn:sizeColumn];
    
    NSMenu *rowMenu = [[NSMenu alloc] initWithTitle:@""];
    id<NSMenuItem> copyItem = [rowMenu addItemWithTitle:NSLocalizedString(@"Copy Download URL", @"")
                                              action:@selector(copyDownloadURL:)
                                       keyEquivalent:@""];
    [copyItem setTarget:self];
    [_releaseTableView setMenu:rowMenu];

    [scrollView setDocumentView:_releaseTableView];
    [_stepView addSubview:scrollView];

    /* While the list is looked up the table says so in its hint; the
     * spinner sits centered above that line. */
    _loadingIndicator = [[NSProgressIndicator alloc] initWithFrame:
        NSMakeRect(NSMidX([scrollView frame]) - 8.0, NSMidY([scrollView frame]) + 4.0, 16, 16)];
    [_loadingIndicator setAutoresizingMask:NSViewMinYMargin | NSViewMaxYMargin];
    [_loadingIndicator setStyle:NSProgressIndicatorSpinningStyle];
    [_loadingIndicator setDisplayedWhenStopped:NO];
    [_stepView addSubview:_loadingIndicator];

    // Offered below the table when the list could not be looked up
    _retryButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_retryButton setTitle:NSLocalizedString(@"Try Again", @"")];
    [_retryButton setBezelStyle:NSRoundedBezelStyle];
    [_retryButton sizeToFit];
    CGFloat retryWidth = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth([_retryButton frame]));
    [_retryButton setFrame:NSMakeRect(pageWidth - retryWidth,
                                      NSMinY([scrollView frame]) - METRICS_SPACE_8 - METRICS_BUTTON_HEIGHT,
                                      retryWidth, METRICS_BUTTON_HEIGHT)];
    [_retryButton setTarget:self];
    [_retryButton setAction:@selector(reload:)];
    [_retryButton setHidden:YES];
    [_stepView addSubview:_retryButton];
    
    // Array controller for table data
    _releaseArrayController = [[NSArrayController alloc] init];
    [_releaseArrayController setContent:_availableReleases];
    
    [nameColumn bind:@"value" toObject:_releaseArrayController withKeyPath:@"arrangedObjects.listName" options:nil];
    [sizeColumn bind:@"value" toObject:_releaseArrayController withKeyPath:@"arrangedObjects.sizeFormatted" options:nil];
    
    [_releaseTableView bind:@"selectionIndexes" toObject:_releaseArrayController withKeyPath:@"selectionIndexes" options:nil];
    
    // Selection change notification
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(tableSelectionChanged:)
                                                 name:NSTableViewSelectionDidChangeNotification
                                               object:_releaseTableView];
    
    // Info labels below the table
    _dateLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 16, pageWidth, 14)];
    [_dateLabel setStringValue:@""];
    [_dateLabel setBezeled:NO];
    [_dateLabel setDrawsBackground:NO];
    [_dateLabel setEditable:NO];
    [_dateLabel setSelectable:NO];
    [_dateLabel setFont:[NSFont systemFontOfSize:10]];
    [_stepView addSubview:_dateLabel];
    
    _sizeLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, pageWidth, 14)];
    [_sizeLabel setStringValue:@""];
    [_sizeLabel setBezeled:NO];
    [_sizeLabel setDrawsBackground:NO];
    [_sizeLabel setEditable:NO];
    [_sizeLabel setSelectable:NO];
    [_sizeLabel setFont:[NSFont systemFontOfSize:10]];
    [_stepView addSubview:_sizeLabel];
}

- (void)copyDownloadURL:(id)sender
{
    NSInteger row = [_releaseTableView selectedRow];
    if (row < 0 || row >= (NSInteger)[_availableReleases count]) {
        return;
    }
    NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
    [pasteboard declareTypes:@[NSStringPboardType] owner:nil];
    [pasteboard setString:_availableReleases[row][@"url"]
                  forType:NSStringPboardType];
}

- (void)repositoryChanged:(id)sender
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: repositoryChanged");
    
    NSInteger selectedIndex = [_repositoryPopUp indexOfSelectedItem];
    
    NSInteger repoCount = (NSInteger)[CLMAvailableRepositories() count];
    if (selectedIndex == repoCount) { // Other...
        /* Asked once the pop-up menu has closed: a modal panel run from
         * inside the menu's tracking leaves the menu drawn on screen. */
        [self performSelector:@selector(askForCustomSource) withObject:nil afterDelay:0];
    }
    else if (selectedIndex == repoCount + 1) { // Local ISO file...
        NSOpenPanel *openPanel = [NSOpenPanel openPanel];
        [openPanel setCanChooseFiles:YES];
        [openPanel setCanChooseDirectories:NO];
        [openPanel setAllowsMultipleSelection:NO];
        [openPanel setAllowedFileTypes:@[@"iso", @"img",
                                         @"gz", @"gzip",
                                         @"xz",
                                         @"bz2", @"bzip2",
                                         @"zst", @"zstd",
                                         @"lz", @"lzma",
                                         @"Z",
                                         @"zip"]];
        
        NSInteger result = [openPanel runModal];
        if (result == NSFileHandlingPanelOKButton) {
            NSArray *filenames = [openPanel filenames];
            if ([filenames count] > 0) {
                [self loadLocalFile:[filenames objectAtIndex:0]];
            }
        }
    }
    else {
        NSArray *repoURLs = CLMAvailableRepositories();
        if (selectedIndex >= 0 && selectedIndex < (NSInteger)[repoURLs count]) {
            [self loadReleasesFromURL:[repoURLs objectAtIndex:selectedIndex]];
        }
    }
}

/* Asks for the address of another image source: a GitHub releases list or
 * a single image file.  Returns nil when the user cancels. */
- (NSString *)runCustomSourcePanel
{
    const CGFloat width = 440.0;
    const CGFloat fieldWidth = width - 2 * METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
    const CGFloat fieldY = buttonY + METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;
    const CGFloat labelY = fieldY + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;
    const CGFloat labelHeight = 17.0;
    const CGFloat height = labelY + labelHeight + METRICS_CONTENT_TOP_MARGIN;

    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    [panel setTitle:NSLocalizedString(@"Other Source", @"")];
    NSView *content = [panel contentView];

    NSTextField *label = [[NSTextField alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, labelY, fieldWidth, labelHeight)];
    [label setStringValue:NSLocalizedString(@"Address of a GitHub releases list or of an image file:", @"")];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [content addSubview:label];

    NSTextField *field = [[NSTextField alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, fieldY, fieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [field setStringValue:@"https://api.github.com/repos/owner/repo/releases"];
    [content addSubview:field];

    // Default button in the lower right corner, Cancel to its left
    NSButton *okButton = [[NSButton alloc] initWithFrame:
        NSMakeRect(width - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH, buttonY,
                   METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [okButton setTitle:NSLocalizedString(@"OK", @"")];
    [okButton setBezelStyle:NSRoundedBezelStyle];
    [okButton setKeyEquivalent:@"\r"];
    [okButton setTarget:NSApp];
    [okButton setAction:@selector(stopModal)];
    [content addSubview:okButton];

    NSButton *cancelButton = [[NSButton alloc] initWithFrame:
        NSMakeRect(NSMinX([okButton frame]) - METRICS_BUTTON_HORIZ_INTERSPACE - METRICS_BUTTON_MIN_WIDTH,
                   buttonY, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [cancelButton setTitle:NSLocalizedString(@"Cancel", @"")];
    [cancelButton setBezelStyle:NSRoundedBezelStyle];
    [cancelButton setKeyEquivalent:@"\e"];
    [cancelButton setTarget:NSApp];
    [cancelButton setAction:@selector(abortModal)];
    [content addSubview:cancelButton];

    [panel center];
    [panel setInitialFirstResponder:field];
    [panel makeFirstResponder:field];
    [field selectText:nil];
    NSInteger response = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];

    if (response != NSRunStoppedResponse) {
        return nil;
    }
    return [[field stringValue] stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)askForCustomSource
{
    NSString *customURL = [self runCustomSourcePanel];
    if ([customURL length] > 0) {
        [self loadReleasesFromURL:customURL];
    } else {
        [self selectPopUpItemForRequestedURL];
    }
}

/* After a cancelled Other... the pop-up goes back to the source that is
 * still shown in the list. */
- (void)selectPopUpItemForRequestedURL
{
    NSUInteger index = [CLMAvailableRepositories() indexOfObject:_requestedURL];
    if (index != NSNotFound) {
        [_repositoryPopUp selectItemAtIndex:(NSInteger)index];
    }
}

- (void)prereleaseChanged:(id)sender
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: prereleaseChanged");
    /* Reload what is shown with the new setting.  Going through
     * repositoryChanged: would ask again for a custom URL or a local file;
     * a local file has no test versions at all. */
    NSInteger selectedIndex = [_repositoryPopUp indexOfSelectedItem];
    NSInteger repoCount = (NSInteger)[CLMAvailableRepositories() count];
    if (selectedIndex == repoCount + 1) {
        return;
    }
    [self reload:sender];
}

- (void)loadReleasesFromURL:(NSString *)repoURL
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: loadReleasesFromURL: %@", repoURL);

    _requestedURL = [repoURL copy];
    [_retryButton setHidden:YES];

    // Check if this is a direct download URL (single image, not a GitHub API query)
    NSURL *parsedURL = [NSURL URLWithString:repoURL];
    if (parsedURL && [CLMStreamOperation isImageAssetName:[parsedURL lastPathComponent]]) {
        [self loadDirectDownloadURL:repoURL];
        return;
    }

    _isLoading = YES;
    [_loadingIndicator startAnimation:nil];
    [_releaseTableView setHint:NSLocalizedString(@"Looking for available images...", @"")];
    [_availableReleases removeAllObjects];
    [_releaseArrayController rearrangeObjects];
    [_releaseTableView reloadData];
    [_releaseTableView deselectAll:nil];
    [self requestNavigationUpdate];

    /* The lookup waits for the network, possibly for many seconds, so it
     * runs in the background.  Switching the source or the test versions
     * starts a new lookup; the answer of an older one is dropped. */
    NSUInteger generation = ++_loadGeneration;
    BOOL includePrereleases = ([_prereleaseCheckbox state] == NSOnState);
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *error = nil;
        NSArray *assets = nil;
        if ([GSNetworkUtilities checkInternetConnectivity]) {
            NSArray *releases = [CLMGitHubAPI fetchReleasesFromRepository:repoURL
                                                       includePrereleases:includePrereleases
                                                                    error:&error];
            if (releases) {
                assets = [CLMGitHubAPI extractISOAssetsFromReleases:releases
                                                 includePrereleases:includePrereleases];
            }
        } else {
            error = [NSError errorWithDomain:CLMGitHubAPIErrorDomain
                                        code:CLMGitHubAPIErrorUnreachable
                                    userInfo:@{NSLocalizedDescriptionKey:
                NSLocalizedString(@"This computer is not connected to the Internet.", @"")}];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || generation != strongSelf->_loadGeneration) {
                return;
            }
            if (assets) {
                [strongSelf finishLoadingWithAssets:assets];
            } else {
                [strongSelf failLoadingWithError:error];
            }
        });
    });
}

/* A list, a direct URL or a local file replaces whatever is still being
 * looked up, so the answer of that lookup must not land in the table. */
- (void)cancelLookup
{
    _loadGeneration++;
    _isLoading = NO;
    [_loadingIndicator stopAnimation:nil];
    [_retryButton setHidden:YES];
}

- (void)reload:(id)sender
{
    if (_requestedURL) {
        [self loadReleasesFromURL:_requestedURL];
    }
}

- (void)loadDirectDownloadURL:(NSString *)urlString
{
    [self cancelLookup];
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: loadDirectDownloadURL: %@", urlString);
    
    [_availableReleases removeAllObjects];
    
    NSMutableDictionary *asset = [NSMutableDictionary dictionary];
    [asset setObject:[urlString lastPathComponent] forKey:@"name"];
    [asset setObject:urlString forKey:@"url"];
    [asset setObject:[NSNumber numberWithLongLong:0] forKey:@"size"];
    [asset setObject:NSLocalizedString(@"Direct URL", @"Version column of an image given by its address") forKey:@"version"];
    [asset setObject:@"" forKey:@"htmlURL"];
    [asset setObject:[NSNumber numberWithBool:NO] forKey:@"prerelease"];
    [asset setObject:[NSDate date] forKey:@"updatedAt"];
    [asset setObject:[GSDiskUtilities formatSize:0] forKey:@"sizeFormatted"];
    
    [_availableReleases addObject:asset];
    [self updateListNames];
    [_releaseArrayController rearrangeObjects];
    [_releaseTableView reloadData];
    [_releaseArrayController setSelectionIndex:0];
    
    [self requestNavigationUpdate];

    // Fetch the real size via a HEAD request so the UI shows it and the
    // disk-space check can use it. Size stays 0 (unknown) until it arrives,
    // but the selection is already usable.
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        NSURL *url = [NSURL URLWithString:urlString];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        [req setHTTPMethod:@"HEAD"];
        [req setTimeoutInterval:15.0];

        NSHTTPURLResponse *response = nil;
        NSError *error = nil;
        [NSURLConnection sendSynchronousRequest:req
                              returningResponse:&response
                                          error:&error];
        long long size = 0;
        if (!error && response) {
            size = [response expectedContentLength];
        }
        NSLog(@"CLMImageSelectionStep: HEAD %@ -> size=%lld err=%@",
              urlString, size, error);

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf2 = weakSelf;
            if (!strongSelf2 || size <= 0) return;
            [asset setObject:[NSNumber numberWithLongLong:size] forKey:@"size"];
            [asset setObject:[GSDiskUtilities formatSize:size] forKey:@"sizeFormatted"];
            [strongSelf2->_releaseArrayController rearrangeObjects];
            [strongSelf2->_releaseTableView reloadData];
            [strongSelf2 requestNavigationUpdate];
        });
    });
}

- (void)loadLocalFile:(NSString *)filePath
{
    [self cancelLookup];
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: loadLocalFile: %@", filePath);
    
    [_availableReleases removeAllObjects];
    /* A file opened from the file manager arrives without the pop-up
     * having been used, yet the pop-up must name where the list came from. */
    [_repositoryPopUp selectItemAtIndex:(NSInteger)[CLMAvailableRepositories() count] + 1];
    
    // Get file info
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSDictionary *attributes = [fileManager attributesOfItemAtPath:filePath error:nil];
    NSNumber *fileSize = [attributes objectForKey:NSFileSize];
    
    NSMutableDictionary *localFile = [NSMutableDictionary dictionary];
    [localFile setObject:[filePath lastPathComponent] forKey:@"name"];
    [localFile setObject:[NSString stringWithFormat:@"file://%@", filePath] forKey:@"url"];
    [localFile setObject:fileSize forKey:@"size"];
    [localFile setObject:NSLocalizedString(@"Local File", @"Version column of an image file on this computer") forKey:@"version"];
    [localFile setObject:@"" forKey:@"htmlURL"];
    [localFile setObject:[NSNumber numberWithBool:NO] forKey:@"prerelease"];
    [localFile setObject:[NSDate date] forKey:@"updatedAt"];
    
    // Format size for display
    long long sizeInBytes = [fileSize longLongValue];
    [localFile setObject:[GSDiskUtilities formatSize:sizeInBytes] forKey:@"sizeFormatted"];
    
    [_availableReleases addObject:localFile];
    [self updateListNames];
    [_releaseArrayController rearrangeObjects];
    
    // Auto-select the file
    [_releaseArrayController setSelectionIndex:0];
    
    // Update navigation buttons to reflect new selection
    [self requestNavigationUpdate];
}

- (void)updateListNames
{
    NSArray *names = CLMImageListNames([_availableReleases valueForKey:@"name"]);
    for (NSUInteger i = 0; i < [names count]; i++) {
        _availableReleases[i][@"listName"] = names[i];
    }
}

- (void)finishLoadingWithAssets:(NSArray *)assets
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: finishLoadingWithAssets: %lu", (unsigned long)[assets count]);
    
    _isLoading = NO;
    [_loadingIndicator stopAnimation:nil];
    
    // Add formatted size to each asset
    for (NSMutableDictionary *asset in assets) {
        NSNumber *size = [asset objectForKey:@"size"];
        [asset setObject:[GSDiskUtilities formatSize:[size longLongValue]] forKey:@"sizeFormatted"];
    }
    
    [_availableReleases addObjectsFromArray:assets];
    [self updateListNames];
    [_releaseArrayController rearrangeObjects];
    [_releaseTableView setHint:NSLocalizedString(@"No Images Available", @"")];
    
    // Force table view to reload its data
    [_releaseTableView reloadData];
    
    // Clear any selection to ensure nothing is pre-selected
    [_releaseTableView deselectAll:nil];
    
    // Ensure navigation buttons reflect the current ability to continue (should be disabled with no selection)
    [self requestNavigationUpdate];
    
}

- (void)failLoadingWithError:(NSError *)error
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: failLoadingWithError: %@", error);

    _isLoading = NO;
    [_loadingIndicator stopAnimation:nil];
    [_releaseTableView setHint:[NSString stringWithFormat:@"%@\n%@",
        NSLocalizedString(@"The list of images could not be loaded.", @""),
        [error localizedDescription]]];
    [_retryButton setHidden:NO];
    [self requestNavigationUpdate];
}

- (void)tableSelectionChanged:(NSNotification *)notification
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: tableSelectionChanged");
    
    NSInteger selectedRow = [_releaseTableView selectedRow];
    
    if (selectedRow >= 0 && selectedRow < (NSInteger)[_availableReleases count]) {
        NSDictionary *selectedRelease = [_availableReleases objectAtIndex:selectedRow];
        
        // Update controller with selection
        _controller.selectedImageURL = [selectedRelease objectForKey:@"url"];
        _controller.selectedImageName = [selectedRelease objectForKey:@"name"];
        _controller.selectedImageSize = [[selectedRelease objectForKey:@"size"] longLongValue];
        
        // Update info labels
        NSDate *updatedAt = [selectedRelease objectForKey:@"updatedAt"];
        if (updatedAt) {
            NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
            [formatter setDateStyle:NSDateFormatterLongStyle];
            [formatter setTimeStyle:NSDateFormatterShortStyle];
            [_dateLabel setStringValue:[NSString stringWithFormat:NSLocalizedString(@"Date: %@", @""), [formatter stringFromDate:updatedAt]]];
        } else {
            [_dateLabel setStringValue:@""];
        }
        
        NSNumber *size = [selectedRelease objectForKey:@"size"];
        [_sizeLabel setStringValue:[NSString stringWithFormat:NSLocalizedString(@"Size: %@ (%lld MB required)", @""),
                                   [GSDiskUtilities formatSize:[size longLongValue]],
                                   [size longLongValue] / (1024 * 1024)]];
    } else {
        // Clear selection
        _controller.selectedImageURL = @"";
        _controller.selectedImageName = @"";
        _controller.selectedImageSize = 0;
        
        [_dateLabel setStringValue:@""];
        [_sizeLabel setStringValue:@""];
    }
    
    // Ask the assistant window to re-evaluate canContinue and update button state
    [self requestNavigationUpdate];
}

#pragma mark - GSAssistantStepProtocol

- (NSString *)stepTitle
{
    return NSLocalizedString(@"Select Live Image", @"");
}

- (NSString *)stepDescription  
{
    return NSLocalizedString(@"Choose a Live image to download and write to the medium", @"");
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: canContinue called");
    NSIndexSet *selectedIndexes = [_releaseTableView selectedRowIndexes];
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: selectedRowIndexes count = %lu", (unsigned long)[selectedIndexes count]);
    if ([selectedIndexes count] == 1) {
        NSInteger selectedRow = [_releaseTableView selectedRow];
        NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: selectedRow = %ld", (long)selectedRow);
        if (selectedRow >= 0 && selectedRow < (NSInteger)[_availableReleases count]) {
            NSDictionary *selectedRelease = [_availableReleases objectAtIndex:selectedRow];
            NSNumber *size = [selectedRelease objectForKey:@"size"];
            NSString *url = [selectedRelease objectForKey:@"url"];
            NSString *name = [selectedRelease objectForKey:@"name"];
            NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: name=%@ url=%@ size=%@", name, url, size);
            // Size may be 0 (unknown) for direct download URLs; the image name
            // check is enough to allow continuing.
            if ([url length] > 0 &&
                [CLMStreamOperation isImageAssetName:name]) {
                NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: canContinue = YES");
                return YES;
            }
        }
    }
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: canContinue = NO");
    return NO;
}

/* An image for another processor is usually picked by mistake, but writing
 * one for another computer is legitimate: ask, with Cancel as the default. */
- (BOOL)stepShouldContinue
{
    NSString *imageArchitecture =
        CLMArchitectureOfImageName(_controller.selectedImageName);
    NSString *machineArchitecture = CLMMachineArchitecture();
    if (!imageArchitecture
        || [imageArchitecture isEqualToString:machineArchitecture]) {
        return YES;
    }

    NSAlert *alert = [NSAlert alertWithMessageText:
                        NSLocalizedString(@"Different Processor Architecture", @"")
                                     defaultButton:NSLocalizedString(@"Cancel", @"")
                                   alternateButton:NSLocalizedString(@"Proceed Anyway", @"")
                                       otherButton:nil
                         informativeTextWithFormat:
        NSLocalizedString(@"This image is for %@ processors, but this computer has a %@ processor. The medium will probably not start this computer.\n\nDo you want to proceed anyway?", @""),
        imageArchitecture, machineArchitecture];
    [alert setIcon:[NSImage imageNamed:@"NSCaution"]];
    return [alert runModal] == NSAlertAlternateReturn;
}

- (void)stepWillAppear
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: stepWillAppear");
    
    // Ensure navigation buttons start with correct state (should be disabled if no selection)
    [self requestNavigationUpdate];
    
    // Load default repository when this step first appears
    if ([_availableReleases count] == 0 && !_isLoading) {
        NSArray *repos = CLMAvailableRepositories();
        if ([repos count] > 0) {
            [self loadReleasesFromURL:[repos objectAtIndex:0]];
        }
    }
}

- (void)stepDidAppear
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: stepDidAppear");
}

- (void)stepWillDisappear
{
    NSDebugLLog(@"gwcomp", @"CLMImageSelectionStep: stepWillDisappear");
}

@end
