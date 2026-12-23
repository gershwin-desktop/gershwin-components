/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGWindowsCatalog.h"
#import "AGWindowsApp.h"
#import "AGWindowsIcons.h"
#import "AGCatalog.h"
#import "AGCategoryNames.h"
#import "BTBundleKeys.h"
#import "BTCatalogStore.h"
#import "BTListNames.h"
#import "BTDownload.h"
#import "BTProgramDescriptions.h"
#import "BTSizeLookup.h"
#import "BTTestedPrograms.h"

/* After the categories of the catalog itself, before "Unknown". */
static const NSInteger AGWindowsCategoryOrder = 260;
static const NSTimeInterval AGWindowsListMaxAge = 6.0 * 3600.0;

/* Both are kept: a set turned around takes 140 KB, for each of 17000 names. */
static NSCharacterSet *AGPunctuation = nil;
static NSSet<NSString *> *AGOpenTags = nil;

/* "Beekeeper_Studio", "beekeeper-studio" and "Beekeeper Studio" are one name. */
static NSString *AGPlainName(NSString *name)
{
  return [[[name lowercaseString] componentsSeparatedByCharactersInSet:AGPunctuation]
             componentsJoinedByString:@""];
}

static NSString *AGOwnedName(NSString *owner, NSString *name)
{
  return [NSString stringWithFormat:@"%@/%@", AGPlainName(owner), AGPlainName(name)];
}

static BOOL AGIsTaggedOpenSource(BTCatalogEntry *entry)
{
  for (NSString *tag in [entry tags])
    {
      if ([AGOpenTags containsObject:tag])
        {
          return YES;
        }
    }
  return NO;
}

@interface AGWindowsCatalog () <BTProgramDescriptionsDelegate, BTSizeLookupDelegate>
@end

@implementation AGWindowsCatalog
{
  NSString *_bottlerPath;
  NSString *_applicationsFolder;
  BTCatalogStore *_store;
  NSString *_descriptionsPath;
  AGWindowsIcons *_icons;

  /* Set by the thread that reads the list. */
  BTProgramDescriptions *_descriptions;
  BTCatalog *_list;

  /* The list of icons was asked for since the programs were read. */
  BOOL _didRefreshIcons;

  /* Those whose details are wished for, by identifier; main thread. */
  NSDictionary<NSString *, AGWindowsApp *> *_wished;

  /* Paths by identifier in lower case, since Bottler finds a program whatever
     the case it was asked in, as of this date of the folder. */
  NSDictionary<NSString *, NSString *> *_installed;
  NSDate *_installedDate;
  /* What Bottler made, with or without an origin in the list, by path. */
  NSDictionary<NSString *, AGWindowsApp *> *_made;

  BTSizeLookup *_sizes;
  AGWindowsApp *_sizedApp;
}

+ (void)initialize
{
  if (self == [AGWindowsCatalog class])
    {
      AGPunctuation = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
      AGOpenTags = [NSSet setWithObjects:@"foss", @"floss", @"oss", @"libre", @"open-source",
                                         @"opensource", @"open source", @"open-source-project",
                                         @"free-software", @"freesoftware",
                                         @"free-and-open-source", nil];
    }
}

