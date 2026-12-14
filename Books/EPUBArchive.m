/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "EPUBArchive.h"
#include <zlib.h>

// The biggest file inflated: a guard against a damaged or hostile size field
// asking for gigabytes
static const uint64_t kMaxEntrySize = 256ull * 1024 * 1024;

@interface EPUBArchiveEntry : NSObject
@property (nonatomic) uint16_t method;
@property (nonatomic) uint64_t compressedSize;
@property (nonatomic) uint64_t size;
@property (nonatomic) uint64_t headerOffset;
@end

@implementation EPUBArchiveEntry
@end

static uint16_t Read16(const uint8_t *p)
{
  return (uint16_t)(p[0] | (p[1] << 8));
}

static uint32_t Read32(const uint8_t *p)
{
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static NSError *ArchiveError(NSString *text)
{
  return [NSError errorWithDomain:@"EPUBArchive" code:1
                         userInfo:@{NSLocalizedDescriptionKey: text}];
}

// Open archives by root, held weakly so a book that goes away takes its
// archive with it
static NSMapTable *registry;

static NSMapTable *Registry(void)
{
  @synchronized ([EPUBArchive class])
    {
      if (registry == nil)
        {
          registry = [NSMapTable strongToWeakObjectsMapTable];
        }
      return registry;
    }
}

@implementation EPUBArchive
{
  NSData *_data;
  NSDictionary<NSString *, EPUBArchiveEntry *> *_entries;
  NSString *_root;
}

+ (instancetype)archiveWithData:(NSData *)data error:(NSError **)error
{
  EPUBArchive *a = [[self alloc] init];
  if (![a readDirectoryOf:data error:error])
    {
      return nil;
    }
  return a;
}

- (void)dealloc
{
  [self unregister];
}

// A name must stay inside the container: no absolute paths, no "..", no
// backslashes that another system would read as folders
static BOOL IsSafeName(NSString *name)
{
  if ([name length] == 0 || [name hasPrefix:@"/"] || [name rangeOfString:@"\\"].location != NSNotFound)
    {
      return NO;
    }
  for (NSString *part in [name componentsSeparatedByString:@"/"])
    {
      if ([part isEqualToString:@".."])
        {
          return NO;
        }
    }
  return YES;
}

// Only the central directory at the end of the file is read here; the
// files themselves are left alone until they are asked for
- (BOOL)readDirectoryOf:(NSData *)data error:(NSError **)error
{
  const uint8_t *p = [data bytes];
  NSUInteger len = [data length];
  if (len < 22)
    {
      if (error) { *error = ArchiveError(NSLocalizedString(@"The book is not a ZIP container", nil)); }
      return NO;
    }
  // The end record is the last thing in the file, before a comment of at
  // most 65535 bytes
  NSInteger end = -1;
  NSUInteger lowest = len > 22 + 65535 ? len - 22 - 65535 : 0;
  for (NSUInteger i = len - 22 + 1; i-- > lowest;)
    {
      if (Read32(p + i) == 0x06054b50)
        {
          end = (NSInteger)i;
          break;
        }
    }
  if (end < 0)
    {
      if (error) { *error = ArchiveError(NSLocalizedString(@"The book's ZIP directory is missing", nil)); }
      return NO;
    }
  NSUInteger count = Read16(p + end + 10);
  uint64_t dirSize = Read32(p + end + 12);
  uint64_t dirOffset = Read32(p + end + 16);
  if (dirOffset + dirSize > (uint64_t)end)
    {
      if (error) { *error = ArchiveError(NSLocalizedString(@"The book's ZIP directory is damaged", nil)); }
      return NO;
    }

  NSMutableDictionary *entries = [NSMutableDictionary dictionaryWithCapacity:count];
  uint64_t off = dirOffset;
  for (NSUInteger i = 0; i < count; i++)
    {
      if (off + 46 > (uint64_t)end || Read32(p + off) != 0x02014b50)
        {
          if (error) { *error = ArchiveError(NSLocalizedString(@"The book's ZIP directory is damaged", nil)); }
          return NO;
        }
      uint16_t flags = Read16(p + off + 8);
      uint16_t method = Read16(p + off + 10);
      uint64_t compressed = Read32(p + off + 20);
      uint64_t size = Read32(p + off + 24);
      uint16_t nameLen = Read16(p + off + 28);
      uint16_t extraLen = Read16(p + off + 30);
      uint16_t commentLen = Read16(p + off + 32);
      uint64_t header = Read32(p + off + 42);
      if (off + 46 + nameLen > (uint64_t)end)
        {
          if (error) { *error = ArchiveError(NSLocalizedString(@"The book's ZIP directory is damaged", nil)); }
          return NO;
        }
      NSString *name = [[NSString alloc] initWithBytes:p + off + 46 length:nameLen
                                              encoding:NSUTF8StringEncoding];
      if (name == nil)
        {
          name = [[NSString alloc] initWithBytes:p + off + 46 length:nameLen
                                        encoding:NSISOLatin1StringEncoding];
        }
      if (!IsSafeName(name))
        {
          if (error) { *error = ArchiveError(NSLocalizedString(@"The book holds a file outside its container", nil)); }
          return NO;
        }
      // Encrypted files cannot be read, and folders hold nothing
      if (!(flags & 0x0001) && ![name hasSuffix:@"/"])
        {
          EPUBArchiveEntry *e = [[EPUBArchiveEntry alloc] init];
          e.method = method;
          e.compressedSize = compressed;
          e.size = size;
          e.headerOffset = header;
          entries[name] = e;
        }
      off += 46 + nameLen + extraLen + commentLen;
    }
  _data = data;
  _entries = [entries copy];
  return YES;
}

- (NSArray<NSString *> *)paths
{
  return [_entries allKeys];
}

static NSString *EntryKey(NSString *relativePath)
{
  NSString *key = relativePath;
  while ([key hasPrefix:@"./"])
    {
      key = [key substringFromIndex:2];
    }
  return key;
}

- (BOOL)hasPath:(NSString *)relativePath
{
  return _entries[EntryKey(relativePath)] != nil;
}

- (NSData *)dataForPath:(NSString *)relativePath
{
  EPUBArchiveEntry *e = _entries[EntryKey(relativePath)];
  if (e == nil || e.size > kMaxEntrySize)
    {
      return nil;
    }
  const uint8_t *p = [_data bytes];
  uint64_t len = [_data length];
  uint64_t h = e.headerOffset;
  if (h + 30 > len || Read32(p + h) != 0x04034b50)
    {
      return nil;
    }
  // The local header's name and extra field may differ in length from the
  // directory's, so the data starts after its own
  uint64_t start = h + 30 + Read16(p + h + 26) + Read16(p + h + 28);
  if (start + e.compressedSize > len)
    {
      return nil;
    }
  if (e.method == 0)
    {
      return [NSData dataWithBytes:p + start length:(NSUInteger)e.compressedSize];
    }
  if (e.method != 8)
    {
      return nil;
    }
  NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)e.size];
  z_stream z;
  memset(&z, 0, sizeof(z));
  // Negative window bits: raw deflate data, as ZIP stores it
  if (inflateInit2(&z, -MAX_WBITS) != Z_OK)
    {
      return nil;
    }
  z.next_in = (Bytef *)(p + start);
  z.avail_in = (uInt)e.compressedSize;
  z.next_out = [out mutableBytes];
  z.avail_out = (uInt)e.size;
  int rc = inflate(&z, Z_FINISH);
  uLong produced = z.total_out;
  inflateEnd(&z);
  if (rc != Z_STREAM_END || produced != e.size)
    {
      return nil;
    }
  return out;
}

