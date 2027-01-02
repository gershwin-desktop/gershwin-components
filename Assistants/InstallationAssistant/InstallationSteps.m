/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// InstallationSteps.m
// Installation Assistant - Custom Step Classes
//

#import "InstallationSteps.h"

#import <sys/utsname.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>

// ============================================================================
// Helper: Detect NextBSD
// ============================================================================
// NextBSD compiles as FreeBSD and can report itself as FreeBSD, so it is
// detected by nextbsd-version, which both NextBSD image builders write and no
// other system has. It installs with its own engine (nextbsd-userland
// nextbsd-installer) instead of installer-FreeBSD.sh.
#define IA_NEXTBSD_INSTALL_ENGINE @"/usr/libexec/nextbsd-installer/do-install.sh"
#define IA_NEXTBSD_PROBE_DISKS    @"/usr/libexec/nextbsd-installer/probe-disks.sh"

static BOOL IAIsNextBSD(void)
{
    return access("/bin/nextbsd-version", F_OK) == 0;
}

// ============================================================================
// Helper: Convert NextBSD probe-disks.sh output to the --list-disks JSON
// ============================================================================
// probe-disks.sh prints DISK<TAB>dev<TAB>size<TAB>model<TAB>is_media lines.
// The booted medium (is_media 1) is left out so it cannot be picked as target.
static NSData *IANextBSDDisksJSON(NSString *probeOutput)
{
    NSMutableArray *disks = [NSMutableArray array];
    for (NSString *line in [probeOutput componentsSeparatedByString:@"\n"]) {
        NSArray *f = [line componentsSeparatedByString:@"\t"];
        if ([f count] < 5 || ![f[0] isEqualToString:@"DISK"]) continue;
        if ([f[4] isEqualToString:@"1"]) continue;
        [disks addObject:@{
            @"devicePath": [@"/dev/" stringByAppendingString:f[1]],
            @"name": f[1],
            @"description": f[3],
            @"sizeBytes": @0,
            @"formattedSize": f[2]
        }];
    }
    return [NSJSONSerialization dataWithJSONObject:disks options:0 error:NULL];
}

// ============================================================================
// Helper: Detect whether the real kernel is FreeBSD (even under Linux compat)
// ============================================================================
static BOOL IAIsFreeBSD(void)
{
    if (IAIsNextBSD()) {
        return YES;
    }
    struct utsname u;
    if (uname(&u) == 0 && strcmp(u.sysname, "FreeBSD") == 0) {
        return YES;
    }
    /* uname may report "Linux" under FreeBSD Linux compatibility layer.
     * Detect real FreeBSD by checking for freebsd-version or /etc/rc.conf
     * combined with sysctl kern.ostype. */
    if (access("/bin/freebsd-version", X_OK) == 0) {
        NSDebugLLog(@"gwcomp", @"IAIsFreeBSD: detected FreeBSD via /bin/freebsd-version");
        return YES;
    }
    if (access("/etc/rc.conf", R_OK) == 0 && access("/sbin/sysctl", X_OK) == 0) {
        /* Double check with sysctl kern.ostype */
        FILE *fp = popen("sysctl -n kern.ostype 2>/dev/null", "r");
        if (fp) {
            char buf[64] = {0};
            if (fgets(buf, sizeof(buf), fp) != NULL) {
                /* Strip trailing newline */
                char *nl = strchr(buf, '\n');
                if (nl) *nl = '\0';
                if (strcmp(buf, "FreeBSD") == 0) {
                    pclose(fp);
                    NSDebugLLog(@"gwcomp", @"IAIsFreeBSD: detected FreeBSD via sysctl kern.ostype");
                    return YES;
                }
            }
            pclose(fp);
        }
    }
    return NO;
}

// ============================================================================
// Helper: Determine installer script path from app bundle
// ============================================================================
NSString *IAInstallerScriptPath(void)
{
    NSString *scriptName = IAIsFreeBSD() ? @"installer-FreeBSD" : @"installer-Linux";
    NSDebugLLog(@"gwcomp", @"IAInstallerScriptPath: selected script %@", scriptName);

    NSString *path = [[NSBundle mainBundle] pathForResource:scriptName ofType:@"sh"];
    if (!path) {
        NSDebugLLog(@"gwcomp", @"IAInstallerScriptPath: script %@.sh not found in bundle, searching in Resources/", scriptName);
        NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
        path = [bundlePath stringByAppendingPathComponent:
                [NSString stringWithFormat:@"Resources/%@.sh", scriptName]];
    }
    NSDebugLLog(@"gwcomp", @"IAInstallerScriptPath: using script at %@", path);
    return path;
}

// ============================================================================
// Helper: Ask the ISO engine what this system can do
// ============================================================================
static NSString *IAISOScriptPath(void)
{
    return [[NSBundle mainBundle] pathForResource:@"installer-ISO" ofType:@"sh"];
}

IAISORoute *IACheckISORoute(void)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:IAISOScriptPath()];
    [task setArguments:@[@"--check"]];

    NSPipe *outPipe = [NSPipe pipe];
    [task setStandardOutput:outPipe];

    NSString *output = @"";
    @try {
        [task launch];
        NSData *data = [[outPipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        output = [[[NSString alloc] initWithData:data
                                        encoding:NSUTF8StringEncoding] autorelease];
    } @catch (NSException *ex) {
        NSDebugLLog(@"gwcomp", @"IACheckISORoute: %@", ex);
    }
    [task release];
    return [IAISORoute routeFromCheckOutput:output];
}

/* Inner width of the assistant card: every page fills it, the card already
 * provides the window margins. */
static const CGFloat IAPageWidth = 378.0;

@implementation IADiskInfo
@synthesize devicePath, name, diskDescription, sizeBytes, formattedSize, displayName;

- (void)dealloc
{
    [devicePath release];
    [name release];
    [diskDescription release];
    [formattedSize release];
    [displayName release];
    [super dealloc];
}
@end

@implementation IALicenseStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"License Agreement", @"");
        self.stepDescription = NSLocalizedString(@"Please read and accept the software license", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupView
{
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, IAPageWidth, 250)];

    // The license fills the page above the checkbox that accepts it
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 26, IAPageWidth, 224)];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHasHorizontalScroller:NO];
    [scrollView setBorderType:NSBezelBorder];

    _licenseTextView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, [scrollView contentSize].width, 224)];
    [_licenseTextView setHorizontallyResizable:NO];
    [_licenseTextView setVerticallyResizable:YES];
    [_licenseTextView setAutoresizingMask:NSViewWidthSizable];
    [_licenseTextView setEditable:NO];
    [_licenseTextView setString:@"BSD 2-Clause License\n\nCopyright (c) 2023, Gershwin Project\nAll rights reserved.\n\nRedistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:\n\n1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.\n\n2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.\n\nTHIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS \"AS IS\" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE."];
    
    [scrollView setDocumentView:_licenseTextView];
    [_stepView addSubview:scrollView];
    [scrollView release];
    
    // Agreement checkbox
    _agreeCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, IAPageWidth, 18)];
    [_agreeCheckbox setButtonType:NSSwitchButton];
    [_agreeCheckbox setTitle:NSLocalizedString(@"I agree to the terms and conditions of this license", @"")];
    [_agreeCheckbox setState:NSOffState];
    [_agreeCheckbox setTarget:self];
    [_agreeCheckbox setAction:@selector(checkboxChanged:)];
    [_stepView addSubview:_agreeCheckbox];
}

