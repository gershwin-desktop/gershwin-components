/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// DRINextBSDOptionsStep.m
// Debian Runtime Installer - what the NextBSD setup downloads, and options
//

#import "DRINextBSDOptionsStep.h"
#import "DRINextBSDLinuxSetup.h"

// Measured on NextBSD 27 arm64 with Devuan Excalibur (2026-12), rounded up,
// disk including apt's package cache: the bootstrap, the sound packages,
// and firefox-esr with what it pulls in beyond them.
static const long long DRIBaseDownloadMB = 170;
static const long long DRIBaseDiskMB = 850;
static const long long DRISoundDownloadMB = 30;
static const long long DRISoundDiskMB = 120;
static const long long DRIFirefoxDownloadMB = 75;
static const long long DRIFirefoxDiskMB = 400;

@interface DRINextBSDOptionsStep ()
- (void)updateSummary;
- (long long)requiredMB;
@end

@implementation DRINextBSDOptionsStep

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      NSString *error = nil;
      _rootPath = [[DRINextBSDLinuxSetup linuxRootPathWithError:&error] copy];
      _rootError = [error copy];
      _hasRoot = (_rootPath != nil && [DRINextBSDLinuxSetup hasLinuxRootAtPath:_rootPath]);
    }
  return self;
}

- (void)dealloc
{
  [_rootPath release];
  [_rootError release];
  [_stepView release];
  [_summary release];
  [_firefoxCheckbox release];
  [super dealloc];
}

- (NSString *)stepTitle
{
  return NSLocalizedString(@"Linux Programs", @"");
}

- (NSString *)stepDescription
{
  return NSLocalizedString(@"What will be downloaded and installed", @"");
}

- (NSView *)stepView
{
  if (_stepView == nil)
    {
      // Same card size and 12 pt margins as the installation step.
      _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 354, 204)];

      _firefoxCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(12, 12, 330, 18)];
      [_firefoxCheckbox setButtonType:NSSwitchButton];
      [_firefoxCheckbox setTitle:[NSString stringWithFormat:
        NSLocalizedString(@"Also install Firefox (%lld MB download)", @""),
        DRIFirefoxDownloadMB]];
      [_firefoxCheckbox setState:NSOnState];
      [_firefoxCheckbox setTarget:self];
      [_firefoxCheckbox setAction:@selector(firefoxToggled:)];
      [_stepView addSubview:_firefoxCheckbox];

      _summary = [[NSTextField alloc] initWithFrame:NSMakeRect(12, 42, 330, 150)];
      [_summary setBezeled:NO];
      [_summary setDrawsBackground:NO];
      [_summary setEditable:NO];
      [_summary setSelectable:NO];
      [[_summary cell] setWraps:YES];
      [_summary setFont:[NSFont systemFontOfSize:11]];
      [_stepView addSubview:_summary];

      [self updateSummary];
    }
  return _stepView;
}

- (void)firefoxToggled:(id)sender
{
  id controller = [[_stepView window] windowController];

  [self updateSummary];
  // Whether there is room depends on the checkbox, so Continue may change.
  if ([controller respondsToSelector:@selector(updateNavigationButtons)])
    {
      [controller updateNavigationButtons];
    }
}

- (long long)requiredMB
{
  long long mb = DRISoundDiskMB + (_hasRoot ? 0 : DRIBaseDiskMB);

  if ([self installsFirefox])
    {
      mb += DRIFirefoxDiskMB;
    }
  return mb;
}

- (void)updateSummary
{
  NSMutableString *text = [NSMutableString string];

  if (_rootPath == nil)
    {
      [_summary setStringValue:_rootError];
      return;
    }

  long long freeMB = [DRINextBSDLinuxSetup freeBytesForPath:_rootPath] / 1000000;
  long long downloadMB = DRISoundDownloadMB + (_hasRoot ? 0 : DRIBaseDownloadMB);
  if ([self installsFirefox])
    {
      downloadMB += DRIFirefoxDownloadMB;
    }

  if (_hasRoot)
    {
      [text appendFormat:NSLocalizedString(@"NextBSD's Linux root at %@ is already there "
                                           @"and is kept as it is.", @""), _rootPath];
    }
  else
    {
      [text appendFormat:NSLocalizedString(@"nextbsd-linux-bootstrap builds a Devuan 6 "
                                           @"(Excalibur) Linux root at %@, downloaded from "
                                           @"deb.devuan.org.", @""), _rootPath];
    }
  [text appendString:@"\n\n"];
  [text appendString:NSLocalizedString(@"Linux programs then play sound through the current "
                                       @"output (ALSA to /dev/dsp; apulse for PulseAudio-only "
                                       @"programs).", @"")];
  [text appendString:@"\n\n"];
  [text appendFormat:NSLocalizedString(@"Download: about %lld MB. Disk space needed: about "
                                       @"%lld MB, %lld MB free.", @""),
    downloadMB, [self requiredMB], freeMB];
  if (freeMB < [self requiredMB])
    {
      [text appendString:@"\n\n"];
      [text appendString:NSLocalizedString(@"There is not enough free disk space.", @"")];
    }
  [_summary setStringValue:text];
}

- (BOOL)canContinue
{
  if (_rootPath == nil)
    {
      return NO;
    }
  return [DRINextBSDLinuxSetup freeBytesForPath:_rootPath] / 1000000 >= [self requiredMB];
}

- (BOOL)canGoBack
{
  return YES;
}

- (void)stepWillAppear
{
  [self updateSummary];
}

- (NSString *)rootPath
{
  return _rootPath;
}

- (BOOL)installsFirefox
{
  return [_firefoxCheckbox state] == NSOnState;
}

@end
