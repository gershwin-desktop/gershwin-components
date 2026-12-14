/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "MenuControllerPrefPane.h"
#import "AppearanceMetrics.h"

/* Keep in step with GSMenuExtrasChangedNotification in Menu. */
static NSString *const kExtrasChangedNotification =
    @"io.github.gershwin-desktop.Menu.ExtrasChanged";
/* Menu keeps its settings under its bundle identifier, not its name; the
   pane read and wrote a "Menu" domain that Menu itself never looked at. */
static NSString *const kMenuAppBundleID = @"io.github.gershwin-desktop.Menu";
static NSString *const kEnabledKey = @"GSMenuExtraEnabled";
static NSString *const kOrderKey = @"GSMenuExtraOrder";
/* Read by the Eau theme in every application, hence the global domain. */
static NSString *const kBlinkKey = @"EauMenuItemBlink";

@implementation MenuControllerPrefPane

- (id)init
{
    self = [super init];
    if (self) {
        _extras = [[NSMutableArray alloc] init];
        _enabledMap = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_mainView release];
    [_blinkCheckbox release];
    [_extras release];
    [_enabledMap release];
    [super dealloc];
}

#pragma mark - Scanning

- (NSArray *)scanForExtras
{
    NSMutableArray *searchPaths = [NSMutableArray array];
    [searchPaths addObject:@"/System/Library/MenuExtras"];
    [searchPaths addObject:@"/System/Library/Menu/StatusItems"];
    [searchPaths addObject:@"/Library/MenuExtras"];
    [searchPaths addObject:@"/Library/Menu/StatusItems"];

    NSString *userLib = [NSSearchPathForDirectoriesInDomains(
        NSLibraryDirectory, NSUserDomainMask, YES) firstObject];
    if (userLib) {
        [searchPaths addObject:[userLib stringByAppendingPathComponent:@"MenuExtras"]];
        [searchPaths addObject:[userLib stringByAppendingPathComponent:@"Menu/StatusItems"]];
    }
    return [[self class] extrasInDirectories:searchPaths];
}

+ (NSArray *)extrasInDirectories:(NSArray *)searchPaths
{
    NSMutableDictionary *extrasById = [NSMutableDictionary dictionary];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSString *searchPath in searchPaths) {
        NSArray *contents = [fm contentsOfDirectoryAtPath:searchPath error:NULL];
        for (NSString *item in contents) {
            NSString *fullPath = [searchPath stringByAppendingPathComponent:item];
            BOOL isDir = NO;
            if (![fm fileExistsAtPath:fullPath isDirectory:&isDir] || !isDir) continue;

            NSString *ext = [[fullPath pathExtension] lowercaseString];
            if (![ext isEqualToString:@"gsmenuextra"] && ![ext isEqualToString:@"bundle"]) continue;

            /* NSBundle reads Info-gnustep.plist, which is what the extras
               install; looking only for Info.plist found none of them, so
               the list fell back to a fixed set that lacked Media and
               Notifications, and saving it switched those two off. */
            NSDictionary *info = [[NSBundle bundleWithPath:fullPath] infoDictionary];
            if ([info count] == 0) continue;

            NSString *identifier = [info objectForKey:@"CFBundleIdentifier"];
            if (!identifier) {
                identifier = [[fullPath lastPathComponent] stringByDeletingPathExtension];
            }

            NSString *displayName = [info objectForKey:@"CFBundleDisplayName"];
            if (!displayName) {
                displayName = [info objectForKey:@"CFBundleName"];
            }
            if (!displayName) {
                displayName = [[fullPath lastPathComponent] stringByDeletingPathExtension];
            }

            if ([extrasById objectForKey:identifier]) continue;

            NSNumber *prio = [info objectForKey:@"GSMenuExtraPriority"];
            NSInteger priority = prio ? [prio integerValue] : 100;

            [extrasById setObject:[NSDictionary dictionaryWithObjectsAndKeys:
                identifier, @"identifier",
                displayName, @"name",
                [NSNumber numberWithInteger:priority], @"priority", nil]
                          forKey:identifier];
        }
    }

    NSArray *sorted = [[extrasById allValues] sortedArrayUsingComparator:
        ^NSComparisonResult(id a, id b) {
            NSInteger pa = [[a objectForKey:@"priority"] integerValue];
            NSInteger pb = [[b objectForKey:@"priority"] integerValue];
            if (pa > pb) return NSOrderedAscending;
            if (pa < pb) return NSOrderedDescending;
            return [[a objectForKey:@"name"] compare:[b objectForKey:@"name"]];
        }];

    return sorted;
}

