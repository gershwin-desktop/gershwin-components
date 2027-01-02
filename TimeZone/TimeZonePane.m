/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TimeZonePane.h"
#import <sys/utsname.h>
#import "AppearanceMetrics.h"
#import "PaneL10n.h"
#import "SAWorldMap.h"
#import "TimeZoneRules.h"

static NSString * const ZoneInfoDirectory = @"/usr/share/zoneinfo";
static NSString * const ZoneTable = @"/usr/share/zoneinfo/zone.tab";
static NSString * const AdjtimeFile = @"/etc/adjtime";
static NSString * const WallClockFile = @"/etc/wall_cmos_clock";
static NSString * const ZoneKey = @"Local Time Zone";

static const CGFloat PaneWidth = 640;
static const CGFloat LabelWidth = 110;
static const CGFloat RowHeight = 22;
static const CGFloat ButtonWidth = 130;

@protocol TimeZoneClockService
- (oneway void)timeConfigDidChange;
@end

@interface TimeZone ()
- (void)mapPicked:(NSString *)name;
@end

@implementation TimeZone {
  NSArray *_zones;
  SAWorldMapView *_map;
  NSTextField *_zone;
  NSTextField *_country;
  NSTextField *_comment;
  NSButton *_set;
  NSButton *_utc;
  TZClockStorage _storage;
}

+ (BOOL)isCompatible
{
  BOOL directory = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath: ZoneInfoDirectory
                                              isDirectory: &directory] && directory;
}

+ (NSString *)compatibilityReason
{
  return PPLocalizedString(@"Date and Time needs the system's time zone database.");
}

- (NSString *)mainNibName
{
  return nil;
}

#pragma mark - The view

- (NSTextField *)textAt:(NSRect)frame editable:(BOOL)editable
{
  NSTextField *text = [[NSTextField alloc] initWithFrame: frame];
  [text setBezeled: editable];
  [text setDrawsBackground: editable];
  [text setEditable: editable];
  [text setSelectable: YES];
  [text setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [_mainView addSubview: text];
  return text;
}

/* A label and the field or text next to it, their middles aligned. */
- (NSTextField *)rowNamed:(NSString *)name at:(CGFloat)y editable:(BOOL)editable
{
  CGFloat line = ceil([METRICS_FONT_SYSTEM_REGULAR_13 defaultLineHeightForFont]);
  CGFloat textY = y + floor((RowHeight - line) / 2);
  NSTextField *label = [self textAt: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, textY, LabelWidth, line)
                           editable: NO];
  [label setSelectable: NO];
  [label setAlignment: NSRightTextAlignment];
  [label setStringValue: name];
  CGFloat x = NSMaxX([label frame]) + METRICS_SPACE_8;
  return [self textAt: NSMakeRect(x, editable ? y : textY,
                                  PaneWidth - METRICS_CONTENT_SIDE_MARGIN - x,
                                  editable ? METRICS_TEXT_INPUT_FIELD_HEIGHT : line)
             editable: editable];
}