- (void)checkboxChanged:(id)sender
{
    [self requestNavigationUpdate];
}

- (void)requestNavigationUpdate
{
    NSWindow *window = [[self stepView] window];
    if (!window) {
        window = [NSApp keyWindow];
    }
    NSWindowController *wc = [window windowController];
    if ([wc isKindOfClass:[GSAssistantWindow class]]) {
        GSAssistantWindow *assistantWindow = (GSAssistantWindow *)wc;
        [assistantWindow updateNavigationButtons];
    }
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    return ([_agreeCheckbox state] == NSOnState);
}

- (BOOL)userAgreedToLicense
{
    return ([_agreeCheckbox state] == NSOnState);
}

@end

@implementation IADestinationStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Installation Location", @"");
        self.stepDescription = NSLocalizedString(@"Choose where to install the software", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupView
{
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
    
    // Destination selection
    NSTextField *destinationLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 160, 150, 20)];
    [destinationLabel setStringValue:NSLocalizedString(@"Install to:", @"")];
    [destinationLabel setBezeled:NO];
    [destinationLabel setDrawsBackground:NO];
    [destinationLabel setEditable:NO];
    [destinationLabel setSelectable:NO];
    [_stepView addSubview:destinationLabel];
    [destinationLabel release];
    
    _destinationPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 130, 300, 24)];
    [_destinationPopup addItemWithTitle:@"/usr/local"];
    [_destinationPopup addItemWithTitle:@"/opt/gershwin"];
    [_destinationPopup addItemWithTitle:NSLocalizedString(@"Choose...", @"")];
    [_stepView addSubview:_destinationPopup];
    
    // Space requirements
    _spaceRequiredLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 90, 350, 20)];
    [_spaceRequiredLabel setStringValue:NSLocalizedString(@"Space required: 2.5 GB", @"")];
    [_spaceRequiredLabel setBezeled:NO];
    [_spaceRequiredLabel setDrawsBackground:NO];
    [_spaceRequiredLabel setEditable:NO];
    [_spaceRequiredLabel setSelectable:NO];
    [_stepView addSubview:_spaceRequiredLabel];
    
    _spaceAvailableLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 70, 350, 20)];
    [_spaceAvailableLabel setStringValue:NSLocalizedString(@"Space available: 15.2 GB", @"")];
    [_spaceAvailableLabel setBezeled:NO];
    [_spaceAvailableLabel setDrawsBackground:NO];
    [_spaceAvailableLabel setEditable:NO];
    [_spaceAvailableLabel setSelectable:NO];
    [_stepView addSubview:_spaceAvailableLabel];
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    // Always can continue - a destination is pre-selected
    return YES;
}

- (NSString *)selectedDestination
{
    return [_destinationPopup titleOfSelectedItem];
}

@end

@implementation IAOptionsStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Installation Options", @"");
        self.stepDescription = NSLocalizedString(@"Select components to install", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupView
{
    // A label, then its group of checkboxes 8 points below, 20 points apart
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, IAPageWidth, 96)];

    NSTextField *optionsLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 78, IAPageWidth, 18)];
    [optionsLabel setStringValue:NSLocalizedString(@"Choose optional components to install:", @"")];
    [optionsLabel setBezeled:NO];
    [optionsLabel setDrawsBackground:NO];
    [optionsLabel setEditable:NO];
    [optionsLabel setSelectable:NO];
    [_stepView addSubview:optionsLabel];
    [optionsLabel release];
    
    // Development Tools checkbox
    _installDevelopmentToolsCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(0, 52, IAPageWidth, 18)];
    [_installDevelopmentToolsCheckbox setButtonType:NSSwitchButton];
    [_installDevelopmentToolsCheckbox setTitle:NSLocalizedString(@"Development Tools (GCC, Make, etc.)", @"")];
    [_installDevelopmentToolsCheckbox setState:NSOnState]; // Default to checked
    [_stepView addSubview:_installDevelopmentToolsCheckbox];
    
    // Linux Compatibility checkbox
    _installLinuxCompatibilityCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(0, 32, IAPageWidth, 18)];
    [_installLinuxCompatibilityCheckbox setButtonType:NSSwitchButton];
    [_installLinuxCompatibilityCheckbox setTitle:NSLocalizedString(@"Linux Compatibility Layer", @"")];
    [_installLinuxCompatibilityCheckbox setState:NSOnState]; // Default to checked
    [_stepView addSubview:_installLinuxCompatibilityCheckbox];
    
    // Documentation checkbox
    _installDocumentationCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(0, 12, IAPageWidth, 18)];
    [_installDocumentationCheckbox setButtonType:NSSwitchButton];
    [_installDocumentationCheckbox setTitle:NSLocalizedString(@"Documentation and Examples", @"")];
    [_installDocumentationCheckbox setState:NSOnState]; // Default to checked
    [_stepView addSubview:_installDocumentationCheckbox];
}

- (NSView *)stepView
{
    return _stepView;
}

- (BOOL)canContinue
{
    // Always can continue - at least core components will be installed
    return YES;
}

- (BOOL)installDevelopmentTools
{
    return ([_installDevelopmentToolsCheckbox state] == NSOnState);
}

