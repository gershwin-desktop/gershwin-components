/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// DRINextBSDLinuxSetup.m
// Install Devuan Runtime - NextBSD Linux root setup
//

#import "DRINextBSDLinuxSetup.h"
#import <unistd.h>

#define DRI_NEXTBSD_VERSION     @"/bin/nextbsd-version"
#define DRI_NEXTBSD_BOOTSTRAP   @"/usr/sbin/nextbsd-linux-bootstrap"
#define DRI_SYSCTL              @"/sbin/sysctl"
#define DRI_CHROOT              @"/usr/sbin/chroot"

// The setup from the NextBSD wiki page "Running Linux Applications":
// ALSA's oss plugin pointed at /dev/dsp, which on NextBSD is audiod's
// virtual_oss mixer, so Linux programs play through the current output.
static NSString * const DRIAsoundConf =
  @"pcm.!default {\n"
  @"    type oss\n"
  @"    device /dev/dsp\n"
  @"}\n"
  @"ctl.!default {\n"
  @"    type oss\n"
  @"    device /dev/mixer\n"
  @"}\n";

static NSString * const DRIStepTitle = @"title";
static NSString * const DRIStepPath = @"path";
static NSString * const DRIStepArgs = @"args";
static NSString * const DRIStepWriteAsoundConf = @"asound";

BOOL DRIIsNextBSD(void)
{
  return access([DRI_NEXTBSD_VERSION fileSystemRepresentation], F_OK) == 0;
}

@interface DRINextBSDLinuxSetup ()
- (void)runNextStep;
- (void)finishWithError:(NSString *)error;
- (void)emitLinesFlushingAll:(BOOL)flushAll;
- (NSString *)writeAsoundConf;
@end

@implementation DRINextBSDLinuxSetup

@synthesize delegate = _delegate;
@synthesize installsFirefox = _installsFirefox;

+ (NSString *)linuxRootPathWithError:(NSString **)error
{
  NSTask *task = [[NSTask alloc] init];
  NSPipe *pipe = [NSPipe pipe];
  NSString *path = nil;

  [task setLaunchPath:DRI_SYSCTL];
  [task setArguments:@[@"-n", @"compat.linux.emul_path"]];
  [task setStandardOutput:pipe];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  @try
    {
      [task launch];
      NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
      [task waitUntilExit];
      if ([task terminationStatus] == 0)
        {
          NSString *s = [[[NSString alloc] initWithData:data
                                               encoding:NSUTF8StringEncoding] autorelease];
          s = [s stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([s isAbsolutePath])
            {
              path = s;
            }
        }
    }
  @catch (NSException *e)
    {
      path = nil;
    }
  [task release];

  if (path == nil && error != NULL)
    {
      *error = NSLocalizedString(@"The Linux compatibility layer is not available: "
                                 @"sysctl compat.linux.emul_path did not name a folder.", @"");
    }
  return path;
}

+ (BOOL)hasLinuxRootAtPath:(NSString *)path
{
  NSFileManager *fm = [NSFileManager defaultManager];

  return [fm fileExistsAtPath:[path stringByAppendingPathComponent:@"var/lib/dpkg/status"]]
    || [fm fileExistsAtPath:[path stringByAppendingPathComponent:@"etc/os-release"]];
}

+ (long long)freeBytesForPath:(NSString *)path
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *p = path;

  // The root folder may not exist yet before the first bootstrap.
  while (![fm fileExistsAtPath:p] && ![p isEqualToString:@"/"])
    {
      p = [p stringByDeletingLastPathComponent];
    }
  NSDictionary *attrs = [fm attributesOfFileSystemForPath:p error:NULL];
  if (attrs == nil)
    {
      return -1;
    }
  return [[attrs objectForKey:NSFileSystemFreeSize] longLongValue];
}

- (instancetype)initWithRootPath:(NSString *)rootPath
{
  if ((self = [super init]) != nil)
    {
      _rootPath = [rootPath copy];
      _pending = [[NSMutableData alloc] init];
    }
  return self;
}

- (NSString *)rootPath
{
  return _rootPath;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [self cancel];
  [_rootPath release];
  [_steps release];
  [_pending release];
  [_currentTitle release];
  [super dealloc];
}

