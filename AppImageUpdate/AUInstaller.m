/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUInstaller.h"
#import "AUError.h"
#import "BWToolPath.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <unistd.h>

/* The password dialog of Gershwin, for a session that names none. */
static NSString *const AUAskPass = @"/System/Library/Tools/SudoAskPass";

/* How often a wait looks whether the user pressed Stop, in milliseconds. */
static const int AUCancelInterval = 200;

@implementation AUInstaller
{
    AUHelper *_helper;
    NSString *_path;
    NSString *_previousName;
    long long _length;
    unsigned _mode;
    NSTask *_task;
    NSFileHandle *_input;
    NSFileHandle *_file;
    NSFileHandle *_output;
    NSMutableData *_pending;
    NSString *_lastMessage;
    void (^_log)(NSString *);
}

@synthesize log = _log;
@synthesize file = _file;

+ (BOOL)canReplaceFileAtPath:(NSString *)path
{
    NSString *directory = [path stringByDeletingLastPathComponent];
    if (access([directory fileSystemRepresentation], W_OK) != 0) {
        return NO;
    }
    /* In a folder like /tmp only the owner of a file can replace it. */
    struct stat folder;
    struct stat file;
    uid_t user = geteuid();
    if (user == 0 || stat([directory fileSystemRepresentation], &folder) != 0
        || (folder.st_mode & S_ISVTX) == 0 || folder.st_uid == user) {
        return YES;
    }
    return lstat([path fileSystemRepresentation], &file) != 0 || file.st_uid == user;
}

- (instancetype)initWithHelper:(AUHelper *)helper
                          path:(NSString *)path
                  previousName:(NSString *)previousName
                        length:(long long)length
                          mode:(unsigned)mode
{
    self = [super init];
    if (self) {
        _helper = helper;
        _path = [path copy];
        _previousName = [previousName copy];
        _length = length;
        _mode = mode;
        _pending = [NSMutableData data];
        _lastMessage = @"";
    }
    return self;
}

- (void)dealloc
{
    [self close];
}

- (BOOL)failWithTitle:(NSString *)title explanation:(NSString *)explanation error:(NSError **)error
{
    [self close];
    if (error != NULL) {
        *error = [_helper isCanceled]
            ? AUMakeError(AUErrorCanceled, NSLocalizedString(@"The update was stopped.", @""), @"")
            : AUMakeError(AUErrorNotWritable, title, explanation);
    }
    return NO;
}

/* Reads until the program says the word; NO when it ends without, or when it
   can be stopped and the user pressed Stop. All else it and sudo say goes to
   the log. */
