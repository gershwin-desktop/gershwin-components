#import <AppKit/AppKit.h>

/* One page as the engine sent it: its size in points and what to draw. */
@interface ScorePage : NSObject
{
  NSSize _size;
  NSMutableArray *_shapes;
}
- (id) initWithSize: (NSSize)size;
- (NSSize) size;
/* Adds a "fill" or "stroke" protocol line. */
- (void) addLine: (NSString *)line;
- (void) draw;
@end
