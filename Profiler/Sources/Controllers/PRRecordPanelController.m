/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PRRecordPanelController.h"
#import "PRRecorderFactory.h"
#import "PRProcessMonitor.h"
#import "PRProcessInfo.h"
#import "PRLiveGraphView.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 620.0;
static const CGFloat kPanelHeight = 566.0;
static const CGFloat kLabelWidth = 118.0;
static const CGFloat kRowHeight = 22.0;

@implementation PRRecordPanelController

- (id)init
{
    self = [super init];
    if (self == nil)
        return nil;
    _monitor = [[PRProcessMonitor alloc] init];
    [self buildPanel];
    return self;
}

/* Helpers */

- (NSTextField *)labelWithString:(NSString *)string
                           frame:(NSRect)frame
                       alignment:(NSTextAlignment)alignment
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:string];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setAlignment:alignment];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    return label;
}

/* A label beside a control, centered on its row: a 13pt line drawn at the
   top of a 22px row sits too high next to the field or pop-up */
- (NSTextField *)rowLabelWithString:(NSString *)string
                              frame:(NSRect)frame
                          alignment:(NSTextAlignment)alignment
{
    NSTextField *label = [self labelWithString:string
                                         frame:frame
                                     alignment:alignment];
    CGFloat height = [[label cell] cellSize].height;
    [label setFrame:NSMakeRect(NSMinX(frame),
                               NSMinY(frame) +
                               floor((NSHeight(frame) - height) / 2),
                               NSWidth(frame), height)];
    return label;
}

/* Two buttons instead of an NSMatrix: each one is a widget of its own, so
   the interface can be driven and tested by name. */
- (NSButton *)radioWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setButtonType:NSRadioButton];
    [button setTitle:title];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [button setTarget:self];
    [button setAction:@selector(targetKindChanged:)];
    return button;
}

- (NSPopUpButton *)popUpWithTitles:(NSArray *)titles frame:(NSRect)frame
{
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:frame
                                                       pullsDown:NO];
    for (NSString *title in titles)
        [popUp addItemWithTitle:title];
    [popUp setTarget:self];
    [popUp setAction:@selector(optionsChanged:)];
    return popUp;
}

- (NSBox *)boxWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSBox *box = [[NSBox alloc] initWithFrame:frame];
    [box setTitle:title];
    [box setTitlePosition:NSAtTop];
    [box setBorderType:NSBezelBorder];
    [box setBoxType:NSBoxPrimary];
    return box;
}

/* Layout */