- (instancetype)initWithBottlerPath:(NSString *)bottlerPath
                     cacheDirectory:(NSString *)cacheDirectory
                 applicationsFolder:(NSString *)applicationsFolder
{
  if (bottlerPath == nil)
    {
      return nil;
    }
  self = [super init];
  if (self != nil)
    {
      [AGCategoryNames addCategory:AGWindowsCategory order:AGWindowsCategoryOrder iconName:@"windows"];
      _bottlerPath = [bottlerPath copy];
      _store = [[BTCatalogStore alloc] initWithDirectory:
          (cacheDirectory != nil) ? cacheDirectory : [BTCatalogStore defaultDirectory]];
      _descriptionsPath = (cacheDirectory != nil)
          ? [cacheDirectory stringByAppendingPathComponent:
                [[BTProgramDescriptions defaultPath] lastPathComponent]]
          : [BTProgramDescriptions defaultPath];
      _icons = [[AGWindowsIcons alloc]
          initWithPath:[[_descriptionsPath stringByDeletingLastPathComponent]
                           stringByAppendingPathComponent:@"UniGetUI-Icons.json"]
             rulesPath:[[NSBundle mainBundle] pathForResource:@"WindowsIcons" ofType:@"plist"]];
      BTCatalogStore *store = _store;
      NSString *language = [BTProgramDescriptions defaultLanguage];
      _sizes = [[BTSizeLookup alloc] initWithFinder:^BTDownloadSize *(BTCatalogEntry *entry) {
        BTInstaller *installer = [[store manifestForEntry:entry error:NULL] bestInstallerForLanguage:language];
        long long size = (installer != nil)
            ? [BTDownload sizeOfURLString:[[installer URL] absoluteString]] : 0;
        return (size > 0) ? [[BTDownloadSize alloc] initWithProgram:size support:0 parts:0] : nil;
      }];
      [_sizes setDelegate:self];
      _applicationsFolder = (applicationsFolder != nil) ? [applicationsFolder copy]
          : [NSHomeDirectory() stringByAppendingPathComponent:BTApplicationsFolderName];
    }
  return self;
}

/* Only for the compiler's chain of initializers. */
- (instancetype)init
{
  return [self initWithBottlerPath:nil cacheDirectory:nil applicationsFolder:nil];
}

- (void)dealloc
{
  [_descriptions setDelegate:nil];
  [_sizes setDelegate:nil];
}

#pragma mark - The list

- (BOOL)refresh
{
  NSError *error = nil;
  BOOL isDone = [_store refreshWithError:&error];
  if (!isDone)
    {
      NSLog(@"The list of Windows programs could not be fetched: %@", [error localizedDescription]);
    }
  return isDone;
}

- (AGCatalog *)catalogByAddingProgramsToCatalog:(AGCatalog *)catalog
{
  NSError *error = nil;
  AGCatalog *all = [self catalogByAddingProgramsToCatalog:catalog error:&error];
  if (all == nil)
    {
      NSLog(@"Windows programs are not shown: %@", [error localizedDescription]);
    }
  return all;
}

- (void)addAppsToCatalog:(AGCatalog *)catalog
                isReload:(BOOL)isReload
              completion:(void (^)(AGCatalog *catalog))completion
{
  /* The stored list comes first, so that neither a slow nor a missing
     network keeps anything from being shown. */
  NSDate *shown = [_store catalogDate];
  completion((shown != nil) ? [self catalogByAddingProgramsToCatalog:catalog] : nil);

  /* A list that is only old is replaced for the next time: a page that
     changes while it is read is worse than the programs of this morning. */
  if ((isReload || [self isOld]) && [self refresh] && (isReload || shown == nil)
      && ![[_store catalogDate] isEqualToDate:shown])
    {
      AGCatalog *all = [self catalogByAddingProgramsToCatalog:catalog];
      if (all != nil)
        {
          completion(all);
        }
    }
}

- (BOOL)isStored
{
  return [_store catalogDate] != nil;
}

- (BOOL)isOld
{
  NSDate *date = [_store catalogDate];
  return date == nil || -[date timeIntervalSinceNow] > AGWindowsListMaxAge;
}

