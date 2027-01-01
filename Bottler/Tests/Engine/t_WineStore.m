/* t_WineStore.m - downloading, checking and unpacking the shared Wine from a
   web server on the loopback address, and noticing files that changed.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTFolderLock.h"
#import "BTLog.h"
#import "BTWineStore.h"
#import "TestHTTPServer.h"

static void run(NSString *folder, NSArray *arguments)
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/usr/bin/env"];
    [task setCurrentDirectoryPath:folder];
    [task setArguments:arguments];
    [task launch];
    [task waitUntilExit];
}

static NSDictionary *partFor(NSString *archive, NSString *address, NSString *folder)
{
    return @{ @"URL": address, @"SHA256": [BTDownload sha256OfFile:archive], @"Folder": folder,
              @"Size": @([[NSData dataWithContentsOfFile:archive] length]) };
}

/* Takes its time with single parts, to see what goes on meanwhile. */
@interface SlowStore : BTWineStore
{
@public
    NSMutableArray *added;
    NSMutableSet *requested;
    NSString *slow;
    NSString *awaited;
    NSString *failing;
    BOOL overlapped;
    volatile BOOL slowStarted;
}
@end

@implementation SlowStore

- (BOOL)addPart:(NSDictionary *)part archive:(NSString *)archive toFolder:(NSString *)folder
     workFolder:(NSString *)work error:(NSError **)error
{
    NSString *name = [[part objectForKey:@"URL"] lastPathComponent];
    [added addObject:name];
    [BTLog note:[@"adding " stringByAppendingString:name]];
    if ([name isEqual:slow]) {
        slowStarted = YES;
        for (int i = 0; i < 100 && !overlapped; i++) {
            [NSThread sleepForTimeInterval:0.05];
            @synchronized (requested) {
                overlapped = awaited != nil && [requested containsObject:awaited];
            }
            if (awaited == nil && i >= 20) {
                break;
            }
        }
    }
    if ([name isEqual:failing]) {
        *error = [NSError errorWithDomain:@"mine" code:1 userInfo:nil];
        return NO;
    }
    return [super addPart:part archive:archive toFolder:folder workFolder:work error:error];
}

