/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import "NetworkBrowser.h"
#import "TXTRecordFormatter.h"
#import "ServiceTypeName.h"
#import "ServiceConnection.h"
#import "ServiceAddresses.h"
#import "HostModelQuery.h"
#import "PaneHeaderView.h"

/* Hints keep the content margin of the window from the pane edges. */
static const CGFloat kHintInset = 24.0;
static const CGFloat kHintHeight = 40.0;

/* The filter field sits in a bar under the panes: 8 px around a 22 px field */
static const CGFloat kFilterBarHeight = 38.0;
static const CGFloat kFilterFieldWidth = 240.0;
static const CGFloat kFilterMargin = 8.0;
static const CGFloat kFilterSideMargin = 12.0;
static const CGFloat kFilterFieldHeight = 22.0;

static NSString *const kSelectedTypeDefault = @"SelectedType";
static NSString *const kWindowFrameName = @"NetworkBrowserMainWindow";

@implementation NetworkBrowser

- (id)init
{
  self = [super init];
  if (self)
    {
      types = [[NSMutableArray alloc] init];
      services = [[NSMutableArray alloc] init];
      failedResolves = [[NSMutableSet alloc] init];
      askedModels = [[NSMutableSet alloc] init];
      hostModels = [[NSMutableDictionary alloc] init];
      typeBrowser = nil;
      serviceBrowser = nil;
    }
  return self;
}