#pragma mark - Defaults

- (void)readEnabledState
{
    NSDictionary *domain = [[NSUserDefaults standardUserDefaults]
        persistentDomainForName:kMenuAppBundleID];
    [_enabledMap setDictionary:[[self class] enabledMapForSaved:[domain objectForKey:kEnabledKey]
                                                          extras:_extras]];
}

+ (NSDictionary *)enabledMapForSaved:(id)enabled extras:(NSArray *)extras
{
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    /* An empty list is the user's choice of no extras, and Menu shows none
       for it; only a list never saved means every extra is on. Treating
       the empty list like a missing one showed all extras ticked in the
       pane while the menu bar showed none. */
    if ([enabled isKindOfClass:[NSArray class]]) {
        for (NSString *ident in enabled) {
            if ([ident isKindOfClass:[NSString class]]) {
                [map setObject:[NSNumber numberWithBool:YES] forKey:ident];
            }
        }
    } else {
        for (NSDictionary *extra in extras) {
            [map setObject:[NSNumber numberWithBool:YES]
                    forKey:[extra objectForKey:@"identifier"]];
        }
    }
    return map;
}

- (void)notifyMenuApp
{
    /* Menu rereads its defaults domain on this notification, the same way
       it does after its own extras panel closes. A notification needs no
       connection, so nothing fails while Menu is not running. */
    [[NSDistributedNotificationCenter defaultCenter]
        postNotificationName:kExtrasChangedNotification
                      object:nil
                    userInfo:nil
          deliverImmediately:YES];
}

+ (NSDictionary *)menuDomain:(NSDictionary *)domain withEnabled:(NSArray *)enabled
{
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:domain];
    [result setObject:enabled forKey:kEnabledKey];
    [result setObject:enabled forKey:kOrderKey];
    return result;
}

- (void)writeEnabledState
{
    NSMutableArray *enabledArray = [NSMutableArray array];
    for (NSDictionary *extra in _extras) {
        NSString *ident = [extra objectForKey:@"identifier"];
        if ([[_enabledMap objectForKey:ident] boolValue]) {
            [enabledArray addObject:ident];
        }
    }

    /* The domain is Menu's own and holds its other settings too, so
       change only the two keys this pane owns. */
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    NSDictionary *domain = [[self class] menuDomain:[defaults persistentDomainForName:kMenuAppBundleID]
                                         withEnabled:enabledArray];
    [defaults setPersistentDomain:domain forName:kMenuAppBundleID];
    [defaults synchronize];

    [self notifyMenuApp];
}

#pragma mark - Table View

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return [_extras count];
}

- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)tableColumn
            row:(NSInteger)row
{
    (void)tableView;
    if (row < 0 || row >= (NSInteger)[_extras count]) return @"";

    NSDictionary *extra = [_extras objectAtIndex:(NSUInteger)row];
    NSString *colId = [tableColumn identifier];

    if ([colId isEqualToString:@"enabled"]) {
        return [_enabledMap objectForKey:[extra objectForKey:@"identifier"]]
            ?: [NSNumber numberWithBool:NO];
    } else if ([colId isEqualToString:@"name"]) {
        return [extra objectForKey:@"name"];
    }
    return @"";
}

- (void)tableView:(NSTableView *)tableView
    setObjectValue:(id)object
    forTableColumn:(NSTableColumn *)tableColumn
               row:(NSInteger)row
{
    (void)tableView;
    if (row < 0 || row >= (NSInteger)[_extras count]) return;
    if (![[tableColumn identifier] isEqualToString:@"enabled"]) return;

    NSDictionary *extra = [_extras objectAtIndex:(NSUInteger)row];
    BOOL enabled = [object boolValue];

    if (enabled) {
        [_enabledMap setObject:[NSNumber numberWithBool:YES]
                        forKey:[extra objectForKey:@"identifier"]];
    } else {
        [_enabledMap removeObjectForKey:[extra objectForKey:@"identifier"]];
    }

    [self writeEnabledState];
}

#pragma mark - UI