- (void)start
{
  NSMutableArray *packages;

  if (_running)
    {
      return;
    }
  _running = YES;

  [_steps release];
  _steps = [[NSMutableArray alloc] init];

  // Never erase an existing root: running the bootstrap on it would wipe
  // everything the user installed there.
  if (![[self class] hasLinuxRootAtPath:_rootPath])
    {
      [_steps addObject:@{DRIStepTitle: NSLocalizedString(@"Building the Linux root...", @""),
                          DRIStepPath: DRI_NEXTBSD_BOOTSTRAP,
                          DRIStepArgs: @[]}];
    }
  [_steps addObject:@{DRIStepTitle: NSLocalizedString(@"Updating the package lists...", @""),
                      DRIStepPath: DRI_CHROOT,
                      DRIStepArgs: @[_rootPath, @"/usr/bin/apt-get", @"-q", @"update"]}];

  // apulse serves programs that only speak PulseAudio; alsa-utils brings
  // aplay and speaker-test for checking the sound path.
  packages = [NSMutableArray arrayWithObjects:
    @"libasound2-plugins", @"alsa-utils", @"apulse", nil];
  if (_installsFirefox)
    {
      [packages addObject:@"firefox-esr"];
    }
  [_steps addObject:@{DRIStepTitle: NSLocalizedString(@"Installing packages...", @""),
                      DRIStepPath: DRI_CHROOT,
                      DRIStepArgs: [@[_rootPath, @"/usr/bin/apt-get", @"-q", @"-y",
                                      @"-o", @"Dpkg::Options::=--force-confold",
                                      @"install"] arrayByAddingObjectsFromArray:packages]}];
  [_steps addObject:@{DRIStepTitle: NSLocalizedString(@"Setting up sound...", @""),
                      DRIStepWriteAsoundConf: @YES}];

  _stepCount = [_steps count];
  [self runNextStep];
}

- (void)cancel
{
  [_steps removeAllObjects];
  if (_task != nil && [_task isRunning])
    {
      [_task terminate];
    }
}

- (void)runNextStep
{
  NSDictionary *step;
  NSUInteger index;

  if ([_steps count] == 0)
    {
      [self finishWithError:nil];
      return;
    }

  step = [[[_steps objectAtIndex:0] retain] autorelease];
  [_steps removeObjectAtIndex:0];
  index = _stepCount - [_steps count] - 1;

  ASSIGN(_currentTitle, [step objectForKey:DRIStepTitle]);
  [_delegate linuxSetup:self didBeginStep:_currentTitle atIndex:index count:_stepCount];

  if ([step objectForKey:DRIStepWriteAsoundConf] != nil)
    {
      NSString *error = [self writeAsoundConf];
      if (error != nil)
        {
          [self finishWithError:error];
          return;
        }
      [self runNextStep];
      return;
    }

  NSString *path = [step objectForKey:DRIStepPath];
  NSArray *args = [step objectForKey:DRIStepArgs];
  if (![[NSFileManager defaultManager] isExecutableFileAtPath:path])
    {
      [self finishWithError:[NSString stringWithFormat:
        NSLocalizedString(@"%@ is missing.", @""), path]];
      return;
    }

  [_delegate linuxSetup:self didOutputLine:[NSString stringWithFormat:@"$ %@ %@",
    path, [args componentsJoinedByString:@" "]]];

  NSPipe *pipe = [NSPipe pipe];
  _task = [[NSTask alloc] init];
  [_task setLaunchPath:path];
  [_task setArguments:args];
  // A fixed environment: the GUI's environment comes through sudo -E, and
  // apt must never wait for answers nobody can type (tzdata, conffiles).
  [_task setEnvironment:@{@"PATH": @"/sbin:/bin:/usr/sbin:/usr/bin",
                          @"HOME": @"/root",
                          @"LANG": @"C.UTF-8",
                          @"TERM": @"dumb",
                          @"DEBIAN_FRONTEND": @"noninteractive"}];
  [_task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [_task setStandardOutput:pipe];
  [_task setStandardError:pipe];

  _output = [[pipe fileHandleForReading] retain];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(outputAvailable:)
                                               name:NSFileHandleReadCompletionNotification
                                             object:_output];
  @try
    {
      [_task launch];
    }
  @catch (NSException *e)
    {
      [[NSNotificationCenter defaultCenter] removeObserver:self
                                                      name:NSFileHandleReadCompletionNotification
                                                    object:_output];
      DESTROY(_output);
      DESTROY(_task);
      [self finishWithError:[NSString stringWithFormat:
        NSLocalizedString(@"Could not start %@: %@", @""), path, [e reason]]];
      return;
    }
  [_output readInBackgroundAndNotify];
}