- (NSView *)loadMainView
{
  if (_mainView != nil)
    {
      return _mainView;
    }
  struct utsname system;
  uname(&system);
  _storage = [TimeZoneRules clockStorageForSystem: [NSString stringWithUTF8String: system.sysname]];

  CGFloat mapWidth = PaneWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
  CGFloat mapHeight = [SAWorldMapView heightForWidth: mapWidth];
  CGFloat row = RowHeight + METRICS_SPACE_8;
  CGFloat note = ceil([METRICS_FONT_SYSTEM_REGULAR_11 defaultLineHeightForFont]);
  CGFloat height = METRICS_CONTENT_TOP_MARGIN + mapHeight + METRICS_SPACE_16 + 3 * row
    + METRICS_SPACE_8 + METRICS_RADIO_BUTTON_SIZE + METRICS_SPACE_8 + note
    + METRICS_CONTENT_BOTTOM_MARGIN;
  _mainView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, PaneWidth, height)];

  CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - mapHeight;
  _map = [[SAWorldMapView alloc] initWithFrame:
    NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y, mapWidth, mapHeight)];
  __weak TimeZone *pane = self;
  _map.picked = ^(NSDictionary *zone) {
    [pane mapPicked: [zone objectForKey: @"zone"]];
  };
  [_mainView addSubview: _map];
  y -= METRICS_SPACE_16 + RowHeight;
  _zone = [self rowNamed: PPLocalizedString(@"Zone:") at: y editable: YES];
  [_zone setDelegate: self];
  y -= row;
  _country = [self rowNamed: PPLocalizedString(@"Country code:") at: y editable: NO];
  y -= row;
  _comment = [self rowNamed: PPLocalizedString(@"Comment:") at: y editable: NO];

  CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;
  CGFloat x = NSMinX([_zone frame]);
  _set = [[NSButton alloc] initWithFrame:
    NSMakeRect(PaneWidth - METRICS_CONTENT_SIDE_MARGIN - ButtonWidth, bottom, ButtonWidth,
               METRICS_BUTTON_HEIGHT)];
  [_set setBezelStyle: NSRoundedBezelStyle];
  [_set setTitle: PPLocalizedString(@"Set Location")];
  [_set setTarget: self];
  [_set setAction: @selector(setLocation:)];
  [_mainView addSubview: _set];
  _utc = [[NSButton alloc] initWithFrame:
    NSMakeRect(x, bottom + note + METRICS_SPACE_8, NSMinX([_set frame]) - METRICS_SPACE_12 - x,
               METRICS_RADIO_BUTTON_SIZE)];
  [_utc setButtonType: NSSwitchButton];
  [_utc setTitle: PPLocalizedString(@"Hardware clock is in UTC")];
  [_utc setTarget: self];
  [_utc setAction: @selector(toggleUTC:)];
  [_mainView addSubview: _utc];
  NSTextField *hint = [self textAt: NSMakeRect(x, bottom, NSMinX([_set frame]) - METRICS_SPACE_12 - x,
                                               note)
                          editable: NO];
  [hint setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  if (_storage == TZClockStorageNone)
    {
      [_utc setEnabled: NO];
      [hint setStringValue: PPLocalizedString(@"This system does not support changing it here.")];
    }
  else if (_storage == TZClockStorageWallFile)
    {
      [hint setStringValue: PPLocalizedString(@"The change takes effect after a restart.")];
    }
  [self setInitialKeyView: _zone];
  [self readZones];
  return _mainView;
}

/* A zone as the map takes it. */
- (NSDictionary *)placeForZone:(TZZone *)zone
{
  return @{ @"zone": zone.name, @"country": zone.countryCode,
            @"latitude": @(zone.latitude), @"longitude": @(zone.longitude) };
}

- (void)readZones
{
  NSString *table = [NSString stringWithContentsOfFile: ZoneTable
                                              encoding: NSUTF8StringEncoding
                                                 error: NULL];
  _zones = table == nil ? nil : [TimeZoneRules zonesFromTable: table];
  NSMutableArray *places = [NSMutableArray array];
  for (TZZone *zone in _zones)
    {
      [places addObject: [self placeForZone: zone]];
    }
  _map.zones = places;
  [_set setEnabled: _zones != nil];
}

- (void)didSelect
{
  [super didSelect];
  if (_zones == nil)
    {
      [self showFailure: PPLocalizedString(@"The time zone could not be set.")
                 reason: [NSString stringWithFormat:
                   PPLocalizedString(@"The zone table %@ cannot be read."), ZoneTable]];
    }
  NSString *name = [[NSUserDefaults standardUserDefaults] stringForKey: ZoneKey];
  [_zone setStringValue: name ?: @""];
  [self showZone];
  [self showClock];
}

#pragma mark - What is shown

- (void)showZone
{
  TZZone *zone = [TimeZoneRules zoneNamed: [_zone stringValue] inZones: _zones];
  _map.selectedZone = zone ? [self placeForZone: zone] : nil;
  [_map setNeedsDisplay: YES];
  [_country setStringValue: zone.countryCode ?: @""];
  [_comment setStringValue: zone.comment ?: @""];
}

- (void)showClock
{
  BOOL utc = NO;
  if (_storage == TZClockStorageAdjtime)
    {
      /* A missing file means local time. */
      NSString *content = [NSString stringWithContentsOfFile: AdjtimeFile
                                                    encoding: NSUTF8StringEncoding
                                                       error: NULL];
      utc = content != nil && [TimeZoneRules adjtimeIsUTC: content];
    }
  else if (_storage == TZClockStorageWallFile)
    {
      utc = ![[NSFileManager defaultManager] fileExistsAtPath: WallClockFile];
    }
  [_utc setState: utc ? NSOnState : NSOffState];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
  (void)notification;
  [self showZone];
}

- (void)mapPicked:(NSString *)name
{
  [_zone setStringValue: name];
  [self showZone];
}