- (NSString *)root
{
  return _root;
}

- (void)registerAtRoot:(NSString *)root
{
  [self unregister];
  _root = [[root stringByStandardizingPath] copy];
  @synchronized ([EPUBArchive class])
    {
      [Registry() setObject:self forKey:_root];
    }
}

- (void)unregister
{
  if (_root == nil)
    {
      return;
    }
  @synchronized ([EPUBArchive class])
    {
      if ([Registry() objectForKey:_root] == self)
        {
          [Registry() removeObjectForKey:_root];
        }
    }
  _root = nil;
}

@end

// The open archive whose root holds path, and path relative to that root
static EPUBArchive *OwnerOf(NSString *path, NSString **relative)
{
  NSString *std = [path stringByStandardizingPath];
  @synchronized ([EPUBArchive class])
    {
      for (NSString *root in Registry())
        {
          if ([std hasPrefix:[root stringByAppendingString:@"/"]])
            {
              *relative = [std substringFromIndex:[root length] + 1];
              return [Registry() objectForKey:root];
            }
        }
    }
  return nil;
}

NSData *EPUBContentData(NSString *path)
{
  if ([path length] == 0)
    {
      return nil;
    }
  NSString *relative = nil;
  EPUBArchive *owner = OwnerOf(path, &relative);
  if (owner != nil)
    {
      return [owner dataForPath:relative];
    }
  return [NSData dataWithContentsOfFile:path];
}

BOOL EPUBContentExists(NSString *path)
{
  if ([path length] == 0)
    {
      return NO;
    }
  NSString *relative = nil;
  EPUBArchive *owner = OwnerOf(path, &relative);
  if (owner != nil)
    {
      return [owner hasPath:relative];
    }
  return [[NSFileManager defaultManager] fileExistsAtPath:path];
}
