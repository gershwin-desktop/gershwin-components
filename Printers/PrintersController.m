/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "PrintersController.h"
#import "PrinterOptionsPanel.h"
#import "CupsSystemGroups.h"
#import "CupsAuthentication.h"
#import "PrinterListing.h"
#include <cups/cups.h>
#include <cups/adminutil.h>
#include <cups/ppd.h>
#include <unistd.h>
#include <grp.h>
#include <pwd.h>
#include <sys/utsname.h>
#import "AppearanceMetrics.h"

@class PrintersController;

/* The pane view. When the host window gives us a width (which is not the
   560px base we built at), re-lay out the group boxes so the left/right
   margins to the window edge stay symmetric. */
@interface PrintersMainView : NSView
{
    PrintersController *_layoutOwner;
}
@end

@implementation PrintersMainView
- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    [_layoutOwner relayoutWithWidth:newSize.width];
}
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if ([self window] && [self superview]) {
        /* GNUstep's setFrame: bypasses setFrameSize:, so re-lay out explicitly */
        [self setFrame:[[self superview] bounds]];
        [_layoutOwner relayoutWithWidth:[self bounds].size.width];
    }
}
- (void)setLayoutOwner:(PrintersController *)owner
{
    _layoutOwner = owner;
}
@end

#pragma mark - PrinterInfo Implementation

@implementation PrinterInfo

@synthesize name, displayName, location, makeModel, deviceURI, state;
@synthesize isDefault, isShared, acceptingJobs, jobCount;

- (id)init
{
    self = [super init];
    if (self) {
        name = nil;
        displayName = nil;
        location = nil;
        makeModel = nil;
        deviceURI = nil;
        state = nil;
        isDefault = NO;
        isShared = NO;
        acceptingJobs = YES;
        jobCount = 0;
    }
    return self;
}

- (void)dealloc
{
    [name release];
    [displayName release];
    [location release];
    [makeModel release];
    [deviceURI release];
    [state release];
    [super dealloc];
}

@end

#pragma mark - PrintJobInfo Implementation

@implementation PrintJobInfo

@synthesize jobId, printerName, title, user, state, size, creationTime;

- (id)init
{
    self = [super init];
    if (self) {
        jobId = 0;
        printerName = nil;
        title = nil;
        user = nil;
        state = nil;
        size = 0;
        creationTime = nil;
    }
    return self;
}

- (void)dealloc
{
    [printerName release];
    [title release];
    [user release];
    [state release];
    [creationTime release];
    [super dealloc];
}

@end

#pragma mark - DiscoveredDevice Implementation

@implementation DiscoveredDevice

@synthesize deviceClass, deviceId, deviceInfo, deviceMakeModel, deviceURI, deviceLocation;

- (id)init
{
    self = [super init];
    if (self) {
        deviceClass = nil;
        deviceId = nil;
        deviceInfo = nil;
        deviceMakeModel = nil;
        deviceURI = nil;
        deviceLocation = nil;
    }
    return self;
}

- (void)dealloc
{
    [deviceClass release];
    [deviceId release];
    [deviceInfo release];
    [deviceMakeModel release];
    [deviceURI release];
    [deviceLocation release];
    [super dealloc];
}

@end

#pragma mark - Device Discovery Callback

// Context for device discovery callback
typedef struct {
    NSMutableArray *devices;
    PrintersController *controller;
} DeviceCallbackContext;

// Callback function for cupsGetDevices (CUPS 1.4+)
static void deviceCallback(const char *device_class,
                          const char *device_id,
                          const char *device_info,
                          const char *device_make_and_model,
                          const char *device_uri,
                          const char *device_location,
                          void *user_data)
{
    DeviceCallbackContext *ctx = (DeviceCallbackContext *)user_data;
    
    if (!ctx || !ctx->devices) {
        return;
    }
    
    DiscoveredDevice *device = [[DiscoveredDevice alloc] init];
    
    if (device_class) {
        [device setDeviceClass:[NSString stringWithUTF8String:device_class]];
    }
    if (device_id) {
        [device setDeviceId:[NSString stringWithUTF8String:device_id]];
    }
    if (device_info) {
        [device setDeviceInfo:[NSString stringWithUTF8String:device_info]];
    }
    if (device_make_and_model) {
        [device setDeviceMakeModel:[NSString stringWithUTF8String:device_make_and_model]];
    }
    if (device_uri) {
        [device setDeviceURI:[NSString stringWithUTF8String:device_uri]];
    }
    if (device_location) {
        [device setDeviceLocation:[NSString stringWithUTF8String:device_location]];
    }
    
    [ctx->devices addObject:device];
    [device release];
    
    NSDebugLLog(@"gwcomp", @"[Printers] Discovered device: %s (%s)", device_info, device_uri);
}

#pragma mark - PrintersController Implementation

@interface PrintersController ()
/* Layout helpers (HIG group boxes and rows). */
- (NSButton *)buttonWithTitle:(NSString *)title
                       action:(SEL)action
                        square:(BOOL)square;
@end

@implementation PrintersController

- (id)init
{
    self = [super init];
    if (self) {
        printers = [[NSMutableArray alloc] init];
        jobs = [[NSMutableArray alloc] init];
        discoveredDevices = [[NSMutableArray alloc] init];
        selectedPrinter = nil;
        selectedJob = nil;
        isDiscovering = NO;
        cupsAvailable = NO;
        userInLpadminGroup = NO;
        /* CUPS asks the user for a password before it lets a member of its
           admin group change printers; this lets it ask in a window. */
        [CupsAuthentication install];
        privilegeWarningShown = NO;
    }
    return self;
}

/* Kept out of init and createMainView because the host builds panes
   without selecting them (e.g. to index them for search), and connecting
   to cupsd can block for up to 30 seconds. */
- (void)checkCupsAndPrivileges
{
    cupsAvailable = [self isCupsAvailable];
    NSDebugLLog(@"gwcomp", @"[Printers] CUPS available: %@", cupsAvailable ? @"YES" : @"NO");

    userInLpadminGroup = [self isUserInLpadminGroup];
    NSDebugLLog(@"gwcomp", @"[Printers] User in lpadmin group: %@", userInLpadminGroup ? @"YES" : @"NO");

    /* Only Add depends on privileges here; the other printer buttons are
       driven by the table selection in updateButtonStates. */
    [addButton setEnabled:userInLpadminGroup];
}

- (void)dealloc
{
    [printers release];
    [jobs release];
    [discoveredDevices release];
    [mainView release];
    [printerTable release];
    [jobTable release];
    [printerScroll release];
    [jobScroll release];
    [addButton release];
    [removeButton release];
    [defaultButton release];
    [optionsButton release];
    [cancelJobButton release];
    [pauseJobButton release];
    [statusLabel release];
    [emptyListLabel release];
    [printerInfoLabel release];
    [privilegeWarningLabel release];
    [addPrinterPanel release];
    [optionsPanel close];
    [optionsPanel release];
    [deviceTable release];
    [deviceScroll release];
    [printerNameField release];
    [printerLocationField release];
    [driverPopup release];
    [discoverButton release];
    [discoverProgress release];
    [deviceEmptyLabel release];
    [super dealloc];
}

/* Tells apart a missing CUPS (OnDemand offers it) from one that is
   installed but stopped, so the empty list names the right remedy. */
