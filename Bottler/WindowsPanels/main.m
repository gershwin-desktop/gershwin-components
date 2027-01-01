/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Started by PanelInside.c for one file dialog of a Windows program, with
   the paths of two files: the question, and the one for the answer (see
   BTPanelExchange.h). */

#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>
#import "BTPanelExchange.h"
#import "../../Menu/ToolkitModules/core/filepanel.h"

static NSDictionary *answerTo(NSDictionary *request)
{
    NSString *name = [[[NSProcessInfo processInfo] environment] objectForKey:GWFilePanelServerNameVariable];
    @try {
        NSConnection *connection = [NSConnection
            connectionWithRegisteredName:[name length] > 0 ? name : GWFilePanelServerName host:nil];
        /* Only finding the server is limited: a panel stays open for as
           long as the person likes. */
        [connection setRequestTimeout:3];
        [connection setReplyTimeout:3];
        id server = [connection rootProxy];
        if (server == nil) {
            return nil;
        }
        [server setProtocolForProxy:@protocol(GWFilePanelServer)];
        [connection setReplyTimeout:[[NSDate distantFuture] timeIntervalSinceNow]];
        return [(id <GWFilePanelServer>)server runFilePanel:request] ?: @{};
    } @catch (NSException *exception) {
        NSLog(@"File panel: %@", exception);
        return nil;
    }
}

static int answerFile = -1;

static BOOL writeAnswer(const void *bytes, size_t length)
{
    return write(answerFile, bytes, length) == (ssize_t)length;
}

int main(int count, char **arguments)
{
    /* The program made the file; when it is gone, so is the program. */
    answerFile = count == 3 ? open(arguments[2], O_WRONLY | O_CLOEXEC) : -1;
    if (answerFile < 0) {
        return 2;
    }
    /* The program waits for this only a short time, for the rest as long as
       it takes. */
    static const char started[] = "Started\0";
    if (!writeAnswer(started, sizeof(started))) {
        return 2;
    }
    /* Wine does not tell the program when this process ends, so a crash
       would leave it waiting for an answer that never comes. */
    pid_t child = fork();
    if (child != 0) {
        int status = 0;
        static const char lost[] = "Result\0Unavailable\0End\0";
        pid_t ended = child < 0 ? -1 : 0;
        while (ended == 0) {
            ended = waitpid(child, &status, WNOHANG);
            /* The program's files go away with it, however it ended, and the
               server closes the panel of a process that is gone. */
            if (ended == 0 && access(arguments[2], F_OK) != 0) {
                kill(child, SIGKILL);
                return 0;
            }
            if (ended == 0) {
                usleep(100000);
            }
        }
        if (ended != child || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
            return writeAnswer(lost, sizeof(lost)) ? 1 : 2;
        }
        return 0;
    }
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSData *question = [NSData dataWithContentsOfFile:
        [[NSFileManager defaultManager] stringWithFileSystemRepresentation:arguments[1] length:strlen(arguments[1])]];
    BTPanelExchange *exchange = [[[BTPanelExchange alloc] initWithData:question] autorelease];
    if (exchange == nil) {
        return 1;
    }
    NSString *identifier = [NSString stringWithFormat:@"%d-1", (int)getpid()];
    NSData *data = [exchange dataForAnswer:
        answerTo([exchange requestWithIdentifier:identifier processIdentifier:getpid()])];
    BOOL written = writeAnswer([data bytes], [data length]);
    [pool release];
    return written ? 0 : 1;
}
