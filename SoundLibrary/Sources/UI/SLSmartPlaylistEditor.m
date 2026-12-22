/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLSmartPlaylistEditor.h"
#import "SLSmartRules.h"
#import "SLLayout.h"

static const CGFloat kWidth = 640;
// The height the panel is made with; -layoutPanel gives it the height its
// rules need before it is shown
static const CGFloat kStartHeight = 100;
// Every line of the editor is as tall as its text fields; the pop-up
// buttons and checkboxes are centered on it
static const CGFloat kLineHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
static const CGFloat kMatchPopUpWidth = 70;
static const CGFloat kFieldPopUpWidth = 130;
static const CGFloat kOpPopUpWidth = 150;
static const CGFloat kRangeEndWidth = 70;
// A plus or minus sign with room for the button's round ends
static const CGFloat kRuleButtonWidth = 28;
static const CGFloat kLimitFieldWidth = 50;
static const CGFloat kLimitUnitWidth = 90;
static const CGFloat kOrderPopUpWidth = 200;

/// The controls of one rule.
@interface SLRuleRow : NSObject
@property (nonatomic, strong) NSView *view;
@property (nonatomic, strong) NSPopUpButton *field;
@property (nonatomic, strong) NSPopUpButton *op;
@property (nonatomic, strong) NSTextField *value;
@property (nonatomic, strong) NSTextField *toLabel;
@property (nonatomic, strong) NSTextField *value2;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *addButton;
@end

@implementation SLRuleRow
@end

/// What the rules' fields, operators, limit units and orders are called on
/// screen; the rules keep the names a library file uses.
static NSString *titleOfKey(NSString *key)
{
    static NSDictionary *titles;
    if (titles == nil) {
        titles = @{
            SLRuleFieldName: NSLocalizedString(@"Name", nil),
            SLRuleFieldArtist: NSLocalizedString(@"Artist", nil),
            SLRuleFieldAlbumArtist: NSLocalizedString(@"Album Artist", nil),
            SLRuleFieldAlbum: NSLocalizedString(@"Album", nil),
            SLRuleFieldGenre: NSLocalizedString(@"Genre", nil),
            SLRuleFieldComposer: NSLocalizedString(@"Composer", nil),
            SLRuleFieldComments: NSLocalizedString(@"Comments", nil),
            SLRuleFieldKind: NSLocalizedString(@"Kind", nil),
            SLRuleFieldYear: NSLocalizedString(@"Year", nil),
            SLRuleFieldRatingName: NSLocalizedString(@"Rating", nil),
            SLRuleFieldPlayCount: NSLocalizedString(@"Play Count", nil),
            SLRuleFieldTrackNumber: NSLocalizedString(@"Track Number", nil),
            SLRuleFieldBitRate: NSLocalizedString(@"Bit Rate", nil),
            SLRuleFieldTime: NSLocalizedString(@"Time", nil),
            SLRuleFieldLastPlayed: NSLocalizedString(@"Last Played", nil),
            SLRuleFieldDateAdded: NSLocalizedString(@"Date Added", nil),
            SLRuleOpContains: NSLocalizedString(@"contains", nil),
            SLRuleOpDoesNotContain: NSLocalizedString(@"does not contain", nil),
            SLRuleOpIs: NSLocalizedString(@"is", nil),
            SLRuleOpIsNot: NSLocalizedString(@"is not", nil),
            SLRuleOpStartsWith: NSLocalizedString(@"starts with", nil),
            SLRuleOpEndsWith: NSLocalizedString(@"ends with", nil),
            SLRuleOpGreaterThan: NSLocalizedString(@"is greater than", nil),
            SLRuleOpLessThan: NSLocalizedString(@"is less than", nil),
            SLRuleOpInRange: NSLocalizedString(@"is in the range", nil),
            SLRuleOpInLastDays: NSLocalizedString(@"is in the last days", nil),
            SLRuleOpNotInLastDays: NSLocalizedString(@"is not in the last days", nil),
            SLRuleOpBefore: NSLocalizedString(@"is before", nil),
            SLRuleOpAfter: NSLocalizedString(@"is after", nil),
            SLLimitSongs: NSLocalizedString(@"songs", nil),
            SLLimitMinutes: NSLocalizedString(@"minutes", nil),
            SLLimitHours: NSLocalizedString(@"hours", nil),
            SLLimitMB: NSLocalizedString(@"MB", nil),
            SLLimitGB: NSLocalizedString(@"GB", nil),
            SLSelectRandom: NSLocalizedString(@"random", nil),
            SLSelectName: NSLocalizedString(@"name", nil),
            SLSelectAlbum: NSLocalizedString(@"album", nil),
            SLSelectArtist: NSLocalizedString(@"artist", nil),
            SLSelectHighestRating: NSLocalizedString(@"highest rating", nil),
            SLSelectLowestRating: NSLocalizedString(@"lowest rating", nil),
            SLSelectMostPlayed: NSLocalizedString(@"most often played", nil),
            SLSelectLeastPlayed: NSLocalizedString(@"least often played", nil),
            SLSelectMostRecentlyPlayed: NSLocalizedString(@"most recently played", nil),
            SLSelectLeastRecentlyPlayed: NSLocalizedString(@"least recently played", nil),
            SLSelectMostRecentlyAdded: NSLocalizedString(@"most recently added", nil),
            SLSelectLeastRecentlyAdded: NSLocalizedString(@"least recently added", nil),
        };
    }
    return titles[key] ?: key;
}

