/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSmartAlbumEditor.h"
#import "PLSmartRules.h"
#import "PLLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kWidth = 600;
static const CGFloat kFieldPopUpWidth = 120;
static const CGFloat kOperatorPopUpWidth = 140;
static const CGFloat kUnitPopUpWidth = 90;
static const CGFloat kRowHeight = 30;
static const NSUInteger kMaxRules = 10;

/// A rule's row of controls.
@interface PLRuleRow : NSObject
@property (nonatomic, strong) NSPopUpButton *field;
@property (nonatomic, strong) NSPopUpButton *op;
@property (nonatomic, strong) NSTextField *value;
@property (nonatomic, strong) NSTextField *fixedValue;
@property (nonatomic, strong) NSPopUpButton *unit;
@property (nonatomic, strong) NSButton *remove;
@end

@implementation PLRuleRow
@end

@interface PLSmartAlbumEditorController : NSObject
@property (nonatomic, strong) NSPanel *panel;
@property (nonatomic, strong) NSTextField *nameField;
@property (nonatomic, strong) NSPopUpButton *matchPopUp;
@property (nonatomic, strong) NSMutableArray *rows;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSButton *okButton;
@property (nonatomic, strong) NSButton *cancelButton;
@property (nonatomic, strong) NSView *content;
/// The keywords in the library, offered for keyword rules.
@property (nonatomic, copy) NSArray *keywords;
@end

@implementation PLSmartAlbumEditorController

- (NSPopUpButton *)fieldPopUp
{
    NSMutableArray *titles = [NSMutableArray array];
    for (NSNumber *f in [PLSmartRule fields]) {
        [titles addObject:[PLSmartRule nameOfField:[f integerValue]]];
    }
    return PLMakePopUp(titles, kFieldPopUpWidth, self, @selector(fieldChosen:));
}

- (PLRuleField)fieldOfRow:(PLRuleRow *)row
{
    NSInteger i = MAX(0, [row.field indexOfSelectedItem]);
    return [[PLSmartRule fields][i] integerValue];
}

- (PLRuleOperator)operatorOfRow:(PLRuleRow *)row
{
    NSArray *ops = [PLSmartRule operatorsForField:[self fieldOfRow:row]];
    NSInteger i = MAX(0, MIN((NSInteger)[ops count] - 1, [row.op indexOfSelectedItem]));
    return [ops[i] integerValue];
}

- (void)fillOperatorsOfRow:(PLRuleRow *)row choosing:(PLRuleOperator)op
{
    NSArray *ops = [PLSmartRule operatorsForField:[self fieldOfRow:row]];
    [row.op removeAllItems];
    for (NSNumber *o in ops) {
        [row.op addItemWithTitle:[PLSmartRule nameOfOperator:[o integerValue]]];
    }
    NSUInteger i = [ops indexOfObject:@(op)];
    [row.op selectItemAtIndex:i == NSNotFound ? 0 : (NSInteger)i];
}

/// What the value field asks for, as the field and operator need.
- (void)updateValueOfRow:(PLRuleRow *)row
{
    PLRuleField field = [self fieldOfRow:row];
    PLRuleOperator op = [self operatorOfRow:row];
    BOOL edited = field == PLRuleFieldEdited;
    BOOL period = op == PLRuleIsInTheLast || op == PLRuleIsNotInTheLast;
    [row.value setHidden:edited];
    [row.fixedValue setHidden:!edited];
    [row.unit setHidden:!period];
    NSString *placeholder = @"";
    if (field == PLRuleFieldRating) {
        placeholder = NSLocalizedString(@"0 to 5 stars", nil);
    } else if (field == PLRuleFieldDateTaken) {
        placeholder = period ? NSLocalizedString(@"Number", nil) : @"YYYY-MM-DD";
    }
    [[row.value cell] setPlaceholderString:placeholder];
    NSString *tip = nil;
    if (field == PLRuleFieldKeyword && [self.keywords count] > 0) {
        tip = [NSString stringWithFormat:NSLocalizedString(@"Keywords in the library: %@", nil),
                                     [self.keywords componentsJoinedByString:@", "]];
    }
    [row.value setToolTip:tip];
}