@end

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = newTestFolder();
    NSString *directory = [root stringByAppendingPathComponent:@"Bottler"];
    NSError *error = nil;

    PASS_EQUAL([BTDownload sha256OfFile:putFile(root, @"abc", @"abc")],
               @"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "the checksum of a file");
    PASS_EQUAL([BTDownload sha256OfData:[NSData dataWithBytes:"abc" length:3]],
               [BTDownload sha256OfFile:putFile(root, @"abc", @"abc")], "the same of data");
    PASS([BTDownload sha256OfFile:@"/nonexistent"] == nil, "no checksum without a file");

    putWine([root stringByAppendingPathComponent:@"wine-1.0-amd64"]);
    putFile(root, @"extra/part.txt", @"extra");
    run(root, @[@"tar", @"-cJf", @"wine.tar.xz", @"wine-1.0-amd64"]);
    run([root stringByAppendingPathComponent:@"extra"], @[@"tar", @"-cJf", @"../extra.tar.xz", @"."]);
    putFile(root, @"second/other.txt", @"second");
    run([root stringByAppendingPathComponent:@"second"], @[@"tar", @"-cJf", @"../second.tar.xz", @"."]);
    NSMutableSet *requested = [NSMutableSet set];
    TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler:
        ^NSData *(NSString *path, NSDictionary *headers) {
            (void)headers;
            @synchronized (requested) {
                [requested addObject:[path lastPathComponent]];
            }
            NSData *body = [NSData dataWithContentsOfFile:[root stringByAppendingString:path]];
            NSString *head = [NSString stringWithFormat:@"HTTP/1.1 %@\r\nContent-Length: %lu\r\nLast-Modified: Mon, 08 Dec 2025 14:08:03 GMT\r\nConnection: close\r\n\r\n",
                              body == nil ? @"404 Not Found" : @"200 OK", (unsigned long)[body length]];
            NSMutableData *answer = [[[head dataUsingEncoding:NSUTF8StringEncoding] mutableCopy] autorelease];
            [answer appendData:body ?: [NSData data]];
            return answer;
        }];
    NSString *base = [server base];
    NSString *wineArchive = [root stringByAppendingPathComponent:@"wine.tar.xz"];
    NSArray *parts = @[partFor(wineArchive, [base stringByAppendingString:@"/wine.tar.xz"], @""),
                       partFor([root stringByAppendingPathComponent:@"extra.tar.xz"],
                               [base stringByAppendingString:@"/extra.tar.xz"], @"share/wine/extra"),
                       partFor([root stringByAppendingPathComponent:@"second.tar.xz"],
                               [base stringByAppendingString:@"/second.tar.xz"], @"share/wine/extra"),
                       partFor([root stringByAppendingPathComponent:@"abc"],
                               [base stringByAppendingString:@"/abc"], @"share/bottler/tool")];

    BTWineStore *store = [[[BTWineStore alloc] initWithDirectory:directory version:@"1.0"] autorelease];
    PASS(![store isInstalled] && [store changedFiles] == nil, "nothing is installed at first");

    NSMutableDictionary *wrong = [NSMutableDictionary dictionaryWithDictionary:[parts objectAtIndex:1]];
    [wrong setObject:[[parts objectAtIndex:0] objectForKey:@"SHA256"] forKey:@"SHA256"];
    PASS(![store installParts:(@[[parts objectAtIndex:0], wrong]) progress:nil error:&error]
         && [error code] == BTDownloadErrorChecksum, "a file with the wrong checksum is refused");
    PASS(![store isInstalled] && [[[fm contentsOfDirectoryAtPath:directory error:NULL]
            sortedArrayUsingSelector:@selector(compare:)] isEqual:(@[@".lock"])],
         "and leaves nothing behind");

    NSMutableDictionary *missing = [NSMutableDictionary dictionaryWithDictionary:[parts objectAtIndex:0]];
    [missing setObject:[base stringByAppendingString:@"/none"] forKey:@"URL"];
    PASS(![store installParts:@[missing] progress:nil error:&error]
         && [error code] == BTDownloadErrorFailed, "a file the server does not have is an error");
    [missing setObject:[@"file://" stringByAppendingString:wineArchive] forKey:@"URL"];
    PASS(![store installParts:@[missing] progress:nil error:&error]
         && [error code] == BTDownloadErrorFailed, "a file of this computer is no download");
    PASS(![store installParts:parts progress:^BOOL(long long done, long long total) {
            (void)done;
            (void)total;
            return NO;
        } error:&error] && [error code] == BTDownloadErrorCanceled, "a download can be stopped");

    __block long long asked = 0;
    PASS([BTDownload downloadURLString:[base stringByAppendingString:@"/wine.tar.xz"]
                                toPath:[root stringByAppendingPathComponent:@"alone"]
                                sha256:[[parts objectAtIndex:0] objectForKey:@"SHA256"]
                                  size:0
                              progress:^BOOL(long long done, long long total) {
            (void)done;
            asked = total;
            return YES;
        } error:&error]
         && asked == (long long)[[fm attributesOfItemAtPath:wineArchive error:NULL] fileSize],
         "the server is asked for a size nobody told");

    /* A file with another checksum: the caller decides, and only when it wants to. */
    NSString *address = [base stringByAppendingString:@"/abc"];
    NSString *file = [root stringByAppendingPathComponent:@"downloaded"];
    __block int questions = 0;
    __block NSError *reason = nil;
    __block BOOL keeps = NO;
    BTDownloadUnexpectedFile decide = ^BOOL (NSString *path, NSError **problem) {
        questions += [readFile(path) isEqual:@"abc"];
        *problem = reason;
        return keeps;
    };
    NSError **problem = &error;
    BOOL (^download)(NSString *) = ^BOOL (NSString *sha256) {
        return [BTDownload downloadURLString:address toPath:file sha256:sha256 size:0 progress:nil
                              unexpectedFile:decide error:problem];
    };
    NSString *other = [@"" stringByPaddingToLength:64 withString:@"0" startingAtIndex:0];
    PASS(!download(other) && questions == 1 && [error code] == BTDownloadErrorChecksum
         && ![fm fileExistsAtPath:file], "refused without a reason: the usual error, and the file is gone");
    PASS([[error localizedDescription] rangeOfString:@"not the one the list describes"].length > 0,
         "the error says it without speaking of checksums");
    reason = [NSError errorWithDomain:@"mine" code:7 userInfo:nil];
    PASS(!download(other) && [[error domain] isEqual:@"mine"] && ![fm fileExistsAtPath:file],
         "refused with a reason: that is the error, and the file is gone");
    keeps = YES;
    PASS(download(other) && questions == 3 && [readFile(file) isEqual:@"abc"], "kept when the caller says so");
    PASS(download([BTDownload sha256OfFile:[root stringByAppendingPathComponent:@"abc"]]) && questions == 3,
         "the expected file raises no question");
    NSDate *date = nil;
    PASS([BTDownload sizeOfURLString:address changeDate:&date] == 3
         && [date timeIntervalSince1970] == 1765202883, "size and date of the file on the server");

    PASS([store installParts:parts progress:nil error:&error], "Wine is installed");
    PASS([store isInstalled] && [[store changedFiles] count] == 0, "and unchanged");
    PASS_EQUAL(readFile([[store wineDirectory] stringByAppendingPathComponent:@"bin/wine"]), @"program",
               "the folder of the archive is left out");
    PASS_EQUAL(readFile([[store wineDirectory] stringByAppendingPathComponent:@"share/wine/extra/part.txt"]),
               @"extra", "a further part goes to its place");
    PASS_EQUAL(readFile([[store wineDirectory] stringByAppendingPathComponent:@"share/wine/extra/other.txt"]),
               @"second", "and shares it with another one");
    PASS_EQUAL(readFile([[store wineDirectory] stringByAppendingPathComponent:@"share/bottler/tool"]),
               @"abc", "a part that is no archive is stored as it is");
    PASS([[[fm contentsOfDirectoryAtPath:directory error:NULL]
            sortedArrayUsingSelector:@selector(compare:)] isEqual:(@[@".lock", @"Wine"])],
         "the downloads are deleted");

    putFile([store wineDirectory], @"lib/wine/x86_64-windows/ntdll.dll", @"changed for 64 b");
    [fm removeItemAtPath:[[store wineDirectory] stringByAppendingPathComponent:@"bin/wine"] error:NULL];
    NSArray *changed = [[store changedFiles] sortedArrayUsingSelector:@selector(compare:)];
    PASS_EQUAL(changed, (@[@"bin/wine", @"lib/wine/x86_64-windows/ntdll.dll"]),
               "changed and missing files are noticed");
    PASS([store installParts:parts progress:nil error:&error] && [[store changedFiles] count] == 0,
         "installing again repairs them");

    NSString *second = [root stringByAppendingPathComponent:@"Slow"];
    SlowStore *(^slowStore)(void) = ^SlowStore * {
        [fm removeItemAtPath:second error:NULL];
        @synchronized (requested) {
            [requested removeAllObjects];
        }
        SlowStore *made = [[[SlowStore alloc] initWithDirectory:second version:@"1.0"] autorelease];
        made->added = [NSMutableArray array];
        made->requested = requested;
        made->slow = @"wine.tar.xz";
        return made;
    };
    NSArray *(^left)(void) = ^NSArray * {
        return [[fm contentsOfDirectoryAtPath:second error:NULL] sortedArrayUsingSelector:@selector(compare:)];
    };

    SlowStore *slow = slowStore();
    slow->awaited = @"second.tar.xz";
    BTLog *log = [BTLog beginInFolder:[root stringByAppendingPathComponent:@"logs"] name:@"slow" error:&error];
    __block long long last = 0;
    __block BOOL backwards = NO;
    PASS([slow installParts:parts progress:^BOOL(long long done, long long total) {
            (void)total;
            backwards = backwards || done < last;
            last = done;
            return YES;
        } error:&error], "installed while one part is slow to unpack");
    [log end];
    PASS(slow->overlapped, "later parts are downloaded meanwhile");
    PASS_EQUAL(slow->added, (@[@"wine.tar.xz", @"extra.tar.xz", @"second.tar.xz", @"abc"]),
               "parts are unpacked in the order of the list");
    PASS(!backwards && last > 0, "progress never goes back");
    NSString *logged = readFile([log path]);
    PASS([logged rangeOfString:@"adding second.tar.xz"].length > 0
         && [logged rangeOfString:@"tar ended with status 0"].length > 0, "unpacking is in the log");

    slow = slowStore();
    slow->failing = @"extra.tar.xz";
    PASS(![slow installParts:parts progress:nil error:&error] && [[error domain] isEqual:@"mine"],
         "a failure while unpacking is reported");
    PASS_EQUAL(slow->added, (@[@"wine.tar.xz", @"extra.tar.xz"]), "and nothing more is unpacked");
    PASS_EQUAL(left(), (@[@".lock"]), "nor left behind");

    slow = slowStore();
    [missing setObject:[base stringByAppendingString:@"/none"] forKey:@"URL"];
    PASS(![slow installParts:(@[[parts objectAtIndex:0], missing, [parts objectAtIndex:1]]) progress:nil error:&error]
         && [error code] == BTDownloadErrorFailed, "a failed download is reported while unpacking goes on");
    PASS([slow->added count] <= 1, "and nothing after it is unpacked");
    PASS_EQUAL(left(), (@[@".lock"]), "nor left behind");

    slow = slowStore();
    slow->slow = @"abc";
    PASS(![slow installParts:parts progress:^BOOL(long long done, long long total) {
            (void)done;
            (void)total;
            return !slow->slowStarted;
        } error:&error] && [error code] == BTDownloadErrorCanceled, "unpacking can be stopped after the downloads");
    PASS_EQUAL(left(), (@[@".lock"]), "and leaves nothing behind");

    [server release];
    [fm removeItemAtPath:root error:NULL];
    BOOL (^never)(void) = ^BOOL {
        return NO;
    };
    NSString *shared = newTestFolder();
    BTFolderLock *lock = [BTFolderLock lockForFolder:shared keepWaiting:nil error:&error];
    PASS(lock != nil && [BTFolderLock lockForFolder:shared keepWaiting:never error:&error] == nil,
         "only one at a time changes what all share");
    [lock unlock];
    PASS([BTFolderLock lockForFolder:shared keepWaiting:never error:&error] != nil, "then the next one");
    [fm removeItemAtPath:shared error:NULL];
    [pool release];
    return 0;
}