- (NSString *)cupsMissingMessage
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *paths = [NSArray arrayWithObjects:@"/usr/sbin/cupsd",
                      @"/usr/local/sbin/cupsd", nil];
    for (NSString *path in paths) {
        if ([fm isExecutableFileAtPath:path]) {
            return PPLocalizedString(@"Printing is not available because the printing service is stopped.");
        }
    }
    return PPLocalizedString(@"Printing is not available because the printing service is not installed.");
}

- (BOOL)isCupsAvailable
{
    // Try to connect to CUPS server
    http_t *http = httpConnect2(cupsServer(), ippPort(), NULL, AF_UNSPEC,
                                cupsEncryption(), 1, 30000, NULL);
    if (http) {
        httpClose(http);
        return YES;
    }
    return NO;
}

/* The groups CUPS lets manage printers, from this system's own configuration:
   lpadmin on Debian, sys on Arch, wheel on the BSDs.  Only those the system
   defines are returned, nil when it has no CUPS configuration. */
- (NSArray *)adminGroupNames
{
    NSArray *configured = [CupsSystemGroups systemGroups];
    if (configured == nil) {
        return nil;
    }
    NSMutableArray *existing = [NSMutableArray array];
    for (NSString *name in configured) {
        if (getgrnam([name UTF8String]) != NULL) {
            [existing addObject:name];
        }
    }
    return existing;
}

/* The one to name in a message: the first of them. */
- (NSString *)getAdminGroupName
{
    return [[self adminGroupNames] firstObject];
}

/* Whether the user belongs to one of them. */
- (BOOL)isUserInLpadminGroup
{
    int count = getgroups(0, NULL);
    if (count <= 0) {
        return NO;
    }
    gid_t *groups = malloc(count * sizeof(gid_t));
    count = getgroups(count, groups);
    BOOL found = NO;
    for (NSString *name in [self adminGroupNames]) {
        gid_t adminGid = getgrnam([name UTF8String])->gr_gid;
        for (int i = 0; i < count && !found; i++) {
            found = (groups[i] == adminGid);
        }
    }
    free(groups);
    return found;
}

/* What to tell a user who may not manage printers; the command is the one the
   system's own tools take. */
- (NSString *)privilegeHint
{
    NSString *group = [self getAdminGroupName];
    if (group == nil) {
        return PPLocalizedString(@"Ask an administrator to let you manage printers.");
    }
    NSString *user = [NSString stringWithUTF8String:getenv("USER") ?: "$USER"];
    struct utsname unameData;
    NSString *command;
    if (uname(&unameData) == 0 && strcmp(unameData.sysname, "Linux") == 0) {
        command = [NSString stringWithFormat:@"sudo usermod -a -G %@ %@", group, user];
    } else if (uname(&unameData) == 0 && strcmp(unameData.sysname, "OpenBSD") == 0) {
        command = [NSString stringWithFormat:@"doas usermod -G %@ %@", group, user];
    } else {
        command = [NSString stringWithFormat:@"sudo pw groupmod %@ -m %@", group, user];
    }
    return [NSString stringWithFormat:
        PPLocalizedString(@"To manage printers, you must be a member of the '%@' group. "
        @"Run this command, then log out and back in:\n\n%@"), group, command];
}

- (void)showPrivilegeWarningIfNeeded
{
    /* Group membership cannot change without a new login, so repeating the
       modal alert on every selection would only nag. */
    if (privilegeWarningShown) {
        return;
    }
    if (!userInLpadminGroup && cupsAvailable) {
        privilegeWarningShown = YES;
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"Insufficient Privileges")];
        [alert setInformativeText:[self privilegeHint]];
        [alert addButtonWithTitle:@"OK"];
        [alert setAlertStyle:NSWarningAlertStyle];
        [alert runModal];
        [alert release];
    }
}

/* Shared by the initial build and every relayout. */
static const CGFloat kStatusHeight = 18.0;
static const CGFloat kJobTableHeight = 80.0;
static const CGFloat kMiniButtonWidth = 28.0;

