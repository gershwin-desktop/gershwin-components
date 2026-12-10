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

/* The assistant card is 378 points wide; labels end 8 points before the
 * controls, as on the other assistants' pages. */
static const CGFloat NSNPageWidth = 378.0;
static const CGFloat NSNLabelWidth = 120.0;
static const CGFloat NSNControlX = 120.0 + METRICS_SPACE_8;
static const CGFloat NSNRowGap = 12.0;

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
    [_interfacePopup addItemWithTitle:NSLocalizedString(@"em0 (Ethernet)", @"")];
    [_interfacePopup addItemWithTitle:NSLocalizedString(@"wlan0 (Wireless)", @"")];
    [_interfacePopup addItemWithTitle:NSLocalizedString(@"re0 (Ethernet)", @"")];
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

- (BOOL)canContinue
{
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
    return [_interfacePopup titleOfSelectedItem];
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
        self.stepTitle = @"Authentication";
        self.stepDescription = @"Set up network authentication";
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

- (void)setupView
{
    NSDebugLLog(@"gwcomp", @"[NSAuthConfigStep] setupView");
    _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 354, 204)];

    NSTextField *infoLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 176, 322, 16)];
    [infoLabel setStringValue:NSLocalizedString(@"Enter authentication credentials (optional):", @"")];
    [infoLabel setBezeled:NO];
    [infoLabel setDrawsBackground:NO];
    [infoLabel setEditable:NO];
    [infoLabel setSelectable:NO];
    [_stepView addSubview:infoLabel];
    [infoLabel release];

    // Username field
    NSTextField *usernameLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 148, 100, 16)];
    [usernameLabel setStringValue:NSLocalizedString(@"Username:", @"")];
    [usernameLabel setBezeled:NO];
    [usernameLabel setDrawsBackground:NO];
    [usernameLabel setEditable:NO];
    [usernameLabel setSelectable:NO];
    [_stepView addSubview:usernameLabel];
    [usernameLabel release];

    _usernameField = [[NSTextField alloc] initWithFrame:NSMakeRect(130, 144, 208, 22)];
    [_stepView addSubview:_usernameField];

    // Password field
    NSTextField *passwordLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 120, 100, 16)];
    [passwordLabel setStringValue:NSLocalizedString(@"Password:", @"")];
    [passwordLabel setBezeled:NO];
    [passwordLabel setDrawsBackground:NO];
    [passwordLabel setEditable:NO];
    [passwordLabel setSelectable:NO];
    [_stepView addSubview:passwordLabel];
    [passwordLabel release];

    _passwordField = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(130, 116, 208, 22)];
    [_stepView addSubview:_passwordField];

    // Domain field
    NSTextField *domainLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 92, 100, 16)];
    [domainLabel setStringValue:NSLocalizedString(@"Domain:", @"")];
    [domainLabel setBezeled:NO];
    [domainLabel setDrawsBackground:NO];
    [domainLabel setEditable:NO];
    [domainLabel setSelectable:NO];
    [_stepView addSubview:domainLabel];
    [domainLabel release];

    _domainField = [[NSTextField alloc] initWithFrame:NSMakeRect(130, 88, 208, 22)];
    [_stepView addSubview:_domainField];

    // WPA checkbox
    _enableWPACheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(16, 60, 300, 18)];
    [_enableWPACheckbox setButtonType:NSSwitchButton];
    [_enableWPACheckbox setTitle:@"Enable WPA/WPA2 Security"];
    [_enableWPACheckbox setState:NSOffState];
    [_enableWPACheckbox setTarget:self];
    [_enableWPACheckbox setAction:@selector(wpaCheckboxChanged:)];
    [_stepView addSubview:_enableWPACheckbox];

    // WPA Password field
    NSTextField *wpaPasswordLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 32, 100, 16)];
    [wpaPasswordLabel setStringValue:NSLocalizedString(@"WPA Password:", @"")];
    [wpaPasswordLabel setBezeled:NO];
    [wpaPasswordLabel setDrawsBackground:NO];
    [wpaPasswordLabel setEditable:NO];
    [wpaPasswordLabel setSelectable:NO];
    [_stepView addSubview:wpaPasswordLabel];
    [wpaPasswordLabel release];

    _wpaPasswordField = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(130, 28, 208, 22)];
    [_wpaPasswordField setEnabled:NO]; // Initially disabled
    [_stepView addSubview:_wpaPasswordField];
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
