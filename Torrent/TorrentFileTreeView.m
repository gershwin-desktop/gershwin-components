/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentFileTreeView.h"
#import "TorrentFileNode.h"
#import "TorrentFormat.h"

@implementation TorrentFileTreeView
{
  NSOutlineView *_outline;
  TorrentFileNode *_root;
  NSUInteger _fileCount;
}

static NSString *const kPriorities[] = { @"Low", @"Normal", @"High", @"Mixed" };

- (NSTableColumn *)addColumn: (NSString *)identifier title: (NSString *)title width: (CGFloat)width cell: (NSCell *)cell
{
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: identifier];
  [[column headerCell] setStringValue: title];
  [column setWidth: width];
  if (cell != nil)
    {
      [column setDataCell: cell];
    }
  [_outline addTableColumn: column];
  return column;
}

- (instancetype)initWithFrame: (NSRect)frame showProgress: (BOOL)showProgress
{
  self = [super initWithFrame: frame];
  if (self == nil)
    {
      return nil;
    }
  [self setHasVerticalScroller: YES];
  [self setHasHorizontalScroller: YES];
  [self setBorderType: NSBezelBorder];
  _outline = [[NSOutlineView alloc] initWithFrame: [[self contentView] bounds]];

  NSTableColumn *name = [self addColumn: @"name" title: @"File" width: NSWidth(frame) - 290 cell: nil];
  [_outline setOutlineTableColumn: name];
  [self addColumn: @"size" title: @"Size" width: 70 cell: nil];
  if (showProgress)
    {
      [self addColumn: @"have" title: @"Progress" width: 60 cell: nil];
    }
  NSButtonCell *check = [[NSButtonCell alloc] init];
  [check setButtonType: NSSwitchButton];
  [check setTitle: @""];
  [check setAllowsMixedState: YES];
  [self addColumn: @"wanted" title: @"Download" width: 70 cell: check];
  NSPopUpButtonCell *priority = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO];
  [priority addItemsWithTitles: @[kPriorities[0], kPriorities[1], kPriorities[2], kPriorities[3]]];
  [priority setBordered: NO];
  [self addColumn: @"priority" title: @"Priority" width: 80 cell: priority];

  /* GNUstep declares the outline view protocols without optional methods. */
  [_outline setDataSource: (id)self];
  [_outline setDelegate: (id)self];
  [self setDocumentView: _outline];
  return self;
}

- (void)setFiles: (NSArray<TorrentFile *> *)files
{
  if (_root != nil && files.count == _fileCount)
    {
      [_root updateWithFiles: files];
      [_outline reloadData];
      return;
    }
  _fileCount = files.count;
  _root = [TorrentFileNode treeWithFiles: files];
  [_outline reloadData];
  for (TorrentFileNode *node in _root.children)
    {
      [_outline expandItem: node];
    }
}

- (void)collectUnwanted: (NSMutableIndexSet *)unwanted
                   high: (NSMutableIndexSet *)high
                    low: (NSMutableIndexSet *)low
{
  [_root collectUnwanted: unwanted high: high low: low];
}

- (NSInteger)outlineView: (NSOutlineView *)outlineView numberOfChildrenOfItem: (id)item
{
  TorrentFileNode *node = item != nil ? item : _root;
  return (NSInteger)node.children.count;
}

- (id)outlineView: (NSOutlineView *)outlineView child: (NSInteger)index ofItem: (id)item
{
  TorrentFileNode *node = item != nil ? item : _root;
  return node.children[(NSUInteger)index];
}

- (BOOL)outlineView: (NSOutlineView *)outlineView isItemExpandable: (id)item
{
  return [(TorrentFileNode *)item isFolder];
}

- (id)outlineView: (NSOutlineView *)outlineView objectValueForTableColumn: (NSTableColumn *)column byItem: (id)item
{
  TorrentFileNode *node = item;
  NSString *identifier = [column identifier];

  if ([identifier isEqualToString: @"name"])
    {
      return node.name;
    }
  if ([identifier isEqualToString: @"size"])
    {
      return [TorrentFormat storageString: node.length];
    }
  if ([identifier isEqualToString: @"have"])
    {
      double fraction = node.length > 0 ? (double)node.have / (double)node.length : 0;
      return [NSString stringWithFormat: @"%@%%", [TorrentFormat percentString: fraction * 100.0]];
    }
  if ([identifier isEqualToString: @"wanted"])
    {
      return @(node.wantedState);
    }
  NSInteger priority = node.priority;
  return @(priority == NSNotFound ? 3 : priority + 1);
}

- (void)outlineView: (NSOutlineView *)outlineView
     setObjectValue: (id)value
     forTableColumn: (NSTableColumn *)column
             byItem: (id)item
{
  TorrentFileNode *node = item;
  NSString *identifier = [column identifier];

  if ([identifier isEqualToString: @"wanted"])
    {
      BOOL wanted = node.wantedState != NSOnState;
      [node setWanted: wanted];
      if (_wantedChanged)
        {
          _wantedChanged(node.fileIndexes, wanted);
        }
    }
  else if ([identifier isEqualToString: @"priority"])
    {
      NSInteger choice = [value integerValue];
      if (choice <= 2)
        {
          TorrentPriority priority = (TorrentPriority)(choice - 1);
          [node setPriorityValue: priority];
          if (_priorityChanged)
            {
              _priorityChanged(node.fileIndexes, priority);
            }
        }
    }
  else if ([identifier isEqualToString: @"name"] && _renamed)
    {
      _renamed(node.path, value);
    }
  [_outline reloadData];
}

- (BOOL)outlineView: (NSOutlineView *)outlineView shouldEditTableColumn: (NSTableColumn *)column item: (id)item
{
  NSString *identifier = [column identifier];
  if ([identifier isEqualToString: @"name"])
    {
      return _renamed != nil;
    }
  return ![identifier isEqualToString: @"size"] && ![identifier isEqualToString: @"have"];
}

@end
