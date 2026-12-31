/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * OnDemandController implementation.
 *
 * Flow:
 *   setupFromPlist -> reads Install.plist from bundle
 *   showWindow -> creates and displays progress UI
 *   performInstallAndLaunch ->
 *     1. Check if postinstall_command exists
 *     2. If yes -> launch it directly
 *     3. If no  -> install packages via GWPackageManager, then launch
 */

#import "OnDemandController.h"
#import <PackageManager/GWSystemCommandExecutor.h>
#import <PackageManager/GWAppImageDownloader.h>
#import <PackageManager/GWBundleBuilder.h>
#import <PackageManager/GWSourceApp.h>
#import <PackageManager/ODLogWindowController.h>

#pragma mark - Constants (derived from AppearanceMetrics.h)

// HIG metrics (see AppearanceMetrics.h)
static const CGFloat kWinWidth = 400.0;
static const CGFloat kSideMargin = 24.0;
static const CGFloat kBottomMargin = 20.0;
static const CGFloat kTopMargin = 15.0;
static const CGFloat kBtnHeight = 20.0;
static const CGFloat kBtnWide = 100.0;
static const CGFloat kBtnHSpace = 10.0;          // METRICS_BUTTON_HORIZ_INTERSPACE
static const CGFloat kBarHeight = 20.0;
static const CGFloat kLineHeight = 18.0;
static const CGFloat kIconSide = 64.0;            // METRICS_ICON_SIDE
static const CGFloat kIconLeft = 24.0;            // METRICS_ICON_LEFT
static const CGFloat kTextLeft = 104.0;           // METRICS_TEXT_LEFT = 24 + 64 + 16
static const CGFloat kSpace8 = 8.0;               // METRICS_SPACE_8
static const CGFloat kSpace16 = 16.0;              // METRICS_SPACE_16

#pragma mark - OnDemandController

@implementation OnDemandController
{
  BOOL _isTerminating;
  BOOL _directInstallRunning;
  double _totalDownloadBytes;
  double _downloadedBytes;
  CGFloat _lastFetchPct;
  NSUInteger _completedFetchFiles;

  // AppImage install state (Linux only).
  BOOL _isAppImageInstall;
  NSString *_appImageURL;          // resolved direct URL for the current arch
  NSString *_appImageGitHubRepo;   // "owner/repo" GitHub source, if any
  GWBundleBuilder *_bundleBuilder; // set where the program gets a bundle of its own
  GWSourceApp *_sourceApp; // set where Build makes the program from source
  NSString *_launchCommand;        // command to run after install (wrapper or postCommand)
  NSArray<NSString *> *_launchArgs;
}

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _pm = [[GWPackageManager alloc] initWithBackend:nil];
      _isTerminating = NO;
    }
  return self;
}

/// Resolve the actual .app bundle path from argv[0] so symlinked
/// placeholders load their own Resources/Install.plist rather than
/// the symlink target's bundle (OnDemand.app).
///
/// IMPORTANT: do NOT canonicalize the path with stringByStandardizingPath.
/// That resolves symlinks, which would turn a placeholder such as
/// Zeal.app (a symlink to OnDemand.app/OnDemand) into OnDemand.app and
/// make it load OnDemand's own Install.plist (installing the wrong app).
/// We only make relative paths absolute; we keep the symlink intact and
/// walk up the directory chain until we hit the first ".app" component.
- (NSString *)_actualBundlePath
{
  NSString *arg0 = [[[NSProcessInfo processInfo] arguments] firstObject];
  if (arg0)
    {
      NSString *absPath = arg0;
      if (![absPath isAbsolutePath])
        {
          NSString *cwd = [[NSFileManager defaultManager] currentDirectoryPath];
          absPath = [cwd stringByAppendingPathComponent:arg0];
        }
      NSString *dir = absPath;
      while (dir && ![dir isEqualToString:@"/"])
        {
          if ([[dir pathExtension] isEqualToString:@"app"])
            return dir;
          dir = [dir stringByDeletingLastPathComponent];
        }
    }
  return [[NSBundle mainBundle] bundlePath];
}

#pragma mark - Plist Setup

- (BOOL)setupFromPlist
{
  NSString *appPath = [self _actualBundlePath];
  _plistPath = [appPath stringByAppendingPathComponent:@"Resources/Install.plist"];
  NSLog(@"OnDemand -> setupFromPlist: appPath=%@, plist=%@", appPath, _plistPath);

  if (!_plistPath)
    {
      NSLog(@"OnDemand [FAIL] setupFromPlist: Install.plist not found at %@", _plistPath);
      return NO;
    }

  _spec = [[GWPackageInstallSpec alloc] initWithPlistAtPath:_plistPath
                                                   specType:GWPackageInstallSpecTypeInstall
                                                      error:nil];
  if (!_spec)
    {
      NSLog(@"OnDemand [FAIL] setupFromPlist: failed to parse %@", _plistPath);
      return NO;
    }

  // App name from the .app bundle directory (e.g., "Krita.app" -> "Krita")
  _appName = [[appPath lastPathComponent] stringByDeletingPathExtension];
  if ([_appName length] == 0)
    _appName = @"Application";

  // AppImage install (Linux only): the spec may carry a direct per-arch URL or
  // a GitHub repo; either way we launch the installed wrapper afterwards.
  _isAppImageInstall = [_spec isAppImage];
  _appImageURL = [_spec appImageDirectURL];
  _appImageGitHubRepo = [_spec appImageGitHubRepo];

  // Determine what to run after install: for an AppImage we launch the
  // AppImage we install into ~/Applications; otherwise the plist's
  // post-install command (if any).
  if ([_spec build])
    {
      _sourceApp = [[GWSourceApp alloc] initWithName:_appName installPlist:_plistPath];
      _launchCommand = [_sourceApp executableInDirectories:
                         [GWSourceApp applicationDirectories]];
      _launchArgs = @[];
    }
  else if ([_spec bundle])
    {
      NSString *file = [_appName stringByAppendingString:@".app"];
      NSString *bundlePath = [[NSHomeDirectory() stringByAppendingPathComponent:@"Applications"]
                               stringByAppendingPathComponent:file];

      _bundleBuilder = [[GWBundleBuilder alloc]
        initWithPackages:[_spec packages]
          extraLibraries:[[_spec bundle] objectForKey:@"libraries"]
                 program:[[_spec bundle] objectForKey:@"program"]
              bundlePath:bundlePath
         resourcesFolder:[appPath stringByAppendingPathComponent:@"Resources"]];
      [_bundleBuilder setProgramEnvironment:[[_spec bundle] objectForKey:@"environment"]];
      _launchCommand = [bundlePath stringByAppendingPathComponent:_appName];
      _launchArgs = @[];
    }
  else if (_isAppImageInstall)
    {
      // existingLauncherPathForAppName: keeps an install made before the
      // download folder moved findable where it still is.
      _launchCommand = [GWAppImageDownloader existingLauncherPathForAppName:_appName];
      _launchArgs = @[];
    }
  else
    {
      _launchCommand = [_spec postCommand];
      _launchArgs = [_spec postCommandArguments];
    }

  NSLog(@"OnDemand [OK] setupFromPlist: app=%@ packages=%@ command=%@ appimage=%@ github=%@",
        _appName, [_spec packages], [_spec postCommand], _appImageURL, _appImageGitHubRepo);

  return YES;
}

#pragma mark - Direct File Install

static NSString *_detectPackageFormat(NSString *path)
{
  NSString *ext = [path pathExtension];
  NSString *name = [path lastPathComponent];

  if ([ext isEqualToString:@"deb"])
    return @"deb";

  /* FreeBSD pkg: .txz (tar.xz), .tbz (tar.bz2) */
  if ([ext isEqualToString:@"txz"] || [ext isEqualToString:@"tbz"])
    return @"freebsd";

  /* OpenBSD pkg_add: .tgz */
  if ([ext isEqualToString:@"tgz"])
    return @"openbsd";

  /* Arch Linux: .pkg.tar.zst / .pkg.tar.xz / .pkg.tar.gz */
  if ([name hasSuffix:@".pkg.tar.zst"]) return @"arch";
  if ([name hasSuffix:@".pkg.tar.xz"])  return @"arch";
  if ([name hasSuffix:@".pkg.tar.gz"])  return @"arch";

  return nil;
}

