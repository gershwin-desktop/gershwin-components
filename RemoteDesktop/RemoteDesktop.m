/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// RemoteDesktop.m
// Remote Desktop - Network service discovery and remote connection
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "RemoteDesktop.h"
#import "AppearanceMetrics.h"
#import "VNCLibrary.h"
#import "RDPLibrary.h"

/* The class methods of the OnDemand bundle used here. Every GUI app loads
 * that bundle at run time and the class is looked up by name, so the build
 * does not depend on its header. */
@protocol RemoteDesktopOnDemand
+ (NSArray *)missingPackagesFromPlistAtPath:(NSString *)plistPath;
+ (BOOL)installPackagesFromPlistAtPath:(NSString *)plistPath title:(NSString *)title;
@end

/* The window opens wide enough for the nearby computers and what sits
 * beside them.  METRICS_WIN_MIN_WIDTH is no starting width: it is only a
 * few points, so that a user can shrink any window. */
static const CGFloat kWindowWidth = 800.0;

#pragma mark - RemoteService Implementation

@implementation RemoteService

@synthesize name = _name;
@synthesize hostname = _hostname;
@synthesize port = _port;
@synthesize type = _type;
@synthesize netService = _netService;

- (id)init
{
    self = [super init];
    if (self) {
        _name = nil;
        _hostname = nil;
        _port = 0;
        _type = RemoteServiceTypeUnknown;
        _netService = nil;
    }
    return self;
}

- (void)dealloc
{
    RELEASE(_name);
    RELEASE(_hostname);
    RELEASE(_netService);
    [super dealloc];
}

- (NSString *)typeString
{
    switch (_type) {
        case RemoteServiceTypeVNC:
            return @"VNC";
        case RemoteServiceTypeRDP:
            return @"RDP";
        default:
            return @"Unknown";
    }
}

@end

#pragma mark - RemoteDesktop Implementation

@implementation RemoteDesktop

- (id)init
{
    self = [super init];
    if (self) {
        discoveredServices = [[NSMutableArray alloc] init];
        vncWindows = [[NSMutableArray alloc] init];
        rdpWindows = [[NSMutableArray alloc] init];
        vncBrowser = nil;
        rdpBrowser = nil;
        _cliMode = NO;
    }
    return self;
}

- (void)setCliMode:(BOOL)cliMode
{
    _cliMode = cliMode;
}

- (void)dealloc
{
    [self stopServiceDiscovery];
    
    // Close all connection windows
    for (VNCWindow *vncWindow in vncWindows) {
        [vncWindow disconnectFromVNC];
        [vncWindow close];
    }
    for (RDPWindow *rdpWindow in rdpWindows) {
        [rdpWindow disconnectFromRDP];
        [rdpWindow close];
    }
    
    RELEASE(discoveredServices);
    RELEASE(vncWindows);
    RELEASE(rdpWindows);
    RELEASE(connectButton);
    RELEASE(emptyListHint);
    RELEASE(window);
    [super dealloc];
}

#pragma mark - Application Lifecycle

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{
    // Create menu (needed even in CLI mode)
    [self createMenu];
    
    // Skip creating browser window in CLI mode
    if (_cliMode) {
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Running in CLI mode, skipping browser window");
        return;
    }
    
    [self createMainWindow];
    [window center];
    [window makeKeyAndOrderFront:nil];
    
    // Start service discovery
    [self startServiceDiscovery];
}

- (NSTextField *)formLabelWithTitle:(NSString *)title frame:(NSRect)frame
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:title];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:NSRightTextAlignment];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [label setAutoresizingMask:NSViewMinYMargin];
    return AUTORELEASE(label);
}

- (NSButton *)connectButtonWithAction:(SEL)action inBoxWidth:(CGFloat)boxWidth
{
    NSButton *button = [[NSButton alloc] initWithFrame:
        NSMakeRect(boxWidth - METRICS_SPACE_16 - METRICS_BUTTON_MIN_WIDTH, METRICS_SPACE_16,
                   METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)];
    [button setTitle:@"Connect"];
    [button setTarget:self];
    [button setAction:action];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setAutoresizingMask:NSViewMinXMargin | NSViewMaxYMargin];
    return AUTORELEASE(button);
}

