#import "ScoreView.h"
#import "ScorePage.h"

@implementation ScoreView

- (id) initWithFrame: (NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    _zoom = 1.0;
  return self;
}

- (BOOL) isFlipped
{
  return YES;
}

- (BOOL) acceptsFirstResponder
{
  return YES;
}

- (void) resize
{
  if (_page != nil)
    [self setFrameSize: NSMakeSize([_page size].width * _zoom,
                                   [_page size].height * _zoom)];
  [self setNeedsDisplay: YES];
}

- (void) setPage: (ScorePage *)page
{
  _page = page;
  [self resize];
}

- (CGFloat) zoom
{
  return _zoom;
}

- (void) setZoom: (CGFloat)zoom
{
  _zoom = MAX(0.25, MIN(zoom, 6.0));
  [self resize];
}

- (void) drawRect: (NSRect)rect
{
  NSAffineTransform *scale;

  [[NSColor whiteColor] set];
  NSRectFill(rect);
  [NSGraphicsContext saveGraphicsState];
  scale = [NSAffineTransform transform];
  [scale scaleBy: _zoom];
  [scale concat];
  [_page draw];
  [NSGraphicsContext restoreGraphicsState];
}

- (void) keyDown: (NSEvent *)event
{
  NSString *keys = [event charactersIgnoringModifiers];
  unichar key = [keys length] ? [keys characterAtIndex: 0] : 0;

  if (key == NSRightArrowFunctionKey || key == NSPageDownFunctionKey)
    [NSApp sendAction: @selector(nextPage:) to: nil from: self];
  else if (key == NSLeftArrowFunctionKey || key == NSPageUpFunctionKey)
    [NSApp sendAction: @selector(previousPage:) to: nil from: self];
  else
    [super keyDown: event];
}

@end
