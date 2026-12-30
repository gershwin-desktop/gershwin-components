/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// CLMDiskSelectionStep.m
// Create Live Media Assistant - Disk Selection Step
//

#import "CLMDiskSelectionStep.h"
#import <AppearanceMetrics.h>
#import "CLMController.h"
#import <GSDiskUtilities.h>

@implementation CLMDiskSelectionStep

@synthesize controller = _controller;

- (id)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: init");
        _availableDisks = [[NSMutableArray alloc] init];
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: dealloc");
    [self stopRefreshTimer];
}

- (void)setupView
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: setupView");
    
    /* The step view takes all the card leaves below the description; its
     * contents run from edge to edge so they line up with that text. */
    const CGFloat width = 378.0;
    const CGFloat height = 204.0;
    const CGFloat infoHeight = 32.0;
    const CGFloat warningHeight = 48.0;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
    [_stepView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    
    // Info label
    _infoLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, height - infoHeight,
                                                              width, infoHeight)];
    [_infoLabel setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [_infoLabel setStringValue:NSLocalizedString(@"Select the destination disk for the Live medium.", @"")];
    [_infoLabel setBezeled:NO];
    [_infoLabel setDrawsBackground:NO];
    [_infoLabel setEditable:NO];
    [_infoLabel setSelectable:NO];
    [_infoLabel setFont:[NSFont systemFontOfSize:11]];
    [[_infoLabel cell] setWraps:YES];
    [_stepView addSubview:_infoLabel];
    
    // Disk table (compact)
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(
        0, warningHeight + METRICS_SPACE_8,
        width, height - infoHeight - warningHeight - 2 * METRICS_SPACE_8)];
    [scrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHasHorizontalScroller:NO];
    [scrollView setBorderType:NSBezelBorder];
    
    _diskTableView = [[NSTableView alloc] init];
    [_diskTableView setAllowsMultipleSelection:NO];
    [_diskTableView setAllowsEmptySelection:YES];
    
    // Add columns
    NSTableColumn *deviceColumn = [[NSTableColumn alloc] initWithIdentifier:@"deviceName"];
    [[deviceColumn headerCell] setStringValue:NSLocalizedString(@"Device", @"")];
    [deviceColumn setWidth:80];
    [_diskTableView addTableColumn:deviceColumn];
    
    NSTableColumn *descColumn = [[NSTableColumn alloc] initWithIdentifier:@"description"];
    [[descColumn headerCell] setStringValue:NSLocalizedString(@"Description", @"")];
    [descColumn setWidth:180];
    [_diskTableView addTableColumn:descColumn];
    
    NSTableColumn *sizeColumn = [[NSTableColumn alloc] initWithIdentifier:@"sizeFormatted"];
    [[sizeColumn headerCell] setStringValue:NSLocalizedString(@"Size", @"")];
    [sizeColumn setWidth:70];
    [_diskTableView addTableColumn:sizeColumn];
    
    [scrollView setDocumentView:_diskTableView];
    [_stepView addSubview:scrollView];
    
    // Array controller for table data
    _diskArrayController = [[NSArrayController alloc] init];
    [_diskArrayController setContent:_availableDisks];
    
    [deviceColumn bind:@"value" toObject:_diskArrayController withKeyPath:@"arrangedObjects.deviceName" options:nil];
    [descColumn bind:@"value" toObject:_diskArrayController withKeyPath:@"arrangedObjects.description" options:nil];
    [sizeColumn bind:@"value" toObject:_diskArrayController withKeyPath:@"arrangedObjects.sizeFormatted" options:nil];
    
    [_diskTableView bind:@"selectionIndexes" toObject:_diskArrayController withKeyPath:@"selectionIndexes" options:nil];
    
    // Selection change notification
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(tableSelectionChanged:)
                                                 name:NSTableViewSelectionDidChangeNotification
                                               object:_diskTableView];
    
    // Warning label (compact)
    _warningLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, width, warningHeight)];
    [_warningLabel setAutoresizingMask:NSViewWidthSizable];
    [_warningLabel setStringValue:NSLocalizedString(@"WARNING: All data on the selected disk will be permanently erased!\nOnly removable drives are shown for safety.", @"")];
    [_warningLabel setBezeled:NO];
    [_warningLabel setDrawsBackground:NO];
    [_warningLabel setEditable:NO];
    [_warningLabel setSelectable:NO];
    [_warningLabel setFont:[NSFont systemFontOfSize:12]];
    [_warningLabel setTextColor:[NSColor colorWithCalibratedWhite:0.25 alpha:1.0]];
    [[_warningLabel cell] setWraps:YES];
    [_stepView addSubview:_warningLabel];
}

- (void)startRefreshTimer
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: startRefreshTimer");
    [self refreshDiskList];
    
    _refreshTimer = [NSTimer scheduledTimerWithTimeInterval:3.0
                                                     target:self
                                                   selector:@selector(refreshDiskList)
                                                   userInfo:nil
                                                    repeats:YES];
}

- (void)stopRefreshTimer
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: stopRefreshTimer - timer=%@", _refreshTimer);
    if (_refreshTimer) {
        NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: Invalidating and releasing refresh timer");
        [_refreshTimer invalidate];
        _refreshTimer = nil;
        NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: Refresh timer stopped successfully");
    } else {
        NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: No refresh timer to stop");
    }
}

