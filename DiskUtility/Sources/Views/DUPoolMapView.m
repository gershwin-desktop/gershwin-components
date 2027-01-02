/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUPoolMapView.h"

#import "AppearanceMetrics.h"
#import "DUErrors.h"
#import "DUNotifications.h"
#import "DUOperation.h"
#import "DUOperationLogView.h"
#import "DUParsing.h"
#import "DUStorageManager.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

// Drawing constants without a counterpart in AppearanceMetrics.h.
static const CGFloat kBarCornerRadius = 3.0;
static const CGFloat kMinimumBlockWidth = 6.0;
static const CGFloat kHatchSpacing = 5.0;

@interface DUPoolMapSegment ()
@property (nonatomic, copy, readwrite) NSString *identifier;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, readwrite) unsigned long long ownBytes;
@property (nonatomic, readwrite) unsigned long long snapshotBytes;
@property (nonatomic, readwrite) unsigned long long reserveBytes;
@property (nonatomic, readwrite) NSRect rect;
@property (nonatomic, readwrite) NSRect snapshotRect;
@property (nonatomic, readwrite) NSRect reserveRect;
@end

@implementation DUPoolMapSegment
- (unsigned long long)totalBytes
{
    return _ownBytes + _snapshotBytes + _reserveBytes;
}
@end

static void CollectVolumes(DUStorageObject *object,
                           NSMutableArray<DUZFSVolume *> *into)
{
    for (DUStorageObject *child in object.children) {
        if ([child isKindOfClass:[DUZFSVolume class]]) {
            [into addObject:(DUZFSVolume *)child];
            CollectVolumes(child, into);
        }
    }
}

NSArray<DUZFSVolume *> *DUZFSVolumesOfObject(DUStorageObject *object)
{
    NSMutableArray<DUZFSVolume *> *volumes = [NSMutableArray array];
    CollectVolumes(object, volumes);
    return volumes;
}

NSUInteger DUZFSDepthOfVolume(DUZFSVolume *volume)
{
    NSUInteger depth = 0;
    for (DUStorageObject *up = volume.parent;
         [up isKindOfClass:[DUZFSVolume class]]; up = up.parent) {
        depth++;
    }
    return depth;
}

@implementation DUPoolMapView {
    NSArray<DUPoolMapSegment *> *_segments;
}

- (void)setPool:(DUZFSPool *)pool
{
    _pool = pool;
    [self rebuild];
}

- (void)setSelectedIdentifier:(NSString *)identifier
{
    _selectedIdentifier = [identifier copy];
    [self setNeedsDisplay:YES];
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    [self rebuild];
}

- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self rebuild];
}

- (NSRect)barRect
{
    // Room for the selection border, which is drawn around a block.
    return NSInsetRect(self.bounds, 1.0, 1.0);
}

- (NSArray<DUPoolMapSegment *> *)segments
{
    return _segments;
}

- (void)rebuild
{
    NSMutableArray<DUPoolMapSegment *> *segments = [NSMutableArray array];
    unsigned long long taken = 0;
    for (DUZFSVolume *volume in DUZFSVolumesOfObject(_pool)) {
        DUPoolMapSegment *segment = [[DUPoolMapSegment alloc] init];
        segment.identifier = volume.identifier;
        segment.title = volume.displayName;
        segment.ownBytes = volume.ownBytes;
        segment.snapshotBytes = volume.snapshotBytes;
        // usedBytes includes nested volumes, which have blocks of their own.
        segment.reserveBytes = volume.reserveBytes > volume.usedBytes
            ? volume.reserveBytes - volume.usedBytes : 0;
        taken += [segment totalBytes];
        [segments addObject:segment];
    }
    if (_pool != nil) {
        DUPoolMapSegment *free = [[DUPoolMapSegment alloc] init];
        free.title = NSLocalizedString(@"Free Space", nil);
        free.ownBytes = _pool.capacityBytes > taken
            ? _pool.capacityBytes - taken : 0;
        [segments addObject:free];
    }
    [self placeSegments:segments];
    _segments = segments;
    [self updateToolTips];
    [self setNeedsDisplay:YES];
}

