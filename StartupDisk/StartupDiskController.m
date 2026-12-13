/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "StartupDiskController.h"
#import "AppearanceMetrics.h"

// Global timer for boot order changes
NSDate *bootOrderChangedTime = nil;

/* sudo is not in the base system of the BSDs, so its location depends on
   who installed it: /usr/bin on Linux, /usr/local/bin for FreeBSD and NextBSD
   packages and OpenBSD ports, /usr/pkg/bin for pkgsrc.  Only these fixed
   directories are trusted because a $PATH lookup would let the environment
   choose which binary receives the askpass credentials. */
static NSString *StartupDiskSudoPath(NSString **error)
{
    NSArray *directories = [NSArray arrayWithObjects:
                            @"/usr/bin", @"/usr/local/bin", @"/usr/pkg/bin", nil];
    NSFileManager *fileManager = [NSFileManager defaultManager];
    for (NSString *directory in directories) {
        NSString *path = [directory stringByAppendingPathComponent:@"sudo"];
        if ([fileManager isExecutableFileAtPath:path]) {
            return path;
        }
    }
    if (error) {
        *error = [NSString stringWithFormat:
                  PPLocalizedStringForClass(@"No executable sudo was found in %@. Install sudo to change the startup disk.", [StartupDiskController class]),
                  [directories componentsJoinedByString:@", "]];
    }
    return nil;
}

/* efibootmgr lives in sbin on most systems; only fixed directories are
   searched, as for sudo above. */
static NSString *StartupDiskEfibootmgrPath(void)
{
    NSArray *directories = [NSArray arrayWithObjects:
                            @"/usr/sbin", @"/usr/bin", @"/sbin",
                            @"/usr/local/sbin", @"/usr/local/bin", nil];
    NSFileManager *fileManager = [NSFileManager defaultManager];
    for (NSString *directory in directories) {
        NSString *path = [directory stringByAppendingPathComponent:@"efibootmgr"];
        if ([fileManager isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

// Custom cell class for displaying icons with text
@interface BootEntryCell : NSTextFieldCell
{
    NSImage *cellImage;
}
- (void)setImage:(NSImage *)image;
- (NSImage *)image;
@end

@implementation BootEntryCell

- (id)init
{
    self = [super init];
    if (self) {
        cellImage = nil;
    }
    return self;
}

- (void)setImage:(NSImage *)image
{
    if (cellImage != image) {
        [cellImage release];
        cellImage = [image retain];
    }
}

- (NSImage *)image
{
    return cellImage;
}

- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView
{
    // First draw the background for selection if needed
    if ([self isHighlighted]) {
        [[NSColor selectedControlColor] set];
        NSRectFill(cellFrame);
    }
    
    // Calculate image and text rects
    NSRect imageRect = cellFrame;
    NSRect textRect = cellFrame;
    
    if (cellImage) {
        // 16px icon, HIG 8px gap between a control and its text label.
        imageRect.size.width = 16;
        imageRect.size.height = 16;
        imageRect.origin.y += (cellFrame.size.height - 16) / 2; // Center vertically
        imageRect.origin.x += METRICS_SPACE_8 / 2;              // 4px left margin
        
        // Adjust text rect to start after the icon + gap.
        const CGFloat textInset = 16 + METRICS_SPACE_8;
        textRect.origin.x += textInset;
        textRect.size.width -= textInset;
        
        // Draw the image
        [cellImage drawInRect:imageRect 
                     fromRect:NSZeroRect 
                    operation:NSCompositeSourceOver 
                     fraction:1.0
                respectFlipped:YES
                         hints:nil];
    }
    
    // Draw the text in the remaining space
    NSString *stringValue = [self stringValue];
    if (stringValue && [stringValue length] > 0) {
        NSColor *textColor = [self isHighlighted] ? [NSColor selectedControlTextColor] : [NSColor controlTextColor];
        
        NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
                                   [self font], NSFontAttributeName,
                                   textColor, NSForegroundColorAttributeName,
                                   nil];
        
        // Center the text vertically
        NSSize textSize = [stringValue sizeWithAttributes:attributes];
        textRect.origin.y += (textRect.size.height - textSize.height) / 2;
        textRect.size.height = textSize.height;
        
        [stringValue drawInRect:textRect withAttributes:attributes];
    }
}

- (id)copyWithZone:(NSZone *)zone
{
    BootEntryCell *copy = [super copyWithZone:zone];
    copy->cellImage = [cellImage retain];
    return copy;
}

- (void)dealloc
{
    [cellImage release];
    [super dealloc];
}

@end

// Custom table view class for easier dragging
@implementation EasyDragTableView

- (void)mouseDown:(NSEvent *)theEvent
{
    NSPoint point = [self convertPoint:[theEvent locationInWindow] fromView:nil];
    NSInteger row = [self rowAtPoint:point];
    
    if (row >= 0) {
        isDragging = NO;
        dragStartPoint = point;
        
        // Select the row first
        [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        
        // Start tracking mouse movement immediately
        NSEvent *nextEvent;
        while ((nextEvent = [[self window] nextEventMatchingMask:NSLeftMouseDraggedMask | NSLeftMouseUpMask])) {
            if ([nextEvent type] == NSLeftMouseUp) {
                // Mouse released without dragging
                break;
            } else if ([nextEvent type] == NSLeftMouseDragged) {
                // Start drag immediately on any movement (no threshold)
                if (!isDragging) {
                    isDragging = YES;
                    
                    // Create drag pasteboard
                    NSPasteboard *pboard = [NSPasteboard pasteboardWithName:NSDragPboard];
                    NSIndexSet *rowIndexes = [NSIndexSet indexSetWithIndex:row];
                    
                    if ([self writeRowsWithIndexes:rowIndexes toPasteboard:pboard]) {
                        NSRect dragRect = [self rectOfRow:row];
                        dragRect.origin = dragStartPoint;
                        dragRect.size.width = 16;
                        dragRect.size.height = 16;
                        
                        // Create a simple drag image
                        NSImage *dragImage = [[NSImage alloc] initWithSize:dragRect.size];
                        [dragImage lockFocus];
                        [[NSColor systemBlueColor] set];
                        NSRectFill(NSMakeRect(0, 0, dragRect.size.width, dragRect.size.height));
                        [dragImage unlockFocus];
                        
                        [self dragImage:dragImage
                                     at:dragRect.origin
                                 offset:NSZeroSize
                                  event:theEvent
                             pasteboard:pboard
                                 source:self
                              slideBack:YES];
                        
                        [dragImage release];
                        return;
                    }
                }
            }
        }
    }
    
    [super mouseDown:theEvent];
}

- (BOOL)writeRowsWithIndexes:(NSIndexSet *)rowIndexes toPasteboard:(NSPasteboard *)pboard
{
    // Delegate to the data source
    if ([[self dataSource] respondsToSelector:@selector(tableView:writeRowsWithIndexes:toPasteboard:)]) {
        return [(id)[self dataSource] tableView:self writeRowsWithIndexes:rowIndexes toPasteboard:pboard];
    }
    return NO;
}

@end

@implementation StartupDiskController

- (id)init
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: init called");
    self = [super init];
    if (self) {
        bootEntries = [[NSMutableArray alloc] init];
        bootOrderChanged = NO;
        isFetching = NO;
        helperLock = [[NSLock alloc] init];
        
        // Initialize helper process variables
        helperTask = nil;
        helperInput = nil;
        helperOutput = nil;
        helperInputHandle = nil;
        helperOutputHandle = nil;
        
        NSDebugLLog(@"gwcomp", @"StartupDiskController: init completed successfully");
        NSDebugLLog(@"gwcomp", @"StartupDiskController: bootEntries = %@", bootEntries);
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: init failed - super init returned nil");
    }
    return self;
}

- (void)setMainView:(NSView *)view
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: setMainView called with view = %@", view);
    if (view) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: view frame = %@", NSStringFromRect([view frame]));
        NSDebugLLog(@"gwcomp", @"StartupDiskController: view bounds = %@", NSStringFromRect([view bounds]));
        NSDebugLLog(@"gwcomp", @"StartupDiskController: view subviews count = %lu", (unsigned long)[[view subviews] count]);
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: WARNING - view is nil!");
        return;
    }
    
    mainView = view;
    if ([view respondsToSelector:@selector(setLayoutOwner:)]) {
        [view performSelector:@selector(setLayoutOwner:) withObject:self];
    }
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Set mainView, about to call setupUI");
    [self setupUI];
    NSDebugLLog(@"gwcomp", @"StartupDiskController: setMainView completed");
}

- (void)setupUI
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: setupUI called");
    
    if (!mainView) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: ERROR - mainView is nil in setupUI!");
        return;
    }
    
    NSRect frame = [mainView frame];
    NSDebugLLog(@"gwcomp", @"StartupDiskController: mainView frame in setupUI = %@", NSStringFromRect(frame));
    
    // Title label
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Creating title label");
    titleLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [titleLabel setStringValue:PPLocalizedString(@"Drag the startup disks into the order the computer tries them in.")];
    [titleLabel setBezeled:NO];
    [titleLabel setDrawsBackground:NO];
    [titleLabel setEditable:NO];
    [titleLabel setSelectable:NO];
    [titleLabel setFont:[NSFont systemFontOfSize:13]];
    [mainView addSubview:titleLabel];
    
    // Instruction label
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Creating instruction label");
    instructionLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [instructionLabel setStringValue:PPLocalizedString(@"The computer starts up from the first one.")];
    [instructionLabel setBezeled:NO];
    [instructionLabel setDrawsBackground:NO];
    [instructionLabel setEditable:NO];
    [instructionLabel setSelectable:NO];
    [instructionLabel setFont:[NSFont systemFontOfSize:11]];
    [instructionLabel setTextColor:[NSColor secondaryLabelColor]];
    [mainView addSubview:instructionLabel];
    
    // Scroll view and table view for boot entries
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Creating scroll view and table view");
    scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHasHorizontalScroller:NO];
    [scrollView setBorderType:NSBezelBorder];
    
    NSRect tableFrame = NSMakeRect(0, 0, 100, 100);
    tableView = [[EasyDragTableView alloc] initWithFrame:tableFrame];
    [tableView setDataSource:self];
    [tableView setDelegate:self];
    [tableView setRowHeight:22];
    [tableView setIntercellSpacing:NSMakeSize(0, 1)];
    [tableView setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleRegular];
    
    // Enable drag and drop
    [tableView registerForDraggedTypes:[NSArray arrayWithObject:@"BootEntryType"]];
    [tableView setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    
    // Add a single column
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"BootEntry"];
    [column setTitle:PPLocalizedString(@"Startup Disks")];
    [column setWidth:tableFrame.size.width - 20];
    [column setResizingMask:NSTableColumnAutoresizingMask];
    
    // Set up a custom data cell that supports both image and text
    BootEntryCell *dataCell = [[BootEntryCell alloc] init];
    [column setDataCell:dataCell];
    [dataCell release];
    
    [tableView addTableColumn:column];
    [column release];
    
    [scrollView setDocumentView:tableView];
    [mainView addSubview:scrollView];
    
    // Restart button
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Creating restart button");
    restartButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [restartButton setTitle:PPLocalizedString(@"Restart...")];
    [restartButton setBezelStyle:NSRoundedBezelStyle];
    [restartButton setTarget:self];
    [restartButton setAction:@selector(restartClicked:)];
    [restartButton setEnabled:NO];
    [mainView addSubview:restartButton];

    showDisksButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [showDisksButton setTitle:PPLocalizedString(@"Show Disks...")];
    [showDisksButton setBezelStyle:NSRoundedBezelStyle];
    [showDisksButton setTarget:self];
    [showDisksButton setAction:@selector(showDisksClicked:)];
    [showDisksButton setHidden:YES];
    [mainView addSubview:showDisksButton];
    
    [self relayoutWithWidth:NSWidth(frame)];
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: setupUI completed - mainView now has %lu subviews", (unsigned long)[[mainView subviews] count]);
}