- (void)dealloc
{
  if (typeBrowser)
    {
      [typeBrowser stop];
      RELEASE(typeBrowser);
    }
  if (serviceBrowser)
    {
      [serviceBrowser stop];
      RELEASE(serviceBrowser);
    }
  RELEASE(types);
  RELEASE(services);
  RELEASE(askedModels);
  RELEASE(hostModels);
  RELEASE(failedResolves);
  RELEASE(filterText);
  RELEASE(filterField);
  RELEASE(typesHint);
  RELEASE(servicesHint);
  RELEASE(detailsHint);
  RELEASE(window);
  [super dealloc];
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{
  /* Create menus */
  [self createMenu];
  
  /* Check if mDNS-SD support is available */
  Class netServiceBrowserClass = NSClassFromString(@"NSNetServiceBrowser");
  if (!netServiceBrowserClass)
    {
      NSAlert *alert = [[NSAlert alloc] init];
      [alert setAlertStyle: NSWarningAlertStyle];
      [alert setMessageText: NSLocalizedString(@"Network Browser cannot look for services.", nil)];
      [alert setInformativeText:
        NSLocalizedString(@"The system libraries were built without service discovery "
        @"(DNS-SD), so the lists will stay empty. To fix this, install the "
        @"DNS-SD compatibility library (libavahi-compat-libdnssd-dev on "
        @"Debian) and rebuild the base library with it.", nil)];
      [alert addButtonWithTitle: NSLocalizedString(@"Continue", nil)];
      [alert addButtonWithTitle: NSLocalizedString(@"Quit", nil)];
      
      NSInteger result = [alert runModal];
      [alert release];
      
      if (result != NSAlertFirstButtonReturn)
        {
          [NSApp terminate: nil];
          return;
        }
    }

  /* Create main window */
  NSRect windowFrame = NSMakeRect(100, 100, 1000, 600);
  window = [[NSWindow alloc]
    initWithContentRect: windowFrame
    styleMask: (NSTitledWindowMask | NSClosableWindowMask |
                NSMiniaturizableWindowMask | NSResizableWindowMask)
    backing: NSBackingStoreBuffered
    defer: NO];

  [window setTitle: NSLocalizedString(@"Network Browser", nil)];
  [window setMinSize: NSMakeSize(800, 400)];
  [window setDelegate: self];
  /* Size and place of the last run; the first run keeps the frame above */
  [window setFrameAutosaveName: kWindowFrameName];

  /* Insert self into responder chain so toolbar/menu actions find us */
  NSResponder *nextResp = [window nextResponder];
  [window setNextResponder: self];
  [self setNextResponder: nextResp];

  /* Create main content view */
  NSView *contentView = [window contentView];
  NSRect contentRect = [contentView bounds];

  /* The filter bar takes the bottom; the panes stand on it */
  CGFloat barHeight = kFilterBarHeight;
  contentRect.size.height -= barHeight;

  filterField = [[NSSearchField alloc] initWithFrame: NSMakeRect(
    NSWidth(contentRect) - kFilterFieldWidth - kFilterSideMargin, kFilterMargin,
    kFilterFieldWidth, kFilterFieldHeight)];
  [filterField setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
  [filterField setTarget: self];
  [filterField setAction: @selector(filterChanged:)];
  [[filterField cell] setPlaceholderString: NSLocalizedString(@"Filter", nil)];
  [contentView addSubview: filterField];

  /* Left pane: Service Types */
  NSRect leftRect = NSMakeRect(0, barHeight, 300, contentRect.size.height);
  NSScrollView *typesScroll = [[NSScrollView alloc] initWithFrame: leftRect];
  [typesScroll setAutoresizingMask: NSViewHeightSizable | NSViewMaxXMargin];
  [typesScroll setHasVerticalScroller: YES];
  [typesScroll setHasHorizontalScroller: NO];

  typesTable = [[NSTableView alloc] initWithFrame: NSZeroRect];
  [typesTable setDataSource: self];
  [typesTable setDelegate: self];
  [typesTable setAllowsEmptySelection: YES];
  [typesTable setAllowsMultipleSelection: NO];

  NSTableColumn *typesCol = [[NSTableColumn alloc] initWithIdentifier: @"type"];
  [[typesCol headerCell] setStringValue: NSLocalizedString(@"Service Types", nil)];
  [typesTable addTableColumn: typesCol];
  RELEASE(typesCol);

  [self giveFullWidthHeaderToTable: typesTable inPane: typesScroll];
  [contentView addSubview: typesScroll];
  typesHint = RETAIN([self addHintToPane: typesScroll]);
  RELEASE(typesScroll);

  /* Middle pane: Services */
  NSRect midRect = NSMakeRect(300, barHeight, 250, contentRect.size.height);
  NSScrollView *servicesScroll = [[NSScrollView alloc] initWithFrame: midRect];
  [servicesScroll setAutoresizingMask: NSViewHeightSizable | NSViewMaxXMargin];
  [servicesScroll setHasVerticalScroller: YES];
  [servicesScroll setHasHorizontalScroller: NO];

  servicesTable = [[NSTableView alloc] initWithFrame: NSZeroRect];
  [servicesTable setDataSource: self];
  [servicesTable setDelegate: self];
  [servicesTable setAllowsEmptySelection: YES];
  [servicesTable setAllowsMultipleSelection: NO];
  [servicesTable setDoubleAction: @selector(openSelectedServiceInBrowser:)];

  NSTableColumn *servicesCol = [[NSTableColumn alloc] initWithIdentifier: @"service"];
  [[servicesCol headerCell] setStringValue: NSLocalizedString(@"Services", nil)];
  [[servicesCol dataCell] setSelectable: NO];
  [servicesTable addTableColumn: servicesCol];
  RELEASE(servicesCol);

  [self giveFullWidthHeaderToTable: servicesTable inPane: servicesScroll];
  [contentView addSubview: servicesScroll];
  servicesHint = RETAIN([self addHintToPane: servicesScroll]);
  RELEASE(servicesScroll);

  /* Right pane: Details, under a header that continues the row of column
     headers so the tops of all three panes line up */
  CGFloat headerHeight = NSHeight([[typesTable headerView] frame]);
  NSRect rightRect = NSMakeRect(550, barHeight, contentRect.size.width - 550,
                                contentRect.size.height - headerHeight);
  PaneHeaderView *detailsHeader = [[PaneHeaderView alloc]
    initWithFrame: NSMakeRect(NSMinX(rightRect), NSMaxY(rightRect),
                              NSWidth(rightRect), headerHeight)
            title: NSLocalizedString(@"Details", nil)];
  [detailsHeader setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [contentView addSubview: detailsHeader];
  RELEASE(detailsHeader);

  NSScrollView *detailsScroll = [[NSScrollView alloc] initWithFrame: rightRect];
  [detailsScroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [detailsScroll setHasVerticalScroller: YES];
  [detailsScroll setHasHorizontalScroller: NO];

  NSRect detailsFrame = NSMakeRect(0, 0,
    [detailsScroll contentSize].width,
    [detailsScroll contentSize].height);
  detailsText = [[NSTextView alloc] initWithFrame: detailsFrame];
  [detailsText setEditable: NO];
  [detailsText setSelectable: YES];
  [detailsText setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

  [detailsScroll setDocumentView: detailsText];
  [contentView addSubview: detailsScroll];
  detailsHint = RETAIN([self addHintToPane: detailsScroll]);
  RELEASE(detailsScroll);

  [self updateEmptyHints];
  [window makeKeyAndOrderFront: nil];

  /* Start browsing for service types */
  typeBrowser = [[NSNetServiceBrowser alloc] init];
  [typeBrowser setDelegate: self];
  [typeBrowser searchForServicesOfType: @"_services._dns-sd._udp"
                               inDomain: @"local"];
}

/* A host publishes its model as a record named after the computer, which
   neither browsing nor resolving reaches (see HostModelQuery). It is asked
   for by name: once for the name of every service found, and once for the
   host name of every service that resolved. */
- (void)askModelOfHostNamed:(NSString *)name
{
  NSString *key = [name lowercaseString];

  if ([name length] == 0 || [askedModels containsObject: key])
    {
      return;
    }
  [askedModels addObject: key];
  [NSThread detachNewThreadSelector: @selector(queryModelOfHostNamed:)
                           toTarget: self
                         withObject: name];
}

/* On a thread of its own: the query blocks until an answer or the timeout */
- (void)queryModelOfHostNamed:(NSString *)name
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSString *model = [HostModelQuery modelOfHostNamed: name timeout: 4.0];

  if (model != nil)
    {
      [self performSelectorOnMainThread: @selector(setModel:)
                             withObject: [NSArray arrayWithObjects: model, name, nil]
                          waitUntilDone: NO];
    }
  RELEASE(pool);
}

- (void)setModel:(NSArray *)modelAndName
{
  [hostModels setObject: [modelAndName objectAtIndex: 0]
                 forKey: [[modelAndName objectAtIndex: 1] lowercaseString]];
  [self updateDetailsForSelectedService];
}

- (NSString *)hostLabelOfService:(NSNetService *)service
{
  NSString *host = [ServiceConnection cleanHost: [service hostName]];

  return [[host componentsSeparatedByString: @"."] objectAtIndex: 0];
}

- (NSString *)modelOfService:(NSNetService *)service
{
  NSString *model = [hostModels objectForKey: [[service name] lowercaseString]];

  if (model == nil && [self hostLabelOfService: service] != nil)
    {
      model = [hostModels objectForKey: [[self hostLabelOfService: service] lowercaseString]];
    }
  return model;
}

/* The type of the last run is selected again once it is listed, unless the
   user has picked another one in the meantime. */
- (void)restoreSelectedType
{
  NSString *saved = [[NSUserDefaults standardUserDefaults]
    stringForKey: kSelectedTypeDefault];
  NSArray *visible = [self visibleTypes];

  if (saved == nil || [typesTable selectedRow] >= 0)
    {
      return;
    }
  for (NSUInteger row = 0; row < [visible count]; row++)
    {
      NSNetService *type = [visible objectAtIndex: row];

      if ([[ServiceTypeName fullTypeForName: [type name]
                              protocolLabel: [type type]] isEqual: saved])
        {
          [typesTable selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
                  byExtendingSelection: NO];
          return;
        }
    }
}

/* The header row runs across the whole pane, scroller included, in one
   style: the column fills the table, and the corner above the scroller is
   drawn like the header beside it rather than as a separate box. The corner
   has to be in place before the scroll view takes the table. */
- (void)giveFullWidthHeaderToTable:(NSTableView *)table
                            inPane:(NSScrollView *)pane
{
  NSRect cornerFrame = [[table cornerView] frame];
  PaneHeaderView *corner = [[PaneHeaderView alloc] initWithFrame: cornerFrame
                                                           title: @""];
  [table setCornerView: corner];
  RELEASE(corner);
  [pane setDocumentView: table];
  [table sizeLastColumnToFit];
}

/* Empty panes */

/* A short gray line centered over an empty pane says what belongs there,
   instead of leaving blank rows or a blank page. It sits above the scroll
   view's clip view so it does not scroll with the content. */
- (NSTextField *)addHintToPane:(NSScrollView *)pane
{
  /* Centered under the header, like the hint of the details pane */
  NSRect bounds = [[pane contentView] frame];
  NSRect frame = NSMakeRect(kHintInset,
                            floor(NSMidY(bounds) - kHintHeight / 2),
                            NSWidth(bounds) - 2 * kHintInset,
                            kHintHeight);
  NSTextField *hint = [[NSTextField alloc] initWithFrame: frame];

  [hint setEditable: NO];
  [hint setSelectable: NO];
  [hint setBordered: NO];
  [hint setBezeled: NO];
  [hint setDrawsBackground: NO];
  [hint setAlignment: NSCenterTextAlignment];
  [hint setTextColor: [NSColor disabledControlTextColor]];
  [hint setFont: [NSFont systemFontOfSize: 13]];
  [[hint cell] setWraps: YES];
  [hint setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin
                             | NSViewMaxYMargin];
  [pane addSubview: hint];
  return AUTORELEASE(hint);
}

- (void)setHint:(NSTextField *)hint text:(NSString *)text
{
  id list = [(NSScrollView *)[hint superview] documentView];

  [hint setStringValue: text ? text : @""];
  [hint setHidden: text == nil];
  [hint setNeedsDisplay: YES];
  /* Stripes behind the message would read as blank rows */
  if ([list isKindOfClass: [NSTableView class]])
    {
      [list setUsesAlternatingRowBackgroundColors: text == nil];
    }
}

- (void)updateEmptyHints
{
  NSString *typesMessage = nil;
  NSString *servicesMessage = nil;
  NSString *detailsMessage = nil;

  if ([[self visibleTypes] count] == 0)
    {
      typesMessage = [types count] == 0
        ? NSLocalizedString(@"No services found on the local network.", nil)
        : NSLocalizedString(@"Nothing matches the filter.", nil);
    }
  if ([[self visibleServices] count] == 0)
    {
      if ([typesTable selectedRow] < 0)
        {
          servicesMessage = NSLocalizedString(@"Select a service type to see its services.", nil);
        }
      else
        {
          servicesMessage = NSLocalizedString(@"No services of this type found.", nil);
        }
    }
  if ([servicesTable selectedRow] < 0)
    {
      detailsMessage = NSLocalizedString(@"Select a service to see its details.", nil);
    }
  [self setHint: typesHint text: typesMessage];
  [self setHint: servicesHint text: servicesMessage];
  [self setHint: detailsHint text: detailsMessage];
}

/* What the filter field leaves of the lists. The full arrays stay as they
   are so clearing the filter brings every row back. */

- (NSString *)titleOfType:(NSNetService *)type
{
  return [ServiceTypeName displayTitleForName: [type name]
                                protocolLabel: [type type]];
}

- (NSArray *)visibleTypes
{
  NSMutableArray *visible = [NSMutableArray array];

  for (NSNetService *type in types)
    {
      if ([ServiceTypeName text: [self titleOfType: type]
                  matchesFilter: filterText])
        {
          [visible addObject: type];
        }
    }
  return visible;
}

- (NSArray *)visibleServices
{
  NSMutableArray *visible = [NSMutableArray array];

  for (NSNetService *service in services)
    {
      NSString *text = [NSString stringWithFormat: @"%@ %@", [service name],
        [service hostName] ?: @""];

      if ([ServiceTypeName text: text matchesFilter: filterText])
        {
          [visible addObject: service];
        }
    }
  return visible;
}

- (NSNetService *)selectedType
{
  NSArray *visible = [self visibleTypes];
  NSInteger row = [typesTable selectedRow];

  return row >= 0 && row < (NSInteger)[visible count]
    ? [visible objectAtIndex: row] : nil;
}

- (NSNetService *)selectedService
{
  NSArray *visible = [self visibleServices];
  NSInteger row = [servicesTable selectedRow];

  return row >= 0 && row < (NSInteger)[visible count]
    ? [visible objectAtIndex: row] : nil;
}

- (NSString *)keyOfService:(NSNetService *)service
{
  return [ServiceTypeName keyForName: [service name] type: [service type]
                              domain: [service domain]];
}

- (void)filterChanged:(id)sender
{
  NSNetService *oldType = [self selectedType];
  NSNetService *oldService = [self selectedService];
  NSString *text = [[filterField stringValue] copy];

  ASSIGN(filterText, text);
  RELEASE(text);
  applyingFilter = YES;
  [typesTable reloadData];
  [servicesTable reloadData];
  /* Keep the selection when its row is still listed, so typing does not
     restart the browse of the selected type */
  [typesTable deselectAll: nil];
  [servicesTable deselectAll: nil];
  if (oldType != nil && [[self visibleTypes] indexOfObjectIdenticalTo: oldType] != NSNotFound)
    {
      [typesTable selectRowIndexes: [NSIndexSet indexSetWithIndex:
        [[self visibleTypes] indexOfObjectIdenticalTo: oldType]]
              byExtendingSelection: NO];
    }
  if (oldService != nil && [[self visibleServices] indexOfObjectIdenticalTo: oldService] != NSNotFound)
    {
      [servicesTable selectRowIndexes: [NSIndexSet indexSetWithIndex:
        [[self visibleServices] indexOfObjectIdenticalTo: oldService]]
                 byExtendingSelection: NO];
    }
  applyingFilter = NO;
  if (oldType != nil && [typesTable selectedRow] < 0)
    {
      /* The type left the list, and with it its services */
      [serviceBrowser stop];
      [services removeAllObjects];
      [servicesTable reloadData];
    }
  [self updateDetailsForSelectedService];
  [self updateEmptyHints];
}

/* NSTableViewDataSource methods */

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  if (tableView == typesTable)
    return [[self visibleTypes] count];
  else if (tableView == servicesTable)
    return [[self visibleServices] count];
  return 0;
}

- (id)tableView:(NSTableView *)tableView
  objectValueForTableColumn:(NSTableColumn *)tableColumn
  row:(NSInteger)row
{
  if (tableView == typesTable && row >= 0 && row < (NSInteger)[[self visibleTypes] count])
    {
      return [self titleOfType: [[self visibleTypes] objectAtIndex: row]];
    }
  else if (tableView == servicesTable && row >= 0
    && row < (NSInteger)[[self visibleServices] count])
    {
      return [[[self visibleServices] objectAtIndex: row] name];
    }
  return nil;
}

/* NSTableViewDelegate methods */

- (BOOL)tableView:(NSTableView *)tableView shouldEditTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
  return NO;
}

- (void)tableViewSelectionDidChange:(NSNotification *)aNotification
{
  NSTableView *table = [aNotification object];

  if (applyingFilter)
    {
      return;
    }
  if (table == typesTable)
    {
      NSInteger selectedRow = [typesTable selectedRow];
      [services removeAllObjects];
      [servicesTable reloadData];
      [detailsText setString: @""];

      if (selectedRow >= 0 && selectedRow < (NSInteger)[[self visibleTypes] count])
        {
          NSNetService *typeService = [[self visibleTypes] objectAtIndex: selectedRow];
          /* The protocol is part of the type, not of the name: a name can
           * exist as both TCP and UDP, so never assume "_tcp" here. */
          NSString *searchType = [ServiceTypeName
            fullTypeForName: [typeService name]
              protocolLabel: [typeService type]];

          NSDebugLLog(@"gwcomp", @"Selected type row %ld: %@", selectedRow, searchType);
          if (searchType == nil)
            {
              return;
            }
          /* Open here again with the same type next time */
          [[NSUserDefaults standardUserDefaults] setObject: searchType
                                                    forKey: kSelectedTypeDefault];

          if (serviceBrowser)
            {
              [serviceBrowser stop];
              RELEASE(serviceBrowser);
            }

          NSDebugLLog(@"gwcomp", @"Starting search for type: %@", searchType);

          serviceBrowser = [[NSNetServiceBrowser alloc] init];
          [serviceBrowser setDelegate: self];
          [serviceBrowser searchForServicesOfType: searchType inDomain: @"local"];
        }
    }
  else if (table == servicesTable)
    {
      NSNetService *selected = [self selectedService];

      /* A service that failed to resolve gets another try when picked */
      if (selected != nil && [failedResolves containsObject: [self keyOfService: selected]])
        {
          [self resolveAgain: nil];
        }
      [self updateDetailsForSelectedService];
    }
  [self updateEmptyHints];
}

/**
 * Build and display details for the currently selected service.
 * Called on selection change and when a service finishes resolving.
 */
- (void)updateDetailsForSelectedService
{
  NSNetService *service = [self selectedService];
  NSMutableString *details = [[NSMutableString alloc] init];

  if (service != nil)
    {
      NSData *txtData = [service TXTRecordData];
      NSDictionary *txtDict = txtData
        ? [NSNetService dictionaryFromTXTRecordData: txtData] : nil;
      NSString *model = [self modelOfService: service]
        ?: [TXTRecordFormatter modelForTXTDictionary: txtDict];
      BOOL failed = [failedResolves containsObject: [self keyOfService: service]];

      [details appendFormat: NSLocalizedString(@"Name: %@\n", nil), [service name]];
      if (model)
        {
          [details appendFormat: NSLocalizedString(@"Model: %@\n", nil), model];
        }
      [details appendFormat: NSLocalizedString(@"Type: %@\n", nil), [service type]];
      [details appendFormat: NSLocalizedString(@"Domain: %@\n", nil), [service domain]];

      int port = [service port];
      if (port > 0)
        [details appendFormat: NSLocalizedString(@"Port: %d\n", nil), port];
      else if (failed)
        [details appendString: NSLocalizedString(@"Port: (could not be resolved)\n", nil)];
      else
        [details appendString: NSLocalizedString(@"Port: (resolving...)\n", nil)];

      NSString *host = [service hostName];
      if (host)
        [details appendFormat: NSLocalizedString(@"Host: %@\n", nil), host];
      else if (failed)
        [details appendString: NSLocalizedString(@"Host: (could not be resolved - choose Resolve Again in the File menu)\n", nil)];
      else
        [details appendString: NSLocalizedString(@"Host: (resolving...)\n", nil)];

      [details appendString: [ServiceAddresses blockForAddressDatas: [service addresses]]];

      /* Display TXT records */
      if (txtDict)
        {
          NSString *txtLines = [TXTRecordFormatter linesForTXTDictionary: txtDict];
          if (txtLines)
            {
              [details appendString: NSLocalizedString(@"\nTXT Records:\n", nil)];
              [details appendString: txtLines];
            }
        }
    }

  [detailsText setString: details];
  RELEASE(details);
}

/* NSNetServiceDelegate methods */

- (void)netServiceDidResolveAddress:(NSNetService *)sender
{
  NSDebugLLog(@"gwcomp", @"Service resolved: %@", [sender name]);

  [failedResolves removeObject: [self keyOfService: sender]];
  [self askModelOfHostNamed: [self hostLabelOfService: sender]];
  /* The host name is part of what the filter matches */
  [servicesTable reloadData];
  /* Refresh details if this is the currently selected service */
  if ([[self selectedService] isEqual: sender])
    {
      [self updateDetailsForSelectedService];
    }
}

/* Resolve the selected service once more, after a failure or on request */
- (void)resolveAgain:(id)sender
{
  NSNetService *service = [self selectedService];

  if (service == nil)
    {
      return;
    }
  [failedResolves removeObject: [self keyOfService: service]];
  [service setDelegate: self];
  [service resolveWithTimeout: 5.0];
  [self updateDetailsForSelectedService];
}

- (void)netService:(NSNetService *)sender didNotResolve:(NSDictionary *)errorDict
{
  NSDebugLLog(@"gwcomp", @"Service did not resolve: %@ - %@",
        [sender name], errorDict);

  [failedResolves addObject: [self keyOfService: sender]];
  if ([[self selectedService] isEqual: sender])
    {
      [self updateDetailsForSelectedService];
    }
}

/* NSNetServiceBrowserDelegate methods */

- (void)netServiceBrowserWillSearch:(NSNetServiceBrowser *)aNetServiceBrowser
{
  NSDebugLLog(@"gwcomp", @"Starting to search for network services...");
}

- (void)netServiceBrowserDidStopSearch:(NSNetServiceBrowser *)aNetServiceBrowser
{
  NSDebugLLog(@"gwcomp", @"Stopped searching for network services");
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)aNetServiceBrowser
           didFindService:(NSNetService *)aNetService
               moreComing:(BOOL)moreComing
{
  if (aNetServiceBrowser == typeBrowser)
    {
      NSDebugLLog(@"gwcomp", @"Found service type: %@", [aNetService name]);
      for (NSNetService *existing in types)
        {
          if ([[self keyOfService: existing] isEqual: [self keyOfService: aNetService]])
            {
              return;
            }
        }
      [types addObject: aNetService];
      [typesTable reloadData];
      [self restoreSelectedType];
      [self updateEmptyHints];
    }
  else if (aNetServiceBrowser == serviceBrowser)
    {
      NSDebugLLog(@"gwcomp", @"Found service: %@", [aNetService name]);
      [aNetService setDelegate: self];
      [aNetService resolveWithTimeout: 5.0];
      [self askModelOfHostNamed: [aNetService name]];
      for (NSNetService *existing in services)
        {
          if ([[self keyOfService: existing] isEqual: [self keyOfService: aNetService]])
            return;
        }
      [services addObject: aNetService];
      [servicesTable reloadData];
      [self updateEmptyHints];
    }
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)aNetServiceBrowser
         didRemoveService:(NSNetService *)aNetService
               moreComing:(BOOL)moreComing
{
  if (aNetServiceBrowser == typeBrowser)
    {
      NSDebugLLog(@"gwcomp", @"Service type removed: %@", [aNetService name]);
      for (NSNetService *existing in [NSArray arrayWithArray: types])
        {
          if ([[self keyOfService: existing] isEqual: [self keyOfService: aNetService]])
            {
              [types removeObject: existing];
            }
        }
      [typesTable reloadData];
    }
  else if (aNetServiceBrowser == serviceBrowser)
    {
      NSDebugLLog(@"gwcomp", @"Service removed: %@", [aNetService name]);
      for (NSNetService *existing in [NSArray arrayWithArray: services])
        {
          if ([[self keyOfService: existing] isEqual: [self keyOfService: aNetService]])
            {
              [failedResolves removeObject: [self keyOfService: existing]];
              [services removeObject: existing];
            }
        }
      [servicesTable reloadData];
      [detailsText setString: @""];
    }
  [self updateEmptyHints];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)aNetServiceBrowser
  didNotSearch:(NSDictionary *)errorDict
{
  NSDebugLLog(@"gwcomp", @"Error searching for services: %@", errorDict);
}

- (void)createMenu
{
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle: NSLocalizedString(@"Network Browser", nil)];
  NSMenuItem *item;
  NSMenu *menu;

  /* Application menu */
  item = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Network Browser", nil)
                                    action: NULL
                             keyEquivalent: @""];
  menu = [[NSMenu alloc] initWithTitle: NSLocalizedString(@"Network Browser", nil)];
  [menu addItemWithTitle: NSLocalizedString(@"About Network Browser", nil)
                  action: @selector(orderFrontStandardAboutPanel:)
           keyEquivalent: @""];
  [menu addItem: [NSMenuItem separatorItem]];
  [menu addItemWithTitle: NSLocalizedString(@"Hide Network Browser", nil)
                  action: @selector(hide:)
           keyEquivalent: @"h"];
  [menu addItemWithTitle: NSLocalizedString(@"Hide Others", nil)
                  action: @selector(hideOtherApplications:)
           keyEquivalent: @""];
  [menu addItemWithTitle: NSLocalizedString(@"Show All", nil)
                  action: @selector(unhideAllApplications:)
           keyEquivalent: @""];
  [menu addItem: [NSMenuItem separatorItem]];
  [menu addItemWithTitle: NSLocalizedString(@"Quit Network Browser", nil)
                  action: @selector(terminate:)
           keyEquivalent: @"q"];
  [item setSubmenu: menu];
  [mainMenu addItem: item];
  RELEASE(menu);
  RELEASE(item);

  /* File menu */
  item = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"File", nil)
                                    action: NULL
                             keyEquivalent: @""];
  menu = [[NSMenu alloc] initWithTitle: NSLocalizedString(@"File", nil)];
  [menu addItemWithTitle: NSLocalizedString(@"Open", nil)
                  action: @selector(openSelectedServiceInBrowser:)
           keyEquivalent: @"o"];
  [menu addItemWithTitle: NSLocalizedString(@"Resolve Again", nil)
                  action: @selector(resolveAgain:)
           keyEquivalent: @"r"];
  [item setSubmenu: menu];
  [mainMenu addItem: item];
  RELEASE(menu);
  RELEASE(item);

  /* Edit menu: everything shown is read-only, so only copying applies. */
  item = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Edit", nil)
                                    action: NULL
                             keyEquivalent: @""];
  menu = [[NSMenu alloc] initWithTitle: NSLocalizedString(@"Edit", nil)];
  [menu addItemWithTitle: NSLocalizedString(@"Copy", nil)
                  action: @selector(copy:)
           keyEquivalent: @"c"];
  [menu addItem: [NSMenuItem separatorItem]];
  [menu addItemWithTitle: NSLocalizedString(@"Copy Host and Port", nil)
                  action: @selector(copyHostAndPort:)
           keyEquivalent: @""];
  [menu addItemWithTitle: NSLocalizedString(@"Copy Address", nil)
                  action: @selector(copyAddress:)
           keyEquivalent: @""];
  [menu addItemWithTitle: NSLocalizedString(@"Copy Connection", nil)
                  action: @selector(copyConnection:)
           keyEquivalent: @"C"];
  [menu addItem: [NSMenuItem separatorItem]];
  [menu addItemWithTitle: NSLocalizedString(@"Select All", nil)
                  action: @selector(selectAll:)
           keyEquivalent: @"a"];
  [item setSubmenu: menu];
  [mainMenu addItem: item];
  RELEASE(menu);
  RELEASE(item);

  /* Window menu */
  item = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Window", nil)
                                    action: NULL
                             keyEquivalent: @""];
  menu = [[NSMenu alloc] initWithTitle: NSLocalizedString(@"Window", nil)];
  [menu addItemWithTitle: NSLocalizedString(@"Minimize", nil)
                  action: @selector(performMiniaturize:)
           keyEquivalent: @"m"];
  [menu addItemWithTitle: NSLocalizedString(@"Zoom", nil)
                  action: @selector(performZoom:)
           keyEquivalent: @""];
  [menu addItemWithTitle: NSLocalizedString(@"Close", nil)
                  action: @selector(performClose:)
           keyEquivalent: @"w"];
  [item setSubmenu: menu];
  [mainMenu addItem: item];
  [NSApp setWindowsMenu: menu];
  RELEASE(menu);
  RELEASE(item);

  [NSApp setMainMenu: mainMenu];
  RELEASE(mainMenu);
}

