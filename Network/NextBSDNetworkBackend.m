/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NextBSDNetworkBackend.h"
#import "NextBSDNetworkText.h"

#include <sys/types.h>
#include <sys/socket.h>
#include <sys/utsname.h>
#include <net/if.h>
#include <ifaddrs.h>
#include <string.h>
#if defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__) || defined(__NetBSD__)
#include <sys/sysctl.h>
#include <net/if_dl.h>
#endif

static NSString * const NextBSDWLANToolPath = @"/usr/sbin/wlan";
static NSString * const NextBSDScutilPath = @"/usr/sbin/scutil";
static NSString * const NextBSDVersionToolPath = @"/bin/nextbsd-version";
static NSString * const NextBSDPreferencesPath =
    @"/Local/Library/Preferences/SystemConfiguration/preferences.plist";
static NSString * const NextBSDNetworkChangeTool = @"gershwin-network-change";
static NSString * const NextBSDNetworkBackendErrorDomain = @"NextBSDNetworkBackendError";

/* Runs a tool to its end and returns its exit status, or -1 when it
   could not be started. */
static int RunTool(NSString *path, NSArray *arguments, NSString *input,
                   NSString **output, NSString **errors)
{
    NSTask *task = [[NSTask alloc] init];
    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    NSPipe *inPipe = [NSPipe pipe];
    NSMutableDictionary *env = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    int status = -1;

    /* The parsers read the tools' English. */
    [env setObject:@"C" forKey:@"LC_ALL"];
    [task setLaunchPath:path];
    [task setArguments:arguments];
    [task setEnvironment:env];
    [task setStandardOutput:outPipe];
    [task setStandardError:errPipe];
    [task setStandardInput:inPipe];
    @try {
        [task launch];
        NSFileHandle *in = [inPipe fileHandleForWriting];
        if (input) {
            [in writeData:[input dataUsingEncoding:NSUTF8StringEncoding]];
        }
        [in closeFile];
        /* Both outputs are a few kilobytes at most, well below a pipe's
           buffer, so reading one after the other cannot block the tool. */
        NSData *outData = [[outPipe fileHandleForReading] readDataToEndOfFile];
        NSData *errData = [[errPipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        status = [task terminationStatus];
        if (output) {
            *output = [[[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] autorelease];
        }
        if (errors) {
            *errors = [[[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] autorelease];
        }
    } @catch (NSException *e) {
        NSLog(@"[Network] NextBSD: cannot run %@: %@", path, [e reason]);
        status = -1;
    }
    [task release];
    return status;
}

/* Flags and link-level address of each interface, from the kernel
   directly: this runs on every refresh. */
static NSDictionary *InterfaceFlags(void)
{
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list) != 0) {
        return result;
    }
    for (struct ifaddrs *ifa = list; ifa; ifa = ifa->ifa_next) {
        NSString *name = [NSString stringWithUTF8String:ifa->ifa_name];
        NSMutableDictionary *entry = [result objectForKey:name];
        if (!entry) {
            entry = [NSMutableDictionary dictionary];
            [result setObject:entry forKey:name];
        }
        [entry setObject:[NSNumber numberWithUnsignedInt:ifa->ifa_flags] forKey:@"flags"];
#ifdef AF_LINK
        if (ifa->ifa_addr && ifa->ifa_addr->sa_family == AF_LINK) {
            struct sockaddr_dl *sdl = (struct sockaddr_dl *)ifa->ifa_addr;
            if (sdl->sdl_alen == 6) {
                const unsigned char *mac = (const unsigned char *)LLADDR(sdl);
                [entry setObject:[NSString stringWithFormat:@"%02x:%02x:%02x:%02x:%02x:%02x",
                                  mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]]
                          forKey:@"mac"];
            }
        }
#endif
    }
    freeifaddrs(list);
    return result;
}

static id FirstOf(id value)
{
    if ([value isKindOfClass:[NSArray class]]) {
        return [value count] > 0 ? [value objectAtIndex:0] : nil;
    }
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static NSArray *StringsOf(id value)
{
    return [value isKindOfClass:[NSArray class]] ? value : nil;
}

static WLANSecurityType SecurityFromName(NSString *name)
{
    if ([name isEqualToString:@"WEP"]) {
        return WLANSecurityWEP;
    }
    if ([name isEqualToString:@"WPA"]) {
        return WLANSecurityWPA;
    }
    if ([name isEqualToString:@"WPA2"]) {
        return WLANSecurityWPA2;
    }
    if ([name isEqualToString:@"WPA3"]) {
        return WLANSecurityWPA3;
    }
    /* wlan scan says 802.1X, the AirPort key Enterprise */
    if ([name isEqualToString:@"802.1X"] || [name isEqualToString:@"Enterprise"]) {
        return WLANSecurityEnterprise;
    }
    return WLANSecurityNone;
}

/* The network in use first, then by signal. */
static NSInteger CompareNetworks(id first, id second, void *context)
{
    WLAN *a = first;
    WLAN *b = second;
    if ([a isConnected] != [b isConnected]) {
        return [a isConnected] ? NSOrderedAscending : NSOrderedDescending;
    }
    if ([a signalStrength] == [b signalStrength]) {
        return NSOrderedSame;
    }
    return [a signalStrength] > [b signalStrength] ? NSOrderedAscending : NSOrderedDescending;
}

@interface NextBSDNetworkBackend (Private)
- (BOOL)refreshState;
- (NSString *)wlanDevice;
- (NSDictionary *)serviceForDevice:(NSString *)device;
- (void)runInBackground:(NSString *)path arguments:(NSArray *)arguments
                  input:(NSString *)input privileged:(BOOL)privileged
                  title:(NSString *)title;
- (BOOL)runWLANConnect:(NSArray *)arguments input:(NSString *)input;
- (void)reportError:(NSString *)message title:(NSString *)title;
- (void)announceChange;
- (void)startWatching;
- (void)stopWatching;
@end

@implementation NextBSDNetworkBackend

+ (BOOL)isSupportedSystem
{
    struct utsname name;
    if (uname(&name) == 0 && strcmp(name.sysname, "NextBSD") == 0) {
        return YES;
    }
#if defined(__FreeBSD__)
    /* uname says Linux under the Linux ABI layer; kern.ostype does not. */
    char ostype[64] = {0};
    size_t len = sizeof(ostype) - 1;
    if (sysctlbyname("kern.ostype", ostype, &len, NULL, 0) == 0 && strcmp(ostype, "NextBSD") == 0) {
        return YES;
    }
    return [[NSFileManager defaultManager] isExecutableFileAtPath:NextBSDVersionToolPath];
#else
    return NO;
#endif
}

- (id)init
{
    self = [super init];
    if (self) {
        wlanPath = [NextBSDWLANToolPath copy];
        scutilPath = [NextBSDScutilPath copy];
        preferencesPath = [NextBSDPreferencesPath copy];
        sudoPath = [NetworkExecutablePath(@"sudo", @[@"/usr/local/bin", @"/usr/bin", @"/bin"]) copy];
        cachedInterfaces = [[NSArray alloc] init];
        cachedServices = [[NSArray alloc] init];
        cachedAirPort = [[NSDictionary alloc] init];
        /* No refresh here: the pane is also created when it is only
           indexed, and that must not start processes. */
    }
    return self;
}

- (void)dealloc
{
    [self stopWatching];
    [wlanPath release];
    [scutilPath release];
    [preferencesPath release];
    [sudoPath release];
    [cachedInterfaces release];
    [cachedServices release];
    [cachedAirPort release];
    [primaryDevice release];
    [lastScan release];
    [super dealloc];
}

- (id<NetworkBackendDelegate>)delegate
{
    return delegate;
}

/* Changes are watched only while someone listens. */
- (void)setDelegate:(id<NetworkBackendDelegate>)aDelegate
{
    delegate = aDelegate;
    if (delegate) {
        [self startWatching];
    } else {
        [self stopWatching];
    }
}

#pragma mark - Identification

- (NSString *)backendName
{
    return @"NextBSD wland";
}

- (NSString *)backendVersion
{
    NSString *output = nil;
    if (RunTool(NextBSDVersionToolPath, @[], nil, &output, NULL) != 0) {
        return nil;
    }
    return [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (BOOL)isAvailable
{
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm isExecutableFileAtPath:wlanPath] && [fm isExecutableFileAtPath:scutilPath];
}

#pragma mark - State

/* One scutil run per refresh: the services and their configuration come
   from preferences.plist, which is world-readable, so their IDs are known
   before configd is asked for their state. */
- (BOOL)refreshState
{
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:preferencesPath];
    NSArray *services = [NextBSDNetworkText servicesFromPreferences:prefs];
    NSMutableString *commands = [NSMutableString string];
    NSMutableArray *wlanDevices = [NSMutableArray array];

    [commands appendString:@"show State:/Network/Global/IPv4\n"];
    for (NSDictionary *service in services) {
        NSString *serviceID = [service objectForKey:@"id"];
        [commands appendFormat:@"show State:/Network/Service/%@/IPv4\n", serviceID];
        [commands appendFormat:@"show State:/Network/Service/%@/DNS\n", serviceID];
        /* ipconfigd's link-local fallback is on the interface only. */
        [commands appendFormat:@"show State:/Network/Interface/%@/IPv4\n", [service objectForKey:@"device"]];
        if ([[service objectForKey:@"hardware"] isEqualToString:@"AirPort"]) {
            [wlanDevices addObject:[service objectForKey:@"device"]];
        }
    }
    for (NSString *device in wlanDevices) {
        [commands appendFormat:@"show State:/Network/Interface/%@/AirPort\n", device];
    }
    [commands appendString:@"list State:/Network/Interface/[^/]+/AirPort\n"];

    NSString *output = nil;
    if (RunTool(scutilPath, @[], commands, &output, NULL) != 0) {
        NSLog(@"[Network] NextBSD: scutil failed");
        return NO;
    }
    NSArray *values = [NextBSDNetworkText valuesFromScutilOutput:output];
    NSUInteger expected = 1 + 3 * [services count] + [wlanDevices count] + 1;
    if ([values count] != expected) {
        NSLog(@"[Network] NextBSD: scutil answered %lu values for %lu commands",
              (unsigned long)[values count], (unsigned long)expected);
        return NO;
    }

    NSUInteger v = 0;
    id global = [values objectAtIndex:v++];
    NSString *primary = [global isKindOfClass:[NSDictionary class]]
        ? [global objectForKey:@"PrimaryInterface"] : nil;
    NSMutableArray *liveIPv4 = [NSMutableArray array];
    NSMutableArray *liveDNS = [NSMutableArray array];
    for (NSUInteger i = 0; i < [services count]; i++) {
        id serviceIPv4 = [values objectAtIndex:v++];
        [liveDNS addObject:[values objectAtIndex:v++]];
        id interfaceIPv4 = [values objectAtIndex:v++];
        BOOL bound = [serviceIPv4 isKindOfClass:[NSDictionary class]]
            && FirstOf([serviceIPv4 objectForKey:@"Addresses"]);
        [liveIPv4 addObject:bound ? serviceIPv4 : interfaceIPv4];
    }
    NSMutableDictionary *airPort = [NSMutableDictionary dictionary];
    for (NSString *device in wlanDevices) {
        id state = [values objectAtIndex:v++];
        if ([state isKindOfClass:[NSDictionary class]]) {
            [airPort setObject:state forKey:device];
        }
    }
    /* wland publishes AirPort state for every interface it manages, also
       for one whose service was deleted. */
    for (NSString *key in [values objectAtIndex:v]) {
        NSArray *parts = [key componentsSeparatedByString:@"/"];
        if ([parts count] == 5 && ![airPort objectForKey:[parts objectAtIndex:3]]) {
            [airPort setObject:[NSDictionary dictionary] forKey:[parts objectAtIndex:3]];
        }
    }

    NSDictionary *kernel = InterfaceFlags();
    NSMutableArray *interfaces = [NSMutableArray array];
    for (NSUInteger i = 0; i < [services count]; i++) {
        NSDictionary *service = [services objectAtIndex:i];
        NSString *device = [service objectForKey:@"device"];
        NSDictionary *link = [kernel objectForKey:device];
        unsigned int flags = [[link objectForKey:@"flags"] unsignedIntValue];
        NSDictionary *configured = [service objectForKey:@"IPv4"];
        NSDictionary *configuredDNS = [service objectForKey:@"DNS"];
        id live = [liveIPv4 objectAtIndex:i];
        id dns = [liveDNS objectAtIndex:i];
        NSDictionary *wlan = [airPort objectForKey:device];
        BOOL inactive = [[service objectForKey:@"inactive"] boolValue];

        NetworkInterface *iface = [[[NetworkInterface alloc] init] autorelease];
        [iface setIdentifier:device];
        [iface setName:[service objectForKey:@"name"]];
        [iface setDisplayName:[service objectForKey:@"name"]];
        [iface setHardwareAddress:[link objectForKey:@"mac"]];
        [iface setType:wlan ? NetworkInterfaceTypeWLAN : NetworkInterfaceTypeEthernet];
        [iface setActiveConnectionUUID:[service objectForKey:@"id"]];
        /* Enable and Disable act on the service, so that is what
           enabled means here; WLAN power is isWLANEnabled. */
        [iface setIsEnabled:!inactive];

        IPConfiguration *ipv4 = [[[IPConfiguration alloc] init] autorelease];
        NSString *method = [configured objectForKey:@"ConfigMethod"];
        if (!configured) {
            [ipv4 setMethod:IPConfigMethodDisabled];
        } else if ([method isEqualToString:@"Manual"]) {
            [ipv4 setMethod:IPConfigMethodManual];
        } else if ([method isEqualToString:@"LinkLocal"]) {
            [ipv4 setMethod:IPConfigMethodLinkLocal];
        } else {
            [ipv4 setMethod:IPConfigMethodDHCP];
        }
        BOOL hasAddress = NO;
        if ([live isKindOfClass:[NSDictionary class]] && FirstOf([live objectForKey:@"Addresses"])) {
            hasAddress = YES;
            [ipv4 setAddress:FirstOf([live objectForKey:@"Addresses"])];
            [ipv4 setSubnetMask:FirstOf([live objectForKey:@"SubnetMasks"])];
            [ipv4 setRouter:FirstOf([live objectForKey:@"Router"])];
        } else if ([method isEqualToString:@"Manual"]) {
            /* Configured but not up (yet): show what is stored. */
            [ipv4 setAddress:FirstOf([configured objectForKey:@"Addresses"])];
            [ipv4 setSubnetMask:FirstOf([configured objectForKey:@"SubnetMasks"])];
            [ipv4 setRouter:FirstOf([configured objectForKey:@"Router"])];
        }
        /* What the service stores wins over what the network supplied,
           as it does for ipconfigd. */
        NSArray *servers = StringsOf([configuredDNS objectForKey:@"ServerAddresses"]);
        if ([servers count] == 0 && [dns isKindOfClass:[NSDictionary class]]) {
            servers = StringsOf([dns objectForKey:@"ServerAddresses"]);
        }
        [ipv4 setDnsServers:servers ? servers : [NSArray array]];
        NSArray *domains = StringsOf([configuredDNS objectForKey:@"SearchDomains"]);
        if ([domains count] == 0 && [dns isKindOfClass:[NSDictionary class]]) {
            domains = StringsOf([dns objectForKey:@"SearchDomains"]);
        }
        [ipv4 setSearchDomains:domains ? domains : [NSArray array]];
        [iface setIpv4Config:ipv4];

        NetworkConnectionState state;
        if (inactive || !(flags & IFF_UP)) {
            state = NetworkConnectionStateDisconnected;
        } else if (wlan) {
            BOOL keyed = [[wlan objectForKey:@"Authenticated"] isEqualToString:@"TRUE"];
            if (keyed && hasAddress) {
                state = NetworkConnectionStateConnected;
            } else if ([[wlan objectForKey:@"SSID"] length] > 0) {
                /* Associated, or keyed and waiting for DHCP. */
                state = NetworkConnectionStateConnecting;
            } else {
                state = NetworkConnectionStateDisconnected;
            }
        } else if (hasAddress) {
            state = NetworkConnectionStateConnected;
        } else if (flags & IFF_RUNNING) {
            state = NetworkConnectionStateConnecting;
        } else {
            state = NetworkConnectionStateDisconnected;
        }
        [iface setState:state];
        [iface setIsActive:(state == NetworkConnectionStateConnected)];
        [interfaces addObject:iface];
    }

    @synchronized (self) {
        [cachedInterfaces release];
        cachedInterfaces = [interfaces copy];
        [cachedServices release];
        cachedServices = [services copy];
        [cachedAirPort release];
        cachedAirPort = [airPort copy];
        [primaryDevice release];
        primaryDevice = [primary isKindOfClass:[NSString class]] ? [primary copy] : nil;
    }
    return YES;
}

/* The interface wland manages; a machine with more than one radio is
   driven through its first, as wlan(8) itself does. */
- (NSString *)wlanDevice
{
    @synchronized (self) {
        NSArray *devices = [[cachedAirPort allKeys] sortedArrayUsingSelector:@selector(compare:)];
        return [devices count] > 0 ? [[[devices objectAtIndex:0] retain] autorelease] : nil;
    }
}

- (NSDictionary *)serviceForDevice:(NSString *)device
{
    @synchronized (self) {
        for (NSDictionary *service in cachedServices) {
            if ([[service objectForKey:@"device"] isEqualToString:device]) {
                return [[service retain] autorelease];
            }
        }
    }
    return nil;
}

#pragma mark - Interfaces

- (NSArray *)availableInterfaces
{
    [self refreshState];
    @synchronized (self) {
        return [[cachedInterfaces retain] autorelease];
    }
}

- (NetworkInterface *)interfaceWithIdentifier:(NSString *)identifier
{
    @synchronized (self) {
        for (NetworkInterface *iface in cachedInterfaces) {
            if ([[iface identifier] isEqualToString:identifier]) {
                return [[iface retain] autorelease];
            }
        }
    }
    return nil;
}

/* "Make service active/inactive": the service is what ipconfigd acts
   on, so it is enabled or disabled, which keeps across restarts. */
- (BOOL)setService:(NetworkInterface *)interface enabled:(BOOL)enable
{
    NSString *commands = [NextBSDNetworkText netCommandsForService:[interface activeConnectionUUID]
                                                            enable:enable];
    if (!commands) {
        return NO;
    }
    [self runInBackground:scutilPath arguments:@[@"--net"] input:commands privileged:YES
                    title:enable ? @"Cannot Activate the Service" : @"Cannot Deactivate the Service"];
    return YES;
}

- (BOOL)enableInterface:(NetworkInterface *)interface
{
    return [self setService:interface enabled:YES];
}

- (BOOL)disableInterface:(NetworkInterface *)interface
{
    return [self setService:interface enabled:NO];
}

#pragma mark - Connections (network services)

- (NetworkConnection *)connectionForService:(NSDictionary *)service
{
    NetworkConnection *connection = [[[NetworkConnection alloc] init] autorelease];
    NSString *device = [service objectForKey:@"device"];
    [connection setUuid:[service objectForKey:@"id"]];
    [connection setIdentifier:[service objectForKey:@"id"]];
    [connection setName:[service objectForKey:@"name"]];
    [connection setInterfaceName:device];
    [connection setAutoConnect:![[service objectForKey:@"inactive"] boolValue]];
    BOOL isWLAN = [[service objectForKey:@"hardware"] isEqualToString:@"AirPort"];
    [connection setType:isWLAN ? NetworkInterfaceTypeWLAN : NetworkInterfaceTypeEthernet];
    IPConfiguration *ipv4 = [[self interfaceWithIdentifier:device] ipv4Config];
    [connection setIpv4Config:ipv4 ? [[ipv4 copy] autorelease] : nil];
    return connection;
}

- (NSArray *)savedConnections
{
    NSMutableArray *connections = [NSMutableArray array];
    NSArray *services;
    @synchronized (self) {
        services = [[cachedServices retain] autorelease];
    }
    for (NSDictionary *service in services) {
        [connections addObject:[self connectionForService:service]];
    }
    return connections;
}

- (NetworkConnection *)connectionWithUUID:(NSString *)uuid
{
    for (NetworkConnection *connection in [self savedConnections]) {
        if ([[connection uuid] isEqualToString:uuid]) {
            return connection;
        }
    }
    return nil;
}

- (NetworkConnection *)createConnectionForInterface:(NetworkInterface *)interface
{
    /* Every interface NextBSD configures already has its service:
       PreferencesMonitor gives each new wired and WLAN interface one. */
    NSDictionary *service = [self serviceForDevice:[interface identifier]];
    return service ? [self connectionForService:service] : nil;
}

- (BOOL)canConfigureIPv4
{
    return YES;
}

- (BOOL)saveConnection:(NetworkConnection *)connection
{
    IPConfiguration *ipv4 = [connection ipv4Config];
    NSDictionary *service = nil;
    @synchronized (self) {
        for (NSDictionary *candidate in cachedServices) {
            if ([[candidate objectForKey:@"id"] isEqualToString:[connection uuid]]) {
                service = [[candidate retain] autorelease];
            }
        }
    }
    if (!service || !ipv4) {
        return NO;
    }

    NSString *method;
    switch ([ipv4 method]) {
        case IPConfigMethodManual:
            method = @"Manual";
            break;
        case IPConfigMethodDisabled:
            method = @"Off";
            break;
        default:
            method = @"DHCP";
            break;
    }
    /* nil for both leaves the DNS entity as it is; one of them alone
       keeps the other as stored, because the entity is replaced whole. */
    NSArray *servers = [ipv4 dnsServers];
    NSArray *domains = [ipv4 searchDomains];
    NSDictionary *storedDNS = [service objectForKey:@"DNS"];
    if (servers && !domains) {
        domains = StringsOf([storedDNS objectForKey:@"SearchDomains"]);
        domains = domains ? domains : [NSArray array];
    } else if (domains && !servers) {
        servers = StringsOf([storedDNS objectForKey:@"ServerAddresses"]);
        servers = servers ? servers : [NSArray array];
    }
    NSString *commands = [NextBSDNetworkText prefsCommandsForService:[service objectForKey:@"id"]
                                                              method:method
                                                             address:[ipv4 address]
                                                          subnetMask:[ipv4 subnetMask]
                                                              router:[ipv4 router]
                                                          dnsServers:servers
                                                       searchDomains:domains];
    if (!commands) {
        [self reportError:@"An address, router, DNS server or search domain is not valid."
                    title:@"Cannot Save the Network Settings"];
        return NO;
    }
    [self runInBackground:scutilPath arguments:@[@"--prefs"] input:commands privileged:YES
                    title:@"Cannot Save the Network Settings"];
    return YES;
}

- (BOOL)deleteConnection:(NetworkConnection *)connection
{
    /* A deleted service stays deleted (NetworkInterfaces.plist), and the
       pane offers no way to make a new one, so it does not delete. */
    return NO;
}

- (BOOL)activateConnection:(NetworkConnection *)connection onInterface:(NetworkInterface *)interface
{
    if ([[connection ssid] length] > 0) {
        NSString *device = interface ? [interface identifier] : [self wlanDevice];
        NSArray *args = [NextBSDNetworkText connectArgumentsForSSID:[connection ssid]
                                                         passphrase:nil
                                                          eapMethod:[connection eapMethod]
                                                           identity:[connection identity]
                                                  anonymousIdentity:[connection anonymousIdentity]
                                                         caCertPath:[connection caCertPath]
                                                     clientCertPath:[connection clientCertPath]
                                                     privateKeyPath:[connection privateKeyPath]
                                                          interface:device];
        if (!args) {
            [self reportError:@"The network name, user name or a certificate path is not valid."
                        title:@"Cannot Join the Network"];
            return NO;
        }
        return [self runWLANConnect:args input:nil];
    }
    NSString *device = interface ? [interface identifier] : [connection interfaceName];
    NetworkInterface *iface = [self interfaceWithIdentifier:device];
    return iface ? [self enableInterface:iface] : NO;
}

- (BOOL)deactivateConnection:(NetworkConnection *)connection
{
    if ([connection type] == NetworkInterfaceTypeWLAN) {
        return [self disconnectFromWLAN];
    }
    NetworkInterface *iface = [self interfaceWithIdentifier:[connection interfaceName]];
    return iface ? [self disableInterface:iface] : NO;
}

- (BOOL)renewDHCPLeaseForInterface:(NetworkInterface *)interface
{
    NSString *device = [interface identifier];
    if (![NextBSDNetworkText isInterfaceName:device]) {
        return NO;
    }
    /* Needs no root, unlike ipconfig set, whose temporary method would
       also outrank the stored one until ipconfigd restarts. */
    [self runInBackground:scutilPath arguments:@[@"--renew", device] input:nil privileged:NO
                    title:@"Cannot Renew the DHCP Lease"];
    return YES;
}

#pragma mark - WLAN

- (BOOL)isWLANEnabled
{
    NSString *device = [self wlanDevice];
    if (!device) {
        [self refreshState];
        device = [self wlanDevice];
    }
    if (!device) {
        return NO;
    }
    unsigned int flags = [[[InterfaceFlags() objectForKey:device] objectForKey:@"flags"] unsignedIntValue];
    return (flags & IFF_UP) != 0;
}

/* wland keeps every interface it manages up (it brings an interface
   that was taken down up again within seconds), and wlan(8) has no
   power switch. */
- (BOOL)canTurnWLANOff
{
    return NO;
}

- (BOOL)setWLANEnabled:(BOOL)enabled
{
    if (enabled) {
        return YES;
    }
    [self reportError:@"WLAN cannot be turned off on this system: wland keeps the radio on."
                title:@"Cannot Turn WLAN Off"];
    return NO;
}

- (NSArray *)scanForWLANs
{
    [self refreshState];
    NSString *device = [self wlanDevice];
    if (!device) {
        return [NSArray array];
    }
    NSString *output = nil;
    NSString *errors = nil;
    int status = RunTool(wlanPath, @[@"scan", device], nil, &output, &errors);
    if (status != 0) {
        /* A sweep fails while another one runs (the pane and the menu
           extra both scan); that says nothing about the networks around,
           so the last list stands, as wlan itself shows its cache when a
           sweep is late. */
        NSLog(@"[Network] NextBSD: wlan scan: %@", [NextBSDNetworkText messageFromErrorOutput:errors]);
        @synchronized (self) {
            return lastScan ? [[lastScan retain] autorelease] : [NSArray array];
        }
    }

    WLAN *connected = [self connectedWLAN];
    /* One entry per name, the strongest of its access points: the list
       names networks, and wland picks the access point itself. */
    NSMutableDictionary *byName = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    for (NSDictionary *row in [NextBSDNetworkText networksFromScanOutput:output]) {
        NSString *ssid = [row objectForKey:@"ssid"];
        int rssi = [[row objectForKey:@"rssi"] intValue];
        WLAN *known = [byName objectForKey:ssid];
        if (known && [known signalStrength] >= rssi) {
            continue;
        }
        WLAN *network = [[[WLAN alloc] init] autorelease];
        [network setSsid:ssid];
        [network setBssid:[row objectForKey:@"bssid"]];
        [network setSignalStrength:rssi];
        [network setChannel:[[row objectForKey:@"channel"] intValue]];
        [network setSecurity:SecurityFromName([row objectForKey:@"security"])];
        [network setIsConnected:[[connected ssid] isEqualToString:ssid]];
        if (!known) {
            [order addObject:ssid];
        }
        [byName setObject:network forKey:ssid];
    }
    NSMutableArray *networks = [NSMutableArray array];
    for (NSString *ssid in order) {
        [networks addObject:[byName objectForKey:ssid]];
    }
    [networks sortUsingFunction:CompareNetworks context:NULL];
    @synchronized (self) {
        [lastScan release];
        lastScan = [networks copy];
    }
    return networks;
}

- (BOOL)startWLANScan
{
    [NSThread detachNewThreadSelector:@selector(scanAndReport) toTarget:self withObject:nil];
    return YES;
}

- (void)scanAndReport
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *networks = [self scanForWLANs];
    if ([delegate respondsToSelector:@selector(networkBackend:didFinishWLANScan:)]) {
        [delegate networkBackend:self didFinishWLANScan:networks];
    }
    [pool release];
}

- (BOOL)connectToWLAN:(WLAN *)network withPassword:(NSString *)password
{
    if ([network security] == WLANSecurityEnterprise) {
        /* wlan needs a user name and a way to check the server for
           802.1X; a password alone is not enough. */
        [self reportError:@"This is a WPA Enterprise network. Join it with its user name and certificate settings."
                    title:@"Cannot Join the Network"];
        return NO;
    }
    NSString *device = [self wlanDevice];
    NSArray *args = [NextBSDNetworkText connectArgumentsForSSID:[network ssid]
                                                     passphrase:password
                                                      eapMethod:nil
                                                       identity:nil
                                              anonymousIdentity:nil
                                                     caCertPath:nil
                                                 clientCertPath:nil
                                                 privateKeyPath:nil
                                                      interface:device];
    if (!args) {
        [self reportError:@"The network name or password is not valid."
                    title:@"Cannot Join the Network"];
        return NO;
    }
    return [self runWLANConnect:args input:nil];
}

/* wlan connect -w waits up to a minute for the 4-way handshake, so that
   a wrong passphrase comes back as one.  Called on the main thread, it
   runs on its own thread and reports through the delegate; called from
   a background queue (the menu extra), the caller already waits, so it
   runs right there and its result says how the join went. */
- (BOOL)runWLANConnect:(NSArray *)arguments input:(NSString *)input
{
    if ([NSThread isMainThread]) {
        [self runInBackground:wlanPath arguments:arguments input:input privileged:NO
                        title:@"Cannot Join the Network"];
        return YES;
    }
    NSString *errors = nil;
    int status = RunTool(wlanPath, arguments, input, NULL, &errors);
    if (status != 0) {
        [self reportError:[NextBSDNetworkText messageFromErrorOutput:errors]
                    title:@"Cannot Join the Network"];
    }
    [self performSelectorOnMainThread:@selector(announceChange) withObject:nil waitUntilDone:NO];
    return status == 0;
}

- (BOOL)disconnectFromWLAN
{
    NSString *device = [self wlanDevice];
    if (!device) {
        return NO;
    }
    NSString *errors = nil;
    /* Also stops the autojoin until the network is joined again. */
    if (RunTool(wlanPath, @[@"disconnect", device], nil, NULL, &errors) != 0) {
        [self reportError:[NextBSDNetworkText messageFromErrorOutput:errors]
                    title:@"Cannot Leave the Network"];
        return NO;
    }
    [self refreshState];
    return YES;
}

- (WLAN *)connectedWLAN
{
    NSString *device = [self wlanDevice];
    NSDictionary *state;
    @synchronized (self) {
        state = [[[cachedAirPort objectForKey:device] retain] autorelease];
    }
    NSString *ssid = [state objectForKey:@"SSID"];
    if ([ssid length] == 0) {
        return nil;
    }
    WLAN *network = [[[WLAN alloc] init] autorelease];
    [network setSsid:ssid];
    [network setBssid:[state objectForKey:@"BSSID"]];
    [network setSignalStrength:[[state objectForKey:@"RSSI"] intValue]];
    [network setChannel:[[state objectForKey:@"Channel"] intValue]];
    [network setSecurity:SecurityFromName([state objectForKey:@"Security"])];
    [network setIsConnected:YES];
    return network;
}

- (NSString *)connectedWLANSSID
{
    return [[self connectedWLAN] ssid];
}

- (NSString *)clonedMacAddressForSSID:(NSString *)ssid
{
    /* wland has no per-network MAC address. */
    return nil;
}

- (BOOL)setClonedMacAddress:(NSString *)value forSSID:(NSString *)ssid
{
    return NO;
}

#pragma mark - Status

- (NetworkInterface *)primaryInterface
{
    NSString *primary;
    @synchronized (self) {
        primary = [[primaryDevice retain] autorelease];
    }
    return primary ? [self interfaceWithIdentifier:primary] : nil;
}

- (NetworkConnectionState)globalConnectionState
{
    return [self primaryInterface] ? NetworkConnectionStateConnected : NetworkConnectionStateDisconnected;
}

- (NSString *)primaryConnectionName
{
    return [[self primaryInterface] name];
}

- (void)refresh
{
    [self refreshState];
}

#pragma mark - Running tools

- (void)runInBackground:(NSString *)path arguments:(NSArray *)arguments
                  input:(NSString *)input privileged:(BOOL)privileged
                  title:(NSString *)title
{
    NSString *launchPath = path;
    NSArray *launchArgs = arguments;
    if (privileged) {
        if (!sudoPath) {
            [self reportError:@"sudo was not found." title:title];
            return;
        }
        /* -A: the password, if sudo wants one, comes from the desktop's
           askpass dialog; there is no terminal. */
        launchPath = sudoPath;
        launchArgs = [@[@"-A", path] arrayByAddingObjectsFromArray:arguments];
    }
    NSDictionary *job = [NSDictionary dictionaryWithObjectsAndKeys:
        launchPath, @"path", launchArgs, @"arguments", title, @"title",
        input ? input : (id)[NSNull null], @"input", nil];
    [NSThread detachNewThreadSelector:@selector(runJob:) toTarget:self withObject:job];
}

- (void)runJob:(NSDictionary *)job
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    id input = [job objectForKey:@"input"];
    NSString *output = nil;
    NSString *errors = nil;
    NSString *path = [job objectForKey:@"path"];
    NSArray *arguments = [job objectForKey:@"arguments"];
    int status = RunTool(path, arguments, input == [NSNull null] ? nil : input, &output, &errors);
    BOOL usesScutil = [arguments containsObject:scutilPath] || [path isEqualToString:scutilPath];

    if (status != 0 || (usesScutil && [NextBSDNetworkText scutilOutputReportsFailure:output])) {
        NSString *message = [NextBSDNetworkText messageFromErrorOutput:errors];
        if ([message length] == 0) {
            message = usesScutil ? @"The system configuration refused the change." : @"The command failed.";
        }
        [self reportError:message title:[job objectForKey:@"title"]];
    }
    [self performSelectorOnMainThread:@selector(announceChange) withObject:nil waitUntilDone:NO];
    [pool release];
}

