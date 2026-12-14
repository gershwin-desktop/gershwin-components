/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// DRIImageSelectionStep.m
// Install Devuan Runtime - Image Selection Step
//

#import "DRIImageSelectionStep.h"

@implementation DRIImageSelectionStep

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: init");
        self.stepTitle = NSLocalizedString(@"Select Debian Runtime Image", @"");
        self.stepDescription = NSLocalizedString(@"Choose a runtime image to install", @"");
    }
    return self;
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-missing-super-calls"
- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: dealloc");
    // Release retained subviews
    if (_urlField) { _urlField = nil; }
    if (_prereleaseCheckbox) { _prereleaseCheckbox = nil; }
    if (_refreshButton) { _refreshButton = nil; }
}
#pragma clang diagnostic pop

- (void)stepWillAppear
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: stepWillAppear");
    [super stepWillAppear];
    
    // Check network connectivity
    if (![GSNetworkUtilities checkInternetConnectivity]) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"No Internet Connection", @"")]; 
        [alert setInformativeText:NSLocalizedString(@"An internet connection is required to download runtime images. Please check your network settings and try again.", @"")];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", @"")]; 
        [alert setAlertStyle:NSWarningAlertStyle];
        [alert runModal];
        return;
    }
    
    // Check if Linux runtime already exists
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/compat/debian.img"] ||
        [[NSFileManager defaultManager] fileExistsAtPath:@"/compat/linux"] ||
        [[NSFileManager defaultManager] fileExistsAtPath:@"/compat/ubuntu"]) {
        
        NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: Linux runtime already exists, showing alert");
        
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:NSLocalizedString(@"Linux Runtime Already Installed", @"")]; 
        [alert setInformativeText:NSLocalizedString(@"A Linux Runtime is already installed. Remove the existing one from /compat if you would like to install another one.", @"")];
        [alert runModal];
        return;
    }
    
    // Start loading items (the base class will trigger loadItems)
    [self loadItems];
}

- (void)stepDidAppear
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: stepDidAppear");
}

#pragma mark - Action Methods

- (void)urlFieldChanged:(id)sender
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: URL field changed");
    // Clear table selection when custom URL is entered
    if ([_urlField stringValue].length > 0) {
        _selectedImageURL = nil;
        [self selectItemAtIndex:-1]; // Use base class method to clear selection
    }
}

- (void)refreshButtonClicked:(id)sender
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: refresh button clicked");
    [self refreshItems]; // Use base class method
}

- (void)prereleaseCheckboxChanged:(id)sender
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: prerelease checkbox changed");
    [self refreshItems]; // Use base class method
}

- (void)loadItems
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: loadItems (called by base class)");
    
    // Clear existing items
    [self.items removeAllObjects];
    
    // Check network connectivity first
    if (![GSNetworkUtilities checkInternetConnectivity]) {
        NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: No internet connectivity, using fallback data");
        // Could add fallback data here if needed
        return;
    }
    
    BOOL includePrereleases = (_prereleaseCheckbox && [_prereleaseCheckbox state] == NSOnState);
    
    // Use framework GitHub API
    NSArray *releases = [DRIGitHubAPI fetchReleasesFromRepository:@"helloSystem" name:@"LinuxRuntime" includePrereleases:includePrereleases];
    NSArray *imageAssets = [DRIGitHubAPI extractImageAssetsFromReleases:releases 
                                               includePrereleases:includePrereleases];
    
    // Add assets to items array
    for (NSDictionary *asset in imageAssets) {
        NSMutableDictionary *item = [asset mutableCopy];
        
        // Add formatted date
        NSDate *date = [asset objectForKey:@"updatedAt"]; 
        if (date) {
            NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
            [formatter setDateStyle:NSDateFormatterShortStyle];
            [formatter setTimeStyle:NSDateFormatterNoStyle];
            [item setObject:[formatter stringFromDate:date] forKey:@"dateFormatted"]; 
        } else {
            [item setObject:NSLocalizedString(@"Unknown", @"") forKey:@"dateFormatted"]; 
        }
        
        [self.items addObject:item];
    }
    
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: loaded %lu items", (unsigned long)self.items.count);
    
    // Refresh the table view
    [self.arrayController rearrangeObjects];
}

- (void)selectionDidChange
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: selectionDidChange");
    
    if (self.selectedItem) {
        NSDictionary *imageInfo = (NSDictionary *)self.selectedItem;
        _selectedImageURL = imageInfo[@"url"]; 
        NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: selected image: %@", _selectedImageURL);
        
        // Clear custom URL when selecting from table
        [_urlField setStringValue:@""];
    } else {
        _selectedImageURL = nil;
    }
}

#pragma mark - Public Methods

