/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLSmartPlaylistEditor.h"
#import "SLSmartRules.h"

static const CGFloat kRowHeight = 30;
static const CGFloat kWidth = 640;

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
}

- (NSTextField *)labelWithString:(NSString *)s frame:(NSRect)frame
{
    NSTextField *l = [[NSTextField alloc] initWithFrame:frame];
    [l setStringValue:s];
    [l setEditable:NO];
    [l setSelectable:NO];
    [l setBordered:NO];
    [l setDrawsBackground:NO];
    return l;
}

- (NSPopUpButton *)popUpWithTitles:(NSArray *)titles frame:(NSRect)frame
{
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO];
    [p addItemsWithTitles:titles];
    return p;
}

- (NSButton *)buttonWithTitle:(NSString *)title frame:(NSRect)frame action:(SEL)action
{
    NSButton *b = [[NSButton alloc] initWithFrame:frame];
    [b setTitle:title];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTarget:self];
    [b setAction:action];
    return b;
}

- (NSButton *)checkWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSButton *b = [[NSButton alloc] initWithFrame:frame];
    [b setButtonType:NSSwitchButton];
    [b setTitle:title];
    return b;
}

- (void)buildPanel
{
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, 200)
                                        styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    [_panel setTitle:@"Smart Playlist"];
    NSView *content = [_panel contentView];

    _matchCheck = [self checkWithTitle:@"Match" frame:NSMakeRect(16, 0, 70, 22)];
    [_matchCheck setState:NSOnState];
    [_matchCheck setTarget:self];
    [_matchCheck setAction:@selector(matchChanged:)];
    _matchPopUp = [self popUpWithTitles:@[@"all", @"any"] frame:NSMakeRect(86, 0, 70, 24)];
    _matchRest = [self labelWithString:@"of the following rules:" frame:NSMakeRect(162, 0, 220, 20)];
    for (NSView *v in @[_matchCheck, _matchPopUp, _matchRest]) {
        [content addSubview:v];
    }

    _rulesView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, kRowHeight)];
    [content addSubview:_rulesView];

    _bottomView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, 150)];
    _limitCheck = [self checkWithTitle:@"Limit to" frame:NSMakeRect(16, 118, 80, 22)];
    [_limitCheck setTarget:self];
    [_limitCheck setAction:@selector(limitChanged:)];
    _limitField = [[NSTextField alloc] initWithFrame:NSMakeRect(98, 118, 50, 22)];
    _limitUnit = [self popUpWithTitles:[SLSmartRules limitUnits] frame:NSMakeRect(154, 116, 90, 24)];
    NSTextField *by = [self labelWithString:@"selected by" frame:NSMakeRect(250, 120, 80, 18)];
    _limitOrder = [self popUpWithTitles:[SLSmartRules selectionOrders] frame:NSMakeRect(332, 116, 200, 24)];
    _liveCheck = [self checkWithTitle:@"Live updating" frame:NSMakeRect(16, 88, 200, 22)];
    NSTextField *nameLabel = [self labelWithString:@"Name:" frame:NSMakeRect(16, 56, 50, 18)];
    _nameField = [[NSTextField alloc] initWithFrame:NSMakeRect(70, 54, kWidth - 86, 22)];
    NSButton *cancel = [self buttonWithTitle:@"Cancel" frame:NSMakeRect(kWidth - 206, 12, 90, 28)
                                      action:@selector(cancel:)];
    [cancel setKeyEquivalent:@"\e"];
    NSButton *ok = [self buttonWithTitle:@"OK" frame:NSMakeRect(kWidth - 106, 12, 90, 28)
                                  action:@selector(ok:)];
    [ok setKeyEquivalent:@"\r"];
    for (NSView *v in @[_limitCheck, _limitField, _limitUnit, by, _limitOrder, _liveCheck,
                        nameLabel, _nameField, cancel, ok]) {
        [_bottomView addSubview:v];
    }
    [content addSubview:_bottomView];
}

- (SLRuleRow *)makeRow
{
    SLRuleRow *row = [[SLRuleRow alloc] init];
    row.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, kRowHeight)];
    row.field = [self popUpWithTitles:[SLSmartRules fields] frame:NSMakeRect(16, 3, 130, 24)];
    [row.field setTarget:self];
    [row.field setAction:@selector(fieldChanged:)];
    row.op = [self popUpWithTitles:@[] frame:NSMakeRect(150, 3, 150, 24)];
    [row.op setTarget:self];
    [row.op setAction:@selector(opChanged:)];
    row.value = [[NSTextField alloc] initWithFrame:NSMakeRect(306, 4, 150, 22)];
    row.toLabel = [self labelWithString:@"to" frame:NSMakeRect(460, 6, 20, 18)];
    row.value2 = [[NSTextField alloc] initWithFrame:NSMakeRect(482, 4, 70, 22)];
    row.removeButton = [self buttonWithTitle:@"-" frame:NSMakeRect(kWidth - 78, 3, 28, 24)
                                      action:@selector(removeRule:)];
    row.addButton = [self buttonWithTitle:@"+" frame:NSMakeRect(kWidth - 46, 3, 28, 24)
                                   action:@selector(addRule:)];
    [row.removeButton setToolTip:@"Remove this rule"];
    [row.addButton setToolTip:@"Add a rule"];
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
    NSString *chosen = [row.op titleOfSelectedItem];
    NSArray *ops = [SLSmartRules operatorsForField:[row.field titleOfSelectedItem]];
    [row.op removeAllItems];
    [row.op addItemsWithTitles:ops];
    if (chosen && [ops containsObject:chosen]) {
        [row.op selectItemWithTitle:chosen];
    }
    [self updateValuesOfRow:row];
}