- (BOOL)waitForWord:(NSString *)word canStop:(BOOL)canStop
{
    int descriptor = [_output fileDescriptor];
    for (;;) {
        const char *bytes = [_pending bytes];
        const char *end = [_pending length] > 0 ? memchr(bytes, '\n', [_pending length]) : NULL;
        if (end != NULL) {
            NSUInteger length = (NSUInteger)(end - bytes);
            NSString *line = [[NSString alloc] initWithBytes:bytes
                                                      length:length
                                                    encoding:NSUTF8StringEncoding];
            [_pending replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
            if ([line isEqualToString:word]) {
                return YES;
            }
            if ([line length] > 0) {
                _lastMessage = line;
                if (_log != nil) {
                    _log(line);
                }
            }
            continue;
        }
        if (canStop && [_helper isCanceled]) {
            return NO;
        }
        struct pollfd wait = { descriptor, POLLIN, 0 };
        int ready = poll(&wait, 1, AUCancelInterval);
        if (ready == 0 || (ready < 0 && errno == EINTR)) {
            continue;
        }
        char buffer[1024];
        ssize_t got = ready > 0 ? read(descriptor, buffer, sizeof(buffer)) : -1;
        if (got <= 0) {
            return NO;
        }
        [_pending appendBytes:buffer length:(NSUInteger)got];
    }
}

/* The open file the program sends; nil when there is none. */
- (NSFileHandle *)receiveFile
{
    char byte = 0;
    struct iovec data = { &byte, 1 };
    union {
        struct cmsghdr header;
        char space[CMSG_SPACE(sizeof(int))];
    } control;
    struct msghdr message;
    memset(&message, 0, sizeof(message));
    message.msg_iov = &data;
    message.msg_iovlen = 1;
    message.msg_control = control.space;
    message.msg_controllen = sizeof(control.space);
    ssize_t got;
    do {
        got = recvmsg([_input fileDescriptor], &message, 0);
    } while (got < 0 && errno == EINTR);
    struct cmsghdr *header = got == 1 ? CMSG_FIRSTHDR(&message) : NULL;
    if (header == NULL || header->cmsg_level != SOL_SOCKET || header->cmsg_type != SCM_RIGHTS
        || header->cmsg_len != CMSG_LEN(sizeof(int))) {
        return nil;
    }
    int file = -1;
    memcpy(&file, CMSG_DATA(header), sizeof(int));
    /* Only the program that fills it gets it, by name. */
    fcntl(file, F_SETFD, FD_CLOEXEC);
    return [[NSFileHandle alloc] initWithFileDescriptor:file closeOnDealloc:YES];
}

- (BOOL)requestPermission:(NSError **)error
{
    NSString *title = [NSString stringWithFormat:
        NSLocalizedString(@"You cannot change the folder “%@”.", @""),
        [[_path stringByDeletingLastPathComponent] lastPathComponent]];
    NSString *explanation = NSLocalizedString(
        @"This needs the password of a user who may administer this computer. Try again, or move "
        @"the file to a folder of your own.", @"");
    NSString *sudo = BWToolPath(@"sudo");
    if (sudo == nil) {
        return [self failWithTitle:title explanation:explanation error:error];
    }

    /* The program can end before all is written to it. */
    signal(SIGPIPE, SIG_IGN);

    NSMutableDictionary *environment =
        [[[NSProcessInfo processInfo] environment] mutableCopy];
    if ([environment objectForKey:@"SUDO_ASKPASS"] == nil) {
        [environment setObject:AUAskPass forKey:@"SUDO_ASKPASS"];
    }
    /* A socket, as an open file cannot be sent over a pipe. */
    int ends[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, ends) != 0) {
        return [self failWithTitle:title
                       explanation:[NSString stringWithUTF8String:strerror(errno)]
                             error:error];
    }
    /* A program another update starts must not keep this one's input open. */
    fcntl(ends[0], F_SETFD, FD_CLOEXEC);
    fcntl(ends[1], F_SETFD, FD_CLOEXEC);
    _input = [[NSFileHandle alloc] initWithFileDescriptor:ends[0] closeOnDealloc:YES];
    NSFileHandle *input = [[NSFileHandle alloc] initWithFileDescriptor:ends[1] closeOnDealloc:YES];
    NSPipe *output = [NSPipe pipe];
    _output = [output fileHandleForReading];

    _task = [[NSTask alloc] init];
    [_task setLaunchPath:sudo];
    [_task setArguments:@[ @"-A", [_helper path], @"install",
                           [_path stringByDeletingLastPathComponent], [_path lastPathComponent],
                           _previousName != nil ? _previousName : @"",
                           [NSString stringWithFormat:@"%lld", _length],
                           [NSString stringWithFormat:@"%o", _mode] ]];
    [_task setEnvironment:environment];
    [_task setStandardInput:input];
    [_task setStandardOutput:output];
    [_task setStandardError:output];
    [_task launch];
    [input closeFile];

    if ([self waitForWord:@"ready" canStop:YES]) {
        _file = [self receiveFile];
    }
    if (_file == nil) {
        return [self failWithTitle:title explanation:explanation error:error];
    }
    return YES;
}

- (BOOL)fillWithFile:(NSString *)file
{
    int from = open([file fileSystemRepresentation], O_RDONLY);
    if (from < 0) {
        return NO;
    }
    int to = [_file fileDescriptor];
    NSMutableData *buffer = [NSMutableData dataWithLength:1 << 16];
    BOOL filled = YES;
    ssize_t got = 0;
    while (filled && (got = read(from, [buffer mutableBytes], [buffer length])) > 0) {
        for (ssize_t done = 0; filled && done < got;) {
            ssize_t n = write(to, (const char *)[buffer bytes] + done, (size_t)(got - done));
            if (n >= 0) {
                done += n;
            } else if (errno != EINTR) {
                filled = NO;
            }
        }
        filled = filled && ![_helper isCanceled];
    }
    close(from);
    return filled && got == 0;
}

- (BOOL)installFile:(NSString *)file error:(NSError **)error
{
    if (![self fillWithFile:file]) {
        _lastMessage = [NSString stringWithUTF8String:strerror(errno)];
        return [self failToInstall:error];
    }
    return [self install:error];
}

- (BOOL)tell:(const char *)order
{
    return _input != nil && write([_input fileDescriptor], order, 1) == 1;
}

- (void)flush
{
    [self tell:"f"];
}

- (BOOL)install:(NSError **)error
{
    [_file closeFile];
    _file = nil;
    /* The program says why it ended, so that is read either way. From here on
       it is too late to stop. */
    [self tell:"i"];
    if ([self waitForWord:@"installed" canStop:NO]) {
        return YES;
    }
    return [self failToInstall:error];
}

- (BOOL)failToInstall:(NSError **)error
{
    return [self failWithTitle:NSLocalizedString(@"The update could not be completed.", @"")
                   explanation:[NSString stringWithFormat:NSLocalizedString(
                       @"Your current version was not changed. Try again later.\n\n%@", @""),
                                                          _lastMessage]
                         error:error];
}

- (BOOL)revert
{
    BOOL reverted = [self tell:"r"] && [self waitForWord:@"reverted" canStop:NO];
    [self close];
    return reverted;
}

- (void)close
{
    [_file closeFile];
    _file = nil;
    [_input closeFile];
    _input = nil;
    [_output closeFile];
    _output = nil;
    _task = nil;
}

@end
