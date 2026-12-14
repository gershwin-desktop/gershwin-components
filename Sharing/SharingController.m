/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Sharing Controller Implementation
 */

#import "PaneL10n.h"
#import "SharingController.h"

/* The two class methods of the OnDemand bundle that this file calls.  The host
   loads that bundle at run time and the class is looked up by name, so they are
   declared here and the build does not depend on the bundle's header having
   been installed first. */
@protocol SharingOnDemand
+ (NSArray *)missingPackagesFromPlistAtPath:(NSString *)plistPath;
+ (BOOL)installPackagesFromPlistAtPath:(NSString *)plistPath title:(NSString *)title;
@end
#import "GSServiceDiscoveryManager.h"
#import "GSXrdpSession.h"
#import <dispatch/dispatch.h>
#import <sys/utsname.h>
#import <arpa/inet.h>
#import <netinet/in.h>
#import <ifaddrs.h>

// The pane's bundle, not the application's, holds its Localizable.strings.
#define SharingLocalized(s) \
    NSLocalizedStringFromTableInBundle(s, nil, [NSBundle bundleForClass:[SharingController class]], nil)

// AppearanceMetrics design philosophy - do NOT hardcode layout values
// All spacing shall be multiples of 4px (4, 8, 12, 16, 20, 24)
static const float METRICS_CONTENT_SIDE_MARGIN = 24.0;
static const float METRICS_CONTENT_TOP_MARGIN = 15.0;
static const float METRICS_CONTENT_BOTTOM_MARGIN = 20.0;
static const float METRICS_TEXT_INPUT_FIELD_HEIGHT = 22.0;
static const float METRICS_BUTTON_HEIGHT = 20.0;
static const float METRICS_BUTTON_MIN_WIDTH = 100.0;
static const float METRICS_RADIO_BUTTON_SIZE = 18.0;
static const float METRICS_SPACE_8 = 8.0;  // Between control and its label
static const float METRICS_SPACE_12 = 12.0;  // Between buttons
static const float METRICS_SPACE_20 = 20.0;  // Between control groups, checkbox baseline-to-baseline


@implementation SharingController

- (id)init
{
    self = [super init];
    if (self) {
        NSDebugLog(@"SharingController: init starting");
        
        sshEnabled = NO;
        vncEnabled = NO;
        sftpEnabled = NO;
        afpEnabled = NO;
        smbEnabled = NO;
        webEnabled = NO;
        mediaEnabled = NO;
        rdpEnabled = NO;
        currentHostname = nil;
        
        // Find helper path
        NSString *systemLibrary = @"/System/Library";
        helperPath = [[systemLibrary stringByAppendingPathComponent:@"Tools/sharing-helper"] retain];
        
        NSDebugLog(@"SharingController: Helper path set to: %@", helperPath);
        
        // Check if helper exists
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:helperPath]) {
            NSDebugLog(@"SharingController: WARNING - Helper not found at %@", helperPath);
        }
        
        // Don't initialize serviceDiscoveryManager here - do it lazily when needed
        serviceDiscoveryManager = nil;
        
        NSDebugLog(@"SharingController: init complete (lightweight init, manager will be created on demand)");
    }
    return self;
}

- (GSServiceDiscoveryManager *)ensureServiceDiscoveryManager
{
    if (serviceDiscoveryManager == nil) {
        NSDebugLog(@"SharingController: Creating GSServiceDiscoveryManager on demand");
        @try {
            serviceDiscoveryManager = [[GSServiceDiscoveryManager sharedManager] retain];
            NSDebugLog(@"SharingController: Successfully initialized GSServiceDiscoveryManager");
            if (serviceDiscoveryManager) {
                NSDebugLog(@"SharingController: mDNS backend: %@, available: %@", 
                      [serviceDiscoveryManager backendName],
                      [serviceDiscoveryManager isAvailable] ? @"YES" : @"NO");
            }
        } @catch (NSException *exception) {
            NSDebugLog(@"SharingController: EXCEPTION initializing GSServiceDiscoveryManager: %@", exception);
            serviceDiscoveryManager = nil;
        }
    }
    return serviceDiscoveryManager;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [hostnameField release];
    [applyHostnameButton release];
    [hostnameStatusLabel release];
    [sshCheckbox release];
    [vncCheckbox release];
    [sftpCheckbox release];
    [afpCheckbox release];
    [smbCheckbox release];
    [webCheckbox release];
    [mediaCheckbox release];
    [rdpCheckbox release];
    [sshStatusLabel release];
    [vncStatusLabel release];
    [sftpStatusLabel release];
    [afpStatusLabel release];
    [smbStatusLabel release];
    [webStatusLabel release];
    [mediaStatusLabel release];
    [rdpStatusLabel release];
    [sshInfoLabel release];
    [vncInfoLabel release];
    [sftpInfoLabel release];
    [afpInfoLabel release];
    [smbInfoLabel release];
    [webInfoLabel release];
    [mediaInfoLabel release];
    [rdpInfoLabel release];
    [mdnsStatusLabel release];
    [currentHostname release];
    [helperPath release];
    [serviceDiscoveryManager release];
    [super dealloc];
}

#pragma mark - Helper Execution

- (NSString *)runHelper:(NSString *)command
{
    NSFileManager *fm = [NSFileManager defaultManager];
    
    if (![fm fileExistsAtPath:helperPath]) {
        NSDebugLog(@"SharingController: Helper not found at %@", helperPath);
        return nil;
    }
    
    if (![fm isExecutableFileAtPath:helperPath]) {
        NSDebugLog(@"SharingController: Helper at %@ is not executable", helperPath);
        return nil;
    }
    
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    NSPipe *errorPipe = [NSPipe pipe];
    
    [task setLaunchPath:helperPath];
    [task setArguments:[NSArray arrayWithObject:command]];
    [task setStandardOutput:pipe];
    [task setStandardError:errorPipe];
    
    NSFileHandle *file = [pipe fileHandleForReading];
    NSFileHandle *errorFile = [errorPipe fileHandleForReading];
    
    @try {
        NSDebugLog(@"SharingController: Launching helper with command: %@", command);
        [task launch];
        // Read pipe data BEFORE waitUntilExit to avoid deadlock when
        // the child fills the pipe buffer.
        NSData *data = [file readDataToEndOfFile];
        NSData *errorData = [errorFile readDataToEndOfFile];
        [task waitUntilExit];
        NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        NSString *errorOutput = [[NSString alloc] initWithData:errorData encoding:NSUTF8StringEncoding];
        
        int status = [task terminationStatus];
        
        if (status != 0) {
            NSDebugLog(@"SharingController: Helper command '%@' failed with status %d: %@", 
                  command, status, errorOutput);
        }
        
        [errorOutput release];
        [task release];
        
        return [output autorelease];
    } @catch (NSException *exception) {
        NSDebugLog(@"SharingController: Exception running helper: %@", exception);
        [task release];
        return nil;
    }
}

- (BOOL)runHelperWithSudo:(NSString *)command
{
    return [self runHelperWithSudoArguments:[NSArray arrayWithObject:command]];
}

- (BOOL)runHelperWithSudoArguments:(NSArray *)arguments
{
    NSString *command = [arguments componentsJoinedByString:@" "];
    /* sudo -A asks through SUDO_ASKPASS, -E keeps it.  The helper and its
       arguments go to sudo as separate words, with no shell in between, so
       nothing the user typed (such as a computer name) is ever parsed. */
    NSString *sudoPath = @"/usr/bin/sudo";
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:sudoPath]) {
        sudoPath = @"/usr/local/bin/sudo";
    }
    NSMutableArray *sudoArguments = [NSMutableArray arrayWithObjects:@"-A", @"-E", helperPath, nil];
    [sudoArguments addObjectsFromArray:arguments];

    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    NSPipe *errorPipe = [NSPipe pipe];
    
    [task setLaunchPath:sudoPath];
    [task setArguments:sudoArguments];
    [task setStandardOutput:pipe];
    [task setStandardError:errorPipe];
    
    @try {
        [task launch];
        // Drain pipes before waitUntilExit to avoid deadlock
        NSData *errorData = [[errorPipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];

        int status = [task terminationStatus];

        if (status != 0) {
            NSString *errorOutput = [[NSString alloc] initWithData:errorData encoding:NSUTF8StringEncoding];
            NSDebugLog(@"SharingController: Command failed with status %d: %@\nError: %@", status, command, errorOutput);
            [errorOutput release];
        } else {
            NSDebugLog(@"SharingController: Successfully executed: %@", command);
        }
        
        [task release];
        return (status == 0);
    } @catch (NSException *exception) {
        NSDebugLog(@"SharingController: Exception running sudo command: %@", exception);
        [task release];
        return NO;
    }
}

#pragma mark - Status Queries

