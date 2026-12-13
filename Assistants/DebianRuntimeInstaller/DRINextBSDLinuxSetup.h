/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// DRINextBSDLinuxSetup.h
// Debian Runtime Installer - NextBSD Linux root setup
//
// NextBSD ships its own Linux root builder (nextbsd-linux-bootstrap, a Devuan
// root at the Linux emulation path, managed with apt inside it) and has no
// kld tools or rc.conf, so it is set up differently from FreeBSD.
//

#import <Foundation/Foundation.h>

@class DRINextBSDLinuxSetup;

@protocol DRINextBSDLinuxSetupDelegate <NSObject>
- (void)linuxSetup:(DRINextBSDLinuxSetup *)setup
      didBeginStep:(NSString *)title
           atIndex:(NSUInteger)index
             count:(NSUInteger)count;
- (void)linuxSetup:(DRINextBSDLinuxSetup *)setup didOutputLine:(NSString *)line;
// error is nil on success
- (void)linuxSetup:(DRINextBSDLinuxSetup *)setup didFinishWithError:(NSString *)error;
@end

BOOL DRIIsNextBSD(void);

@interface DRINextBSDLinuxSetup : NSObject
{
  id<DRINextBSDLinuxSetupDelegate> _delegate;
  BOOL _installsFirefox;
  NSString *_rootPath;
  NSMutableArray *_steps;
  NSUInteger _stepCount;
  NSTask *_task;
  NSFileHandle *_output;
  NSMutableData *_pending;
  NSString *_currentTitle;
  BOOL _running;
}

@property (nonatomic, assign) id<DRINextBSDLinuxSetupDelegate> delegate;
@property (nonatomic, assign) BOOL installsFirefox;

// The Linux emulation path from compat.linux.emul_path, or nil with *error set.
+ (NSString *)linuxRootPathWithError:(NSString **)error;
// Same test as nextbsd-linux-bootstrap uses before it refuses to erase a root.
+ (BOOL)hasLinuxRootAtPath:(NSString *)path;
// Free bytes on the filesystem that holds path (or its nearest existing parent).
+ (long long)freeBytesForPath:(NSString *)path;
// Points ALSA in the root at OSS. An existing file is left alone (*kept is
// YES when it differs). Returns nil on success, else what went wrong.
+ (NSString *)writeAsoundConfInRoot:(NSString *)rootPath keptExisting:(BOOL *)kept;

- (instancetype)initWithRootPath:(NSString *)rootPath;
- (NSString *)rootPath;
- (void)start;
- (void)cancel;

@end
