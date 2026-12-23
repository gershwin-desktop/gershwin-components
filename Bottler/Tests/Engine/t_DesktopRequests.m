/* t_DesktopRequests.m - what the launcher starts and answers when Workspace
   and other applications talk to it under the application's name.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "BTDesktopRequests.h"

/* Writes down what the launcher would have done. */
@interface Program : NSObject <BTDesktopRequestHandler>
{
  @public
    NSMutableArray *done;
    BOOL ending;
}
@end

@implementation Program

- (id)init
{
    self = [super init];
    if (self != nil) {
        done = [NSMutableArray new];
    }
    return self;
}

- (void)dealloc
{
    [done release];
    [super dealloc];
}

- (BOOL)openArguments:(NSArray *)arguments
{
    if (ending) {
        return NO;
    }
    [done addObject:[arguments componentsJoinedByString:@"|"]];
    return YES;
}

- (void)bringForward
{
    [done addObject:@"forward"];
}

- (void)askToQuit
{
    [done addObject:@"quit"];
}

@end

static void turnRunLoop(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
}

/* What was done since the last call. */
static NSString *doneBy(Program *program)
{
    turnRunLoop(0.05);
    NSString *result = [program->done componentsJoinedByString:@","];
    [program->done removeAllObjects];
    return result;
}

/* A second copy of the application, which must leave the name to the first.
   In a process of its own, because connections of one process share a port. */
static int startAgain(NSString *path)
{
    BTDesktopRequests *second = [[[BTDesktopRequests alloc] initWithApplicationPath:path] autorelease];
    BOOL started = [second start];
    [second stop];
    return started ? 4 : 0;
}

/* The other side, in a process of its own as Workspace is. */
static int askAsWorkspace(NSString *path)
{
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    id application = [NSConnection rootProxyForConnectionWithRegisteredName:name host:@""];
    if (application == nil) {
        return 2;
    }
    BOOL opened = [application application:nil openFile:@"/tmp/two words.pdf"];
    BOOL quietly = [application application:nil openFileWithoutUI:@"/tmp/\u00e4.pdf"];
    [application activateIgnoringOtherApps:YES];
    [application terminate:nil];
    return opened && quietly ? 0 : 3;
}

/* Runs this tool once more and answers its requests meanwhile. */
static int statusOfOther(NSString *role, NSString *path)
{
    NSTask *task = [NSTask launchedTaskWithLaunchPath:[[NSBundle mainBundle] executablePath]
                                            arguments:@[role, path]];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while ([task isRunning] && [limit timeIntervalSinceNow] > 0) {
        turnRunLoop(0.05);
    }
    if ([task isRunning]) {
        [task terminate];
    }
    [task waitUntilExit];
    return [task terminationStatus];
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc == 3) {
        NSString *path = [NSString stringWithUTF8String:argv[2]];
        int status = strcmp(argv[1], "ask") == 0 ? askAsWorkspace(path) : startAgain(path);
        [pool release];
        return status;
    }

    Program *program = [[Program new] autorelease];
    /* A name nothing on this computer has. */
    NSString *name = [NSString stringWithFormat:@"Bottler Test %d", [[NSProcessInfo processInfo] processIdentifier]];
    NSString *path = [NSString stringWithFormat:@"/nowhere/%@.app", name];
    BTDesktopRequests *requests = [[[BTDesktopRequests alloc] initWithApplicationPath:path] autorelease];
    [requests setHandler:program];

    START_SET("what each request does")
    PASS([requests application:nil openFile:@"/a b.txt"], "a document is taken");
    PASS_EQUAL(doneBy(program), @"-GSFilePath|/a b.txt,forward", "it is opened, then the windows come to the front");
    PASS([requests application:nil openFileWithoutUI:@"/a.txt"], "a document to open quietly is taken");
    PASS_EQUAL(doneBy(program), @"-GSFilePath|/a.txt", "and leaves the other windows in front");
    [requests application:nil openFiles:@[@"/a.txt", @"/b.txt"]];
    PASS_EQUAL(doneBy(program), @"-GSFilePath|/a.txt|-GSFilePath|/b.txt,forward", "several documents are one start");
    [requests application:nil openFiles:@[]];
    PASS_EQUAL(doneBy(program), @"", "no documents start nothing");
    PASS([requests application:nil openURL:[NSURL URLWithString:@"https://example.org/x"]], "a URL is taken");
    PASS_EQUAL(doneBy(program), @"-GSOpenURL|https://example.org/x,forward", "and passed on as one");
    PASS(![requests application:nil printFile:@"/a.txt"], "printing is refused");
    [requests activateIgnoringOtherApps:YES];
    [requests activateIgnoringOtherApps:YES];
    [requests arrangeInFront:nil];
    PASS_EQUAL(doneBy(program), @"forward", "one activation raises the windows once");
    [requests terminate:nil];
    PASS_EQUAL(doneBy(program), @"quit", "quitting asks the program");
    program->ending = YES;
    PASS(![requests application:nil openFile:@"/a.txt"], "a document is refused while the program ends");
    PASS_EQUAL(doneBy(program), @"", "and nothing comes to the front");
    program->ending = NO;
    END_SET("what each request does")

    START_SET("asked by another process")
    PASS([requests start], "the application's name is registered");
    PASS(statusOfOther(@"again", path) == 0, "a second copy does not get it");
    PASS(statusOfOther(@"ask", path) == 0, "both documents are answered with YES");
    PASS([program->done indexOfObject:@"-GSFilePath|/tmp/two words.pdf"] == 0
         && [program->done containsObject:@"-GSFilePath|/tmp/\u00e4.pdf"]
         && [program->done containsObject:@"forward"] && [program->done containsObject:@"quit"],
         "every request arrived");
    [requests stop];
    PASS(statusOfOther(@"again", path) == 4, "the name is free again after the application has ended");
    END_SET("asked by another process")

    [pool release];
    return 0;
}