- (void)createMainWindow
{
    NSRect windowFrame = NSMakeRect(0, 0, kWindowWidth, 400);
    window = [[NSWindow alloc]
        initWithContentRect:windowFrame
        styleMask:(NSTitledWindowMask | NSClosableWindowMask |
                   NSMiniaturizableWindowMask | NSResizableWindowMask)
        backing:NSBackingStoreBuffered
        defer:NO];
    [window setTitle:@"Remote Desktop"];
    [window setMinSize:NSMakeSize(600, 300)];
    [window setDelegate:self];

    NSView *contentView = [window contentView];
    NSRect bounds = [contentView bounds];
    CGFloat boxHeight = NSHeight(bounds) - METRICS_CONTENT_TOP_MARGIN - METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat leftWidth = 340;
    CGFloat rightX = METRICS_CONTENT_SIDE_MARGIN + leftWidth + METRICS_SPACE_16;
    CGFloat rightWidth = NSWidth(bounds) - rightX - METRICS_CONTENT_SIDE_MARGIN;

    // Left: computers announced on the local network
    NSBox *servicesBox = [[NSBox alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN, leftWidth, boxHeight)];
    [servicesBox setTitle:@"Nearby Computers"];
    [servicesBox setAutoresizingMask:NSViewHeightSizable | NSViewMaxXMargin];
    NSSize inner = [[servicesBox contentView] frame].size;

    connectButton = RETAIN([self connectButtonWithAction:@selector(connectButtonClicked:)
                                              inBoxWidth:inner.width]);
    [connectButton setEnabled:NO];
    [servicesBox addSubview:connectButton];

    CGFloat listY = METRICS_SPACE_16 + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
    NSRect listFrame = NSMakeRect(METRICS_SPACE_16, listY, inner.width - 2 * METRICS_SPACE_16,
                                  inner.height - listY - METRICS_SPACE_8);
    NSScrollView *servicesScroll = [[NSScrollView alloc] initWithFrame:listFrame];
    [servicesScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [servicesScroll setHasVerticalScroller:YES];
    [servicesScroll setHasHorizontalScroller:NO];
    [servicesScroll setBorderType:NSBezelBorder];

    servicesTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    [servicesTable setDataSource:self];
    [servicesTable setDelegate:self];
    [servicesTable setAllowsEmptySelection:YES];
    [servicesTable setAllowsMultipleSelection:NO];
    [servicesTable setDoubleAction:@selector(tableDoubleClicked:)];
    [servicesTable setTarget:self];
    // A single column needs no header to explain it
    [servicesTable setHeaderView:nil];

    NSTableColumn *nameCol = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [nameCol setEditable:NO];
    [servicesTable addTableColumn:nameCol];
    RELEASE(nameCol);

    [servicesScroll setDocumentView:servicesTable];
    [servicesTable sizeLastColumnToFit];
    [servicesBox addSubview:servicesScroll];
    RELEASE(servicesScroll);

    emptyListHint = [[NSTextField alloc] initWithFrame:
        NSMakeRect(NSMinX(listFrame), NSMidY(listFrame) - 10, NSWidth(listFrame), 20)];
    [emptyListHint setStringValue:@"No computers found on the network."];
    [emptyListHint setBezeled:NO];
    [emptyListHint setDrawsBackground:NO];
    [emptyListHint setEditable:NO];
    [emptyListHint setSelectable:NO];
    [emptyListHint setAlignment:NSCenterTextAlignment];
    [emptyListHint setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [emptyListHint setTextColor:[NSColor disabledControlTextColor]];
    [emptyListHint setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
    [servicesBox addSubview:emptyListHint];

    [contentView addSubview:servicesBox];
    RELEASE(servicesBox);

    // Right: a computer the list does not show, by address
    NSBox *manualBox = [[NSBox alloc] initWithFrame:
        NSMakeRect(rightX, METRICS_CONTENT_BOTTOM_MARGIN, rightWidth, boxHeight)];
    [manualBox setTitle:@"Connect to Address"];
    [manualBox setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    inner = [[manualBox contentView] frame].size;

    CGFloat fieldHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    CGFloat labelWidth = 70;
    CGFloat controlX = METRICS_SPACE_16 + labelWidth + METRICS_SPACE_8;
    CGFloat controlWidth = inner.width - controlX - METRICS_SPACE_16;
    // Labels sit 3px up in a field-high row so their baseline meets the field text
    CGFloat labelHeight = fieldHeight - 3;
    CGFloat y = inner.height - METRICS_SPACE_8 - fieldHeight;

    [manualBox addSubview:[self formLabelWithTitle:@"Protocol:"
        frame:NSMakeRect(METRICS_SPACE_16, y, labelWidth, labelHeight)]];
    protocolPopup = [[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(controlX, y, controlWidth, fieldHeight) pullsDown:NO];
    [protocolPopup addItemWithTitle:@"VNC"];
    [protocolPopup addItemWithTitle:@"RDP"];
    [protocolPopup setTarget:self];
    [protocolPopup setAction:@selector(protocolChanged:)];
    [protocolPopup setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [manualBox addSubview:protocolPopup];

    y -= METRICS_SPACE_12 + fieldHeight;
    [manualBox addSubview:[self formLabelWithTitle:@"Address:"
        frame:NSMakeRect(METRICS_SPACE_16, y, labelWidth, labelHeight)]];
    hostField = [[NSTextField alloc] initWithFrame:
        NSMakeRect(controlX, y, controlWidth, fieldHeight)];
    [hostField setPlaceholderString:@"Name or IP address"];
    [hostField setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [hostField setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [manualBox addSubview:hostField];

    y -= METRICS_SPACE_12 + fieldHeight;
    [manualBox addSubview:[self formLabelWithTitle:@"Port:"
        frame:NSMakeRect(METRICS_SPACE_16, y, labelWidth, labelHeight)]];
    portField = [[NSTextField alloc] initWithFrame:NSMakeRect(controlX, y, 80, fieldHeight)];
    [portField setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [portField setAutoresizingMask:NSViewMinYMargin];
    [manualBox addSubview:portField];
    [self protocolChanged:protocolPopup];

    NSButton *manualConnectButton = [self connectButtonWithAction:@selector(manualConnectButtonClicked:)
                                                       inBoxWidth:inner.width];
    // Return connects to the typed address, the lower right button of the window
    [manualConnectButton setKeyEquivalent:@"\r"];
    [manualBox addSubview:manualConnectButton];

    [contentView addSubview:manualBox];
    RELEASE(manualBox);

    [window makeFirstResponder:hostField];
    [self updateEmptyListHint];
}

- (NSInteger)defaultPortForSelectedProtocol
{
    return ([protocolPopup indexOfSelectedItem] == 0) ? 5900 : 3389;
}

- (void)protocolChanged:(id)sender
{
    [portField setPlaceholderString:
        [NSString stringWithFormat:@"%ld", (long)[self defaultPortForSelectedProtocol]]];
}

- (void)updateEmptyListHint
{
    [emptyListHint setHidden:([discoveredServices count] > 0)];
    // Stripes behind the message would read as blank rows.
    [servicesTable setUsesAlternatingRowBackgroundColors:[emptyListHint isHidden]];
}

- (void)createMenu
{
    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"Remote Desktop"];

    NSMenuItem *appMenuItem = (NSMenuItem *)[mainMenu addItemWithTitle:@"Remote Desktop" action:NULL keyEquivalent:@""];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"Remote Desktop"];
    [appMenu addItemWithTitle:@"About Remote Desktop" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Hide Remote Desktop" action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:@"Hide Others" action:@selector(hideOtherApplications:) keyEquivalent:@""];
    [appMenu addItemWithTitle:@"Show All" action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Quit Remote Desktop" action:@selector(terminate:) keyEquivalent:@"q"];
    [mainMenu setSubmenu:appMenu forItem:appMenuItem];
    RELEASE(appMenu);

    NSMenuItem *editMenuItem = (NSMenuItem *)[mainMenu addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [mainMenu setSubmenu:editMenu forItem:editMenuItem];
    RELEASE(editMenu);

    NSMenuItem *windowMenuItem = (NSMenuItem *)[mainMenu addItemWithTitle:@"Window" action:NULL keyEquivalent:@""];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Window"];
    [windowMenu addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:@"Zoom" action:@selector(performZoom:) keyEquivalent:@""];
    [windowMenu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    [mainMenu setSubmenu:windowMenu forItem:windowMenuItem];
    [NSApp setWindowsMenu:windowMenu];
    RELEASE(windowMenu);

    [NSApp setMainMenu:mainMenu];
    RELEASE(mainMenu);
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)theApp
{
    // Don't terminate if there are active connection windows
    if ([vncWindows count] > 0 || [rdpWindows count] > 0) {
        return NO;
    }
    return YES;
}

- (void)windowWillClose:(NSNotification *)aNotification
{
    if ([aNotification object] == window) {
        [self stopServiceDiscovery];
        
        // Close all connection windows
        for (VNCWindow *vncWindow in [NSArray arrayWithArray:vncWindows]) {
            [vncWindow close];
        }
        for (RDPWindow *rdpWindow in [NSArray arrayWithArray:rdpWindows]) {
            [rdpWindow close];
        }
        
        if ([vncWindows count] == 0 && [rdpWindows count] == 0) {
            [NSApp terminate:self];
        }
    }
}

#pragma mark - Service Discovery

- (void)startServiceDiscovery
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Starting service discovery...");
    
    // Check if mDNS-SD support is available
    Class netServiceBrowserClass = NSClassFromString(@"NSNetServiceBrowser");
    if (!netServiceBrowserClass) {
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: WARNING - mDNS-SD support is not available. Network service discovery will not work.");
        return;
    }
    
    // Start VNC browser
    vncBrowser = [[NSNetServiceBrowser alloc] init];
    [vncBrowser setDelegate:self];
    [vncBrowser searchForServicesOfType:@"_rfb._tcp" inDomain:@"local"];
    
    // Start RDP browser
    rdpBrowser = [[NSNetServiceBrowser alloc] init];
    [rdpBrowser setDelegate:self];
    [rdpBrowser searchForServicesOfType:@"_rdp._tcp" inDomain:@"local"];
    
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Service discovery started for VNC and RDP");
}

- (void)stopServiceDiscovery
{
    if (vncBrowser) {
        [vncBrowser stop];
        RELEASE(vncBrowser);
        vncBrowser = nil;
    }
    
    if (rdpBrowser) {
        [rdpBrowser stop];
        RELEASE(rdpBrowser);
        rdpBrowser = nil;
    }
}

#pragma mark - UI Actions

- (void)connectButtonClicked:(id)sender
{
    NSInteger selectedRow = [servicesTable selectedRow];
    if (selectedRow >= 0 && selectedRow < (NSInteger)[discoveredServices count]) {
        RemoteService *service = [discoveredServices objectAtIndex:selectedRow];
        [self connectToService:service];
    }
}

- (void)manualConnectButtonClicked:(id)sender
{
    NSString *host = [hostField stringValue];
    if ([host length] == 0) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:@"Enter the address of the computer."];
        [alert setInformativeText:@"Type the name or IP address of the computer you want to connect to."];
        [alert runModal];
        [alert release];
        return;
    }
    
    NSString *portString = [portField stringValue];
    NSInteger port = ([portString length] > 0) ? [portString integerValue]
                                               : [self defaultPortForSelectedProtocol];

    if ([protocolPopup indexOfSelectedItem] == 0) {
        // VNC
        [self connectToVNCHost:host port:port username:nil password:nil];
    } else {
        // RDP
        [self connectToRDPHost:host port:port username:nil password:nil];
    }
}

- (void)tableDoubleClicked:(id)sender
{
    NSInteger selectedRow = [servicesTable selectedRow];
    if (selectedRow >= 0 && selectedRow < (NSInteger)[discoveredServices count]) {
        RemoteService *service = [discoveredServices objectAtIndex:selectedRow];
        [self connectToService:service];
    }
}

#pragma mark - Protocol Libraries

- (BOOL)loadLibraryForType:(RemoteServiceType)type error:(NSError **)error
{
    return type == RemoteServiceTypeVNC ? VNCLibraryLoad(error) != NULL
                                        : RDPLibraryLoad(error) != NULL;
}

/* YES once the library for connections of this type is loaded. Offers to
 * install a missing one the way every other app installs what it needs. */
- (BOOL)prepareLibraryForType:(RemoteServiceType)type
{
    NSString *name = type == RemoteServiceTypeVNC ? @"VNC" : @"RDP";
    NSError *error = nil;

    if ([self loadLibraryForType:type error:&error]) {
        return YES;
    }

    if ([error code] == RDLibraryNotInstalledError) {
        NSString *plist = [[NSBundle mainBundle]
            pathForResource:[@"Dependencies-" stringByAppendingString:name] ofType:@"plist"];
        Class<RemoteDesktopOnDemand> onDemand =
            (Class<RemoteDesktopOnDemand>)NSClassFromString(@"OnDemand");
        if (plist != nil && onDemand != Nil
            && [[onDemand missingPackagesFromPlistAtPath:plist] count] > 0) {
            if (![onDemand installPackagesFromPlistAtPath:plist
                      title:[NSString stringWithFormat:@"%@ connections", name]]) {
                // Declined, or OnDemand already said what went wrong
                return NO;
            }
            if ([self loadLibraryForType:type error:&error]) {
                return YES;
            }
        }
    }

    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:[NSString stringWithFormat:
        @"Remote Desktop cannot open %@ connections.", name]];
    [alert setInformativeText:[error localizedDescription]];
    [alert runModal];
    [alert release];
    return NO;
}

/* A connection asked for on the command line opens no other window, so
 * nothing would be left to use or to close. */
- (void)quitIfStartedForOneConnection
{
    if (_cliMode) {
        [NSApp terminate:nil];
    }
}

#pragma mark - Connection Management

- (void)connectToService:(RemoteService *)service
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Connecting to service: %@ (%@:%ld)", 
          [service name], [service hostname], (long)[service port]);
    
    if ([service type] == RemoteServiceTypeVNC) {
        [self connectToVNCHost:[service hostname] port:[service port] username:nil password:nil serviceName:[service name]];
    } else if ([service type] == RemoteServiceTypeRDP) {
        [self connectToRDPHost:[service hostname] port:[service port] username:nil password:nil serviceName:[service name]];
    }
}

- (void)connectToVNCHost:(NSString *)hostname port:(NSInteger)port username:(NSString *)username password:(NSString *)password
{
    [self connectToVNCHost:hostname port:port username:username password:password headless:NO serviceName:nil];
}

- (void)connectToVNCHost:(NSString *)hostname port:(NSInteger)port username:(NSString *)username password:(NSString *)password serviceName:(NSString *)serviceName
{
    [self connectToVNCHost:hostname port:port username:username password:password headless:NO serviceName:serviceName];
}

- (void)connectToVNCHost:(NSString *)hostname port:(NSInteger)port username:(NSString *)username password:(NSString *)password headless:(BOOL)headless
{
    [self connectToVNCHost:hostname port:port username:username password:password headless:headless serviceName:nil];
}

- (void)connectToVNCHost:(NSString *)hostname port:(NSInteger)port username:(NSString *)username password:(NSString *)password headless:(BOOL)headless serviceName:(NSString *)serviceName
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Opening VNC connection to %@:%ld%@", hostname, (long)port, headless ? @" [headless]" : @"");

    if (![self prepareLibraryForType:RemoteServiceTypeVNC]) {
        [self quitIfStartedForOneConnection];
        return;
    }

    NSRect contentRect = NSMakeRect(0, 0, 800, 600);
    VNCWindow *vncWindow = [[VNCWindow alloc] initWithContentRect:contentRect 
                                                         hostname:hostname 
                                                             port:port 
                                                         username:username
                                                         password:password];
    [vncWindow setHeadlessMode:headless];
    [vncWindow setVncDelegate:self];
    if (serviceName) {
        [vncWindow setTitle:serviceName];
    }
    if (!headless) {
        [vncWindow center];
    }
    [vncWindow connectToVNC];
    
    [vncWindows addObject:vncWindow];
    [vncWindow release];
}

- (void)connectToRDPHost:(NSString *)hostname port:(NSInteger)port 
                username:(NSString *)username password:(NSString *)password
{
    [self connectToRDPHost:hostname port:port username:username password:password serviceName:nil];
}

- (void)connectToRDPHost:(NSString *)hostname port:(NSInteger)port 
                username:(NSString *)username password:(NSString *)password serviceName:(NSString *)serviceName
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Opening RDP connection to %@:%ld", hostname, (long)port);
    
    if (![self prepareLibraryForType:RemoteServiceTypeRDP]) {
        [self quitIfStartedForOneConnection];
        return;
    }
    
    NSRect contentRect = NSMakeRect(0, 0, 1024, 768);
    RDPWindow *rdpWindow = [[RDPWindow alloc] initWithContentRect:contentRect 
                                                         hostname:hostname 
                                                             port:port 
                                                         username:username 
                                                         password:password];
    [rdpWindow setRdpDelegate:self];
    if (serviceName) {
        [rdpWindow setTitle:serviceName];
    }
    [rdpWindow center];
    // Note: Window will be shown after successful connection via rdpClient:didConnect:
    [rdpWindow connectToRDP];
    
    [rdpWindows addObject:rdpWindow];
    [rdpWindow release];
}

#pragma mark - Command Line Connection

- (void)connectFromCommandLine:(NSString *)hostname protocol:(NSString *)protocol username:(NSString *)username password:(NSString *)password
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Command line auto-connect to %@ via %@ (username: %@, password: %@)", 
          hostname,
          [protocol uppercaseString],
          username ? username : @"(none)",
          password ? @"<provided>" : @"(none)");
    
    // Determine protocol and use appropriate connection method
    BOOL isRDP = [[protocol lowercaseString] isEqual:@"rdp"];
    
    if (isRDP) {
        // RDP connection on default port 3389
        NSInteger port = 3389;
        [self connectToRDPHost:hostname port:port username:username password:password];
    } else {
        // VNC connection on default port 5900 (default)
        NSInteger port = 5900;
        [self connectToVNCHost:hostname port:port username:username password:password headless:YES];
    }
}

#pragma mark - NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return [discoveredServices count];
}