/* Lay out the pane against the actual view size (HIG metrics): 24px side
   margins, 15px top, 20px bottom.  Title and instruction at the top, the
   boot-entry table filling the space above the button row, and the Restart
   button bottom-anchored on the right. */
- (void)relayoutWithWidth:(CGFloat)width
{
    NSRect bounds = [mainView bounds];
    CGFloat w = (width > 0) ? width : NSWidth(bounds);
    CGFloat h = NSHeight(bounds);
    if (h <= 0) h = 400;
    
    const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;      /* 24 */
    const CGFloat topMargin = METRICS_CONTENT_TOP_MARGIN;  /* 15 */
    const CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;  /* 20 */
    const CGFloat space8 = METRICS_SPACE_8;
    const CGFloat space12 = METRICS_SPACE_12;
    const CGFloat labelH = 18;
    const CGFloat buttonH = METRICS_BUTTON_HEIGHT;          /* 20 */
    const CGFloat buttonW = METRICS_BUTTON_MIN_WIDTH;       /* 100 */
    
    CGFloat y = h - topMargin - labelH;
    [titleLabel setFrame:NSMakeRect(side, y, w - 2 * side, labelH)];
    
    y -= labelH + space8;
    [instructionLabel setFrame:NSMakeRect(side, y, w - 2 * side, labelH)];
    
    // Table fills the space between the instruction label and the button
    // row, with the HIG 8px gap below the label.
    CGFloat buttonY = bottom;
    CGFloat tableY = buttonY + buttonH + space12;
    CGFloat tableH = y - space8 - tableY;
    if (tableH < 60) tableH = 60;
    [scrollView setFrame:NSMakeRect(side, tableY, w - 2 * side, tableH)];
    
    [restartButton setFrame:NSMakeRect(w - side - buttonW, buttonY, buttonW, buttonH)];
    [showDisksButton setFrame:NSMakeRect(side, buttonY, buttonW, buttonH)];
    
    // Make the table column track the scroll view width (leave 20px for the
    // vertical scroller, per METRICS_SCROLLBAR_WIDTH 11 + margin).
    if ([tableView tableColumns] && [[tableView tableColumns] count] > 0) {
        NSTableColumn *col = [[tableView tableColumns] objectAtIndex:0];
        [col setWidth:NSWidth([scrollView frame]) - 20];
    }
}