- (NSString *)getHostname
{
    NSString *output = [self runHelper:@"get-hostname"];
    if (output) {
        return [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    
    // Fallback to uname
    struct utsname buf;
    if (uname(&buf) == 0) {
        return [NSString stringWithUTF8String:buf.nodename];
    }
    
    return @"localhost";
}

- (BOOL)getSSHStatus
{
    NSString *output = [self runHelper:@"ssh-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

// "enabled" or "disabled"; anything else (the helper could not understand
// sshd_config) is reported as unknown so the pane does not guess.
- (NSString *)getX11State
{
    NSString *output = [self runHelper:@"x11-status"];
    NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed isEqualToString:@"enabled"] || [trimmed isEqualToString:@"disabled"]) {
        return trimmed;
    }
    return nil;
}

- (BOOL)getX11Installed
{
    NSString *output = [self runHelper:@"x11-installed"];
    NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [trimmed isEqualToString:@"installed"];
}

- (BOOL)getVNCStatus
{
    NSString *output = [self runHelper:@"vnc-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getSFTPStatus
{
    NSString *output = [self runHelper:@"sftp-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getAFPStatus
{
    NSString *output = [self runHelper:@"afp-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getSMBStatus
{
    NSString *output = [self runHelper:@"smb-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getSSHInstalled
{
    NSString *output = [self runHelper:@"ssh-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    // Default: assume installed if helper fails (so we don't block the user unnecessarily)
    return YES;
}

- (BOOL)getVNCInstalled
{
    NSString *output = [self runHelper:@"vnc-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getSFTPInstalled
{
    NSString *output = [self runHelper:@"sftp-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getAFPInstalled
{
    NSString *output = [self runHelper:@"afp-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getSMBInstalled
{
    NSString *output = [self runHelper:@"smb-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getWebStatus
{
    NSString *output = [self runHelper:@"web-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getWebInstalled
{
    NSString *output = [self runHelper:@"web-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getMediaStatus
{
    NSString *output = [self runHelper:@"media-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getMediaInstalled
{
    NSString *output = [self runHelper:@"media-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getRDPStatus
{
    NSString *output = [self runHelper:@"rdp-status"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"running"];
    }
    return NO;
}

- (BOOL)getRDPInstalled
{
    NSString *output = [self runHelper:@"rdp-installed"];
    if (output) {
        NSString *trimmed = [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return [trimmed isEqualToString:@"installed"];
    }
    return YES;
}

- (BOOL)getCloudStatus
{
    // Check if rclone RC daemon is running by connecting to the port
    NSURL *testUrl = [NSURL URLWithString: @"http://localhost:5572/config/providers"];
    if (testUrl == nil) {
        return NO;
    }

    NSMutableURLRequest *testRequest = [NSMutableURLRequest requestWithURL: testUrl];
    [testRequest setHTTPMethod: @"POST"];
    [testRequest setTimeoutInterval: 0.5];
    NSURLResponse *resp = nil;
    NSError *connectErr = nil;
    [NSURLConnection sendSynchronousRequest: testRequest returningResponse: &resp error: &connectErr];
    return (connectErr == nil);
}

- (BOOL)getCloudInstalled
{
    // Check if rclone is installed by looking for it in PATH
    NSDictionary *env = [[NSProcessInfo processInfo] environment];
    NSString *pathsStr = [env objectForKey: @"PATH"];
    NSArray *pathDirs = [pathsStr componentsSeparatedByString: @":"];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSString *dir in pathDirs) {
        NSString *fullPath = [dir stringByAppendingPathComponent: @"rclone"];
        if ([fm isExecutableFileAtPath: fullPath]) {
            return YES;
        }
    }
    return NO;
}

- (NSString *)getLocalIPAddress
{
    NSMutableString *addresses = [NSMutableString string];
    struct ifaddrs *interfaces = NULL;
    struct ifaddrs *temp_addr = NULL;
    
    if (getifaddrs(&interfaces) == 0) {
        temp_addr = interfaces;
        while (temp_addr != NULL) {
            // Defensive: ifa_addr can be NULL on some systems
            if (temp_addr->ifa_addr != NULL && temp_addr->ifa_addr->sa_family == AF_INET) {
                // Skip loopback
                if (strcmp(temp_addr->ifa_name, "lo") != 0 &&
                    strcmp(temp_addr->ifa_name, "lo0") != 0) {
                    char addressBuffer[INET_ADDRSTRLEN];
                    const void *addr = &((struct sockaddr_in *)temp_addr->ifa_addr)->sin_addr;
                    if (inet_ntop(AF_INET, addr, addressBuffer, sizeof(addressBuffer)) != NULL) {
                        if ([addresses length] > 0) {
                            [addresses appendString:@", "];
                        }
                        [addresses appendString:[NSString stringWithUTF8String:addressBuffer]];
                    } else {
                        NSDebugLog(@"SharingController: inet_ntop failed for interface %s", temp_addr->ifa_name);
                    }
                }
            }
            temp_addr = temp_addr->ifa_next;
        }
        freeifaddrs(interfaces);
    }
    
    return [addresses length] > 0 ? addresses : PPLocalizedString(@"No network connection");
}

#pragma mark - Actions

- (void)applyHostname:(id)sender
{
    NSString *newHostname = [hostnameField stringValue];

    // Return in the field also lands here, not only the Apply button that is
    // enabled on a change; setting the name goes through sudo
    if ([newHostname isEqualToString:currentHostname]) {
        return;
    }

    // Validate hostname
    if ([newHostname length] == 0) {
        NSRunAlertPanel(PPLocalizedString(@"Invalid Hostname"), 
                       PPLocalizedString(@"Hostname cannot be empty."), 
                       @"OK", nil, nil);
        return;
    }
    
    // Basic hostname validation (RFC 1123)
    NSCharacterSet *allowedChars = [NSCharacterSet characterSetWithCharactersInString:
                                   @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"];
    NSCharacterSet *inputChars = [NSCharacterSet characterSetWithCharactersInString:newHostname];
    
    if (![allowedChars isSupersetOfSet:inputChars] || 
        [newHostname hasPrefix:@"-"] || 
        [newHostname hasSuffix:@"-"] ||
        [newHostname length] > 63) {
        NSRunAlertPanel(PPLocalizedString(@"Invalid Hostname"), 
                       PPLocalizedString(@"Hostname must contain only letters, numbers, and hyphens, "
                       @"cannot start or end with a hyphen, and must be 63 characters or less."), 
                       @"OK", nil, nil);
        return;
    }
    
    NSDebugLog(@"SharingController: Setting hostname to: %@", newHostname);
    
    BOOL success = [self runHelperWithSudoArguments:
                             [NSArray arrayWithObjects:@"set-hostname", newHostname, nil]];
    
    if (success) {
        ASSIGN(currentHostname, newHostname);

        // Update mDNS service name and re-announce all active services
        GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
        if (mgr && [mgr isAvailable]) {
            [mgr setComputerName:newHostname];
            NSDebugLog(@"SharingController: Updated mDNS computer name to %@ and re-announced services", newHostname);
        } else {
            NSDebugLog(@"SharingController: mDNS not available, hostname changed without mDNS update");
        }

        // Refresh the UI immediately to reflect the new hostname
        [applyHostnameButton setEnabled:NO];
        [self refreshStatus:nil];

        NSDebugLog(@"SharingController: Hostname changed to %@", newHostname);

    } else {
        NSRunAlertPanel(PPLocalizedString(@"Hostname Error"), 
                       PPLocalizedString(@"Failed to change hostname. Check system logs for details."), 
                       @"OK", nil, nil);
    }
}

- (void)clearHostnameStatus
{
    [hostnameStatusLabel setStringValue:@""];
}

- (void)hostnameDidChange:(NSNotification *)notification
{
    NSString *newValue = [hostnameField stringValue];
    BOOL changed = ![newValue isEqualToString:currentHostname];
    [applyHostnameButton setEnabled:changed];
}

#pragma mark - Packages a service needs

/* The packages each service needs are named per system in a plist of this
   bundle (Dependencies-<service>.plist).  Turning a service on installs what
   is missing first, through OnDemand, so nothing listens on the network until
   the user asks for it.  OnDemand lives in the bundle every GUI app loads. */
- (NSString *)dependencyPlistForService:(NSString *)service
{
    return [[NSBundle bundleForClass:[self class]]
        pathForResource:[@"Dependencies-" stringByAppendingString:service] ofType:@"plist"];
}

/* YES when something is missing that this system can install. */
- (BOOL)canInstallPackagesForService:(NSString *)service
{
    NSString *path = [self dependencyPlistForService:service];
    Class<SharingOnDemand> onDemand = (Class<SharingOnDemand>)NSClassFromString(@"OnDemand");
    return path != nil && onDemand != Nil
        && [[onDemand missingPackagesFromPlistAtPath:path] count] > 0;
}

/* NO when the user declined or the install failed. */
- (BOOL)installPackagesForService:(NSString *)service title:(NSString *)title
{
    NSString *path = [self dependencyPlistForService:service];
    Class<SharingOnDemand> onDemand = (Class<SharingOnDemand>)NSClassFromString(@"OnDemand");
    if (path == nil || onDemand == Nil) {
        return YES;
    }
    return [onDemand installPackagesFromPlistAtPath:path title:title];
}

- (void)toggleSSH:(id)sender
{
    BOOL shouldEnable = [sshCheckbox state] == NSOnState;
    if (shouldEnable && ![self installPackagesForService:@"SSH" title:PPLocalizedString(@"Remote Login")]) {
        [sshCheckbox setState:NSOffState];
        return;
    }
    NSString *command = shouldEnable ? @"ssh-start" : @"ssh-stop";
    
    NSDebugLog(@"SharingController: %@ SSH", shouldEnable ? @"Starting" : @"Stopping");
    
    BOOL success = [self runHelperWithSudo:command];
    
    if (success) {
        sshEnabled = shouldEnable;
        
        // Announce or unannounce via mDNS
        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                // Announce SSH service
                BOOL announced = [mgr announceService:GSServiceTypeSSH 
                                                                     port:22 
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: SSH service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce SSH service via mDNS");
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeSSH];
                NSDebugLog(@"SharingController: SSH service unannounced from mDNS");
            }
        }
        
        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: SSH %@", shouldEnable ? @"started" : @"stopped");
    } else {
        // Revert checkbox state
        [sshCheckbox setState:sshEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"SSH Error"), 
                       PPLocalizedString(@"Failed to modify SSH service. Check system logs for details."), 
                       @"OK", nil, nil);
    }
}

- (void)toggleX11:(id)sender
{
    BOOL shouldEnable = [x11Checkbox state] == NSOnState;

    if (![self runHelperWithSudo:shouldEnable ? @"x11-start" : @"x11-stop"]) {
        [x11Checkbox setState:x11Enabled ? NSOnState : NSOffState];
        NSRunAlertPanel(SharingLocalized(@"X11 Forwarding Error"),
                        SharingLocalized(@"The sshd configuration could not be changed. It may use a layout this pane does not handle, or sshd rejected the change. Check the system log for details."),
                        SharingLocalized(@"OK"), nil, nil);
        return;
    }
    x11Enabled = shouldEnable;
    [self refreshStatus:nil];
}

- (void)updateX11UIWithState:(NSString *)state installed:(BOOL)installed sshRunning:(BOOL)sshRunning
{
    if (!x11Checkbox) {
        return;
    }
    NSColor *grey = [NSColor colorWithCalibratedWhite:0.6 alpha:1.0];

    if (!installed) {
        [x11Checkbox setEnabled:NO];
        [x11Checkbox setState:NSOffState];
        [x11StatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [x11StatusLabel setTextColor:grey];
        [x11InfoLabel setStringValue:SharingLocalized(@"Install the OpenSSH server and xauth to allow X11 forwarding.")];
        [x11InfoLabel setHidden:NO];
    } else if (state == nil) {
        [x11Checkbox setEnabled:NO];
        [x11Checkbox setState:NSOffState];
        [x11StatusLabel setStringValue:SharingLocalized(@"Unknown")];
        [x11StatusLabel setTextColor:grey];
        [x11InfoLabel setStringValue:SharingLocalized(@"The sshd configuration could not be read or is not understood; edit it by hand.")];
        [x11InfoLabel setHidden:NO];
    } else {
        x11Enabled = [state isEqualToString:@"enabled"];
        [x11Checkbox setEnabled:YES];
        [x11Checkbox setState:x11Enabled ? NSOnState : NSOffState];
        if (x11Enabled) {
            [x11StatusLabel setStringValue:SharingLocalized(@"On")];
            [x11StatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];
            // The setting lives in the sshd configuration, so it can be on
            // while Remote Login is off; say so rather than imply it works.
            [x11InfoLabel setStringValue:sshRunning
                ? SharingLocalized(@"To use it: ssh -X user@host")
                : SharingLocalized(@"Takes effect when Remote Login is turned on.")];
            [x11InfoLabel setHidden:NO];
        } else {
            [x11StatusLabel setStringValue:SharingLocalized(@"Off")];
            [x11StatusLabel setTextColor:[NSColor grayColor]];
            [x11InfoLabel setHidden:YES];
        }
    }
}

- (void)toggleVNC:(id)sender
{
    BOOL shouldEnable = [vncCheckbox state] == NSOnState;
    if (shouldEnable && ![self installPackagesForService:@"VNC" title:PPLocalizedString(@"Screen Sharing")]) {
        [vncCheckbox setState:NSOffState];
        return;
    }
    NSString *command = shouldEnable ? @"vnc-start" : @"vnc-stop";
    
    NSDebugLog(@"SharingController: %@ VNC", shouldEnable ? @"Starting" : @"Stopping");
    
    BOOL success = [self runHelperWithSudo:command];
    
    if (success) {
        vncEnabled = shouldEnable;
        
        // Announce or unannounce via mDNS
        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                // Announce VNC service (RFB)
                BOOL announced = [mgr announceService:GSServiceTypeVNC 
                                                                     port:5900 
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: VNC service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce VNC service via mDNS");
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeVNC];
                NSDebugLog(@"SharingController: VNC service unannounced from mDNS");
            }
        }
        
        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: VNC %@", shouldEnable ? @"started" : @"stopped");
    } else {
        // Revert checkbox state
        [vncCheckbox setState:vncEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"VNC Error"), 
                       PPLocalizedString(@"Failed to modify VNC service. Check system logs for details."), 
                       @"OK", nil, nil);
    }
}

- (void)toggleSFTP:(id)sender
{
    BOOL shouldEnable = [sftpCheckbox state] == NSOnState;
    NSString *command = shouldEnable ? @"sftp-start" : @"sftp-stop";
    
    NSDebugLog(@"SharingController: %@ SFTP", shouldEnable ? @"Starting" : @"Stopping");
    
    BOOL success = [self runHelperWithSudo:command];
    
    if (success) {
        sftpEnabled = shouldEnable;
        
        // Announce or unannounce via mDNS
        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                // Announce SFTP service
                BOOL announced = [mgr announceService:GSServiceTypeSFTP 
                                                                     port:22 
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: SFTP service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce SFTP service via mDNS");
                    NSRunAlertPanel(PPLocalizedString(@"SFTP Warning"), 
                                   PPLocalizedString(@"SFTP service started but could not be announced on the network."), 
                                   @"OK", nil, nil);
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeSFTP];
                NSDebugLog(@"SharingController: SFTP service unannounced from mDNS");
            }
        }
        
        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: SFTP %@", shouldEnable ? @"started" : @"stopped");
    } else {
        // Revert checkbox state
        [sftpCheckbox setState:sftpEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"SFTP Error"), 
                       PPLocalizedString(@"Failed to modify SFTP service.\n\n"
                       @"SFTP requires SSH to be installed and properly configured. "
                       @"Please ensure OpenSSH server is installed and the SFTP subsystem is enabled in sshd_config."), 
                       @"OK", nil, nil);
    }
}

- (void)toggleAFP:(id)sender
{
    BOOL shouldEnable = [afpCheckbox state] == NSOnState;
    if (shouldEnable && ![self installPackagesForService:@"AFP" title:PPLocalizedString(@"File Sharing")]) {
        [afpCheckbox setState:NSOffState];
        return;
    }
    NSString *command = shouldEnable ? @"afp-start" : @"afp-stop";
    
    NSDebugLog(@"SharingController: %@ AFP", shouldEnable ? @"Starting" : @"Stopping");
    
    BOOL success = [self runHelperWithSudo:command];
    
    if (success) {
        afpEnabled = shouldEnable;
        
        // Announce or unannounce via mDNS
        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                // Announce AFP service
                BOOL announced = [mgr announceService:GSServiceTypeAFP 
                                                                     port:548 
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: AFP service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce AFP service via mDNS");
                    NSRunAlertPanel(PPLocalizedString(@"AFP Warning"), 
                                   PPLocalizedString(@"AFP service started but could not be announced on the network."), 
                                   @"OK", nil, nil);
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeAFP];
                NSDebugLog(@"SharingController: AFP service unannounced from mDNS");
            }
        }
        
        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: AFP %@", shouldEnable ? @"started" : @"stopped");
    } else {
        // Revert checkbox state
        [afpCheckbox setState:afpEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"AFP Error"), 
                       PPLocalizedString(@"Failed to modify AFP service.\n\n"
                       @"Sharing files over AFP requires Netatalk to be installed. "
                       @"Please install Netatalk using your system's package manager:\n"
                       @"• Debian/Ubuntu: sudo apt-get install netatalk\n"
                       @"• Fedora/RHEL: sudo dnf install netatalk\n"
                       @"• FreeBSD: sudo pkg install netatalk3\n"
                       @"• Arch: sudo pacman -S netatalk"), 
                       @"OK", nil, nil);
    }
}

- (void)toggleSMB:(id)sender
{
    BOOL shouldEnable = [smbCheckbox state] == NSOnState;
    NSString *command = shouldEnable ? @"smb-start" : @"smb-stop";
    
    NSDebugLog(@"SharingController: %@ SMB", shouldEnable ? @"Starting" : @"Stopping");
    
    BOOL success = [self runHelperWithSudo:command];
    
    if (success) {
        smbEnabled = shouldEnable;
        
        // Announce or unannounce via mDNS
        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                // Announce SMB service
                BOOL announced = [mgr announceService:GSServiceTypeSMB 
                                                                     port:445 
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: SMB service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce SMB service via mDNS");
                    NSRunAlertPanel(PPLocalizedString(@"SMB Warning"), 
                                   PPLocalizedString(@"SMB service started but could not be announced on the network."), 
                                   @"OK", nil, nil);
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeSMB];
                NSDebugLog(@"SharingController: SMB service unannounced from mDNS");
            }
        }
        
        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: SMB %@", shouldEnable ? @"started" : @"stopped");
    } else {
        // Revert checkbox state
        [smbCheckbox setState:smbEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"Samba Error"), 
                       PPLocalizedString(@"Failed to modify Samba service.\n\n"
                       @"Samba (Windows file sharing) requires the Samba server to be installed. "
                       @"Please install Samba using your system's package manager:\n"
                       @"• Debian/Ubuntu: sudo apt-get install samba\n"
                       @"• Fedora/RHEL: sudo dnf install samba\n"
                       @"• FreeBSD: sudo pkg install samba413\n"
                       @"• Arch: sudo pacman -S samba\n\n"
                       @"You may also need to configure Samba in /etc/samba/smb.conf"), 
                       @"OK", nil, nil);
    }
}

- (void)toggleRDP:(id)sender
{
    BOOL shouldEnable = [rdpCheckbox state] == NSOnState;
    if (shouldEnable && ![self installPackagesForService:@"RDP" title:PPLocalizedString(@"Remote Desktop")]) {
        [rdpCheckbox setState:NSOffState];
        return;
    }
    NSString *command = shouldEnable ? @"rdp-start" : @"rdp-stop";

    NSDebugLog(@"SharingController: %@ Remote Desktop", shouldEnable ? @"Starting" : @"Stopping");

    BOOL success = [self runHelperWithSudo:command];

    if (success) {
        rdpEnabled = shouldEnable;

        // The helper only starts xrdp; without this wrapper a login over RDP
        // lands in the distribution's default session instead of Gershwin.
        NSError *sessionError = nil;
        BOOL sessionOK = shouldEnable
            ? [GSXrdpSession configureInHome:NSHomeDirectory()
                               sessionScript:[GSXrdpSession defaultSessionScript]
                                       error:&sessionError]
            : [GSXrdpSession restoreInHome:NSHomeDirectory() error:&sessionError];
        if (!sessionOK) {
            NSRunAlertPanel(PPLocalizedString(@"Remote Desktop Warning"),
                           PPLocalizedString(@"Could not set up the Gershwin session for Remote Desktop:\n%@"),
                           @"OK", nil, nil, [sessionError localizedDescription]);
        }

        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                BOOL announced = [mgr announceService:GSServiceTypeRDP
                                                                     port:3389
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: Remote Desktop service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce Remote Desktop service via mDNS");
                    NSRunAlertPanel(PPLocalizedString(@"Remote Desktop Warning"),
                                   PPLocalizedString(@"Remote Desktop started but could not be announced on the network."),
                                   @"OK", nil, nil);
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeRDP];
                NSDebugLog(@"SharingController: Remote Desktop service unannounced from mDNS");
            }
        }

        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: Remote Desktop %@", shouldEnable ? @"started" : @"stopped");
    } else {
        [rdpCheckbox setState:rdpEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"Remote Desktop Error"),
                       PPLocalizedString(@"Failed to modify Remote Desktop service.\n\n"
                       @"Remote Desktop requires xrdp to be installed.\n"
                       @"Please install xrdp using your system's package manager:\n"
                       @"• Debian/Ubuntu: sudo apt-get install xrdp\n"
                       @"• Fedora/RHEL: sudo dnf install xrdp\n"
                       @"• FreeBSD: sudo pkg install xrdp\n"
                       @"• Arch: sudo pacman -S xrdp"),
                        @"OK", nil, nil);
    }
}

- (void)toggleCloud:(id)sender
{
    BOOL shouldEnable = [cloudCheckbox state] == NSOnState;
    if (shouldEnable && ![self installPackagesForService:@"Cloud" title:PPLocalizedString(@"Cloud Sync")]) {
        [cloudCheckbox setState:NSOffState];
        return;
    }

    NSDebugLog(@"SharingController: %@ Cloud Sync", shouldEnable ? @"Starting" : @"Stopping");

    if (shouldEnable) {
        [self startRcloneDaemon];
    } else {
        [self stopRcloneDaemon];
    }

    [self refreshStatus:nil];
    NSDebugLog(@"SharingController: Cloud Sync %@", shouldEnable ? @"started" : @"stopped");
}

- (void)startRcloneDaemon
{
    if (![self getCloudInstalled]) {
        NSRunAlertPanel(PPLocalizedString(@"rclone not found"),
                       PPLocalizedString(@"rclone is not installed. Please install rclone to use Cloud Sync."),
                       @"OK", nil, nil);
        [cloudCheckbox setState:NSOffState];
        return;
    }

    if ([self getCloudStatus]) {
        NSDebugLog(@"SharingController: rclone RC daemon already running");
        return;
    }

    NSString *rclone = nil;
    NSDictionary *env = [[NSProcessInfo processInfo] environment];
    NSString *pathsStr = [env objectForKey: @"PATH"];
    NSArray *pathDirs = [pathsStr componentsSeparatedByString: @":"];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSString *dir in pathDirs) {
        NSString *fullPath = [dir stringByAppendingPathComponent: @"rclone"];
        if ([fm isExecutableFileAtPath: fullPath]) {
            rclone = fullPath;
            break;
        }
    }

    if (rclone == nil) {
        NSRunAlertPanel(PPLocalizedString(@"rclone not found"),
                       PPLocalizedString(@"rclone is not in PATH."),
                       @"OK", nil, nil);
        [cloudCheckbox setState:NSOffState];
        return;
    }

    // Redirect output to log file for debugging
    NSString *logPath = @"/tmp/rclone-daemon.log";
    NSString *errPath = @"/tmp/rclone-daemon.err";

    FILE *out = fopen([logPath UTF8String], "a");
    FILE *err = fopen([errPath UTF8String], "a");
    if (out) fprintf(out, "Starting rclone daemon...\n");
    if (err) fprintf(err, "Starting rclone daemon...\n");

    pid_t pid = fork();
    if (pid == 0) {
        // Child process - become session leader and redirect output
        if (setsid() == -1) {
            if (err) fprintf(err, "setsid failed: %d\n", errno);
        }
        if (out) freopen([logPath UTF8String], "a", stdout);
        if (err) freopen([errPath UTF8String], "a", stderr);

        execl([rclone UTF8String], [rclone UTF8String], "rcd", "--rc-no-auth", "--rc-addr", "localhost:5572", (char *)NULL);

        if (err) fprintf(err, "execl failed: %d\n", errno);
        _exit(1);
    }

    // Parent
    if (out) fclose(out);
    if (err) fclose(err);

    if (pid > 0) {
        [NSThread sleepForTimeInterval: 1.0];
        NSDebugLog(@"SharingController: Started rclone RC daemon with pid %d", pid);
    } else {
        NSDebugLog(@"SharingController: fork failed");
    }
}

- (void)stopRcloneDaemon
{
    NSTask *pkill = [[NSTask alloc] init];
    [pkill setLaunchPath: @"/bin/pkill"];
    [pkill setArguments: [NSArray arrayWithObjects: @"-f", @"rclone rcd", nil]];
    [pkill launch];
    [pkill waitUntilExit];
    [pkill release];

    NSDebugLog(@"SharingController: Stopped rclone RC daemon");
}

- (void)toggleMedia:(id)sender
{
    BOOL shouldEnable = [mediaCheckbox state] == NSOnState;
    NSString *command = shouldEnable ? @"media-start" : @"media-stop";

    NSDebugLog(@"SharingController: %@ Media Sharing", shouldEnable ? @"Starting" : @"Stopping");

    BOOL success = [self runHelperWithSudo:command];

    if (success) {
        mediaEnabled = shouldEnable;

        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                BOOL announced = [mgr announceService:GSServiceTypeMedia
                                                                     port:8200
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: Media Sharing service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce Media Sharing service via mDNS");
                    NSRunAlertPanel(PPLocalizedString(@"Media Sharing Warning"),
                                   PPLocalizedString(@"Media Sharing started but could not be announced on the network."),
                                   @"OK", nil, nil);
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeMedia];
                NSDebugLog(@"SharingController: Media Sharing service unannounced from mDNS");
            }
        }

        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: Media Sharing %@", shouldEnable ? @"started" : @"stopped");
    } else {
        [mediaCheckbox setState:mediaEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"Media Sharing Error"),
                       PPLocalizedString(@"Failed to modify Media Sharing service.\n\n"
                       @"Media Sharing requires MiniDLNA (ReadyMedia) to be installed.\n"
                       @"Please install using your system's package manager:\n"
                       @"• Debian/Ubuntu: sudo apt-get install minidlna\n"
                       @"• Fedora/RHEL: sudo dnf install minidlna\n"
                       @"• FreeBSD: sudo pkg install minidlna\n"
                       @"• Arch: sudo pacman -S minidlna"),
                       @"OK", nil, nil);
    }
}

- (void)toggleWeb:(id)sender
{
    BOOL shouldEnable = [webCheckbox state] == NSOnState;
    NSString *command = shouldEnable ? @"web-start" : @"web-stop";

    NSDebugLog(@"SharingController: %@ Web Server", shouldEnable ? @"Starting" : @"Stopping");

    BOOL success = [self runHelperWithSudo:command];

    if (success) {
        webEnabled = shouldEnable;

        if (shouldEnable) {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                BOOL announced = [mgr announceService:GSServiceTypeWeb
                                                                     port:80
                                                                txtRecord:nil];
                if (announced) {
                    NSDebugLog(@"SharingController: Web Server service announced via mDNS");
                } else {
                    NSDebugLog(@"SharingController: Failed to announce Web Server service via mDNS");
                    NSRunAlertPanel(PPLocalizedString(@"Web Server Warning"),
                                   PPLocalizedString(@"Web Server started but could not be announced on the network."),
                                   @"OK", nil, nil);
                }
            }
        } else {
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable]) {
                [mgr unannounceService:GSServiceTypeWeb];
                NSDebugLog(@"SharingController: Web Server service unannounced from mDNS");
            }
        }

        [self refreshStatus:nil];
        NSDebugLog(@"SharingController: Web Server %@", shouldEnable ? @"started" : @"stopped");
    } else {
        [webCheckbox setState:webEnabled ? NSOnState : NSOffState];
        NSRunAlertPanel(PPLocalizedString(@"Web Server Error"),
                       PPLocalizedString(@"Failed to modify Web Server service.\n\n"
                       @"Web Server requires nginx to be installed.\n"
                       @"Please install nginx using your system's package manager:\n"
                       @"• Debian/Ubuntu: sudo apt-get install nginx\n"
                       @"• Fedora/RHEL: sudo dnf install nginx\n"
                       @"• FreeBSD: sudo pkg install nginx\n"
                       @"• Arch: sudo pacman -S nginx"),
                       @"OK", nil, nil);
    }
}

- (void)refreshStatus:(id)sender
{
    NSDebugLog(@"SharingController: Refreshing service status");

    // Safety check: ensure UI elements exist before trying to update them
    if (!hostnameField || !sshCheckbox) {
        NSDebugLog(@"SharingController: UI not yet initialized, skipping refresh");
        return;
    }

    if (isRefreshingStatus) {
        NSDebugLog(@"SharingController: Refresh already in progress, skipping");
        return;
    }
    isRefreshingStatus = YES;

    // Run all blocking helper queries on a background thread, then
    // update the UI back on the main thread.
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *hostname = [self getHostname];
        BOOL ssh  = [self getSSHStatus];
        BOOL vnc  = [self getVNCStatus];
        BOOL sftp = [self getSFTPStatus];
        BOOL afp  = [self getAFPStatus];
        BOOL smb  = [self getSMBStatus];
        BOOL web  = [self getWebStatus];
        BOOL media  = [self getMediaStatus];
        BOOL rdp  = [self getRDPStatus];
        BOOL cloud = [self getCloudStatus];
        // Also query installation state for each service
        BOOL isSshInstalled  = [self getSSHInstalled];
        BOOL isVncInstalled  = [self getVNCInstalled];
        BOOL isSftpInstalled = [self getSFTPInstalled];
        BOOL isAfpInstalled  = [self getAFPInstalled];
        BOOL isSmbInstalled  = [self getSMBInstalled];
        BOOL isWebInstalled  = [self getWebInstalled];
        BOOL isMediaInstalled  = [self getMediaInstalled];
        BOOL isRdpInstalled  = [self getRDPInstalled];
        BOOL isCloudInstalled = [self getCloudInstalled];
        BOOL isX11Installed = [self getX11Installed];
        NSString *x11State = isX11Installed ? [self getX11State] : nil;

        dispatch_async(dispatch_get_main_queue(), ^{
            isRefreshingStatus = NO;
            [self updateX11UIWithState:x11State installed:isX11Installed sshRunning:ssh];
            [self updateUIWithHostname:hostname
                                   ssh:ssh vnc:vnc sftp:sftp afp:afp smb:smb web:web media:media rdp:rdp cloud:cloud
                          sshInstalled:isSshInstalled vncInstalled:isVncInstalled
                         sftpInstalled:isSftpInstalled afpInstalled:isAfpInstalled
                          smbInstalled:isSmbInstalled webInstalled:isWebInstalled mediaInstalled:isMediaInstalled rdpInstalled:isRdpInstalled cloudInstalled:isCloudInstalled];
        });
    });
}

/* The host name without a trailing ".local" (also "name.local."), so that
   adding the domain does not give name.local.local. */
static NSString *SharingHostWithoutLocalDomain(NSString *hostname)
{
    NSString *suffix = @".local";
    NSString *name = hostname;

    while ([name hasSuffix:@"."]) {
        name = [name substringToIndex:[name length] - 1];
    }
    if ([name length] > [suffix length]
        && [[name lowercaseString] hasSuffix:suffix]) {
        name = [name substringToIndex:[name length] - [suffix length]];
    }
    return name;
}

/* Says how other computers find this one, in the user's terms: the
   discovery backend and the number of announced services are details. */
- (void)showDiscoveryStatusForHostname:(NSString *)hostname
{
    GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
    hostname = SharingHostWithoutLocalDomain(hostname);
    if (mgr != nil && [mgr isAvailable]) {
        if ([hostname length] > 0) {
            [mdnsStatusLabel setStringValue:[NSString stringWithFormat:
                SharingLocalized(@"Computers on your local network can reach this computer at %@.local."), hostname]];
        } else {
            [mdnsStatusLabel setStringValue:
                SharingLocalized(@"Computers on your local network can find this computer by its name.")];
        }
        [mdnsStatusLabel setTextColor:[NSColor darkGrayColor]];
    } else {
        [mdnsStatusLabel setStringValue:
            SharingLocalized(@"Other computers cannot find this computer by its name. Install Avahi to announce shared services on the local network.")];
        [mdnsStatusLabel setTextColor:[NSColor grayColor]];
    }
}

- (void)updateUIWithHostname:(NSString *)hostname
                          ssh:(BOOL)ssh vnc:(BOOL)vnc sftp:(BOOL)sftp
                          afp:(BOOL)afp smb:(BOOL)smb web:(BOOL)web media:(BOOL)media rdp:(BOOL)rdp cloud:(BOOL)cloud
                 sshInstalled:(BOOL)isSshInstalled vncInstalled:(BOOL)isVncInstalled
                sftpInstalled:(BOOL)isSftpInstalled afpInstalled:(BOOL)isAfpInstalled
                 smbInstalled:(BOOL)isSmbInstalled webInstalled:(BOOL)isWebInstalled mediaInstalled:(BOOL)isMediaInstalled rdpInstalled:(BOOL)isRdpInstalled cloudInstalled:(BOOL)isCloudInstalled
{
    // Safety check in case the pane was unselected while we were querying
    if (!hostnameField || !sshCheckbox) {
        return;
    }

    // Update hostname only when the user is not actively editing the field
    if ([hostnameField currentEditor] == nil) {
        [hostnameField setStringValue:hostname];
        ASSIGN(currentHostname, hostname);
    }

    // Clear transient hostname status message (it's set by applyHostname on success)
    [hostnameStatusLabel setStringValue:@""];

    // Light grey for the "Not Installed" status
    NSColor *naColor = [NSColor colorWithCalibratedWhite:0.6 alpha:1.0];

    [self showDiscoveryStatusForHostname:hostname];
    GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];

    // Determine the address to show in connection info.
    // If mDNS is available, use hostname.local for cleaner, portable connection strings
    // that work across the local network without knowing the IP.
    NSString *serviceAddress;
    if (mgr && [mgr isAvailable]) {
        serviceAddress = [NSString stringWithFormat:@"%@.local",
            SharingHostWithoutLocalDomain(hostname)];
    } else {
        serviceAddress = [self getLocalIPAddress];
    }

    // --- SSH ---
    if (!isSshInstalled) {
        [sshCheckbox setEnabled:[self canInstallPackagesForService:@"SSH"]];
        [sshCheckbox setState:NSOffState];
        [sshStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [sshStatusLabel setTextColor:naColor];
        [sshInfoLabel setStringValue:[self canInstallPackagesForService:@"SSH"]
            ? PPLocalizedString(@"It is installed when you turn this on.")
            : PPLocalizedString(@"Install OpenSSH server (openssh-server) to enable Remote Login.")];
        [sshInfoLabel setHidden:NO];
    } else {
        [sshCheckbox setEnabled:YES];
        sshEnabled = ssh;
        [sshCheckbox setState:sshEnabled ? NSOnState : NSOffState];

        if (sshEnabled) {
            [sshStatusLabel setStringValue:PPLocalizedString(@"On")];
            [sshStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"To connect: ssh user@%@"), serviceAddress];
            [sshInfoLabel setStringValue:info];
            [sshInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeSSH]) {
                [mgr announceService:GSServiceTypeSSH port:22 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced SSH service via mDNS");
            }
        } else {
            [sshStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [sshStatusLabel setTextColor:[NSColor grayColor]];
            [sshInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeSSH]) {
                [mgr unannounceService:GSServiceTypeSSH];
                NSDebugLog(@"SharingController: Unannounced SSH service from mDNS");
            }
        }
    }

    // --- VNC ---
    if (!isVncInstalled) {
        [vncCheckbox setEnabled:[self canInstallPackagesForService:@"VNC"]];
        [vncCheckbox setState:NSOffState];
        [vncStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [vncStatusLabel setTextColor:naColor];
        [vncInfoLabel setStringValue:[self canInstallPackagesForService:@"VNC"]
            ? PPLocalizedString(@"It is installed when you turn this on.")
            : PPLocalizedString(@"Install a VNC server (x11vnc, TigerVNC, or TightVNC) to enable Screen Sharing.")];
        [vncInfoLabel setHidden:NO];
    } else {
        [vncCheckbox setEnabled:YES];
        vncEnabled = vnc;
        [vncCheckbox setState:vncEnabled ? NSOnState : NSOffState];

        if (vncEnabled) {
            [vncStatusLabel setStringValue:PPLocalizedString(@"On")];
            [vncStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"To connect: %@ (port 5900)"), serviceAddress];
            [vncInfoLabel setStringValue:info];
            [vncInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeVNC]) {
                [mgr announceService:GSServiceTypeVNC port:5900 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced VNC service via mDNS");
            }
        } else {
            [vncStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [vncStatusLabel setTextColor:[NSColor grayColor]];
            [vncInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeVNC]) {
                [mgr unannounceService:GSServiceTypeVNC];
                NSDebugLog(@"SharingController: Unannounced VNC service from mDNS");
            }
        }
    }

    // --- SFTP ---
    if (!isSftpInstalled) {
        [sftpCheckbox setEnabled:NO];
        [sftpCheckbox setState:NSOffState];
        [sftpStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [sftpStatusLabel setTextColor:naColor];
        [sftpInfoLabel setStringValue:PPLocalizedString(@"SFTP requires the OpenSSH server with SFTP subsystem enabled.")];
        [sftpInfoLabel setHidden:NO];
    } else {
        [sftpCheckbox setEnabled:YES];
        sftpEnabled = sftp;
        [sftpCheckbox setState:sftpEnabled ? NSOnState : NSOffState];

        if (sftpEnabled) {
            [sftpStatusLabel setStringValue:PPLocalizedString(@"On")];
            [sftpStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"SFTP via SSH: sftp user@%@"), serviceAddress];
            [sftpInfoLabel setStringValue:info];
            [sftpInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeSFTP]) {
                [mgr announceService:GSServiceTypeSFTP port:22 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced SFTP service via mDNS");
            }
        } else {
            [sftpStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [sftpStatusLabel setTextColor:[NSColor grayColor]];
            [sftpInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeSFTP]) {
                [mgr unannounceService:GSServiceTypeSFTP];
                NSDebugLog(@"SharingController: Unannounced SFTP service from mDNS");
            }
        }
    }

    // --- AFP ---
    if (!isAfpInstalled) {
        [afpCheckbox setEnabled:[self canInstallPackagesForService:@"AFP"]];
        [afpCheckbox setState:NSOffState];
        [afpStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [afpStatusLabel setTextColor:naColor];
        [afpInfoLabel setStringValue:[self canInstallPackagesForService:@"AFP"]
            ? PPLocalizedString(@"It is installed when you turn this on.")
            : PPLocalizedString(@"Install Netatalk to share files over AFP.")];
        [afpInfoLabel setHidden:NO];
    } else {
        [afpCheckbox setEnabled:YES];
        afpEnabled = afp;
        [afpCheckbox setState:afpEnabled ? NSOnState : NSOffState];

        if (afpEnabled) {
            [afpStatusLabel setStringValue:PPLocalizedString(@"On")];
            [afpStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"AFP available at: afp://%@ (port 548)"), serviceAddress];
            [afpInfoLabel setStringValue:info];
            [afpInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeAFP]) {
                [mgr announceService:GSServiceTypeAFP port:548 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced AFP service via mDNS");
            }
        } else {
            [afpStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [afpStatusLabel setTextColor:[NSColor grayColor]];
            [afpInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeAFP]) {
                [mgr unannounceService:GSServiceTypeAFP];
                NSDebugLog(@"SharingController: Unannounced AFP service from mDNS");
            }
        }
    }

    // --- SMB ---
    if (!isSmbInstalled) {
        [smbCheckbox setEnabled:NO];
        [smbCheckbox setState:NSOffState];
        [smbStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [smbStatusLabel setTextColor:naColor];
        [smbInfoLabel setStringValue:PPLocalizedString(@"Install Samba to share files over SMB.")];
        [smbInfoLabel setHidden:NO];
    } else {
        [smbCheckbox setEnabled:YES];
        smbEnabled = smb;
        [smbCheckbox setState:smbEnabled ? NSOnState : NSOffState];

        if (smbEnabled) {
            [smbStatusLabel setStringValue:PPLocalizedString(@"On")];
            [smbStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"SMB available at: smb://%@"), serviceAddress];
            [smbInfoLabel setStringValue:info];
            [smbInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeSMB]) {
                [mgr announceService:GSServiceTypeSMB port:445 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced SMB service via mDNS");
            }
        } else {
            [smbStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [smbStatusLabel setTextColor:[NSColor grayColor]];
            [smbInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeSMB]) {
                [mgr unannounceService:GSServiceTypeSMB];
                NSDebugLog(@"SharingController: Unannounced SMB service from mDNS");
            }
        }
    }

    // --- Web Server ---
    if (!isWebInstalled) {
        [webCheckbox setEnabled:NO];
        [webCheckbox setState:NSOffState];
        [webStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [webStatusLabel setTextColor:naColor];
        [webInfoLabel setStringValue:PPLocalizedString(@"Install nginx to enable Web Server.")];
        [webInfoLabel setHidden:NO];
    } else {
        [webCheckbox setEnabled:YES];
        webEnabled = web;
        [webCheckbox setState:webEnabled ? NSOnState : NSOffState];

        if (webEnabled) {
            [webStatusLabel setStringValue:PPLocalizedString(@"On")];
            [webStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"Web Server available at: http://%@"), serviceAddress];
            [webInfoLabel setStringValue:info];
            [webInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeWeb]) {
                [mgr announceService:GSServiceTypeWeb port:80 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced Web Server service via mDNS");
            }
        } else {
            [webStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [webStatusLabel setTextColor:[NSColor grayColor]];
            [webInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeWeb]) {
                [mgr unannounceService:GSServiceTypeWeb];
                NSDebugLog(@"SharingController: Unannounced Web Server service from mDNS");
            }
        }
    }

    // --- Media Sharing ---
    if (!isMediaInstalled) {
        [mediaCheckbox setEnabled:NO];
        [mediaCheckbox setState:NSOffState];
        [mediaStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [mediaStatusLabel setTextColor:naColor];
        [mediaInfoLabel setStringValue:PPLocalizedString(@"Install MiniDLNA (ReadyMedia) to enable Media Sharing.")];
        [mediaInfoLabel setHidden:NO];
    } else {
        [mediaCheckbox setEnabled:YES];
        mediaEnabled = media;
        [mediaCheckbox setState:mediaEnabled ? NSOnState : NSOffState];

        if (mediaEnabled) {
            [mediaStatusLabel setStringValue:PPLocalizedString(@"On")];
            [mediaStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"Media Sharing available at: http://%@:8200"), serviceAddress];
            [mediaInfoLabel setStringValue:info];
            [mediaInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeMedia]) {
                [mgr announceService:GSServiceTypeMedia port:8200 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced Media Sharing service via mDNS");
            }
        } else {
            [mediaStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [mediaStatusLabel setTextColor:[NSColor grayColor]];
            [mediaInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeMedia]) {
                [mgr unannounceService:GSServiceTypeMedia];
                NSDebugLog(@"SharingController: Unannounced Media Sharing service from mDNS");
            }
        }
    }

    // --- Remote Desktop ---
    if (!isRdpInstalled) {
        [rdpCheckbox setEnabled:[self canInstallPackagesForService:@"RDP"]];
        [rdpCheckbox setState:NSOffState];
        [rdpStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [rdpStatusLabel setTextColor:naColor];
        [rdpInfoLabel setStringValue:[self canInstallPackagesForService:@"RDP"]
            ? PPLocalizedString(@"It is installed when you turn this on.")
            : PPLocalizedString(@"Install xrdp to enable Remote Desktop.")];
        [rdpInfoLabel setHidden:NO];
    } else {
        [rdpCheckbox setEnabled:YES];
        rdpEnabled = rdp;
        [rdpCheckbox setState:rdpEnabled ? NSOnState : NSOffState];

        if (rdpEnabled) {
            [rdpStatusLabel setStringValue:PPLocalizedString(@"On")];
            [rdpStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"Remote Desktop available at: %@:3389"), serviceAddress];
            if (![GSXrdpSession isConfiguredInHome:NSHomeDirectory()]) {
                info = [info stringByAppendingString:PPLocalizedString(@" (Gershwin session not set up)")];
            }
            [rdpInfoLabel setStringValue:info];
            [rdpInfoLabel setHidden:NO];

            // Ensure mDNS announcement is active
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                ![mgr isServiceAnnounced:GSServiceTypeRDP]) {
                [mgr announceService:GSServiceTypeRDP port:3389 txtRecord:nil];
                NSDebugLog(@"SharingController: Re-announced Remote Desktop service via mDNS");
            }
        } else {
            [rdpStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [rdpStatusLabel setTextColor:[NSColor grayColor]];
            [rdpInfoLabel setHidden:YES];

            // Ensure mDNS announcement is stopped
            GSServiceDiscoveryManager *mgr = [self ensureServiceDiscoveryManager];
            if (mgr && [mgr isAvailable] &&
                [mgr isServiceAnnounced:GSServiceTypeRDP]) {
                [mgr unannounceService:GSServiceTypeRDP];
                NSDebugLog(@"SharingController: Unannounced Remote Desktop service from mDNS");
            }
        }
    }

    // --- Cloud Sync ---
    if (!isCloudInstalled) {
        [cloudCheckbox setEnabled:[self canInstallPackagesForService:@"Cloud"]];
        [cloudCheckbox setState:NSOffState];
        [cloudStatusLabel setStringValue:SharingLocalized(@"Not Installed")];
        [cloudStatusLabel setTextColor:naColor];
        [cloudInfoLabel setStringValue:[self canInstallPackagesForService:@"Cloud"]
            ? PPLocalizedString(@"It is installed when you turn this on.")
            : PPLocalizedString(@"Install rclone to enable Cloud Sync.")];
        [cloudInfoLabel setHidden:NO];
    } else {
        [cloudCheckbox setEnabled:YES];
        cloudEnabled = cloud;
        [cloudCheckbox setState:cloudEnabled ? NSOnState : NSOffState];

        if (cloudEnabled) {
            [cloudStatusLabel setStringValue:PPLocalizedString(@"On")];
            [cloudStatusLabel setTextColor:[NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]];

            NSString *info = [NSString stringWithFormat:PPLocalizedString(@"Cloud Sync running at http://localhost:5572")];
            [cloudInfoLabel setStringValue:info];
            [cloudInfoLabel setHidden:NO];
        } else {
            [cloudStatusLabel setStringValue:PPLocalizedString(@"Off")];
            [cloudStatusLabel setTextColor:[NSColor grayColor]];
            [cloudInfoLabel setHidden:YES];
        }
    }
}