// Widths in proportion to the sizes, except that every volume stays wide
// enough to be seen and clicked; the others give up the difference.
- (void)placeSegments:(NSArray<DUPoolMapSegment *> *)segments
{
    NSUInteger count = segments.count;
    if (count == 0) {
        return;
    }
    NSRect bar = [self barRect];
    CGFloat width = MAX(NSWidth(bar), 0.0);
    CGFloat widths[count];
    BOOL raised[count];
    for (NSUInteger i = 0; i < count; i++) {
        raised[i] = NO;
    }
    CGFloat minimum = MIN(kMinimumBlockWidth, floor(width / (CGFloat)count));
    BOOL again = YES;
    while (again) {
        again = NO;
        CGFloat left = width;
        double rest = 0.0;
        for (NSUInteger i = 0; i < count; i++) {
            if (raised[i]) {
                left -= minimum;
            } else {
                rest += (double)[segments[i] totalBytes];
            }
        }
        for (NSUInteger i = 0; i < count; i++) {
            if (raised[i]) {
                widths[i] = minimum;
                continue;
            }
            widths[i] = rest > 0.0
                ? (CGFloat)((double)[segments[i] totalBytes] / rest * left) : 0.0;
            if (segments[i].identifier != nil && widths[i] < minimum) {
                raised[i] = YES;
                again = YES;
            }
        }
    }
    double position = 0.0;
    for (NSUInteger i = 0; i < count; i++) {
        DUPoolMapSegment *segment = segments[i];
        // Rounding the running sum keeps the blocks gapless and complete.
        CGFloat start = round(position);
        position += widths[i];
        CGFloat end = i + 1 == count ? width : round(position);
        NSRect rect = NSMakeRect(NSMinX(bar) + start, NSMinY(bar),
                                 MAX(end - start, 0.0), NSHeight(bar));
        segment.rect = rect;
        double total = (double)[segment totalBytes];
        CGFloat snapshotWidth = total > 0 ? floor(NSWidth(rect) *
            (double)segment.snapshotBytes / total) : 0;
        CGFloat reserveWidth = total > 0 ? floor(NSWidth(rect) *
            (double)segment.reserveBytes / total) : 0;
        segment.reserveRect = NSMakeRect(NSMaxX(rect) - reserveWidth,
                                         NSMinY(rect), reserveWidth,
                                         NSHeight(rect));
        segment.snapshotRect = NSMakeRect(
            NSMinX(segment.reserveRect) - snapshotWidth, NSMinY(rect),
            snapshotWidth, NSHeight(rect));
    }
}

- (NSString *)descriptionOfSegment:(DUPoolMapSegment *)segment
{
    if (segment.identifier == nil) {
        return [NSString stringWithFormat:NSLocalizedString(
            @"Free Space: %@", nil), DUZFSSize(segment.ownBytes)];
    }
    NSMutableString *text = [NSMutableString stringWithFormat:
        NSLocalizedString(@"%@: %@", @"volume and its size"), segment.title,
        DUZFSSize(segment.ownBytes)];
    if (segment.snapshotBytes > 0) {
        [text appendFormat:NSLocalizedString(@"\nSnapshots: %@", nil),
              DUZFSSize(segment.snapshotBytes)];
    }
    if (segment.reserveBytes > 0) {
        [text appendFormat:NSLocalizedString(@"\nReserved, not used yet: %@", nil),
              DUZFSSize(segment.reserveBytes)];
    }
    return text;
}

- (void)updateToolTips
{
    [self removeAllToolTips];
    for (NSUInteger i = 0; i < _segments.count; i++) {
        if (NSWidth(_segments[i].rect) > 0) {
            [self addToolTipRect:_segments[i].rect owner:self userData:(void *)i];
        }
    }
}

