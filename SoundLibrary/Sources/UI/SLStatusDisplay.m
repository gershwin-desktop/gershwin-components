/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLStatusDisplay.h"
#import "SLGlyphs.h"

static const CGFloat kRadius = 7.0;
// The text keeps clear of the rounded corners
static const CGFloat kTextInset = 12.0;
// The times sit this far from the side edges and from the bar's knob
static const CGFloat kTimeInset = 8.0;
static const CGFloat kTimeGap = 4.0;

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

- (NSFont *)titleFont
{
    return [NSFont boldSystemFontOfSize:_slim ? 11 : 12];
}

- (NSFont *)subtitleFont
{
    return [NSFont systemFontOfSize:_slim ? 11 : (_compact ? 10.5 : 11)];
}

- (NSFont *)timeFont
{
    return [NSFont systemFontOfSize:_slim ? 9 : 10];
}

- (CGFloat)barHeight
{
    return _slim ? 5 : 6;
}

- (CGFloat)knobRadius
{
    return _slim ? 4 : 5;
}

static CGFloat lineHeight(NSFont *font)
{
    return ceil([@"Hg" sizeWithAttributes:@{NSFontAttributeName: font}].height);
}

- (SLStatusDisplayLayout)displayLayout
{
    NSRect b = [self bounds];
    CGFloat titleHeight = lineHeight([self titleFont]);
    CGFloat subtitleHeight = _slim ? 0 : lineHeight([self subtitleFont]);
    // Without a position (a stream) the text alone is centered
    CGFloat timeHeight = _showsPosition ? lineHeight([self timeFont]) : 0;
    // What is left over goes in equal parts above the text, between the
    // text and the position and below the position, so neither row
    // crowds the other or the edge
    CGFloat spare = MAX(0, NSHeight(b) - titleHeight - subtitleHeight - timeHeight);
    CGFloat pad = floor(spare / (_showsPosition ? 3 : 2));
    CGFloat gap = _showsPosition ? spare - 2 * pad : 0;

    SLStatusDisplayLayout layout;
    CGFloat textWidth = NSWidth(b) - 2 * kTextInset;
    CGFloat y = NSMinY(b) + pad;
    layout.title = NSMakeRect(NSMinX(b) + kTextInset, y, textWidth, titleHeight);
    y += titleHeight;
    layout.subtitle = _slim ? NSZeroRect : NSMakeRect(NSMinX(b) + kTextInset, y, textWidth, subtitleHeight);
    y += subtitleHeight + gap;

    // Wide enough for the longest time the song can show, so the bar
    // keeps its length while it plays
    NSString *widest = _maxValue >= 3600 ? @"-0:00:00" : @"-00:00";
    CGFloat timeWidth = ceil([widest sizeWithAttributes:@{NSFontAttributeName: [self timeFont]}].width) + 2;
    layout.elapsed = NSMakeRect(NSMinX(b) + kTimeInset, y, timeWidth, timeHeight);
    layout.remaining = NSMakeRect(NSMaxX(b) - kTimeInset - timeWidth, y, timeWidth, timeHeight);
    CGFloat barHeight = [self barHeight];
    CGFloat clearance = kTimeGap + [self knobRadius];
    CGFloat barX = NSMaxX(layout.elapsed) + clearance;
    layout.bar = NSMakeRect(barX, floor(y + (timeHeight - barHeight) / 2),
                            MAX(0, NSMinX(layout.remaining) - clearance - barX), barHeight);
    return layout;
}

- (NSRect)barRect
{
    return [self displayLayout].bar;
}

- (NSRect)remainingRect
{
    return NSInsetRect([self displayLayout].remaining, -2, -3);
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
- (void)drawSlimLineIn:(NSRect)text ink:(NSColor *)ink soft:(NSColor *)soft
{
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] init];
    if ([_title length] > 0) {
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:_title attributes:
            @{NSFontAttributeName: [self titleFont], NSForegroundColorAttributeName: ink}]];
    }
    if ([_subtitle length] > 0) {
        NSString *rest = [line length] > 0 ? [@"  " stringByAppendingString:_subtitle] : _subtitle;
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:rest attributes:
            @{NSFontAttributeName: [self subtitleFont], NSForegroundColorAttributeName: soft}]];
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    // Centered text cut at its tail would lose both ends here
    [style setAlignment:[line size].width > NSWidth(text) ? NSLeftTextAlignment : NSCenterTextAlignment];
    [style setLineBreakMode:NSLineBreakByTruncatingTail];
    [line addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, [line length])];
    [line drawInRect:text];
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
    NSRect text = NSInsetRect([self bounds], kTextInset, 0);

    if (!_showsPosition && _subtitle == nil) {
        // Idle: the name, with a note beside it
        NSFont *font = [NSFont boldSystemFontOfSize:[[self titleFont] pointSize] + 1];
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

    SLStatusDisplayLayout layout = [self displayLayout];
    if (_slim) {
        [self drawSlimLineIn:layout.title ink:ink soft:soft];
    } else {
        [self drawText:_title font:[self titleFont] color:ink inRect:layout.title
             alignment:NSCenterTextAlignment];
        [self drawText:_subtitle font:[self subtitleFont] color:soft inRect:layout.subtitle
             alignment:NSCenterTextAlignment];
    }
    if (!_showsPosition) {
        return;
    }

    NSRect bar = layout.bar;
    CGFloat barHeight = [self barHeight];
    [self drawText:_elapsedText font:[self timeFont] color:soft inRect:layout.elapsed
         alignment:NSRightTextAlignment];
    [self drawText:_remainingText font:[self timeFont] color:soft inRect:layout.remaining
         alignment:NSLeftTextAlignment];

    NSBezierPath *track = [NSBezierPath bezierPath];
    [track appendBezierPathWithRoundedRect:bar xRadius:barHeight / 2 yRadius:barHeight / 2];
    [[NSColor colorWithCalibratedWhite:0.98 alpha:0.9] set];
    [track fill];
    [[NSColor colorWithCalibratedWhite:0.45 alpha:1] set];
    [track setLineWidth:1];
    [track stroke];
    if (_maxValue > 0) {
        CGFloat fraction = MAX(0, MIN(1, _value / _maxValue));
        NSRect filled = bar;
        filled.size.width = MAX(barHeight, NSWidth(bar) * fraction);
        NSBezierPath *done = [NSBezierPath bezierPath];
        [done appendBezierPathWithRoundedRect:filled xRadius:barHeight / 2 yRadius:barHeight / 2];
        [[NSColor colorWithCalibratedWhite:0.42 alpha:1] set];
        [done fill];
        if (_seekEnabled) {
            // The knob: a small diamond on the edge of what has played
            CGFloat cx = NSMinX(bar) + NSWidth(bar) * fraction;
            CGFloat cy = NSMidY(bar);
            CGFloat r = [self knobRadius];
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
