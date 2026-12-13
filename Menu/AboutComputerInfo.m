/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AboutComputerInfo.h"
#include <sys/utsname.h>
#include <sys/statvfs.h>
#include <unistd.h>
#include <X11/Xlib.h>
#if defined(__x86_64__) || defined(__i386__)
#include <cpuid.h>
#endif

NSString *const AboutManufacturerKey = @"Manufacturer";
NSString *const AboutModelKey = @"Model";
NSString *const AboutModelNumberKey = @"ModelNumber";
NSString *const AboutProcessorKey = @"Processor";
NSString *const AboutMemoryKey = @"Memory";
NSString *const AboutOSKey = @"OS";
NSString *const AboutKernelKey = @"Kernel";
NSString *const AboutStartupDiskKey = @"StartupDisk";
NSString *const AboutSerialNumberKey = @"SerialNumber";
NSString *const AboutDisplayServerKey = @"DisplayServer";

static NSString *Trimmed(NSString *s)
{
    s = [s stringByReplacingOccurrencesOfString:@"\0" withString:@""];
    s = [s stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [s length] > 0 ? s : nil;
}

NSDictionary *AboutParseOSRelease(NSString *content)
{
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    NSCharacterSet *quotes = [NSCharacterSet characterSetWithCharactersInString:@"\"'"];
    for (NSString *line in [content componentsSeparatedByString:@"\n"]) {
        NSRange eq = [line rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0 || [line hasPrefix:@"#"]) {
            continue;
        }
        NSString *key = [line substringToIndex:eq.location];
        NSString *value = [[line substringFromIndex:NSMaxRange(eq)]
            stringByTrimmingCharactersInSet:quotes];
        dict[key] = value;
    }
    return dict;
}

NSString *AboutOSDescription(NSDictionary *osRelease, NSString *sysname)
{
    NSString *name = Trimmed(osRelease[@"NAME"]) ?: Trimmed(osRelease[@"PRETTY_NAME"]);
    NSString *version = Trimmed(osRelease[@"VERSION_ID"]) ?: Trimmed(osRelease[@"VERSION"]);
    if (name && version) {
        return [NSString stringWithFormat:@"%@ %@", name, version];
    }
    /* OpenBSD has no os-release; the kernel's name is the system's. */
    return name ?: Trimmed(sysname) ?: @"Unknown";
}

static NSString *CPUInfoValue(NSString *cpuinfo, NSString *key)
{
    for (NSString *line in [cpuinfo componentsSeparatedByString:@"\n"]) {
        if (![line hasPrefix:key]) {
            continue;
        }
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location != NSNotFound) {
            NSString *value = Trimmed([line substringFromIndex:NSMaxRange(colon)]);
            if (value) {
                return value;
            }
        }
    }
    return nil;
}

NSString *AboutCPUInfoModelName(NSString *cpuinfo)
{
    return CPUInfoValue(cpuinfo, @"model name");
}

NSString *AboutCPUInfoSerial(NSString *cpuinfo)
{
    return CPUInfoValue(cpuinfo, @"Serial");
}

NSString *AboutUsableSerial(NSString *serial)
{
    /* Placeholders stay as they are: they tell what the maker filled in. */
    return Trimmed(serial);
}

static NSString *VendorForCompatiblePrefix(NSString *prefix)
{
    NSDictionary *map = @{
        @"brcm": @"Broadcom",
        @"qcom": @"Qualcomm",
        @"rockchip": @"Rockchip",
        @"amlogic": @"Amlogic"
    };
    return map[[prefix lowercaseString]];
}