/* Actions */

/* The path some web services publish in their TXT record */
- (NSString *)TXTPathOfService:(NSNetService *)service
{
  NSData *txtData = [service TXTRecordData];
  NSDictionary *txtDict;

  if (txtData == nil)
    {
      return nil;
    }
  txtDict = [NSNetService dictionaryFromTXTRecordData: txtData];
  return [TXTRecordFormatter stringForValue: [txtDict objectForKey: @"path"]];
}

- (NSString *)fullTypeOfService:(NSNetService *)service
{
  return [[service type] length] > 0 && [[service type] hasPrefix: @"_"]
    ? [service type] : nil;
}

- (NSURL *)selectedServiceURL
{
  NSNetService *service = [self selectedService];

  if (service == nil)
    {
      return nil;
    }
  /* A path of the TXT record belongs to web pages only */
  return [ServiceConnection URLForFullType: [self fullTypeOfService: service]
                                      host: [service hostName]
                                      port: (int)[service port]
                                      path: [[service type] hasPrefix: @"_http"]
                                              ? [self TXTPathOfService: service] : nil];
}

- (void)copyString:(NSString *)text
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];

  if (text == nil)
    {
      NSBeep();
      return;
    }
  [board declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
  [board setString: text forType: NSStringPboardType];
}

