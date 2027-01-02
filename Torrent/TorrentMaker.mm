/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentMaker.h"

#include <libtransmission/announce-list.h>
#include <libtransmission/error.h>
#include <libtransmission/makemeta.h>

#include <memory>
#include <string>

@implementation TorrentMaker
{
  std::unique_ptr<tr_metainfo_builder> _builder;
}

- (instancetype)initWithSource: (NSString *)path
{
  self = [super init];
  if (self != nil)
    {
      _builder = std::make_unique<tr_metainfo_builder>(std::string_view{ path.fileSystemRepresentation });
      _trackers = @"";
      _comment = @"";
      _source = @"";
    }
  return self;
}

- (NSUInteger)fileCount
{
  return _builder->file_count();
}

- (unsigned long long)totalSize
{
  return _builder->total_size();
}

- (unsigned long long)pieceCount
{
  return _builder->piece_count();
}

- (unsigned long long)pieceSize
{
  return _builder->piece_size();
}

- (void)setPieceSize: (unsigned long long)pieceSize
{
  _builder->set_piece_size((uint32_t)pieceSize);
}

- (double)progress
{
  auto const status = _builder->checksum_status();
  return status.second == 0 ? 0 : (double)status.first / (double)status.second;
}

- (void)cancel
{
  _builder->cancel_checksums();
}

- (void)writeToFile: (NSString *)path completion: (void (^)(NSString *errorText))completion
{
  tr_announce_list announce;
  if (_trackers.length > 0 && !announce.parse(std::string_view{ _trackers.UTF8String }))
    {
      completion(@"The tracker list has an address that is not valid.");
      return;
    }
  _builder->set_announce_list(announce);
  _builder->set_comment(std::string_view{ _comment.UTF8String });
  _builder->set_source(std::string_view{ _source.UTF8String });
  _builder->set_private(_isPrivate);

  [NSThread detachNewThreadWithBlock: ^{
    tr_metainfo_builder::Checksums checksums = _builder->make_checksums().get();
    tr_error error = checksums.error;
    if (!error)
      {
        _builder->set_piece_hashes(std::move(checksums.piece_hashes));
        _builder->save(std::string_view{ path.fileSystemRepresentation }, &error);
      }
    NSString *text = error ? [[NSString alloc] initWithBytes: error.message().data()
                                                      length: error.message().size()
                                                    encoding: NSUTF8StringEncoding]
                           : nil;
    [[NSOperationQueue mainQueue] addOperationWithBlock: ^{
      completion(text);
    }];
  }];
}

@end
