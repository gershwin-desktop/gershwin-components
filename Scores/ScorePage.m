#import "ScorePage.h"

@interface ScoreShape : NSObject
{
@public
  NSBezierPath *path;
  NSColor *color;
  BOOL stroke;
}
@end

@implementation ScoreShape
@end

/* The next space separated word of *rest, or NULL. */
static const char *
word(char **rest)
{
  return strtok_r(NULL, " ", rest);
}

static double
number(char **rest)
{
  const char *w = word(rest);

  return w != NULL ? strtod(w, NULL) : 0.0;
}

static NSPoint
point(char **rest, const char *x)
{
  double px = x != NULL ? strtod(x, NULL) : number(rest);

  return NSMakePoint(px, number(rest));
}

@implementation ScorePage

- (id) initWithSize: (NSSize)size
{
  if ((self = [super init]) != nil)
    {
      _size = size;
      _shapes = [NSMutableArray new];
    }
  return self;
}

- (NSSize) size
{
  return _size;
}

- (void) addLine: (NSString *)line
{
  char *copy = strdup([line UTF8String]);
  char *rest = NULL;
  const char *op = strtok_r(copy, " ", &rest);
  ScoreShape *shape = [ScoreShape new];
  NSBezierPath *path = [NSBezierPath bezierPath];
  double r, g, b, a;
  const char *w;

  if (op == NULL || (strcmp(op, "fill") != 0 && strcmp(op, "stroke") != 0))
    {
      free(copy);
      return;
    }
  shape->stroke = (strcmp(op, "stroke") == 0);
  r = number(&rest) / 255;
  g = number(&rest) / 255;
  b = number(&rest) / 255;
  a = number(&rest) / 255;
  shape->color = [NSColor colorWithCalibratedRed: r green: g blue: b alpha: a];

  if (shape->stroke)
    {
      CGFloat dashes[16];
      NSInteger i, count;
      const char *cap, *join;

      double width = number(&rest);

      [path setLineWidth: width];
      cap = word(&rest);
      join = word(&rest);
      if (cap != NULL && join != NULL)
        {
          [path setLineCapStyle: strcmp(cap, "round") == 0 ? NSRoundLineCapStyle
            : strcmp(cap, "square") == 0 ? NSSquareLineCapStyle
            : NSButtLineCapStyle];
          [path setLineJoinStyle: strcmp(join, "round") == 0 ? NSRoundLineJoinStyle
            : strcmp(join, "miter") == 0 ? NSMiterLineJoinStyle
            : NSBevelLineJoinStyle];
        }
      count = (NSInteger)number(&rest);
      for (i = 0; i < count; i++)
        {
          double dash = number(&rest) * width;

          if (i < 16)
            dashes[i] = dash;
        }
      if (count > 0)
        [path setLineDash: dashes count: MIN(count, 16) phase: 0];
    }
  else
    {
      w = word(&rest);
      [path setWindingRule: (w != NULL && strcmp(w, "winding") == 0)
        ? NSNonZeroWindingRule : NSEvenOddWindingRule];
    }

  while ((w = word(&rest)) != NULL)
    {
      if (strcmp(w, "M") == 0)
        [path moveToPoint: point(&rest, NULL)];
      else if (strcmp(w, "L") == 0)
        [path lineToPoint: point(&rest, NULL)];
      else if (strcmp(w, "C") == 0)
        {
          NSPoint c1 = point(&rest, NULL);
          NSPoint c2 = point(&rest, NULL);
          NSPoint to = point(&rest, NULL);

          [path curveToPoint: to controlPoint1: c1 controlPoint2: c2];
        }
      else if (strcmp(w, "Z") == 0)
        [path closePath];
    }
  shape->path = path;
  [_shapes addObject: shape];
  free(copy);
}

- (void) draw
{
  NSEnumerator *e = [_shapes objectEnumerator];
  ScoreShape *shape;

  while ((shape = [e nextObject]) != nil)
    {
      [shape->color set];
      if (shape->stroke)
        [shape->path stroke];
      else
        [shape->path fill];
    }
}

@end