- (void)refreshBootEntries
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: refreshBootEntries called");
    
    /* Skip if a fetch is already in flight.  didSelect and the 5s refresh
       timer can both fire refreshBootEntries; without this guard multiple
       background threads would read the helper's output pipe concurrently
       and corrupt it (fragmented READY/RESULT lines). */
    if (isFetching) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: fetch already in progress, skipping");
        return;
    }

    // Don't refresh if the user has made changes that haven't been applied yet
    // But add a safety mechanism - if bootOrderChanged has been true for too long, reset it
    static NSDate *localBootOrderChangedTime = nil;
    if (bootOrderChanged) {
        if (!localBootOrderChangedTime) {
            localBootOrderChangedTime = [[NSDate date] retain];
        }
        
        // If it's been more than 10 seconds since the flag was set, reset it
        if ([[NSDate date] timeIntervalSinceDate:localBootOrderChangedTime] > 10.0) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: bootOrderChanged flag stuck for >10 seconds, resetting");
            bootOrderChanged = NO;
            [localBootOrderChangedTime release];
            localBootOrderChangedTime = nil;
        } else {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: Skipping refresh because boot order has changed");
            return;
        }
    } else {
        // Reset the timer when bootOrderChanged becomes NO
        if (localBootOrderChangedTime) {
            [localBootOrderChangedTime release];
            localBootOrderChangedTime = nil;
        }
    }
    
    [bootEntries removeAllObjects];
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Cleared bootEntries array");
    
    /* Set only once a fetch really starts: only handleBootEntriesResult:
       clears it, so setting it before the pending-reorder early return above
       would block every later refresh, including those of re-selections. */
    isFetching = YES;

    // Run efibootmgr in a background thread to avoid blocking the UI
    [NSThread detachNewThreadSelector:@selector(fetchBootEntriesInBackground)
                             toTarget:self 
                           withObject:nil];
}

/* Reading the entries needs no root where the firmware variables are
   readable (Linux), so the password is asked for only when a change is
   applied, or when the user asks to see entries only root can read. */