- (BOOL)setupFromFile:(NSString *)path
{
  _isDirectInstall = YES;
  _directFilePath = [path copy];
  _directFormat   = [_detectPackageFormat(path) copy];

  if (!_directFormat)
    {
      NSLog(@"OnDemand [FAIL] setupFromFile: unknown format for %@", path);
      return NO;
    }

  _appName = [[path lastPathComponent] copy];
  NSLog(@"OnDemand -> setupFromFile: %@ (format: %@)", path, _directFormat);

  return YES;
}

- (BOOL)setupFromCustomPlistPath:(NSString *)plistPath
{
  // Dependency mode: we were called with a custom plist path (not our bundle's
  // Install.plist).  Parse it and install whatever packages it lists.
  // We do NOT launch a postinstall_command - this mode is purely for
  // installing dependencies so the calling app can then proceed.
  NSError *error = nil;
  _spec = [[GWPackageInstallSpec alloc]
             initWithPlistAtPath:plistPath
                       specType:GWPackageInstallSpecTypeInstall
                          error:&error];
  if (!_spec)
    {
      NSLog(@"OnDemand [FAIL] setupFromCustomPlistPath: failed to parse %@: %@",
            plistPath, error);
      return NO;
    }

  if (![_spec isValid:&error])
    {
      NSLog(@"OnDemand [FAIL] setupFromCustomPlistPath: invalid spec: %@", error);
      return NO;
    }

  // Derive the app name from the plist filename (e.g. "Dependencies.plist"
  // -> "Dependencies").  Use a generic name if extraction fails.
  _appName = [[[plistPath lastPathComponent]
                stringByDeletingPathExtension] copy];
  if ([_appName length] == 0)
    _appName = @"Dependency";

  // There is no postinstall_command to run after a dependency install - we
  // simply exit once the packages are installed.
  _launchCommand = nil;
  _launchArgs = @[];

  // Dependency installs always go through the package manager (no direct file).
  _isDirectInstall = NO;
  _directFilePath = nil;

  NSLog(@"OnDemand -> setupFromCustomPlistPath: plist=%@ appName=%@ packages=%@",
        plistPath, _appName, [_spec packages]);

  return YES;
}

/* Run a dry-run command with a 30s timeout, return stdout or nil */
static NSString *_runCmd(NSString *path, NSArray *args)
{
  NSTask *t = [[NSTask alloc] init];
  [t setLaunchPath:path];
  [t setArguments:args];
  NSPipe *p = [NSPipe pipe];
  [t setStandardOutput:p];
  [t setStandardError:[NSPipe pipe]];
  [t launch];

  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    [t waitUntilExit];
    dispatch_semaphore_signal(sem);
  });

  NSString *result = nil;
  if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 30LL * NSEC_PER_SEC)) == 0)
    {
      if ([t terminationStatus] == 0)
        {
          NSData *d = [[p fileHandleForReading] readDataToEndOfFile];
          result = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        }
    }
  else
    {
      [t terminate];
      [t waitUntilExit];
    }
  dispatch_release(sem);
  return result;
}

/* Parse the dry-run output and show a confirmation dialog.
   Always shows what will happen and what will be downloaded.
   Returns YES if the user clicked "Install", NO for "Cancel". */
static BOOL _confirmInstall(NSString *pkgName, NSString *filePath, NSString *fmt)
{
  NSString *detail = @"";

  if ([fmt isEqualToString:@"deb"])
    {
      /* Debian/Ubuntu: apt-get --simulate install <file> shows the local
         package plus any dependencies that would be downloaded.  filePath
         is absolute; a "./"-prefix would turn it into ".//Local/..." which
         is neither a package name nor a file apt can read, and the detail
         lines silently never appeared. */
      NSString *out = _runCmd(@"/usr/bin/apt-get",
        @[@"--simulate", @"install", filePath]);
      if (out)
        {
          NSString *summary = @"";
          NSString *dlSize = @"";
          for (NSString *line in [out componentsSeparatedByString:@"\n"])
            {
              if ([line rangeOfString:@"upgraded"].location != NSNotFound ||
                  [line rangeOfString:@"newly installed"].location != NSNotFound)
                summary = [line stringByTrimmingCharactersInSet:
                  [NSCharacterSet whitespaceCharacterSet]];
              if ([line hasPrefix:@"Need to get"])
                dlSize = [line stringByTrimmingCharactersInSet:
                  [NSCharacterSet whitespaceCharacterSet]];
            }
          if ([dlSize length] > 0)
            detail = [NSString stringWithFormat:@"\n\n%@\n%@",
              summary, dlSize];
          else
            detail = NSLocalizedString(@"\n\nNo additional packages will be downloaded - the package is self-contained.", nil);
        }
    }
  else if ([fmt isEqualToString:@"arch"])
    {
      /* Arch: pacman -U --print shows what -U would do */
      NSString *out = _runCmd(@"/usr/bin/pacman", @[@"-U", @"--print", filePath]);
      if (out && [out length] > 0)
        {
          NSUInteger count = 0;
          for (NSString *line in [out componentsSeparatedByString:@"\n"])
            if ([line length] > 0) count++;
          detail = [NSString stringWithFormat:
            NSLocalizedString(@"\n\nThis will install/affect %lu package(s).", nil),
            (unsigned long)count];
        }
      else
        detail = NSLocalizedString(@"\n\nNo additional packages will be downloaded.", nil);
    }
  else
    {
      /* FreeBSD/OpenBSD: pkg add / pkg_add install the local file.
         Dependencies are resolved from repositories at install time. */
      detail = NSLocalizedString(@"\n\nDependencies will be resolved by the system package manager.", nil);
    }

  NSString *info = [NSString stringWithFormat:
    NSLocalizedString(@"The package “%@” will be installed using the system package manager.\n"
    @"The file itself is already downloaded.%@", nil),
    pkgName, detail];

  /* Show confirmation dialog */
  __block BOOL result = NO;
  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_main_queue(), ^{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:NSLocalizedString(@"Install %@?", nil), pkgName]];
    [alert setInformativeText:info];
    [alert addButtonWithTitle:NSLocalizedString(@"Install", nil)];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
    if ([alert runModal] == NSAlertFirstButtonReturn)
      result = YES;
    dispatch_semaphore_signal(sem);
  });
  dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
  dispatch_release(sem);
  return result;
}

/* appwrap ships in /System/Library/Tools, not /Local; site-local overrides
   may still place it under /Local, so try that first.  A hard-coded
   /Local/Library/Tools/appwrap made NSTask raise "task has invalid launch
   path" on the first package that ships a .desktop file, and because the
   launch had no guard the exception killed OnDemand right after dpkg had
   succeeded - a completed install looked like a failure. */
static NSString *_appwrapPath(void)
{
  for (NSString *path in @[@"/Local/Library/Tools/appwrap",
                            @"/System/Library/Tools/appwrap"])
    {
      if ([[NSFileManager defaultManager] isExecutableFileAtPath:path])
        return path;
    }
  return nil;
}