- (BOOL)installLinuxCompatibility
{
    return ([_installLinuxCompatibilityCheckbox state] == NSOnState);
}

- (BOOL)installDocumentation
{
    return ([_installDocumentationCheckbox state] == NSOnState);
}

@end

// ============================================================================
// IAWelcomeStep - simple welcome screen
// ============================================================================

@implementation IAWelcomeStep

@synthesize stepTitle, stepDescription, delegate;

- (instancetype)initWithRoute:(IAISORoute *)route
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Welcome", @"");
        /* The welcome is one block of text in the card rather than a
         * generic line followed by the real message. */
        self.stepDescription = [NSString stringWithFormat:@"%@\n\n%@",
            NSLocalizedString(@"This assistant will guide you through installing the operating system.", @""),
            NSLocalizedString(@"Click Continue to begin.", @"")];
        [self setupViewWithRoute:route];
    }
    return self;
}

- (void)dealloc
{
    [_isoCheckbox release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupViewWithRoute:(IAISORoute *)route
{
    if ([route state] == IAISORouteUnsupported) {
        _stepView = [[NSView alloc] initWithFrame:NSZeroRect];
        return;
    }
    // Grows to the card's height so that the checkbox stays at its bottom
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, IAPageWidth, 44)];
    [_stepView setAutoresizingMask:NSViewHeightSizable];

    _isoCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(0, 26, IAPageWidth, 18)];
    [_isoCheckbox setButtonType:NSSwitchButton];
    [_isoCheckbox setTitle:NSLocalizedString(@"Start from ISO file", @"")];
    [_isoCheckbox setTarget:self];
    [_isoCheckbox setAction:@selector(isoToggled:)];
    [_stepView addSubview:_isoCheckbox];

    // Why the checkbox is disabled, below its title
    NSString *reason = nil;
    if ([route state] == IAISORouteNotLive) {
        reason = NSLocalizedString(@"Only available when running from a live medium.", @"");
    } else if ([route state] == IAISORouteBIOS) {
        reason = NSLocalizedString(@"Only available when the computer was started with UEFI.", @"");
    }
    if (reason) {
        [_isoCheckbox setEnabled:NO];
        NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 4, IAPageWidth - 20, 17)];
        [label setBezeled:NO];
        [label setDrawsBackground:NO];
        [label setEditable:NO];
        [label setSelectable:NO];
        [label setFont:[NSFont systemFontOfSize:11]];
        [label setTextColor:[NSColor darkGrayColor]];
        [label setStringValue:reason];
        [_stepView addSubview:label];
        [label release];
    }
}

- (void)isoToggled:(id)sender
{
    [delegate welcomeStep:self didChooseISO:([_isoCheckbox state] == NSOnState)];
}

- (NSView *)stepView
{
    return _stepView;
}

- (NSString *)stepTitle { return stepTitle; }
- (NSString *)stepDescription { return stepDescription; }
- (BOOL)canContinue { return YES; }

@end

// ============================================================================
// IADiskSelectionStep - enumerates disks using external installer scripts
// ============================================================================

@implementation IADiskSelectionStep

@synthesize stepTitle, stepDescription, delegate;

- (instancetype)init
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Select Destination Disk", @"");
        self.stepDescription = NSLocalizedString(@"Select the disk where you want to install the operating system.", @"");
        _disks = [[NSMutableArray alloc] init];
        _diagnostics = [[NSMutableString alloc] init];
        [self setupView];
        /* Use performSelector:afterDelay: instead of dispatch_after on main queue
         * because GCD main queue is not integrated with the GNUstep NSRunLoop. */
        [self performSelector:@selector(refreshDiskList) withObject:nil afterDelay:0.5];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_stepView release];
    [_tableView release];
    [_disks release];
    [_statusLabel release];
    [_spinner release];
    [_diagnostics release];
    [_fileSystemRow release];
    [_fileSystemPopup release];
    [_fileSystemHint release];
    [super dealloc];
}

- (void)setupView
{
    /* Fills the width of the assistant card; the list names each disk the
     * way Disk Utility does, so the device node is not shown. */
    const CGFloat pageWidth = IAPageWidth;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, pageWidth, 240)];

    _statusLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 208, pageWidth - 24, 18)];
    [_statusLabel setBezeled:NO];
    [_statusLabel setDrawsBackground:NO];
    [_statusLabel setEditable:NO];
    [_statusLabel setSelectable:NO];
    [_statusLabel setStringValue:NSLocalizedString(@"Scanning for disks...", @"")];
    [_stepView addSubview:_statusLabel];

    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 60, pageWidth, 140)];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setBorderType:NSBezelBorder];

    _tableView = [[NSTableView alloc] initWithFrame:[[scrollView contentView] frame]];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"displayName"];
    [[column headerCell] setStringValue:NSLocalizedString(@"Disk", @"")];
    [column setWidth:pageWidth - [NSScroller scrollerWidth] - 4.0];
    [column setResizingMask:NSTableColumnAutoresizingMask];
    [_tableView addTableColumn:column];
    [column release];

    [_tableView setDelegate:(id<NSTableViewDelegate>)self];
    [_tableView setDataSource:(id<NSTableViewDataSource>)self];
    [scrollView setDocumentView:_tableView];
    [_stepView addSubview:scrollView];
    [scrollView release];

    // Spins at the end of the status line while the list is read
    _spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(pageWidth - 16, 209, 16, 16)];
    [_spinner setDisplayedWhenStopped:NO];
    [_spinner setStyle:NSProgressIndicatorSpinningStyle];
    [_spinner startAnimation:nil];
    [_stepView addSubview:_spinner];

    // Below the list, only shown for "Start from ISO file"
    _fileSystemRow = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, pageWidth, 52)];
    [_fileSystemRow setHidden:YES];

    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 30, 90, 18)];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setStringValue:NSLocalizedString(@"File system:", @"")];
    [_fileSystemRow addSubview:label];
    [label release];

    _fileSystemPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(94, 28, 120, 22)];
    [_fileSystemPopup setTarget:self];
    [_fileSystemPopup setAction:@selector(fileSystemChanged:)];
    [_fileSystemRow addSubview:_fileSystemPopup];

    _fileSystemHint = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 4, pageWidth, 17)];
    [_fileSystemHint setBezeled:NO];
    [_fileSystemHint setDrawsBackground:NO];
    [_fileSystemHint setEditable:NO];
    [_fileSystemHint setSelectable:NO];
    [_fileSystemHint setFont:[NSFont systemFontOfSize:11]];
    [_fileSystemHint setTextColor:[NSColor darkGrayColor]];
    [_fileSystemRow addSubview:_fileSystemHint];
    [_stepView addSubview:_fileSystemRow];
}