- (NSString *)bestAddressTextOfService:(NSNetService *)service
{
  NSString *first = nil;

  /* An address other links can reach beats a link-local one */
  for (NSData *data in [service addresses])
    {
      NSString *text = [ServiceAddresses textForAddressData: data];

      if (text == nil)
        {
          continue;
        }
      if (![ServiceAddresses isLinkLocalAddressData: data])
        {
          return text;
        }
      if (first == nil)
        {
          first = text;
        }
    }
  return first;
}

- (void)copyHostAndPort:(id)sender
{
  NSNetService *service = [self selectedService];

  [self copyString: [ServiceConnection hostPortForHost: [service hostName]
                                                  port: (int)[service port]]];
}

- (void)copyAddress:(id)sender
{
  [self copyString: [self bestAddressTextOfService: [self selectedService]]];
}

- (void)copyConnection:(id)sender
{
  NSNetService *service = [self selectedService];

  [self copyString: [ServiceConnection
    connectionTextForFullType: [self fullTypeOfService: service]
                         host: [service hostName]
                         port: (int)[service port]
                         path: nil]];
}

- (void)showNoApplicationForURL:(NSURL *)url
{
  NSAlert *alert = [[NSAlert alloc] init];

  [alert setAlertStyle: NSWarningAlertStyle];
  [alert setMessageText: [NSString stringWithFormat:
    NSLocalizedString(@"No application opens %@ links.", nil), [url scheme]]];
  [alert setInformativeText: [NSString stringWithFormat:
    NSLocalizedString(@"Choose Copy Connection in the Edit menu to copy %@ and use it where you need it.", nil),
    [url absoluteString]]];
  [alert addButtonWithTitle: NSLocalizedString(@"OK", nil)];
  [alert runModal];
  RELEASE(alert);
}