- (NSDictionary *)listBootEntriesDirectly
{
    NSString *tool = StartupDiskEfibootmgrPath();
    if (tool == nil) {
        return [NSDictionary dictionaryWithObjectsAndKeys:
                [NSNumber numberWithBool:NO], @"success",
                @"", @"output",
                @"missing", @"reason", nil];
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSPipe *pipe = [NSPipe pipe];
    [task setLaunchPath:tool];
    [task setStandardOutput:pipe];
    [task setStandardError:pipe];
    NSData *data = nil;
    @try {
        [task launch];
        data = [[pipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
    } @catch (NSException *exception) {
        return [NSDictionary dictionaryWithObjectsAndKeys:
                [NSNumber numberWithBool:NO], @"success",
                @"", @"output",
                [exception reason], @"error", nil];
    }
    NSString *output = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    BOOL success = [task terminationStatus] == 0;
    return [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithBool:success], @"success",
            success ? output : @"", @"output",
            success ? @"" : output, @"error", nil];
}

- (void)fetchBootEntriesInBackground
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    if (!listsThroughHelper) {
        [self performSelectorOnMainThread:@selector(handleBootEntriesResult:)
                               withObject:[self listBootEntriesDirectly]
                            waitUntilDone:NO];
        [pool release];
        return;
    }

    // Start the helper process if not already running
    if (![self startHelperProcess]) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Failed to start helper process");
        [self performSelectorOnMainThread:@selector(handleBootEntriesResult:) 
                               withObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                          [NSNumber numberWithBool:NO], @"success",
                                          @"", @"output", 
                                          PPLocalizedString(@"Failed to start helper process"), @"error",
                                          nil]
                            waitUntilDone:NO];
        [pool release];
        return;
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Sending list command to helper");
    NSString *response = nil;
    NSString *error = nil;
    BOOL success = [self sendHelperCommand:@"list" withResponse:&response withError:&error];
    
    // Update UI on main thread
    [self performSelectorOnMainThread:@selector(handleBootEntriesResult:) 
                           withObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                      [NSNumber numberWithBool:success], @"success",
                                      response ? response : @"", @"output", 
                                      error ? error : @"", @"error",
                                      nil]
                        waitUntilDone:NO];
    
    [pool release];
}
- (void)handleBootEntriesResult:(NSDictionary *)resultDict
{
    isFetching = NO;
    
    // Safely extract values with null checks
    if (!resultDict) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: handleBootEntriesResult called with nil resultDict");
        [self updateBootEntriesDisplay];
        return;
    }
    
    NSNumber *successNum = [resultDict objectForKey:@"success"];
    BOOL success = successNum ? [successNum boolValue] : NO;
    NSString *output = [resultDict objectForKey:@"output"];
    NSString *errorOutput = [resultDict objectForKey:@"error"];
    
    // Ensure we have valid strings
    if (!output) output = @"";
    if (!errorOutput) errorOutput = @"";
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: handleBootEntriesResult - success: %@, output length: %lu, error length: %lu", 
          success ? @"YES" : @"NO", 
          (unsigned long)[output length],
          (unsigned long)[errorOutput length]);
    
    if (!success) {
        // Stop the timer if the helper is not running
        if (bootOrderChangedTime) {
            [bootOrderChangedTime release];
            bootOrderChangedTime = nil;
        }
        NSDebugLLog(@"gwcomp", @"StartupDiskController: efibootmgr failed: %@", errorOutput);
        
        /* Said in the pane rather than in an alert: most of these are the
           lasting state of the computer, and the list refreshes every few
           seconds. */
        NSString *detailedError = [errorOutput stringByTrimmingCharactersInSet:
                                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        needsPassword = NO;
        if ([[resultDict objectForKey:@"reason"] isEqualToString:@"missing"]) {
            [self setStateMessage:PPLocalizedString(@"The efibootmgr tool is not installed, so the startup disks cannot be listed.")];
        } else if ([detailedError rangeOfString:@"not supported" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            [self setStateMessage:PPLocalizedString(@"This computer did not start up with EFI, so its startup disk cannot be chosen here.")];
        } else if ([detailedError rangeOfString:@"root"].location != NSNotFound ||
                   [detailedError rangeOfString:@"Permission denied"].location != NSNotFound ||
                   [detailedError rangeOfString:@"Operation not permitted"].location != NSNotFound) {
            needsPassword = YES;
            [self setStateMessage:PPLocalizedString(@"Your administrator password is needed to read the startup disks.")];
        } else if ([detailedError length] > 0) {
            [self setStateMessage:[NSString stringWithFormat:PPLocalizedString(@"The startup disks could not be read: %@"), detailedError]];
        } else {
            [self setStateMessage:PPLocalizedString(@"The startup disks could not be read.")];
        }
        [self updateBootEntriesDisplay];
        return;
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: efibootmgr succeeded, parsing output");
        needsPassword = NO;
        [self setStateMessage:nil];
        NSDebugLLog(@"gwcomp", @"StartupDiskController: efibootmgr output length = %lu", (unsigned long)[output length]);
        
        if ([output length] > 0) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: efibootmgr stdout: %@", output);
        }
        
        // Parse efibootmgr output
        NSArray *lines = [output componentsSeparatedByString:@"\n"];
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Split output into %lu lines", (unsigned long)[lines count]);
        
        int lineIndex = 0;
        for (NSString *line in lines) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: Processing line %d: %@", lineIndex++, line);
            
            // Look for lines containing "Boot" followed by 4 digits and an asterisk
            // This handles formats like "+Boot0000*" and " Boot2001*"
            NSString *trimmedLine = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSRange bootRange = [trimmedLine rangeOfString:@"Boot"];
            
            if (bootRange.location != NSNotFound && [trimmedLine containsString:@"*"]) {
                NSDebugLLog(@"gwcomp", @"StartupDiskController: Found boot entry line: %@", line);
                
                // Find the position of "Boot" in the trimmed line
                NSString *bootPart = [trimmedLine substringFromIndex:bootRange.location];
                NSRange asteriskRange = [bootPart rangeOfString:@"*"];
                
                if (asteriskRange.location != NSNotFound && asteriskRange.location >= 8) { // "Boot" + 4 digits = 8 chars minimum
                    // Extract boot number (4 digits after "Boot")
                    NSString *bootNum = [bootPart substringWithRange:NSMakeRange(4, 4)];
                    NSString *description = [[bootPart substringFromIndex:asteriskRange.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    
                    NSDebugLLog(@"gwcomp", @"StartupDiskController: Extracted bootNum = %@, raw description = %@", bootNum, description);
                    
                    // Clean up description to remove device path info
                    NSRange hdRange = [description rangeOfString:@" HD("];
                    if (hdRange.location != NSNotFound) {
                        description = [description substringToIndex:hdRange.location];
                    }
                    NSRange pciRange = [description rangeOfString:@" PciRoot("];
                    if (pciRange.location != NSNotFound) {
                        description = [description substringToIndex:pciRange.location];
                    }
                    
                    // Further clean up common patterns
                    if ([description hasPrefix:@"EFI "]) {
                        description = [description substringFromIndex:4]; // Remove "EFI " prefix
                    }
                    description = [description stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    
                    // Skip empty descriptions
                    if ([description length] > 0) {
                        NSDebugLLog(@"gwcomp", @"StartupDiskController: Cleaned description = %@", description);
                        
                        NSDictionary *entry = [NSDictionary dictionaryWithObjectsAndKeys:
                                             bootNum, @"bootnum",
                                             description, @"description",
                                             [NSNumber numberWithBool:YES], @"active",
                                             nil];
                        [bootEntries addObject:entry];
                        NSDebugLLog(@"gwcomp", @"StartupDiskController: Added boot entry: %@", entry);
                    } else {
                        NSDebugLLog(@"gwcomp", @"StartupDiskController: Skipping entry with empty description");
                    }
                }
            }
        }
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: bootEntries now contains %lu entries", (unsigned long)[bootEntries count]);
    for (int i = 0; i < [bootEntries count]; i++) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: bootEntries[%d] = %@", i, [bootEntries objectAtIndex:i]);
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: About to call updateBootEntriesDisplay");
    [self updateBootEntriesDisplay];
    NSDebugLLog(@"gwcomp", @"StartupDiskController: refreshBootEntries completed");
}

- (void)setStateMessage:(NSString *)message
{
    [stateMessage release];
    stateMessage = [message copy];
}

- (void)showDisksClicked:(id)sender
{
    listsThroughHelper = YES;
    [self refreshBootEntries];
}

- (void)updateBootEntriesDisplay
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: updateBootEntriesDisplay called");
    NSDebugLLog(@"gwcomp", @"StartupDiskController: bootEntries count = %lu", (unsigned long)[bootEntries count]);
    
    if (!tableView) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: ERROR - tableView is nil!");
        return;
    }
    
    // Reload the table data
    [tableView reloadData];
    
    // Update the instruction label based on whether we have entries
    if ([bootEntries count] > 0) {
        NSDictionary *firstEntry = [bootEntries objectAtIndex:0];
        NSString *description = [firstEntry objectForKey:@"description"];
        [instructionLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"The computer starts up from %@."), description]];
    } else if (stateMessage != nil) {
        [instructionLabel setStringValue:stateMessage];
    } else {
        [instructionLabel setStringValue:PPLocalizedString(@"No startup disks were found.")];
    }
    [restartButton setEnabled:[bootEntries count] > 0];
    [showDisksButton setHidden:!needsPassword];
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: updateBootEntriesDisplay completed");
}

- (void)applyBootOrder:(id)sender
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: applyBootOrder called");
    
    if ([bootEntries count] == 0) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"No Boot Entries")];
        [alert setInformativeText:PPLocalizedString(@"There are no boot entries to configure.")];
        [alert addButtonWithTitle:@"OK"];
        [alert setAlertStyle:NSInformationalAlertStyle];
        [alert runModal];
        [alert release];
        return;
    }
    
    // Build the new boot order from the current bootEntries array
    NSMutableArray *bootOrder = [NSMutableArray array];
    for (NSDictionary *entry in bootEntries) {
        NSString *bootnum = [entry objectForKey:@"bootnum"];
        if (bootnum) {
            [bootOrder addObject:bootnum];
        }
    }
    
    if ([bootOrder count] == 0) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"Invalid Boot Entries")];
        [alert setInformativeText:PPLocalizedString(@"No valid boot numbers found in the boot entries.")];
        [alert addButtonWithTitle:@"OK"];
        [alert setAlertStyle:NSWarningAlertStyle];
        [alert runModal];
        [alert release];
        return;
    }
    
    // Create the boot order command
    NSString *bootOrderString = [bootOrder componentsJoinedByString:@","];
    NSString *command = [NSString stringWithFormat:@"set_boot_order %@", bootOrderString];
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Setting boot order: %@", bootOrderString);
    
    // Run in background thread
    [NSThread detachNewThreadSelector:@selector(applyBootOrderInBackground:) 
                             toTarget:self 
                           withObject:command];
}

- (void)applyBootOrderInBackground:(NSString *)command
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    
    // Start the helper process if not already running
    if (![self startHelperProcess]) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Failed to start helper process for boot order");
        [self performSelectorOnMainThread:@selector(handleApplyBootOrderResult:) 
                               withObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                          [NSNumber numberWithBool:NO], @"success",
                                          PPLocalizedString(@"Failed to start helper process"), @"error",
                                          nil]
                            waitUntilDone:NO];
        [pool release];
        return;
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Sending boot order command to helper: %@", command);
    NSString *response = nil;
    NSString *error = nil;
    BOOL success = [self sendHelperCommand:command withResponse:&response withError:&error];
    
    // Update UI on main thread
    [self performSelectorOnMainThread:@selector(handleApplyBootOrderResult:) 
                           withObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                      [NSNumber numberWithBool:success], @"success",
                                      response ? response : @"", @"output", 
                                      error ? error : @"", @"error",
                                      nil]
                        waitUntilDone:NO];
    
    [pool release];
}