- (id)tableView:(NSTableView *)tableView
  objectValueForTableColumn:(NSTableColumn *)tableColumn
  row:(NSInteger)row
{
    if (row < 0 || row >= (NSInteger)[discoveredServices count]) {
        return nil;
    }
    
    RemoteService *service = [discoveredServices objectAtIndex:row];
    NSString *identifier = [tableColumn identifier];
    
    if ([identifier isEqual:@"name"]) {
        return [NSString stringWithFormat:@"%@ (%@)", [service name], [service typeString]];
    } else if ([identifier isEqual:@"type"]) {
        return [service typeString];
    } else if ([identifier isEqual:@"host"]) {
        return [service hostname] ? [service hostname] : @"(resolving...)";
    }
    
    return nil;
}

#pragma mark - NSTableViewDelegate

- (void)tableViewSelectionDidChange:(NSNotification *)aNotification
{
    NSInteger selectedRow = [servicesTable selectedRow];
    
    if (selectedRow >= 0 && selectedRow < (NSInteger)[discoveredServices count]) {
        RemoteService *service = [discoveredServices objectAtIndex:selectedRow];
        
        NSMutableString *details = [[NSMutableString alloc] init];
        [details appendFormat:@"Name: %@\n", [service name]];
        [details appendFormat:@"Type: %@\n", [service typeString]];
        [details appendFormat:@"Host: %@\n", [service hostname] ? [service hostname] : @"(resolving...)"];
        [details appendFormat:@"Port: %ld\n", (long)[service port]];
        
        if ([service netService]) {
            NSNetService *netService = [service netService];
            [details appendFormat:@"Domain: %@\n", [netService domain]];
            
            NSArray *addresses = [netService addresses];
            if ([addresses count] > 0) {
                [details appendString:@"\nAddresses:\n"];
                for (NSData *addr in addresses) {
                    [details appendFormat:@"  %@\n", addr];
                }
            }
        }
        
        [details appendString:@"\nDouble-click or press Connect to open a session."];
        
        RELEASE(details);
        
        [connectButton setEnabled:YES];
    } else {
        [connectButton setEnabled:NO];
    }
}