- (NSString *)view:(NSView *)view
    stringForToolTip:(NSToolTipTag)tag
               point:(NSPoint)point
            userData:(void *)data
{
    NSUInteger index = (NSUInteger)data;
    return index < _segments.count
        ? [self descriptionOfSegment:_segments[index]] : @"";
}

// Centered text, only where all of it fits.
- (void)drawText:(NSString *)text inRect:(NSRect)rect baseline:(CGFloat)y
{
    NSDictionary *attributes = @{
        NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_11,
        NSForegroundColorAttributeName : [NSColor blackColor] };
    NSSize size = [text sizeWithAttributes:attributes];
    if (size.width + METRICS_SPACE_8 <= NSWidth(rect)) {
        [text drawAtPoint:NSMakePoint(NSMidX(rect) - size.width / 2.0, y)
           withAttributes:attributes];
    }
}

- (void)drawHatchInRect:(NSRect)rect
{
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRect:rect] addClip];
    NSBezierPath *lines = [NSBezierPath bezierPath];
    for (CGFloat x = NSMinX(rect) - NSHeight(rect); x < NSMaxX(rect);
         x += kHatchSpacing) {
        [lines moveToPoint:NSMakePoint(x, NSMinY(rect))];
        [lines lineToPoint:NSMakePoint(x + NSHeight(rect), NSMaxY(rect))];
    }
    [[NSColor darkGrayColor] setStroke];
    [lines stroke];
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawRect:(NSRect)dirty
{
    NSColor *own = [NSColor colorWithCalibratedRed:0.56 green:0.72
                                              blue:0.90 alpha:1.0];
    NSColor *snapshots = [NSColor colorWithCalibratedRed:0.80 green:0.87
                                                    blue:0.96 alpha:1.0];
    NSRect bar = [self barRect];
    [[NSColor whiteColor] setFill];
    NSRectFill(bar);
    for (DUPoolMapSegment *segment in _segments) {
        NSRect rect = segment.rect;
        if (segment.identifier == nil || NSWidth(rect) <= 0) {
            continue;
        }
        [own setFill];
        NSRectFill(rect);
        [snapshots setFill];
        NSRectFill(segment.snapshotRect);
        [[NSColor whiteColor] setFill];
        NSRectFill(segment.reserveRect);
        [self drawHatchInRect:segment.reserveRect];
        [[NSColor darkGrayColor] setFill];
        NSRectFill(NSMakeRect(NSMaxX(rect) - 1, NSMinY(rect), 1, NSHeight(rect)));
    }
    for (DUPoolMapSegment *segment in _segments) {
        NSRect rect = segment.rect;
        [self drawText:segment.title inRect:rect baseline:NSMidY(rect)];
        [self drawText:DUZFSSize([segment totalBytes]) inRect:rect
              baseline:NSMidY(rect) - METRICS_SPACE_16];
        if (segment.identifier != nil &&
            [segment.identifier isEqualToString:_selectedIdentifier]) {
            NSBezierPath *border =
                [NSBezierPath bezierPathWithRect:NSInsetRect(rect, 1, 1)];
            border.lineWidth = 2.0;
            [[NSColor blackColor] setStroke];
            [border stroke];
        }
    }
    [[NSColor darkGrayColor] setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:bar
                                     xRadius:kBarCornerRadius
                                     yRadius:kBarCornerRadius] stroke];
}

- (void)mouseDown:(NSEvent *)event
{
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    for (DUPoolMapSegment *segment in _segments) {
        if (segment.identifier != nil && NSPointInRect(point, segment.rect)) {
            self.selectedIdentifier = segment.identifier;
            [self.delegate poolMapView:self
         didSelectVolumeWithIdentifier:segment.identifier];
            return;
        }
    }
}

@end

#pragma mark - Controls

NSTextField *DUZFSLabel(NSString *text)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    label.editable = NO;
    label.selectable = NO;
    label.bezeled = NO;
    label.drawsBackground = NO;
    label.stringValue = text ?: @"";
    label.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [label sizeToFit];
    return label;
}