- (void)handleApplyBootOrderResult:(NSDictionary *)resultDict
{
    BOOL success = [[resultDict objectForKey:@"success"] boolValue];
    NSString *errorOutput = [resultDict objectForKey:@"error"];
    
    if (success) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Boot order applied successfully");
        bootOrderChanged = NO;
        /* The line above the list names the new first disk; an alert after
           every drag would only repeat it. */
        [self updateBootEntriesDisplay];
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Failed to apply boot order: %@", errorOutput);
        
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"The Startup Order Was Not Changed")];
        [alert setInformativeText:[errorOutput length] > 0 ? errorOutput : PPLocalizedString(@"efibootmgr reported an error.")];
        [alert addButtonWithTitle:@"OK"];
        [alert setAlertStyle:NSCriticalAlertStyle];
        [alert runModal];
        [alert release];
    }
}

- (void)showBootErrorAlert:(NSDictionary *)alertInfo
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[alertInfo objectForKey:@"title"]];
    [alert setInformativeText:[alertInfo objectForKey:@"message"]];
    [alert addButtonWithTitle:@"OK"];
    [alert setAlertStyle:NSWarningAlertStyle];
    [alert runModal];
    [alert release];
}

- (void)showSystemErrorAlert:(NSDictionary *)alertInfo
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[alertInfo objectForKey:@"title"]];
    [alert setInformativeText:[alertInfo objectForKey:@"message"]];
    [alert addButtonWithTitle:@"OK"];
    [alert setAlertStyle:NSCriticalAlertStyle];
    [alert runModal];
    [alert release];
}

/* Called with helperLock held, often from a background thread.  AppKit is
   main-thread only, and waiting for the alert would deadlock whenever the
   main thread is itself blocked on helperLock (restart, drag reorder). */
- (void)showHelperStartError:(NSDictionary *)alertInfo
{
    [self performSelectorOnMainThread:@selector(showSystemErrorAlert:)
                           withObject:alertInfo
                        waitUntilDone:NO];
}

- (void)restartClicked:(id)sender
{
    NSInteger selectedRow = [tableView selectedRow];
    
    // If no row is selected, use the first entry (highest priority)
    if (selectedRow < 0 && [bootEntries count] > 0) {
        selectedRow = 0;
    }
    
    if (selectedRow >= 0 && selectedRow < [bootEntries count]) {
        NSDictionary *entry = [bootEntries objectAtIndex:selectedRow];
        NSString *bootnum = [entry objectForKey:@"bootnum"];
        NSString *description = [entry objectForKey:@"description"];
        BOOL isActive = [[entry objectForKey:@"active"] boolValue];
        
        // Check if this is an error entry - this should not happen anymore
        if (!isActive) {
            NSAlert *alert = [[NSAlert alloc] init];
            [alert setMessageText:PPLocalizedString(@"Invalid Boot Entry")];
            [alert setInformativeText:PPLocalizedString(@"The selected entry is not a valid boot option.\n\nPlease select a different boot entry.")];
            [alert addButtonWithTitle:@"OK"];
            [alert setAlertStyle:NSWarningAlertStyle];
            [alert runModal];
            [alert release];
            return;
        }
        
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"Are you sure you want to restart the computer?")];
        [alert setInformativeText:[NSString stringWithFormat:PPLocalizedString(@"The computer will start up from %@ this time. Work that is not saved will be lost."), description]];
        [alert addButtonWithTitle:PPLocalizedString(@"Restart")];
        [alert addButtonWithTitle:PPLocalizedString(@"Cancel")];
        [alert setAlertStyle:NSCriticalAlertStyle];
        
        NSInteger result = [alert runModal];
        [alert release];
        
        if (result == NSAlertFirstButtonReturn) {
            /* The first change of the session: the helper, and with it the
               password prompt, starts only now. */
            if (![self startHelperProcess]) {
                return;
            }
            // Set the next boot entry using the helper process
            NSString *command = [NSString stringWithFormat:@"set_next_boot %@", bootnum];
            NSString *response = nil;
            NSString *errorOutput = nil;
            
            BOOL setBootSuccess = [self sendHelperCommand:command withResponse:&response withError:&errorOutput];
            
            if (setBootSuccess) {
                // Now restart the system
                NSString *restartResponse = nil;
                NSString *restartError = nil;
                
                BOOL restartSuccess = [self sendHelperCommand:@"restart" withResponse:&restartResponse withError:&restartError];
                
                if (!restartSuccess) {
                    NSDebugLLog(@"gwcomp", @"Error restarting system: %@", restartError);
                    NSAlert *errorAlert = [[NSAlert alloc] init];
                    [errorAlert setMessageText:PPLocalizedString(@"The Computer Did Not Restart")];
                    [errorAlert setInformativeText:[NSString stringWithFormat:PPLocalizedString(@"It will start up from %@ when you restart it. %@"), description, restartError ? restartError : @""]];
                    [errorAlert addButtonWithTitle:@"OK"];
                    [errorAlert setAlertStyle:NSWarningAlertStyle];
                    [errorAlert runModal];
                    [errorAlert release];
                }
            } else {
                NSAlert *errorAlert = [[NSAlert alloc] init];
                [errorAlert setMessageText:PPLocalizedString(@"The Startup Disk Was Not Changed")];
                [errorAlert setInformativeText:[errorOutput length] > 0 ? errorOutput : PPLocalizedString(@"efibootmgr reported an error.")];
                [errorAlert addButtonWithTitle:@"OK"];
                [errorAlert setAlertStyle:NSCriticalAlertStyle];
                [errorAlert runModal];
                [errorAlert release];
            }
        }
    } else {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"No Boot Entries Available")];
        [alert setInformativeText:PPLocalizedString(@"No boot entries are available to restart with.\n\nPlease refresh the boot entries or check your system configuration.")];
        [alert addButtonWithTitle:@"OK"];
        [alert setAlertStyle:NSInformationalAlertStyle];
        [alert runModal];
        [alert release];
    }
}

- (BOOL)startHelperProcess
{
    /* Serialize helper startup: a fetch thread and an apply/restart path may
       race to start the helper and drain its READY line. */
    [helperLock lock];
    BOOL started = [self startHelperProcessLocked];
    [helperLock unlock];
    return started;
}