- (void)reportError:(NSString *)message title:(NSString *)title
{
    NSLog(@"[Network] NextBSD: %@: %@", title, message);
    if (![delegate respondsToSelector:@selector(networkBackend:didEncounterError:)]) {
        return;
    }
    /* The pane shows the description under its own "Network Error". */
    NSString *text = [message length] > 0 ? message : title;
    NSError *error = [NSError errorWithDomain:NextBSDNetworkBackendErrorDomain code:1
                                     userInfo:@{NSLocalizedDescriptionKey: text ? text : @""}];
    [delegate networkBackend:self didEncounterError:error];
}

/* Main thread: tells the delegate what the system now says. */
- (void)announceChange
{
    if (!delegate) {
        return;
    }
    [self refreshState];
    if ([delegate respondsToSelector:@selector(networkBackend:didUpdateInterfaces:)]) {
        NSArray *interfaces;
        @synchronized (self) {
            interfaces = [[cachedInterfaces retain] autorelease];
        }
        [delegate networkBackend:self didUpdateInterfaces:interfaces];
    }
    if ([delegate respondsToSelector:@selector(networkBackend:didChangeState:)]) {
        [delegate networkBackend:self didChangeState:[self globalConnectionState]];
    }
}

#pragma mark - Watching for changes

- (void)startWatching
{
    if (watchTask || ![[self class] isSupportedSystem]) {
        return;
    }
    NSString *tool = NetworkExecutablePath(NextBSDNetworkChangeTool, @[@"/System/Library/Tools"]);
    if (!tool) {
        NSLog(@"[Network] NextBSD: %@ is not installed; no live updates", NextBSDNetworkChangeTool);
        return;
    }
    NSPipe *output = [NSPipe pipe];
    watchInput = [[NSPipe pipe] retain];
    watchTask = [[NSTask alloc] init];
    [watchTask setLaunchPath:tool];
    [watchTask setStandardOutput:output];
    [watchTask setStandardInput:watchInput];
    @try {
        [watchTask launch];
    } @catch (NSException *e) {
        NSLog(@"[Network] NextBSD: cannot start %@: %@; no live updates", tool, [e reason]);
        [watchTask release];
        watchTask = nil;
        [watchInput release];
        watchInput = nil;
        return;
    }
    NSFileHandle *reader = [output fileHandleForReading];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(networkDidChange:)
                                                 name:NSFileHandleReadCompletionNotification
                                               object:reader];
    [reader readInBackgroundAndNotify];
}

- (void)stopWatching
{
    if (!watchTask) {
        return;
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleReadCompletionNotification
                                                  object:nil];
    /* End of file on its standard input makes the helper exit. */
    [[watchInput fileHandleForWriting] closeFile];
    [watchInput release];
    watchInput = nil;
    [watchTask release];
    watchTask = nil;
}

- (void)networkDidChange:(NSNotification *)notification
{
    NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if ([data length] == 0) {
        NSLog(@"[Network] NextBSD: %@ ended; no live updates", NextBSDNetworkChangeTool);
        [self stopWatching];
        return;
    }
    [[notification object] readInBackgroundAndNotify];
    [self announceChange];
}

@end