- (void)openSelectedServiceInBrowser:(id)sender
{
  NSURL *url = [self selectedServiceURL];
  if (!url)
    {
      NSBeep();
      return;
    }

  NSString *scheme = [url scheme];
  NSString *appName = [[NSWorkspace sharedWorkspace]
    getBestAppInRole: nil forScheme: scheme];

  if (appName == nil)
    {
      [self showNoApplicationForURL: url];
      return;
    }

  /* A desktop application is told through the workspace, so one that is
     running already gets the address instead of a second copy starting. */
  if ([[NSWorkspace sharedWorkspace] fullPathForApplication: appName] != nil)
    {
      if (![[NSWorkspace sharedWorkspace] openURL: url])
        {
          [self showNoApplicationForURL: url];
        }
      return;
    }

  NSString *launchPath = nil;
  if ([appName isAbsolutePath])
    {
      if ([[NSFileManager defaultManager] isExecutableFileAtPath: appName])
        launchPath = appName;
    }
  else
    {
      launchPath = [[NSWorkspace sharedWorkspace]
        locateApplicationBinary: appName];
    }

  if (launchPath == nil)
    {
      [self showNoApplicationForURL: url];
      return;
    }

  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath: launchPath];
  [task setArguments: [NSArray arrayWithObject: [url absoluteString]]];
  [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [task launch];
  RELEASE(task);
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item
{
  NSNetService *service = [self selectedService];
  SEL action = [item action];

  if (action == @selector(openSelectedServiceInBrowser:))
    {
      return service != nil
        && [ServiceTypeName typeCanOpenInBrowser: [service type]];
    }
  if (action == @selector(resolveAgain:))
    {
      return service != nil;
    }
  if (action == @selector(copyAddress:))
    {
      return [self bestAddressTextOfService: service] != nil;
    }
  if (action == @selector(copyHostAndPort:))
    {
      return [ServiceConnection hostPortForHost: [service hostName]
                                           port: (int)[service port]] != nil;
    }
  if (action == @selector(copyConnection:))
    {
      return [ServiceConnection connectionTextForFullType: [self fullTypeOfService: service]
                                                     host: [service hostName]
                                                     port: (int)[service port]
                                                     path: nil] != nil;
    }
  return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)theApp
{
  return YES;
}

@end