- (BOOL)startHelperProcessLocked
{
    if (helperTask && [helperTask isRunning]) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Helper process already running");
        return YES;
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Starting helper process with sudo");
    
    // Get the helper path from our bundle
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Bundle path = %@", [bundle bundlePath]);
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Bundle resources path = %@", [bundle resourcePath]);
    
    NSString *helperPath = [bundle pathForResource:@"efiboot-helper" ofType:nil];
    
    if (!helperPath) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Could not find efiboot-helper in bundle resources");
        // Also try looking in the bundle's main directory
        NSString *bundlePath = [bundle bundlePath];
        helperPath = [bundlePath stringByAppendingPathComponent:@"efiboot-helper"];
        
        // Check if it exists at that location
        if (![[NSFileManager defaultManager] fileExistsAtPath:helperPath]) {
            // Try Resources subdirectory
            helperPath = [[bundle resourcePath] stringByAppendingPathComponent:@"efiboot-helper"];
            if (![[NSFileManager defaultManager] fileExistsAtPath:helperPath]) {
                NSDebugLLog(@"gwcomp", @"StartupDiskController: Could not find efiboot-helper at any location");
                NSDebugLLog(@"gwcomp", @"StartupDiskController: Tried locations:");
                NSDebugLLog(@"gwcomp", @"  - %@", [bundle pathForResource:@"efiboot-helper" ofType:nil]);
                NSDebugLLog(@"gwcomp", @"  - %@", [bundlePath stringByAppendingPathComponent:@"efiboot-helper"]);
                NSDebugLLog(@"gwcomp", @"  - %@", [[bundle resourcePath] stringByAppendingPathComponent:@"efiboot-helper"]);
                return NO;
            }
        }
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Found efiboot-helper at %@", helperPath);
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Found efiboot-helper in bundle resources at %@", helperPath);
    }
    
    NSString *sudoError = nil;
    NSString *sudoPath = StartupDiskSudoPath(&sudoError);
    if (!sudoPath) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: %@", sudoError);
        [self showHelperStartError:[NSDictionary dictionaryWithObjectsAndKeys:
                                    @"sudo Not Found", @"title",
                                    sudoError, @"message", nil]];
        return NO;
    }

    /* Validated before helperTask is created so that a rejected start does
       not leave a never-launched task behind to be leaked by the next try. */
    NSString *sudoAskPass = [[[NSProcessInfo processInfo] environment] objectForKey:@"SUDO_ASKPASS"];
    BOOL askpassValid = NO;
    if (sudoAskPass && [sudoAskPass length] > 0) {
        askpassValid = [[NSFileManager defaultManager] isExecutableFileAtPath:sudoAskPass];
    }
    if (!askpassValid) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: SUDO_ASKPASS is not set or does not point to an executable: %@", sudoAskPass);
        [self showHelperStartError:[NSDictionary dictionaryWithObjectsAndKeys:
                                    PPLocalizedString(@"SUDO_ASKPASS Not Set or Invalid"), @"title",
                                    PPLocalizedString(@"The SUDO_ASKPASS environment variable must be set and point to an existing executable binary.\n\nPlease set SUDO_ASKPASS to a valid askpass helper and try again."), @"message",
                                    nil]];
        return NO;
    }

    helperTask = [[NSTask alloc] init];
    [helperTask setLaunchPath:sudoPath];
    
    // Pass our process ID to the helper for security
    NSString *parentPID = [NSString stringWithFormat:@"%d", getpid()];
    [helperTask setArguments:[NSArray arrayWithObjects:@"-A", helperPath, parentPID, nil]];
    
    // Set up pipes
    helperInput = [NSPipe pipe];
    helperOutput = [NSPipe pipe];
    
    [helperTask setStandardInput:helperInput];
    [helperTask setStandardOutput:helperOutput];
    [helperTask setStandardError:helperOutput]; // Combine stderr with stdout
    
    helperInputHandle = [helperInput fileHandleForWriting];
    helperOutputHandle = [helperOutput fileHandleForReading];
    
    // Set environment
    NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
    [helperTask setEnvironment:environment];
    [environment release];
    
    @try {
        [helperTask launch];
        
        // Wait for the "READY" line.  availableData may return a fragment
        // (e.g. "EADY\n" with the "R" still in flight), and since the same
        // pipe later carries the command response, a stray partial line
        // would corrupt the first "RESULT:" line.  Buffer and consume
        // complete lines only.
        NSMutableString *readyBuffer = [NSMutableString string];
        NSDate *readyTimeout = [NSDate dateWithTimeIntervalSinceNow:10.0];
        BOOL gotReady = NO;
        while (!gotReady && [[NSDate date] compare:readyTimeout] == NSOrderedAscending) {
            NSData *readyData = [helperOutputHandle availableData];
            if ([readyData length] > 0) {
                NSString *chunk = [[NSString alloc] initWithData:readyData encoding:NSUTF8StringEncoding];
                [readyBuffer appendString:chunk];
                [chunk release];
                NSRange r;
                while ((r = [readyBuffer rangeOfString:@"\n"]).location != NSNotFound) {
                    NSString *line = [readyBuffer substringToIndex:r.location];
                    [readyBuffer deleteCharactersInRange:NSMakeRange(0, r.location + 1)];
                    if ([line isEqualToString:@"READY"]) {
                        gotReady = YES;
                        break;
                    }
                }
            } else {
                usleep(50000); // 50ms
            }
        }
        
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Helper process started, ready message: %@", gotReady ? @"READY" : @"(timeout)");
        
        return gotReady;
    }
    @catch (NSException *exception) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Failed to start helper process: %@", exception);
        [self stopHelperProcess];
        return NO;
    }
}

- (void)stopHelperProcess
{
    if (helperInputHandle) {
        @try {
            NSString *quitCommand = @"quit\n";
            NSData *quitData = [quitCommand dataUsingEncoding:NSUTF8StringEncoding];
            [helperInputHandle writeData:quitData];
        }
        @catch (NSException *exception) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: Exception sending quit command: %@", exception);
        }
    }
    
    if (helperTask && [helperTask isRunning]) {
        [helperTask terminate];
        [helperTask waitUntilExit];
    }
    
    [helperTask release];
    helperTask = nil;
    helperInput = nil;
    helperOutput = nil;
    helperInputHandle = nil;
    helperOutputHandle = nil;
}

- (BOOL)sendHelperCommand:(NSString *)command withResponse:(NSString **)response withError:(NSString **)error
{
    /* Serialize command/response: only one thread may write to and read from
       the helper's pipes at a time, otherwise fragmented output corrupts the
       RESULT:/OUTPUT_START markers. */
    [helperLock lock];
    BOOL ok = [self sendHelperCommandLocked:command withResponse:response withError:error];
    [helperLock unlock];
    return ok;
}