NSTextField *DUZFSNote(NSString *text)
{
    NSTextField *note = DUZFSLabel(text);
    [note.cell setWraps:YES];
    return note;
}

CGFloat DUZFSTextHeight(NSTextField *note, CGFloat width)
{
    if (note.stringValue.length == 0) {
        return 0;
    }
    // The cell keeps a small inset on both sides of the text.
    NSRect used = [note.stringValue
        boundingRectWithSize:NSMakeSize(MAX(width - METRICS_SPACE_8, 1),
                                        CGFLOAT_MAX)
                     options:NSStringDrawingUsesLineFragmentOrigin
                  attributes:@{ NSFontAttributeName : note.font }];
    return ceil(NSHeight(used)) + 2;
}

static CGFloat TitleWidth(NSButton *button)
{
    NSSize size = [button.title sizeWithAttributes:
        @{ NSFontAttributeName : button.font }];
    return ceil(size.width) + 2 * METRICS_BUTTON_TITLE_MIN_MARGIN;
}

void DUZFSSetButtonTitle(NSButton *button, NSString *title)
{
    button.title = title;
    NSRect frame = button.frame;
    frame.size.width = MAX(METRICS_BUTTON_MIN_WIDTH, TitleWidth(button));
    frame.size.height = METRICS_BUTTON_HEIGHT;
    button.frame = frame;
}

NSButton *DUZFSButton(NSString *title, id target, SEL action)
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    button.bezelStyle = NSRoundedBezelStyle;
    button.font = METRICS_FONT_SYSTEM_REGULAR_13;
    button.target = target;
    button.action = action;
    DUZFSSetButtonTitle(button, title);
    return button;
}

NSButton *DUZFSSmallButton(NSString *title, id target, SEL action)
{
    NSButton *button = DUZFSButton(title, target, action);
    button.font = METRICS_FONT_SYSTEM_BOLD_13;
    button.frame = NSMakeRect(0, 0, 30, METRICS_BUTTON_HEIGHT);
    return button;
}

void DUZFSAddChoice(NSPopUpButton *popup, NSString *title)
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title ?: @""
                                                  action:NULL
                                           keyEquivalent:@""];
    // As items the popup makes itself: no check mark drawn before the title.
    item.onStateImage = nil;
    item.mixedStateImage = nil;
    [popup.menu addItem:item];
}

NSString *DUZFSSize(unsigned long long bytes)
{
    return [DUParsing humanReadableSizeFromBytes:bytes];
}

NSTableView *DUZFSTable(NSArray<NSArray *> *columns,
                        id<NSTableViewDataSource, NSTableViewDelegate> owner,
                        NSScrollView **scrollView)
{
    NSTableView *table = [[NSTableView alloc]
        initWithFrame:NSMakeRect(0, 0, 100, 100)];
    for (NSArray *entry in columns) {
        NSTableColumn *column =
            [[NSTableColumn alloc] initWithIdentifier:entry[0]];
        [column.headerCell setStringValue:entry[1]];
        column.editable = NO;
        [table addTableColumn:column];
    }
    table.dataSource = owner;
    table.delegate = owner;
    table.allowsColumnReordering = NO;
    NSScrollView *scroll = [[NSScrollView alloc]
        initWithFrame:NSMakeRect(0, 0, 100, 100)];
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    scroll.documentView = table;
    *scrollView = scroll;
    return table;
}

void DUZFSFitColumns(NSTableView *table, NSArray<NSArray *> *columns)
{
    CGFloat total = 0;
    for (NSArray *entry in columns) {
        total += [entry[2] doubleValue];
    }
    CGFloat width = NSWidth(table.enclosingScrollView.contentView.frame) -
        columns.count * table.intercellSpacing.width;
    for (NSArray *entry in columns) {
        NSTableColumn *column = [table tableColumnWithIdentifier:entry[0]];
        column.width = floor(width * [entry[2] doubleValue] / total);
    }
    [table sizeLastColumnToFit];
}