- (void)setISOFileSystems:(NSArray *)fileSystems
{
    BOOL useISO = (fileSystems != nil);
    if (useISO == _useISO) {
        return;
    }
    _useISO = useISO;
    self.stepDescription = useISO
        ? NSLocalizedString(@"Select the disk that is to start the live system.", @"")
        : NSLocalizedString(@"Select the disk where you want to install the operating system.", @"");
    [_fileSystemPopup removeAllItems];
    for (NSString *fs in fileSystems) {
        [_fileSystemPopup addItemWithTitle:[fs uppercaseString]];
        [[_fileSystemPopup lastItem] setRepresentedObject:fs];
    }
    [self fileSystemChanged:nil];
    [_fileSystemRow setHidden:!useISO];

    // The two routes offer different disks, so no selection survives
    [_disks removeAllObjects];
    [_tableView reloadData];
    [self refreshDiskList];
}

- (void)fileSystemChanged:(id)sender
{
    NSString *fs = [self selectedFileSystem];
    NSString *hint = @"";
    if ([fs isEqualToString:@"ufs"]) {
        hint = NSLocalizedString(@"The file system that is tested most.", @"");
    } else if ([fs isEqualToString:@"zfs"]) {
        hint = NSLocalizedString(@"The boot loader cannot remember which ISO file was chosen.", @"");
    } else if ([fs isEqualToString:@"fat32"]) {
        hint = NSLocalizedString(@"Every system can write to it. Files must be smaller than 4 GB.", @"");
    }
    [_fileSystemHint setStringValue:hint];
}

- (NSString *)selectedFileSystem
{
    return _useISO ? [[_fileSystemPopup selectedItem] representedObject] : nil;
}

- (void)refreshDiskList
{
    NSDebugLLog(@"gwcomp", @"IADiskSelectionStep: refreshDiskList");
    [_diagnostics setString:@""];
    [_statusLabel setStringValue:NSLocalizedString(@"Scanning for disks...", @"")];
    [_spinner startAnimation:nil];

    BOOL useISO = _useISO;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        /* The ISO engine lists its own disks, so that the list and what it
         * agrees to erase cannot differ. */
        BOOL nextBSD = !useISO && IAIsNextBSD();
        NSString *scriptPath = useISO ? IAISOScriptPath()
            : (nextBSD ? IA_NEXTBSD_PROBE_DISKS : IAInstallerScriptPath());
        NSDebugLLog(@"gwcomp", @"IADiskSelectionStep: using script %@", scriptPath);
        NSTask *task = [[NSTask alloc] init];
        [task setLaunchPath:scriptPath];
        [task setArguments:nextBSD ? @[] : @[@"--list-disks", @"--debug"]];

        NSPipe *outPipe = [NSPipe pipe];
        NSPipe *errPipe = [NSPipe pipe];
        [task setStandardOutput:outPipe];
        [task setStandardError:errPipe];

        @try {
            [task launch];
        } @catch (NSException *ex) {
            NSDictionary *info = @{@"error": [NSString stringWithFormat:@"Exception launching script: %@", ex]};
            [self performSelectorOnMainThread:@selector(_diskScanFailed:) withObject:info waitUntilDone:NO];
            [task release];
            return;
        }

        NSData *outData = [[outPipe fileHandleForReading] readDataToEndOfFile];
        NSData *errData = [[errPipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        int term = [task terminationStatus];

        NSString *outStr = outData ? [[[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] autorelease] : @"";
        NSString *errStr = errData ? [[[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] autorelease] : @"";
        if (nextBSD && outStr) {
            outData = IANextBSDDisksJSON(outStr);
        }

        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        [result setObject:(outStr ?: @"") forKey:@"stdout"];
        [result setObject:(errStr ?: @"") forKey:@"stderr"];
        [result setObject:[NSNumber numberWithInt:term] forKey:@"exitCode"];
        if (outData) [result setObject:outData forKey:@"outData"];
        [self performSelectorOnMainThread:@selector(_diskScanCompleted:) withObject:result waitUntilDone:NO];

        [task release];
    });
}

/* Main-thread callback: disk scan failed to launch */
- (void)_diskScanFailed:(NSDictionary *)info
{
    [_spinner stopAnimation:nil];
    [_statusLabel setStringValue:NSLocalizedString(@"Failed to start disk enumeration script", @"")];
    [_diagnostics appendFormat:@"%@\n", [info objectForKey:@"error"]];
}

/* Main-thread callback: disk scan completed (possibly with errors) */
- (void)_diskScanCompleted:(NSDictionary *)info
{
    [_spinner stopAnimation:nil];

    NSString *outStr = [info objectForKey:@"stdout"];
    NSString *errStr = [info objectForKey:@"stderr"];
    NSData *outData = [info objectForKey:@"outData"];
    int term = [[info objectForKey:@"exitCode"] intValue];

    if (outStr && [outStr length] > 0 && outData) {
        NSError *jsonError = nil;
        id obj = nil;
        @try {
            obj = [NSJSONSerialization JSONObjectWithData:outData options:0 error:&jsonError];
        } @catch (NSException *ex) {
            obj = nil;
            [_diagnostics appendFormat:@"JSON parse exception: %@\n", ex];
        }

        if (obj && [obj isKindOfClass:[NSArray class]]) {
            [_disks removeAllObjects];
            for (NSDictionary *d in obj) {
                IADiskInfo *disk = [[IADiskInfo alloc] init];
                disk.devicePath = [d objectForKey:@"devicePath"] ?: @"";
                disk.name = [d objectForKey:@"name"] ?: @"";
                disk.diskDescription = [d objectForKey:@"description"] ?: @"";
                disk.sizeBytes = [[d objectForKey:@"sizeBytes"] unsignedLongLongValue];
                disk.formattedSize = [d objectForKey:@"formattedSize"] ?: @"";
                /* The NextBSD probe reports only a formatted size, so its
                 * text is used when the byte count is missing. */
                NSString *sizeText = disk.sizeBytes > 0
                    ? [GSDiskUtilities humanReadableSize:disk.sizeBytes]
                    : disk.formattedSize;
                disk.displayName = [GSDiskUtilities
                    displayNameForDiskWithSize:sizeText
                                   productName:[GSDiskUtilities productNameForDiskModel:disk.diskDescription
                                                                               nodeName:disk.name
                                                                              removable:NO]];
                [_disks addObject:disk];
                [disk release];
            }
            [_statusLabel setStringValue:([_disks count] == 1
                ? NSLocalizedString(@"1 disk found", @"")
                : [NSString stringWithFormat:NSLocalizedString(@"%lu disks found", @""), (unsigned long)[_disks count]])];
            [_tableView reloadData];
            NSDebugLLog(@"gwcomp", @"IADiskSelectionStep: found %lu disk(s)", (unsigned long)[_disks count]);
        } else {
            [_diagnostics appendString:@"Unexpected JSON output from script\n"];
            if (jsonError) [_diagnostics appendFormat:@"JSON error: %@\n", [jsonError localizedDescription]];
            if (errStr && [errStr length] > 0) [_diagnostics appendFormat:@"Script stderr:\n%@\n", errStr];
            [_statusLabel setStringValue:NSLocalizedString(@"Error enumerating disks", @"")];
        }
    } else {
        [_diagnostics appendString:@"No output from disk enumeration script\n"];
        if (errStr && [errStr length] > 0) [_diagnostics appendFormat:@"Script stderr:\n%@\n", errStr];
        [_statusLabel setStringValue:NSLocalizedString(@"No disks found", @"")];
    }

    if (term != 0) {
        [_diagnostics appendFormat:@"Script exited with status %d\n", term];
    }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)[_disks count];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
    if ((NSUInteger)row >= [_disks count]) return @"";
    IADiskInfo *d = [_disks objectAtIndex:row];
    NSString *ident = [tableColumn identifier];
    if ([ident isEqualToString:@"displayName"]) {
        return d.displayName;
    }
    return @"";
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    (void)notification;
    NSInteger sel = [_tableView selectedRow];
    if (sel >= 0 && (NSUInteger)sel < [_disks count]) {
        IADiskInfo *d = [_disks objectAtIndex:sel];
        if (delegate && [delegate respondsToSelector:@selector(diskSelectionStep:didSelectDisk:)]) {
            [delegate diskSelectionStep:self didSelectDisk:d];
        }
    }
    /* Update the assistant navigation buttons so Continue reflects canContinue */
    NSWindow *window = [[self stepView] window];
    if (!window) window = [NSApp keyWindow];
    NSWindowController *wc = [window windowController];
    if ([wc isKindOfClass:[GSAssistantWindow class]]) {
        [(GSAssistantWindow *)wc updateNavigationButtons];
    }
}

- (IADiskInfo *)selectedDisk
{
    NSInteger sel = [_tableView selectedRow];
    if (sel >= 0 && (NSUInteger)sel < [_disks count]) return [_disks objectAtIndex:sel];
    return nil;
}

- (void)showDiagnostics:(id)sender
{
    // Show a modal panel with diagnostics text
    NSWindow *panel = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 360)
                                                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable)
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    [panel setTitle:NSLocalizedString(@"Disk Enumeration Diagnostics", @"")];

    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, 10, 580, 320)];
    [scrollView setHasVerticalScroller:YES];
    NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 560, 320)];
    [tv setEditable:NO];
    [tv setString:_diagnostics ?: NSLocalizedString(@"No diagnostics available", @"")];
    [scrollView setDocumentView:tv];
    [[panel contentView] addSubview:scrollView];

    NSWindow *win = [[self stepView] window];
    if (!win) win = [NSApp keyWindow];
    [NSApp runModalForWindow:panel];

    [tv release];
    [scrollView release];
    [panel release];
}