/* Query the just-installed package's file list for .desktop entries and wrap them */
static void _wrapPackageDesktopFiles(NSString *pkgName, NSString *fmt)
{
  NSString *appwrap = _appwrapPath();
  if (!appwrap)
    {
      /* Wrapping only makes the entries easier to launch; the package is
         installed either way, so a missing tool must not be read as a
         failed install. Filer still finds the entries in their
         desktop directories. */
      NSLog(@"OnDemand -> _wrapPackageDesktopFiles: appwrap not found, skipping");
      return;
    }

  NSString *listCmd = nil;
  if ([fmt isEqualToString:@"deb"])
    listCmd = [NSString stringWithFormat:@"dpkg -L %@ 2>/dev/null | grep '\\.desktop$'", pkgName];
  else if ([fmt isEqualToString:@"arch"])
    listCmd = [NSString stringWithFormat:@"pacman -Ql %@ 2>/dev/null | grep '\\.desktop$' | awk '{print $2}'", pkgName];
  else if ([fmt isEqualToString:@"freebsd"])
    listCmd = [NSString stringWithFormat:@"pkg info -l %@ 2>/dev/null | grep '\\.desktop$'", pkgName];
  else if ([fmt isEqualToString:@"openbsd"])
    listCmd = [NSString stringWithFormat:@"pkg_info -L %@ 2>/dev/null | grep '\\.desktop$' | sed 's/^.* //'", pkgName];
  else
    return;

  NSTask *t = [[NSTask alloc] init];
  [t setLaunchPath:@"/bin/sh"];
  [t setArguments:@[@"-c", listCmd]];
  NSPipe *p = [NSPipe pipe];
  [t setStandardOutput:p];
  [t setStandardError:[NSPipe pipe]];
  [t launch];
  NSData *d = [[p fileHandleForReading] readDataToEndOfFile];
  [t waitUntilExit];
  if ([t terminationStatus] != 0) return;

  NSString *output = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
  for (NSString *line in [output componentsSeparatedByString:@"\n"])
    {
      NSString *df = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      if ([df hasSuffix:@".desktop"] && [[NSFileManager defaultManager] fileExistsAtPath:df])
        {
          NSLog(@"OnDemand: wrapping %@", [df lastPathComponent]);
          NSTask *w = [[NSTask alloc] init];
          [w setLaunchPath:appwrap];
          [w setArguments:@[@"-f", df]];
          @try
            {
              [w launch];
              [w waitUntilExit];
            }
          @catch (NSException *exception)
            {
              /* One entry that cannot be wrapped must not take the
                 installer down: the package is already installed at this
                 point, and the unguarded launch used to raise
                 "task has invalid launch path" out of main(). */
              NSLog(@"OnDemand [FAIL] wrapping %@: %@", df, exception);
            }
        }
    }
}

/* Extract package name from a package file */
static NSString *_packageNameFromFile(NSString *path, NSString *fmt)
{
  NSString *cmd = nil;
  if ([fmt isEqualToString:@"deb"])
    cmd = [NSString stringWithFormat:@"dpkg --info '%@' 2>/dev/null | grep '^ Package:' | awk '{print $2}'", path];
  else if ([fmt isEqualToString:@"arch"])
    cmd = [NSString stringWithFormat:@"pacman -Qp '%@' 2>/dev/null | awk '{print $1}'", path];
  else if ([fmt isEqualToString:@"freebsd"])
    cmd = [NSString stringWithFormat:@"pkg info -F '%@' 2>/dev/null | grep '^Name:' | awk '{print $2}'", path];
  else if ([fmt isEqualToString:@"openbsd"])
    cmd = [NSString stringWithFormat:@"pkg_info -F '%@' 2>/dev/null | grep '^Package:' | awk '{print $2}'", path];
  else
    return nil;

  NSTask *t = [[NSTask alloc] init];
  [t setLaunchPath:@"/bin/sh"];
  [t setArguments:@[@"-c", cmd]];
  NSPipe *p = [NSPipe pipe];
  [t setStandardOutput:p];
  [t setStandardError:[NSPipe pipe]];
  [t launch];
  NSData *d = [[p fileHandleForReading] readDataToEndOfFile];
  [t waitUntilExit];
  int rc = [t terminationStatus];
  if (rc != 0) return nil;

  NSString *out = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
  return [[out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0
    ? [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : nil;
}

- (void)performDirectInstall
{
  if (!_directFilePath || !_directFormat) return;
  if (_directInstallRunning)
    {
      NSLog(@"OnDemand: install already running - ignoring repeat direct install");
      return;
    }
  _directInstallRunning = YES;

  /* Ask for confirmation first. Only show the progress window after the
     user confirms. Runs on a background thread; _confirmInstall shows the
     modal alert on the main thread and waits for the answer. */
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    NSString *pkgName = [_directFilePath lastPathComponent];
    if (!_confirmInstall(pkgName, _directFilePath, _directFormat))
      {
        dispatch_async(dispatch_get_main_queue(), ^{
          [self _finishWithCancel];
        });
        return;
      }

    /* User confirmed - show the progress window, then start the install.
       showWindow orders the window front synchronously, so it is visible
       before the install's progress updates arrive. */
    dispatch_async(dispatch_get_main_queue(), ^{
      [self showWindow];
      [self installDidProgress:0.0 message:NSLocalizedString(@"Installing package...", nil)];
      [self _runInstallAndFinish];
    });
  });
}

- (void)_runInstallAndFinish
{
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    setenv("SUDO_ASKPASS", "/bin/false", 1);
    GWPackageManager *pm = [[GWPackageManager alloc] initWithBackend:nil];
    BOOL ok = [pm installPackages:@[]
                   localFilePaths:@[_directFilePath]
                         progress:self
                            error:nil];

    if (ok)
      {
        NSString *installedName = _packageNameFromFile(_directFilePath, _directFormat);
        if (installedName)
          {
            [self installDidProgress:0.95 message:NSLocalizedString(@"Creating application wrappers...", nil)];
            _wrapPackageDesktopFiles(installedName, _directFormat);
          }
      }

    dispatch_async(dispatch_get_main_queue(), ^{
      if (ok)
        {
          [self installDidProgress:1.0 message:NSLocalizedString(@"Installation complete", nil)];
          [self _finishWithSuccess];
        }
      else
        {
          [self installDidProgress:1.0 message:NSLocalizedString(@"Installation failed", nil)];
          [self _finishWithError:
            NSLocalizedString(@"Package installation failed.\n\nCheck the installer log for details.", nil)];
        }
    });
  });
}

- (void)showError:(NSString *)message
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:NSLocalizedString(@"Installation Error", nil)];
  [alert setInformativeText:message];
  [alert addButtonWithTitle:@"OK"];
  [alert runModal];
  [NSApp terminate:nil];
}

- (void)_finishWithCancel
{
  _directInstallRunning = NO;
  [NSApp terminate:nil];
}

- (void)_finishWithSuccess
{
  if (_isDirectInstall)
    {
      /* Try to find and offer to launch the installed app */
      NSString *guessed = [_directFilePath lastPathComponent];
      NSString *binName = [guessed stringByDeletingPathExtension];
      NSArray *parts = [binName componentsSeparatedByString:@"_"];
      NSString *candidate = [parts count] > 0 ? parts[0] : binName;
      _launchPath = [self _which:candidate];
      if (!_launchPath)
        _launchPath = [self _which:[candidate lowercaseString]];
      if (!_launchPath)
        _launchPath = [self _which:
          [candidate stringByAppendingString:@"-stable"]];
      if (_launchPath)
        {
          /* The direct-install branch hid this button (with its Return key
             equivalent); reveal it as the default Launch button. */
          [_installButton setHidden:NO];
          [_installButton setTitle:NSLocalizedString(@"Launch", nil)];
          [_installButton setKeyEquivalent:@"\r"];
          [_installButton setAction:@selector(launchFoundApp)];
          [_installButton setTarget:self];
        }
      else
        {
          /* Keep it hidden; the cancel button is already "Close" and a
             second, hidden Close button would only be another key-
             equivalent trap. Drop the stale "\r". */
          [_installButton setTitle:NSLocalizedString(@"Close", nil)];
          [_installButton setKeyEquivalent:@""];
          [_installButton setAction:@selector(closeWindow:)];
          [_installButton setTarget:self];
        }
    }
  else
    {
      [_installButton setTitle:NSLocalizedString(@"Close", nil)];
      [_installButton setAction:@selector(closeWindow:)];
      [_installButton setTarget:self];
    }
  [_cancelButton setTitle:NSLocalizedString(@"Close", nil)];
  [_cancelButton setAction:@selector(closeWindow:)];
  [_cancelButton setTarget:self];
  _directInstallRunning = NO;
}