- (BOOL)sendHelperCommandLocked:(NSString *)command withResponse:(NSString **)response withError:(NSString **)error
{
    if (!helperTask || ![helperTask isRunning]) {
        if (error) {
            *error = PPLocalizedString(@"Helper process not running");
        }
        return NO;
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Sending command to helper: %@", command);
    
    @try {
        // Send command
        NSString *commandWithNewline = [command stringByAppendingString:@"\n"];
        NSData *commandData = [commandWithNewline dataUsingEncoding:NSUTF8StringEncoding];
        [helperInputHandle writeData:commandData];
        
        // Read response.  availableData may return a fragment in the middle
        // of a line (the RESULT:/OUTPUT_START markers can be split across
        // chunks), so accumulate a buffer and only process complete lines.
        NSMutableString *responseBuffer = [NSMutableString string];
        NSMutableString *errorBuffer = [NSMutableString string];
        NSMutableString *lineBuffer = [NSMutableString string];
        BOOL inOutput = NO;
        BOOL inError = NO;
        BOOL commandComplete = NO;
        int result = -1;
        
        // Set a timeout
        NSDate *timeout = [NSDate dateWithTimeIntervalSinceNow:30.0];
        
        while ([[NSDate date] compare:timeout] == NSOrderedAscending && !commandComplete) {
            NSData *data = [helperOutputHandle availableData];
            if ([data length] > 0) {
                NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                [lineBuffer appendString:output];
                [output release];
                
                NSRange r;
                while ((r = [lineBuffer rangeOfString:@"\n"]).location != NSNotFound) {
                    NSString *line = [lineBuffer substringToIndex:r.location];
                    [lineBuffer deleteCharactersInRange:NSMakeRange(0, r.location + 1)];
                    
                    NSDebugLLog(@"gwcomp", @"StartupDiskController: Helper output line: %@", line);
                    if ([line hasPrefix:@"RESULT:"]) {
                        result = [[line substringFromIndex:7] intValue];
                    } else if ([line isEqualToString:@"OUTPUT_START"]) {
                        inOutput = YES;
                        inError = NO;
                    } else if ([line isEqualToString:@"OUTPUT_END"]) {
                        inOutput = NO;
                    } else if ([line isEqualToString:@"ERROR_START"]) {
                        inError = YES;
                        inOutput = NO;
                    } else if ([line isEqualToString:@"ERROR_END"]) {
                        inError = NO;
                    } else if ([line isEqualToString:@"COMMAND_END"]) {
                        commandComplete = YES;
                        break;
                    } else if (inOutput && [line length] > 0) {
                        [responseBuffer appendString:line];
                        [responseBuffer appendString:@"\n"];
                    } else if (inError && [line length] > 0) {
                        [errorBuffer appendString:line];
                        [errorBuffer appendString:@"\n"];
                    }
                }
                if (commandComplete) break;
            } else {
                // Small delay to prevent busy waiting
                usleep(50000); // 50ms
            }
        }
        
        // Check if we timed out
        if (!commandComplete) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: Command timed out after 30 seconds");
            if (error) {
                *error = PPLocalizedString(@"Command timed out after 30 seconds");
            }
            return NO;
        }
        
        if (response) {
            *response = [NSString stringWithString:responseBuffer];
        }
        if (error) {
            *error = [NSString stringWithString:errorBuffer];
        }
        
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Command completed with result: %d", result);
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Response buffer length: %lu", (unsigned long)[responseBuffer length]);
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Error buffer length: %lu", (unsigned long)[errorBuffer length]);
        if ([errorBuffer length] > 0) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: Error buffer content: %@", errorBuffer);
        }
        
        return (result == 0);
    }
    @catch (NSException *exception) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Exception sending command to helper: %@", exception);
        if (error) {
            *error = [exception reason];
        }
        return NO;
    }
}

- (BOOL)runSudoCommand:(NSArray *)arguments withOutput:(NSString **)output withError:(NSString **)error interactive:(BOOL)allowInteractive
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: runSudoCommand called with arguments: %@ (interactive: %@)", arguments, allowInteractive ? @"YES" : @"NO");
    
    NSString *sudoPath = StartupDiskSudoPath(error);
    if (!sudoPath) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: %@", error ? *error : @"sudo not found");
        return NO;
    }

    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:sudoPath];
    
    // Build arguments - use -A only for interactive commands, -n for non-interactive
    NSMutableArray *finalArgs = [NSMutableArray array];
    if (allowInteractive) {
        [finalArgs addObject:@"-A"];  // Use askpass for interactive commands
    } else {
        [finalArgs addObject:@"-n"];  // Non-interactive mode for cached credentials
    }
    [finalArgs addObjectsFromArray:arguments];
    [task setArguments:finalArgs];
    
    // Set environment
    NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
    [task setEnvironment:environment];
    [environment release];
    
    NSPipe *pipe = [NSPipe pipe];
    NSPipe *errorPipe = [NSPipe pipe];
    [task setStandardOutput:pipe];
    [task setStandardError:errorPipe];
    
    NSFileHandle *file = [pipe fileHandleForReading];
    NSFileHandle *errorFile = [errorPipe fileHandleForReading];
    
    BOOL success = NO;
    
    @try {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Launching sudo with arguments: %@", finalArgs);
        [task launch];
        [task waitUntilExit];
        
        NSData *data = [file readDataToEndOfFile];
        NSData *errorData = [errorFile readDataToEndOfFile];
        
        if (output) {
            *output = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
        }
        if (error) {
            *error = [[[NSString alloc] initWithData:errorData encoding:NSUTF8StringEncoding] autorelease];
        }
        
        int exitStatus = [task terminationStatus];
        NSDebugLLog(@"gwcomp", @"StartupDiskController: sudo command completed with exit status: %d", exitStatus);
        
        success = (exitStatus == 0);
        
        if (!success && error && *error) {
            NSDebugLLog(@"gwcomp", @"StartupDiskController: sudo command failed with error: %@", *error);
        }
    }
    @catch (NSException *exception) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Exception running sudo command: %@", exception);
        if (error) {
            *error = [exception reason];
        }
        success = NO;
    }
    
    [task release];
    return success;
}

// MARK: - NSTableView Data Source and Delegate Methods

- (NSInteger)numberOfRowsInTableView:(NSTableView *)aTableView
{
    if (bootEntries == nil) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: numberOfRowsInTableView called with nil bootEntries");
        return 0;
    }
    return [bootEntries count];
}

- (id)tableView:(NSTableView *)aTableView objectValueForTableColumn:(NSTableColumn *)aTableColumn row:(NSInteger)rowIndex
{
    if (rowIndex >= 0 && rowIndex < [bootEntries count] && bootEntries != nil) {
        NSDictionary *entry = [bootEntries objectAtIndex:rowIndex];
        if (entry != nil) {
            NSString *description = [entry objectForKey:@"description"];
            if (description != nil) {
                // Add priority indicator
                NSString *priorityText = [NSString stringWithFormat:@"%ld. %@", (long)(rowIndex + 1), description];
                return priorityText;
            }
        }
    }
    return @"";
}

