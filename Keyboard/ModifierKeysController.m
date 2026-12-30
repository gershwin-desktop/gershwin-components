/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "ModifierKeysController.h"
#import "ModifierKeySettings.h"
#import "AppearanceMetrics.h"

/* What a pop-up button needs beside its title: the inset of the text and the
   arrows. sizeToFit leaves too little for the arrows of the theme. */
static const CGFloat kPopupChrome = 44.0;

/* The size the view is built at; the tab gives it its real one. */
static const CGFloat kViewWidth = 560.0;
static const CGFloat kViewHeight = 380.0;

@implementation ModifierKeysController

+ (NSString *)tabTitle
{
    return PPLocalizedString(@"Modifier Keys");
}

+ (BOOL)isCompatible
{
    return YES;
}

+ (NSString *)compatibilityReason
{
    return nil;
}

- (id)init
{
    self = [super init];
    if (self) {
        _popups = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_mainView release];
    [_popups release];
    [super dealloc];
}

#pragma mark - Views

- (NSTextField *)labelWithText:(NSString *)text font:(NSFont *)font
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];
    [label setFont:font];
    [label setStringValue:text];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label sizeToFit];
    return label;
}

/* Text across the view, in as many lines as it needs; top is the distance of
   its upper edge from the view's. Returns that of its lower edge. */
- (CGFloat)addTextAcross:(NSString *)text font:(NSFont *)font top:(CGFloat)top
{
    const CGFloat width = kViewWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSTextField *label = [self labelWithText:text font:font];
    [[label cell] setWraps:YES];
    const CGFloat height = ceil([[label cell] cellSizeForBounds:
        NSMakeRect(0, 0, width, kViewHeight)].height);
    [label setAlignment:NSCenterTextAlignment];
    [label setFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, kViewHeight - top - height,
                               width, height)];
    [label setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [_mainView addSubview:label];
    return top + height;
}

- (NSPopUpButton *)popupForDefault:(NSString *)defaultName
{
    NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
    for (NSDictionary *choice in ModifierKeyChoices()) {
        [popup addItemWithTitle:PPLocalizedString([choice objectForKey:@"title"])];
        [[popup lastItem] setRepresentedObject:[choice objectForKey:@"keysym"]];
    }
    [popup setTarget:self];
    [popup setAction:@selector(keyChosen:)];
    [_popups setObject:popup forKey:defaultName];
    return popup;
}