- (void)_openApplication:(NSString *)path
{
  @autoreleasepool
    {
      [[NSWorkspace sharedWorkspace] launchApplication:path];
      [self performSelectorOnMainThread: @selector(terminateAfterLaunch:)
                             withObject: nil waitUntilDone: NO];
    }
}

- (IBAction)launchFoundApp
{
  if (_launchPath)
    {
      /* launchApplication: connects to the target app via DO and can block
         while it is starting.  Launch off the main thread so the UI does not
         freeze; terminate afterwards, on the main thread, keeping order. */
      NSString *path = _launchPath;
      [NSThread detachNewThreadSelector: @selector(_openApplication:)
                               toTarget: self
                             withObject: path];
    }
  else
    {
      [NSApp terminate:nil];
    }
}

/* Runs on the main thread once the launched app has started. */
- (void)terminateAfterLaunch:(id)unused
{
  (void)unused;
  [NSApp terminate:nil];
}

- (NSString *)_which:(NSString *)name
{
  NSTask *t = [[NSTask alloc] init];
  [t setLaunchPath:@"/usr/bin/which"];
  [t setArguments:@[name]];
  NSPipe *p = [NSPipe pipe];
  [t setStandardOutput:p];
  [t launch];
  NSData *d = [[p fileHandleForReading] readDataToEndOfFile];
  [t waitUntilExit];
  int rc = [t terminationStatus];
  if (rc != 0) return nil;
  NSString *r = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
  return [r stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)_finishWithError:(NSString *)errorDetail
{
  /* The Install button is hidden in direct-install mode; do not reveal a
     second Close button and drop its key equivalent. */
  [_installButton setKeyEquivalent:@""];
  [_installButton setTitle:NSLocalizedString(@"Close", nil)];
  [_installButton setAction:@selector(closeWindow:)];
  [_installButton setTarget:self];
  [_cancelButton setEnabled:NO];
  _directInstallRunning = NO;
  [self showError:errorDetail];
}

- (IBAction)closeWindow:(id)sender
{
  (void)sender;
  [NSApp terminate:nil];
}

#pragma mark - Window Setup

- (void)showWindow
{
  if (_window) return; /* already showing */
  CGFloat cx = kSideMargin;
  CGFloat contentW = kWinWidth - 2 * kSideMargin;
  CGFloat textW = kWinWidth - kSideMargin - kTextLeft;       // 272

  // Description text
  NSString *desc;
  NSString *installTitle;
  if (_isDirectInstall)
    {
      NSString *fmt = _directFormat ?: @"package";
      desc = [NSString stringWithFormat:
        NSLocalizedString(@"Install %@ (%@ format).\n\nThe package will be installed using the system package manager.", nil),
        _appName, fmt];
      installTitle = NSLocalizedString(@"Install", nil);
    }
  else
    {
      desc = [NSString stringWithFormat:
        NSLocalizedString(@"%@ is not yet available on this system and needs to be downloaded from the Internet.\nWould you like to download it now?", nil), _appName];
      installTitle = NSLocalizedString(@"Download", nil);
    }

  // Calculate actual text height: measure via attributed string
  NSFont *descFont = [NSFont systemFontOfSize:11.0];
  NSAttributedString *as = [[NSAttributedString alloc] initWithString:desc
                                                           attributes:@{ NSFontAttributeName: descFont }];
  NSRect textBounds = [as boundingRectWithSize:NSMakeSize(textW, CGFLOAT_MAX)
                                       options:NSStringDrawingUsesLineFragmentOrigin];
  // Add padding for NSTextField text container insets
  CGFloat totalDescH = ceil(textBounds.size.height) + 4.0;

  // Window height (bottom-up):
  // bottom(20) + btn(20) + gap(16) + desc(mm) + gap(8) + icon(64) + top(15)
  CGFloat winH = kBottomMargin + kBtnHeight + kSpace16
               + totalDescH + kSpace8 + kIconSide + kTopMargin;

  _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, kWinWidth, winH)
                                        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
  /* Owned by ARC through this reference; if it were also released on
   * close, -close would release it a second time. */
  [_window setReleasedWhenClosed:NO];

  CGFloat y = kBottomMargin;

  // ── Bottom row: Cancel + Download (right-aligned, Cancel left of default) ──
  CGFloat btnRight = kWinWidth - kSideMargin;
  CGFloat downloadX = btnRight - kBtnWide;
  CGFloat cancelX  = downloadX - kBtnHSpace - kBtnWide;

  _cancelButton = [[NSButton alloc] initWithFrame:NSMakeRect(cancelX, y, kBtnWide, kBtnHeight)];
  [_cancelButton setTitle:NSLocalizedString(@"Cancel", nil)];
  [_cancelButton setTarget:self];
  [_cancelButton setAction:@selector(cancelClicked:)];
  [_cancelButton setKeyEquivalent:@"\e"];
  [[_window contentView] addSubview:_cancelButton];

  _installButton = [[NSButton alloc] initWithFrame:NSMakeRect(downloadX, y, kBtnWide, kBtnHeight)];
  [_installButton setTitle:installTitle];
  [_installButton setTarget:self];
  [_installButton setAction:@selector(installClicked:)];
  [_installButton setKeyEquivalent:@"\r"];
  [[_window contentView] addSubview:_installButton];

  y += kBtnHeight + kSpace16;

  // ── Description ──
  _descriptionField = [[NSTextField alloc] initWithFrame:NSMakeRect(kTextLeft, y, contentW - kTextLeft + cx, totalDescH)];
  [_descriptionField setStringValue:desc];
  [_descriptionField setBezeled:NO];
  [_descriptionField setDrawsBackground:NO];
  [_descriptionField setEditable:NO];
  [_descriptionField setSelectable:NO];
  [_descriptionField setAlignment:NSTextAlignmentLeft];
  [_descriptionField setFont:descFont];
  [[_descriptionField cell] setLineBreakMode:NSLineBreakByWordWrapping];
  [[_window contentView] addSubview:_descriptionField];

  y += totalDescH + kSpace8;

  // ── App icon + name ──
  _iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(kIconLeft, y, kIconSide, kIconSide)];
  [_iconView setImageFrameStyle:NSImageFrameNone];
  NSString *appPath = [self _actualBundlePath];
  NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:appPath];
  if (icon) [_iconView setImage:icon];
  [[_window contentView] addSubview:_iconView];

  CGFloat nameX = kTextLeft;
  CGFloat nameW = btnRight - kTextLeft;
  NSRect nr = NSMakeRect(nameX, y + (kIconSide - kLineHeight) / 2, nameW, kLineHeight);
  NSTextField *nf = [[NSTextField alloc] initWithFrame:nr];
  [nf setStringValue:_appName ?: @""];
  [nf setBezeled:NO];
  [nf setDrawsBackground:NO];
  [nf setEditable:NO];
  [nf setSelectable:NO];
  [nf setFont:[NSFont systemFontOfSize:13.0]];
  [[_window contentView] addSubview:nf];

  // ── Progress UI ──
  if (_isDirectInstall)
    {
      // Direct install: auto-start, hide confirmation UI, show progress
      [_descriptionField setHidden:YES];
      [_installButton setHidden:YES];
      /* A hidden but enabled button keeps its "\r" key equivalent, and
         NSWindow's key-equivalent traversal (unlike macOS) reaches hidden
         buttons - pressing Return in this window fired installClicked again
         on top of a running install.  Also drop the equivalent here; it is
         restored when the button is revealed as Launch below. */
      [_installButton setKeyEquivalent:@""];
      [self _showProgressBar];
    }
  else
    {
      _progressBar = nil;
      _statusField = nil;
    }

  [_window setTitle:_appName];
  [_window center];

  // Order front synchronously so the window is visible before the install
  // starts updating progress (a deferred orderFront could be preempted by a
  // fast completion, leaving the window hidden).
  [_window orderFront:nil];
}

#pragma mark - Progress Handler

