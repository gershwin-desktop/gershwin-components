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
    return 5;
}

- (CGFloat)knobRadius
{
    // A point smaller in the toolbar's 32 points, to stay below the text
    return _slim ? 4 : 4.5;
}

// One device pixel, so the rims stay one pixel wide when scaled
- (CGFloat)devicePixel
{
    CGFloat scale = [[self window] userSpaceScaleFactor];
    if (scale <= 0) {
        scale = [[NSScreen mainScreen] userSpaceScaleFactor];
    }
    return scale > 0 ? 1 / scale : 1;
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
    // Set into the bar: a light lip under the display, a darker rim, then
    // the face, shaded from its top edge.  The view is flipped, so each
    // gradient starts at the top
    CGFloat px = [self devicePixel];
    NSRect b = NSInsetRect([self bounds], 1, 1);
    [[NSColor colorWithCalibratedWhite:1.0 alpha:0.7] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSOffsetRect(b, 0, px) xRadius:kRadius yRadius:kRadius] fill];
    NSBezierPath *outer = [NSBezierPath bezierPathWithRoundedRect:b xRadius:kRadius yRadius:kRadius];
    [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.50 alpha:1]
                                   endingColor:[NSColor colorWithCalibratedWhite:0.68 alpha:1]]
        drawInBezierPath:outer angle:90];
    NSRect faceRect = NSInsetRect(b, px, px);
    NSBezierPath *face = [NSBezierPath bezierPathWithRoundedRect:faceRect xRadius:kRadius - px yRadius:kRadius - px];
    [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.78 green:0.80 blue:0.77 alpha:1]
                                   endingColor:[NSColor colorWithCalibratedRed:0.91 green:0.93 blue:0.91 alpha:1]]
        drawInBezierPath:face angle:90];
    [NSGraphicsContext saveGraphicsState];
    [face addClip];
    [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0 alpha:0.22]
                                   endingColor:[NSColor colorWithCalibratedWhite:0 alpha:0]]
        drawInRect:NSMakeRect(NSMinX(faceRect), NSMinY(faceRect), NSWidth(faceRect), 7) angle:90];
    [NSGraphicsContext restoreGraphicsState];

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

    [self drawText:_elapsedText font:[self timeFont] color:soft inRect:layout.elapsed
         alignment:NSRightTextAlignment];
    [self drawText:_remainingText font:[self timeFont] color:soft inRect:layout.remaining
         alignment:NSLeftTextAlignment];

    [self drawBar:layout.bar];
}

// A groove with a lip under it, darker where the song has played, and a
// round knob on the edge of what has played while seeking is possible
- (void)drawBar:(NSRect)bar
{
    CGFloat px = [self devicePixel];
    CGFloat radius = NSHeight(bar) / 2;
    NSBezierPath *groove = [NSBezierPath bezierPathWithRoundedRect:bar xRadius:radius yRadius:radius];
    [[NSColor colorWithCalibratedWhite:1.0 alpha:0.6] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSOffsetRect(bar, 0, px) xRadius:radius yRadius:radius] fill];
    [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.82 alpha:1]
                                   endingColor:[NSColor colorWithCalibratedWhite:0.93 alpha:1]]
        drawInBezierPath:groove angle:90];

    CGFloat fraction = _maxValue > 0 ? MAX(0, MIN(1, _value / _maxValue)) : 0;
    CGFloat playX = NSMinX(bar) + NSWidth(bar) * fraction;
    [NSGraphicsContext saveGraphicsState];
    [groove addClip];
    if (playX > NSMinX(bar)) {
        [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.38 alpha:1]
                                       endingColor:[NSColor colorWithCalibratedWhite:0.58 alpha:1]]
            drawInRect:NSMakeRect(NSMinX(bar), NSMinY(bar), playX - NSMinX(bar), NSHeight(bar)) angle:90];
    }
    [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0 alpha:0.3]
                                   endingColor:[NSColor colorWithCalibratedWhite:0 alpha:0]]
        drawInRect:NSMakeRect(NSMinX(bar), NSMinY(bar), NSWidth(bar), 3 * px) angle:90];
    [NSGraphicsContext restoreGraphicsState];
    NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bar, px / 2, px / 2)
                                                        xRadius:radius yRadius:radius];
    [rim setLineWidth:px];
    [[NSColor colorWithCalibratedWhite:0.35 alpha:1] setStroke];
    [rim stroke];

    if (_seekEnabled && _maxValue > 0) {
        CGFloat d = 2 * [self knobRadius];
        NSBezierPath *knob = [NSBezierPath bezierPathWithOvalInRect:
            NSMakeRect(playX - d / 2, NSMidY(bar) - d / 2, d, d)];
        [[NSColor controlColor] setFill];
        [knob fill];
        [[NSColor controlShadowColor] setStroke];
        [knob setLineWidth:px];
        [knob stroke];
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