#pragma mark - NSNetServiceBrowserDelegate

- (void)netServiceBrowserWillSearch:(NSNetServiceBrowser *)aNetServiceBrowser
{
    if (aNetServiceBrowser == vncBrowser) {
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Starting VNC service discovery...");
    } else if (aNetServiceBrowser == rdpBrowser) {
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Starting RDP service discovery...");
    }
}

- (void)netServiceBrowserDidStopSearch:(NSNetServiceBrowser *)aNetServiceBrowser
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Service browser stopped");
}

- (BOOL)serviceAlreadyExists:(NSNetService *)aNetService withType:(RemoteServiceType)serviceType
{
    // Check for existing service by NetService object first
    for (RemoteService *existing in discoveredServices) {
        if ([existing netService] == aNetService) {
            return YES;
        }
    }
    
    return NO;
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)aNetServiceBrowser
           didFindService:(NSNetService *)aNetService
               moreComing:(BOOL)moreComing
{
    NSString *type = [aNetService type];
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Found service: %@ (type: %@)", [aNetService name], type);
    
    // Determine service type
    RemoteServiceType serviceType = RemoteServiceTypeUnknown;
    if ([type hasPrefix:@"_rfb."]) {
        serviceType = RemoteServiceTypeVNC;
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Detected VNC service");
    } else if ([type hasPrefix:@"_rdp."]) {
        serviceType = RemoteServiceTypeRDP;
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Detected RDP service (Windows Remote Desktop or compatible)");
    } else {
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Warning - Unknown service type: %@", type);
    }
    
    // Check for duplicates by NetService object
    if ([self serviceAlreadyExists:aNetService withType:serviceType]) {
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: Service already in list, skipping: %@", [aNetService name]);
        return;
    }
    
    // Create a new RemoteService
    RemoteService *service = [[RemoteService alloc] init];
    [service setName:[aNetService name]];
    [service setNetService:aNetService];
    [service setType:serviceType];
    
    // Set default ports based on service type
    switch (serviceType) {
        case RemoteServiceTypeVNC:
            [service setPort:5900];
            break;
        case RemoteServiceTypeRDP:
            [service setPort:3389];
            break;
        default:
            [service setPort:0];
            break;
    }
    
    // Start resolving the service to get hostname and actual port
    [aNetService setDelegate:self];
    [aNetService resolveWithTimeout:10.0];
    
    [discoveredServices addObject:service];
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Added service to list (total: %lu)", (unsigned long)[discoveredServices count]);
    RELEASE(service);
    
    [servicesTable reloadData];
    [self updateEmptyListHint];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)aNetServiceBrowser
         didRemoveService:(NSNetService *)aNetService
               moreComing:(BOOL)moreComing
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Service removed: %@ (type: %@)", [aNetService name], [aNetService type]);
    
    // Use a copy of the array to safely remove items during iteration
    NSArray *servicesCopy = [NSArray arrayWithArray:discoveredServices];
    for (RemoteService *service in servicesCopy) {
        if ([service netService] == aNetService) {
            NSDebugLLog(@"gwcomp", @"RemoteDesktop: Removing %@ from service list", [service name]);
            [discoveredServices removeObject:service];
            break;
        }
    }
    
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Services remaining: %lu", (unsigned long)[discoveredServices count]);
    [servicesTable reloadData];
    [self updateEmptyListHint];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)aNetServiceBrowser
             didNotSearch:(NSDictionary *)errorDict
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Service discovery error: %@", errorDict);
}

