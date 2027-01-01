/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TorrentBencode.h"
#import "TorrentDetails.h"
#import "TorrentFileNode.h"
#import "TorrentMetainfo.h"

static NSData *Data(NSString *text)
{
  return [text dataUsingEncoding: NSUTF8StringEncoding];
}

int main(void)
{
  @autoreleasepool
    {
      NSDictionary *value = [TorrentBencode objectFromData: Data(@"d3:agei42e4:listl1:a1:bee")];
      PASS([value[@"age"] integerValue] == 42 && [value[@"list"] count] == 2, "dictionary and list");
      PASS([TorrentBencode objectFromData: Data(@"i-7e")] != nil, "negative integer");
      PASS([TorrentBencode objectFromData: Data(@"d3:age")] == nil, "truncated");
      PASS([TorrentBencode objectFromData: Data(@"i1ejunk")] == nil, "trailing bytes");
      PASS([TorrentBencode objectFromData: Data(@"5:ab")] == nil, "string longer than the data");
      NSString *deep = [@"" stringByPaddingToLength: 100000 withString: @"l" startingAtIndex: 0];
      PASS([TorrentBencode objectFromData: Data(deep)] == nil, "hostile nesting");

      TorrentMetainfo *single = [TorrentMetainfo metainfoWithData:
        Data(@"d4:infod6:lengthi5e4:name4:filee7:comment2:hie")];
      PASS([single.name isEqual: @"file"] && single.totalSize == 5 && single.files.count == 1
           && [single.comment isEqual: @"hi"], "single file torrent");

      TorrentMetainfo *folder = [TorrentMetainfo metainfoWithData:
        Data(@"d4:infod5:filesld6:lengthi3e4:pathl3:sub1:aeed6:lengthi4e4:pathl1:beee4:name3:diree")];
      PASS(folder.files.count == 2 && folder.totalSize == 7, "multi file torrent");
      PASS_EQUAL([folder.files[0] name], @"dir/sub/a", "paths are below the torrent name");
      PASS([TorrentMetainfo metainfoWithData: Data(@"d4:infod4:name3:diree")] == nil, "no files");

      TorrentFileNode *root = [TorrentFileNode treeWithFiles: folder.files];
      TorrentFileNode *top = root.children[0];
      PASS(root.children.count == 1 && top.isFolder && top.length == 7 && top.children.count == 2,
           "one folder at the top");
      TorrentFileNode *sub = top.children[0];
      [sub setWanted: NO];
      PASS(top.wantedState == -1 && sub.wantedState == 0, "unwanted child makes the folder mixed");
      [top.children[1] setPriorityValue: TorrentPriorityHigh];
      PASS(top.priority == NSNotFound && sub.priority == TorrentPriorityNormal, "mixed priority");

      NSMutableIndexSet *unwanted = [NSMutableIndexSet indexSet];
      NSMutableIndexSet *high = [NSMutableIndexSet indexSet];
      NSMutableIndexSet *low = [NSMutableIndexSet indexSet];
      [root collectUnwanted: unwanted high: high low: low];
      PASS([unwanted isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 0]]
           && [high isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 1]] && low.count == 0,
           "collected choices");
      PASS([top.fileIndexes count] == 2, "folder covers both files");
    }
  return 0;
}