- (void)installDidProgress:(float)progress message:(NSString *)message
{
  NSLog(@"OnDemand -> installDidProgress: %.0f%% - %@", progress * 100, message);
  dispatch_async(dispatch_get_main_queue(), ^{
    [_statusField setStringValue:message ?: @""];

    // Switch to indeterminate during long operations (no real progress info)
    if (progress > 0.1f && progress < 1.0f && ![_progressBar isIndeterminate])
      {
        [_progressBar setIndeterminate:YES];
        [_progressBar startAnimation:nil];
      }
    else if (progress >= 1.0f && [_progressBar isIndeterminate])
      {
        [_progressBar stopAnimation:nil];
        [_progressBar setIndeterminate:NO];
        [_progressBar setDoubleValue:1.0];
      }
    else if (![_progressBar isIndeterminate])
      {
        [_progressBar setDoubleValue:(double)progress];
      }

    [_progressBar displayIfNeeded];
  });
}

#pragma mark - Actions

- (void)cancelClicked:(id)sender
{
  NSLog(@"OnDemand: User cancelled");
  if (_isTerminating) return;
  _isTerminating = YES;
  [_window close];
}

- (void)_showProgressBar
{
  /* showWindow runs the direct-install branch again after the confirmation,
     and a second installClicked re-enters it - recreate the bar once. */
  if (_progressBar)
    return;

  CGFloat cx = kSideMargin;
  CGFloat contentW = kWinWidth - 2 * kSideMargin;
  CGFloat progY  = kBottomMargin + kBtnHeight + kSpace16;
  CGFloat statY  = progY + kBarHeight + kSpace8;

  _progressBar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(kTextLeft, progY, contentW - kTextLeft + cx, kBarHeight)];
  [_progressBar setStyle:NSProgressIndicatorBarStyle];
  [_progressBar setIndeterminate:NO];
  [_progressBar setMinValue:0.0];
  [_progressBar setMaxValue:1.0];
  [_progressBar setDoubleValue:0.0];
  [[_window contentView] addSubview:_progressBar];

  _statusField = [[NSTextField alloc] initWithFrame:NSMakeRect(kTextLeft, statY, contentW - kTextLeft + cx, kLineHeight)];
  [_statusField setStringValue:NSLocalizedString(@"Preparing…", nil)];
  [_statusField setBezeled:NO];
  [_statusField setDrawsBackground:NO];
  [_statusField setEditable:NO];
  [_statusField setSelectable:NO];
  [_statusField setAlignment:NSTextAlignmentLeft];
  [[_window contentView] addSubview:_statusField];
}

- (void)installClicked:(id)sender
{
  if (_isDirectInstall)
    {
      /* One install at a time. This action fires from the hidden Install
         button's "\r" key equivalent whenever the window is key, even while
         an install is already running. */
      if (_directInstallRunning)
        {
          NSLog(@"OnDemand: install already running - ignoring repeat install click");
          return;
        }
      NSLog(@"OnDemand -> installClicked: direct install");
      [_descriptionField setHidden:YES];
      [_installButton setHidden:YES];
      [_installButton setKeyEquivalent:@""];
      [self _showProgressBar];
      [self performDirectInstall];
      return;
    }

  NSLog(@"OnDemand -> installClicked: user confirmed download");

  if (_sourceApp)
    {
      [self _handOverToBuild];
      return;
    }

  // Reset progress tracking counters
  _totalDownloadBytes = 0.0;
  _downloadedBytes = 0.0;
  _lastFetchPct = -1.0;
  _completedFetchFiles = 0;

  // Switch from confirmation to progress UI
  [_descriptionField setHidden:YES];
  [_installButton setHidden:YES];

  [self _showProgressBar];
  [[_window contentView] addSubview:_statusField];

  // Cancel button in lower-right
  CGFloat btnRight = kWinWidth - kSideMargin;
  [_cancelButton setFrameOrigin:NSMakePoint(
    btnRight - kBtnWide, kBottomMargin)];

  [_window setTitle:[NSString stringWithFormat:NSLocalizedString(@"Downloading %@", nil), _appName]];

  // Start download on background thread
  [self performInstallAndLaunch];
}

#pragma mark - Applications Build Makes

/* Build shows the progress and the failures, installs and opens the
   application, so the placeholder has nothing left to do. */
- (void)_handOverToBuild
{
  NSString *applications = [NSSearchPathForDirectoriesInDomains(NSApplicationDirectory,
                              NSSystemDomainMask, YES) firstObject];
  NSString *build = [applications stringByAppendingPathComponent:@"Build.app/Build"];

  if (![[NSFileManager defaultManager] isExecutableFileAtPath:build])
    {
      [self _showInstallError:[NSString stringWithFormat:
        NSLocalizedString(@"%@ is made by the application Build, which is not installed.", nil),
        _appName]];
      return;
    }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:build];
  [task setArguments:[_sourceApp buildArguments]];
  [task launch];
  [NSApp terminate:self];
}

#pragma mark - Command Checking

- (BOOL)_commandExists:(NSString *)command
{
  if (!command || [command length] == 0)
    {
      NSLog(@"OnDemand -> _commandExists: (empty) -> NO");
      return NO;
    }

  // If it's an absolute path, check directly
  if ([command hasPrefix:@"/"])
    {
      BOOL exists = [[NSFileManager defaultManager] isExecutableFileAtPath:command];
      NSLog(@"OnDemand -> _commandExists: absolute path %@ -> %s", command, exists ? "YES" : "NO");
      return exists;
    }

  // Search PATH via `which`
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:@"/usr/bin/which"];
  [task setArguments:@[command]];

  NSPipe *pipe = [NSPipe pipe];
  [task setStandardOutput:pipe];
  [task setStandardError:[NSPipe pipe]];

  @try
    {
      [task launch];
      [task waitUntilExit];
      BOOL exists = ([task terminationStatus] == 0);
      NSLog(@"OnDemand -> _commandExists: which %@ -> %s", command, exists ? "YES" : "NO");
      return exists;
    }
  @catch (NSException *e)
    {
      NSLog(@"OnDemand -> _commandExists: which %@ -> exception %@", command, e);
      return NO;
    }
}

/// Resolve a command to an absolute path. Returns nil on failure.
- (NSString *)_resolveCommandPath:(NSString *)command
{
  if ([command hasPrefix:@"/"])
    return command;

  id<GWSystemCommandExecutor> exec = [GWSystemCommandExecutor sharedExecutor];
  NSString *output = nil;
  int rc = [exec execute:@"/usr/bin/which" arguments:@[command] output:&output];
  if (rc == 0 && output)
    {
      NSString *path = [output stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([path length] > 0)
        return path;
    }
  return nil;
}

/// Exit codes used by OnDemand:
///   0 = success
///   1 = setup/plist error
///   2 = command not found / can't resolve path
///   3 = installation failed
///   4 = NSTask execution exception
///   otherwise = exit code from the launched command (passed through)

/// Execute a command via NSTask, inheriting stdio so stdout/stderr
/// and the exit code pass through to the caller.
/// Returns: command's exit code (>= 0), -2 if not found, -4 on exception.
- (int)_executeCommand:(NSString *)command arguments:(NSArray<NSString *> *)args
{
  if (!command || [command length] == 0)
    {
      NSLog(@"OnDemand -> _executeCommand: (empty) -> exit -1");
      return -1;
    }

  NSString *path = [self _resolveCommandPath:command];
  if (!path)
    {
      NSLog(@"OnDemand [FAIL] _executeCommand: '%@' not found in PATH", command);
      return -2;
    }

  NSLog(@"OnDemand -> _executeCommand: %@ %@", path,
        [args count] > 0 ? [args componentsJoinedByString:@" "] : @"");

  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:path];
  if ([args count] > 0)
    [task setArguments:args];
  // Pass through the parent's environment so the launched app sees
  // the same PATH, DISPLAY, etc. as OnDemand
  [task setEnvironment:[[NSProcessInfo processInfo] environment]];
  // Do NOT set standardOutput/standardError - leaving them unset
  // makes the child inherit the parent's stdio so output and exit
  // codes pass through to the caller.

  @try
    {
      [task launch];
      [task waitUntilExit];
      int status = [task terminationStatus];
      NSLog(@"OnDemand <- _executeCommand: %@ -> exit %d", path, status);
      return status;
    }
  @catch (NSException *e)
    {
      NSLog(@"OnDemand [FAIL] _executeCommand: exception running %@: %@", path, e);
      return -4;
    }
}