- (NSView *)createMainView
{
    if (mainView) {
        return mainView;
    }

    mainView = [[PrintersMainView alloc] initWithFrame:NSMakeRect(0, 0, 560, 440)];
    [(PrintersMainView *)mainView setLayoutOwner:self];
    [mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    /* ---- Printer table ---- */
    printerScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [printerScroll setHasVerticalScroller:YES];
    [printerScroll setHasHorizontalScroller:NO];
    [printerScroll setBorderType:NSBezelBorder];
    [mainView addSubview:printerScroll];

    printerTable = [[NSTableView alloc] initWithFrame:[printerScroll bounds]];
    [printerTable setDelegate:self];
    [printerTable setDataSource:self];
    [printerTable setAllowsMultipleSelection:NO];
    [printerTable setAllowsEmptySelection:YES];
    [self addPrinterTableColumnsToTable:printerTable];
    [printerScroll setDocumentView:printerTable];

    /* Added after the scroll view so it draws on top of the empty list. */
    emptyListLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [emptyListLabel setStringValue:PPLocalizedString(@"No printers are set up. Click + to add one.")];
    [emptyListLabel setBezeled:NO];
    [emptyListLabel setEditable:NO];
    [emptyListLabel setSelectable:NO];
    [emptyListLabel setDrawsBackground:NO];
    [emptyListLabel setAlignment:NSCenterTextAlignment];
    [emptyListLabel setTextColor:[NSColor disabledControlTextColor]];
    [emptyListLabel sizeToFit];
    [mainView addSubview:emptyListLabel];

    /* ---- Printer action row: [+][-] Make Default, Options... ---- */
    addButton = [self buttonWithTitle:@"+" action:@selector(addPrinter:) square:YES];
    removeButton = [self buttonWithTitle:@"-" action:@selector(removePrinter:) square:YES];
    [removeButton setEnabled:NO];
    defaultButton = [self buttonWithTitle:PPLocalizedString(@"Make Default") action:@selector(setDefaultPrinter:) square:NO];
    [defaultButton setEnabled:NO];
    optionsButton = [self buttonWithTitle:PPLocalizedString(@"Options...") action:@selector(showPrinterOptions:) square:NO];
    [optionsButton setEnabled:NO];

    /* ---- Job table ---- */
    jobScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [jobScroll setHasVerticalScroller:YES];
    [jobScroll setHasHorizontalScroller:NO];
    [jobScroll setBorderType:NSBezelBorder];
    [mainView addSubview:jobScroll];

    jobTable = [[NSTableView alloc] initWithFrame:[jobScroll bounds]];
    [jobTable setDelegate:self];
    [jobTable setDataSource:self];
    [jobTable setAllowsMultipleSelection:NO];
    [jobTable setAllowsEmptySelection:YES];
    [self addJobTableColumnsToTable:jobTable];
    [jobScroll setDocumentView:jobTable];

    /* ---- Job action row: Cancel Job, Hold Job ---- */
    cancelJobButton = [self buttonWithTitle:PPLocalizedString(@"Cancel Job") action:@selector(cancelJob:) square:NO];
    [cancelJobButton setEnabled:NO];
    pauseJobButton = [self buttonWithTitle:PPLocalizedString(@"Hold Job") action:@selector(pauseResumeJob:) square:NO];
    [pauseJobButton setEnabled:NO];

    /* ---- Status label at the bottom ---- */
    statusLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [statusLabel setStringValue:@""];
    [statusLabel setBezeled:NO];
    [statusLabel setEditable:NO];
    [statusLabel setSelectable:NO];
    [statusLabel setDrawsBackground:NO];
    [statusLabel setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [statusLabel setTextColor:[NSColor disabledControlTextColor]];
    [mainView addSubview:statusLabel];

    [self relayoutWithWidth:NSWidth([mainView bounds])];
    return mainView;
}

/* Lays out the pane for the given width. Positions are computed bottom-up
   and explicitly so nothing relies on autoresizing quirks: status, job
   buttons, job table (butts against its buttons), printer buttons, printer
   table (butts against its buttons). */
- (void)relayoutWithWidth:(CGFloat)width
{
    if (statusLabel == nil) {
        return;
    }
    const CGFloat sideMargin = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat buttonH = METRICS_BUTTON_HEIGHT;
    const CGFloat pushW = METRICS_BUTTON_MIN_WIDTH;
    const CGFloat height = NSHeight([mainView bounds]);
    const CGFloat contentW = width - 2 * sideMargin;

    CGFloat statusY = METRICS_SPACE_12;
    CGFloat jobButtonsY = statusY + kStatusHeight + METRICS_SPACE_8;
    CGFloat jobTableBottom = jobButtonsY + buttonH;
    CGFloat printerButtonsY = jobTableBottom + kJobTableHeight + METRICS_SPACE_8;
    CGFloat printerTableBottom = printerButtonsY + buttonH;
    CGFloat printerTableTop = height - METRICS_CONTENT_TOP_MARGIN;

    [statusLabel setFrame:NSMakeRect(sideMargin, statusY, contentW, kStatusHeight)];
    NSRect printerFrame = NSMakeRect(sideMargin, printerTableBottom, contentW,
                                     printerTableTop - printerTableBottom);
    [printerScroll setFrame:printerFrame];
    [jobScroll setFrame:NSMakeRect(sideMargin, jobTableBottom, contentW, kJobTableHeight)];

    NSRect hint = [emptyListLabel frame];
    hint.size.width = contentW;
    hint.origin.x = sideMargin;
    hint.origin.y = floor(NSMidY(printerFrame) - NSHeight(hint) / 2);
    [emptyListLabel setFrame:hint];

    CGFloat x = sideMargin;
    [addButton setFrame:NSMakeRect(x, printerButtonsY, kMiniButtonWidth, buttonH)];
    x += kMiniButtonWidth - 1;   /* the two 1 px outlines coincide */
    [removeButton setFrame:NSMakeRect(x, printerButtonsY, kMiniButtonWidth, buttonH)];
    x += kMiniButtonWidth + METRICS_SPACE_12;
    [defaultButton setFrame:NSMakeRect(x, printerButtonsY, pushW, buttonH)];
    x += pushW + METRICS_BUTTON_HORIZ_INTERSPACE;
    [optionsButton setFrame:NSMakeRect(x, printerButtonsY, pushW, buttonH)];

    x = sideMargin;
    [cancelJobButton setFrame:NSMakeRect(x, jobButtonsY, pushW, buttonH)];
    x += pushW + METRICS_BUTTON_HORIZ_INTERSPACE;
    [pauseJobButton setFrame:NSMakeRect(x, jobButtonsY, pushW, buttonH)];
}

/* A push button; square = rectangular (NSRegularSquareBezelStyle) for the
   "+"/"-" row, rounded otherwise. */
- (NSButton *)buttonWithTitle:(NSString *)title
                       action:(SEL)action
                        square:(BOOL)square
{
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setTitle:title];
    [button setButtonType:NSMomentaryPushInButton];
    [button setBezelStyle:square ? NSRegularSquareBezelStyle : NSRoundedBezelStyle];
    [button setTarget:self];
    [button setAction:action];
    [mainView addSubview:button];
    return button;
}

/* Add the printer table columns (name / status / jobs / default). */
- (void)addPrinterTableColumnsToTable:(NSTableView *)table
{
    NSTableColumn *col;
    col = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [col setTitle:PPLocalizedString(@"Name")];
    [col setWidth:140];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
    col = [[NSTableColumn alloc] initWithIdentifier:@"status"];
    [col setTitle:PPLocalizedString(@"Status")];
    [col setWidth:80];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
    col = [[NSTableColumn alloc] initWithIdentifier:@"jobs"];
    [col setTitle:PPLocalizedString(@"Jobs")];
    [col setWidth:50];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
    col = [[NSTableColumn alloc] initWithIdentifier:@"default"];
    [col setTitle:PPLocalizedString(@"Default")];
    [col setWidth:50];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
}

/* Add the job table columns (ID / document / user / status). */
- (void)addJobTableColumnsToTable:(NSTableView *)table
{
    NSTableColumn *col;
    col = [[NSTableColumn alloc] initWithIdentifier:@"jobId"];
    [col setTitle:@"ID"];
    [col setWidth:40];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
    col = [[NSTableColumn alloc] initWithIdentifier:@"title"];
    [col setTitle:PPLocalizedString(@"Document")];
    [col setWidth:180];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
    col = [[NSTableColumn alloc] initWithIdentifier:@"user"];
    [col setTitle:PPLocalizedString(@"User")];
    [col setWidth:80];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
    col = [[NSTableColumn alloc] initWithIdentifier:@"status"];
    [col setTitle:PPLocalizedString(@"Status")];
    [col setWidth:80];
    [col setEditable:NO];
    [table addTableColumn:col];
    [col release];
}

#pragma mark - Refresh Methods

/* The destinations CUPS reports (printers and classes) as dictionaries: name,
   info, location, makeModel, deviceURI, state, accepting, shared and, for a
   class, members.  A request of its own rather than cupsGetDests, whose
   options carry no state for a printer CUPS discovered on the network. */
- (NSArray *)destinationRecords
{
    static const char *wanted[] = {
        "printer-name", "printer-info", "printer-location", "printer-make-and-model",
        "device-uri", "printer-state", "printer-is-accepting-jobs", "printer-is-shared",
        "member-names"
    };
    ipp_t *request = ippNewRequest(IPP_OP_CUPS_GET_PRINTERS);
    ippAddStrings(request, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "requested-attributes",
                  (int)(sizeof(wanted) / sizeof(wanted[0])), NULL, wanted);
    ipp_t *response = cupsDoRequest(CUPS_HTTP_DEFAULT, request, "/");
    NSMutableArray *records = [NSMutableArray array];
    if (response == NULL) {
        return records;
    }
    NSMutableDictionary *current = nil;
    for (ipp_attribute_t *attribute = ippFirstAttribute(response); ;
         attribute = ippNextAttribute(response)) {
        const char *attributeName = attribute ? ippGetName(attribute) : NULL;
        if (attributeName == NULL) {
            // A separator between printers, or the end
            if ([current objectForKey:@"name"] != nil) {
                [records addObject:current];
            }
            current = nil;
            if (attribute == NULL) {
                break;
            }
            continue;
        }
        if (ippGetGroupTag(attribute) != IPP_TAG_PRINTER) {
            continue;
        }
        if (current == nil) {
            current = [NSMutableDictionary dictionary];
        }
        NSString *key = nil;
        id value = nil;
        if (strcmp(attributeName, "printer-name") == 0) {
            key = @"name";
        } else if (strcmp(attributeName, "printer-info") == 0) {
            key = @"info";
        } else if (strcmp(attributeName, "printer-location") == 0) {
            key = @"location";
        } else if (strcmp(attributeName, "printer-make-and-model") == 0) {
            key = @"makeModel";
        } else if (strcmp(attributeName, "device-uri") == 0) {
            key = @"deviceURI";
        } else if (strcmp(attributeName, "printer-state") == 0) {
            [current setObject:[NSNumber numberWithInt:ippGetInteger(attribute, 0)] forKey:@"state"];
        } else if (strcmp(attributeName, "printer-is-accepting-jobs") == 0) {
            [current setObject:[NSNumber numberWithBool:ippGetBoolean(attribute, 0)] forKey:@"accepting"];
        } else if (strcmp(attributeName, "printer-is-shared") == 0) {
            [current setObject:[NSNumber numberWithBool:ippGetBoolean(attribute, 0)] forKey:@"shared"];
        } else if (strcmp(attributeName, "member-names") == 0) {
            NSMutableArray *members = [NSMutableArray array];
            for (int i = 0; i < ippGetCount(attribute); i++) {
                [members addObject:[NSString stringWithUTF8String:ippGetString(attribute, i, NULL)]];
            }
            [current setObject:members forKey:@"members"];
        }
        if (key != nil) {
            const char *text = ippGetString(attribute, 0, NULL);
            value = text ? [NSString stringWithUTF8String:text] : nil;
            if (value != nil) {
                [current setObject:value forKey:key];
            }
        }
    }
    ippDelete(response);
    return records;
}

- (void)refreshPrinters:(NSTimer *)timer
{
    if (!cupsAvailable) {
        /* The pane stays open without cupsd, and the service can arrive while
           it is: OnDemand installs it from this bundle's Dependencies.plist
           when the pane is selected. */
        cupsAvailable = [self isCupsAvailable];
        if (!cupsAvailable) {
            /* Without cupsd nothing can be added, so + stays off and the
               empty list says why instead of inviting a click. */
            [addButton setEnabled:NO];
            [emptyListLabel setStringValue:[self cupsMissingMessage]];
            [self setEmptyLabel:emptyListLabel ofTable:printerTable hidden:NO];
            [statusLabel setStringValue:@""];
            [self updateButtonStates];
            [self updateJobButtonStates];
            return;
        }
        [addButton setEnabled:userInLpadminGroup];
    }
    /* Set on every pass: willSelect may have found cupsd again after this
       label explained that it was missing. */
    [emptyListLabel setStringValue:PPLocalizedString(@"No printers are set up. Click + to add one.")];
    
    NSDebugLLog(@"gwcomp", @"[Printers] Refreshing printer list...");
    
    // Every printer and class CUPS has, with the state it reports for each
    NSArray *records = [self destinationRecords];
    NSArray *visibleNames = [PrinterListing visibleNamesFromEntries:records];
    NSString *defaultName = nil;
    const char *defaultDestination = cupsGetDefault();
    if (defaultDestination) {
        defaultName = [NSString stringWithUTF8String:defaultDestination];
    }

    // Store the currently selected printer name
    NSString *selectedName = nil;
    if (selectedPrinter) {
        selectedName = [[selectedPrinter name] retain];
    }

    [printers removeAllObjects];
    selectedPrinter = nil;

    for (NSDictionary *record in records) {
        NSString *name = [record objectForKey:@"name"];
        if (![visibleNames containsObject:name]) {
            continue;
        }
        PrinterInfo *printer = [[PrinterInfo alloc] init];
        [printer setName:name];
        [printer setIsDefault:[name isEqualToString:defaultName]];
        [printer setDisplayName:[record objectForKey:@"info"] ?: name];
        [printer setLocation:[record objectForKey:@"location"]];
        [printer setMakeModel:[record objectForKey:@"makeModel"]];
        [printer setDeviceURI:[record objectForKey:@"deviceURI"]];
        switch ([[record objectForKey:@"state"] intValue]) {
            case IPP_PSTATE_IDLE: [printer setState:PPLocalizedString(@"Idle")]; break;
            case IPP_PSTATE_PROCESSING: [printer setState:PPLocalizedString(@"Printing")]; break;
            case IPP_PSTATE_STOPPED: [printer setState:PPLocalizedString(@"Stopped")]; break;
            default: [printer setState:PPLocalizedString(@"Unknown")]; break;
        }
        [printer setAcceptingJobs:[[record objectForKey:@"accepting"] boolValue]];
        [printer setIsShared:[[record objectForKey:@"shared"] boolValue]];
        [printers addObject:printer];
        [printer release];
    }
    
    [printerTable reloadData];
    
    // Restore selection if possible
    if (selectedName) {
        for (NSUInteger i = 0; i < [printers count]; i++) {
            PrinterInfo *p = [printers objectAtIndex:i];
            if ([[p name] isEqualToString:selectedName]) {
                // Select the row - this will trigger tableViewSelectionDidChange
                [printerTable selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
                // Also set directly in case delegate isn't called
                selectedPrinter = p;
                break;
            }
        }
        [selectedName release];
    } else {
        // Clear selection if nothing was previously selected
        selectedPrinter = nil;
    }
    
    // Update button states
    [self updateButtonStates];
    
    // Refresh jobs for selected printer
    [self refreshJobs];
    
    [self setEmptyLabel:emptyListLabel ofTable:printerTable hidden:[printers count] > 0];
    [statusLabel setStringValue:[PrinterListing summaryForPrinterCount:[printers count]]];
}

- (void)refreshJobs
{
    if (!cupsAvailable) {
        return;
    }
    
    [jobs removeAllObjects];
    selectedJob = nil;
    
    // Get jobs for all printers or selected printer
    const char *printerName = NULL;
    if (selectedPrinter) {
        printerName = [[selectedPrinter name] UTF8String];
    }
    
    cups_job_t *cupsJobs = NULL;
    int numJobs = cupsGetJobs(&cupsJobs, printerName, 0, CUPS_WHICHJOBS_ACTIVE);
    
    for (int i = 0; i < numJobs; i++) {
        cups_job_t *job = &cupsJobs[i];
        PrintJobInfo *jobInfo = [[PrintJobInfo alloc] init];
        
        [jobInfo setJobId:job->id];
        [jobInfo setPrinterName:[NSString stringWithUTF8String:job->dest]];
        [jobInfo setTitle:[NSString stringWithUTF8String:job->title]];
        [jobInfo setUser:[NSString stringWithUTF8String:job->user]];
        [jobInfo setSize:job->size];
        
        // Convert job state
        switch (job->state) {
            case IPP_JOB_PENDING:
                [jobInfo setState:PPLocalizedString(@"Pending")];
                break;
            case IPP_JOB_HELD:
                [jobInfo setState:PPLocalizedString(@"Held")];
                break;
            case IPP_JOB_PROCESSING:
                [jobInfo setState:PPLocalizedString(@"Printing")];
                break;
            case IPP_JOB_STOPPED:
                [jobInfo setState:PPLocalizedString(@"Stopped")];
                break;
            case IPP_JOB_CANCELED:
                [jobInfo setState:PPLocalizedString(@"Canceled")];
                break;
            case IPP_JOB_ABORTED:
                [jobInfo setState:PPLocalizedString(@"Aborted")];
                break;
            case IPP_JOB_COMPLETED:
                [jobInfo setState:PPLocalizedString(@"Completed")];
                break;
            default:
                [jobInfo setState:PPLocalizedString(@"Unknown")];
                break;
        }
        
        // Convert creation time
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:job->creation_time];
        [jobInfo setCreationTime:date];
        
        [jobs addObject:jobInfo];
        [jobInfo release];
    }
    
    cupsFreeJobs(numJobs, cupsJobs);
    
    [jobTable reloadData];
    [self updateJobButtonStates];
    
    // Update job count for selected printer
    if (selectedPrinter) {
        [selectedPrinter setJobCount:(int)[jobs count]];
    }
}

// Shows or hides the message over an empty list.  Stripes behind the
// message would read as blank rows, so the list has them only without it.
- (void)setEmptyLabel:(NSTextField *)label ofTable:(NSTableView *)table hidden:(BOOL)hidden
{
    [label setHidden:hidden];
    [table setUsesAlternatingRowBackgroundColors:hidden];
}

- (void)updateButtonStates
{
    BOOL hasSelection = (selectedPrinter != nil);
    
    [removeButton setEnabled:hasSelection];
    [defaultButton setEnabled:hasSelection && ![selectedPrinter isDefault]];
    [optionsButton setEnabled:hasSelection];
    
    // Update printer info label
    if (selectedPrinter) {
        NSMutableString *info = [NSMutableString string];
        if ([selectedPrinter makeModel]) {
            [info appendString:[selectedPrinter makeModel]];
        }
        if ([selectedPrinter location] && [[selectedPrinter location] length] > 0) {
            if ([info length] > 0) {
                [info appendString:@"\n"];
            }
            [info appendFormat:PPLocalizedString(@"Location: %@"), [selectedPrinter location]];
        }
        [printerInfoLabel setStringValue:info];
    } else {
        [printerInfoLabel setStringValue:@""];
    }
}

- (void)updateJobButtonStates
{
    BOOL hasSelection = (selectedJob != nil);
    
    [cancelJobButton setEnabled:hasSelection];
    [pauseJobButton setEnabled:hasSelection];
    
    // Update pause/resume button title
    if (selectedJob && [[selectedJob state] isEqualToString:PPLocalizedString(@"Held")]) {
        [pauseJobButton setTitle:PPLocalizedString(@"Resume")];
    } else {
        [pauseJobButton setTitle:PPLocalizedString(@"Hold Job")];
    }
}

#pragma mark - NSTableView DataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    if (tableView == printerTable) {
        return [printers count];
    } else if (tableView == jobTable) {
        return [jobs count];
    } else if (tableView == deviceTable) {
        return [discoveredDevices count];
    }
    return 0;
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
    NSString *identifier = [tableColumn identifier];
    
    if (tableView == printerTable && row < (NSInteger)[printers count]) {
        PrinterInfo *printer = [printers objectAtIndex:row];
        
        if ([identifier isEqualToString:@"name"]) {
            return [printer displayName];
        } else if ([identifier isEqualToString:@"status"]) {
            return [printer state];
        } else if ([identifier isEqualToString:@"jobs"]) {
            return [NSNumber numberWithInt:[printer jobCount]];
        } else if ([identifier isEqualToString:@"default"]) {
            return [printer isDefault] ? @"✓" : @"";
        }
    } else if (tableView == jobTable && row < (NSInteger)[jobs count]) {
        PrintJobInfo *job = [jobs objectAtIndex:row];
        
        if ([identifier isEqualToString:@"jobId"]) {
            return [NSNumber numberWithInt:[job jobId]];
        } else if ([identifier isEqualToString:@"title"]) {
            return [job title];
        } else if ([identifier isEqualToString:@"user"]) {
            return [job user];
        } else if ([identifier isEqualToString:@"status"]) {
            return [job state];
        }
    } else if (tableView == deviceTable && row < (NSInteger)[discoveredDevices count]) {
        DiscoveredDevice *device = [discoveredDevices objectAtIndex:row];
        
        if ([identifier isEqualToString:@"device"]) {
            NSString *info = [device deviceInfo];
            if (!info || [info length] == 0) {
                info = [device deviceMakeModel];
            }
            return info ? info : PPLocalizedString(@"Unknown Device");
        } else if ([identifier isEqualToString:@"type"]) {
            return [device deviceClass];
        }
    }
    
    return nil;
}

