/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "LibraryStore.h"
#import "LibraryBook.h"

@interface LibraryBook ()

@end

@interface LibraryStore ()

@property (nonatomic, strong) NSMutableArray<LibraryBook *> *mutableBooks;

@end

NSString *const LibraryStoreDidUpdateCoversNotification = @"LibraryStoreDidUpdateCoversNotification";

@implementation LibraryStore

+ (instancetype)sharedStore
{
  static LibraryStore *store = nil;
  if (store == nil)
    store = [[LibraryStore alloc] init];
  return store;
}

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _mutableBooks = [NSMutableArray array];
      [self load];
      [self loadCurrent];
      [self fetchMissingCovers];
    }
  return self;
}

- (NSArray<LibraryBook *> *)books
{
  return [_mutableBooks copy];
}

- (NSString *)storePath
{
  NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                      NSUserDomainMask, YES);
  NSString *base = [dirs firstObject];
  if (base == nil)
    base = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Books"];
  NSString *dir = [base stringByAppendingPathComponent:@"Books"];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [dir stringByAppendingPathComponent:@"library.plist"];
}

- (void)load
{
  NSString *path = [self storePath];
  NSData *data = [NSData dataWithContentsOfFile:path];
  if (data == nil) return;
  @try
    {
      NSArray *arr = [NSKeyedUnarchiver unarchiveObjectWithData:data];
      if ([arr isKindOfClass:[NSArray class]])
        {
          for (id obj in arr)
            {
              if ([obj isKindOfClass:[LibraryBook class]])
                [_mutableBooks addObject:obj];
            }
        }
    }
  @catch (id ex)
    {
      NSLog(@"Books: failed to load library store: %@", ex);
    }
}

// Libraries written before covers were kept point at covers in extraction
// folders that are long gone; each such book is opened once, off the main
// thread so the shelf shows at once, and gets its cover when it is ready
- (void)fetchMissingCovers
{
  NSMutableArray *missing = [NSMutableArray array];
  for (LibraryBook *b in _mutableBooks)
    {
      if (!b.coverChecked)
        {
          [missing addObject:b];
        }
    }
  if ([missing count] == 0)
    {
      return;
    }
  [NSThread detachNewThreadSelector:@selector(fetchCoversOf:) toTarget:self withObject:missing];
}

- (void)fetchCoversOf:(NSArray *)books
{
  @autoreleasepool
    {
      for (LibraryBook *b in books)
        {
          [b refreshCover];
        }
      [self performSelectorOnMainThread:@selector(coversFetched) withObject:nil waitUntilDone:NO];
    }
}

- (void)coversFetched
{
  [self save];
  [[NSNotificationCenter defaultCenter] postNotificationName:LibraryStoreDidUpdateCoversNotification
                                                      object:self];
}

- (void)save
{
  NSString *path = [self storePath];
  NSData *data = [NSKeyedArchiver archivedDataWithRootObject:[_mutableBooks copy]];
  if (data)
    [data writeToFile:path atomically:YES];
}

- (BOOL)containsBookAtPath:(NSString *)path
{
  NSString *std = [path stringByStandardizingPath];
  for (LibraryBook *b in _mutableBooks)
    {
      if ([[b.epubPath stringByStandardizingPath] isEqualToString:std])
        return YES;
    }
  return NO;
}

- (void)addBookAtPath:(NSString *)path
{
  if ([self containsBookAtPath:path]) return;
  LibraryBook *book = [[LibraryBook alloc] initWithEpubPath:path];
  [_mutableBooks addObject:book];
  [self save];
}

- (void)removeBook:(LibraryBook *)book
{
  [_mutableBooks removeObject:book];
  [self save];
}

#pragma mark - Current (open) book

- (NSString *)currentBookFile
{
  return [[[self storePath] stringByDeletingLastPathComponent]
      stringByAppendingPathComponent:@"currentbook.plist"];
}

- (void)loadCurrent
{
  _currentBookPath = [NSString stringWithContentsOfFile:[self currentBookFile]
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
}

- (void)setCurrentBookPath:(NSString *)path
{
  _currentBookPath = [path copy];
  [self saveCurrent];
}

- (void)saveCurrent
{
  if (_currentBookPath == nil) return;
  [_currentBookPath writeToFile:[self currentBookFile]
                     atomically:YES
                       encoding:NSUTF8StringEncoding
                          error:NULL];
}

@end
