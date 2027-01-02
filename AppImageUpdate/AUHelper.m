/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUHelper.h"
#import "AUError.h"

@implementation AUHelper
{
    NSString *_path;
    NSTask *_task;
    BOOL _canceled;
}

@synthesize path = _path;

- (instancetype)initWithPath:(NSString *)path
{
    self = [super init];
    if (self) {
        _path = [path copy];
    }
    return self;
}

static NSError *canceledError(void)
{
    return AUMakeError(AUErrorCanceled, NSLocalizedString(@"The update was stopped.", @""), @"");
}

/* Launches unless canceled; the task stays reachable for -cancel. */
- (NSTask *)launch:(NSArray *)arguments input:(NSFileHandle *)input output:(NSPipe *)output
            errors:(NSPipe *)errors error:(NSError **)error
{
    @synchronized(self) {
        if (_canceled) {
            if (error != NULL) {
                *error = canceledError();
            }
            return nil;
        }
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:_path]) {
            if (error != NULL) {
                *error = AUMakeError(AUErrorDownload,
                                     NSLocalizedString(@"Update is damaged.", @""),
                                     NSLocalizedString(@"A part of the application is missing. "
                                                       @"Get the application again.", @""));
            }
            return nil;
        }
        NSTask *task = [[NSTask alloc] init];
        [task setLaunchPath:_path];
        [task setArguments:arguments];
        if (input != nil) {
            [task setStandardInput:input];
        }
        [task setStandardOutput:output];
        [task setStandardError:errors];
        [task launch];
        _task = task;
        return task;
    }
}

- (void)finished
{
    @synchronized(self) {
        _task = nil;
    }
}

- (void)cancel
{
    @synchronized(self) {
        _canceled = YES;
        if ([_task isRunning]) {
            [_task terminate];
        }
    }
}

- (BOOL)isCanceled
{
    @synchronized(self) {
        return _canceled;
    }
}