- (AGCatalog *)catalogByAddingProgramsToCatalog:(AGCatalog *)catalog error:(NSError **)error
{
  NSString *testedPath = [[NSBundle bundleWithPath:_bottlerPath] pathForResource:@"TestedPrograms"
                                                                         ofType:@"plist"];
  BTTestedPrograms *tested = [[BTTestedPrograms alloc] initWithPath:testedPath error:error];
  BTCatalog *list = (tested != nil) ? [_store catalogWithError:error] : nil;
  if (list == nil)
    {
      return nil;
    }

  BTProgramDescriptions *descriptions;
  @synchronized (self)
    {
      if (_descriptions == nil)
        {
          _descriptions = [[BTProgramDescriptions alloc] initWithStore:_store path:_descriptionsPath
                                       language:[BTProgramDescriptions defaultLanguage]];
        }
      descriptions = _descriptions;
    }
  [descriptions forgetFailures];
  /* Some may be unknown only because the network was not there. */
  [_sizes forgetSizes];
  [_icons readForIdentifiers:[[list programs] valueForKey:@"identifier"]];

  NSMutableSet<NSString *> *repositories = [NSMutableSet set];
  NSMutableSet<NSString *> *ownedNames = [NSMutableSet set];
  for (AGApp *app in [catalog apps])
    {
      @autoreleasepool
        {
          NSArray<NSString *> *parts = [[app githubRepo] componentsSeparatedByString:@"/"];
          if ([parts count] == 2)
            {
              NSString *owner = [parts objectAtIndex:0];
              [repositories addObject:[[app githubRepo] lowercaseString]];
              [ownedNames addObject:AGOwnedName(owner, [parts objectAtIndex:1])];
              [ownedNames addObject:AGOwnedName(owner, [app displayName])];
            }
        }
    }

  NSSet<NSString *> *failed = [NSSet setWithArray:[tested failedIdentifiers]];
  NSSet<NSString *> *working = [NSSet setWithArray:[tested workingIdentifiers]];
  BTListNames *names = [[BTListNames alloc] initWithEntries:[list programs]];
  NSMutableArray<AGApp *> *apps = [NSMutableArray arrayWithArray:[catalog apps]];
  for (BTCatalogEntry *entry in [list programs])
    {
      @autoreleasepool
        {
          NSString *identifier = [entry identifier];
          if ([failed containsObject:identifier])
            {
              continue;
            }
          NSRange dot = [identifier rangeOfString:@"."];
          NSString *maker = (dot.location != NSNotFound)
              ? [identifier substringToIndex:dot.location] : identifier;
          NSString *rest = (dot.location != NSNotFound)
              ? [identifier substringFromIndex:NSMaxRange(dot)] : @"";
          BOOL isNative = [ownedNames containsObject:AGOwnedName(maker, rest)]
              || [ownedNames containsObject:AGOwnedName(maker, [entry name])];
          for (NSString *repository in [descriptions repositoriesForEntry:entry])
            {
              isNative = isNative || [repositories containsObject:repository];
            }
          if (isNative)
            {
              continue;
            }

          NSMutableArray<NSString *> *keywords = [NSMutableArray arrayWithObject:identifier];
          if ([entry moniker] != nil)
            {
              [keywords addObject:[entry moniker]];
            }
          [keywords addObjectsFromArray:[entry tags]];
          AGWindowsApp *app = [[AGWindowsApp alloc]
              initWithIdentifier:identifier displayName:[names nameForEntry:entry] maker:maker
                         summary:[BTListNames hintForEntry:entry] keywords:keywords
                taggedOpenSource:AGIsTaggedOpenSource(entry)
                          tested:[working containsObject:identifier]];
          if (app != nil)
            {
              [app takeDescription:[descriptions descriptionForEntry:entry]
                           license:[descriptions licenseForEntry:entry]
                           details:[descriptions detailsForEntry:entry]];
              [app setIcon:[self iconForEntry:entry]];
              [apps addObject:app];
            }
        }
    }

  @synchronized (self)
    {
      _list = list;
      _didRefreshIcons = NO;
    }
  return [[AGCatalog alloc] initWithApps:apps fetchDate:[catalog fetchDate]];
}

#pragma mark - Installed applications