- (void)buildPanel
{
    NSRect frame = NSMakeRect(0, 0, kPanelWidth, kPanelHeight);
    _panel = [[NSWindow alloc] initWithContentRect:frame
                                          styleMask:NSTitledWindowMask
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [_panel setTitle:NSLocalizedString(@"Record a Profile", nil)];
    NSView *content = [_panel contentView];

    CGFloat margin = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat contentWidth = kPanelWidth - 2 * margin;
    CGFloat y = kPanelHeight - METRICS_CONTENT_TOP_MARGIN;

    /* What to profile. */
    y -= METRICS_RADIO_BUTTON_SIZE;
    _attachRadio = [self radioWithTitle:NSLocalizedString(@"Watch a running program", nil)
                                  frame:NSMakeRect(margin, y, contentWidth / 2,
                                                   METRICS_RADIO_BUTTON_SIZE)];
    [_attachRadio setState:NSOnState];
    [content addSubview:_attachRadio];

    _launchRadio = [self radioWithTitle:NSLocalizedString(@"Start a program", nil)
                                  frame:NSMakeRect(margin + contentWidth / 2, y,
                                                   contentWidth / 2,
                                                   METRICS_RADIO_BUTTON_SIZE)];
    [content addSubview:_launchRadio];

    /* Running processes. */
    y -= METRICS_SPACE_8 + kRowHeight;
    _filterField = [[NSSearchField alloc] initWithFrame:
                    NSMakeRect(margin, y, contentWidth, kRowHeight)];
    [_filterField setTarget:self];
    [_filterField setAction:@selector(filterChanged:)];
    /* The list is narrowed down while the name is typed, so the search
       field sends its action on every keystroke instead of on Return. */
    [[_filterField cell] setSendsWholeSearchString:NO];
    [[_filterField cell] setSendsSearchStringImmediately:YES];
    [[_filterField cell] setPlaceholderString:NSLocalizedString(@"Search for a program by name "
                                              @"or process id", nil)];
    /* A theme may clear the field through the change notification instead
       of the field's own action, so both bring the whole list back. */
    [_filterField setDelegate:self];
    [content addSubview:_filterField];

    CGFloat tableHeight = 170;
    CGFloat graphWidth = 128;
    y -= METRICS_SPACE_8 + tableHeight;

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:
                            NSMakeRect(margin, y,
                                       contentWidth - graphWidth - METRICS_SPACE_8,
                                       tableHeight)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];

    _processTable = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
    [self addColumn:@"name" title:NSLocalizedString(@"Program", nil) width:190 aligned:NSLeftTextAlignment];
    [self addColumn:@"pid" title:@"PID" width:54 aligned:NSRightTextAlignment];
    [self addColumn:@"cpu" title:@"CPU" width:54 aligned:NSRightTextAlignment];
    [self addColumn:@"memory" title:NSLocalizedString(@"Memory", nil) width:74 aligned:NSRightTextAlignment];
    [_processTable setDataSource:self];
    [_processTable setDelegate:self];
    [_processTable setRowHeight:18];
    [_processTable setUsesAlternatingRowBackgroundColors:YES];
    [scroll setDocumentView:_processTable];
    [content addSubview:scroll];

    _liveGraph = [[PRLiveGraphView alloc] initWithFrame:
                  NSMakeRect(kPanelWidth - margin - graphWidth, y,
                             graphWidth, tableHeight)];
    [_liveGraph setCaption:NSLocalizedString(@"CPU %", nil)];
    [_liveGraph setMaximum:100.0];
    [content addSubview:_liveGraph];

    /* Program to start. */
    y -= METRICS_SPACE_12 + kRowHeight;
    [content addSubview:[self rowLabelWithString:NSLocalizedString(@"Program:", nil)
                                           frame:NSMakeRect(margin, y, kLabelWidth, kRowHeight)
                                       alignment:NSRightTextAlignment]];
    CGFloat chooseWidth = 96;
    _launchField = [[NSTextField alloc] initWithFrame:
                    NSMakeRect(margin + kLabelWidth + METRICS_SPACE_8, y,
                               contentWidth - kLabelWidth - chooseWidth - 2 * METRICS_SPACE_8,
                               kRowHeight)];
    [content addSubview:_launchField];

    NSButton *choose = [[NSButton alloc] initWithFrame:
                        NSMakeRect(kPanelWidth - margin - chooseWidth,
                                   y + 1, chooseWidth, METRICS_BUTTON_HEIGHT)];
    [choose setTitle:NSLocalizedString(@"Choose...", nil)];
    [choose setBezelStyle:NSRoundedBezelStyle];
    [choose setTarget:self];
    [choose setAction:@selector(chooseProgram:)];
    [content addSubview:choose];

    y -= METRICS_SPACE_8 + kRowHeight;
    [content addSubview:[self rowLabelWithString:@"Arguments:"
                                           frame:NSMakeRect(margin, y, kLabelWidth, kRowHeight)
                                       alignment:NSRightTextAlignment]];
    _argumentsField = [[NSTextField alloc] initWithFrame:
                       NSMakeRect(margin + kLabelWidth + METRICS_SPACE_8, y,
                                  contentWidth - kLabelWidth - METRICS_SPACE_8,
                                  kRowHeight)];
    [content addSubview:_argumentsField];

    /* Options. */
    CGFloat boxHeight = 14 + 16 + 4 * kRowHeight + 3 * METRICS_SPACE_8 + 16;
    y -= METRICS_SPACE_12 + boxHeight;
    NSBox *options = [self boxWithTitle:NSLocalizedString(@"Settings", nil)
                                  frame:NSMakeRect(margin, y, contentWidth, boxHeight)];
    [content addSubview:options];

    NSView *boxContent = [options contentView];
    CGFloat boxWidth = NSWidth([boxContent bounds]);
    CGFloat innerWidth = boxWidth - 2 * METRICS_SPACE_16;
    CGFloat controlX = METRICS_SPACE_16 + kLabelWidth + METRICS_SPACE_8;
    CGFloat controlWidth = innerWidth - kLabelWidth - METRICS_SPACE_8;
    CGFloat by = NSHeight([boxContent bounds]) - 16 - kRowHeight;

    _modePopUp = [self popUpWithTitles:@[NSLocalizedString(@"CPU time", nil), NSLocalizedString(@"Heap memory", nil)]
                                 frame:NSMakeRect(controlX, by, controlWidth, kRowHeight)];
    [self addRowLabel:NSLocalizedString(@"Measure:", nil) y:by toView:boxContent];
    [boxContent addSubview:_modePopUp];

    by -= METRICS_SPACE_8 + kRowHeight;
    _frequencyPopUp = [self popUpWithTitles:@[NSLocalizedString(@"99 samples per second", nil),
                                              NSLocalizedString(@"199 samples per second", nil),
                                              NSLocalizedString(@"499 samples per second", nil),
                                              NSLocalizedString(@"999 samples per second", nil),
                                              NSLocalizedString(@"1999 samples per second", nil)]
                                      frame:NSMakeRect(controlX, by, controlWidth, kRowHeight)];
    [_frequencyPopUp selectItemAtIndex:3];
    [self addRowLabel:NSLocalizedString(@"Sampling rate:", nil) y:by toView:boxContent];
    [boxContent addSubview:_frequencyPopUp];

    by -= METRICS_SPACE_8 + kRowHeight;
    _callGraphPopUp = [self popUpWithTitles:@[NSLocalizedString(@"DWARF debug information", nil),
                                              NSLocalizedString(@"Frame pointers", nil),
                                              NSLocalizedString(@"Processor branch records", nil)]
                                      frame:NSMakeRect(controlX, by, controlWidth, kRowHeight)];
    [self addRowLabel:NSLocalizedString(@"Call stacks from:", nil) y:by toView:boxContent];
    [boxContent addSubview:_callGraphPopUp];

    _memoryCostPopUp = [self popUpWithTitles:@[NSLocalizedString(@"Memory held at the peak", nil),
                                               NSLocalizedString(@"Memory never freed", nil),
                                               NSLocalizedString(@"Number of allocations", nil),
                                               NSLocalizedString(@"Short lived allocations", nil)]
                                       frame:NSMakeRect(controlX, by, controlWidth, kRowHeight)];
    [boxContent addSubview:_memoryCostPopUp];

    by -= METRICS_SPACE_8 + kRowHeight;
    _durationCheck = [[NSButton alloc] initWithFrame:
                      NSMakeRect(METRICS_SPACE_16, by + 2, 150, 18)];
    [_durationCheck setButtonType:NSSwitchButton];
    [_durationCheck setTitle:NSLocalizedString(@"Stop by itself after", nil)];
    [_durationCheck setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [_durationCheck setTarget:self];
    [_durationCheck setAction:@selector(optionsChanged:)];
    [boxContent addSubview:_durationCheck];

    _durationField = [[NSTextField alloc] initWithFrame:
                      NSMakeRect(METRICS_SPACE_16 + 158, by, 60, kRowHeight)];
    [_durationField setStringValue:@"10"];
    [_durationField setAlignment:NSRightTextAlignment];
    [boxContent addSubview:_durationField];
    [boxContent addSubview:[self rowLabelWithString:@"seconds"
                                              frame:NSMakeRect(METRICS_SPACE_16 + 224,
                                                               by, 80, kRowHeight)
                                          alignment:NSLeftTextAlignment]];

    /* Note and buttons. */
    CGFloat buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat buttonWidth = METRICS_BUTTON_MIN_WIDTH;

    _recordButton = [[NSButton alloc] initWithFrame:
                     NSMakeRect(kPanelWidth - margin - buttonWidth, buttonY,
                                buttonWidth, METRICS_BUTTON_HEIGHT)];
    [_recordButton setTitle:NSLocalizedString(@"Record", nil)];
    [_recordButton setBezelStyle:NSRoundedBezelStyle];
    [_recordButton setKeyEquivalent:@"\r"];
    [_recordButton setTarget:self];
    [_recordButton setAction:@selector(startRecording:)];
    [content addSubview:_recordButton];

    NSButton *cancel = [[NSButton alloc] initWithFrame:
                        NSMakeRect(kPanelWidth - margin - 2 * buttonWidth -
                                   METRICS_BUTTON_HORIZ_INTERSPACE, buttonY,
                                   buttonWidth, METRICS_BUTTON_HEIGHT)];
    [cancel setTitle:NSLocalizedString(@"Cancel", nil)];
    [cancel setBezelStyle:NSRoundedBezelStyle];
    [cancel setKeyEquivalent:@"\033"];
    [cancel setTarget:self];
    [cancel setAction:@selector(cancel:)];
    [content addSubview:cancel];

    CGFloat noteHeight = y - buttonY - METRICS_BUTTON_HEIGHT - METRICS_SPACE_8;
    if (noteHeight < 32)
        noteHeight = 32;
    _noteField = [self labelWithString:@""
                                 frame:NSMakeRect(margin,
                                                  buttonY + METRICS_BUTTON_HEIGHT +
                                                  METRICS_SPACE_8,
                                                  contentWidth, noteHeight)
                             alignment:NSLeftTextAlignment];
    [_noteField setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [[_noteField cell] setWraps:YES];
    [content addSubview:_noteField];

    [self refreshProcesses:nil];
    [self targetKindChanged:nil];
    [self optionsChanged:nil];
}

- (void)addRowLabel:(NSString *)title y:(CGFloat)y toView:(NSView *)view
{
    [view addSubview:[self rowLabelWithString:title
                                        frame:NSMakeRect(METRICS_SPACE_16, y,
                                                         kLabelWidth, kRowHeight)
                                    alignment:NSRightTextAlignment]];
}

- (void)addColumn:(NSString *)identifier
            title:(NSString *)title
            width:(CGFloat)width
          aligned:(NSTextAlignment)alignment
{
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
    [[column headerCell] setStringValue:title];
    [column setWidth:width];
    [column setEditable:NO];
    [[column dataCell] setAlignment:alignment];
    [[column dataCell] setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [_processTable addTableColumn:column];
}

/* Running the panel */

- (PRRecordRequest *)runModal
{
    _result = nil;
    _refreshTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                     target:self
                                                   selector:@selector(refreshProcesses:)
                                                   userInfo:nil
                                                    repeats:YES];
    [_panel center];
    [NSApp runModalForWindow:_panel];
    [_refreshTimer invalidate];
    _refreshTimer = nil;
    [_panel orderOut:nil];
    return _result;
}

- (void)cancel:(id)sender
{
    (void)sender;
    _result = nil;
    [NSApp stopModal];
}

- (BOOL)isAttachSelected
{
    return [_attachRadio state] == NSOnState;
}

- (PRProfileMode)selectedMode
{
    return [_modePopUp indexOfSelectedItem] == 0 ?
        PRProfileModeCPU : PRProfileModeMemory;
}

- (PRProcessInfo *)selectedProcess
{
    NSInteger row = [_processTable selectedRow];
    if (row < 0 || row >= (NSInteger)[_visibleProcesses count])
        return nil;
    return [_visibleProcesses objectAtIndex:row];
}

- (void)targetKindChanged:(id)sender
{
    if (sender == _attachRadio || sender == _launchRadio) {
        [_attachRadio setState:sender == _attachRadio ? NSOnState : NSOffState];
        [_launchRadio setState:sender == _launchRadio ? NSOnState : NSOffState];
    }

    BOOL attach = [self isAttachSelected];
    [_processTable setEnabled:attach];
    [_filterField setEnabled:attach];
    [_launchField setEnabled:!attach];
    [_argumentsField setEnabled:!attach];
    [self optionsChanged:nil];
}

- (void)optionsChanged:(id)sender
{
    (void)sender;
    BOOL cpu = [self selectedMode] == PRProfileModeCPU;

    [_frequencyPopUp setHidden:!cpu];
    [_callGraphPopUp setHidden:!cpu];
    [_memoryCostPopUp setHidden:cpu];
    [_durationField setEnabled:[_durationCheck state] == NSOnState];

    NSMutableString *note = [NSMutableString string];
    NSString *problem = [PRRecorderFactory problemForMode:[self selectedMode]];
    Class recorder = [PRRecorderFactory recorderClassForMode:[self selectedMode]];

    if (problem != nil) {
        [note appendString:problem];
        [_recordButton setEnabled:NO];
    } else {
        [_recordButton setEnabled:YES];
        [note appendFormat:NSLocalizedString(@"Records with %@.", nil), [recorder toolName]];

        PRRecordRequest *request = [self buildRequest];
        NSString *warning = [recorder warningForRequest:request];
        if (warning != nil)
            [note appendFormat:@"\n\n%@", warning];
    }

    [_noteField setStringValue:note];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    if ([notification object] == _filterField)
        [self filterChanged:_filterField];
}

- (void)filterChanged:(id)sender
{
    (void)sender;
    [self applyFilter];
    [_processTable reloadData];
}

- (void)applyFilter
{
    NSString *filter = [_filterField stringValue];
    if ([filter length] == 0) {
        _visibleProcesses = _processes;
        return;
    }

    NSMutableArray *matches = [NSMutableArray array];
    for (PRProcessInfo *process in _processes) {
        if ([[process name] rangeOfString:filter
                                  options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [[NSString stringWithFormat:@"%d", [process pid]] hasPrefix:filter])
            [matches addObject:process];
    }
    _visibleProcesses = matches;
}

- (void)refreshProcesses:(NSTimer *)timer
{
    (void)timer;
    PRProcessInfo *selected = [self selectedProcess];

    _processes = [[_monitor processes] sortedArrayUsingComparator:
                  ^NSComparisonResult(PRProcessInfo *a, PRProcessInfo *b) {
        if ([a cpuPercent] > [b cpuPercent]) return NSOrderedAscending;
        if ([a cpuPercent] < [b cpuPercent]) return NSOrderedDescending;
        return [[a name] localizedCaseInsensitiveCompare:[b name]];
    }];
    [self applyFilter];
    [_processTable reloadData];

    if (selected != nil) {
        NSUInteger row = 0;
        for (PRProcessInfo *process in _visibleProcesses) {
            if ([process pid] == [selected pid]) {
                [_processTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row]
                           byExtendingSelection:NO];
                [_liveGraph addValue:[process cpuPercent]];
                break;
            }
            row++;
        }
    }
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    (void)notification;
    [_liveGraph clear];
    PRProcessInfo *process = [self selectedProcess];
    if (process != nil)
        [_liveGraph setCaption:[NSString stringWithFormat:NSLocalizedString(@"CPU %% of %@", nil),
                                [process name]]];
    [self optionsChanged:nil];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return (NSInteger)[_visibleProcesses count];
}

- (id)tableView:(NSTableView *)tableView
objectValueForTableColumn:(NSTableColumn *)column
            row:(NSInteger)rowIndex
{
    (void)tableView;
    PRProcessInfo *process = [_visibleProcesses objectAtIndex:rowIndex];
    NSString *identifier = [column identifier];

    if ([identifier isEqualToString:@"name"])
        return [process name];
    if ([identifier isEqualToString:@"pid"])
        return [NSString stringWithFormat:@"%d", [process pid]];
    if ([identifier isEqualToString:@"cpu"])
        return [NSString stringWithFormat:@"%.0f %%", [process cpuPercent]];
    if ([identifier isEqualToString:@"memory"])
        return [NSString stringWithFormat:NSLocalizedString(@"%.0f MB", nil),
                [process rssBytes] / 1048576.0];
    return @"";
}

- (void)chooseProgram:(id)sender
{
    (void)sender;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseFiles:YES];
    [panel setCanChooseDirectories:YES];
    [panel setAllowsMultipleSelection:NO];
    [panel setTitle:NSLocalizedString(@"Choose a Program to Profile", nil)];

    if ([panel runModal] != NSOKButton)
        return;

    NSString *path = [[panel URLs] count] ?
        [[[panel URLs] objectAtIndex:0] path] : nil;
    if (path == nil)
        return;

    /* An application bundle is not executable itself; the program inside
       it carries the bundle's name. */
    if ([[path pathExtension] isEqualToString:@"app"]) {
        NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
        NSString *executable = [path stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:executable])
            path = executable;
    }

    [_launchField setStringValue:path];
    [self targetKindChanged:_launchRadio];
}

