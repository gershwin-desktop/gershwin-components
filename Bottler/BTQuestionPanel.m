/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTQuestionPanel.h"
#import "AppearanceMetrics.h"

static CGFloat heightOfText(NSString *text, NSFont *font, CGFloat width)
{
    return ceil([text boundingRectWithSize:NSMakeSize(width, 1e6)
                                   options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: font}].size.height);
}

@implementation BTQuestionPanel

@synthesize question = _question;

/* A text measured narrower than it is drawn would leave an empty line. */
- (CGFloat)drawnWidthOfLabelWithWidth:(CGFloat)width
{
    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell:@""] autorelease];
    [cell setBezeled:NO];
    return NSWidth([cell drawingRectForBounds:NSMakeRect(0, 0, width, METRICS_ICON_SIDE)]);
}

- (void)addLabel:(NSString *)text font:(NSFont *)font frame:(NSRect)frame
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setFont:font];
    [[label cell] setWraps:YES];
    [[label cell] setLineBreakMode:NSLineBreakByWordWrapping];
    [label setStringValue:text];
    [[self contentView] addSubview:label];
}

- (void)addScrollingText:(NSString *)text font:(NSFont *)font frame:(NSRect)frame
{
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:frame] autorelease];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    NSSize size = [scroll contentSize];
    NSTextView *view = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)] autorelease];
    [view setEditable:NO];
    [view setVerticallyResizable:YES];
    [view setHorizontallyResizable:NO];
    [view setMinSize:NSMakeSize(0, size.height)];
    [view setMaxSize:NSMakeSize(1e6, 1e6)];
    [[view textContainer] setContainerSize:NSMakeSize(size.width, 1e6)];
    [[view textContainer] setWidthTracksTextView:YES];
    [view setFont:font];
    [view setString:text];
    [scroll setDocumentView:view];
    [[self contentView] addSubview:scroll];
}

- (NSButton *)makeButtonForAnswer:(BTAnswer)answer
{
    NSString *title = [_question buttonForAnswer:answer];
    if (title == nil) {
        return nil;
    }
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [button setTitle:title];
    [button setTag:answer];
    [button setTarget:self];
    [button setAction:@selector(answer:)];
    [_buttons setObject:button forKey:@(answer)];
    [[self contentView] addSubview:button];
    return button;
}

/* Every button as wide as the widest one. */
- (CGFloat)widthOfButtons
{
    CGFloat width = METRICS_BUTTON_MIN_WIDTH;
    for (NSButton *button in [_buttons allValues]) {
        NSSize title = [[button title] sizeWithAttributes:@{NSFontAttributeName: [button font]}];
        width = MAX(width, ceil(title.width) + 2 * METRICS_BUTTON_TITLE_MIN_MARGIN);
    }
    return width;
}

- (void)placeButtonsOfWidth:(CGFloat)buttonWidth inWidth:(CGFloat)width
{
    CGFloat right = width - METRICS_CONTENT_SIDE_MARGIN;
    for (NSNumber *answer in @[@(BTAnswerDefault), @(BTAnswerCancel), @(BTAnswerOther)]) {
        NSButton *button = [_buttons objectForKey:answer];
        if (button != nil) {
            [button setFrame:NSMakeRect(right - buttonWidth, METRICS_CONTENT_BOTTOM_MARGIN,
                                        buttonWidth, METRICS_BUTTON_HEIGHT)];
            right -= buttonWidth + METRICS_BUTTON_HORIZ_INTERSPACE;
        }
    }
}

- (void)addIcon:(NSImage *)icon top:(CGFloat)top
{
    NSSize side = NSMakeSize(METRICS_ICON_SIDE, METRICS_ICON_SIDE);
    NSImageView *view = [[[NSImageView alloc] initWithFrame:
        NSMakeRect(METRICS_ICON_LEFT, top - METRICS_ICON_TOP - side.height, side.width, side.height)] autorelease];
    [view setImageScaling:NSImageScaleProportionallyUpOrDown];
    [view setEditable:NO];
    [view setImage:icon];
    [[self contentView] addSubview:view];
}