#pragma mark - NSTableView Delegate

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    NSTableView *tableView = [notification object];
    
    if (tableView == printerTable) {
        NSInteger row = [printerTable selectedRow];
        if (row >= 0 && row < (NSInteger)[printers count]) {
            selectedPrinter = [printers objectAtIndex:row];
        } else {
            selectedPrinter = nil;
        }
        [self updateButtonStates];
        [self refreshJobs];
    } else if (tableView == jobTable) {
        NSInteger row = [jobTable selectedRow];
        if (row >= 0 && row < (NSInteger)[jobs count]) {
            selectedJob = [jobs objectAtIndex:row];
        } else {
            selectedJob = nil;
        }
        [self updateJobButtonStates];
    } else if (tableView == deviceTable) {
        NSInteger row = [deviceTable selectedRow];
        if (row >= 0 && row < (NSInteger)[discoveredDevices count]) {
            DiscoveredDevice *device = [discoveredDevices objectAtIndex:row];
            // Auto-fill printer name from device info
            NSString *name = [device deviceInfo];
            if (!name || [name length] == 0) {
                name = [device deviceMakeModel];
            }
            if (name) {
                // Sanitize name for printer queue name
                NSString *sanitized = [[name componentsSeparatedByCharactersInSet:
                    [[NSCharacterSet alphanumericCharacterSet] invertedSet]] 
                    componentsJoinedByString:@"_"];
                [printerNameField setStringValue:sanitized];
            }
        }
    }
}