#pragma mark - NSNetServiceDelegate

- (void)netServiceDidResolveAddress:(NSNetService *)sender
{
    NSString *hostname = [sender hostName];
    NSInteger port = [sender port];
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Service resolved: %@ -> %@:%ld", 
          [sender name], hostname, (long)port);
    
    // Update the RemoteService with resolved information
    RemoteService *resolvedService = nil;
    for (RemoteService *service in discoveredServices) {
        if ([service netService] == sender) {
            [service setHostname:hostname];
            [service setPort:port];
            resolvedService = service;
            NSDebugLLog(@"gwcomp", @"RemoteDesktop: Updated %@ (%@) - %@:%ld", 
                  [service name], [service typeString], hostname, (long)port);
            break;
        }
    }
    
    if (resolvedService) {
        // Check for duplicate services with same hostname, port, and type
        NSMutableArray *toRemove = [[NSMutableArray alloc] init];
        for (RemoteService *service in discoveredServices) {
            // Skip the service we just resolved
            if (service == resolvedService) continue;
            
            // If another service has the same hostname, port, and type, mark it for removal
            if ([service hostname] && [resolvedService hostname] &&
                [[service hostname] isEqual:[resolvedService hostname]] &&
                [service port] == [resolvedService port] &&
                [service type] == [resolvedService type]) {
                NSDebugLLog(@"gwcomp", @"RemoteDesktop: Found duplicate service: %@ (same as %@)", 
                      [service name], [resolvedService name]);
                [toRemove addObject:service];
            }
        }
        
        // Remove duplicates
        if ([toRemove count] > 0) {
            NSDebugLLog(@"gwcomp", @"RemoteDesktop: Removing %lu duplicate services", (unsigned long)[toRemove count]);
            [discoveredServices removeObjectsInArray:toRemove];
        }
        [toRemove release];
    }
    
    [servicesTable reloadData];
    [self updateEmptyListHint];
    
    // Update details if this service is selected
    NSInteger selectedRow = [servicesTable selectedRow];
    if (selectedRow >= 0 && selectedRow < (NSInteger)[discoveredServices count]) {
        RemoteService *selectedService = [discoveredServices objectAtIndex:selectedRow];
        if ([selectedService netService] == sender) {
            [self tableViewSelectionDidChange:nil];
        }
    }
}

- (void)netService:(NSNetService *)sender didNotResolve:(NSDictionary *)errorDict
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: Failed to resolve service %@: %@", [sender name], errorDict);
}

#pragma mark - VNCWindowDelegate

- (void)vncWindowWillClose:(VNCWindow *)vncWindow
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: VNC window closing");
    [vncWindows removeObject:vncWindow];
}

#pragma mark - RDPWindowDelegate

- (void)rdpWindowWillClose:(RDPWindow *)rdpWindow
{
    NSDebugLLog(@"gwcomp", @"RemoteDesktop: RDP window closing");
    [rdpWindows removeObject:rdpWindow];
}

@end