- (PLRuleRow *)addRowWithRule:(PLSmartRule *)rule
{
    PLRuleRow *row = [[PLRuleRow alloc] init];
    row.field = [self fieldPopUp];
    NSUInteger f = [[PLSmartRule fields] indexOfObject:@(rule.field)];
    [row.field selectItemAtIndex:f == NSNotFound ? 0 : (NSInteger)f];
    row.op = PLMakePopUp(@[], kOperatorPopUpWidth, self, @selector(operatorChosen:));
    [self fillOperatorsOfRow:row choosing:rule.op];
    row.value = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [row.value setStringValue:rule.value ?: @""];
    row.fixedValue = PLMakeLabel(NSLocalizedString(@"edited", nil), nil);
    NSMutableArray *units = [NSMutableArray array];
    for (NSInteger u = PLRuleUnitDays; u <= PLRuleUnitYears; u++) {
        [units addObject:[PLSmartRule nameOfUnit:u]];
    }
    row.unit = PLMakePopUp(units, kUnitPopUpWidth, nil, NULL);
    [row.unit selectItemAtIndex:rule.unit];
    row.remove = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BEVEL_BUTTON_WIDTH,
                                                            METRICS_BEVEL_BUTTON_HEIGHT)];
    [row.remove setTitle:@"-"];
    [row.remove setBezelStyle:NSRegularSquareBezelStyle];
    [row.remove setTarget:self];
    [row.remove setAction:@selector(removeRule:)];
    [row.remove setToolTip:NSLocalizedString(@"Remove this rule", nil)];
    for (NSView *v in @[row.field, row.op, row.value, row.fixedValue, row.unit, row.remove]) {
        [self.content addSubview:v];
    }
    [self.rows addObject:row];
    [self updateValueOfRow:row];
    return row;
}

- (PLRuleRow *)rowOf:(id)control
{
    for (PLRuleRow *row in self.rows) {
        if (row.field == control || row.op == control || row.remove == control) {
            return row;
        }
    }
    return nil;
}

- (void)fieldChosen:(id)sender
{
    PLRuleRow *row = [self rowOf:sender];
    NSArray *ops = [PLSmartRule operatorsForField:[self fieldOfRow:row]];
    [self fillOperatorsOfRow:row choosing:[ops[0] integerValue]];
    [row.value setStringValue:@""];
    [self updateValueOfRow:row];
}

- (void)operatorChosen:(id)sender
{
    [self updateValueOfRow:[self rowOf:sender]];
}

- (void)removeRule:(id)sender
{
    PLRuleRow *row = [self rowOf:sender];
    if (row == nil || [self.rows count] < 2) {
        return;
    }
    for (NSView *v in @[row.field, row.op, row.value, row.fixedValue, row.unit, row.remove]) {
        [v removeFromSuperview];
    }
    [self.rows removeObject:row];
    [self layout];
}

- (void)addRule:(id)sender
{
    if ([self.rows count] >= kMaxRules) {
        return;
    }
    [self addRowWithRule:[PLSmartRule ruleWithField:PLRuleFieldRating op:PLRuleIsGreaterThan value:@"3"]];
    [self layout];
}

