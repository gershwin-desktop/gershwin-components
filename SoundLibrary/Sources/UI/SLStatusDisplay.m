/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLStatusDisplay.h"
#import "SLGlyphs.h"

static const CGFloat kRadius = 7.0;
static const CGFloat kTimeWidth = 46.0;
static const CGFloat kBarHeight = 7.0;

@implementation SLStatusDisplay
{
    BOOL _dragging;
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)isOpaque
{
    return NO;
}

- (NSRect)barRect
{
    NSRect b = [self bounds];
    CGFloat y = NSMaxY(b) - (_compact || _slim ? 11 : 13);
    return NSMakeRect(NSMinX(b) + kTimeWidth + 6, y, NSWidth(b) - 2 * (kTimeWidth + 6), kBarHeight);
}

- (NSRect)remainingRect
{
    NSRect bar = [self barRect];
    return NSMakeRect(NSMaxX(bar) + 2, NSMinY(bar) - 6, kTimeWidth, 18);
}

- (void)drawText:(NSString *)text font:(NSFont *)font color:(NSColor *)color
          inRect:(NSRect)rect alignment:(NSTextAlignment)alignment
{
    if ([text length] == 0) {
        return;
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:alignment];
    [style setLineBreakMode:NSLineBreakByTruncatingTail];
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
                            NSParagraphStyleAttributeName: style};
    [text drawInRect:rect withAttributes:attrs];
}

// The title in bold and the subtitle after it on one line, cut at the
// end when the two do not fit
- (void)drawSlimLineIn:(NSRect)text titleSize:(CGFloat)size ink:(NSColor *)ink soft:(NSColor *)soft
{
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] init];
    if ([_title length] > 0) {
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:_title attributes:
            @{NSFontAttributeName: [NSFont boldSystemFontOfSize:size], NSForegroundColorAttributeName: ink}]];
    }
    if ([_subtitle length] > 0) {
        NSString *rest = [line length] > 0 ? [@"  " stringByAppendingString:_subtitle] : _subtitle;
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:rest attributes:
            @{NSFontAttributeName: [NSFont systemFontOfSize:size], NSForegroundColorAttributeName: soft}]];
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    // Centered text cut at its tail would lose both ends here
    [style setAlignment:[line size].width > NSWidth(text) ? NSLeftTextAlignment : NSCenterTextAlignment];
    [style setLineBreakMode:NSLineBreakByTruncatingTail];
    [line addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, [line length])];
    [line drawInRect:NSMakeRect(NSMinX(text), 2, NSWidth(text), size + 5)];
}