CGFloat DUZFSLayoutButtons(NSArray<NSButton *> *left, NSButton *right,
                           CGFloat width)
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat gap = METRICS_BUTTON_HORIZ_INTERSPACE;
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat rightEdge = width - side;
    // Rows of left buttons, top to bottom.
    NSMutableArray<NSMutableArray<NSButton *> *> *rows = [NSMutableArray array];
    CGFloat x = 0;
    for (NSButton *button in left) {
        if (button.isHidden) {
            continue;
        }
        if (rows.count == 0 ||
            x + gap + NSWidth(button.frame) > width - 2 * side) {
            [rows addObject:[NSMutableArray array]];
            x = -gap;
        }
        x += gap + NSWidth(button.frame);
        [rows.lastObject addObject:button];
    }
    CGFloat top = y;
    NSUInteger remaining = rows.count;
    if (right != nil && !right.isHidden) {
        [right setFrameOrigin:NSMakePoint(rightEdge - NSWidth(right.frame), y)];
        top = y + METRICS_BUTTON_HEIGHT;
        // The lowest row shares the line of `right` when both fit.
        if (remaining > 0 && side + x + gap > NSMinX(right.frame)) {
            y += METRICS_BUTTON_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE;
        }
    }
    while (remaining > 0) {
        CGFloat position = side;
        for (NSButton *button in rows[--remaining]) {
            [button setFrameOrigin:NSMakePoint(position, y)];
            position += NSWidth(button.frame) + gap;
        }
        top = y + METRICS_BUTTON_HEIGHT;
        y += METRICS_BUTTON_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE;
    }
    return top;
}

BOOL DUZFSConfirm(NSString *title, NSString *message, NSString *action)
{
    // "%@" keeps names with a percent sign out of the format.
    return NSRunAlertPanel(title, @"%@", NSLocalizedString(@"Cancel", nil),
                           action, nil, message) == NSAlertAlternateReturn;
}

#pragma mark - Running commands

@interface DUZFSRunner ()
@property (nonatomic, strong) DUStorageManager *manager;
@property (nonatomic, strong) DUOperationLogView *logView;
@property (nonatomic, readwrite, getter=isRunning) BOOL running;
@property (nonatomic, copy) NSString *lastMessage;
@end

@implementation DUZFSRunner

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView
{
    if ((self = [super init]) != nil) {
        _manager = manager;
        _logView = logView;
    }
    return self;
}

- (void)setRunning:(BOOL)running
{
    _running = running;
    if (_stateChanged != nil) {
        _stateChanged();
    }
}

- (void)run:(DUZFSAction *)action
{
    [self run:action handled:nil completion:nil];
}

- (void)finish:(NSError *)error
        action:(DUZFSAction *)action
       handled:(BOOL (^)(NSError *))handled
    completion:(void (^)(NSError *))completion
{
    self.running = NO;
    [_logView appendLine:error == nil
        ? [NSString stringWithFormat:NSLocalizedString(@"%@ finished.", nil),
                    action.title]
        : [NSString stringWithFormat:NSLocalizedString(@"%@ failed: %@", nil),
                    action.title, DUErrorAlertText(error)]];
    if (completion != nil) {
        completion(error);
    }
    if (error != nil && (handled == nil || !handled(error))) {
        NSRunAlertPanel(action.title, @"%@", NSLocalizedString(@"OK", nil),
                        nil, nil, DUErrorAlertText(error));
    }
}

- (void)run:(DUZFSAction *)action
    handled:(BOOL (^)(NSError *))handled
 completion:(void (^)(NSError *))completion
{
    if (_running) {
        return;
    }
    self.lastMessage = nil;
    self.running = YES;
    [_logView appendLine:action.title];
    NSError *startError = nil;
    DUOperation *operation = [_manager
        performZFSAction:action
              onProgress:^(double progress, NSString *message) {
                  // The operation strip shows the fraction.
                  (void)progress;
                  if (message.length > 0 &&
                      ![message isEqualToString:self.lastMessage]) {
                      self.lastMessage = message;
                      [self.logView appendLine:message];
                  }
              }
            onCompletion:^(NSError *error) {
                [self finish:error action:action handled:handled
                  completion:completion];
            }
                   error:&startError];
    if (operation == nil) {
        [self finish:startError action:action handled:handled
          completion:completion];
    }
}

