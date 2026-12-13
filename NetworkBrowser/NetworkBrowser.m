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
#import "PaneHeaderView.h"

/* Hints keep the content margin of the window from the pane edges. */
static const CGFloat kHintInset = 24.0;
static const CGFloat kHintHeight = 40.0;

@implementation NetworkBrowser

- (id)init
{
  self = [super init];
  if (self)
    {
      types = [[NSMutableArray alloc] init];
      services = [[NSMutableArray alloc] init];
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

  /* Insert self into responder chain so toolbar/menu actions find us */
  NSResponder *nextResp = [window nextResponder];
  [window setNextResponder: self];
  [self setNextResponder: nextResp];

  /* Create main content view */
  NSView *contentView = [window contentView];
  NSRect contentRect = [contentView bounds];

  /* Left pane: Service Types */
  NSRect leftRect = NSMakeRect(0, 0, 250, contentRect.size.height);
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
  NSRect midRect = NSMakeRect(250, 0, 300, contentRect.size.height);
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
  NSRect rightRect = NSMakeRect(550, 0, contentRect.size.width - 550,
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

  if ([types count] == 0)
    {
      typesMessage = NSLocalizedString(@"No services found on the local network.", nil);
    }
  if ([services count] == 0)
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

/* NSTableViewDataSource methods */

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  if (tableView == typesTable)
    return [types count];
  else if (tableView == servicesTable)
    return [services count];
  return 0;
}

- (id)tableView:(NSTableView *)tableView
  objectValueForTableColumn:(NSTableColumn *)tableColumn
  row:(NSInteger)row
{
  if (tableView == typesTable && row >= 0 && row < (NSInteger)[types count])
    {
      NSNetService *type = [types objectAtIndex: row];
      return [ServiceTypeName titleForName: [type name]
                             protocolLabel: [type type]];
    }
  else if (tableView == servicesTable && row >= 0 && row < (NSInteger)[services count])
    {
      NSNetService *service = [services objectAtIndex: row];
      return [service name];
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

  if (table == typesTable)
    {
      NSInteger selectedRow = [typesTable selectedRow];
      [services removeAllObjects];
      [servicesTable reloadData];
      [detailsText setString: @""];

      if (selectedRow >= 0 && selectedRow < (NSInteger)[types count])
        {
          NSNetService *typeService = [types objectAtIndex: selectedRow];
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
  NSInteger selectedRow = [servicesTable selectedRow];
  NSMutableString *details = [[NSMutableString alloc] init];

  if (selectedRow >= 0 && selectedRow < (NSInteger)[services count])
    {
      NSNetService *service = [services objectAtIndex: selectedRow];
      [details appendFormat: NSLocalizedString(@"Name: %@\n", nil), [service name]];
      [details appendFormat: NSLocalizedString(@"Type: %@\n", nil), [service type]];
      [details appendFormat: NSLocalizedString(@"Domain: %@\n", nil), [service domain]];

      int port = [service port];
      if (port > 0)
        [details appendFormat: NSLocalizedString(@"Port: %d\n", nil), port];
      else
        [details appendString: NSLocalizedString(@"Port: (resolving...)\n", nil)];

      NSString *host = [service hostName];
      if (host)
        [details appendFormat: NSLocalizedString(@"Host: %@\n", nil), host];
      else
        [details appendString: NSLocalizedString(@"Host: (resolving...)\n", nil)];

      NSArray *addresses = [service addresses];
      if ([addresses count] > 0)
        {
          [details appendString: NSLocalizedString(@"Addresses:\n", nil)];
          for (NSData *addr in addresses)
            {
              struct sockaddr *sa = (struct sockaddr *)[addr bytes];
              char addrStr[INET6_ADDRSTRLEN];
              if (sa->sa_family == AF_INET)
                {
                  struct sockaddr_in *sin = (struct sockaddr_in *)sa;
                  inet_ntop(AF_INET, &sin->sin_addr, addrStr, INET6_ADDRSTRLEN);
                  [details appendFormat: @"  %s\n", addrStr];
                }
              else if (sa->sa_family == AF_INET6)
                {
                  struct sockaddr_in6 *sin6 = (struct sockaddr_in6 *)sa;
                  inet_ntop(AF_INET6, &sin6->sin6_addr, addrStr, INET6_ADDRSTRLEN);
                  [details appendFormat: @"  [%s]\n", addrStr];
                }
              else
                {
                  [details appendFormat: @"  %@\n", addr];
                }
            }
        }

      /* Display TXT records */
      NSData *txtData = [service TXTRecordData];
      if (txtData)
        {
          NSDictionary *txtDict = [NSNetService dictionaryFromTXTRecordData: txtData];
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

  /* Refresh details if this is the currently selected service */
  NSInteger selectedRow = [servicesTable selectedRow];
  if (selectedRow >= 0 && selectedRow < (NSInteger)[services count])
    {
      NSNetService *selected = [services objectAtIndex: selectedRow];
      if ([selected isEqual: sender])
        {
          [self updateDetailsForSelectedService];
        }
    }
}

- (void)netService:(NSNetService *)sender didNotResolve:(NSDictionary *)errorDict
{
  NSDebugLLog(@"gwcomp", @"Service did not resolve: %@ - %@",
        [sender name], errorDict);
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
          if ([[existing name] isEqual: [aNetService name]]
              && [[existing type] isEqual: [aNetService type]])
            {
              return;
            }
        }
      [types addObject: aNetService];
      [typesTable reloadData];
      [self updateEmptyHints];
    }
  else if (aNetServiceBrowser == serviceBrowser)
    {
      NSDebugLLog(@"gwcomp", @"Found service: %@", [aNetService name]);
      [aNetService setDelegate: self];
      [aNetService resolveWithTimeout: 5.0];
      for (NSNetService *existing in services)
        {
          if ([[existing name] isEqual: [aNetService name]])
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
          if ([[existing name] isEqual: [aNetService name]]
              && [[existing type] isEqual: [aNetService type]])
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
          if ([[existing name] isEqual: [aNetService name]])
            {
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

- (NSURL *)selectedServiceURL
{
  NSInteger row = [servicesTable selectedRow];
  if (row < 0 || row >= (NSInteger)[services count])
    return nil;

  NSNetService *service = [services objectAtIndex: row];
  if (![ServiceTypeName typeCanOpenInBrowser: [service type]])
    {
      return nil;
    }
  NSString *host = [service hostName];
  if (!host || [host length] == 0)
    return nil;

  int port = [service port];
  if (port <= 0)
    return nil;

  NSString *scheme = @"http";
  NSString *type = [service type];
  if ([type hasPrefix: @"_https."])
    scheme = @"https";

  NSString *path = nil;
  NSData *txtData = [service TXTRecordData];
  if (txtData)
    {
      NSDictionary *txtDict = [NSNetService dictionaryFromTXTRecordData: txtData];
      NSString *rawPath = [TXTRecordFormatter stringForValue:
                                [txtDict objectForKey: @"path"]];
      if (rawPath)
        {
          if ([rawPath hasPrefix: @"/"])
            path = rawPath;
          else
            path = [@"/" stringByAppendingString: rawPath];
        }
    }

  NSString *urlString;
  if (path)
    {
      if ((port == 80 && [scheme isEqual: @"http"])
          || (port == 443 && [scheme isEqual: @"https"]))
        urlString = [NSString stringWithFormat: @"%@://%@%@",
                              scheme, host, path];
      else
        urlString = [NSString stringWithFormat: @"%@://%@:%d%@",
                              scheme, host, port, path];
    }
  else
    {
      if ((port == 80 && [scheme isEqual: @"http"])
          || (port == 443 && [scheme isEqual: @"https"]))
        urlString = [NSString stringWithFormat: @"%@://%@", scheme, host];
      else
        urlString = [NSString stringWithFormat: @"%@://%@:%d",
                              scheme, host, port];
    }

  return [NSURL URLWithString: urlString];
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
      NSBeep();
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
      NSBeep();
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
  if ([item action] == @selector(openSelectedServiceInBrowser:))
    {
      NSInteger row = [servicesTable selectedRow];

      if (row < 0 || row >= (NSInteger)[services count])
        {
          return NO;
        }
      NSNetService *service = [services objectAtIndex: row];

      return [ServiceTypeName typeCanOpenInBrowser: [service type]];
    }
  return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)theApp
{
  return YES;
}

@end