NSString *AboutProcessorFromCompatible(NSString *compatible)
{
    if ([compatible length] == 0) {
        return nil;
    }
    /* The entries run from the board to the chip; the chip is the first
     * one whose maker makes chips. */
    NSCharacterSet *split = [NSCharacterSet characterSetWithCharactersInString:@", \t\n\0"];
    NSString *text = [compatible stringByReplacingOccurrencesOfString:@"\0" withString:@" "];
    for (NSString *entry in [text componentsSeparatedByCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        NSRange comma = [entry rangeOfString:@","];
        if (comma.location == NSNotFound) {
            continue;
        }
        NSString *vendor = VendorForCompatiblePrefix([entry substringToIndex:comma.location]);
        NSString *chip = [[entry substringFromIndex:NSMaxRange(comma)]
            stringByTrimmingCharactersInSet:split];
        if (vendor && [chip length] > 0) {
            return [NSString stringWithFormat:@"%@ %@", vendor, [chip uppercaseString]];
        }
    }
    return nil;
}

NSString *AboutDisplayServerName(NSString *vendor, int release)
{
    NSString *name = vendor ?: @"Unknown";
    if ([vendor rangeOfString:@"X.Org"].location != NSNotFound) {
        name = @"X.Org";
    } else if ([vendor rangeOfString:@"XLibre"].location != NSNotFound) {
        name = @"XLibre";
    }
    return [NSString stringWithFormat:@"%@ %d", name, release];
}

NSString *AboutMemoryDescription(unsigned long long bytes)
{
    if (bytes == 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"%llu MB", bytes / (1024 * 1024)];
}

NSString *AboutDiskSizeDescription(unsigned long long bytes)
{
    if (bytes == 0) {
        return nil;
    }
    double gb = (double)bytes / 1e9;
    if (gb >= 1000) {
        return [NSString stringWithFormat:@"%.1f TB", gb / 1000];
    }
    if (gb >= 10) {
        return [NSString stringWithFormat:@"%.0f GB", gb];
    }
    return [NSString stringWithFormat:@"%.1f GB", gb];
}

NSString *AboutDiskDescription(unsigned long long total, unsigned long long available)
{
    NSString *size = AboutDiskSizeDescription(total);
    if (size == nil) {
        return nil;
    }
    /* A full disk has 0 bytes left, which is worth saying as such. */
    NSString *left = AboutDiskSizeDescription(available) ?: @"0 GB";
    return [NSString stringWithFormat:NSLocalizedString(@"%@ available of %@", nil),
                                      left, size];
}

/* statvfs is one call in every supported system's C library: no tool to
 * run, nothing to parse.  f_bavail is what a user can still write; f_bfree
 * would count the blocks reserved for root. */
static NSString *CurrentStartupDisk(void)
{
    struct statvfs fs;
    if (statvfs("/", &fs) != 0) {
        return nil;
    }
    unsigned long long unit = fs.f_frsize ? fs.f_frsize : fs.f_bsize;
    return AboutDiskDescription((unsigned long long)fs.f_blocks * unit,
                                (unsigned long long)fs.f_bavail * unit);
}

/* Tools live in /sbin and /usr/local on the BSDs, which a session's PATH
 * may lack. */
static NSString *ToolPath(NSString *name)
{
    for (NSString *dir in @[@"/sbin", @"/bin", @"/usr/sbin", @"/usr/bin",
                            @"/usr/local/sbin", @"/usr/local/bin"]) {
        NSString *path = [dir stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

NSArray *AboutSerialNumberRootCommand(void)
{
    if (geteuid() == 0) {
        return nil;
    }
#ifdef __linux__
    NSString *file = @"/sys/class/dmi/id/product_serial";
    NSFileManager *files = [NSFileManager defaultManager];
    if (![files fileExistsAtPath:file] || [files isReadableFileAtPath:file]) {
        return nil;
    }
    NSString *cat = ToolPath(@"cat");
    return cat ? @[cat, file] : nil;
#elif defined(__FreeBSD__) || defined(__DragonFly__)
    NSString *kenv = ToolPath(@"kenv");
    return kenv ? @[kenv, @"-q", @"smbios.system.serial"] : nil;
#else
    /* OpenBSD and NetBSD tell every user through sysctl. */
    return nil;
#endif
}

NSString *AboutSudoPath(void)
{
    return ToolPath(@"sudo");
}

#ifndef __linux__
/* Only the BSDs ask tools: Linux has the same values in files. */
static NSString *RunTool(NSString *name, NSArray *args)
{
    NSString *path = ToolPath(name);
    if (path == nil) {
        return nil;
    }
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    [task setLaunchPath:path];
    [task setArguments:args];
    [task setStandardOutput:pipe];
    [task setStandardError:[NSPipe pipe]];
    @try {
        [task launch];
        NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        if ([task terminationStatus] == 0) {
            return Trimmed([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]);
        }
    } @catch (NSException *e) {
        /* Not there or not allowed: the row stays empty. */
    }
    return nil;
}
#endif

static NSString *FileText(NSString *path)
{
    NSData *data = [NSData dataWithContentsOfFile:path];
    if ([data length] == 0) {
        return nil;
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static BOOL IsX86(NSString *machine)
{
    for (NSString *prefix in @[@"x86", @"i386", @"i486", @"i586", @"i686", @"amd64"]) {
        if ([machine hasPrefix:prefix]) {
            return YES;
        }
    }
    return NO;
}

/* The firmware's (SMBIOS) value: a file on Linux, kenv or sysctl on the
 * BSDs. */
static NSString *SMBIOSValue(NSString *linuxFile, NSString *bsdSysctl, NSString *bsdKenv)
{
#ifdef __linux__
    (void)bsdSysctl;
    (void)bsdKenv;
    if (linuxFile) {
        return Trimmed(FileText([@"/sys/class/dmi/id/" stringByAppendingString:linuxFile]));
    }
    return nil;
#else
    (void)linuxFile;
    NSString *value = nil;
    /* kenv often names the machine more fully than sysctl. */
    if (bsdKenv) {
        value = RunTool(@"kenv", @[@"-q", bsdKenv]);
    }
    if (value == nil && bsdSysctl) {
        value = RunTool(@"sysctl", @[@"-n", bsdSysctl]);
    }
    return value;
#endif
}

NSString *AboutHypervisorName(NSString *signature)
{
    NSString *key = Trimmed(signature);
    if (key == nil) {
        return nil;
    }
    NSDictionary *names = @{
        @"KVMKVMKVM": @"KVM",
        @"Linux KVM Hv": @"KVM",
        @"TCGTCGTCGTCG": @"QEMU",
        @"Microsoft Hv": @"Hyper-V",
        @"VMwareVMware": @"VMware",
        @"VBoxVBoxVBox": @"VirtualBox",
        @"XenVMMXenVMM": @"Xen",
        @"bhyve bhyve": @"bhyve",
        @"ACRNACRNACRN": @"ACRN",
        @"OpenBSDVMM58": @"OpenBSD vmm",
        @"lrpepyh  vr": @"Parallels",
        @"prl hyperv": @"Parallels",
        @"QNXQVMBSQG": @"QNX",
    };
    return names[key];
}

/* A virtual machine without firmware tables (Firecracker, for one) names
 * no model; the hypervisor still says who it is through CPUID, the same on
 * every system.  nil on real hardware. */
static NSString *CurrentHypervisorSignature(BOOL *isVirtual)
{
    *isVirtual = NO;
#if defined(__x86_64__) || defined(__i386__)
    unsigned int eax = 0, ebx = 0, ecx = 0, edx = 0;
    if (!__get_cpuid(1, &eax, &ebx, &ecx, &edx) || !(ecx & (1u << 31))) {
        return nil;
    }
    *isVirtual = YES;
    __cpuid(0x40000000, eax, ebx, ecx, edx);
    char signature[13];
    memcpy(signature, &ebx, 4);
    memcpy(signature + 4, &ecx, 4);
    memcpy(signature + 8, &edx, 4);
    signature[12] = '\0';
    return [[NSString alloc] initWithBytes:signature
                                    length:strlen(signature)
                                  encoding:NSISOLatin1StringEncoding];
#else
    /* Xen guests on other processors say so here. */
    NSString *type = Trimmed(FileText(@"/sys/hypervisor/type"));
    if (type) {
        *isVirtual = YES;
        return [type isEqualToString:@"xen"] ? @"XenVMMXenVMM" : type;
    }
    return nil;
#endif
}

static NSString *CurrentDisplayServer(void)
{
    NSString *session = [[NSProcessInfo processInfo] environment][@"XDG_SESSION_TYPE"];
    if ([session isEqualToString:@"wayland"]) {
        return @"Wayland";
    }
    Display *dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        return session ?: @"Unknown";
    }
    NSString *vendor = [NSString stringWithUTF8String:XServerVendor(dpy)];
    int release = XVendorRelease(dpy);
    XCloseDisplay(dpy);
    return AboutDisplayServerName(vendor, release);
}

NSDictionary *AboutComputerCurrentInfo(void)
{
    struct utsname un;
    NSString *sysname = nil;
    NSString *machine = @"";
    NSString *kernel = @"Unknown";
    if (uname(&un) == 0) {
        sysname = [NSString stringWithUTF8String:un.sysname];
        machine = [NSString stringWithUTF8String:un.machine];
        kernel = [NSString stringWithFormat:@"%s %s", un.sysname, un.release];
    }

    NSString *product = nil;
    NSString *productVersion = nil;
    NSString *manufacturer = nil;
    NSString *processor = nil;
    NSString *serial = nil;
#ifdef __linux__
    if (!IsX86(machine)
        && [[NSFileManager defaultManager] fileExistsAtPath:@"/sys/firmware/devicetree/base"]) {
        product = Trimmed(FileText(@"/sys/firmware/devicetree/base/model"));
        processor = AboutProcessorFromCompatible(
            FileText(@"/sys/firmware/devicetree/base/compatible"));
        serial = AboutUsableSerial(FileText(@"/sys/firmware/devicetree/base/serial-number"));
    } else {
        /* Readable by root only on most systems; About This Computer
         * then asks for it with AboutSerialNumberRootCommand. */
        serial = AboutUsableSerial(SMBIOSValue(@"product_serial", nil, nil));
        product = SMBIOSValue(@"product_name", nil, nil);
        productVersion = SMBIOSValue(@"product_version", nil, nil);
        manufacturer = SMBIOSValue(@"sys_vendor", nil, nil);
    }
    if (processor == nil) {
        processor = AboutCPUInfoModelName(FileText(@"/proc/cpuinfo"));
    }
    if (serial == nil) {
        serial = AboutUsableSerial(AboutCPUInfoSerial(FileText(@"/proc/cpuinfo")));
    }
#else
    serial = AboutUsableSerial(SMBIOSValue(nil, @"hw.serialno", @"smbios.system.serial"));
    if (!IsX86(machine)) {
        product = RunTool(@"sysctl", @[@"-n", @"hw.model"]);
        processor = AboutProcessorFromCompatible(RunTool(@"sysctl", @[@"-n", @"hw.compatible"]));
    } else {
        product = SMBIOSValue(nil, @"hw.smbios.product", @"smbios.system.product");
        manufacturer = SMBIOSValue(nil, @"hw.smbios.maker", @"smbios.system.maker");
    }
    if (processor == nil) {
        processor = RunTool(@"sysctl", @[@"-n", @"hw.model"]);
    }
#endif
    /* Some firmware puts the marketing name into the version field. */
    if (productVersion == nil) {
        productVersion = product;
    }
    if ([product hasPrefix:@"Raspberry Pi"]) {
        manufacturer = @"Raspberry Pi Ltd";
    }
    if (product == nil) {
        BOOL isVirtual = NO;
        NSString *signature = CurrentHypervisorSignature(&isVirtual);
        if (isVirtual) {
            NSString *hypervisor = AboutHypervisorName(signature);
            productVersion = NSLocalizedString(@"Virtual Machine", nil);
            product = hypervisor
                ? [NSString stringWithFormat:@"%@ %@", hypervisor, productVersion]
                : productVersion;
            manufacturer = manufacturer ?: hypervisor;
        }
    }

    NSString *osRelease = FileText(@"/etc/os-release");
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[AboutManufacturerKey] = manufacturer ?: @"Unknown";
    info[AboutModelKey] = productVersion ?: @"Unknown";
    info[AboutModelNumberKey] = product ?: @"Unknown";
    info[AboutProcessorKey] = processor ?: @"Unknown";
    info[AboutMemoryKey] = AboutMemoryDescription(
        [[NSProcessInfo processInfo] physicalMemory]) ?: @"Unknown";
    info[AboutOSKey] = AboutOSDescription(AboutParseOSRelease(osRelease), sysname);
    info[AboutKernelKey] = kernel;
    info[AboutStartupDiskKey] = CurrentStartupDisk() ?: @"Unknown";
    if (serial) {
        info[AboutSerialNumberKey] = serial;
    }
    info[AboutDisplayServerKey] = CurrentDisplayServer();
    return info;
}