@end

#pragma mark - Form panel

static const CGFloat kFormFieldWidth = 220.0;
static const CGFloat kSizeFieldWidth = 90.0;
static const CGFloat kUnitWidth = 70.0;

@interface DUFormRow : NSObject
@property (nonatomic, strong) NSTextField *label;
@property (nonatomic, strong) NSView *control;
@property (nonatomic, strong) NSView *trailing;
@property (nonatomic) BOOL note;
@end
@implementation DUFormRow
@end

@implementation DUFormPanel {
    NSString *_title;
    NSMutableArray<DUFormRow *> *_rows;
    NSString *_extraTitle;
    NSTextField *_problem;
    NSPanel *_panel;
}

- (instancetype)initWithTitle:(NSString *)title
{
    if ((self = [super init]) != nil) {
        _title = [title copy];
        _rows = [NSMutableArray array];
    }
    return self;
}

- (DUFormRow *)addRow:(NSString *)label control:(NSView *)control
{
    DUFormRow *row = [[DUFormRow alloc] init];
    row.label = label != nil ? DUZFSLabel(label) : nil;
    row.control = control;
    [_rows addObject:row];
    return row;
}

- (void)addNote:(NSString *)text
{
    [self addRow:nil control:DUZFSNote(text)].note = YES;
}

- (NSTextField *)addFieldWithLabel:(NSString *)label value:(NSString *)value
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(
        0, 0, kFormFieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    field.font = METRICS_FONT_SYSTEM_REGULAR_13;
    field.stringValue = value ?: @"";
    [self addRow:label control:field];
    return field;
}

- (NSSecureTextField *)addSecureFieldWithLabel:(NSString *)label
{
    NSSecureTextField *field = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(
        0, 0, kFormFieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [self addRow:label control:field];
    return field;
}

- (NSPopUpButton *)addPopUpWithLabel:(NSString *)label
{
    NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(
        0, 0, kFormFieldWidth, METRICS_BUTTON_HEIGHT)];
    popup.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [self addRow:label control:popup];
    return popup;
}

- (NSTextField *)addSizeFieldWithLabel:(NSString *)label
                                 bytes:(unsigned long long)bytes
                                 units:(NSPopUpButton **)units
{
    NSPopUpButton *popup = [[NSPopUpButton alloc]
        initWithFrame:NSMakeRect(0, 0, kUnitWidth, METRICS_BUTTON_HEIGHT)];
    unsigned long long scale = 1024ull * 1024ull;
    for (NSString *unit in @[ @"MB", @"GB", @"TB" ]) {
        [popup addItemWithTitle:unit];
        popup.lastItem.representedObject = @(scale);
        scale *= 1024ull;
    }
    // The largest unit that keeps the number above one; GB when empty.
    NSInteger index = 1;
    if (bytes > 0) {
        index = 0;
        while (index < 2 && bytes >=
               [[popup itemAtIndex:index + 1].representedObject
                   unsignedLongLongValue]) {
            index++;
        }
    }
    [popup selectItemAtIndex:index];
    NSString *value = @"";
    if (bytes > 0) {
        value = [NSString stringWithFormat:@"%.10g", (double)bytes /
            [popup.selectedItem.representedObject doubleValue]];
    }
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(
        0, 0, kSizeFieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    field.stringValue = value;
    [self addRow:label control:field].trailing = popup;
    *units = popup;
    return field;
}

- (NSButton *)addToggle:(NSString *)title type:(NSButtonType)type
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    button.buttonType = type;
    button.title = title;
    button.font = METRICS_FONT_SYSTEM_REGULAR_13;
    [button sizeToFit];
    [self addRow:nil control:button];
    return button;
}