- (void)showFailure:(NSString *)title reason:(NSString *)reason
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText: title];
  [alert setInformativeText: reason];
  [alert runModal];
}

#pragma mark - Privileged changes

/* Returns nil on success, otherwise why it failed.  sudo asks for the
 * password through SUDO_ASKPASS, so its standard input is free for data. */
- (NSString *)runSudo:(NSArray *)arguments input:(NSString *)input
{
  NSString *sudo = [NSTask launchPathForTool: @"sudo"];
  if (sudo == nil)
    {
      return PPLocalizedString(@"The sudo program was not found.");
    }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath: sudo];
  [task setArguments: arguments];
  NSPipe *in = [NSPipe pipe];
  NSPipe *errors = [NSPipe pipe];
  [task setStandardInput: in];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: errors];
  @try
    {
      [task launch];
      /* A few bytes: they fit in the pipe whether or not they are read. */
      if (input != nil)
        {
          [[in fileHandleForWriting] writeData: [input dataUsingEncoding: NSUTF8StringEncoding]];
        }
      [[in fileHandleForWriting] closeFile];
    }
  @catch (NSException *exception)
    {
      return [exception reason];
    }
  NSData *output = [[errors fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if ([task terminationStatus] == 0)
    {
      return nil;
    }
  return [[NSString alloc] initWithData: output encoding: NSUTF8StringEncoding] ?: @"";
}

- (void)tellClock
{
  id clock = [NSConnection rootProxyForConnectionWithRegisteredName: @"org.gnustep.ClockExtraService"
                                                               host: nil];
  if (clock == nil)
    {
      return;
    }
  [clock setProtocolForProxy: @protocol(TimeZoneClockService)];
  @try
    {
      [(id<TimeZoneClockService>)clock timeConfigDidChange];
    }
  @catch (NSException *exception)
    {
      /* The change is made; a clock that went away reads it when it starts. */
      NSLog(@"TimeZone: the clock was not told: %@", exception);
    }
}

- (void)setBusy:(BOOL)busy
{
  /* Waiting for sudo runs the run loop, so a second click must find nothing. */
  [_set setEnabled: !busy && _zones != nil];
  [_utc setEnabled: !busy && _storage != TZClockStorageNone];
}

- (void)setLocation:(id)sender
{
  (void)sender;
  NSString *name = [_zone stringValue];
  if ([name length] == 0)
    {
      return;
    }
  NSString *title = PPLocalizedString(@"The time zone could not be set.");
  if ([TimeZoneRules zoneNamed: name inZones: _zones] == nil)
    {
      [self showFailure: title reason: [NSString stringWithFormat:
        PPLocalizedString(@"%@ is not a time zone of the system's zone table."), name]];
      return;
    }
  NSString *file = [ZoneInfoDirectory stringByAppendingPathComponent: name];
  if (![[NSFileManager defaultManager] fileExistsAtPath: file])
    {
      [self showFailure: title reason: [NSString stringWithFormat:
        PPLocalizedString(@"The zone file %@ is missing."), file]];
      return;
    }
  [self setBusy: YES];
  NSString *failure = [self runSudo: [TimeZoneRules sudoArgumentsForZone: name] input: nil];
  [self setBusy: NO];
  if (failure != nil)
    {
      [self showFailure: title reason: failure];
      return;
    }
  /* Written only now, so the setting never names a zone the system lacks. */
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults synchronize];
  NSMutableDictionary *global = [NSMutableDictionary dictionaryWithDictionary:
    [defaults persistentDomainForName: NSGlobalDomain]];
  [global setObject: name forKey: ZoneKey];
  [defaults setPersistentDomain: global forName: NSGlobalDomain];
  [defaults synchronize];
  [self tellClock];
}

- (void)toggleUTC:(id)sender
{
  (void)sender;
  BOOL utc = [_utc state] == NSOnState;
  NSString *input = _storage == TZClockStorageAdjtime
    ? [TimeZoneRules adjtimeContentForUTC: utc] : nil;
  [self setBusy: YES];
  NSString *failure = [self runSudo: [TimeZoneRules sudoArgumentsForUTC: utc storage: _storage]
                              input: input];
  [self setBusy: NO];
  /* The box shows what the system says, also after a failure. */
  [self showClock];
  if (failure != nil)
    {
      [self showFailure: PPLocalizedString(@"The hardware clock setting could not be changed.")
                 reason: failure];
      return;
    }
  [self tellClock];
}

@end
