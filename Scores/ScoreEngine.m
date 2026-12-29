#import "ScoreEngine.h"
#import "ScorePage.h"

@implementation ScoreEngine

- (BOOL) startAtPath: (NSString *)path error: (NSString **)error
{
  NSPipe *input = [NSPipe pipe];
  NSPipe *output = [NSPipe pipe];

  if (![[NSFileManager defaultManager] isExecutableFileAtPath: path])
    {
      *error = [NSString stringWithFormat:
        @"The score engine was not found at %@.", path];
      return NO;
    }
  _task = [NSTask new];
  [_task setLaunchPath: path];
  [_task setStandardInput: input];
  [_task setStandardOutput: output];
  [_task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [_task launch];
  _toEngine = [input fileHandleForWriting];
  _fromEngine = [output fileHandleForReading];
  _pending = [NSMutableData new];
  return YES;
}

- (BOOL) send: (NSString *)command
{
  if (![_task isRunning])
    return NO;
  [_toEngine writeData:
    [[command stringByAppendingString: @"\n"]
      dataUsingEncoding: NSUTF8StringEncoding]];
  return YES;
}

/* The next line from the engine, or nil once it has gone. */
- (NSString *) readLine
{
  NSUInteger scanned = 0;

  for (;;)
    {
      const char *bytes = [_pending bytes];
      const char *end = memchr(bytes + scanned, '\n',
                               [_pending length] - scanned);

      if (end != NULL)
        {
          NSUInteger length = end - bytes;
          NSString *line = [[NSString alloc] initWithBytes: bytes
                                                    length: length
                                                  encoding: NSUTF8StringEncoding];

          [_pending replaceBytesInRange: NSMakeRange(0, length + 1)
                              withBytes: NULL
                                 length: 0];
          return line;
        }
      scanned = [_pending length];

      NSData *more = [_fromEngine availableData];

      if ([more length] == 0)
        return nil;
      [_pending appendData: more];
    }
}

- (NSUInteger) openScore: (NSString *)path error: (NSString **)error
{
  NSString *line;

  /* A newline would end the command early. */
  if ([path rangeOfString: @"\n"].location != NSNotFound
    || ![self send: [@"open " stringByAppendingString: path]]
    || (line = [self readLine]) == nil)
    {
      *error = @"The score engine is not running.";
      return 0;
    }
  if (![line hasPrefix: @"score "])
    {
      *error = line;
      return 0;
    }
  return [[line substringFromIndex: 6] integerValue];
}

- (ScorePage *) page: (NSUInteger)number error: (NSString **)error
{
  NSString *line;
  NSArray *words;
  ScorePage *page;

  if (![self send: [NSString stringWithFormat: @"page %lu",
                     (unsigned long)number]]
    || (line = [self readLine]) == nil)
    {
      *error = @"The score engine is not running.";
      return nil;
    }
  words = [line componentsSeparatedByString: @" "];
  if (![line hasPrefix: @"page "] || [words count] != 4)
    {
      *error = line;
      return nil;
    }
  page = [[ScorePage alloc] initWithSize:
    NSMakeSize([[words objectAtIndex: 2] doubleValue],
               [[words objectAtIndex: 3] doubleValue])];
  while ((line = [self readLine]) != nil)
    {
      if ([line isEqualToString: @"end"])
        return page;
      @autoreleasepool
        {
          [page addLine: line];
        }
    }
  *error = @"The score engine stopped in the middle of a page.";
  return nil;
}

- (void) stop
{
  [self send: @"quit"];
  [_toEngine closeFile];
}

@end