- (void)updateValuesOfRow:(SLRuleRow *)row
{
    NSString *op = [row.op titleOfSelectedItem];
    BOOL range = [op isEqual:SLRuleOpInRange];
    [row.toLabel setHidden:!range];
    [row.value2 setHidden:!range];
    NSString *field = [row.field titleOfSelectedItem];
    SLRuleFieldType type = [SLSmartRules typeOfField:field];
    NSString *hint = @"";
    if ([op isEqual:SLRuleOpInLastDays] || [op isEqual:SLRuleOpNotInLastDays]) {
        hint = @"days";
    } else if ([op isEqual:SLRuleOpBefore] || [op isEqual:SLRuleOpAfter]) {
        hint = @"m/d/yyyy";
    } else if (type == SLRuleFieldRating) {
        hint = @"stars, 0 to 5";
    } else if ([field isEqual:SLRuleFieldTime]) {
        hint = @"seconds";
    }
    [[row.value cell] setPlaceholderString:hint];
    [row.value setFrame:NSMakeRect(306, 4, range ? 150 : 246, 22)];
    [row.view setNeedsDisplay:YES];
}

- (void)layoutPanel
{
    NSUInteger count = [_rows count];
    BOOL enabled = [_matchCheck state] == NSOnState;
    CGFloat rulesHeight = count * kRowHeight;
    CGFloat height = 150 + rulesHeight + 44;
    NSRect frame = [_panel frame];
    NSRect content = NSMakeRect(0, 0, kWidth, height);
    NSRect newFrame = [_panel frameRectForContentRect:content];
    newFrame.origin.x = frame.origin.x;
    newFrame.origin.y = NSMaxY(frame) - newFrame.size.height;
    [_panel setFrame:newFrame display:NO];

    [_bottomView setFrame:NSMakeRect(0, 0, kWidth, 150)];
    [_rulesView setFrame:NSMakeRect(0, 150, kWidth, rulesHeight)];
    NSUInteger i = 0;
    for (SLRuleRow *row in _rows) {
        if ([row.view superview] != _rulesView) {
            [_rulesView addSubview:row.view];
        }
        [row.view setFrame:NSMakeRect(0, rulesHeight - (i + 1) * kRowHeight, kWidth, kRowHeight)];
        // The last rule cannot go: a smart playlist needs one, or none at all
        [row.removeButton setEnabled:enabled && count > 1];
        for (NSControl *c in @[row.field, row.op, row.value, row.value2, row.addButton]) {
            [c setEnabled:enabled];
        }
        i++;
    }
    NSRect r = [_matchCheck frame];
    r.origin.y = height - 34;
    [_matchCheck setFrame:r];
    r = [_matchPopUp frame];
    r.origin.y = height - 35;
    [_matchPopUp setFrame:r];
    r = [_matchRest frame];
    r.origin.y = height - 32;
    [_matchRest setFrame:r];
    [_matchPopUp setEnabled:enabled];
    [self limitChanged:nil];
    [[_panel contentView] setNeedsDisplay:YES];
}

- (void)addRowForRule:(SLSmartRule *)rule atIndex:(NSUInteger)index
{
    SLRuleRow *row = [self makeRow];
    NSString *field = rule.field ?: SLRuleFieldArtist;
    [row.field selectItemWithTitle:field];
    [self updateOperatorsOfRow:row];
    if (rule.op) {
        [row.op selectItemWithTitle:rule.op];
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
    [_limitUnit selectItemWithTitle:rules.limitUnit ?: SLLimitSongs];
    [_limitOrder selectItemWithTitle:rules.limitSelectedBy ?: SLSelectRandom];
    [_liveCheck setState:fresh || rules.liveUpdating ? NSOnState : NSOffState];
    [_nameField setStringValue:name ?: @""];
    [_panel setTitle:fresh ? @"New Smart Playlist" : @"Edit Smart Playlist"];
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
    return [n length] > 0 ? n : (fallback ?: @"untitled smart playlist");
}

- (SLSmartRules *)rulesFromControls
{
    SLSmartRules *rules = [[SLSmartRules alloc] init];
    rules.matchAll = [_matchPopUp indexOfSelectedItem] == 0;
    rules.rules = [NSMutableArray array];
    if ([_matchCheck state] == NSOnState) {
        for (SLRuleRow *row in _rows) {
            NSString *op = [row.op titleOfSelectedItem];
            id value = [row.value stringValue];
            if ([op isEqual:SLRuleOpBefore] || [op isEqual:SLRuleOpAfter]) {
                value = [ruleDateFormatter() dateFromString:value] ?: [NSDate date];
            }
            SLSmartRule *rule = [SLSmartRule ruleWithField:[row.field titleOfSelectedItem] op:op value:value];
            if ([op isEqual:SLRuleOpInRange]) {
                rule.value2 = [row.value2 stringValue];
            }
            [rules.rules addObject:rule];
        }
    }
    rules.limited = [_limitCheck state] == NSOnState && [_limitField doubleValue] > 0;
    rules.limitAmount = rules.limited ? [_limitField doubleValue] : 0;
    rules.limitUnit = [_limitUnit titleOfSelectedItem];
    rules.limitSelectedBy = [_limitOrder titleOfSelectedItem];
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
