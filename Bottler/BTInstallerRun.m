/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTInstallerRun.h"
#import "BTLog.h"
#import "BTHangWatch.h"
#import "BTProcessList.h"
#import "BTShortcut.h"

/* An installer that starts the next one needs a moment to do so. */
static const NSTimeInterval quietTime = 2.0;
static const NSTimeInterval pollTime = 0.2;

@implementation BTInstallerRun

@synthesize exitStatus = _exitStatus;
@synthesize longestQuiet = _longestQuiet;
@synthesize isStuck = _isStuck;
@synthesize question = _question;

- (id)initWithPrefix:(BTPrefix *)prefix
{
    self = [super init];
    if (self != nil) {
        _prefix = [prefix retain];
    }
    return self;
}

- (void)dealloc
{
    [_prefix release];
    [_question release];
    [super dealloc];
}

- (void)finish
{
    @synchronized (self) {
        _endRequested = YES;
    }
}

- (BOOL)isEndRequested
{
    @synchronized (self) {
        return _endRequested;
    }
}

/* The path of the program, which may have spaces and no quotation marks. */
static NSString *programPath(NSString *commandLine)
{
    /* The part of Wine that is on its way to become the program. */
    NSRange loader = [commandLine rangeOfString:@"-unix/wine "];
    if (loader.length > 0) {
        commandLine = [commandLine substringFromIndex:NSMaxRange(loader)];
    }
    NSString *lower = [commandLine lowercaseString];
    NSUInteger end = [commandLine length];
    for (NSString *extension in @[@".exe", @".tmp", @".msi"]) {
        NSRange found = [lower rangeOfString:extension];
        if (found.length > 0
            && (NSMaxRange(found) == [lower length]
                || [@" \"" rangeOfString:[lower substringWithRange:NSMakeRange(NSMaxRange(found), 1)]].length > 0)) {
            end = MIN(end, NSMaxRange(found));
        }
    }
    return [[lower substringToIndex:end] stringByReplacingOccurrencesOfString:@"\"" withString:@""];
}

+ (BOOL)isInstallerCommandLine:(NSString *)commandLine
{
    NSSet *ofWine = [NSSet setWithObjects:@"wineserver", @"services.exe", @"winedevice.exe", @"plugplay.exe",
        @"svchost.exe", @"rpcss.exe", @"conhost.exe", @"tabtip.exe", @"wineboot.exe", @"explorer.exe",
        @"notepad.exe", @"wordpad.exe", @"hh.exe", @"iexplore.exe", @"winebrowser.exe", nil];
    NSString *path = programPath(commandLine);
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@"\\/"];
    NSString *name = [[path componentsSeparatedByCharactersInSet:separators] lastObject];
    BOOL isInWindows = [path hasPrefix:@"c:\\windows\\"];
    BOOL hasFolder = [path rangeOfCharacterFromSet:separators].length > 0;
    if (isInWindows || !hasFolder || [name hasPrefix:@"wineserver"]) {
        name = [[name componentsSeparatedByString:@" "] objectAtIndex:0];
        return ![ofWine containsObject:name];
    }
    if ([path hasPrefix:@"c:\\"]) {
        /* Anything else on this drive is what was just installed. */
        for (NSString *folder in @[@"\\temp\\", @"\\squirreltemp\\", @"\\package cache\\"]) {
            if ([path rangeOfString:folder].length > 0) {
                return YES;
            }
        }
        return NO;
    }
    return YES;
}

+ (NSArray *)argumentsForInstaller:(NSString *)path options:(NSString *)options prefix:(BTPrefix *)prefix
{
    NSMutableArray *arguments = [NSMutableArray array];
    if ([[[path pathExtension] lowercaseString] isEqual:@"msi"]) {
        [arguments addObjectsFromArray:@[@"msiexec", @"/i"]];
    }
    [arguments addObject:[prefix windowsPathForPath:path]];
    [arguments addObjectsFromArray:[BTShortcut argumentsInText:options]];
    return arguments;
}

- (BOOL)succeededWithCodes:(NSArray *)codes
{
    if (_isStuck) {
        return NO;
    }
    /* Success with a restart of Windows pending: 3010 and 1641. */
    if (_exitStatus == 0 || _exitStatus == (3010 & 0xff) || _exitStatus == (1641 & 0xff)) {
        return YES;
    }
    for (NSNumber *code in codes) {
        if (([code intValue] & 0xff) == _exitStatus) {
            return YES;
        }
    }
    return NO;
}

/* Many installers ask PowerShell whether the program is running.  The one of
   Wine does nothing and reports success, which they take for a yes, so they
   end or wait forever.  Without any they find out in another way.

   Wine's window about a crash would hold up an installer whose helper fails,
   often for something of no use here; without it the installer goes on, or
   says itself what is wrong. */
- (NSDictionary *)environment
{
    NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:
        [_prefix environmentWithBase:[[NSProcessInfo processInfo] environment]]];
    NSString *key = @"WINEDLLOVERRIDES";
    [environment setObject:[[environment objectForKey:key] stringByAppendingString:@";powershell.exe,winedbg.exe=d"] forKey:key];
    return environment;
}

- (BOOL)isInstalling
{
    for (NSString *line in [BTProcessList commandLinesInPrefix:[_prefix directory]]) {
        if ([BTInstallerRun isInstallerCommandLine:line]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)runWithArguments:(NSArray *)arguments folder:(NSString *)folder error:(NSError **)error
{
    if (![_prefix useScreenScaleWithError:error]) {
        return NO;
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:[_prefix winePath]];
    [task setArguments:arguments];
    [task setCurrentDirectoryPath:folder];
    [task setEnvironment:[self environment]];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [BTLog launch:task collectingOutput:YES];
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:BTPrefixErrorDomain
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: [exception reason]}];
        }
        return NO;
    }
    NSDate *quiet = nil;
    BTHangWatch *watch = [[[BTHangWatch alloc] initWithPrefixDirectory:[_prefix directory]] autorelease];
    while (![self isEndRequested]) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        if ([task isRunning] || [self isInstalling]) {
            [quiet release];
            quiet = nil;
        } else if (quiet == nil) {
            quiet = [[NSDate alloc] init];
        }
        _isStuck = quiet == nil && _longestQuiet > 0 && [watch quietTime] >= _longestQuiet;
        if (_question != nil && [watch isAsking]) {
            _question();
            [self setQuestion:nil];
        }
        BOOL finished = _isStuck || (quiet != nil && -[quiet timeIntervalSinceNow] >= quietTime);
        if (!finished) {
            [NSThread sleepForTimeInterval:pollTime];
        }
        [pool release];
        if (finished) {
            break;
        }
    }
    [quiet release];
    [_prefix stop];
    [task waitUntilExit];
    _exitStatus = [task terminationStatus];
    [BTLog ended:task];
    return YES;
}

@end