- (NSView *)stepView { return _stepView; }
- (NSString *)stepTitle { return stepTitle; }
- (NSString *)stepDescription { return stepDescription; }
- (BOOL)canContinue { return ([self selectedDisk] != nil); }

@end

// ============================================================================
// IAConfirmStep - simple confirmation before destructive action
// ============================================================================

@implementation IAConfirmStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Confirmation", @"");
        self.stepDescription = NSLocalizedString(@"Finalize and start installation", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    [_isoNoteLabel release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (void)setupView
{
    /* The warning, the disk it is about, then the checkbox that accepts it,
     * a control group further down. */
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, IAPageWidth, 138)];

    _isoNoteLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 98, IAPageWidth, 40)];
    [_isoNoteLabel setBezeled:NO];
    [_isoNoteLabel setDrawsBackground:NO];
    [_isoNoteLabel setEditable:NO];
    [_isoNoteLabel setSelectable:NO];
    [[_isoNoteLabel cell] setWraps:YES];
    [_isoNoteLabel setHidden:YES];
    [_stepView addSubview:_isoNoteLabel];

    _warningLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 60, IAPageWidth, 32)];
    [_warningLabel setBezeled:NO];
    [_warningLabel setDrawsBackground:NO];
    [_warningLabel setEditable:NO];
    [_warningLabel setSelectable:NO];
    [_warningLabel setStringValue:NSLocalizedString(@"Warning: This will erase all data on the selected disk.", @"")];
    [[_warningLabel cell] setWraps:YES];
    [_stepView addSubview:_warningLabel];

    _confirmCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, IAPageWidth, 18)];
    [_confirmCheckbox setButtonType:NSSwitchButton];
    [_confirmCheckbox setTitle:NSLocalizedString(@"I understand that all data will be erased", @"")];
    [_confirmCheckbox setState:NSOffState];
    [_confirmCheckbox setTarget:self];
    [_confirmCheckbox setAction:@selector(checkboxToggled:)];
    [_stepView addSubview:_confirmCheckbox];

    _diskInfoLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 34, IAPageWidth, 18)];
    [_diskInfoLabel setFont:[NSFont boldSystemFontOfSize:0]];
    [_diskInfoLabel setBezeled:NO];
    [_diskInfoLabel setDrawsBackground:NO];
    [_diskInfoLabel setEditable:NO];
    [_diskInfoLabel setSelectable:NO];
    [_stepView addSubview:_diskInfoLabel];
}