/// Fills a pop-up with the titles of keys, each item keeping its key.
static void fillWithKeys(NSPopUpButton *popUp, NSArray *keys)
{
    [popUp removeAllItems];
    for (NSString *key in keys) {
        [popUp addItemWithTitle:titleOfKey(key)];
        [[popUp lastItem] setRepresentedObject:key];
    }
}

static NSString *chosenKey(NSPopUpButton *popUp)
{
    return [[popUp selectedItem] representedObject];
}

static void chooseKey(NSPopUpButton *popUp, NSString *key)
{
    NSInteger i = [popUp indexOfItemWithRepresentedObject:key];
    if (i >= 0) {
        [popUp selectItemAtIndex:i];
    }
}

static NSDateFormatter *ruleDateFormatter(void)
{
    static NSDateFormatter *f;
    if (f == nil) {
        f = [[NSDateFormatter alloc] init];
        [f setDateFormat:@"M/d/yyyy"];
    }
    return f;
}

@implementation SLSmartPlaylistEditor {
    NSPanel *_panel;
    NSButton *_matchCheck;
    NSPopUpButton *_matchPopUp;
    NSView *_rulesView;
    NSMutableArray *_rows;
    NSButton *_limitCheck;
    NSTextField *_limitField;
    NSPopUpButton *_limitUnit;
    NSPopUpButton *_limitOrder;
    NSButton *_liveCheck;
    NSTextField *_nameField;
    NSView *_bottomView;
    NSTextField *_matchRest;
    NSTextField *_selectedBy;
    NSTextField *_nameLabel;
    NSArray *_buttons;
}

// Places VIEW at X, centered on the line whose top is TOP
static void placeOnLine(NSView *view, CGFloat x, CGFloat top)
{
    [view setFrameOrigin:NSMakePoint(x, top - kLineHeight + floor((kLineHeight - NSHeight([view frame])) / 2))];
}

// The x just right of VIEW, SPACE away
static CGFloat after(NSView *view, CGFloat space)
{
    return NSMaxX([view frame]) + space;
}

- (NSButton *)buttonWithTitle:(NSString *)title width:(CGFloat)width action:(SEL)action
{
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, width, METRICS_BUTTON_HEIGHT)];
    [b setTitle:title];
    [b setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTarget:self];
    [b setAction:action];
    return b;
}