/* Runs a short command; its output is the result, its errors say why not. */
- (NSData *)outputOf:(NSArray *)arguments status:(int *)status message:(NSString **)message
               error:(NSError **)error
{
    NSPipe *output = [NSPipe pipe];
    NSPipe *errors = [NSPipe pipe];
    NSTask *task = [self launch:arguments input:nil output:output errors:errors error:error];
    if (task == nil) {
        return nil;
    }
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    NSData *said = [[errors fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    [self finished];
    *status = [task terminationStatus];
    *message = [[[NSString alloc] initWithData:said encoding:NSUTF8StringEncoding]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([self isCanceled]) {
        if (error != NULL) {
            *error = canceledError();
        }
        return nil;
    }
    return data;
}

- (NSData *)fetchURLString:(NSString *)urlString error:(NSError **)error
{
    int status = 0;
    NSString *message = nil;
    NSData *data = [self outputOf:@[ @"get", urlString ] status:&status message:&message
                            error:error];
    if (data == nil || status == 0) {
        return data;
    }
    if (error != NULL) {
        NSString *host = [[NSURL URLWithString:urlString] host];
        if (status == 3) {
            BOOL limited = [message hasSuffix:@"403"] || [message hasSuffix:@"429"];
            *error = AUMakeError(
                AUErrorServer,
                NSLocalizedString(@"The update could not be downloaded.", @""),
                limited ? [NSString stringWithFormat:NSLocalizedString(
                              @"%@ is limiting requests at the moment. Try again in an hour.", @""),
                                                     host]
                        : [NSString stringWithFormat:NSLocalizedString(
                              @"%@ answered with an error (%@). The publisher may have moved "
                              @"or removed the file.", @""), host, message]);
        } else {
            *error = AUMakeError(
                AUErrorNetwork,
                NSLocalizedString(@"The update server could not be reached.", @""),
                [NSString stringWithFormat:NSLocalizedString(
                     @"Check your network connection and try again.\n\n%@", @""), message]);
        }
    }
    return nil;
}

- (NSString *)digest:(NSArray *)arguments error:(NSError **)error
{
    int status = 0;
    NSString *message = nil;
    NSData *data = [self outputOf:arguments status:&status message:&message error:error];
    if (data == nil) {
        return nil;
    }
    if (status != 0) {
        if (error != NULL) {
            *error = AUMakeError(AUErrorNotFound,
                                 NSLocalizedString(@"A file could not be read.", @""), message);
        }
        return nil;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSASCIIStringEncoding];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSString *)sha1OfFile:(NSString *)path error:(NSError **)error
{
    return [self digest:@[ @"sha1", path ] error:error];
}

- (NSString *)sha256OfFile:(NSString *)path zeroing:(NSArray *)ranges error:(NSError **)error
{
    NSMutableArray *arguments = [NSMutableArray arrayWithObjects:@"sha256", path, nil];
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        [arguments addObject:[NSString stringWithFormat:@"%lu", (unsigned long)range.location]];
        [arguments addObject:[NSString stringWithFormat:@"%lu", (unsigned long)range.length]];
    }
    return [self digest:arguments error:error];
}

- (NSString *)updateWithControlFile:(NSString *)zsyncPath
                          URLString:(NSString *)url
                          directory:(NSString *)directory
                               file:(NSFileHandle *)file
                               seed:(NSString *)seed
                              stage:(void (^)(NSString *stage))stage
                           progress:(void (^)(double, long long))progress
                                log:(void (^)(NSString *))log
                              error:(NSError **)error
{
    /* One pipe for both, so neither fills while the other is read. */
    NSPipe *output = [NSPipe pipe];
    NSString *from = seed != nil ? seed : @"";
    NSTask *task = [self launch:file != nil ? @[ @"fill", zsyncPath, url, from ]
                                            : @[ @"update", zsyncPath, url, directory, from ]
                          input:file
                         output:output
                         errors:output
                          error:error];
    if (task == nil) {
        return nil;
    }

    NSString *result = nil;
    NSString *lastMessage = @"";
    NSMutableData *pending = [NSMutableData data];
    NSData *chunk;
    while ([(chunk = [[output fileHandleForReading] availableData]) length] > 0) {
        [pending appendData:chunk];
        NSUInteger start = 0;
        const char *bytes = [pending bytes];
        for (NSUInteger i = 0; i < [pending length]; i++) {
            if (bytes[i] != '\n') {
                continue;
            }
            NSString *line = [[NSString alloc] initWithBytes:bytes + start
                                                      length:i - start
                                                    encoding:NSUTF8StringEncoding];
            start = i + 1;
            if ([line hasPrefix:@"progress "]) {
                NSArray *parts = [line componentsSeparatedByString:@" "];
                if ([parts count] == 3) {
                    progress([[parts objectAtIndex:1] doubleValue],
                             [[parts objectAtIndex:2] longLongValue]);
                }
            } else if ([line hasPrefix:@"stage "]) {
                stage([line substringFromIndex:[@"stage " length]]);
            } else if ([line hasPrefix:@"result "]) {
                result = [line substringFromIndex:[@"result " length]];
            } else if ([line length] > 0) {
                log(line);
                if (![line hasPrefix:@"error "]) {
                    lastMessage = line;
                }
            }
        }
        [pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
    }
    [task waitUntilExit];
    [self finished];

    if ([self isCanceled]) {
        if (error != NULL) {
            *error = canceledError();
        }
        return nil;
    }
    if ([task terminationStatus] != 0 || result == nil) {
        if (error != NULL) {
            *error = AUMakeError(
                AUErrorDownload,
                NSLocalizedString(@"The update could not be completed.", @""),
                [NSString stringWithFormat:NSLocalizedString(
                     @"Your current version was not changed. Try again later.\n\n%@", @""),
                                           lastMessage]);
        }
        return nil;
    }
    return result;
}

@end