#pragma mark - Printer Actions

- (IBAction)addPrinter:(id)sender
{
    [self showAddPrinterPanel];
}

- (IBAction)removePrinter:(id)sender
{
    if (!selectedPrinter) {
        return;
    }
    
    NSString *printerName = [selectedPrinter name];
    
    // Confirm deletion
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:PPLocalizedString(@"Remove Printer")];
    [alert setInformativeText:[NSString stringWithFormat:PPLocalizedString(@"Are you sure you want to remove the printer \"%@\"?"), 
                               [selectedPrinter displayName]]];
    [alert addButtonWithTitle:PPLocalizedString(@"Remove")];
    [alert addButtonWithTitle:PPLocalizedString(@"Cancel")];
    [alert setAlertStyle:NSWarningAlertStyle];
    
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        // Use IPP to delete printer
        http_t *http = httpConnect2(cupsServer(), ippPort(), NULL, AF_UNSPEC,
                                    cupsEncryption(), 1, 30000, NULL);
        
        BOOL success = NO;
        if (http) {
            ipp_t *request = ippNewRequest(IPP_OP_CUPS_DELETE_PRINTER);
            
            char uri[HTTP_MAX_URI];
            httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof(uri), "ipp", NULL,
                            "localhost", 0, "/printers/%s", [printerName UTF8String]);
            ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL, uri);
            ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_NAME, "requesting-user-name", NULL, cupsUser());
            
            ipp_t *response = cupsDoRequest(http, request, "/admin/");
            
            if (response) {
                ipp_status_t status = ippGetStatusCode(response);
                if (status == IPP_OK) {
                    success = YES;
                    NSDebugLLog(@"gwcomp", @"[Printers] Removed printer: %@", printerName);
                    [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"Printer \"%@\" removed"), printerName]];
                } else {
                    NSDebugLLog(@"gwcomp", @"[Printers] Failed to remove printer: %s", ippErrorString(status));
                }
                ippDelete(response);
            }
            
            httpClose(http);
        }
        
        if (!success) {
            NSDebugLLog(@"gwcomp", @"[Printers] Failed to remove printer: %@", printerName);
            [statusLabel setStringValue:PPLocalizedString(@"Failed to remove printer. You are not allowed to manage printers.")];
        }
        
        [self refreshPrinters:nil];
    }
    
    [alert release];
}

