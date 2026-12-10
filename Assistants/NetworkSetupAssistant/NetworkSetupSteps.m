/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// NetworkSetupSteps.m
// Network Setup Assistant - Custom Step Classes
//

#import "NetworkSetupSteps.h"
#import <AppearanceMetrics.h>
#include <ifaddrs.h>
#include <net/if.h>

/* The assistant card is 378 points wide; labels end 8 points before the
 * controls, as on the other assistants' pages. */
static const CGFloat NSNPageWidth = 378.0;
static const CGFloat NSNLabelWidth = 120.0;
static const CGFloat NSNControlX = 120.0 + METRICS_SPACE_8;
static const CGFloat NSNRowGap = 12.0;

/* The computer's network interfaces, in the order the system lists them,
 * without loopback, which is never set up by hand. */
static NSArray *NSNNetworkInterfaceNames(void)
{
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list) != 0) {
        return @[];
    }
    NSMutableArray *names = [NSMutableArray array];
    for (struct ifaddrs *entry = list; entry != NULL; entry = entry->ifa_next) {
        if (entry->ifa_name == NULL || (entry->ifa_flags & IFF_LOOPBACK)) {
            continue;
        }
        NSString *name = [NSString stringWithUTF8String:entry->ifa_name];
        if (![names containsObject:name]) {
            [names addObject:name];
        }
    }
    freeifaddrs(list);
    return names;
}

@implementation NSNetworkConfigStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"[NSNetworkConfigStep] init");
        self.stepTitle = NSLocalizedString(@"Network Configuration", @"");
        self.stepDescription = NSLocalizedString(@"Choose the network interface and how it gets its address.", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"[NSNetworkConfigStep] dealloc");
    [_dnsField release];
    [_gatewayField release];
    [_subnetMaskField release];
    [_ipAddressField release];
    [_manualRadio release];
    [_dhcpRadio release];
    [_interfacePopup release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

static NSTextField *NSNAddLabel(NSView *parent, NSString *title, CGFloat y)
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(0, y - 3, NSNLabelWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [label setStringValue:title];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:NSRightTextAlignment];
    [parent addSubview:label];
    return [label autorelease];
}

- (NSTextField *)addressFieldAtY:(CGFloat)y label:(NSString *)title
{
    NSNAddLabel(_stepView, title, y);
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(NSNControlX, y, NSNPageWidth - NSNControlX, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [field setEnabled:NO];
    [field setDelegate:self];
    [_stepView addSubview:field];
    return field;
}

- (void)setupView
{
    NSDebugLLog(@"gwcomp", @"[NSNetworkConfigStep] setupView");
    /* Three groups from the top: the interface, how it gets its address,
     * and the manual address fields, which only take input when manual
     * configuration is chosen. */
    const CGFloat rowHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    const CGFloat radioHeight = 18.0;
    const CGFloat height = rowHeight + METRICS_SPACE_16
        + 2 * radioHeight + METRICS_SPACE_8 + METRICS_SPACE_16
        + 4 * rowHeight + 3 * NSNRowGap;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, NSNPageWidth, height)];

    CGFloat y = height - rowHeight;
    NSNAddLabel(_stepView, NSLocalizedString(@"Network Interface:", @""), y);
    _interfacePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(NSNControlX, y, NSNPageWidth - NSNControlX, rowHeight)];
    NSArray *interfaces = NSNNetworkInterfaceNames();
    if ([interfaces count] > 0) {
        [_interfacePopup addItemsWithTitles:interfaces];
    } else {
        [_interfacePopup addItemWithTitle:NSLocalizedString(@"No network interface found", @"")];
        [_interfacePopup setEnabled:NO];
    }
    [_stepView addSubview:_interfacePopup];

    y -= METRICS_SPACE_16 + radioHeight;
    NSNAddLabel(_stepView, NSLocalizedString(@"Configure:", @""), y);
    _dhcpRadio = [[NSButton alloc] initWithFrame:NSMakeRect(NSNControlX, y, NSNPageWidth - NSNControlX, radioHeight)];
    [_dhcpRadio setButtonType:NSRadioButton];
    [_dhcpRadio setTitle:NSLocalizedString(@"Using DHCP", @"")];
    [_dhcpRadio setState:NSOnState];
    [_dhcpRadio setTarget:self];
    [_dhcpRadio setAction:@selector(configMethodChanged:)];
    [_stepView addSubview:_dhcpRadio];

    y -= METRICS_SPACE_8 + radioHeight;
    _manualRadio = [[NSButton alloc] initWithFrame:NSMakeRect(NSNControlX, y, NSNPageWidth - NSNControlX, radioHeight)];
    [_manualRadio setButtonType:NSRadioButton];
    [_manualRadio setTitle:NSLocalizedString(@"Manually", @"")];
    [_manualRadio setState:NSOffState];
    [_manualRadio setTarget:self];
    [_manualRadio setAction:@selector(configMethodChanged:)];
    [_stepView addSubview:_manualRadio];

    y -= METRICS_SPACE_16 + rowHeight;
    _ipAddressField = [self addressFieldAtY:y label:NSLocalizedString(@"IP Address:", @"")];
    y -= NSNRowGap + rowHeight;
    _subnetMaskField = [self addressFieldAtY:y label:NSLocalizedString(@"Subnet Mask:", @"")];
    y -= NSNRowGap + rowHeight;
    _gatewayField = [self addressFieldAtY:y label:NSLocalizedString(@"Router:", @"")];
    y -= NSNRowGap + rowHeight;
    _dnsField = [self addressFieldAtY:y label:NSLocalizedString(@"DNS Server:", @"")];
}