/* Within @synchronized. */
- (void)readInstalledApplications
{
  /* Every card asks, so the applications are only looked into again after
     one came or went, which changes the date of the folder. */
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDate *date = [[fm attributesOfItemAtPath:_applicationsFolder error:NULL] fileModificationDate];
  if (_installed != nil && (date == _installedDate || [date isEqualToDate:_installedDate]))
    {
      return;
    }
  NSMutableDictionary<NSString *, NSString *> *installed = [NSMutableDictionary dictionary];
  NSMutableDictionary<NSString *, AGWindowsApp *> *made = [NSMutableDictionary dictionary];
  for (NSString *name in [fm contentsOfDirectoryAtPath:_applicationsFolder error:NULL])
    {
      if (![[name pathExtension] isEqualToString:@"app"])
        {
          continue;
        }
      NSString *path = [_applicationsFolder stringByAppendingPathComponent:name];
      /* Not through NSBundle, which keeps what it read of an application
         that was replaced since. */
      NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
          [path stringByAppendingPathComponent:@"Resources/Info.plist"]];
      id origin = [info objectForKey:BTCatalogIdentifierKey];
      if ([origin isKindOfClass:[NSString class]])
        {
          [installed setObject:path forKey:[origin lowercaseString]];
        }
      AGWindowsApp *app = [[AGWindowsApp alloc] initWithInstalledPath:path info:info];
      if (app != nil)
        {
          [made setObject:app forKey:path];
        }
    }
  _installed = installed;
  _made = made;
  _installedDate = date;
}

- (NSString *)installedPathForApp:(AGApp *)app
{
  AGWindowsApp *program = (AGWindowsApp *)app;
  @synchronized (self)
    {
      [self readInstalledApplications];
      if ([program installedPath] != nil)
        {
          return ([_made objectForKey:[program installedPath]] != nil) ? [program installedPath] : nil;
        }
      return [_installed objectForKey:[[program identifier] lowercaseString]];
    }
}

- (NSArray<AGApp *> *)installedAppsInCatalog:(AGCatalog *)catalog
{
  NSDictionary<NSString *, NSString *> *installed;
  NSMutableDictionary<NSString *, AGWindowsApp *> *made;
  @synchronized (self)
    {
      [self readInstalledApplications];
      installed = _installed;
      made = [NSMutableDictionary dictionaryWithDictionary:_made];
    }
  NSMutableArray<AGApp *> *apps = [NSMutableArray array];
  for (AGApp *app in ([installed count] > 0) ? [catalog apps] : @[])
    {
      if (![app isKindOfClass:[AGWindowsApp class]])
        {
          continue;
        }
      NSString *path = [installed objectForKey:[[(AGWindowsApp *)app identifier] lowercaseString]];
      if (path != nil)
        {
          [apps addObject:app];
          [made removeObjectForKey:path];
        }
    }
  /* A program can also be from a file, or no longer in the list. */
  [apps addObjectsFromArray:[made allValues]];
  [apps sortUsingComparator:^NSComparisonResult(AGApp *a, AGApp *b) {
    return [[a displayName] localizedCaseInsensitiveCompare:[b displayName]];
  }];
  return apps;
}

#pragma mark - Icons

/* Nil until the manifest is known: its icon comes first, and one that is
   replaced by another a second later is worse than one that comes later. */
- (AGWindowsIcon *)iconForEntry:(BTCatalogEntry *)entry
{
  BTProgramDescriptions *descriptions;
  @synchronized (self)
    {
      descriptions = _descriptions;
    }
  if ([descriptions repositoriesForEntry:entry] == nil)
    {
      return nil;
    }
  return [_icons iconForIdentifier:[entry identifier]
                 manifestURLString:[descriptions iconURLStringForEntry:entry]
                            sha256:[descriptions iconSHA256ForEntry:entry]];
}

/* On a thread of its own, since it waits for the network. */
- (void)refreshIcons
{
  @autoreleasepool
    {
      if ([_icons refresh])
        {
          BTCatalog *list;
          @synchronized (self)
            {
              list = _list;
            }
          [_icons readForIdentifiers:[[list programs] valueForKey:@"identifier"]];
          [self performSelectorOnMainThread:@selector(showNewIcons) withObject:nil waitUntilDone:NO];
        }
    }
}