- (void)outputAvailable:(NSNotification *)note
{
  NSData *data = [[note userInfo] objectForKey:NSFileHandleNotificationDataItem];

  if ([data length] > 0)
    {
      [_pending appendData:data];
      [self emitLinesFlushingAll:NO];
      [_output readInBackgroundAndNotify];
      return;
    }

  // End of output: the step's process has closed its side and is exiting.
  [self emitLinesFlushingAll:YES];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSFileHandleReadCompletionNotification
                                                object:_output];
  DESTROY(_output);
  [_task waitUntilExit];

  int status = [_task terminationStatus];
  BOOL signalled = ([_task terminationReason] == NSTaskTerminationReasonUncaughtSignal);
  NSString *path = [[[_task launchPath] retain] autorelease];
  DESTROY(_task);

  if (signalled || status != 0)
    {
      [self finishWithError:[NSString stringWithFormat:
        NSLocalizedString(@"%@ failed (%@ %d) during: %@", @""),
        path, signalled ? NSLocalizedString(@"signal", @"Part of: ... failed (signal 9) during: ...") : NSLocalizedString(@"exit status", @"Part of: ... failed (exit status 1) during: ..."), status, _currentTitle]];
      return;
    }
  [self runNextStep];
}

- (void)emitLinesFlushingAll:(BOOL)flushAll
{
  const char *bytes = [_pending bytes];
  NSUInteger len = [_pending length];
  NSUInteger start = 0;
  NSUInteger i;

  // apt redraws its progress with \r, so either ends a line.
  for (i = 0; i < len; i++)
    {
      if (bytes[i] == '\n' || bytes[i] == '\r')
        {
          if (i > start)
            {
              NSString *line = [[NSString alloc] initWithBytes:bytes + start
                                                        length:i - start
                                                      encoding:NSUTF8StringEncoding];
              if (line != nil)
                {
                  [_delegate linuxSetup:self didOutputLine:line];
                  [line release];
                }
            }
          start = i + 1;
        }
    }
  if (flushAll && start < len)
    {
      NSString *line = [[NSString alloc] initWithBytes:bytes + start
                                                length:len - start
                                              encoding:NSUTF8StringEncoding];
      if (line != nil)
        {
          [_delegate linuxSetup:self didOutputLine:line];
          [line release];
        }
      start = len;
    }
  [_pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
}

+ (NSString *)writeAsoundConfInRoot:(NSString *)rootPath keptExisting:(BOOL *)kept
{
  NSString *path = [rootPath stringByAppendingPathComponent:@"etc/asound.conf"];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSError *error = nil;

  *kept = NO;
  // A file the user made is theirs; only a missing or identical one is ours.
  if ([fm fileExistsAtPath:path])
    {
      NSString *existing = [NSString stringWithContentsOfFile:path
                                                     encoding:NSUTF8StringEncoding
                                                        error:NULL];
      *kept = ![existing isEqualToString:DRIAsoundConf];
      return nil;
    }
  if (![DRIAsoundConf writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error])
    {
      return [NSString stringWithFormat:NSLocalizedString(@"Could not write %@: %@", @""),
        path, [error localizedDescription]];
    }
  [fm setAttributes:@{NSFilePosixPermissions: @0644} ofItemAtPath:path error:NULL];
  return nil;
}

- (NSString *)writeAsoundConf
{
  NSString *path = [_rootPath stringByAppendingPathComponent:@"etc/asound.conf"];
  BOOL existed = [[NSFileManager defaultManager] fileExistsAtPath:path];
  BOOL kept;
  NSString *error = [[self class] writeAsoundConfInRoot:_rootPath keptExisting:&kept];

  if (error == nil && kept)
    {
      [_delegate linuxSetup:self didOutputLine:[NSString stringWithFormat:
        NSLocalizedString(@"Keeping the existing %@", @""), path]];
    }
  else if (error == nil && !existed)
    {
      [_delegate linuxSetup:self didOutputLine:[NSString stringWithFormat:
        NSLocalizedString(@"Wrote %@", @""), path]];
    }
  return error;
}

- (void)finishWithError:(NSString *)error
{
  _running = NO;
  [_delegate linuxSetup:self didFinishWithError:error];
}

@end
