#import <AppKit/AppKit.h>

@class ScorePage;

/* A page on white paper at a zoom factor. */
@interface ScoreView : NSView
{
  ScorePage *_page;
  CGFloat _zoom;
}
- (void) setPage: (ScorePage *)page;
- (CGFloat) zoom;
- (void) setZoom: (CGFloat)zoom;
@end
