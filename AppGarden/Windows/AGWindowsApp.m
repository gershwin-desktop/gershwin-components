/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGWindowsApp.h"
#import "AGAuthor.h"
#import "AGWindowsIcons.h"
#import "BTBundleKeys.h"

NSString *const AGWindowsCategory = @"Windows";

/* The list is made by many; only an address of the web is opened. */
static NSURL *AGWebAddress(NSString *text)
{
  NSURL *url = (text != nil) ? [NSURL URLWithString:text] : nil;
  NSString *scheme = [[url scheme] lowercaseString];
  BOOL isWeb = [scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"];
  return (isWeb && [[url host] length] > 0) ? url : nil;
}

static NSString *AGSizeText(long long bytes)
{
  if (bytes < 0)
    {
      return NSLocalizedStringFromTable(@"Unknown", @"Windows", @"A download size");
    }
  if (bytes >= 1000000000)
    {
      return [NSString localizedStringWithFormat:
          NSLocalizedStringFromTable(@"%.1f GB", @"Windows", @"A download size"), (double)bytes / 1.0e9];
    }
  /* A small download is still one. */
  return [NSString stringWithFormat:NSLocalizedStringFromTable(@"%lld MB", @"Windows", @"A download size"),
      MAX(1LL, (bytes + 500000) / 1000000)];
}

/* As the user writes dates; the list has them as "2026-12-23". */
static NSString *AGDateText(NSString *listed)
{
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
  [formatter setDateFormat:@"yyyy-MM-dd"];
  NSDate *date = (listed != nil) ? [formatter dateFromString:listed] : nil;
  if (date == nil)
    {
      return nil;
    }
  NSDateFormatter *shown = [[NSDateFormatter alloc] init];
  [shown setDateStyle:NSDateFormatterLongStyle];
  [shown setTimeStyle:NSDateFormatterNoStyle];
  return [shown stringFromDate:date];
}

@implementation AGWindowsApp
{
  NSDictionary<NSString *, NSString *> *_details;
  NSURL *_ownIconURL;
}

@synthesize name = _name;
@synthesize displayName = _displayName;
@synthesize summary = _summary;
@synthesize descriptionText = _descriptionText;
@synthesize categories = _categories;
@synthesize authors = _authors;
@synthesize license = _license;
@synthesize links = _links;
@synthesize installingApplication = _installingApplication;
@synthesize installingArguments = _installingArguments;
@synthesize keywords = _keywords;

- (instancetype)initWithIdentifier:(NSString *)identifier
                       displayName:(NSString *)displayName
                             maker:(NSString *)maker
                           summary:(NSString *)summary
                          keywords:(NSArray<NSString *> *)keywords
                  taggedOpenSource:(BOOL)taggedOpenSource
                            tested:(BOOL)tested
{
  if ([identifier length] == 0 || [displayName length] == 0)
    {
      return nil;
    }
  self = [super init];
  if (self != nil)
    {
      _identifier = [identifier copy];
      _name = [@"windows:" stringByAppendingString:identifier];
      _displayName = [displayName copy];
      _summary = [summary copy];
      _keywords = [keywords copy];
      _taggedOpenSource = taggedOpenSource;
      _tested = tested;
      _categories = @[ AGWindowsCategory ];
      _authors = @[ [[AGAuthor alloc] initWithName:maker url:nil] ];
      _links = @[];
      _installingApplication = @"Bottler";
      _installingArguments = @[ @"-catalogBottleName", identifier, @"-autoInstallLaunch" ];
    }
  return self;
}

- (instancetype)initWithInstalledPath:(NSString *)path info:(NSDictionary *)info
{
  if (![[info objectForKey:BTProgramKey] isKindOfClass:[NSString class]])
    {
      return nil;
    }
  self = [super init];
  if (self != nil)
    {
      id name = [info objectForKey:@"ApplicationName"];
      id icon = [info objectForKey:@"NSIcon"];
      id version = [info objectForKey:@"NSApplicationVersion"];
      _installedPath = [path copy];
      _name = [@"windows-file:" stringByAppendingString:[path lastPathComponent]];
      _displayName = ([name isKindOfClass:[NSString class]] && [name length] > 0)
          ? [name copy] : [[path lastPathComponent] stringByDeletingPathExtension];
      if ([icon isKindOfClass:[NSString class]])
        {
          _ownIconURL = [NSURL fileURLWithPath:[[path stringByAppendingPathComponent:@"Resources"]
              stringByAppendingPathComponent:[icon lastPathComponent]]];
        }
      if ([version isKindOfClass:[NSString class]])
        {
          _details = @{ @"PackageVersion": version };
        }
      _keywords = @[];
      _categories = @[ AGWindowsCategory ];
      _authors = @[];
      _links = @[];
      _installingApplication = @"Bottler";
      _installingArguments = @[];
    }
  return self;
}

- (NSInteger)listGroup
{
  if (_taggedOpenSource)
    {
      return 3;
    }
  return _tested ? 1 : 2;
}

- (NSString *)sourceMarkIconName
{
  return @"windowsmark";
}

- (NSString *)sourceMark
{
  return AGWindowsCategory;
}

- (NSString *)installingToolTip
{
  return NSLocalizedStringFromTable(@"Installing. Bottler's window can cancel it.", @"Windows", @"");
}

- (NSString *)installationFailedTitle
{
  return NSLocalizedStringFromTable(@"Installation Failed", @"Windows", @"");
}

- (NSURL *)iconURL
{
  return (_ownIconURL != nil) ? _ownIconURL : [[self icon] URL];
}

- (NSData *)pictureInIconData:(NSData *)data
{
  return (_ownIconURL != nil) ? data : [[self icon] pictureInData:data];
}

- (void)takeDescription:(NSString *)description
                license:(NSString *)license
                details:(NSDictionary<NSString *, NSString *> *)details
{
  if ([description length] > 0)
    {
      _descriptionText = [description copy];
      _summary = [[AGApp summaryOfDescription:description] copy];
    }
  if ([license length] > 0)
    {
      _license = [license copy];
    }
  if (details == nil)
    {
      return;
    }
  _details = [details copy];
  if ([[details objectForKey:@"Description"] length] > 0)
    {
      _descriptionText = [[details objectForKey:@"Description"] copy];
    }
  if ([[details objectForKey:@"Publisher"] length] > 0)
    {
      _authors = @[ [[AGAuthor alloc] initWithName:[details objectForKey:@"Publisher"]
                                               url:AGWebAddress([details objectForKey:@"PublisherUrl"])] ];
    }
}

- (NSArray<NSArray *> *)furtherInformation
{
  NSMutableArray<NSArray *> *rows = [NSMutableArray array];
  if ([[_details objectForKey:@"PackageVersion"] length] > 0)
    {
      [rows addObject:@[ NSLocalizedStringFromTable(@"Version", @"Windows", @""),
                         [_details objectForKey:@"PackageVersion"] ]];
    }
  NSString *date = AGDateText([_details objectForKey:@"ReleaseDate"]);
  if (date != nil)
    {
      [rows addObject:@[ NSLocalizedStringFromTable(@"Released", @"Windows", @"Before a date"), date ]];
    }
  if (_downloadSize != 0)
    {
      [rows addObject:@[ NSLocalizedStringFromTable(@"Download size", @"Windows", @""),
                         AGSizeText(_downloadSize) ]];
    }
  NSArray<NSArray<NSString *> *> *links = @[
    @[ NSLocalizedStringFromTable(@"Website", @"Windows", @""), @"PackageUrl" ],
    @[ NSLocalizedStringFromTable(@"Release notes", @"Windows", @""), @"ReleaseNotesUrl" ],
    @[ NSLocalizedStringFromTable(@"Support", @"Windows", @"Where the maker helps"), @"PublisherSupportUrl" ],
    @[ NSLocalizedStringFromTable(@"License terms", @"Windows", @""), @"LicenseUrl" ],
    @[ NSLocalizedStringFromTable(@"Privacy policy", @"Windows", @""), @"PrivacyUrl" ] ];
  for (NSArray<NSString *> *link in links)
    {
      NSURL *url = AGWebAddress([_details objectForKey:[link objectAtIndex:1]]);
      if (url != nil)
        {
          [rows addObject:@[ [link objectAtIndex:0], [url host], url ]];
        }
    }
  return rows;
}

@end