- (void)layOutWithIcon:(NSImage *)icon
{
    NSFont *titleFont = METRICS_FONT_SYSTEM_BOLD_13;
    NSFont *textFont = METRICS_FONT_SYSTEM_REGULAR_11;
    NSUInteger buttons = [_buttons count];
    CGFloat buttonWidth = [self widthOfButtons];
    CGFloat width = MAX(METRICS_ALERT_MIN_WIDTH, 2 * METRICS_CONTENT_SIDE_MARGIN + buttons * buttonWidth
                                                 + (buttons - 1) * METRICS_BUTTON_HORIZ_INTERSPACE);
    CGFloat textWidth = width - METRICS_TEXT_LEFT - METRICS_CONTENT_SIDE_MARGIN;
    CGFloat drawnWidth = [self drawnWidthOfLabelWithWidth:textWidth];
    CGFloat titleHeight = heightOfText([_question title], titleFont, drawnWidth);
    CGFloat textHeight = heightOfText([_question text], textFont, drawnWidth);
    CGFloat below = 2 * METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT;
    if (_choiceButton != nil) {
        below += METRICS_BUTTON_HEIGHT + METRICS_SPACE_16;
    }
    CGFloat above = METRICS_CONTENT_TOP_MARGIN + titleHeight + METRICS_TITLE_MESSAGE_GAP;
    BOOL scrolls = above + textHeight + below > METRICS_WIN_MAX_HEIGHT;
    if (scrolls) {
        /* A bold sentence with a very long name leaves at least some lines. */
        textHeight = MAX(METRICS_WIN_MAX_HEIGHT - above - below, METRICS_ICON_SIDE);
    }
    CGFloat height = MAX(above + textHeight + below,
                         METRICS_ICON_TOP + METRICS_ICON_SIDE + 2 * METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT);
    [self setContentSize:NSMakeSize(width, height)];

    [self addIcon:icon top:height];
    NSRect titleFrame = NSMakeRect(METRICS_TEXT_LEFT, height - METRICS_CONTENT_TOP_MARGIN - titleHeight,
                                   textWidth, titleHeight);
    [self addLabel:[_question title] font:titleFont frame:titleFrame];
    NSRect textFrame = NSMakeRect(METRICS_TEXT_LEFT, NSMinY(titleFrame) - METRICS_TITLE_MESSAGE_GAP - textHeight,
                                  textWidth, textHeight);
    if (scrolls) {
        [self addScrollingText:[_question text] font:textFont frame:textFrame];
    } else {
        [self addLabel:[_question text] font:textFont frame:textFrame];
    }
    if (_choiceButton != nil) {
        [_choiceButton setFrame:NSMakeRect(METRICS_TEXT_LEFT, NSMinY(textFrame) - METRICS_SPACE_16 - METRICS_BUTTON_HEIGHT,
                                   textWidth, METRICS_BUTTON_HEIGHT)];
    }
    [self placeButtonsOfWidth:buttonWidth inWidth:width];
}

/* In the middle, but not exactly over the question of another task. */
- (void)place
{
    [self center];
    for (NSWindow *other in [NSApp windows]) {
        if (other != self && [other isVisible] && [other isKindOfClass:[BTQuestionPanel class]]) {
            [self setFrameTopLeftPoint:NSMakePoint(NSMinX([other frame]) + METRICS_SPACE_24,
                                                   NSMaxY([other frame]) - METRICS_SPACE_24)];
        }
    }
}

- (id)initWithQuestion:(BTQuestion *)question icon:(NSImage *)icon delegate:(id<BTQuestionPanelDelegate>)delegate
{
    self = [super initWithContentRect:NSMakeRect(0, 0, METRICS_ALERT_MIN_WIDTH, METRICS_ALERT_MIN_HEIGHT)
                            styleMask:NSTitledWindowMask
                              backing:NSBackingStoreBuffered
                                defer:YES];
    if (self != nil) {
        _question = [question retain];
        _answerDelegate = delegate;
        _buttons = [[NSMutableDictionary alloc] init];
        [self setReleasedWhenClosed:NO];
        [self setHidesOnDeactivate:NO];
        [self setFloatingPanel:NO];
        if ([question choices] != nil) {
            _choiceButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
            [_choiceButton addItemsWithTitles:[question choices]];
            [_choiceButton selectItemAtIndex:0];
            /* What tells programs of one long name apart is at the end. */
            [[_choiceButton cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
            [[self contentView] addSubview:_choiceButton];
        }
        [[self makeButtonForAnswer:BTAnswerDefault] setKeyEquivalent:@"\r"];
        [[self makeButtonForAnswer:BTAnswerCancel] setKeyEquivalent:@"\e"];
        [self makeButtonForAnswer:BTAnswerOther];
        [self setDefaultButtonCell:[[self buttonForAnswer:BTAnswerDefault] cell]];
        [self layOutWithIcon:icon];
        [self place];
    }
    return self;
}

- (void)dealloc
{
    [_question release];
    [_choiceButton release];
    [_buttons release];
    [super dealloc];
}

- (NSUInteger)chosenIndex
{
    return (NSUInteger)[_choiceButton indexOfSelectedItem];
}

- (NSPopUpButton *)menuButton
{
    return _choiceButton;
}

- (NSButton *)buttonForAnswer:(BTAnswer)answer
{
    return [_buttons objectForKey:@(answer)];
}

- (void)answer:(id)sender
{
    [_answerDelegate questionPanel:self didAnswer:[sender tag]];
}

/* A panel knows Escape only as closing it.  A message with one way to go on
   is also put away with it. */
- (void)keyDown:(NSEvent *)event
{
    if ([[event charactersIgnoringModifiers] isEqual:@"\e"]) {
        [[self buttonForAnswer:BTAnswerCancel] ?: [self buttonForAnswer:BTAnswerDefault] performClick:self];
    } else {
        [super keyDown:event];
    }
}

- (void)ask
{
    /* The installer had the keyboard until now. */
    [NSApp activateIgnoringOtherApps:YES];
    [self makeKeyAndOrderFront:self];
}

@end