/// Map _executeCommand return value to an exit code and call exit().
- (void)_exitWithCommandStatus:(int)status command:(NSString *)command
{
  int code;
  if (status >= 0)
    code = status;                                   // pass through command's exit code
  else if (status == -2)
    code = 2;                                        // command not found
  else if (status == -4)
    code = 4;                                        // NSTask exception
  else
    code = 1;                                        // unknown error

  NSLog(@"OnDemand -> _exitWithCommandStatus: %d -> exit(%d)", status, code);
  exit(code);
}

#pragma mark - Direct Launch (no GUI)

- (BOOL)commandIsAvailable
{
  if (_sourceApp)
    {
      return _launchCommand != nil;
    }
  if (_bundleBuilder)
    {
      return [[NSFileManager defaultManager] isExecutableFileAtPath:_launchCommand];
    }
  if (_isAppImageInstall)
    {
      // An already-installed AppImage is launched from its path in
      // ~/Applications, or from the pre-move directory for an install that
      // was never moved there.
      BOOL exists = [[NSFileManager defaultManager] isExecutableFileAtPath:_launchCommand];
      NSLog(@"OnDemand -> commandIsAvailable: appimage %@ -> %s",
            _launchCommand, exists ? "YES" : "NO");
      return exists;
    }
  NSString *command = [_spec postCommand];
  return command ? [self _commandExists:command] : NO;
}

- (BOOL)launchAndExit
{
  NSString *command = _launchCommand;
  NSArray *args = _launchArgs;
  NSLog(@"OnDemand -> launchAndExit: %@ %@", command,
        [args count] > 0 ? [args componentsJoinedByString:@" "] : @"");
  int status = [self _executeCommand:command arguments:args];
  [self _exitWithCommandStatus:status command:command];
  return YES; // unreachable
}

#pragma mark - Main Workflow (install + launch)

/// Show an error and schedule clean termination (helper for the install path)
- (void)_showInstallError:(NSString *)message
{
  NSLog(@"OnDemand [FAIL] Download FAILED: %@", message);
  [self _showError:message];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
    if (!_isTerminating)
      {
        _isTerminating = YES;
        [NSApp terminate:nil];
      }
  });
}

/// Post-install launch step - called on the main thread after a successful install.
- (void)_launchAfterInstall
{
  [_progressBar setDoubleValue:1.0];
  [_window setTitle:[NSString stringWithFormat:NSLocalizedString(@"Downloading %@", nil), _appName]];
  NSString *command = _launchCommand;
  NSArray *commandArgs = _launchArgs;

  // Close the progress window before launching the app
  [_window orderOut:nil];

  if (command)
    {
      NSLog(@"OnDemand -> [Step 2/2] Executing command: %@", command);
      dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        int status = [self _executeCommand:command arguments:commandArgs];
        NSLog(@"OnDemand [OK] [Step 2/2] Execution finished (status %d), exiting", status);
        exit(status >= 0 ? status : 1);
      });
    }
  else
    {
      NSLog(@"OnDemand -> performInstallAndLaunch: no postinstall command, done");
      exit(0);
    }
}

- (void)_performAppImageInstallAndLaunch
{
  NSLog(@"OnDemand -> performInstallAndLaunch: AppImage path (url=%@ repo=%@)",
        _appImageURL, _appImageGitHubRepo);
  [_statusField setStringValue:NSLocalizedString(@"Downloading…", nil)];

  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    NSError *error = nil;
    BOOL success = NO;
    if (_appImageURL)
      {
        success = [_pm downloadAppImageFromURL:_appImageURL
                                       appName:_appName
                                      progress:self
                                         error:&error];
      }
    else if (_appImageGitHubRepo)
      {
        success = [_pm downloadAppImageFromGitHubRepo:_appImageGitHubRepo
                                              appName:_appName
                                             progress:self
                                                error:&error];
      }
    else
      {
        // Architecture not listed in the direct map and no GitHub repo given.
        error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                     code:GWPackageManagerErrorCommandFailed
                                 userInfo:@{
                                   NSLocalizedDescriptionKey:
                                     [NSString stringWithFormat:
                                       NSLocalizedString(@"%@ has no AppImage for this system architecture.", nil),
                                       _appName],
                                 }];
      }

    dispatch_async(dispatch_get_main_queue(), ^{
      if (!success)
        {
          NSString *msg = [GWPackageManager friendlyErrorMessageForError:error
                                                                 appName:_appName];
          [self _showInstallError:msg];
          return;
        }
      NSLog(@"OnDemand [OK] [Step 1/2] AppImage install succeeded");
      [self _launchAfterInstall];
    });
  });
}

- (void)_performBundleBuildAndLaunch
{
  /* how far a download of this size is cannot be told in advance */
  [_progressBar setIndeterminate:YES];
  [_progressBar startAnimation:nil];

  [NSThread detachNewThreadSelector:@selector(_buildBundle) toTarget:self withObject:nil];
}

/*
 * The window is told by performSelectorOnMainThread: a GNUstep built without
 * libdispatch never runs what is queued for the main queue.
 */
- (void)_buildBundle
{
  @autoreleasepool
    {
      NSError *error = nil;

      /* the builder keeps this block, so it must not hold the controller */
      ODLogWindowController *log = _logController;

      [_bundleBuilder setOutputLine:^(NSString *line) {
          [log performSelectorOnMainThread:@selector(appendLog:)
                                           withObject:[line stringByAppendingString:@"\n"]
                                        waitUntilDone:NO];
        }];
      BOOL success = [_bundleBuilder buildWithProgress:^(NSString *message) {
          [_statusField performSelectorOnMainThread:@selector(setStringValue:)
                                         withObject:message
                                      waitUntilDone:NO];
        } error:&error];

      [self performSelectorOnMainThread:@selector(_bundleBuilt:)
                             withObject:success ? nil : error
                          waitUntilDone:NO];
    }
}

- (void)_bundleBuilt:(NSError *)error
{
  [_progressBar stopAnimation:nil];
  [_progressBar setIndeterminate:NO];
  if (error)
    {
      [self _showInstallError:[error localizedDescription]];
      return;
    }
  [self _launchAfterInstall];
}

