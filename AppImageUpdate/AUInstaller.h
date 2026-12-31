/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "AUHelper.h"

/* Puts a new version into a folder the user may not change, through sudo and
   the session's password dialog. Only the bundled program's "install" runs as
   root; the download does not. */
@interface AUInstaller : NSObject

/* Whether the user can put a file at the path without help. */
+ (BOOL)canReplaceFileAtPath:(NSString *)path;

/* previousName is the file whose owner the new one gets, nil for none. */
- (instancetype)initWithHelper:(AUHelper *)helper
                          path:(NSString *)path
                  previousName:(NSString *)previousName
                        length:(long long)length
                          mode:(unsigned)mode;

@property (nonatomic, copy) void (^log)(NSString *line);

/* Asks for the password when sudo needs one, and waits for it. */
- (BOOL)requestPermission:(NSError **)error;
/* Afterwards: puts the contents of the file in place. */
- (BOOL)installFile:(NSString *)file error:(NSError **)error;
/* Afterwards: undoes that, without another password. */
- (BOOL)revert;
/* Gives the permission back. */
- (void)close;

@end
