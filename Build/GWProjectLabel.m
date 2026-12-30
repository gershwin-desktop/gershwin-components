/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWProjectLabel.h"
#import "BWToolPath.h"

static NSString *ColorForResult(GWBuildResult result)
{
    switch (result) {
        case GWBuildResultFailed:
            return @"red";
        case GWBuildResultBuilt:
            return @"yellow";
        case GWBuildResultLaunched:
            return @"green";
    }
    return @"none";
}

@implementation GWProjectLabel

+ (BOOL)labelFolder:(NSString *)folder
          forResult:(GWBuildResult)result
              error:(NSString **)error
{
    NSString *tool = BWToolPath(@"dsutil");
    if (!tool) {
        if (error) {
            *error = @"dsutil is not installed";
        }
        return NO;
    }

    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSPipe *output = [NSPipe pipe];
    [task setLaunchPath:tool];
    [task setArguments:@[@"set-label", folder, ColorForResult(result)]];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardOutput:output];
    [task setStandardError:output];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        if (error) {
            *error = [exception reason];
        }
        return NO;
    }

    /* Read to the end first: this blocks until the tool is done without
     * running the run loop, on which the end of the build is being handled. */
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        if (error) {
            *error = [[[NSString alloc] initWithData:data
                                            encoding:NSUTF8StringEncoding] autorelease];
        }
        return NO;
    }
    return YES;
}

@end