- (NSButton *)addCheckbox:(NSString *)title checked:(BOOL)checked
{
    NSButton *box = [self addToggle:title type:NSSwitchButton];
    box.state = checked ? NSOnState : NSOffState;
    return box;
}

- (NSButton *)addRadio:(NSString *)title
{
    NSButton *radio = [self addToggle:title type:NSRadioButton];
    radio.target = self;
    radio.action = @selector(radioClicked:);
    return radio;
}

// Radio buttons only exclude each other inside one matrix.
- (void)radioClicked:(id)sender
{
    for (DUFormRow *row in _rows) {
        NSButton *button = (NSButton *)row.control;
        if ([button isKindOfClass:[NSButton class]] &&
            button.action == @selector(radioClicked:)) {
            button.state = button == sender ? NSOnState : NSOffState;
        }
    }
    if (_radioChanged != nil) {
        _radioChanged();
    }
}

- (void)addExtraButton:(NSString *)title
{
    _extraTitle = [title copy];
}

- (void)accept:(id)sender
{
    NSString *problem = _validate != nil ? _validate() : nil;
    if (problem == nil) {
        [NSApp stopModalWithCode:DUFormPanelOK];
        return;
    }
    // The sentence may need more lines than the row holds.
    _problem.stringValue = problem;
    [self layout];
}

- (void)cancel:(id)sender
{
    [NSApp stopModalWithCode:DUFormPanelCancel];
}

- (void)extra:(id)sender
{
    [NSApp stopModalWithCode:DUFormPanelExtra];
}

- (void)layout
{
    NSMutableArray<NSView *> *labels = [NSMutableArray array];
    CGFloat controls = kFormFieldWidth;
    for (DUFormRow *row in _rows) {
        if (row.label != nil) {
            [labels addObject:row.label];
        } else if (!row.note) {
            controls = MAX(controls, NSWidth(row.control.frame));
        }
    }
    CGFloat labelWidth = 0;
    for (NSView *label in labels) {
        labelWidth = MAX(labelWidth, NSWidth(label.frame));
    }
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat column = labels.count > 0 ? labelWidth + METRICS_SPACE_8 : 0;
    NSButton *ok = [_panel.contentView viewWithTag:DUFormPanelOK];
    NSButton *cancel = [_panel.contentView viewWithTag:100];
    NSButton *extra = [_panel.contentView viewWithTag:DUFormPanelExtra];
    CGFloat buttons = NSWidth(ok.frame) + NSWidth(cancel.frame) +
        METRICS_BUTTON_HORIZ_INTERSPACE +
        (extra != nil ? NSWidth(extra.frame) + METRICS_SPACE_24 : 0);
    CGFloat inner = MAX(MAX(column + controls, buttons), 320.0);
    CGFloat width = inner + 2 * side;

    CGFloat height = METRICS_CONTENT_TOP_MARGIN;
    NSMutableArray<NSNumber *> *heights = [NSMutableArray array];
    for (DUFormRow *row in _rows) {
        CGFloat rowHeight = row.note
            ? DUZFSTextHeight((NSTextField *)row.control, inner)
            : MAX(NSHeight(row.control.frame), METRICS_RADIO_BUTTON_SIZE);
        [heights addObject:@(rowHeight)];
        height += rowHeight + METRICS_SPACE_8;
    }
    CGFloat problemHeight = DUZFSTextHeight(_problem, inner);
    height += problemHeight + METRICS_SPACE_12 + METRICS_BUTTON_HEIGHT +
        METRICS_CONTENT_BOTTOM_MARGIN;
    [_panel setContentSize:NSMakeSize(width, height)];

    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        DUFormRow *row = _rows[i];
        CGFloat rowHeight = heights[i].doubleValue;
        y -= rowHeight;
        if (row.note) {
            row.control.frame = NSMakeRect(side, y, inner, rowHeight);
        } else {
            [row.control setFrameOrigin:NSMakePoint(
                side + column,
                y + floor((rowHeight - NSHeight(row.control.frame)) / 2))];
            [row.label setFrameOrigin:NSMakePoint(
                side + labelWidth - NSWidth(row.label.frame),
                y + floor((rowHeight - NSHeight(row.label.frame)) / 2))];
            [row.trailing setFrameOrigin:NSMakePoint(
                NSMaxX(row.control.frame) + METRICS_SPACE_8,
                y + floor((rowHeight - NSHeight(row.trailing.frame)) / 2))];
        }
        y -= METRICS_SPACE_8;
    }
    _problem.frame = NSMakeRect(side, y - problemHeight, inner, problemHeight);
    [ok setFrameOrigin:NSMakePoint(width - side - NSWidth(ok.frame),
                                   METRICS_CONTENT_BOTTOM_MARGIN)];
    [cancel setFrameOrigin:NSMakePoint(
        NSMinX(ok.frame) - METRICS_BUTTON_HORIZ_INTERSPACE - NSWidth(cancel.frame),
        METRICS_CONTENT_BOTTOM_MARGIN)];
    [extra setFrameOrigin:NSMakePoint(side, METRICS_CONTENT_BOTTOM_MARGIN)];
    [_panel.contentView setNeedsDisplay:YES];
}