- (IBAction)setDefaultPrinter:(id)sender
{
    if (!selectedPrinter) {
        return;
    }
    
    const char *printerName = [[selectedPrinter name] UTF8String];
    
    // Get destinations and set default
    cups_dest_t *dests = NULL;
    int num_dests = cupsGetDests(&dests);
    
    cups_dest_t *dest = cupsGetDest(printerName, NULL, num_dests, dests);
    if (dest) {
        cupsSetDefaultDest(printerName, NULL, num_dests, dests);
        
        NSDebugLLog(@"gwcomp", @"[Printers] Set default printer: %@", [selectedPrinter name]);
        [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"\"%@\" is now the default printer"), 
                                     [selectedPrinter displayName]]];
    }
    
    cupsFreeDests(num_dests, dests);
    
    [self refreshPrinters:nil];
}

- (IBAction)showPrinterOptions:(id)sender
{
    if (!selectedPrinter) {
        return;
    }
    
    [self showOptionsPanel];
}

- (IBAction)enablePrinter:(id)sender
{
    if (!selectedPrinter) {
        return;
    }
    
    const char *printerName = [[selectedPrinter name] UTF8String];
    
    // Use IPP to enable printer
    http_t *http = httpConnect2(cupsServer(), ippPort(), NULL, AF_UNSPEC,
                                cupsEncryption(), 1, 30000, NULL);
    if (http) {
        ipp_t *request = ippNewRequest(IPP_RESUME_PRINTER);
        
        char uri[HTTP_MAX_URI];
        httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof(uri), "ipp", NULL,
                        "localhost", 0, "/printers/%s", printerName);
        ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL, uri);
        
        ipp_t *response = cupsDoRequest(http, request, "/admin/");
        
        if (response) {
            ipp_status_t status = ippGetStatusCode(response);
            if (status == IPP_OK) {
                NSDebugLLog(@"gwcomp", @"[Printers] Enabled printer: %@", [selectedPrinter name]);
                [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"Printer \"%@\" enabled"), 
                                             [selectedPrinter displayName]]];
            } else {
                NSDebugLLog(@"gwcomp", @"[Printers] Failed to enable printer: %s", ippErrorString(status));
            }
            ippDelete(response);
        }
        
        httpClose(http);
    }
    
    [self refreshPrinters:nil];
}

- (IBAction)disablePrinter:(id)sender
{
    if (!selectedPrinter) {
        return;
    }
    
    const char *printerName = [[selectedPrinter name] UTF8String];
    
    http_t *http = httpConnect2(cupsServer(), ippPort(), NULL, AF_UNSPEC,
                                cupsEncryption(), 1, 30000, NULL);
    if (http) {
        ipp_t *request = ippNewRequest(IPP_PAUSE_PRINTER);
        
        char uri[HTTP_MAX_URI];
        httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof(uri), "ipp", NULL,
                        "localhost", 0, "/printers/%s", printerName);
        ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL, uri);
        
        ipp_t *response = cupsDoRequest(http, request, "/admin/");
        
        if (response) {
            ipp_status_t status = ippGetStatusCode(response);
            if (status == IPP_OK) {
                NSDebugLLog(@"gwcomp", @"[Printers] Disabled printer: %@", [selectedPrinter name]);
                [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"Printer \"%@\" disabled"), 
                                             [selectedPrinter displayName]]];
            } else {
                NSDebugLLog(@"gwcomp", @"[Printers] Failed to disable printer: %s", ippErrorString(status));
            }
            ippDelete(response);
        }
        
        httpClose(http);
    }
    
    [self refreshPrinters:nil];
}

#pragma mark - Job Actions

- (IBAction)cancelJob:(id)sender
{
    if (!selectedJob) {
        return;
    }
    
    int jobId = [selectedJob jobId];
    const char *printerName = [[selectedJob printerName] UTF8String];
    
    // Cancel the job
    if (cupsCancelJob2(CUPS_HTTP_DEFAULT, printerName, jobId, 0) == 0) {
        NSDebugLLog(@"gwcomp", @"[Printers] Canceled job: %d", jobId);
        [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"Job %d was canceled."), jobId]];
    } else {
        NSDebugLLog(@"gwcomp", @"[Printers] Failed to cancel job: %d - %s", jobId, cupsLastErrorString());
        [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"Failed to cancel job: %s"), cupsLastErrorString()]];
    }
    
    [self refreshJobs];
}

- (IBAction)pauseResumeJob:(id)sender
{
    if (!selectedJob) {
        return;
    }
    
    int jobId = [selectedJob jobId];
    BOOL isHeld = [[selectedJob state] isEqualToString:PPLocalizedString(@"Held")];
    
    http_t *http = httpConnect2(cupsServer(), ippPort(), NULL, AF_UNSPEC,
                                cupsEncryption(), 1, 30000, NULL);
    if (http) {
        ipp_t *request = ippNewRequest(isHeld ? IPP_RELEASE_JOB : IPP_HOLD_JOB);
        
        char uri[HTTP_MAX_URI];
        httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof(uri), "ipp", NULL,
                        "localhost", 0, "/jobs/%d", jobId);
        ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_URI, "job-uri", NULL, uri);
        ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_NAME, "requesting-user-name", NULL, cupsUser());
        
        ipp_t *response = cupsDoRequest(http, request, "/jobs/");
        
        if (response) {
            ipp_status_t status = ippGetStatusCode(response);
            if (status == IPP_OK) {
                NSDebugLLog(@"gwcomp", @"[Printers] %@ job: %d", isHeld ? @"Released" : @"Held", jobId);
                [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"Job %d %@"), 
                                             jobId, isHeld ? @"released" : @"held"]];
            } else {
                NSDebugLLog(@"gwcomp", @"[Printers] Failed to %@ job: %s", isHeld ? @"release" : @"hold", ippErrorString(status));
            }
            ippDelete(response);
        }
        
        httpClose(http);
    }
    
    [self refreshJobs];
}

#pragma mark - Add Printer Panel

/* A right-aligned 13 pt label for the Add Printer panel; autoreleased. */
- (NSTextField *)panelLabel:(NSString *)text frame:(NSRect)frame
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setStringValue:text];
    [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [label setAlignment:NSRightTextAlignment];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    return label;
}