- (void)checkboxToggled:(id)sender
{
    NSWindow *window = [[self stepView] window];
    if (!window) window = [NSApp keyWindow];
    NSWindowController *wc = [window windowController];
    if ([wc isKindOfClass:[GSAssistantWindow class]]) {
        GSAssistantWindow *assistantWindow = (GSAssistantWindow *)wc;
        [assistantWindow updateNavigationButtons];
    }
}

- (void)updateWithDisk:(IADiskInfo *)disk ISOFileSystem:(NSString *)fileSystemOrNil
{
    [_isoNoteLabel setHidden:(fileSystemOrNil == nil)];
    /* The live system keeps /Local on the disk, but FAT does not store who
     * owns a file. */
    [_isoNoteLabel setStringValue:[fileSystemOrNil isEqualToString:@"fat32"]
        ? NSLocalizedString(@"The disk will start the live system. Changes made there are not kept.", @"")
        : NSLocalizedString(@"The disk will start the live system. Users and their files are kept.", @"")];
    if (disk) {
        [_diskInfoLabel setStringValue:disk.displayName];
    } else {
        [_diskInfoLabel setStringValue:@""];
    }
}

- (NSView *)stepView { return _stepView; }
- (NSString *)stepTitle { return stepTitle; }
- (NSString *)stepDescription { return stepDescription; }
- (BOOL)canContinue { return ([_confirmCheckbox state] == NSOnState); }

@end

// ============================================================================
// IALogWindowController - Separate log window
// ============================================================================

@implementation IALogWindowController

- (instancetype)init
{
    NSRect screenFrame = [[NSScreen mainScreen] frame];
    CGFloat logHeight = screenFrame.size.height / 4.0;
    NSRect logFrame = NSMakeRect(screenFrame.origin.x,
                                  screenFrame.origin.y,
                                  screenFrame.size.width,
                                  logHeight);
    NSWindow *logWindow = [[NSWindow alloc]
        initWithContentRect:logFrame
                  styleMask:(NSTitledWindowMask | NSClosableWindowMask |
                             NSResizableWindowMask | NSMiniaturizableWindowMask)
                    backing:NSBackingStoreBuffered
                      defer:YES];
    [logWindow setTitle:NSLocalizedString(@"Installer Log", @"")];
    [logWindow setMinSize:NSMakeSize(400, 100)];

    if (self = [super initWithWindow:logWindow]) {
        NSView *contentView = [logWindow contentView];
        NSRect frame = [contentView bounds];

        _scrollView = [[NSScrollView alloc] initWithFrame:frame];
        [_scrollView setHasVerticalScroller:YES];
        [_scrollView setHasHorizontalScroller:NO];
        [_scrollView setBorderType:NSNoBorder];
        [_scrollView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

        NSSize contentSize = [_scrollView contentSize];
        _logView = [[NSTextView alloc] initWithFrame:
            NSMakeRect(0, 0, contentSize.width, contentSize.height)];
        [_logView setMinSize:NSMakeSize(0.0, contentSize.height)];
        [_logView setMaxSize:NSMakeSize(FLT_MAX, FLT_MAX)];
        [_logView setVerticallyResizable:YES];
        [_logView setHorizontallyResizable:NO];
        [_logView setEditable:NO];
        [_logView setSelectable:YES];
        [_logView setFont:[NSFont userFixedPitchFontOfSize:10]];
        [_logView setTextColor:[NSColor darkGrayColor]];
        [_logView setBackgroundColor:[NSColor whiteColor]];
        [[_logView textContainer] setContainerSize:NSMakeSize(contentSize.width, FLT_MAX)];
        [[_logView textContainer] setWidthTracksTextView:YES];

        [_scrollView setDocumentView:_logView];
        [contentView addSubview:_scrollView];
    }
    [logWindow release];
    return self;
}

- (void)dealloc
{
    [_scrollView release];
    [_logView release];
    [super dealloc];
}

- (void)appendLog:(NSString *)text
{
    if (!text || !_logView) return;
    NSDictionary *attrs = @{
        NSFontAttributeName: [NSFont userFixedPitchFontOfSize:10],
        NSForegroundColorAttributeName: [NSColor darkGrayColor]
    };
    NSAttributedString *astr = [[NSAttributedString alloc] initWithString:text
                                                               attributes:attrs];
    [[_logView textStorage] appendAttributedString:astr];
    [astr release];
    [_logView scrollRangeToVisible:NSMakeRange([[_logView string] length], 0)];
}

- (void)clearLog
{
    if (!_logView) return;
    [[_logView textStorage] replaceCharactersInRange:
        NSMakeRange(0, [[_logView string] length]) withString:@""];
}

@end

// ============================================================================
// IAInstallProgressStep - run installer script and parse PROGRESS lines
// ============================================================================

@implementation IAInstallProgressStep

@synthesize stepTitle, stepDescription, delegate;

- (instancetype)init
{
    if (self = [super init]) {
        self.stepTitle = NSLocalizedString(@"Installing", @"");
        self.stepDescription = NSLocalizedString(@"Installing the system to the selected disk", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_etaTimer invalidate];
    [_etaTimer release];
    [_startTime release];
    [_stepView release];
    [_progressBar release];
    [_detailLabel release];
    [_etaLabel release];
    [_lineBuffer release];
    [_outputPipe release];
    [_installerTask release];
    [self setLogWindowController:nil];
    [super dealloc];
}

- (void)setupView
{
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 250)];

    /* Status detail label - above progress bar, shows current operation */
    _detailLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(40, 141, 320, 18)];
    [_detailLabel setBezeled:NO]; [_detailLabel setDrawsBackground:NO];
    [_detailLabel setEditable:NO]; [_detailLabel setSelectable:NO];
    [_detailLabel setFont:[NSFont systemFontOfSize:11]];
    [_detailLabel setTextColor:[NSColor darkGrayColor]];
    [_detailLabel setAlignment:NSCenterTextAlignment];
    [_detailLabel setStringValue:NSLocalizedString(@"Preparing installation...", @"")];
    [_stepView addSubview:_detailLabel];

    /* Progress bar - vertically centered */
    _progressBar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(40, 117, 320, 16)];
    [_progressBar setIndeterminate:NO];
    [_progressBar setMinValue:0.0];
    [_progressBar setMaxValue:100.0];
    [_stepView addSubview:_progressBar];

    /* ETA label below progress bar */
    _etaLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(40, 91, 320, 18)];
    [_etaLabel setBezeled:NO]; [_etaLabel setDrawsBackground:NO];
    [_etaLabel setEditable:NO]; [_etaLabel setSelectable:NO];
    [_etaLabel setFont:[NSFont systemFontOfSize:11]];
    [_etaLabel setTextColor:[NSColor grayColor]];
    [_etaLabel setAlignment:NSCenterTextAlignment];
    [_stepView addSubview:_etaLabel];

    _lineBuffer = [[NSMutableString alloc] init];
}