- (NSPanel *)panelWithButton:(NSString *)title
{
    _panel = [[NSPanel alloc]
        initWithContentRect:NSMakeRect(0, 0, 400, 300)
                  styleMask:NSTitledWindowMask
                    backing:NSBackingStoreBuffered
                      defer:NO];
    _panel.title = _title;
    _panel.releasedWhenClosed = NO;
    NSView *content = _panel.contentView;
    for (DUFormRow *row in _rows) {
        [content addSubview:row.control];
        if (row.label != nil) {
            [content addSubview:row.label];
        }
        if (row.trailing != nil) {
            [content addSubview:row.trailing];
        }
    }
    _problem = DUZFSNote(@"");
    _problem.textColor = [NSColor redColor];
    [content addSubview:_problem];
    NSButton *ok = DUZFSButton(title, self, @selector(accept:));
    ok.tag = DUFormPanelOK;
    ok.keyEquivalent = @"\r";
    NSButton *cancel = DUZFSButton(NSLocalizedString(@"Cancel", nil), self,
                                   @selector(cancel:));
    cancel.tag = 100;
    cancel.keyEquivalent = @"\e";
    [content addSubview:ok];
    [content addSubview:cancel];
    if (_extraTitle != nil) {
        NSButton *extra = DUZFSButton(_extraTitle, self, @selector(extra:));
        extra.tag = DUFormPanelExtra;
        [content addSubview:extra];
    }
    [self layout];
    for (DUFormRow *row in _rows) {
        if ([row.control isKindOfClass:[NSTextField class]] &&
            [(NSTextField *)row.control isEditable]) {
            _panel.initialFirstResponder = row.control;
            [_panel makeFirstResponder:row.control];
            break;
        }
    }
    return _panel;
}

- (DUFormPanelResult)runWithButton:(NSString *)title
{
    NSPanel *panel = [self panelWithButton:title];
    [panel center];
    NSInteger code = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    return (DUFormPanelResult)code;
}

@end

BOOL DUZFSBytesFromField(NSTextField *field, NSPopUpButton *units,
                         unsigned long long *bytes)
{
    *bytes = 0;
    NSString *text = [[DUParsing trimmedString:field.stringValue]
        stringByReplacingOccurrencesOfString:@"," withString:@"."];
    if (text.length == 0) {
        return YES;
    }
    NSScanner *scanner = [NSScanner scannerWithString:text];
    scanner.locale = nil;
    double value = 0;
    if (![scanner scanDouble:&value] || !scanner.isAtEnd || value < 0) {
        return NO;
    }
    *bytes = (unsigned long long)llround(
        value * [units.selectedItem.representedObject doubleValue]);
    return YES;
}