- (NSView *)createMainView
{
    CGFloat w = 480;
    CGFloat h = 320;

    _mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];

    /* The host places the pane right below its toolbar, so the list
       starts at the top of the view, under a line that says what the
       checkboxes do. */
    NSFont *headerFont = METRICS_FONT_SYSTEM_REGULAR_13;
    CGFloat headerHeight = ceil([headerFont defaultLineHeightForFont]);
    CGFloat contentWidth = w - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSTextField *header = [[NSTextField alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, h - headerHeight,
                   contentWidth, headerHeight)];
    [header setStringValue:PPLocalizedString(@"Show these items in the menu bar:")];
    [header setFont:headerFont];
    [header setBezeled:NO];
    [header setDrawsBackground:NO];
    [header setEditable:NO];
    [header setSelectable:NO];
    [header setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [_mainView addSubview:header];
    [header release];

    _blinkCheckbox = [[NSButton alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN,
                   contentWidth, METRICS_BUTTON_HEIGHT)];
    [_blinkCheckbox setButtonType:NSSwitchButton];
    [_blinkCheckbox setTitle:PPLocalizedString(@"Blink menu items when chosen")];
    [_blinkCheckbox setTarget:self];
    [_blinkCheckbox setAction:@selector(blinkChanged:)];
    [_blinkCheckbox setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [_mainView addSubview:_blinkCheckbox];

    CGFloat listTop = h - headerHeight - METRICS_SPACE_8;
    CGFloat listBottom = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT
        + METRICS_SPACE_16;
    NSScrollView *scrollView = [[NSScrollView alloc]
        initWithFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
                                 listBottom, contentWidth,
                                 listTop - listBottom)];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setBorderType:NSBezelBorder];
    [scrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    _tableView = [[NSTableView alloc] initWithFrame:
        [[scrollView contentView] bounds]];
    [_tableView setDataSource:(id<NSTableViewDataSource>)self];
    [_tableView setDelegate:(id<NSTableViewDelegate>)self];
    [_tableView setHeaderView:nil];
    [_tableView setAllowsMultipleSelection:NO];
    [_tableView setAutoresizingMask:NSViewWidthSizable];

    NSTableColumn *enabledCol = [[NSTableColumn alloc] initWithIdentifier:@"enabled"];
    [[enabledCol headerCell] setStringValue:@""];
    [enabledCol setWidth:30];
    [enabledCol setEditable:YES];
    {
        NSButtonCell *checkCell = [[NSButtonCell alloc] init];
        [checkCell setButtonType:NSSwitchButton];
        [checkCell setTitle:@""];
        [checkCell setControlSize:NSSmallControlSize];
        [checkCell setRefusesFirstResponder:YES];
        [enabledCol setDataCell:checkCell];
        [checkCell release];
    }
    [_tableView addTableColumn:enabledCol];
    [enabledCol release];

    NSTableColumn *nameCol = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [[nameCol headerCell] setStringValue:PPLocalizedString(@"Extra")];
    [nameCol setWidth:contentWidth - 30];
    [nameCol setResizingMask:NSTableColumnAutoresizingMask];
    [nameCol setEditable:NO];
    [_tableView addTableColumn:nameCol];
    [nameCol release];

    [scrollView setDocumentView:_tableView];
    [_mainView addSubview:scrollView];
    [scrollView release];

    return _mainView;
}

- (void)blinkChanged:(id)sender
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *global = [NSMutableDictionary dictionaryWithDictionary:
        [defaults persistentDomainForName:NSGlobalDomain]];
    [global setObject:[NSNumber numberWithBool:([sender state] == NSOnState)]
               forKey:kBlinkKey];
    [defaults setPersistentDomain:global forName:NSGlobalDomain];
    [defaults synchronize];
}

- (void)refreshExtras
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults synchronize];
    id blink = [[defaults persistentDomainForName:NSGlobalDomain] objectForKey:kBlinkKey];
    [_blinkCheckbox setState:(blink == nil || [blink boolValue]) ? NSOnState : NSOffState];

    NSArray *scanned = [self scanForExtras];
    [_extras setArray:scanned];
    [self readEnabledState];
    [_tableView reloadData];
    /* The host widens the pane after it was built; GNUstep does not carry
       that into the table, so the row stripes would stop short of the
       scroller. */
    [_tableView sizeLastColumnToFit];
}

@end