#pragma mark - UI Creation

- (NSView *)createMainView
{
    // Following AppearanceMetrics design philosophy:
    // - All spacing must be multiples of 4px (4, 8, 12, 16, 20, 24)
    // - Use spacing to group controls rather than group boxes
    // - Checkboxes spaced 20px baseline-to-baseline
    // - 24px margins from window edges
    // - 8px between control and its label
    // - 20px between control groups
    
    CGFloat viewHeight = 446;
    NSView *mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 595, viewHeight)];
    [mainView setAutoresizingMask:NSViewWidthSizable];

    CGFloat yPos = viewHeight - METRICS_CONTENT_TOP_MARGIN - 12;  // Start from top with proper margin
    CGFloat leftMargin = METRICS_CONTENT_SIDE_MARGIN;  // 24px from window edge
    CGFloat width = 595 - (METRICS_CONTENT_SIDE_MARGIN * 2);  // 24px margins on both sides
    
    // Hostname section
    // The label sits 1pt above the field's origin so their text baselines line up.
    const CGFloat labelWidth = 110;
    NSTextField *hostnameLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(leftMargin, yPos - METRICS_TEXT_INPUT_FIELD_HEIGHT + 1, labelWidth, 20)];
    [hostnameLabel setStringValue:SharingLocalized(@"Computer Name:")];
    [hostnameLabel setBezeled:NO];
    [hostnameLabel setDrawsBackground:NO];
    [hostnameLabel setEditable:NO];
    [hostnameLabel setSelectable:NO];
    [hostnameLabel setFont:[NSFont systemFontOfSize:13]];
    [mainView addSubview:hostnameLabel];
    [hostnameLabel release];
    
    CGFloat fieldLeft = leftMargin + labelWidth + METRICS_SPACE_8;
    CGFloat buttonWidth = METRICS_BUTTON_MIN_WIDTH;
    CGFloat fieldWidth = width - labelWidth - METRICS_SPACE_8 - buttonWidth - METRICS_SPACE_12;
    
    hostnameField = [[NSTextField alloc] initWithFrame:NSMakeRect(fieldLeft, yPos - METRICS_TEXT_INPUT_FIELD_HEIGHT, fieldWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [hostnameField setStringValue:@""];
    [hostnameField setFont:[NSFont systemFontOfSize:13]];
    [hostnameField setTarget:self];
    [hostnameField setAction:@selector(applyHostname:)];
    [mainView addSubview:hostnameField];
    
    applyHostnameButton = [[NSButton alloc] initWithFrame:NSMakeRect(fieldLeft + fieldWidth + METRICS_SPACE_12, yPos - METRICS_BUTTON_HEIGHT, buttonWidth, METRICS_BUTTON_HEIGHT)];
    [applyHostnameButton setTitle:PPLocalizedString(@"Apply")];
    [applyHostnameButton setTarget:self];
    [applyHostnameButton setAction:@selector(applyHostname:)];
    [applyHostnameButton setBezelStyle:NSRoundedBezelStyle];
    [applyHostnameButton setEnabled:NO];
    [mainView addSubview:applyHostnameButton];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(hostnameDidChange:)
                                                 name:NSControlTextDidChangeNotification
                                               object:hostnameField];
    
    yPos -= METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;
    
    // Below the field, not on it: a label over the field takes the clicks
    // meant for it.
    hostnameStatusLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(fieldLeft, yPos - 20, fieldWidth, 20)];
    [hostnameStatusLabel setStringValue:@""];
    [hostnameStatusLabel setBezeled:NO];
    [hostnameStatusLabel setDrawsBackground:NO];
    [hostnameStatusLabel setEditable:NO];
    [hostnameStatusLabel setSelectable:NO];
    [hostnameStatusLabel setFont:[NSFont systemFontOfSize:11]];
    [mainView addSubview:hostnameStatusLabel];
    
    yPos -= 20 + METRICS_SPACE_20;
    
    // mDNS status at bottom (fixed position)
    const CGFloat mDNSHeight = 40;
    const CGFloat mDNSBottom = METRICS_CONTENT_BOTTOM_MARGIN;
    mdnsStatusLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(leftMargin, mDNSBottom, width, mDNSHeight)];
    [mdnsStatusLabel setBezeled:NO];
    [mdnsStatusLabel setDrawsBackground:NO];
    [mdnsStatusLabel setEditable:NO];
    [mdnsStatusLabel setSelectable:NO];
    [mdnsStatusLabel setFont:[NSFont systemFontOfSize:11]];
    [mdnsStatusLabel setTextColor:[NSColor darkGrayColor]];
    [mainView addSubview:mdnsStatusLabel];
    [mdnsStatusLabel release];
    
    [self showDiscoveryStatusForHostname:nil];
    
    // Tab view fills all space between hostname section and mDNS section
    CGFloat mDNSTop = mDNSBottom + mDNSHeight;
    CGFloat gapAboveMDNS = METRICS_SPACE_20;
    CGFloat tabViewY = mDNSTop + gapAboveMDNS;
    CGFloat tabViewHeight = yPos - tabViewY;
    NSTabView *serviceTabView = [[NSTabView alloc] initWithFrame:NSMakeRect(leftMargin, tabViewY, width, tabViewHeight)];
    [serviceTabView setTabViewType:NSTopTabsBezelBorder];
    [serviceTabView setFont:[NSFont systemFontOfSize:11]];
    [serviceTabView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [mainView addSubview:serviceTabView];
    [serviceTabView release];
    
    // Each service row: 18px checkbox, 20px info label below with 8px gap, 12px spacing to next row
    const CGFloat kRowH = METRICS_RADIO_BUTTON_SIZE + METRICS_SPACE_8 + 20 + METRICS_SPACE_12;
    const CGFloat kTabContentTop = METRICS_SPACE_12;
    const CGFloat kTabContentLeft = METRICS_SPACE_12;
    
    CGFloat (^addService)(NSView *, CGFloat, NSButton **, NSTextField **, NSTextField **, NSString *, NSString *, SEL, BOOL) =
    ^(NSView *container, CGFloat y, NSButton **checkbox, NSTextField **status, NSTextField **info,
      NSString *title, NSString *statusText, SEL action, BOOL enabled) {
        // Checkbox: 18px tall, bottom at y
        *checkbox = [[NSButton alloc] initWithFrame:NSMakeRect(kTabContentLeft, y - METRICS_RADIO_BUTTON_SIZE, 200, METRICS_RADIO_BUTTON_SIZE)];
        [*checkbox setTitle:title];
        [*checkbox setButtonType:NSSwitchButton];
        [*checkbox setTarget:self];
        [*checkbox setAction:action];
        [*checkbox setFont:[NSFont systemFontOfSize:13]];
        [*checkbox setEnabled:enabled];
        [container addSubview:*checkbox];
        [*checkbox release];
        
        // Status label: 20px tall, its baseline on the checkbox title's
        CGFloat statusY = y - METRICS_RADIO_BUTTON_SIZE - 2;
        *status = [[NSTextField alloc] initWithFrame:NSMakeRect(kTabContentLeft + 210, statusY, 110, 20)];
        [*status setStringValue:statusText];
        [*status setBezeled:NO];
        [*status setDrawsBackground:NO];
        [*status setEditable:NO];
        [*status setSelectable:NO];
        [*status setFont:[NSFont boldSystemFontOfSize:13]];
        [*status setTextColor:[NSColor grayColor]];
        [container addSubview:*status];
        [*status release];
        
        // Info label: below checkbox with 8px gap
        *info = [[NSTextField alloc] initWithFrame:NSMakeRect(kTabContentLeft, y - METRICS_RADIO_BUTTON_SIZE - METRICS_SPACE_8 - 20, width - kTabContentLeft * 2, 20)];
        [*info setStringValue:@""];
        [*info setBezeled:NO];
        [*info setDrawsBackground:NO];
        [*info setEditable:NO];
        [*info setSelectable:YES];
        [*info setFont:[NSFont systemFontOfSize:11]];
        [*info setTextColor:[NSColor darkGrayColor]];
        [*info setHidden:YES];
        [container addSubview:*info];
        [*info release];
        
        return y - kRowH;
    };
    
    // Build each tab: content height = tabViewHeight - tab bar (~30px)
    CGFloat tabContentH = tabViewHeight - 30;
    
    // Tab 1: File Sharing (SFTP, AFP, SMB)
    NSTabViewItem *fileTab = [[NSTabViewItem alloc] initWithIdentifier:@"file"];
    [fileTab setLabel:PPLocalizedString(@"File Sharing")];
    {
        NSView *tv = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, tabContentH)];
        CGFloat ty = tabContentH - kTabContentTop;
        ty = addService(tv, ty, &sftpCheckbox, &sftpStatusLabel, &sftpInfoLabel,
                        PPLocalizedString(@"File Transfer (SFTP)"), PPLocalizedString(@"Off"), @selector(toggleSFTP:), YES);
        ty = addService(tv, ty, &afpCheckbox, &afpStatusLabel, &afpInfoLabel,
                        PPLocalizedString(@"AFP File Sharing"), PPLocalizedString(@"Off"), @selector(toggleAFP:), YES);
        addService(tv, ty, &smbCheckbox, &smbStatusLabel, &smbInfoLabel,
                   PPLocalizedString(@"Windows File Sharing (SMB)"), PPLocalizedString(@"Off"), @selector(toggleSMB:), YES);
        [fileTab setView:tv];
        [tv release];
    }
    [serviceTabView addTabViewItem:fileTab];
    [fileTab release];
    
    // Tab 2: Remote Access (SSH, VNC, RDP)
    NSTabViewItem *remoteTab = [[NSTabViewItem alloc] initWithIdentifier:@"remote"];
    [remoteTab setLabel:PPLocalizedString(@"Remote Access")];
    {
        NSView *tv = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, tabContentH)];
        CGFloat ty = tabContentH - kTabContentTop;
        ty = addService(tv, ty, &sshCheckbox, &sshStatusLabel, &sshInfoLabel,
                        PPLocalizedString(@"Remote Login (SSH)"), PPLocalizedString(@"Off"), @selector(toggleSSH:), YES);
        ty = addService(tv, ty, &x11Checkbox, &x11StatusLabel, &x11InfoLabel,
                        SharingLocalized(@"X11 Forwarding over SSH"), SharingLocalized(@"Off"), @selector(toggleX11:), YES);
        ty = addService(tv, ty, &vncCheckbox, &vncStatusLabel, &vncInfoLabel,
                        PPLocalizedString(@"Screen Sharing (VNC)"), PPLocalizedString(@"Off"), @selector(toggleVNC:), YES);
        addService(tv, ty, &rdpCheckbox, &rdpStatusLabel, &rdpInfoLabel,
                   PPLocalizedString(@"Remote Desktop (RDP)"), PPLocalizedString(@"Off"), @selector(toggleRDP:), YES);
        [remoteTab setView:tv];
        [tv release];
    }
    [serviceTabView addTabViewItem:remoteTab];
    [remoteTab release];
    
    // Tab 3: Servers (Web, Media)
    NSTabViewItem *webTab = [[NSTabViewItem alloc] initWithIdentifier:@"web"];
    [webTab setLabel:PPLocalizedString(@"Servers")];
    {
        NSView *tv = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, tabContentH)];
        CGFloat ty = tabContentH - kTabContentTop;
        ty = addService(tv, ty, &webCheckbox, &webStatusLabel, &webInfoLabel,
                        PPLocalizedString(@"Web Server (nginx)"), PPLocalizedString(@"Off"), @selector(toggleWeb:), YES);
        addService(tv, ty, &mediaCheckbox, &mediaStatusLabel, &mediaInfoLabel,
                   PPLocalizedString(@"Media Sharing (MiniDLNA)"), PPLocalizedString(@"Off"), @selector(toggleMedia:), YES);
        [webTab setView:tv];
        [tv release];
    }
    [serviceTabView addTabViewItem:webTab];
    [webTab release];

    // Tab 4: Cloud (Cloud Sync via rclone)
    NSTabViewItem *cloudTab = [[NSTabViewItem alloc] initWithIdentifier:@"cloud"];
    [cloudTab setLabel:PPLocalizedString(@"Cloud")];
    {
        NSView *tv = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, tabContentH)];
        CGFloat ty = tabContentH - kTabContentTop;
        addService(tv, ty, &cloudCheckbox, &cloudStatusLabel, &cloudInfoLabel,
                   PPLocalizedString(@"Cloud Sync (rclone)"), PPLocalizedString(@"Off"), @selector(toggleCloud:), YES);
        [cloudTab setView:tv];
        [tv release];
    }
    [serviceTabView addTabViewItem:cloudTab];
    [cloudTab release];

    // Don't call refreshStatus here - it will be called in mainViewDidLoad
    // when the pane is actually displayed

    return [mainView autorelease];
}

@end