- (NSImage *)iconForBootEntry:(NSDictionary *)entry
{
    if (entry == nil) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: iconForBootEntry called with nil entry");
        return [NSImage imageNamed:@"NSFolder"];
    }
    
    NSString *description = [entry objectForKey:@"description"];
    if (description == nil) {
        description = @"";
    }
    
    NSImage *icon = nil;
    
    // Try to determine icon based on description
    if ([description rangeOfString:@"Windows" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        icon = [NSImage imageNamed:@"NSApplicationIcon"];
    } else if ([description rangeOfString:@"UEFI" options:NSCaseInsensitiveSearch].location != NSNotFound ||
               [description rangeOfString:@"EFI" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        icon = [NSImage imageNamed:@"NSAdvanced"];
    } else {
        // Default icon for other boot entries
        icon = [NSImage imageNamed:@"NSComputer"];
    }
    
    // If no icon found, use a generic folder icon
    if (!icon) {
        icon = [NSImage imageNamed:@"NSFolder"];
    }
    
    return icon;
}

- (void)tableView:(NSTableView *)aTableView willDisplayCell:(id)aCell forTableColumn:(NSTableColumn *)aTableColumn row:(NSInteger)rowIndex
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: willDisplayCell called for row %ld, cell class: %@", (long)rowIndex, [aCell class]);
    
    if (bootEntries == nil || rowIndex < 0 || rowIndex >= [bootEntries count]) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Invalid row index or nil bootEntries in willDisplayCell");
        return;
    }
    
    NSDictionary *entry = [bootEntries objectAtIndex:rowIndex];
    if (entry == nil) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Nil entry at row %ld", (long)rowIndex);
        return;
    }
    
    NSImage *icon = [self iconForBootEntry:entry];
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Setting icon for entry: %@, icon: %@", [entry objectForKey:@"description"], icon);
    
    if ([aCell isKindOfClass:[BootEntryCell class]]) {
        BootEntryCell *bootCell = (BootEntryCell *)aCell;
        [bootCell setImage:icon];
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Icon set on BootEntryCell successfully");
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: WARNING - Cell is not BootEntryCell, it's %@", [aCell class]);
    }
}

// Remove the dataCellForTableColumn method as we're using willDisplayCell instead

// MARK: - Drag and Drop Support

- (BOOL)tableView:(NSTableView *)tv writeRowsWithIndexes:(NSIndexSet *)rowIndexes toPasteboard:(NSPasteboard *)pboard
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Starting drag operation for rows: %@", rowIndexes);
    
    // Copy the row index to the pasteboard
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:rowIndexes];
    [pboard declareTypes:[NSArray arrayWithObject:@"BootEntryType"] owner:self];
    [pboard setData:data forType:@"BootEntryType"];
    
    return YES;
}

- (NSDragOperation)tableView:(NSTableView *)tv validateDrop:(id <NSDraggingInfo>)info proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)op
{
    // Only allow drops between rows, not on rows
    if (op == NSTableViewDropAbove) {
        return NSDragOperationMove;
    }
    
    return NSDragOperationNone;
}

- (BOOL)tableView:(NSTableView *)tv acceptDrop:(id <NSDraggingInfo>)info row:(NSInteger)row dropOperation:(NSTableViewDropOperation)op
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Accepting drop at row %ld", (long)row);
    
    NSPasteboard *pboard = [info draggingPasteboard];
    NSData *rowData = [pboard dataForType:@"BootEntryType"];
    NSIndexSet *rowIndexes = [NSKeyedUnarchiver unarchiveObjectWithData:rowData];
    
    NSInteger dragRow = [rowIndexes firstIndex];
    
    // Don't allow dropping on the same position
    if (dragRow == row || dragRow == row - 1) {
        return NO;
    }
    
    // Get the entry being moved
    NSDictionary *movingEntry = [[bootEntries objectAtIndex:dragRow] retain];
    
    // Remove from old position
    [bootEntries removeObjectAtIndex:dragRow];
    
    // Adjust insertion index if necessary
    NSInteger insertIndex = row;
    if (dragRow < row) {
        insertIndex--;
    }
    
    // Insert at new position
    [bootEntries insertObject:movingEntry atIndex:insertIndex];
    [movingEntry release];
    
    // Mark that the boot order has changed
    bootOrderChanged = YES;
    
    // Apply the boot order immediately and synchronously
    [self applyBootOrderSynchronously];
    
    // Reload the table
    [tableView reloadData];
    
    // Update the instruction label
    if ([bootEntries count] > 0) {
        NSDictionary *firstEntry = [bootEntries objectAtIndex:0];
        NSString *description = [firstEntry objectForKey:@"description"];
        [instructionLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"The computer starts up from %@."), description]];
    }
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Boot order changed and applied automatically");
    
    return YES;
}

- (void)applyBootOrderSynchronously
{
    NSDebugLLog(@"gwcomp", @"StartupDiskController: applyBootOrderSynchronously called");
    
    if ([bootEntries count] == 0) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: No boot entries to apply");
        bootOrderChanged = NO;
        return;
    }
    
    // Build the new boot order from the current bootEntries array
    NSMutableArray *bootOrder = [NSMutableArray array];
    for (NSDictionary *entry in bootEntries) {
        NSString *bootnum = [entry objectForKey:@"bootnum"];
        if (bootnum) {
            [bootOrder addObject:bootnum];
        }
    }
    
    if ([bootOrder count] == 0) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: No valid boot numbers found");
        bootOrderChanged = NO;
        return;
    }
    
    // Create the boot order command
    NSString *bootOrderString = [bootOrder componentsJoinedByString:@","];
    NSString *command = [NSString stringWithFormat:@"set_boot_order %@", bootOrderString];
    
    NSDebugLLog(@"gwcomp", @"StartupDiskController: Setting boot order synchronously: %@", bootOrderString);
    
    // Start the helper process if not already running
    if (![self startHelperProcess]) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Failed to start helper process for boot order");
        bootOrderChanged = NO;
        
        // Show error alert on main thread
        [self performSelectorOnMainThread:@selector(showBootOrderErrorAlert:)
                               withObject:PPLocalizedString(@"Failed to start helper process for applying boot order")
                            waitUntilDone:NO];
        return;
    }
    
    // Send command synchronously
    NSString *response = nil;
    NSString *error = nil;
    BOOL success = [self sendHelperCommand:command withResponse:&response withError:&error];
    
    if (success) {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Boot order applied successfully and synchronously");
        bootOrderChanged = NO;  // Reset flag to allow refreshes
    } else {
        NSDebugLLog(@"gwcomp", @"StartupDiskController: Failed to apply boot order synchronously: %@", error);
        bootOrderChanged = NO;  // Reset flag even on failure to prevent permanent blocking
        
        // Show error alert on main thread
        NSString *errorMessage = error ? error : PPLocalizedString(@"Unknown error occurred while applying boot order");
        [self performSelectorOnMainThread:@selector(showBootOrderErrorAlert:)
                               withObject:errorMessage
                            waitUntilDone:NO];
    }
}

- (void)showBootOrderErrorAlert:(NSString *)errorMessage
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:PPLocalizedString(@"Failed to Apply Boot Order")];
    [alert setInformativeText:[NSString stringWithFormat:PPLocalizedString(@"Could not update the boot priority order.\n\nError: %@"), errorMessage]];
    [alert addButtonWithTitle:@"OK"];
    [alert setAlertStyle:NSCriticalAlertStyle];
    [alert runModal];
    [alert release];
}

- (void)dealloc
{
    [self stopHelperProcess];
    [helperLock release];
    [bootEntries release];
    [titleLabel release];
    [instructionLabel release];
    [restartButton release];
    [showDisksButton release];
    [stateMessage release];
    [scrollView release];
    [tableView release];
    [super dealloc];
}

@end