- (void)configMethodChanged:(id)sender
{
    NSDebugLLog(@"gwcomp", @"[NSNetworkConfigStep] configMethodChanged: sender=%@", sender);
    BOOL manualConfig = ([_manualRadio state] == NSOnState);

    if (sender == _dhcpRadio && [_dhcpRadio state] == NSOnState) {
        [_manualRadio setState:NSOffState];
        manualConfig = NO;
    } else if (sender == _manualRadio && [_manualRadio state] == NSOnState) {
        [_dhcpRadio setState:NSOffState];
        manualConfig = YES;
    }

    [_ipAddressField setEnabled:manualConfig];
    [_subnetMaskField setEnabled:manualConfig];
    [_gatewayField setEnabled:manualConfig];
    [_dnsField setEnabled:manualConfig];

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

- (void)controlTextDidChange:(NSNotification *)notification
{
    [self requestNavigationUpdate];
}

- (BOOL)canContinue
{
    if (![_interfacePopup isEnabled]) {
        return NO;
    }
    if ([_dhcpRadio state] == NSOnState) {
        return YES; // DHCP mode is always valid
    }

    // Manual mode requires at least IP address and subnet mask
    NSString *ipAddress = [[_ipAddressField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *subnetMask = [[_subnetMaskField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    BOOL ok = ([ipAddress length] > 0 && [subnetMask length] > 0);
    NSDebugLLog(@"gwcomp", @"[NSNetworkConfigStep] canContinue (manual=%d) -> %@", ([_manualRadio state] == NSOnState), ok ? @"YES" : @"NO");
    return ok;
}

- (NSString *)selectedInterface
{
    return [_interfacePopup isEnabled] ? [_interfacePopup titleOfSelectedItem] : nil;
}

- (BOOL)usesDHCP
{
    return ([_dhcpRadio state] == NSOnState);
}

- (NSString *)ipAddress
{
    return [_ipAddressField stringValue];
}

- (NSString *)subnetMask
{
    return [_subnetMaskField stringValue];
}

- (NSString *)gateway
{
    return [_gatewayField stringValue];
}

- (NSString *)dnsServer
{
    return [_dnsField stringValue];
}

@end

@implementation NSAuthConfigStep

@synthesize stepTitle, stepDescription;

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"[NSAuthConfigStep] init");
        self.stepTitle = NSLocalizedString(@"Authentication", @"");
        self.stepDescription = NSLocalizedString(@"Only needed when the network asks for a name and password.", @"");
        [self setupView];
    }
    return self;
}

- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"[NSAuthConfigStep] dealloc");
    [_wpaPasswordField release];
    [_enableWPACheckbox release];
    [_domainField release];
    [_passwordField release];
    [_usernameField release];
    [_stepView release];
    [stepTitle release];
    [stepDescription release];
    [super dealloc];
}