- (void)showNewIcons
{
  for (AGWindowsApp *app in [_wished allValues])
    {
      BTCatalogEntry *entry;
      @synchronized (self)
        {
          entry = [_list entryWithIdentifier:[app identifier]];
        }
      AGWindowsIcon *icon = ([app icon] == nil) ? [self iconForEntry:entry] : nil;
      if (icon != nil)
        {
          [app setIcon:icon];
          [[NSNotificationCenter defaultCenter] postNotificationName:AGAppDidGetDetailsNotification
                                                              object:app];
        }
    }
}

#pragma mark - Descriptions

- (void)wishForDetailsOfApps:(NSArray<AGApp *> *)apps
{
  BTProgramDescriptions *descriptions;
  NSMutableArray *entries = [NSMutableArray array];
  NSMutableDictionary<NSString *, AGWindowsApp *> *wished = [NSMutableDictionary dictionary];
  BOOL refreshesIcons;
  @synchronized (self)
    {
      descriptions = _descriptions;
      for (AGApp *app in apps)
        {
          if (![app isKindOfClass:[AGWindowsApp class]])
            {
              continue;
            }
          NSString *identifier = [(AGWindowsApp *)app identifier];
          BTCatalogEntry *entry = [_list entryWithIdentifier:identifier];
          if (entry != nil)
            {
              [entries addObject:entry];
              [wished setObject:(AGWindowsApp *)app forKey:[entry identifier]];
            }
        }
      refreshesIcons = [entries count] > 0 && !_didRefreshIcons;
      _didRefreshIcons = _didRefreshIcons || refreshesIcons;
    }
  _wished = wished;
  if (refreshesIcons)
    {
      [NSThread detachNewThreadSelector:@selector(refreshIcons) toTarget:self withObject:nil];
    }
  [descriptions setDelegate:self];
  [descriptions wishForEntries:entries];
  [self showNewIcons];
}

- (void)wishForDownloadSizeOfApp:(AGApp *)app
{
  BTCatalogEntry *entry = nil;
  if ([app isKindOfClass:[AGWindowsApp class]] && [(AGWindowsApp *)app identifier] != nil)
    {
      @synchronized (self)
        {
          entry = [_list entryWithIdentifier:[(AGWindowsApp *)app identifier]];
        }
    }
  _sizedApp = (entry != nil) ? (AGWindowsApp *)app : nil;
  [_sizes wishForEntry:entry];
  [self sizeLookupDidFindSize:_sizes];
}

- (void)sizeLookupDidFindSize:(BTSizeLookup *)lookup
{
  if (_sizedApp == nil)
    {
      return;
    }
  BTCatalogEntry *entry;
  @synchronized (self)
    {
      entry = [_list entryWithIdentifier:[_sizedApp identifier]];
    }
  long long size = [[lookup sizeForEntry:entry] program];
  if (size != 0 && size != [_sizedApp downloadSize])
    {
      [_sizedApp setDownloadSize:size];
      [[NSNotificationCenter defaultCenter] postNotificationName:AGAppDidGetDetailsNotification
                                                          object:_sizedApp];
    }
}

- (void)programDescriptions:(BTProgramDescriptions *)descriptions didGetEntry:(BTCatalogEntry *)entry
{
  AGWindowsApp *app = [_wished objectForKey:[entry identifier]];
  if (app == nil)
    {
      return;
    }
  [app takeDescription:[descriptions descriptionForEntry:entry]
               license:[descriptions licenseForEntry:entry]
               details:[descriptions detailsForEntry:entry]];
  [app setIcon:[self iconForEntry:entry]];
  [[NSNotificationCenter defaultCenter] postNotificationName:AGAppDidGetDetailsNotification object:app];
}

@end