- (NSView *)createMainView
{
    if (_mainView != nil) {
        return _mainView;
    }

    const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    NSArray *rows = @[
        @[PPLocalizedString(@"Control Key:"), @"GSFirstControlKey", @"GSSecondControlKey"],
        @[PPLocalizedString(@"Option Key:"), @"GSFirstAlternateKey", @"GSSecondAlternateKey"],
        @[PPLocalizedString(@"Command Key:"), @"GSFirstCommandKey", @"GSSecondCommandKey"],
    ];
    NSArray *headings = @[PPLocalizedString(@"First Key"), PPLocalizedString(@"Second Key")];

    _mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kViewWidth, kViewHeight)];
    [_mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    CGFloat top = [self addTextAcross:PPLocalizedString(@"Choose the keys that act as Control, Option and Command.")
                                 font:METRICS_FONT_SYSTEM_REGULAR_13
                                  top:METRICS_SPACE_24];
    top += METRICS_SPACE_16;

    /* Column widths come from the widest text, whatever the language. */
    NSMutableArray *labels = [NSMutableArray array];
    CGFloat labelW = 0;
    CGFloat popupW = METRICS_BUTTON_MIN_WIDTH;
    NSDictionary *popupFont = @{NSFontAttributeName: [NSFont systemFontOfSize:[NSFont systemFontSize]]};
    for (NSDictionary *choice in ModifierKeyChoices()) {
        NSString *title = PPLocalizedString([choice objectForKey:@"title"]);
        popupW = MAX(popupW, ceil([title sizeWithAttributes:popupFont].width) + kPopupChrome);
    }
    for (NSArray *row in rows) {
        NSTextField *label = [self labelWithText:[row objectAtIndex:0] font:METRICS_FONT_SYSTEM_REGULAR_13];
        [labels addObject:label];
        labelW = MAX(labelW, ceil(NSWidth([label frame])));
    }

    /* The table keeps its size and stays in the middle. */
    const CGFloat columnX[2] = {
        labelW + METRICS_SPACE_8,
        labelW + METRICS_SPACE_8 + popupW + METRICS_BUTTON_HORIZ_INTERSPACE
    };
    const CGFloat tableW = columnX[1] + popupW;
    const CGFloat rowStep = rowH + METRICS_SPACE_12;
    const CGFloat headingH = ceil([METRICS_FONT_SYSTEM_REGULAR_11 defaultLineHeightForFont]);
    const CGFloat tableH = headingH + METRICS_SPACE_8 + [rows count] * rowStep - METRICS_SPACE_12;
    NSView *table = [[[NSView alloc] initWithFrame:
        NSMakeRect(floor((kViewWidth - tableW) / 2), kViewHeight - top - tableH, tableW, tableH)] autorelease];
    [table setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin];
    [_mainView addSubview:table];

    for (NSUInteger column = 0; column < 2; column++) {
        NSTextField *heading = [self labelWithText:[headings objectAtIndex:column]
                                              font:METRICS_FONT_SYSTEM_REGULAR_11];
        [heading setAlignment:NSCenterTextAlignment];
        [heading setFrame:NSMakeRect(columnX[column], tableH - headingH, popupW, headingH)];
        [table addSubview:heading];
    }
    for (NSUInteger i = 0; i < [rows count]; i++) {
        NSArray *row = [rows objectAtIndex:i];
        NSTextField *label = [labels objectAtIndex:i];
        const CGFloat labelH = NSHeight([label frame]);
        const CGFloat y = tableH - headingH - METRICS_SPACE_8 - rowH - i * rowStep;
        [label setAlignment:NSRightTextAlignment];
        [label setFrame:NSMakeRect(0, y + floor((rowH - labelH) / 2), labelW, labelH)];
        [table addSubview:label];
        for (NSUInteger column = 0; column < 2; column++) {
            NSPopUpButton *popup = [self popupForDefault:[row objectAtIndex:column + 1]];
            [popup setFrame:NSMakeRect(columnX[column], y, popupW, rowH)];
            [table addSubview:popup];
        }
    }

    [self addTextAcross:PPLocalizedString(@"Applications use the new keys the next time they are opened.")
                   font:METRICS_FONT_SYSTEM_REGULAR_11
                    top:top + tableH + METRICS_SPACE_16];

    return _mainView;
}

#pragma mark - Defaults

- (void)tabDidShow
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    for (NSString *defaultName in _popups) {
        NSPopUpButton *popup = [_popups objectForKey:defaultName];
        NSString *keysym = ModifierKeyInEffect(defaultName, [defaults stringForKey:defaultName]);
        NSInteger index = [popup indexOfItemWithRepresentedObject:keysym];
        if (index < 0) {
            /* Any keysym can be set with the defaults tool; show it by its name. */
            [popup addItemWithTitle:keysym];
            [[popup lastItem] setRepresentedObject:keysym];
            index = [popup numberOfItems] - 1;
        }
        [popup selectItemAtIndex:index];
    }
}

- (void)tabDidHide
{
}

- (void)keyChosen:(id)sender
{
    NSString *defaultName = [[_popups allKeysForObject:sender] lastObject];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    [defaults setPersistentDomain:ModifierKeyDomain([defaults persistentDomainForName:NSGlobalDomain],
                                                    defaultName, [[sender selectedItem] representedObject])
                          forName:NSGlobalDomain];
    [defaults synchronize];
}

@end