- (NSString *)getSelectedImageURL
{
    NSString *customURL = [[_urlField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([customURL length] > 0 && [customURL hasPrefix:@"http"]) {
        return customURL;
    }
    return _selectedImageURL;
}

- (long long)getSelectedImageSize
{
    NSString *customURL = [[_urlField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([customURL length] > 0 && [customURL hasPrefix:@"http"]) {
        return 500000000; // Default 500MB for custom URLs
    }
    
    if (self.selectedItem) {
        NSDictionary *imageInfo = (NSDictionary *)self.selectedItem;
        return [imageInfo[@"size"] longLongValue];
    }
    
    return 0;
}

- (NSString *)getSelectedImageName
{
    NSString *customURL = [[_urlField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([customURL length] > 0 && [customURL hasPrefix:@"http"]) {
        return [[customURL lastPathComponent] stringByDeletingPathExtension];
    }
    
    if (self.selectedItem) {
        NSDictionary *imageInfo = (NSDictionary *)self.selectedItem;
        return imageInfo[@"name"]; 
    }
    
    return NSLocalizedString(@"Unknown", @"");
}

- (void)setupTableColumns
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: setupTableColumns");
    [self addTableColumn:@"name" title:NSLocalizedString(@"Name", @"") width:200 keyPath:@"name"]; 
    [self addTableColumn:@"sizeFormatted" title:NSLocalizedString(@"Size", @"") width:80 keyPath:@"sizeFormatted"]; 
    [self addTableColumn:@"dateFormatted" title:NSLocalizedString(@"Date", @"") width:120 keyPath:@"dateFormatted"]; 
}

- (void)setupAdditionalViews:(NSView *)containerView
{
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: setupAdditionalViews");
    
    // Ensure the table fits inside the installer card (354x204). Use standard margins.
    NSScrollView *scrollView = [self.tableView enclosingScrollView];
    if (scrollView) {
        // Table area below the controls with standard spacing
        NSRect tableFrame = NSMakeRect(24, 24, 306, 126);
        [scrollView setFrame:tableFrame];
    }
    
    // Custom URL section (top row) with standard spacing
    NSTextField *urlLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(24, 172, 70, 16)];
    [urlLabel setStringValue:NSLocalizedString(@"Custom URL:", @"")]; 
    [urlLabel setBezeled:NO];
    [urlLabel setDrawsBackground:NO];
    [urlLabel setEditable:NO];
    [urlLabel setSelectable:NO];
    [containerView addSubview:urlLabel];
    
    _urlField = [[NSTextField alloc] initWithFrame:NSMakeRect(100, 170, 172, 20)];
    [_urlField setStringValue:@""]; 
    [_urlField setPlaceholderString:@"https://github.com/user/repo/releases/download/tag/file.img"]; 
    [_urlField setTarget:self];
    [_urlField setAction:@selector(urlFieldChanged:)];
    [containerView addSubview:_urlField];
    
    // Refresh button (top-right) with standard spacing from right edge
    _refreshButton = [[NSButton alloc] initWithFrame:NSMakeRect(254, 168, 64, 24)];
    [_refreshButton setTitle:NSLocalizedString(@"Refresh", @"")]; 
    [_refreshButton setTarget:self];
    [_refreshButton setAction:@selector(refreshButtonClicked:)];
    [containerView addSubview:_refreshButton];
    
    // Prerelease checkbox (second row) with standard spacing
    _prereleaseCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(24, 146, 200, 18)];
    [_prereleaseCheckbox setButtonType:NSSwitchButton];
    [_prereleaseCheckbox setTitle:NSLocalizedString(@"Show pre-release builds", @"")]; 
    [_prereleaseCheckbox setTarget:self];
    [_prereleaseCheckbox setAction:@selector(prereleaseCheckboxChanged:)];
    [containerView addSubview:_prereleaseCheckbox];
    
    // Omit extra section title to conserve vertical space; the table below lists available images.
}

#pragma mark - GSAssistantStepProtocol overrides

- (BOOL)canContinue
{
    // Can continue if either a GitHub release is selected or custom URL is provided
    NSString *customURL = [[_urlField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL hasSelectedImage = (self.selectedItem != nil);
    BOOL hasCustomURL = ([customURL length] > 0 && [customURL hasPrefix:@"http"]);
    BOOL canContinue = hasSelectedImage || hasCustomURL;
    
    NSDebugLLog(@"gwcomp", @"DRIImageSelectionStep: canContinue called - selectedItem=%@ customURL='%@' result=%@", 
          self.selectedItem ? @"YES" : @"NO", customURL, canContinue ? @"YES" : @"NO");
    
    return canContinue;
}

@end
