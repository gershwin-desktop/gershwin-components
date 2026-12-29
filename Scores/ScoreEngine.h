#import <Foundation/Foundation.h>

@class ScorePage;

/* The engine process, spoken to in the plain text of Engine/PROTOCOL.md. */
@interface ScoreEngine : NSObject
{
  NSTask *_task;
  NSFileHandle *_toEngine;
  NSFileHandle *_fromEngine;
  NSMutableData *_pending;
}
- (BOOL) startAtPath: (NSString *)path error: (NSString **)error;
/* The number of pages, or 0 with *error set. */
- (NSUInteger) openScore: (NSString *)path error: (NSString **)error;
- (ScorePage *) page: (NSUInteger)number error: (NSString **)error;
- (void) stop;
@end
