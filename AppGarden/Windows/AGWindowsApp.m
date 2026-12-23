/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGWindowsApp.h"
#import "AGAuthor.h"
#import "AGWindowsIcons.h"

NSString *const AGWindowsCategory = @"Windows";

@implementation AGWindowsApp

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
  return [[self icon] URL];
}

- (NSData *)pictureInIconData:(NSData *)data
{
  return [[self icon] pictureInData:data];
}

- (void)takeDescription:(NSString *)description license:(NSString *)license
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
}

@end