- (void)showAddPrinterPanel
{
    if (!addPrinterPanel) {
        /* Laid out bottom-up from the standard margins: the buttons, then
           the name, location and driver rows, then the search row and the
           list of printers, then the instruction at the top. */
        const CGFloat panelW = 500;
        const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
        const CGFloat buttonH = METRICS_BUTTON_HEIGHT;
        const CGFloat buttonW = METRICS_BUTTON_MIN_WIDTH;
        const CGFloat fieldH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
        const CGFloat labelW = 80;
        const CGFloat labelH = 17;
        const CGFloat fieldX = side + labelW + METRICS_SPACE_8;
        const CGFloat fieldW = panelW - side - fieldX;
        const CGFloat tableH = 160;

        CGFloat buttonsY = METRICS_CONTENT_BOTTOM_MARGIN;
        CGFloat driverY = buttonsY + buttonH + METRICS_SPACE_16;
        CGFloat locationY = driverY + fieldH + METRICS_SPACE_8;
        CGFloat nameY = locationY + fieldH + METRICS_SPACE_8;
        CGFloat searchY = nameY + fieldH + METRICS_SPACE_16;
        CGFloat tableY = searchY + buttonH + METRICS_SPACE_8;
        CGFloat instructY = tableY + tableH + METRICS_SPACE_8;
        CGFloat panelH = instructY + labelH + METRICS_CONTENT_TOP_MARGIN;

        addPrinterPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, panelW, panelH)
                                                     styleMask:(NSTitledWindowMask | NSClosableWindowMask)
                                                       backing:NSBackingStoreBuffered
                                                         defer:YES];
        [addPrinterPanel setTitle:PPLocalizedString(@"Add Printer")];
        [addPrinterPanel setReleasedWhenClosed:NO];

        NSView *content = [addPrinterPanel contentView];

        NSTextField *instructLabel = [self panelLabel:PPLocalizedString(@"Select the printer to add, then name it and choose its driver.")
                                                frame:NSMakeRect(side, instructY, panelW - 2 * side, labelH)];
        [instructLabel setAlignment:NSLeftTextAlignment];
        [content addSubview:instructLabel];

        deviceScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(side, tableY, panelW - 2 * side, tableH)];
        [deviceScroll setHasVerticalScroller:YES];
        [deviceScroll setHasHorizontalScroller:NO];
        [deviceScroll setBorderType:NSBezelBorder];
        [content addSubview:deviceScroll];

        deviceTable = [[NSTableView alloc] initWithFrame:[deviceScroll bounds]];
        [deviceTable setDelegate:self];
        [deviceTable setDataSource:self];
        [deviceTable setAllowsMultipleSelection:NO];
        [deviceTable setAllowsEmptySelection:YES];

        NSTableColumn *deviceColumn = [[NSTableColumn alloc] initWithIdentifier:@"device"];
        [deviceColumn setTitle:PPLocalizedString(@"Printer")];
        [deviceColumn setWidth:310];
        [deviceColumn setEditable:NO];
        [deviceTable addTableColumn:deviceColumn];
        [deviceColumn release];

        NSTableColumn *typeColumn = [[NSTableColumn alloc] initWithIdentifier:@"type"];
        [typeColumn setTitle:PPLocalizedString(@"Type")];
        [typeColumn setWidth:120];
        [typeColumn setEditable:NO];
        [deviceTable addTableColumn:typeColumn];
        [typeColumn release];

        [deviceScroll setDocumentView:deviceTable];

        /* Says what the empty list means: still searching, or nothing found. */
        deviceEmptyLabel = [[self panelLabel:@""
                                       frame:NSMakeRect(side + METRICS_SPACE_8,
                                                        floor(tableY + (tableH - labelH) / 2),
                                                        panelW - 2 * side - 2 * METRICS_SPACE_8, labelH)] retain];
        [deviceEmptyLabel setAlignment:NSCenterTextAlignment];
        [deviceEmptyLabel setTextColor:[NSColor disabledControlTextColor]];
        [content addSubview:deviceEmptyLabel];

        discoverButton = [[NSButton alloc] initWithFrame:NSMakeRect(panelW - side - buttonW, searchY, buttonW, buttonH)];
        [discoverButton setTitle:PPLocalizedString(@"Search Again")];
        [discoverButton setBezelStyle:NSRoundedBezelStyle];
        [discoverButton setTarget:self];
        [discoverButton setAction:@selector(discoverDevices:)];
        [content addSubview:discoverButton];

        discoverProgress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(panelW - side - buttonW - METRICS_SPACE_8 - 16,
                                                                                 searchY + 2, 16, 16)];
        [discoverProgress setStyle:NSProgressIndicatorSpinningStyle];
        [discoverProgress setDisplayedWhenStopped:NO];
        [content addSubview:discoverProgress];

        [content addSubview:[self panelLabel:PPLocalizedString(@"Name:") frame:NSMakeRect(side, nameY + 2, labelW, labelH)]];
        printerNameField = [[NSTextField alloc] initWithFrame:NSMakeRect(fieldX, nameY, fieldW, fieldH)];
        [content addSubview:printerNameField];

        [content addSubview:[self panelLabel:PPLocalizedString(@"Location:") frame:NSMakeRect(side, locationY + 2, labelW, labelH)]];
        printerLocationField = [[NSTextField alloc] initWithFrame:NSMakeRect(fieldX, locationY, fieldW, fieldH)];
        [printerLocationField setPlaceholderString:PPLocalizedString(@"Optional")];
        [content addSubview:printerLocationField];

        [content addSubview:[self panelLabel:PPLocalizedString(@"Driver:") frame:NSMakeRect(side, driverY + 2, labelW, labelH)]];
        driverPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(fieldX, driverY, fieldW, fieldH)];
        [driverPopup addItemWithTitle:PPLocalizedString(@"Generic PostScript Printer")];
        [driverPopup addItemWithTitle:PPLocalizedString(@"Generic PCL Laser Printer")];
        [driverPopup addItemWithTitle:PPLocalizedString(@"Raw Queue (No Driver)")];
        [driverPopup addItemWithTitle:PPLocalizedString(@"IPP Everywhere")];
        [content addSubview:driverPopup];

        // Load additional drivers
        [self populateDriverPopup];

        NSButton *addBtn = [[NSButton alloc] initWithFrame:NSMakeRect(panelW - side - buttonW, buttonsY, buttonW, buttonH)];
        [addBtn setTitle:PPLocalizedString(@"Add")];
        [addBtn setBezelStyle:NSRoundedBezelStyle];
        [addBtn setKeyEquivalent:@"\r"];
        [addBtn setTarget:self];
        [addBtn setAction:@selector(confirmAddPrinter:)];
        [content addSubview:addBtn];

        NSButton *cancelButton = [[NSButton alloc] initWithFrame:NSMakeRect(NSMinX([addBtn frame]) - METRICS_BUTTON_HORIZ_INTERSPACE - buttonW,
                                                                            buttonsY, buttonW, buttonH)];
        [cancelButton setTitle:PPLocalizedString(@"Cancel")];
        [cancelButton setBezelStyle:NSRoundedBezelStyle];
        [cancelButton setKeyEquivalent:@"\e"];
        [cancelButton setTarget:self];
        [cancelButton setAction:@selector(cancelAddPrinter:)];
        [content addSubview:cancelButton];
        [cancelButton release];
        [addBtn release];
    }

    // Clear previous data
    [discoveredDevices removeAllObjects];
    [deviceTable reloadData];
    [printerNameField setStringValue:@""];
    [printerLocationField setStringValue:@""];
    
    // Center the panel
    [addPrinterPanel center];
    [addPrinterPanel makeKeyAndOrderFront:nil];
    
    // Auto-discover devices
    [self discoverDevices:nil];
}

- (void)populateDriverPopup
{
    // Get list of available PPD files
    NSArray *drivers = [self getAvailableDrivers];
    
    for (NSString *driver in drivers) {
        if (![driverPopup itemWithTitle:driver]) {
            [driverPopup addItemWithTitle:driver];
        }
    }
}

- (NSArray *)getAvailableDrivers
{
    NSMutableArray *drivers = [NSMutableArray array];
    
    // Get PPD list from CUPS
    ipp_t *request = ippNewRequest(CUPS_GET_PPDS);
    
    ipp_t *response = cupsDoRequest(CUPS_HTTP_DEFAULT, request, "/");
    
    if (response) {
        ipp_attribute_t *attr;
        
        for (attr = ippFirstAttribute(response); attr; attr = ippNextAttribute(response)) {
            const char *name = ippGetName(attr);
            
            if (name && strcmp(name, "ppd-make-and-model") == 0) {
                const char *value = ippGetString(attr, 0, NULL);
                if (value) {
                    NSString *driverName = [NSString stringWithUTF8String:value];
                    if (![drivers containsObject:driverName]) {
                        [drivers addObject:driverName];
                    }
                }
            }
        }
        
        ippDelete(response);
    }
    
    // Sort drivers alphabetically
    [drivers sortUsingSelector:@selector(caseInsensitiveCompare:)];
    
    // Limit to first 100 to avoid overwhelming the popup
    if ([drivers count] > 100) {
        return [drivers subarrayWithRange:NSMakeRange(0, 100)];
    }
    
    return drivers;
}