- (PRRecordRequest *)buildRequest
{
    PRRecordRequest *request = [[PRRecordRequest alloc] init];
    [request setMode:[self selectedMode]];
    [request setCallGraph:(PRCallGraphMethod)[_callGraphPopUp indexOfSelectedItem]];
    [request setMemoryCost:(PRMemoryCost)[_memoryCostPopUp indexOfSelectedItem]];

    static const NSUInteger frequencies[] = { 99, 199, 499, 999, 1999 };
    NSUInteger index = (NSUInteger)[_frequencyPopUp indexOfSelectedItem];
    [request setFrequency:frequencies[index < 5 ? index : 3]];

    if ([_durationCheck state] == NSOnState)
        [request setDuration:[[_durationField stringValue] doubleValue]];

    if ([self isAttachSelected]) {
        PRProcessInfo *process = [self selectedProcess];
        if (process != nil) {
            [request setPid:[process pid]];
            [request setTargetName:[process name]];
        }
    } else {
        NSString *path = [[_launchField stringValue]
                          stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceCharacterSet]];
        [request setLaunchPath:path];
        [request setTargetName:[path lastPathComponent]];
        NSString *arguments = [[_argumentsField stringValue]
                               stringByTrimmingCharactersInSet:
                               [NSCharacterSet whitespaceCharacterSet]];
        if ([arguments length] > 0)
            [request setArguments:[arguments componentsSeparatedByString:@" "]];
    }
    return request;
}

- (void)complain:(NSString *)message
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"The recording cannot be started", nil)];
    [alert setInformativeText:message];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
}

- (void)startRecording:(id)sender
{
    (void)sender;
    PRRecordRequest *request = [self buildRequest];

    if ([self isAttachSelected]) {
        if ([request pid] <= 0) {
            [self complain:NSLocalizedString(@"Select the program to watch in the list.", nil)];
            return;
        }
    } else {
        NSString *path = [request launchPath];
        if ([path length] == 0) {
            [self complain:NSLocalizedString(@"Choose the program to start.", nil)];
            return;
        }
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
            [self complain:[NSString stringWithFormat:
                            NSLocalizedString(@"%@ cannot be run.", nil), path]];
            return;
        }
    }

    NSString *problem = [PRRecorderFactory problemForMode:[request mode]];
    if (problem != nil) {
        [self complain:problem];
        return;
    }

    _result = request;
    [NSApp stopModal];
}

@end