- (NSTextField *)authFieldOfClass:(Class)fieldClass label:(NSString *)title y:(CGFloat)y
{
    NSNAddLabel(_stepView, title, y);
    NSTextField *field = [[fieldClass alloc] initWithFrame:NSMakeRect(NSNControlX, y, NSNPageWidth - NSNControlX, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [field setDelegate:self];
    [_stepView addSubview:field];
    return field;
}

- (void)setupView
{
    /* Two groups: the account some networks ask for, and the WLAN
     * password, which only takes input when WPA is switched on. */
    const CGFloat rowHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    const CGFloat checkHeight = 18.0;
    const CGFloat height = 3 * rowHeight + 2 * NSNRowGap + METRICS_SPACE_16
        + checkHeight + METRICS_SPACE_8 + rowHeight;
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, NSNPageWidth, height)];

    CGFloat y = height - rowHeight;
    _usernameField = [self authFieldOfClass:[NSTextField class] label:NSLocalizedString(@"User Name:", @"") y:y];
    y -= NSNRowGap + rowHeight;
    _passwordField = (NSSecureTextField *)[self authFieldOfClass:[NSSecureTextField class] label:NSLocalizedString(@"Password:", @"") y:y];
    y -= NSNRowGap + rowHeight;
    _domainField = [self authFieldOfClass:[NSTextField class] label:NSLocalizedString(@"Domain:", @"") y:y];

    y -= METRICS_SPACE_16 + checkHeight;
    _enableWPACheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(NSNControlX, y, NSNPageWidth - NSNControlX, checkHeight)];
    [_enableWPACheckbox setButtonType:NSSwitchButton];
    [_enableWPACheckbox setTitle:NSLocalizedString(@"Use WPA or WPA2", @"")];
    [_enableWPACheckbox setState:NSOffState];
    [_enableWPACheckbox setTarget:self];
    [_enableWPACheckbox setAction:@selector(wpaCheckboxChanged:)];
    [_stepView addSubview:_enableWPACheckbox];

    y -= METRICS_SPACE_8 + rowHeight;
    _wpaPasswordField = (NSSecureTextField *)[self authFieldOfClass:[NSSecureTextField class] label:NSLocalizedString(@"WLAN Password:", @"") y:y];
    [_wpaPasswordField setEnabled:NO];
}

- (void)wpaCheckboxChanged:(id)sender
{
    BOOL enableWPA = ([_enableWPACheckbox state] == NSOnState);
    NSDebugLLog(@"gwcomp", @"[NSAuthConfigStep] wpaCheckboxChanged -> %@", enableWPA ? @"ENABLED" : @"DISABLED");
    [_wpaPasswordField setEnabled:enableWPA];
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

- (void)controlTextDidChange:(NSNotification *)notification
{
    [self requestNavigationUpdate];
}

- (BOOL)canContinue
{
    // Authentication is optional, but if WPA is enabled, password is required
    if ([_enableWPACheckbox state] == NSOnState) {
        NSString *wpaPassword = [[_wpaPasswordField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        BOOL ok = ([wpaPassword length] > 0);
        NSDebugLLog(@"gwcomp", @"[NSAuthConfigStep] canContinue (WPA) -> %@", ok ? @"YES" : @"NO");
        return ok;
    }

    // Always can continue if WPA is not enabled
    return YES;
}

- (NSString *)username
{
    return [_usernameField stringValue];
}

- (NSString *)password
{
    return [_passwordField stringValue];
}

- (NSString *)domain
{
    return [_domainField stringValue];
}

- (BOOL)enableWPA
{
    return ([_enableWPACheckbox state] == NSOnState);
}

- (NSString *)wpaPassword
{
    return [_wpaPasswordField stringValue];
}

@end
