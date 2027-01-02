/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DefaultsRules.h"

@implementation DefaultsGlobalStore

- (id)effectiveValueForKey:(NSString *)key
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  /* Another program may have written since. */
  [defaults synchronize];
  return [defaults objectForKey: key];
}

/* The whole domain is replaced so that every other key in it stays. */
- (void)changeGlobalDomain:(void (^)(NSMutableDictionary *domain))change
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults synchronize];
  NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
    [defaults persistentDomainForName: NSGlobalDomain]];
  change(domain);
  [defaults setPersistentDomain: domain forName: NSGlobalDomain];
  [defaults synchronize];
}

- (void)setGlobalValue:(id)value forKey:(NSString *)key
{
  [self changeGlobalDomain: ^(NSMutableDictionary *domain) {
    [domain setObject: value forKey: key];
  }];
}

- (void)removeGlobalValueForKey:(NSString *)key
{
  [self changeGlobalDomain: ^(NSMutableDictionary *domain) {
    [domain removeObjectForKey: key];
  }];
}

@end

@implementation DefaultsEntry

- (instancetype)initWithKey:(NSString *)key category:(NSString *)category type:(DefaultsType)type
                   standard:(id)standard choices:(NSArray *)choices summary:(NSString *)summary
{
  self = [super init];
  if (self != nil)
    {
      _key = [key copy];
      _category = [category copy];
      _type = type;
      _paneDefault = standard;
      _choices = [choices copy];
      _summary = [summary copy];
    }
  return self;
}

+ (DefaultsEntry *)entry:(NSString *)key category:(NSString *)category type:(DefaultsType)type
                standard:(id)standard choices:(NSArray *)choices summary:(NSString *)summary
{
  return [[DefaultsEntry alloc] initWithKey: key category: category type: type
                                   standard: standard choices: choices summary: summary];
}