/// Everything from the top, in a panel as high as the rules need.
- (void)layout
{
    CGFloat margin = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat inner = kWidth - 2 * margin;
    CGFloat rulesTop = METRICS_CONTENT_TOP_MARGIN + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_12
        + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
    CGFloat height = rulesTop + [self.rows count] * kRowHeight + METRICS_SPACE_8 + METRICS_BEVEL_BUTTON_HEIGHT
        + METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
    NSRect frame = [self.panel frame];
    NSRect content = [self.panel contentRectForFrameRect:frame];
    CGFloat top = NSMaxY(frame);
    content.size = NSMakeSize(kWidth, height);
    frame = [self.panel frameRectForContentRect:content];
    frame.origin.y = top - NSHeight(frame);
    [self.panel setFrame:frame display:YES];
    [self.content setFrame:NSMakeRect(0, 0, kWidth, height)];

    // The content view is not flipped: y counts from the bottom
    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - METRICS_TEXT_INPUT_FIELD_HEIGHT;
    NSTextField *nameLabel = [self.content viewWithTag:1];
    [nameLabel setFrameOrigin:NSMakePoint(margin, y + 3)];
    CGFloat fieldX = NSMaxX([nameLabel frame]) + METRICS_SPACE_8;
    [self.nameField setFrame:NSMakeRect(fieldX, y, kWidth - margin - fieldX, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    y -= METRICS_SPACE_12 + METRICS_BUTTON_HEIGHT;
    NSTextField *matchLabel = [self.content viewWithTag:2];
    NSTextField *matchTail = [self.content viewWithTag:3];
    [matchLabel setFrameOrigin:NSMakePoint(margin, y + 2)];
    [self.matchPopUp setFrameOrigin:NSMakePoint(NSMaxX([matchLabel frame]) + METRICS_SPACE_8, y)];
    [matchTail setFrameOrigin:NSMakePoint(NSMaxX([self.matchPopUp frame]) + METRICS_SPACE_8, y + 2)];
    y -= METRICS_SPACE_12;

    for (PLRuleRow *row in self.rows) {
        y -= kRowHeight;
        CGFloat cy = y + floor((kRowHeight - METRICS_BUTTON_HEIGHT) / 2);
        CGFloat x = margin;
        [row.field setFrameOrigin:NSMakePoint(x, cy)];
        x = NSMaxX([row.field frame]) + METRICS_SPACE_8;
        [row.op setFrameOrigin:NSMakePoint(x, cy)];
        x = NSMaxX([row.op frame]) + METRICS_SPACE_8;
        CGFloat removeX = margin + inner - NSWidth([row.remove frame]);
        CGFloat valueRight = removeX - METRICS_SPACE_8;
        if (![row.unit isHidden]) {
            [row.unit setFrameOrigin:NSMakePoint(valueRight - kUnitPopUpWidth, cy)];
            valueRight -= kUnitPopUpWidth + METRICS_SPACE_8;
        }
        [row.value setFrame:NSMakeRect(x, y + floor((kRowHeight - METRICS_TEXT_INPUT_FIELD_HEIGHT) / 2),
                                       valueRight - x, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        [row.fixedValue setFrameOrigin:NSMakePoint(x, cy + 2)];
        [row.remove setFrameOrigin:NSMakePoint(removeX, y + floor((kRowHeight - METRICS_BEVEL_BUTTON_HEIGHT) / 2))];
        [row.remove setEnabled:[self.rows count] > 1];
    }
    y -= METRICS_SPACE_8 + METRICS_BEVEL_BUTTON_HEIGHT;
    [self.addButton setFrameOrigin:NSMakePoint(margin + inner - NSWidth([self.addButton frame]), y)];
    [self.addButton setEnabled:[self.rows count] < kMaxRules];
    PLPlaceButtonsAtLowerRight(@[self.cancelButton, self.okButton], kWidth);
    [self.content setNeedsDisplay:YES];
}

- (void)end:(id)sender
{
    [NSApp stopModalWithCode:[sender tag]];
}

- (PLSmartRules *)rules
{
    PLSmartRules *rules = [[PLSmartRules alloc] init];
    rules.matchAll = [self.matchPopUp indexOfSelectedItem] == 0;
    NSMutableArray *list = [NSMutableArray array];
    for (PLRuleRow *row in self.rows) {
        PLSmartRule *r = [PLSmartRule ruleWithField:[self fieldOfRow:row] op:[self operatorOfRow:row]
                                              value:[[row.value stringValue] stringByTrimmingCharactersInSet:
                                                     [NSCharacterSet whitespaceAndNewlineCharacterSet]]];
        r.unit = MAX(0, [row.unit indexOfSelectedItem]);
        [list addObject:r];
    }
    rules.rules = list;
    return rules;
}

@end

@implementation PLSmartAlbumEditor

+ (PLSmartRules *)runWithName:(NSString **)name rules:(PLSmartRules *)rules title:(NSString *)title
                     keywords:(NSArray *)keywords over:(NSWindow *)window
{
    PLSmartAlbumEditorController *c = [[PLSmartAlbumEditorController alloc] init];
    c.rows = [NSMutableArray array];
    c.keywords = keywords;
    c.panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, 200) styleMask:NSTitledWindowMask
                                           backing:NSBackingStoreBuffered defer:NO];
    [c.panel setTitle:title];
    c.content = [c.panel contentView];

    NSTextField *nameLabel = PLMakeLabel(NSLocalizedString(@"Name:", nil), nil);
    [nameLabel setTag:1];
    [c.content addSubview:nameLabel];
    c.nameField = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [c.nameField setStringValue:*name ?: @""];
    [c.content addSubview:c.nameField];
    NSTextField *matchLabel = PLMakeLabel(NSLocalizedString(@"Match", nil), nil);
    [matchLabel setTag:2];
    [c.content addSubview:matchLabel];
    c.matchPopUp = PLMakePopUp(@[NSLocalizedString(@"all", nil), NSLocalizedString(@"any", nil)], 70, nil, NULL);
    [c.matchPopUp selectItemAtIndex:rules == nil || rules.matchAll ? 0 : 1];
    [c.content addSubview:c.matchPopUp];
    NSTextField *matchTail = PLMakeLabel(NSLocalizedString(@"of the following rules:", nil), nil);
    [matchTail setTag:3];
    [c.content addSubview:matchTail];

    NSArray *list = [rules.rules count] > 0 ? rules.rules
        : @[[PLSmartRule ruleWithField:PLRuleFieldRating op:PLRuleIsGreaterThan value:@"3"]];
    for (PLSmartRule *r in list) {
        [c addRowWithRule:r];
    }
    c.addButton = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, METRICS_BEVEL_BUTTON_WIDTH,
                                                             METRICS_BEVEL_BUTTON_HEIGHT)];
    [c.addButton setTitle:@"+"];
    [c.addButton setBezelStyle:NSRegularSquareBezelStyle];
    [c.addButton setTarget:c];
    [c.addButton setAction:@selector(addRule:)];
    [c.addButton setToolTip:NSLocalizedString(@"Add a rule", nil)];
    [c.content addSubview:c.addButton];
    c.cancelButton = PLMakePushButton(NSLocalizedString(@"Cancel", nil), c, @selector(end:));
    [c.cancelButton setTag:NSModalResponseCancel];
    [c.cancelButton setKeyEquivalent:@"\e"];
    c.okButton = PLMakePushButton(@"OK", c, @selector(end:));
    [c.okButton setTag:NSModalResponseOK];
    [c.okButton setKeyEquivalent:@"\r"];
    [c.content addSubview:c.cancelButton];
    [c.content addSubview:c.okButton];

    NSRect parent = window ? [window frame] : [[NSScreen mainScreen] visibleFrame];
    [c.panel setFrameOrigin:NSMakePoint(NSMidX(parent) - kWidth / 2, NSMaxY(parent) - METRICS_ICON_SIDE - 200)];
    [c layout];
    [c.panel makeFirstResponder:c.nameField];
    NSInteger answer = [NSApp runModalForWindow:c.panel];
    [c.panel orderOut:nil];
    if (answer != NSModalResponseOK) {
        return nil;
    }
    NSString *given = [[c.nameField stringValue] stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([given length] > 0) {
        *name = given;
    }
    return [c rules];
}

@end