- (void)drawRect:(NSRect)dirty
{
    NSRect b = NSInsetRect([self bounds], 0.5, 0.5);
    NSBezierPath *panel = [NSBezierPath bezierPath];
    [panel appendBezierPathWithRoundedRect:b xRadius:kRadius yRadius:kRadius];
    // A soft, slightly warm screen, lit from the top
    NSGradient *g = [[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithCalibratedRed:0.95 green:0.95 blue:0.91 alpha:1]
                  endingColor:[NSColor colorWithCalibratedRed:0.86 green:0.87 blue:0.82 alpha:1]];
    [g drawInBezierPath:panel angle:90];
    [[NSColor colorWithCalibratedWhite:0.52 alpha:1] set];
    [panel setLineWidth:1];
    [panel stroke];

    NSColor *ink = [NSColor colorWithCalibratedWhite:0.12 alpha:1];
    NSColor *soft = [NSColor colorWithCalibratedWhite:0.35 alpha:1];
    CGFloat titleSize = _compact || _slim ? 11 : 12;
    CGFloat lineSize = _compact || _slim ? 10 : 11;
    NSRect text = NSInsetRect([self bounds], 12, 0);

    if (!_showsPosition && _subtitle == nil) {
        // Idle: the name, with a note beside it
        NSFont *font = [NSFont boldSystemFontOfSize:titleSize + 1];
        NSDictionary *attrs = @{NSFontAttributeName: font};
        NSSize size = [_title ?: @"" sizeWithAttributes:attrs];
        CGFloat glyph = 16;
        CGFloat x = NSMidX(text) - (size.width + glyph + 6) / 2;
        CGFloat y = NSMidY([self bounds]) - size.height / 2;
        [[SLGlyphs imageNamed:@"music" size:glyph color:soft]
            drawInRect:NSMakeRect(x, NSMidY([self bounds]) - glyph / 2, glyph, glyph)
              fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
        [self drawText:_title font:font color:soft
                inRect:NSMakeRect(x + glyph + 6, y, size.width + 2, size.height + 2)
             alignment:NSLeftTextAlignment];
        return;
    }

    if (_slim) {
        [self drawSlimLineIn:text titleSize:titleSize ink:ink soft:soft];
    } else {
        CGFloat top = _compact ? 3 : 5;
        [self drawText:_title font:[NSFont boldSystemFontOfSize:titleSize] color:ink
                inRect:NSMakeRect(NSMinX(text), top, NSWidth(text), titleSize + 5)
             alignment:NSCenterTextAlignment];
        [self drawText:_subtitle font:[NSFont systemFontOfSize:lineSize] color:soft
                inRect:NSMakeRect(NSMinX(text), top + titleSize + 3, NSWidth(text), lineSize + 5)
             alignment:NSCenterTextAlignment];
    }
    if (!_showsPosition) {
        return;
    }

    NSRect bar = [self barRect];
    NSFont *timeFont = [NSFont systemFontOfSize:lineSize - 1];
    [self drawText:_elapsedText font:timeFont color:soft
            inRect:NSMakeRect(NSMinX([self bounds]) + 4, NSMinY(bar) - 4, kTimeWidth, 14)
         alignment:NSRightTextAlignment];
    [self drawText:_remainingText font:timeFont color:soft
            inRect:NSMakeRect(NSMaxX(bar) + 4, NSMinY(bar) - 4, kTimeWidth, 14)
         alignment:NSLeftTextAlignment];

    NSBezierPath *track = [NSBezierPath bezierPath];
    [track appendBezierPathWithRoundedRect:bar xRadius:kBarHeight / 2 yRadius:kBarHeight / 2];
    [[NSColor colorWithCalibratedWhite:0.98 alpha:0.9] set];
    [track fill];
    [[NSColor colorWithCalibratedWhite:0.45 alpha:1] set];
    [track setLineWidth:1];
    [track stroke];
    if (_maxValue > 0) {
        CGFloat fraction = MAX(0, MIN(1, _value / _maxValue));
        NSRect filled = bar;
        filled.size.width = MAX(kBarHeight, NSWidth(bar) * fraction);
        NSBezierPath *done = [NSBezierPath bezierPath];
        [done appendBezierPathWithRoundedRect:filled xRadius:kBarHeight / 2 yRadius:kBarHeight / 2];
        [[NSColor colorWithCalibratedWhite:0.42 alpha:1] set];
        [done fill];
        if (_seekEnabled) {
            // The knob: a small diamond on the edge of what has played
            CGFloat cx = NSMinX(bar) + NSWidth(bar) * fraction;
            CGFloat cy = NSMidY(bar);
            CGFloat r = kBarHeight * 0.85;
            NSBezierPath *knob = [NSBezierPath bezierPath];
            [knob moveToPoint:NSMakePoint(cx, cy - r)];
            [knob lineToPoint:NSMakePoint(cx + r, cy)];
            [knob lineToPoint:NSMakePoint(cx, cy + r)];
            [knob lineToPoint:NSMakePoint(cx - r, cy)];
            [knob closePath];
            [[NSColor colorWithCalibratedWhite:0.15 alpha:1] set];
            [knob fill];
        }
    }
}

- (void)seekToPoint:(NSPoint)p
{
    NSRect bar = [self barRect];
    double fraction = (p.x - NSMinX(bar)) / NSWidth(bar);
    fraction = MAX(0, MIN(1, fraction));
    _value = fraction * _maxValue;
    [self setNeedsDisplay:YES];
    [_delegate statusDisplay:self seekTo:_value];
}

- (void)mouseDown:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    if (_showsPosition && NSPointInRect(p, [self remainingRect])) {
        [_delegate statusDisplayToggleRemaining:self];
        return;
    }
    NSRect hit = NSInsetRect([self barRect], -4, -6);
    if (_showsPosition && _seekEnabled && NSPointInRect(p, hit)) {
        _dragging = YES;
        [self seekToPoint:p];
    }
}

- (void)mouseDragged:(NSEvent *)event
{
    if (_dragging) {
        [self seekToPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
    }
}

- (void)mouseUp:(NSEvent *)event
{
    _dragging = NO;
}


- (void)setTitle:(NSString *)title
{
    if (![_title isEqual:title]) {
        _title = [title copy];
        [self setNeedsDisplay:YES];
    }
}

- (void)setSubtitle:(NSString *)subtitle
{
    if (_subtitle != subtitle && ![_subtitle isEqual:subtitle]) {
        _subtitle = [subtitle copy];
        [self setNeedsDisplay:YES];
    }
}

- (void)setElapsedText:(NSString *)text
{
    if (![_elapsedText isEqual:text]) {
        _elapsedText = [text copy];
        [self setNeedsDisplay:YES];
    }
}

- (void)setRemainingText:(NSString *)text
{
    if (![_remainingText isEqual:text]) {
        _remainingText = [text copy];
        [self setNeedsDisplay:YES];
    }
}

- (void)setShowsPosition:(BOOL)v
{
    if (_showsPosition != v) {
        _showsPosition = v;
        [self setNeedsDisplay:YES];
    }
}

- (void)setSeekEnabled:(BOOL)v
{
    if (_seekEnabled != v) {
        _seekEnabled = v;
        [self setNeedsDisplay:YES];
    }
}

- (void)setMaxValue:(double)v
{
    if (_maxValue != v) {
        _maxValue = v;
        [self setNeedsDisplay:YES];
    }
}

- (void)setValue:(double)v
{
    // While the knob is held, the player's position would make it jump back
    if (!_dragging && _value != v) {
        _value = v;
        [self setNeedsDisplay:YES];
    }
}

@end