- (NSTextField *)fieldWithWidth:(CGFloat)width
{
    return [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, width, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
}

- (void)buildPanel
{
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, kStartHeight)
                                        styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    [_panel setTitle:NSLocalizedString(@"Smart Playlist", nil)];
    NSView *content = [_panel contentView];

    _matchCheck = SLMakeCheckbox(NSLocalizedString(@"Match", nil), self, @selector(matchChanged:));
    [_matchCheck setState:NSOnState];
    _matchPopUp = SLMakePopUp(@[NSLocalizedString(@"all", nil), NSLocalizedString(@"any", nil)], kMatchPopUpWidth, nil, NULL);
    _matchRest = SLMakeLabel(NSLocalizedString(@"of the following rules:", nil), nil);
    for (NSView *v in @[_matchCheck, _matchPopUp, _matchRest]) {
        [content addSubview:v];
    }

    _rulesView = [[NSView alloc] initWithFrame:NSZeroRect];
    [content addSubview:_rulesView];

    _bottomView = [[NSView alloc] initWithFrame:NSZeroRect];
    _limitCheck = SLMakeCheckbox(NSLocalizedString(@"Limit to", nil), self, @selector(limitChanged:));
    _limitField = [self fieldWithWidth:kLimitFieldWidth];
    _limitUnit = SLMakePopUp(@[], kLimitUnitWidth, nil, NULL);
    fillWithKeys(_limitUnit, [SLSmartRules limitUnits]);
    _selectedBy = SLMakeLabel(NSLocalizedString(@"selected by", nil), nil);
    _limitOrder = SLMakePopUp(@[], kOrderPopUpWidth, nil, NULL);
    fillWithKeys(_limitOrder, [SLSmartRules selectionOrders]);
    _liveCheck = SLMakeCheckbox(NSLocalizedString(@"Live updating", nil), nil, NULL);
    _nameLabel = SLMakeLabel(NSLocalizedString(@"Name:", nil), nil);
    _nameField = [self fieldWithWidth:0];
    NSButton *cancel = SLMakePushButton(NSLocalizedString(@"Cancel", nil), self, @selector(cancel:));
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = SLMakePushButton(@"OK", self, @selector(ok:));
    [ok setKeyEquivalent:@"\r"];
    _buttons = @[cancel, ok];
    for (NSView *v in @[_limitCheck, _limitField, _limitUnit, _selectedBy, _limitOrder, _liveCheck,
                        _nameLabel, _nameField, cancel, ok]) {
        [_bottomView addSubview:v];
    }
    [content addSubview:_bottomView];
}

- (SLRuleRow *)makeRow
{
    SLRuleRow *row = [[SLRuleRow alloc] init];
    row.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, kLineHeight)];
    row.field = SLMakePopUp(@[], kFieldPopUpWidth, self, @selector(fieldChanged:));
    fillWithKeys(row.field, [SLSmartRules fields]);
    row.op = SLMakePopUp(@[], kOpPopUpWidth, self, @selector(opChanged:));
    row.value = [self fieldWithWidth:0];
    row.toLabel = SLMakeLabel(NSLocalizedString(@"to", nil), nil);
    row.value2 = [self fieldWithWidth:kRangeEndWidth];
    row.removeButton = [self buttonWithTitle:@"-" width:kRuleButtonWidth action:@selector(removeRule:)];
    row.addButton = [self buttonWithTitle:@"+" width:kRuleButtonWidth action:@selector(addRule:)];
    [row.removeButton setToolTip:NSLocalizedString(@"Remove this rule", nil)];
    [row.addButton setToolTip:NSLocalizedString(@"Add a rule", nil)];
    placeOnLine(row.field, METRICS_CONTENT_SIDE_MARGIN, kLineHeight);
    placeOnLine(row.op, after(row.field, METRICS_SPACE_8), kLineHeight);
    placeOnLine(row.addButton, kWidth - METRICS_CONTENT_SIDE_MARGIN - kRuleButtonWidth, kLineHeight);
    placeOnLine(row.removeButton, NSMinX([row.addButton frame]) - METRICS_SPACE_8 - kRuleButtonWidth,
                kLineHeight);
    for (NSView *v in @[row.field, row.op, row.value, row.toLabel, row.value2,
                        row.removeButton, row.addButton]) {
        [row.view addSubview:v];
    }
    return row;
}

- (SLRuleRow *)rowOfControl:(id)control
{
    for (SLRuleRow *row in _rows) {
        if ([control superview] == row.view) {
            return row;
        }
    }
    return nil;
}

