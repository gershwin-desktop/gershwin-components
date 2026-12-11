/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The outcome of running one Bluetooth command line tool. */
@interface BluetoothCommandResult : NSObject
{
    int status;
    BOOL timedOut;
    BOOL launched;
    NSData *output;
    NSData *errorOutput;
}

@property (assign) int status;
@property (assign) BOOL timedOut;
@property (assign) BOOL launched;
@property (retain) NSData *output;
@property (retain) NSData *errorOutput;

/* Exited by itself with status 0. */
- (BOOL)succeeded;
- (NSString *)outputString;
- (NSString *)errorString;

@end

@interface BluetoothCommand : NSObject

/* Runs a tool and collects what it prints, in the C locale so the output
   is the one the parsers know. Blocks, so never call it on the main
   thread. A tool still running after the timeout is terminated, and the
   result says so. */
+ (BluetoothCommandResult *)run:(NSString *)path
                      arguments:(NSArray *)arguments
                        timeout:(NSTimeInterval)timeout;

/* The first executable called name in PATH or in the usual system
   directories, which a pane may not have in its PATH; nil if none. */
+ (NSString *)pathForTool:(NSString *)name;

/* Text from a tool's output, which need not be valid UTF-8: tools that cut
   names to a column width can split a character. */
+ (NSString *)stringFromData:(NSData *)data;

@end