- (void)refreshDiskList
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: refreshDiskList");
    
    NSArray *newDisks = [GSDiskUtilities getAvailableDisks];
    NSMutableArray *filteredDisks = [NSMutableArray array];
    
    long long requiredSize = _controller.selectedImageSize;
    
    for (GSDisk *disk in newDisks) {
        // Only show removable drives and drives large enough
        if (disk.isRemovable && disk.size >= requiredSize) {
            // Add formatted size for display
            NSMutableDictionary *diskInfo = [NSMutableDictionary dictionary];
            [diskInfo setObject:disk.deviceName forKey:@"deviceName"];
            [diskInfo setObject:disk.description forKey:@"description"];
            [diskInfo setObject:[NSNumber numberWithLongLong:disk.size] forKey:@"size"];
            [diskInfo setObject:[GSDiskUtilities formatSize:disk.size] forKey:@"sizeFormatted"];
            [diskInfo setObject:disk.geomName forKey:@"geomName"];
            [diskInfo setObject:[NSNumber numberWithBool:disk.isRemovable] forKey:@"isRemovable"];
            [diskInfo setObject:[NSNumber numberWithBool:disk.isWritable] forKey:@"isWritable"];
            
            [filteredDisks addObject:diskInfo];
        }
    }
    
    // Only update if the list has changed to avoid disrupting selection
    if (![filteredDisks isEqualToArray:_availableDisks]) {
        [_availableDisks removeAllObjects];
        [_availableDisks addObjectsFromArray:filteredDisks];
        [_diskArrayController rearrangeObjects];
    }
    
    // Update info label with disk space requirement
    long long requiredMiB = requiredSize / (1024 * 1024);
    [_infoLabel setStringValue:[NSString stringWithFormat:NSLocalizedString(@"Select the destination disk for the Live medium.\nRequired space: %lld MiB (%@)", @""),
                               requiredMiB, [GSDiskUtilities formatSize:requiredSize]]];
}

- (void)tableSelectionChanged:(NSNotification *)notification
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: tableSelectionChanged");
    
    NSInteger selectedRow = [_diskTableView selectedRow];
    
    if (selectedRow >= 0 && selectedRow < (NSInteger)[_availableDisks count]) {
        NSDictionary *selectedDisk = [_availableDisks objectAtIndex:selectedRow];
        
        // Show confirmation dialog
        NSString *deviceName = [selectedDisk objectForKey:@"deviceName"];
        NSString *description = [selectedDisk objectForKey:@"description"];
        NSString *sizeFormatted = [selectedDisk objectForKey:@"sizeFormatted"];
        
        NSAlert *alert = [NSAlert alertWithMessageText:NSLocalizedString(@"Confirm Disk Selection", @"")
                                        defaultButton:NSLocalizedString(@"Continue", @"")
                                      alternateButton:NSLocalizedString(@"Cancel", @"")
                                          otherButton:nil
                            informativeTextWithFormat:NSLocalizedString(@"This will erase ALL data on:\n\n%@ (%@)\n%@\n\nAre you sure you want to continue?", @""),
                                                      deviceName, sizeFormatted, description];
        
        [alert setIcon:[NSImage imageNamed:@"NSCaution"]];
        
        NSInteger response = [alert runModal];
        if (response == NSAlertDefaultReturn) {
            // User confirmed
            _controller.selectedDiskDevice = deviceName;
            _controller.userAgreedToErase = YES;
            
            NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: User agreed to erase disk %@", deviceName);
            
            // Update navigation buttons to enable Continue
            [self requestNavigationUpdate];
        } else {
            // User cancelled, clear selection
            [_diskTableView deselectAll:nil];
            _controller.selectedDiskDevice = @"";
            _controller.userAgreedToErase = NO;
            
            // Update navigation buttons to disable Continue
            [self requestNavigationUpdate];
        }
    } else {
        // Clear selection
        _controller.selectedDiskDevice = @"";
        _controller.userAgreedToErase = NO;
        
        // Update navigation buttons to disable Continue
        [self requestNavigationUpdate];
    }
}

#pragma mark - GSAssistantStepProtocol

- (NSString *)stepTitle
{
    return NSLocalizedString(@"Select Destination Disk", @"");
}

- (NSString *)stepDescription  
{
    return NSLocalizedString(@"Choose the disk to write the Live image to", @"");
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    return ([_controller.selectedDiskDevice length] > 0 && _controller.userAgreedToErase);
}

- (void)requestNavigationUpdate
{
    NSWindow *window = [[self stepView] window];
    if (!window) {
        window = [NSApp keyWindow];
    }
    NSWindowController *wc = [window windowController];
    if ([wc isKindOfClass:[GSAssistantWindow class]]) {
        NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: requesting navigation button update");
        GSAssistantWindow *assistantWindow = (GSAssistantWindow *)wc;
        [assistantWindow updateNavigationButtons];
    } else {
        NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: could not find GSAssistantWindow to update navigation (wc=%@)", wc);
    }
}

- (void)stepWillAppear
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: stepWillAppear");
    [self startRefreshTimer];
}

- (void)stepDidAppear
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: stepDidAppear");
    // The table has its final width only now that the card has sized it
    [_diskTableView sizeToFit];
}

- (void)stepWillDisappear
{
    NSDebugLLog(@"gwcomp", @"CLMDiskSelectionStep: stepWillDisappear");
    [self stopRefreshTimer];
}

@end