- (void)performInstallAndLaunch
{
  if (_bundleBuilder)
    {
      [self _performBundleBuildAndLaunch];
      return;
    }

  if (_isAppImageInstall)
    {
      [self _performAppImageInstallAndLaunch];
      return;
    }

  NSString *command = [_spec postCommand];
  NSArray *packages = [_spec packages];
  NSArray *localFiles = [_spec localFilePaths];

  NSLog(@"OnDemand -> performInstallAndLaunch: BEGIN (command=%@, packages=%@, local=%@)",
        command, packages, localFiles);
  [_statusField setStringValue:NSLocalizedString(@"Downloading…", nil)];

  // Run the blocking install on a background thread so the UI stays responsive
  // and the progress bar updates in real time
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    NSError *error = nil;
    BOOL success = [_pm installPackages:packages
                         localFilePaths:localFiles
                              progress:self
                                 error:&error];

    dispatch_async(dispatch_get_main_queue(), ^{
      if (!success)
        {
          NSString *captured = [_pm capturedErrorOutput];

          // ── Auto-recover from interrupted dpkg state ──
          if (!_dpkgRetried && captured &&
              [captured rangeOfString:@"dpkg --configure -a"].location != NSNotFound)
            {
              _dpkgRetried = YES;
              NSLog(@"OnDemand: dpkg was interrupted, running --configure -a and retrying...");
              [_statusField setStringValue:NSLocalizedString(@"Recovering from interrupted package configuration…", nil)];

              dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                // Fix the interrupted dpkg state
                [self _executeCommand:@"/usr/bin/sudo"
                           arguments:@[@"dpkg", @"--configure", @"-a"]];

                // Retry the install once
                NSError *retryError = nil;
                BOOL retrySuccess = [_pm installPackages:packages
                                          localFilePaths:localFiles
                                               progress:self
                                                  error:&retryError];

                dispatch_async(dispatch_get_main_queue(), ^{
                  if (retrySuccess)
                    {
                      NSLog(@"OnDemand: dpkg recovery succeeded, continuing...");
                      [self _launchAfterInstall];
                    }
                  else
                    {
                      NSString *retryCaptured = [_pm capturedErrorOutput];
                      if ([retryCaptured hasPrefix:@"E: "])
                        retryCaptured = [retryCaptured substringFromIndex:3];
                      if ([retryCaptured length] == 0)
                        retryCaptured = [GWPackageManager friendlyErrorMessageForError:retryError
                                                                                appName:_appName];
                      [self _showInstallError:retryCaptured];
                    }
                });
              });
              return;
            }

          // ── Normal error ──
          if ([captured hasPrefix:@"E: "])
            captured = [captured substringFromIndex:3];
          NSString *msg = captured;
          if ([msg length] == 0)
            msg = [GWPackageManager friendlyErrorMessageForError:error
                                                          appName:_appName];
          [self _showInstallError:msg];
          return;
        }

      NSLog(@"OnDemand [OK] [Step 1/2] Download succeeded");
      [self _launchAfterInstall];
    });
  });
}

#pragma mark - Error Display

- (void)_showError:(NSString *)message
{
  NSLog(@"OnDemand: Error - %@", message);

  // Close the progress window before showing the error
  [_window orderOut:nil];

  // Show error in a standalone alert (avoids reusing same window views)
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:_appName ?: NSLocalizedString(@"Application", nil)];
  [alert setInformativeText:message];
  [alert addButtonWithTitle:NSLocalizedString(@"Cancel", nil)];
  [alert setAlertStyle:0]; // critical

  void (^showBlock)(void) = ^{
    [alert runModal];
    if (!_isTerminating)
      {
        _isTerminating = YES;
        [NSApp terminate:nil];
      }
  };

  if ([NSThread isMainThread])
    showBlock();
  else
    dispatch_sync(dispatch_get_main_queue(), showBlock);
}

- (void)quitClicked:(id)sender
{
  if (_isTerminating) return;
  _isTerminating = YES;
  [NSApp terminate:nil];
}

#pragma mark - Live Output from Backend

/// Parse a size suffix (MB, kB, B) from the given string and convert to bytes.
/// Assumes scanner has already scanned a double value at `rest`.
static double _sizeSuffixToBytes(NSString *rest, double val)
{
  if ([rest rangeOfString:@"MB"].location != NSNotFound ||
      [rest rangeOfString:@"MiB"].location != NSNotFound ||
      [rest rangeOfString:@"MB"].location != NSNotFound)
    return val * 1024.0 * 1024.0;
  if ([rest rangeOfString:@"kB"].location != NSNotFound ||
      [rest rangeOfString:@"KiB"].location != NSNotFound)
    return val * 1024.0;
  if ([rest rangeOfString:@"B"].location != NSNotFound)
    return val;
  return 0.0;
}

/// Try to parse "marker <number> <unit>" (unit after number).
static double _parseSizeAfter(NSString *line, NSString *marker)
{
  NSRange r = [line rangeOfString:marker];
  if (r.location == NSNotFound) return 0.0;
  NSString *rest = [line substringFromIndex:r.location + r.length];
  NSScanner *scanner = [NSScanner scannerWithString:rest];
  double val;
  if ([scanner scanDouble:&val])
    return _sizeSuffixToBytes(rest, val);
  return 0.0;
}

/// Try to parse "<number> <unit> marker" (unit before marker, e.g. "80 MB to be downloaded.").
static double _parseSizeBefore(NSString *line, NSString *marker)
{
  NSRange r = [line rangeOfString:marker];
  if (r.location == NSNotFound) return 0.0;
  NSString *before = [line substringToIndex:r.location];
  // Scan backwards: find the last number + unit before the marker
  NSScanner *scanner = [NSScanner scannerWithString:before];
  [scanner setCharactersToBeSkipped:nil];
  double val = 0.0;
  // Walk tokens from the end
  NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
  NSString *trimmed = [before stringByTrimmingCharactersInSet:ws];
  if ([trimmed length] == 0) return 0.0;
  // Split on whitespace, last two meaningful tokens should be number and unit
  NSArray *tokens = [trimmed componentsSeparatedByCharactersInSet:ws];
  tokens = [tokens filteredArrayUsingPredicate:
    [NSPredicate predicateWithFormat:@"length > 0"]];
  NSInteger count = [tokens count];
  if (count < 2) return 0.0;
  NSString *lastUnit = tokens[count - 1];
  NSString *lastNum  = tokens[count - 2];
  // Check that lastNum is actually a number
  NSScanner *numScan = [NSScanner scannerWithString:lastNum];
  if ([numScan scanDouble:&val])
    return _sizeSuffixToBytes(lastUnit, val);
  return 0.0;
}