- (void)startInstallationToDisk:(IADiskInfo *)disk fileSystem:(NSString *)fileSystemOrNil
{
    if (!disk) {
        NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: ERROR - no disk provided");
        return;
    }
    if (_isRunning) {
        NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: already running, ignoring duplicate start");
        return;
    }

    _isRunning = YES;
    _isFinished = NO;
    _wasSuccessful = NO;
    [_startTime release];
    _startTime = [[NSDate date] retain];
    [_lineBuffer setString:@""];
    _currentPercent = 0.0;
    [_detailLabel setStringValue:NSLocalizedString(@"Preparing installation...", @"")];
    [_progressBar setDoubleValue:0.0];
    [_etaLabel setStringValue:@""];
    if ([self logWindowController]) {
        [[self logWindowController] clearLog];
    }

    /* Start ETA update timer */
    [_etaTimer invalidate];
    [_etaTimer release];
    _etaTimer = [[NSTimer scheduledTimerWithTimeInterval:1.0
                                                 target:self
                                               selector:@selector(_updateETA:)
                                               userInfo:nil
                                                repeats:YES] retain];

    BOOL nextBSD = !fileSystemOrNil && IAIsNextBSD();
    NSString *scriptPath = fileSystemOrNil ? IAISOScriptPath()
        : (nextBSD ? IA_NEXTBSD_INSTALL_ENGINE : IAInstallerScriptPath());
    NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: launching installer %@", scriptPath);

    NSMutableArray *taskArgs = [NSMutableArray array];
    /* If not running as root, use sudo -A -E.  -A invokes SUDO_ASKPASS
       (a GUI dialog) if a password is needed, instead of blocking on
       stdin which would hang when NSTask provides a pipe.  -E preserves
       the environment so DISPLAY and SUDO_ASKPASS reach sudo. */
    NSString *launchBinary = nil;
    if (getuid() != 0) {
        launchBinary = @"/usr/bin/env";
        [taskArgs addObject:@"sudo"];
        [taskArgs addObject:@"-A"];
        [taskArgs addObject:@"-E"];
        [taskArgs addObject:scriptPath];
        NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: not root (uid=%u), wrapping in sudo", getuid());
    } else {
        launchBinary = scriptPath;
        NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: running as root");
    }

    if (fileSystemOrNil) {
        [taskArgs addObjectsFromArray:@[@"--disk", disk.devicePath, @"--fs", fileSystemOrNil]];
    } else if (nextBSD) {
        /* do-install.sh -d takes the bare disk name (ada0), not /dev/ada0 */
        NSString *diskName = disk.devicePath;
        if ([diskName hasPrefix:@"/dev/"]) {
            diskName = [diskName substringFromIndex:[@"/dev/" length]];
        }
        [taskArgs addObjectsFromArray:@[@"-d", diskName]];
    } else {
        [taskArgs addObjectsFromArray:@[@"--noninteractive", @"--disk", disk.devicePath, @"--debug"]];
    }

    [self _appendLog:[NSString stringWithFormat:@"--- Installation started ---\n"]];
    [self _appendLog:[NSString stringWithFormat:@"Script: %@\n", scriptPath]];
    [self _appendLog:[NSString stringWithFormat:@"Target: %@\n\n", disk.devicePath]];

    _installerTask = [[NSTask alloc] init];
    [_installerTask setLaunchPath:launchBinary];
    [_installerTask setArguments:taskArgs];

    [_outputPipe release];
    _outputPipe = [[NSPipe pipe] retain];
    [_installerTask setStandardOutput:_outputPipe];
    [_installerTask setStandardError:_outputPipe]; /* merge stderr into stdout for logging */

    NSFileHandle *readHandle = [_outputPipe fileHandleForReading];

    /* Register for async read notifications (arrives on current run loop) */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_gotOutputData:)
                                                 name:NSFileHandleReadCompletionNotification
                                               object:readHandle];

    /* Register for task termination */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_taskDidTerminate:)
                                                 name:NSTaskDidTerminateNotification
                                               object:_installerTask];

    @try {
        [_installerTask launch];
        NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: task launched (PID %d)",
              [_installerTask processIdentifier]);
    } @catch (NSException *ex) {
        NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: launch failed: %@", ex);
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSFileHandleReadCompletionNotification
                                                      object:readHandle];
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSTaskDidTerminateNotification
                                                      object:_installerTask];
        [_installerTask release]; _installerTask = nil;
        [_outputPipe release]; _outputPipe = nil;
        [self _installLaunchFailed:@{@"error": [ex description]}];
        return;
    }

    /* Begin async reading */
    [readHandle readInBackgroundAndNotify];
}

/* ---- Async output handler ---- */
- (void)_gotOutputData:(NSNotification *)notification
{
    NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if (!data || [data length] == 0) {
        /* EOF - flush remaining buffer */
        if ([_lineBuffer length] > 0) {
            [self _processLine:[NSString stringWithString:_lineBuffer]];
            [_lineBuffer setString:@""];
        }
        return;
    }

    NSString *str = [[[NSString alloc] initWithData:data
                                           encoding:NSUTF8StringEncoding] autorelease];
    if (!str) {
        str = [[[NSString alloc] initWithData:data
                                     encoding:NSASCIIStringEncoding] autorelease];
    }
    if (str) {
        [_lineBuffer appendString:str];

        /* Extract and process complete lines */
        NSRange range;
        while ((range = [_lineBuffer rangeOfString:@"\n"]).location != NSNotFound) {
            NSString *line = [_lineBuffer substringToIndex:range.location];
            [_lineBuffer deleteCharactersInRange:
                NSMakeRange(0, range.location + 1)];
            [self _processLine:line];
        }
    }

    /* Continue reading next chunk */
    [[notification object] readInBackgroundAndNotify];
}