- (IBAction)discoverDevices:(id)sender
{
    if (isDiscovering) {
        return;
    }
    
    isDiscovering = YES;
    [discoverButton setEnabled:NO];
    [discoverProgress startAnimation:nil];
    
    [discoveredDevices removeAllObjects];
    [deviceTable reloadData];
    [deviceEmptyLabel setStringValue:PPLocalizedString(@"Looking for printers...")];
    [self setEmptyLabel:deviceEmptyLabel ofTable:deviceTable hidden:NO];
    
    // Run discovery in background
    [NSThread detachNewThreadSelector:@selector(discoverDevicesInBackground) toTarget:self withObject:nil];
}

- (void)discoverDevicesInBackground
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    
    DeviceCallbackContext ctx;
    ctx.devices = discoveredDevices;
    ctx.controller = self;
    
    // Discover devices using CUPS (timeout 10 seconds)
    cupsGetDevices(CUPS_HTTP_DEFAULT, 10000, NULL, NULL, deviceCallback, &ctx);
    
    // Update UI on main thread
    [self performSelectorOnMainThread:@selector(discoveryComplete) withObject:nil waitUntilDone:NO];
    
    [pool release];
}

- (void)discoveryComplete
{
    isDiscovering = NO;
    [discoverButton setEnabled:YES];
    [discoverProgress stopAnimation:nil];
    
    [deviceTable reloadData];
    [deviceEmptyLabel setStringValue:PPLocalizedString(@"No printers were found. Check that the printer is turned on.")];
    [self setEmptyLabel:deviceEmptyLabel ofTable:deviceTable hidden:[discoveredDevices count] > 0];
    
    NSDebugLLog(@"gwcomp", @"[Printers] Discovery complete, found %lu devices", (unsigned long)[discoveredDevices count]);
}

- (IBAction)confirmAddPrinter:(id)sender
{
    NSString *printerName = [printerNameField stringValue];
    
    if ([printerName length] == 0) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"Printer Name Required")];
        [alert setInformativeText:PPLocalizedString(@"Please enter a name for the printer.")];
        [alert addButtonWithTitle:@"OK"];
        [alert runModal];
        [alert release];
        return;
    }
    
    // Get selected device
    NSInteger row = [deviceTable selectedRow];
    NSString *deviceURI = nil;
    
    if (row >= 0 && row < (NSInteger)[discoveredDevices count]) {
        DiscoveredDevice *device = [discoveredDevices objectAtIndex:row];
        deviceURI = [device deviceURI];
    }
    
    if (!deviceURI || [deviceURI length] == 0) {
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:PPLocalizedString(@"Printer Not Selected")];
        [alert setInformativeText:PPLocalizedString(@"Please select a printer from the discovered devices list.")];
        [alert addButtonWithTitle:@"OK"];
        [alert runModal];
        [alert release];
        return;
    }
    
    NSString *location = [printerLocationField stringValue];
    NSString *driver = [driverPopup titleOfSelectedItem];
    
    // Determine PPD file based on driver selection
    const char *ppdFile = NULL;
    
    if ([driver isEqualToString:PPLocalizedString(@"Generic PostScript Printer")]) {
        ppdFile = "drv:///sample.drv/generic.ppd";
    } else if ([driver isEqualToString:PPLocalizedString(@"Generic PCL Laser Printer")]) {
        ppdFile = "drv:///sample.drv/generpcl.ppd";
    } else if ([driver isEqualToString:PPLocalizedString(@"Raw Queue (No Driver)")]) {
        ppdFile = "raw";
    } else if ([driver isEqualToString:PPLocalizedString(@"IPP Everywhere")]) {
        ppdFile = "everywhere";
    }
    
    // Add the printer using IPP
    http_t *http = httpConnect2(cupsServer(), ippPort(), NULL, AF_UNSPEC,
                                cupsEncryption(), 1, 30000, NULL);
    
    if (http) {
        ipp_t *request = ippNewRequest(IPP_OP_CUPS_ADD_MODIFY_PRINTER);
        
        char uri[HTTP_MAX_URI];
        httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof(uri), "ipp", NULL,
                        "localhost", 0, "/printers/%s", [printerName UTF8String]);
        ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL, uri);
        ippAddString(request, IPP_TAG_OPERATION, IPP_TAG_NAME, "requesting-user-name", NULL, cupsUser());
        
        // Add printer attributes
        ippAddString(request, IPP_TAG_PRINTER, IPP_TAG_URI, "device-uri", NULL, [deviceURI UTF8String]);
        ippAddString(request, IPP_TAG_PRINTER, IPP_TAG_TEXT, "printer-info", NULL, [printerName UTF8String]);
        
        if ([location length] > 0) {
            ippAddString(request, IPP_TAG_PRINTER, IPP_TAG_TEXT, "printer-location", NULL, [location UTF8String]);
        }
        
        ippAddInteger(request, IPP_TAG_PRINTER, IPP_TAG_ENUM, "printer-state", IPP_PRINTER_IDLE);
        ippAddBoolean(request, IPP_TAG_PRINTER, "printer-is-accepting-jobs", 1);
        
        // Set PPD if specified
        if (ppdFile) {
            ippAddString(request, IPP_TAG_PRINTER, IPP_TAG_NAME, "ppd-name", NULL, ppdFile);
        }
        
        ipp_t *response = cupsDoRequest(http, request, "/admin/");
        
        BOOL success = NO;
        if (response) {
            ipp_status_t status = ippGetStatusCode(response);
            if (status == IPP_OK || status == IPP_OK_SUBST || status == IPP_OK_CONFLICT) {
                success = YES;
                NSDebugLLog(@"gwcomp", @"[Printers] Added printer: %@", printerName);
            } else {
                NSDebugLLog(@"gwcomp", @"[Printers] Failed to add printer: %s", ippErrorString(status));
            }
            ippDelete(response);
        }
        
        httpClose(http);
        
        if (success) {
            [addPrinterPanel orderOut:nil];
            [statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"The printer \"%@\" was added."), printerName]];
            [self refreshPrinters:nil];
        } else {
            NSAlert *alert = [[NSAlert alloc] init];
            [alert setMessageText:PPLocalizedString(@"Failed to Add Printer")];
            [alert setInformativeText:[PPLocalizedString(@"Could not add the printer.\n\n") stringByAppendingString:[self privilegeHint]]];
            [alert addButtonWithTitle:@"OK"];
            [alert runModal];
            [alert release];
        }
    }
}

- (IBAction)cancelAddPrinter:(id)sender
{
    [addPrinterPanel orderOut:nil];
}

#pragma mark - Options Panel

- (void)showOptionsPanel
{
    if (!selectedPrinter) {
        return;
    }

    // The controller owns the panel: one that nothing retains is freed with
    // the next autorelease pool, which made it vanish on the first mouse move.
    [optionsPanel close];
    [optionsPanel release];
    optionsPanel = [[PrinterOptionsPanel alloc] initWithPrinter:selectedPrinter
                                                  privilegeHint:[self privilegeHint]
                                                         target:self
                                                  changedAction:@selector(refreshPrinters:)];
    [optionsPanel show];
}

@end