- (void)installDidOutputLine:(NSString *)line
{
  if (!line) return;
  dispatch_async(dispatch_get_main_queue(), ^{
    if (_logController)
      [_logController appendLog:[line stringByAppendingString:@"\n"]];

    // ═══════════════════════════════════════════════════════════
    // 1. Total download size (first match across all backends)
    // ═══════════════════════════════════════════════════════════
    if (_totalDownloadBytes == 0.0)
      {
        // apt:   "Need to get X MB/kB of archives"
        double sz = _parseSizeAfter(line, @"Need to get ");
        if (sz == 0.0)
          // pacman: "Total Download Size:  X.XX MB"
          sz = _parseSizeAfter(line, @"Total Download Size: ");
        if (sz == 0.0)
          // pkg:   "X MB/kB to be downloaded."
          sz = _parseSizeBefore(line, @" to be downloaded.");
        if (sz > 0.0)
          _totalDownloadBytes = sz;
      }

    // ═══════════════════════════════════════════════════════════
    // 2. Download-phase progress
    // ═══════════════════════════════════════════════════════════

    // 2a. apt: parse "Get:N ... [X MB/kB]" → _downloadedBytes
    if (_totalDownloadBytes > 0.0)
      {
        NSRange r = [line rangeOfString:@"["];
        if (r.location != NSNotFound)
          {
            NSString *rest = [line substringFromIndex:r.location + 1];
            NSRange end = [rest rangeOfString:@"]"];
            if (end.location != NSNotFound)
              {
                NSString *sizeStr = [rest substringToIndex:end.location];
                NSScanner *scanner = [NSScanner scannerWithString:sizeStr];
                double val;
                if ([scanner scanDouble:&val])
                  {
                    double bytes = _sizeSuffixToBytes(sizeStr, val);
                    if (bytes > 0.0)
                      {
                        _downloadedBytes += bytes;
                        CGFloat p = MIN(_downloadedBytes / _totalDownloadBytes, 1.0);
                        [_progressBar setIndeterminate:NO];
                        [_progressBar setDoubleValue:0.05 + p * 0.7];
                        [_progressBar displayIfNeeded];
                      }
                  }
              }
          }
      }

    // 2b. pacman 6+: total progress bar "Total ( n/m)  ... [####] XX%"
    {
      NSRange r = [line rangeOfString:@"Total ("];
      if (r.location != NSNotFound)
        {
          // Find the last "%" in the line
          NSRange pct = [line rangeOfString:@"%" options:NSBackwardsSearch];
          if (pct.location != NSNotFound && pct.location > 2)
            {
              NSUInteger start = pct.location;
              while (start > 0 && isdigit([line characterAtIndex:start - 1]))
                start--;
              if (start < pct.location)
                {
                  CGFloat p = [[line substringWithRange:
                    NSMakeRange(start, pct.location - start)] floatValue] / 100.0;
                  if (p >= 0.0 && p <= 1.0)
                    {
                      [_progressBar setIndeterminate:NO];
                      [_progressBar setDoubleValue:0.05 + p * 0.7];
                      [_progressBar displayIfNeeded];
                    }
                }
            }
        }
    }

    // 2c. FreeBSD pkg: "Fetching <pkg>: XX%" - track each file's completion
    {
      NSString *fetchPrefix = @"Fetching ";
      if ([line hasPrefix:fetchPrefix])
        {
          NSRange pct = [line rangeOfString:@"%" options:NSBackwardsSearch];
          if (pct.location != NSNotFound && pct.location > 2)
            {
              NSUInteger start = pct.location;
              while (start > 0 && isdigit([line characterAtIndex:start - 1]))
                start--;
              if (start < pct.location)
                {
                  CGFloat filePct = [[line substringWithRange:
                    NSMakeRange(start, pct.location - start)] floatValue] / 100.0;
                  // When percentage drops, a new file started
                  if (_lastFetchPct >= 0.99 && filePct < 0.1)
                    _completedFetchFiles++;
                  _lastFetchPct = filePct;
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 3. Install-phase progress  (dpkg, pacman, pkg)
    // ═══════════════════════════════════════════════════════════

    // 3a. dpkg: "(Reading database ... 45%)"
    {
      NSRange r = [line rangeOfString:@"%"];
      if (r.location != NSNotFound && r.location > 0)
        {
          NSUInteger start = r.location;
          while (start > 0 && isdigit([line characterAtIndex:start - 1]))
            start--;
          if (start < r.location)
            {
              CGFloat pct = [[line substringWithRange:
                NSMakeRange(start, r.location - start)] floatValue] / 100.0;
              if (pct >= 0.0 && pct <= 1.0)
                {
                  [_progressBar setIndeterminate:NO];
                  [_progressBar setDoubleValue:0.75 + pct * 0.25];
                  [_progressBar displayIfNeeded];
                }
            }
        }
    }

    // 3b. pacman install: "(n/m) installing/checking..." and
    //     pkg install:     "[n/m] Installing/Extracting..."
    {
      // Try parentheses first: pacman "(n/m)"
      NSRange open = [line rangeOfString:@"("];
      NSRange close = [line rangeOfString:@")"];
      if (open.location != NSNotFound && close.location != NSNotFound &&
          close.location > open.location)
        {
          NSString *inner = [line substringWithRange:
            NSMakeRange(open.location + 1,
                        close.location - open.location - 1)];
          NSArray *parts = [inner componentsSeparatedByString:@"/"];
          if ([parts count] == 2)
            {
            CGFloat n = [parts[0] floatValue];
            CGFloat m = [parts[1] floatValue];
            if (n >= 1.0 && m >= n)
              {
                [_progressBar setIndeterminate:NO];
                [_progressBar setDoubleValue:0.75 + (n / m) * 0.25];
                [_progressBar displayIfNeeded];
              }
            }
        }

      // Try brackets: pkg "[n/m]"
      NSRange ob = [line rangeOfString:@"["];
      NSRange cb = [line rangeOfString:@"]"];
      if (ob.location != NSNotFound && cb.location != NSNotFound &&
          cb.location > ob.location)
        {
          NSString *inner = [line substringWithRange:
            NSMakeRange(ob.location + 1,
                        cb.location - ob.location - 1)];
          NSArray *parts = [inner componentsSeparatedByString:@"/"];
          if ([parts count] == 2)
            {
            CGFloat n = [parts[0] floatValue];
            CGFloat m = [parts[1] floatValue];
            if (n >= 1.0 && m >= n)
              {
                [_progressBar setIndeterminate:NO];
                [_progressBar setDoubleValue:0.75 + (n / m) * 0.25];
                [_progressBar displayIfNeeded];
              }
            }
        }

      // OpenBSD pkg_add -V: line containing "n/m" (bare fraction)
      {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSArray *toks = [trimmed componentsSeparatedByCharactersInSet:
          [NSCharacterSet characterSetWithCharactersInString:@" :"]];
        for (NSString *tok in toks)
          {
            NSArray *parts = [tok componentsSeparatedByString:@"/"];
            if ([parts count] == 2)
              {
                CGFloat n = [parts[0] floatValue];
                CGFloat m = [parts[1] floatValue];
                if (n >= 1.0 && m >= n && m <= 999)
                  {
                    [_progressBar setIndeterminate:NO];
                    [_progressBar setDoubleValue:0.75 + (n / m) * 0.25];
                    [_progressBar displayIfNeeded];
                  }
              }
          }
      }
    }
  });
}

#pragma mark - Installer Log

- (void)showLog:(id)sender
{
  if (!_logController) return;
  [[_logController window] makeKeyAndOrderFront:nil];
}

#pragma mark - About Dialog

- (void)showAbout:(id)sender
{
  [NSApp orderFrontStandardAboutPanel:sender];
}

#pragma mark - NSApplicationDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
  NSLog(@"OnDemand -> applicationDidFinishLaunching: showing download dialog");

  // Create log window controller
  _logController = [[ODLogWindowController alloc] init];

  // ── Set up main menu ──
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@""];

  /* Application Menu */
  NSString *appName = [[NSProcessInfo processInfo] processName];
  NSMenuItem *appMenuItem = [[NSMenuItem alloc] initWithTitle:appName
                                                       action:nil
                                                keyEquivalent:@""];
  [mainMenu addItem:appMenuItem];
  NSMenu *appMenu = [[NSMenu alloc] initWithTitle:appName];
  [appMenu addItemWithTitle:NSLocalizedString(@"About", nil)
                     action:@selector(showAbout:)
              keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:NSLocalizedString(@"Quit", nil)
                     action:@selector(terminate:)
              keyEquivalent:@"q"];
  [appMenuItem setSubmenu:appMenu];

  /* Edit Menu */
  NSMenuItem *editMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Edit", nil)
                                                        action:nil
                                                 keyEquivalent:@""];
  [mainMenu addItem:editMenuItem];
  NSMenu *editMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Edit", nil)];
  [editMenu addItemWithTitle:NSLocalizedString(@"Undo", nil) action:@selector(undo:) keyEquivalent:@"z"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Redo", nil) action:@selector(redo:) keyEquivalent:@"Z"];
  [editMenu addItem:[NSMenuItem separatorItem]];
  [editMenu addItemWithTitle:NSLocalizedString(@"Cut", nil) action:@selector(cut:) keyEquivalent:@"x"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Copy", nil) action:@selector(copy:) keyEquivalent:@"c"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Paste", nil) action:@selector(paste:) keyEquivalent:@"v"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Select All", nil) action:@selector(selectAll:) keyEquivalent:@"a"];
  [editMenuItem setSubmenu:editMenu];

  /* Window Menu */
  NSMenuItem *windowMenuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Window", nil)
                                                          action:nil
                                                   keyEquivalent:@""];
  [mainMenu addItem:windowMenuItem];
  NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Window", nil)];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", nil)
                        action:@selector(performMiniaturize:)
                 keyEquivalent:@"m"];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", nil)
                        action:@selector(performZoom:)
                 keyEquivalent:@""];
  [windowMenu addItem:[NSMenuItem separatorItem]];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Installer Log", nil)
                        action:@selector(showLog:)
                 keyEquivalent:@"l"];
  [windowMenu addItem:[NSMenuItem separatorItem]];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Bring All to Front", nil)
                        action:@selector(arrangeInFront:)
                 keyEquivalent:@""];
  [windowMenuItem setSubmenu:windowMenu];
  [NSApp setWindowsMenu:windowMenu];

  [NSApp setMainMenu:mainMenu];

  if (_isDirectInstall)
    {
      /* Direct install: ask for confirmation first, only then show progress */
      [self performDirectInstall];
    }
  else
    {
      [self showWindow];
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
  return YES;
}

@end