/* ---- Process a single output line ---- */
- (void)_processLine:(NSString *)line
{
    if ([line length] == 0) return;

    /* Append to log view */
    [self _appendLog:[line stringByAppendingString:@"\n"]];

    /* Parse PROGRESS: lines - format: PROGRESS:phase:percent:message */
    if ([line hasPrefix:@"PROGRESS:"]) {
        NSArray *parts = [line componentsSeparatedByString:@":"];
        if ([parts count] >= 4) {
            NSString *percentStr = parts[2];
            NSString *message = [[parts subarrayWithRange:
                NSMakeRange(3, [parts count] - 3)]
                componentsJoinedByString:@":"];
            double pct = [percentStr doubleValue];

            /* Strip trailing percentage from display message
               e.g., "Copying files... 45%" -> "Copying files..." */
            NSString *displayMsg = message ?: @"";
            NSRange pctSuffix = [displayMsg rangeOfString:@"%"
                                                 options:NSBackwardsSearch];
            if (pctSuffix.location != NSNotFound &&
                pctSuffix.location == [displayMsg length] - 1) {
                NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
                NSUInteger idx = pctSuffix.location;
                while (idx > 0 &&
                       [digits characterIsMember:[displayMsg characterAtIndex:idx - 1]]) {
                    idx--;
                }
                if (idx < pctSuffix.location) {
                    displayMsg = [[displayMsg substringToIndex:idx]
                        stringByTrimmingCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]];
                }
            }

            [_detailLabel setStringValue:displayMsg];
            [_progressBar setDoubleValue:pct];
            _currentPercent = pct;
            [self _updateETA:nil];
        }
    }
    /* NextBSD engine lines - format: PROGRESS<TAB>percent, STATUS<TAB>message */
    else if ([line hasPrefix:@"PROGRESS\t"]) {
        double pct = [[line substringFromIndex:[@"PROGRESS\t" length]] doubleValue];
        [_progressBar setDoubleValue:pct];
        _currentPercent = pct;
        [self _updateETA:nil];
    } else if ([line hasPrefix:@"STATUS\t"]) {
        [_detailLabel setStringValue:[line substringFromIndex:[@"STATUS\t" length]]];
    }
}

/* ---- Append text to log window ---- */
- (void)_appendLog:(NSString *)text
{
    if (!text) return;
    IALogWindowController *logWC = [self logWindowController];
    if (logWC) {
        [logWC appendLog:text];
    }
}

/* ---- Task terminated ---- */
- (void)_taskDidTerminate:(NSNotification *)notification
{
    NSTask *task = [notification object];
    int status = [task terminationStatus];
    NSDebugLLog(@"gwcomp", @"IAInstallProgressStep: task terminated with status %d", status);

    [_etaTimer invalidate];
    [_etaTimer release];
    _etaTimer = nil;

    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleReadCompletionNotification
                                                  object:[_outputPipe fileHandleForReading]];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:_installerTask];

    _isRunning = NO;
    _isFinished = YES;
    _wasSuccessful = (status == 0);

    if (_wasSuccessful) {
        [self _appendLog:@"\n--- Installation completed successfully ---\n"];
    } else {
        [self _appendLog:[NSString stringWithFormat:
            @"\n--- Installation FAILED (exit code %d) ---\n", status]];
        [_detailLabel setStringValue:
            NSLocalizedString(@"Installation failed. See log for details.", @"")];
    }

    /* Clear ETA on completion */
    [_etaLabel setStringValue:@""];

    /* Notify delegate */
    if (delegate && [delegate respondsToSelector:@selector(installProgressDidFinish:)]) {
        [delegate installProgressDidFinish:_wasSuccessful];
    }
}

/* Main-thread callback: installer script failed to launch */
- (void)_installLaunchFailed:(NSDictionary *)info
{
    (void)info;
    _isRunning = NO;
    _isFinished = YES;
    _wasSuccessful = NO;
    [_etaTimer invalidate];
    [_etaTimer release];
    _etaTimer = nil;
    [_detailLabel setStringValue:NSLocalizedString(@"Failed to launch installer script", @"")];
    [_etaLabel setStringValue:@""];
    [self _appendLog:[NSString stringWithFormat:@"LAUNCH ERROR: %@\n",
                      [info objectForKey:@"error"]]];
    if (delegate && [delegate respondsToSelector:@selector(installProgressDidFinish:)]) {
        [delegate installProgressDidFinish:NO];
    }
}

/* ---- ETA update timer ---- */
- (void)_updateETA:(NSTimer *)timer
{
    (void)timer;
    if (!_startTime) return;
    NSTimeInterval elapsed = [[NSDate date] timeIntervalSinceDate:_startTime];

    if (_currentPercent >= 100.0) {
        [_etaLabel setStringValue:@""];
        return;
    }

    if (_currentPercent < 2.0 || elapsed < 10.0) {
        [_etaLabel setStringValue:
            NSLocalizedString(@"Estimating time remaining...", @"")];
        return;
    }

    double rate = _currentPercent / elapsed;
    if (rate < 0.001) {
        [_etaLabel setStringValue:
            NSLocalizedString(@"Estimating time remaining...", @"")];
        return;
    }
    double remaining = (100.0 - _currentPercent) / rate;
    int secs = (int)remaining;

    if (secs > 7200) {
        int hours = secs / 3600;
        int mins = (secs % 3600) / 60;
        [_etaLabel setStringValue:[NSString stringWithFormat:
            NSLocalizedString(@"About %d hours and %d minutes remaining", @""),
            hours, mins]];
    } else if (secs > 120) {
        int mins = (secs + 30) / 60;
        [_etaLabel setStringValue:[NSString stringWithFormat:
            NSLocalizedString(@"About %d minutes remaining", @""), mins]];
    } else if (secs > 60) {
        [_etaLabel setStringValue:
            NSLocalizedString(@"About a minute remaining", @"")];
    } else {
        [_etaLabel setStringValue:
            NSLocalizedString(@"Less than a minute remaining", @"")];
    }
}

- (NSView *)stepView { return _stepView; }
- (NSString *)stepTitle { return stepTitle; }
- (NSString *)stepDescription { return stepDescription; }
- (BOOL)isFinished { return _isFinished; }
- (BOOL)wasSuccessful { return _wasSuccessful; }
- (BOOL)canContinue { return _isFinished; }
- (BOOL)canGoBack { return NO; }

@end