/* Kept in key order, the order of the list. */
+ (NSArray *)allEntries
{
  static NSArray *entries = nil;
  if (entries == nil)
    {
      entries = @[
    [self entry: @"GSAbortKey" category: @"gui" type: DefaultsTypeString standard: @"Control-g"
        choices: nil
        summary: @"Keystroke that cancels an action in text fields."],
    [self entry: @"GSAllowWindowsOverIcons" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Let windows cover application and miniature window icons."],
    [self entry: @"GSAppKitUserBundles" category: @"gui" type: DefaultsTypeArray standard: @[]
        choices: nil
        summary: @"Bundles that every application loads at start."],
    [self entry: @"GSAppOwnsMiniwindow" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"The application, not the window manager, draws miniaturized windows."],
    [self entry: @"GSBackHandlesWindowDecorations" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"The GNUstep back end draws title bars and borders."],
    [self entry: @"GSBackUsesNativeTaskbar" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"List windows in the taskbar of the system."],
    [self entry: @"GSBackend" category: @"back" type: DefaultsTypeString standard: @""
        choices: nil
        summary: @"Name of the back end bundle to load; empty loads the standard one."],
    [self entry: @"GSBrowserCellFontify" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Draw the entries of column browsers in a font that tells folders from files."],
    [self entry: @"GSFontAntiAlias" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"Smooth the edges of text."],
    [self entry: @"GSFontMask" category: @"back" type: DefaultsTypeString standard: @"*"
        choices: nil
        summary: @"Pattern that limits which fonts are listed."],
    [self entry: @"GSInsertControlKeystrokes" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Insert control characters typed into text instead of ignoring them."],
    [self entry: @"GSKeyBindingsFiles" category: @"gui" type: DefaultsTypeArray standard: @[]
        choices: nil
        summary: @"Additional key binding files, read in this order."],
    [self entry: @"GSOldClipboard" category: @"back" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Exchange the clipboard the old way, without a clipboard manager protocol."],
    [self entry: @"GSQuoteKey" category: @"gui" type: DefaultsTypeString standard: @"Control-q"
        choices: nil
        summary: @"Keystroke that inserts the next key literally."],
    [self entry: @"GSSavePanelShowProgress" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Show a progress indicator in open and save panels while a folder is read."],
    [self entry: @"GSStickyAppIcons" category: @"back" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Show application icons on all workspaces."],
    [self entry: @"GSStickyMiniWindows" category: @"back" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Show miniaturized windows on all workspaces."],
    [self entry: @"GSSuppressAppIcon" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Do not show an icon window for running applications."],
    [self entry: @"GSUseFreedesktopThumbnails" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Use the thumbnail cache shared with other desktops for file icons."],
    [self entry: @"GSUseGhostResize" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Show only an outline while a split view divider is dragged."],
    [self entry: @"GSUseIconManager" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Hand icons to a separate icon manager."],
    [self entry: @"GSWorkspaceApplication" category: @"gui" type: DefaultsTypeString standard: @"GWorkspace"
        choices: nil
        summary: @"Application that manages files and starts programs."],
    [self entry: @"GSXEnableFontSet" category: @"back" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Load X font sets so that input methods can show their text."],
    [self entry: @"GSXIMInputMethodStyle" category: @"back" type: DefaultsTypeList standard: @"RootWindow"
        choices: @[ @"RootWindow", @"OffTheSpot", @"OverTheSpot", @"OnTheSpot" ]
        summary: @"Where an input method shows text that is being composed."],
    [self entry: @"GraphicCompositing" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"Composite images with transparency."],
    [self entry: @"NSColorsPerChannel" category: @"back" type: DefaultsTypeNumber standard: @256
        choices: nil
        summary: @"Color levels per channel on displays with a color map."],
    [self entry: @"NSDefaultVisual" category: @"back" type: DefaultsTypeNumber standard: @0
        choices: nil
        summary: @"Identifier of the X visual to use; 0 selects it automatically."],
    [self entry: @"NSHost" category: @"gui" type: DefaultsTypeString standard: @""
        choices: nil
        summary: @"Host on which applications register their services."],
    [self entry: @"NSInterfaceStyleDefault" category: @"gui" type: DefaultsTypeList standard: @"NSNextStepInterfaceStyle"
        choices: @[ @"NSNextStepInterfaceStyle", @"NSWindows95InterfaceStyle", @"NSMacintoshInterfaceStyle", @"GSWindowMakerInterfaceStyle" ]
        summary: @"Look and behavior that applications follow."],
    [self entry: @"NSMaximumRecentDocumentCount" category: @"gui" type: DefaultsTypeNumber standard: @5
        choices: nil
        summary: @"Number of entries in the recent documents menu."],
    [self entry: @"NSMeasurementUnit" category: @"gui" type: DefaultsTypeString standard: @"Centimeters"
        choices: nil
        summary: @"Unit of rulers and page measurements."],
    [self entry: @"NSMenuInterfaceStyle" category: @"gui" type: DefaultsTypeList standard: @"NSNextStepInterfaceStyle"
        choices: @[ @"NSNextStepInterfaceStyle", @"NSWindows95InterfaceStyle", @"NSMacintoshInterfaceStyle" ]
        summary: @"Where and how menus appear."],
    [self entry: @"NSPreviewApp" category: @"gui" type: DefaultsTypeString standard: @"gv"
        choices: nil
        summary: @"Program that shows print previews."],
    [self entry: @"NSUseRunningCopy" category: @"gui" type: DefaultsTypeBool standard: @0
        choices: nil
        summary: @"Opening an application that already runs uses that instance."],
    [self entry: @"UseWindowMakerIcons" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"Use the icon conventions of Window Maker."],
    [self entry: @"XGPS-Shm" category: @"back" type: DefaultsTypeBool standard: @1
        choices: nil
        summary: @"Transfer images to the X server through shared memory."],
      ];
    }
  return entries;
}

+ (NSArray *)entriesMatching:(NSString *)search
{
  if ([search length] == 0)
    {
      return [self allEntries];
    }
  NSMutableArray *found = [NSMutableArray array];
  for (DefaultsEntry *entry in [self allEntries])
    {
      if ([entry.key rangeOfString: search options: NSCaseInsensitiveSearch].location != NSNotFound)
        {
          [found addObject: entry];
        }
    }
  return found;
}

+ (DefaultsEntry *)entryForKey:(NSString *)key
{
  for (DefaultsEntry *entry in [self allEntries])
    {
      if ([entry.key isEqualToString: key])
        {
          return entry;
        }
    }
  return nil;
}

+ (BOOL)canAddItem:(NSString *)item toItems:(NSArray *)items
{
  return [item length] > 0 && ![items containsObject: item];
}

static NSNumber *IntegerFromString(NSString *text)
{
  NSScanner *scanner = [NSScanner scannerWithString: text];
  NSInteger number = 0;
  if (![scanner scanInteger: &number] || ![scanner isAtEnd])
    {
      return nil;
    }
  return [NSNumber numberWithInteger: number];
}

- (id)shownValueForStored:(id)stored
{
  if (stored == nil)
    {
      return _paneDefault;
    }
  switch (_type)
    {
      case DefaultsTypeBool:
        if (![stored respondsToSelector: @selector(boolValue)])
          {
            return nil;
          }
        return [stored boolValue] ? @1 : @0;
      case DefaultsTypeNumber:
        if ([stored isKindOfClass: [NSNumber class]])
          {
            return [NSNumber numberWithInteger: [stored integerValue]];
          }
        return [stored isKindOfClass: [NSString class]] ? IntegerFromString(stored) : nil;
      case DefaultsTypeArray:
        if (![stored isKindOfClass: [NSArray class]])
          {
            return nil;
          }
        for (id item in stored)
          {
            if (![item isKindOfClass: [NSString class]])
              {
                return nil;
              }
          }
        return stored;
      case DefaultsTypeString:
      case DefaultsTypeList:
        return [stored isKindOfClass: [NSString class]] ? stored : nil;
    }
  return nil;
}

- (id)valueFromText:(NSString *)text
{
  if (_type != DefaultsTypeNumber)
    {
      return [text copy];
    }
  NSString *trimmed = [text stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceCharacterSet]];
  return [trimmed length] == 0 ? _paneDefault : IntegerFromString(trimmed);
}

/* Removing the user's key can uncover a value set for all users, so what is
 * seen after removing decides whether the key has to be written after all. */
- (void)writeValue:(id)value toStore:(id<DefaultsStore>)store
{
  [store removeGlobalValueForKey: _key];
  if (![[self shownValueForStored: [store effectiveValueForKey: _key]] isEqual: value])
    {
      [store setGlobalValue: value forKey: _key];
    }
}

@end
