/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTBundleWriterErrorDomain;

/**
 * Makes the application for one Windows program.  It is put together in a
 * hidden folder beside its destination and moved there when it is complete,
 * so nobody ever sees or starts half of one.
 */
@interface BTBundleWriter : NSObject
{
    NSString *_name;
    NSString *_folder;
    NSString *_work;
}

/** A name that can be a file name: no slashes, no dot at the start. */
+ (NSString *)fileNameForName:(NSString *)name;

/** folder is where the application will be, such as ~/Applications. */
- (id)initWithName:(NSString *)name folder:(NSString *)folder;

/**
 * May be changed until the information is written: what an installer brings
 * is known only after it ran.
 */
@property (nonatomic, copy) NSString *name;
/** Where the application will be. */
- (NSString *)destination;
/** Where its Windows folder is while it is put together. */
- (NSString *)windowsDirectory;

/** Fails when the destination exists already; to know it before a long download. */
- (BOOL)checkDestinationWithError:(NSError **)error;
/** Makes the hidden folder; fails when the destination exists already. */
- (BOOL)beginWithError:(NSError **)error;

/**
 * info has entries of the Info.plist (BTBundleKeys.h, NSApplicationVersion,
 * NSTypes); names, icon and window class are added.  The folder with the
 * programs that read the menus (BTMenuKeys.h) is taken from beside the
 * launcher.
 */
- (BOOL)writeInfo:(NSDictionary *)info
          iconPNG:(NSData *)icon
         launcher:(NSString *)launcherPath
            error:(NSError **)error;

- (BOOL)finishWithError:(NSError **)error;
/** Removes everything made so far. */
- (void)discard;

@end
