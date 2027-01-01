/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentFileNode.h"

/* NSControlStateValue's numbers, so that this file needs no AppKit. */
enum
{
  kOff = 0,
  kOn = 1,
  kMixed = -1
};

@implementation TorrentFileNode
{
  NSString *_name;
  NSString *_path;
  NSMutableArray<TorrentFileNode *> *_children;
  TorrentFile *_file;
}

@synthesize name = _name;
@synthesize path = _path;

- (instancetype)initWithName: (NSString *)name path: (NSString *)path file: (TorrentFile *)file
{
  self = [super init];
  if (self != nil)
    {
      _name = [name copy];
      _path = [path copy];
      _file = file;
      if (file == nil)
        {
          _children = [NSMutableArray array];
        }
    }
  return self;
}

+ (TorrentFileNode *)treeWithFiles: (NSArray<TorrentFile *> *)files
{
  TorrentFileNode *root = [[self alloc] initWithName: @"" path: @"" file: nil];
  NSMutableDictionary<NSString *, TorrentFileNode *> *folders = [NSMutableDictionary dictionary];

  for (TorrentFile *file in files)
    {
      NSArray<NSString *> *parts = [file.name componentsSeparatedByString: @"/"];
      TorrentFileNode *parent = root;
      NSMutableString *path = [NSMutableString string];

      for (NSUInteger index = 0; index < parts.count; index++)
        {
          if (index > 0)
            {
              [path appendString: @"/"];
            }
          [path appendString: parts[index]];
          BOOL leaf = index + 1 == parts.count;
          TorrentFileNode *node = leaf ? nil : folders[path];

          if (node == nil)
            {
              node = [[self alloc] initWithName: parts[index] path: path file: leaf ? file : nil];
              [parent->_children addObject: node];
              if (!leaf)
                {
                  folders[[path copy]] = node;
                }
            }
          parent = node;
        }
    }
  return root;
}

- (NSArray<TorrentFileNode *> *)children
{
  return _children != nil ? _children : @[];
}

- (BOOL)isFolder
{
  return _file == nil;
}

- (unsigned long long)length
{
  if (_file != nil)
    {
      return _file.length;
    }
  unsigned long long total = 0;
  for (TorrentFileNode *child in _children)
    {
      total += child.length;
    }
  return total;
}

- (unsigned long long)have
{
  if (_file != nil)
    {
      return _file.have;
    }
  unsigned long long total = 0;
  for (TorrentFileNode *child in _children)
    {
      total += child.have;
    }
  return total;
}

- (NSInteger)wantedState
{
  if (_file != nil)
    {
      return _file.wanted ? kOn : kOff;
    }
  BOOL on = NO;
  BOOL off = NO;
  for (TorrentFileNode *child in _children)
    {
      NSInteger state = child.wantedState;
      on = on || state != kOff;
      off = off || state != kOn;
    }
  return on && off ? kMixed : (on ? kOn : kOff);
}

- (NSInteger)priority
{
  if (_file != nil)
    {
      return _file.priority;
    }
  NSInteger priority = NSNotFound;
  for (TorrentFileNode *child in _children)
    {
      if (priority != NSNotFound && child.priority != priority)
        {
          return NSNotFound;
        }
      priority = child.priority;
      if (priority == NSNotFound)
        {
          break;
        }
    }
  return priority;
}

- (void)addIndexesTo: (NSMutableIndexSet *)indexes
{
  if (_file != nil)
    {
      [indexes addIndex: (NSUInteger)_file.index];
      return;
    }
  for (TorrentFileNode *child in _children)
    {
      [child addIndexesTo: indexes];
    }
}

- (NSIndexSet *)fileIndexes
{
  NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
  [self addIndexesTo: indexes];
  return indexes;
}

- (void)setWanted: (BOOL)wanted
{
  _file.wanted = wanted;
  for (TorrentFileNode *child in _children)
    {
      [child setWanted: wanted];
    }
}

- (void)setPriorityValue: (TorrentPriority)priority
{
  _file.priority = priority;
  for (TorrentFileNode *child in _children)
    {
      [child setPriorityValue: priority];
    }
}

- (void)applyFiles: (NSDictionary<NSNumber *, TorrentFile *> *)files
{
  if (_file != nil)
    {
      TorrentFile *newer = files[@(_file.index)];
      if (newer != nil)
        {
          _file = newer;
        }
      return;
    }
  for (TorrentFileNode *child in _children)
    {
      [child applyFiles: files];
    }
}

- (void)updateWithFiles: (NSArray<TorrentFile *> *)files
{
  NSMutableDictionary<NSNumber *, TorrentFile *> *byIndex = [NSMutableDictionary dictionary];
  for (TorrentFile *file in files)
    {
      byIndex[@(file.index)] = file;
    }
  [self applyFiles: byIndex];
}

- (void)collectUnwanted: (NSMutableIndexSet *)unwanted
                   high: (NSMutableIndexSet *)high
                    low: (NSMutableIndexSet *)low
{
  if (_file != nil)
    {
      NSUInteger index = (NSUInteger)_file.index;
      if (!_file.wanted)
        {
          [unwanted addIndex: index];
        }
      if (_file.priority == TorrentPriorityHigh)
        {
          [high addIndex: index];
        }
      if (_file.priority == TorrentPriorityLow)
        {
          [low addIndex: index];
        }
      return;
    }
  for (TorrentFileNode *child in _children)
    {
      [child collectUnwanted: unwanted high: high low: low];
    }
}

@end
