/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUFiler.h"
#import "DUErrors.h"

// The name Filer serves the requests of other programs under.
static NSString * const kFilerServiceName = @"Workspace";

// Filer installs no header for this; the signature has to be the one of
// its GWRequestServices, or the answer cannot be read.
@protocol DUFilerRequests <NSObject>
- (BOOL)openFile:(NSString *)path
    withApplication:(NSString *)application
      andDeactivate:(BOOL)deactivate;
@end

@implementation DUFiler

+ (BOOL)openFolder:(NSString *)path error:(NSError **)error
{
    BOOL opened = NO;
    @try {
        NSDistantObject *filer = [NSConnection
            rootProxyForConnectionWithRegisteredName:kFilerServiceName
                                                host:nil];
        // A Filer that hangs must not take this window with it.
        NSConnection *connection = [filer connectionForProxy];
        connection.requestTimeout = 5.0;
        connection.replyTimeout = 5.0;
        [filer setProtocolForProxy:@protocol(DUFilerRequests)];
        opened = [(id<DUFilerRequests>)filer openFile:path
                                      withApplication:nil
                                        andDeactivate:YES];
    } @catch (NSException *exception) {
        NSLog(@"Filer did not open %@: %@", path, exception.reason);
    }
    if (!opened && error != NULL) {
        *error = DUErrorMake(DUErrorBackendUnavailable, [NSString stringWithFormat:
            NSLocalizedString(@"Filer could not open \"%@\".", nil), path]);
    }
    return opened;
}

@end