/// The operators a field offers, keeping the chosen one if it still fits.
- (void)updateOperatorsOfRow:(SLRuleRow *)row
{
    NSString *chosen = chosenKey(row.op);
    NSArray *ops = [SLSmartRules operatorsForField:chosenKey(row.field)];
    fillWithKeys(row.op, ops);
    if (chosen && [ops containsObject:chosen]) {
        chooseKey(row.op, chosen);
    }
    [self updateValuesOfRow:row];
}

- (void)updateValuesOfRow:(SLRuleRow *)row
{
    NSString *op = chosenKey(row.op);
    BOOL range = [op isEqual:SLRuleOpInRange];
    [row.toLabel setHidden:!range];
    [row.value2 setHidden:!range];
    NSString *field = chosenKey(row.field);
    SLRuleFieldType type = [SLSmartRules typeOfField:field];
    NSString *hint = @"";
    if ([op isEqual:SLRuleOpInLastDays] || [op isEqual:SLRuleOpNotInLastDays]) {
        hint = NSLocalizedString(@"days", nil);
    } else if ([op isEqual:SLRuleOpBefore] || [op isEqual:SLRuleOpAfter]) {
        hint = @"m/d/yyyy";
    } else if (type == SLRuleFieldRating) {
        hint = NSLocalizedString(@"stars, 0 to 5", nil);
    } else if ([field isEqual:SLRuleFieldTime]) {
        hint = NSLocalizedString(@"seconds", nil);
    }
    [[row.value cell] setPlaceholderString:hint];
    // The value takes the line up to the buttons, sharing it with the
    // range's end when there is one
    CGFloat valueX = after(row.op, METRICS_SPACE_8);
    CGFloat end = NSMinX([row.removeButton frame]) - METRICS_SPACE_16;
    CGFloat rangeEnd = METRICS_SPACE_8 + NSWidth([row.toLabel frame]) + METRICS_SPACE_8 + kRangeEndWidth;
    [row.value setFrameSize:NSMakeSize(end - valueX - (range ? rangeEnd : 0), METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    placeOnLine(row.value, valueX, kLineHeight);
    placeOnLine(row.toLabel, after(row.value, METRICS_SPACE_8), kLineHeight);
    placeOnLine(row.value2, after(row.toLabel, METRICS_SPACE_8), kLineHeight);
    [row.view setNeedsDisplay:YES];
}

- (void)layoutPanel
{
    NSUInteger count = [_rows count];
    BOOL enabled = [_matchCheck state] == NSOnState;
    // The rules are one group: their lines go METRICS_BUTTON_VERT_INTERSPACE apart
    CGFloat ruleStep = kLineHeight + METRICS_BUTTON_VERT_INTERSPACE;
    CGFloat rulesHeight = count > 0 ? count * ruleStep - METRICS_BUTTON_VERT_INTERSPACE : 0;
    // Below the rules: the limit, live updating, the name and the buttons
    CGFloat bottomHeight = METRICS_SPACE_20 + kLineHeight + METRICS_RADIO_BUTTON_LINE_SPACING
        + METRICS_SPACE_20 + kLineHeight + METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT
        + METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + kLineHeight + METRICS_SPACE_16 + rulesHeight + bottomHeight;
    NSRect frame = [_panel frame];
    NSRect content = NSMakeRect(0, 0, kWidth, height);
    NSRect newFrame = [_panel frameRectForContentRect:content];
    newFrame.origin.x = frame.origin.x;
    newFrame.origin.y = NSMaxY(frame) - newFrame.size.height;
    [_panel setFrame:newFrame display:NO];

    CGFloat top = height - METRICS_CONTENT_TOP_MARGIN;
    placeOnLine(_matchCheck, METRICS_CONTENT_SIDE_MARGIN, top);
    placeOnLine(_matchPopUp, after(_matchCheck, METRICS_SPACE_8), top);
    placeOnLine(_matchRest, after(_matchPopUp, METRICS_SPACE_8), top);
    [_matchPopUp setEnabled:enabled];
    top -= kLineHeight + METRICS_SPACE_16;

    [_rulesView setFrame:NSMakeRect(0, top - rulesHeight, kWidth, rulesHeight)];
    NSUInteger i = 0;
    for (SLRuleRow *row in _rows) {
        if ([row.view superview] != _rulesView) {
            [_rulesView addSubview:row.view];
        }
        [row.view setFrameOrigin:NSMakePoint(0, rulesHeight - i * ruleStep - kLineHeight)];
        // The last rule cannot go: a smart playlist needs one, or none at all
        [row.removeButton setEnabled:enabled && count > 1];
        for (NSControl *c in @[row.field, row.op, row.value, row.value2, row.addButton]) {
            [c setEnabled:enabled];
        }
        i++;
    }

    [_bottomView setFrame:NSMakeRect(0, 0, kWidth, bottomHeight)];
    top = bottomHeight - METRICS_SPACE_20;
    placeOnLine(_limitCheck, METRICS_CONTENT_SIDE_MARGIN, top);
    placeOnLine(_limitField, after(_limitCheck, METRICS_SPACE_8), top);
    placeOnLine(_limitUnit, after(_limitField, METRICS_SPACE_8), top);
    placeOnLine(_selectedBy, after(_limitUnit, METRICS_SPACE_8), top);
    placeOnLine(_limitOrder, after(_selectedBy, METRICS_SPACE_8), top);
    // On the next checkbox baseline, under "Limit to"
    top -= kLineHeight + METRICS_RADIO_BUTTON_LINE_SPACING - METRICS_RADIO_BUTTON_SIZE;
    [_liveCheck setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, top - METRICS_RADIO_BUTTON_SIZE)];
    top -= METRICS_RADIO_BUTTON_SIZE + METRICS_SPACE_20;
    placeOnLine(_nameLabel, METRICS_CONTENT_SIDE_MARGIN, top);
    CGFloat nameX = after(_nameLabel, METRICS_SPACE_8);
    [_nameField setFrameSize:NSMakeSize(kWidth - METRICS_CONTENT_SIDE_MARGIN - nameX,
                                        METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    placeOnLine(_nameField, nameX, top);
    SLPlaceButtonsAtLowerRight(_buttons, kWidth);
    [self limitChanged:nil];
    [[_panel contentView] setNeedsDisplay:YES];
}

- (void)addRowForRule:(SLSmartRule *)rule atIndex:(NSUInteger)index
{
    SLRuleRow *row = [self makeRow];
    NSString *field = rule.field ?: SLRuleFieldArtist;
    chooseKey(row.field, field);
    [self updateOperatorsOfRow:row];
    if (rule.op) {
        chooseKey(row.op, rule.op);
    }
    id value = rule.value;
    if ([value isKindOfClass:[NSDate class]]) {
        value = [ruleDateFormatter() stringFromDate:value];
    }
    [row.value setStringValue:value ? [value description] : @""];
    [row.value2 setStringValue:rule.value2 ? [rule.value2 description] : @""];
    [self updateValuesOfRow:row];
    [_rows insertObject:row atIndex:MIN(index, [_rows count])];
}

- (void)fieldChanged:(id)sender
{
    [self updateOperatorsOfRow:[self rowOfControl:sender]];
}

- (void)opChanged:(id)sender
{
    [self updateValuesOfRow:[self rowOfControl:sender]];
}

- (void)addRule:(id)sender
{
    SLRuleRow *row = [self rowOfControl:sender];
    NSUInteger index = row ? [_rows indexOfObject:row] + 1 : [_rows count];
    [self addRowForRule:[SLSmartRule ruleWithField:SLRuleFieldArtist op:SLRuleOpContains value:@""]
                atIndex:index];
    [self layoutPanel];
}

- (void)removeRule:(id)sender
{
    SLRuleRow *row = [self rowOfControl:sender];
    if (row == nil || [_rows count] < 2) {
        return;
    }
    [row.view removeFromSuperview];
    [_rows removeObject:row];
    [self layoutPanel];
}

- (void)matchChanged:(id)sender
{
    [self layoutPanel];
}

- (void)limitChanged:(id)sender
{
    BOOL on = [_limitCheck state] == NSOnState;
    [_limitField setEnabled:on];
    [_limitUnit setEnabled:on];
    [_limitOrder setEnabled:on];
}

- (void)editRules:(SLSmartRules *)rules name:(NSString *)name
         inWindow:(NSWindow *)window completion:(SLSmartPlaylistCompletion)completion
{
    if (_panel == nil) {
        [self buildPanel];
    }
    for (SLRuleRow *row in _rows) {
        [row.view removeFromSuperview];
    }
    _rows = [NSMutableArray array];
    BOOL fresh = rules == nil;
    [_matchCheck setState:fresh || [rules.rules count] > 0 ? NSOnState : NSOffState];
    [_matchPopUp selectItemAtIndex:rules && !rules.matchAll ? 1 : 0];
    for (SLSmartRule *rule in rules.rules) {
        [self addRowForRule:rule atIndex:[_rows count]];
    }
    if ([_rows count] == 0) {
        [self addRowForRule:[SLSmartRule ruleWithField:SLRuleFieldArtist op:SLRuleOpContains value:@""]
                    atIndex:0];
    }
    [_limitCheck setState:rules.limited ? NSOnState : NSOffState];
    [_limitField setStringValue:rules.limited ? [NSString stringWithFormat:@"%g", rules.limitAmount] : @"25"];
    chooseKey(_limitUnit, rules.limitUnit ?: SLLimitSongs);
    chooseKey(_limitOrder, rules.limitSelectedBy ?: SLSelectRandom);
    [_liveCheck setState:fresh || rules.liveUpdating ? NSOnState : NSOffState];
    [_nameField setStringValue:name ?: @""];
    [_panel setTitle:fresh ? NSLocalizedString(@"New Smart Playlist", nil) : NSLocalizedString(@"Edit Smart Playlist", nil)];
    [self layoutPanel];

    // In front of the main window, near its top
    NSRect parent = [window frame];
    NSRect frame = [_panel frame];
    frame.origin.x = NSMidX(parent) - frame.size.width / 2;
    frame.origin.y = NSMaxY(parent) - frame.size.height - 80;
    [_panel setFrame:frame display:NO];
    [_panel makeFirstResponder:[(SLRuleRow *)_rows[0] value]];

    NSInteger answer = [NSApp runModalForWindow:_panel];
    [_panel orderOut:nil];
    if (answer != NSModalResponseOK) {
        completion(nil, nil);
        return;
    }
    completion([self rulesFromControls], [self chosenName:name]);
}

- (NSString *)chosenName:(NSString *)fallback
{
    NSString *n = [[_nameField stringValue] stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [n length] > 0 ? n : (fallback ?: NSLocalizedString(@"untitled smart playlist", nil));
}

- (SLSmartRules *)rulesFromControls
{
    SLSmartRules *rules = [[SLSmartRules alloc] init];
    rules.matchAll = [_matchPopUp indexOfSelectedItem] == 0;
    rules.rules = [NSMutableArray array];
    if ([_matchCheck state] == NSOnState) {
        for (SLRuleRow *row in _rows) {
            NSString *op = chosenKey(row.op);
            id value = [row.value stringValue];
            if ([op isEqual:SLRuleOpBefore] || [op isEqual:SLRuleOpAfter]) {
                value = [ruleDateFormatter() dateFromString:value] ?: [NSDate date];
            }
            SLSmartRule *rule = [SLSmartRule ruleWithField:chosenKey(row.field) op:op value:value];
            if ([op isEqual:SLRuleOpInRange]) {
                rule.value2 = [row.value2 stringValue];
            }
            [rules.rules addObject:rule];
        }
    }
    rules.limited = [_limitCheck state] == NSOnState && [_limitField doubleValue] > 0;
    rules.limitAmount = rules.limited ? [_limitField doubleValue] : 0;
    rules.limitUnit = chosenKey(_limitUnit);
    rules.limitSelectedBy = chosenKey(_limitOrder);
    rules.liveUpdating = [_liveCheck state] == NSOnState;
    return rules;
}

- (void)ok:(id)sender
{
    [NSApp stopModalWithCode:NSModalResponseOK];
}

- (void)cancel:(id)sender
{
    [NSApp stopModalWithCode:NSModalResponseCancel];
}

@end
