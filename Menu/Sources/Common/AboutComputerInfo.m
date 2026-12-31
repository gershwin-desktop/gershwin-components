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

/* The vendor prefixes of device tree compatible strings, for boards and
 * chips alike. */
static NSString *VendorForCompatiblePrefix(NSString *prefix)
{
    NSDictionary *map = @{
        @"allwinner": @"Allwinner",
        @"amlogic": @"Amlogic",
        @"beagle": @"BeagleBoard.org",
        @"brcm": @"Broadcom",
        @"firefly": @"Firefly",
        @"friendlyarm": @"FriendlyARM",
        @"friendlyelec": @"FriendlyELEC",
        @"hardkernel": @"Hardkernel",
        @"khadas": @"Khadas",
        @"libretech": @"Libre Computer",
        @"olimex": @"Olimex",
        @"pine64": @"Pine64",
        @"qcom": @"Qualcomm",
        @"radxa": @"Radxa",
        @"raspberrypi": @"Raspberry Pi",
        @"rockchip": @"Rockchip",
        @"sinovoip": @"Banana Pi (SinoVoip)",
        @"solidrun": @"SolidRun",
        @"xunlong": @"Orange Pi (Xunlong)"
    };
    return map[[prefix lowercaseString]];
}

/* "vendor,model" entries of a compatible list: NUL separated in Linux's
 * device tree files, space separated from a BSD's sysctl. */
static NSArray *CompatibleEntries(NSString *compatible)
{
    NSString *text = [compatible stringByReplacingOccurrencesOfString:@"\0" withString:@" "];
    return [text componentsSeparatedByCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *AboutVendorFromCompatible(NSString *compatible)
{
    for (NSString *entry in CompatibleEntries(compatible)) {
        if ([entry length] == 0) {
            continue;
        }
        /* The first entry is the board itself; later ones name the chip,
         * whose maker did not make the board. */
        NSRange comma = [entry rangeOfString:@","];
        if (comma.location == NSNotFound || comma.location == 0) {
            return nil;
        }
        NSString *prefix = [entry substringToIndex:comma.location];
        return VendorForCompatiblePrefix(prefix) ?: prefix;
    }
    return nil;
}

NSString *AboutModelWithoutVendor(NSString *model, NSString *vendor)
{
    if ([vendor length] == 0) {
        return model;
    }
    NSString *lead = [vendor stringByAppendingString:@" "];
    if ([model length] <= [lead length]
        || [model compare:lead options:NSCaseInsensitiveSearch
                    range:NSMakeRange(0, [lead length])] != NSOrderedSame) {
        return model;
    }
    return Trimmed([model substringFromIndex:[lead length]]);
}

NSString *AboutProcessorFromCompatible(NSString *compatible)
{
    /* The entries run from the board to the chip; the chip is the first
     * one whose maker makes chips. */
    NSSet *chipMakers = [NSSet setWithObjects:@"Amlogic", @"Broadcom", @"Qualcomm",
                                              @"Rockchip", nil];
    for (NSString *entry in CompatibleEntries(compatible)) {
        NSRange comma = [entry rangeOfString:@","];
        if (comma.location == NSNotFound) {
            continue;
        }
        NSString *vendor = VendorForCompatiblePrefix([entry substringToIndex:comma.location]);
        NSString *chip = Trimmed([entry substringFromIndex:NSMaxRange(comma)]);
        if ([chipMakers containsObject:vendor] && [chip length] > 0) {
            return [NSString stringWithFormat:@"%@ %@", vendor, [chip uppercaseString]];
        }
    }
    return nil;
}

NSString *AboutCoreFromCPUPart(NSString *implementer, NSString *part)
{
    if (![[Trimmed(implementer) lowercaseString] isEqualToString:@"0x41"]) {
        return nil;
    }
    NSDictionary *cores = @{
        @"0xb76": @"ARM1176", @"0xc07": @"Cortex-A7", @"0xc0f": @"Cortex-A15",
        @"0xd01": @"Cortex-A32", @"0xd03": @"Cortex-A53", @"0xd04": @"Cortex-A35",
        @"0xd05": @"Cortex-A55", @"0xd07": @"Cortex-A57", @"0xd08": @"Cortex-A72",
        @"0xd09": @"Cortex-A73", @"0xd0a": @"Cortex-A75", @"0xd0b": @"Cortex-A76",
        @"0xd0c": @"Neoverse N1", @"0xd0d": @"Cortex-A77", @"0xd41": @"Cortex-A78",
        @"0xd44": @"Cortex-X1", @"0xd46": @"Cortex-A510", @"0xd47": @"Cortex-A710"
    };
    return cores[[Trimmed(part) lowercaseString]];
}

NSString *AboutCoreFromModel(NSString *model)
{
    NSString *text = Trimmed(model);
    if (![text hasPrefix:@"ARM "]) {
        return nil;
    }
    text = [text substringFromIndex:4];
    /* The trailing "r4p1" is the core's revision, not its name. */
    NSRange revision = [text rangeOfString:@" r[0-9]+p[0-9]+$"
                                   options:NSRegularExpressionSearch];
    if (revision.location != NSNotFound) {
        text = [text substringToIndex:revision.location];
    }
    return Trimmed(text);
}

NSString *AboutProcessorDescription(NSString *soc, NSString *core, NSUInteger cores)
{
    NSString *cluster = nil;
    if (core) {
        cluster = [NSString stringWithFormat:NSLocalizedString(@"%lu-core %@", @"Processor cluster: core count and core type"), (unsigned long)cores, core];
    } else if (soc) {
        cluster = [NSString stringWithFormat:NSLocalizedString(@"%lu-core", @"Processor cluster: core count"), (unsigned long)cores];
    }
    if (soc && cluster) {
        return [NSString stringWithFormat:@"%@, %@", soc, cluster];
    }
    return soc ?: cluster;
}

NSString *AboutCPUInfoRevision(NSString *cpuinfo)
{
    return CPUInfoValue(cpuinfo, @"Revision");
}

NSString *const AboutPiTypeKey = @"Type";
NSString *const AboutPiMemoryKey = @"Memory";
NSString *const AboutPiManufacturerKey = @"Manufacturer";
NSString *const AboutPiRevisionKey = @"Revision";

NSDictionary *AboutPiBoardFromRevision(NSString *revision)
{
    NSString *text = Trimmed(revision);
    if (text == nil) {
        return nil;
    }
    unsigned int code = 0;
    if (![[NSScanner scannerWithString:text] scanHexInt:&code]) {
        return nil;
    }
    /* Bit 23 marks the scheme with fields; older codes are a plain list
     * of boards this does not carry. */
    if (!(code & (1u << 23))) {
        return nil;
    }
    NSDictionary *types = @{
        @0x00: @"Raspberry Pi Model A", @0x01: @"Raspberry Pi Model B",
        @0x02: @"Raspberry Pi Model A+", @0x03: @"Raspberry Pi Model B+",
        @0x04: @"Raspberry Pi 2 Model B", @0x06: @"Raspberry Pi Compute Module",
        @0x08: @"Raspberry Pi 3 Model B", @0x09: @"Raspberry Pi Zero",
        @0x0a: @"Raspberry Pi Compute Module 3", @0x0c: @"Raspberry Pi Zero W",
        @0x0d: @"Raspberry Pi 3 Model B+", @0x0e: @"Raspberry Pi 3 Model A+",
        @0x10: @"Raspberry Pi Compute Module 3+", @0x11: @"Raspberry Pi 4 Model B",
        @0x12: @"Raspberry Pi Zero 2 W", @0x13: @"Raspberry Pi 400",
        @0x14: @"Raspberry Pi Compute Module 4", @0x15: @"Raspberry Pi Compute Module 4S",
        @0x17: @"Raspberry Pi 5", @0x18: @"Raspberry Pi Compute Module 5",
        @0x19: @"Raspberry Pi 500", @0x1a: @"Raspberry Pi Compute Module 5 Lite"
    };
    NSArray *makers = @[@"Sony UK", @"Egoman", @"Embest", @"Sony Japan", @"Embest", @"Stadium"];
    NSArray *sizes = @[@"256 MB", @"512 MB", @"1 GB", @"2 GB", @"4 GB", @"8 GB", @"16 GB"];
    NSString *type = types[@((code >> 4) & 0xff)];
    NSUInteger maker = (code >> 16) & 0xf;
    NSUInteger size = (code >> 20) & 0x7;
    if (type == nil || maker >= [makers count] || size >= [sizes count]) {
        return nil;
    }
    return @{
        AboutPiTypeKey: type,
        AboutPiMemoryKey: sizes[size],
        AboutPiManufacturerKey: makers[maker],
        AboutPiRevisionKey: [NSString stringWithFormat:@"1.%u", code & 0xf]
    };
}

NSString *AboutPiMarketedMemory(unsigned long long bytes)
{
    unsigned long long mb = bytes / (1024 * 1024);
    for (unsigned long long gb = 1; gb <= 16; gb *= 2) {
        /* Firmware and the GPU keep back less than a sixteenth. */
        if (mb <= gb * 1024 && mb >= gb * 1024 * 15 / 16) {
            return [NSString stringWithFormat:@"%llu GB", gb];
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
#elif defined(__NetBSD__)
    NSString *sysctl = ToolPath(@"sysctl");
    return sysctl ? @[sysctl, @"-n", @"machdep.dmi.system-serial"] : nil;
#else
    /* OpenBSD tells every user through sysctl. */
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
    NSString *soc = nil;
    NSString *core = nil;
    NSString *memory = nil;
    NSString *compatible = nil;
    NSUInteger cores = [[NSProcessInfo processInfo] processorCount];
#ifdef __linux__
    NSString *cpuinfo = FileText(@"/proc/cpuinfo");
    if (!IsX86(machine)
        && [[NSFileManager defaultManager] fileExistsAtPath:@"/sys/firmware/devicetree/base"]) {
        product = Trimmed(FileText(@"/sys/firmware/devicetree/base/model"));
        compatible = FileText(@"/sys/firmware/devicetree/base/compatible");
        soc = AboutProcessorFromCompatible(compatible);
        core = AboutCoreFromCPUPart(CPUInfoValue(cpuinfo, @"CPU implementer"),
                                    CPUInfoValue(cpuinfo, @"CPU part"));
        serial = AboutUsableSerial(FileText(@"/sys/firmware/devicetree/base/serial-number"));
        memory = AboutPiBoardFromRevision(AboutCPUInfoRevision(cpuinfo))[AboutPiMemoryKey];
    } else {
        /* Readable by root only on most systems; About This Computer
         * then asks for it with AboutSerialNumberRootCommand. */
        serial = AboutUsableSerial(SMBIOSValue(@"product_serial", nil, nil));
        product = SMBIOSValue(@"product_name", nil, nil);
        productVersion = SMBIOSValue(@"product_version", nil, nil);
        manufacturer = SMBIOSValue(@"sys_vendor", nil, nil);
    }
    processor = AboutProcessorDescription(soc, core, cores);
    if (processor == nil) {
        processor = AboutCPUInfoModelName(cpuinfo);
    }
    if (serial == nil) {
        serial = AboutUsableSerial(AboutCPUInfoSerial(cpuinfo));
    }
#else
    NSString *fdtModel = IsX86(machine) ? nil : RunTool(@"sysctl", @[@"-n", @"hw.fdt.model"]);
    if (fdtModel) {
        /* FreeBSD and NextBSD on a device tree: hw.model is the core there. */
        product = fdtModel;
        compatible = RunTool(@"sysctl", @[@"-n", @"hw.fdt.compatible"]);
        soc = AboutProcessorFromCompatible(compatible);
        core = AboutCoreFromModel(RunTool(@"sysctl", @[@"-n", @"hw.model"]));
        serial = AboutUsableSerial(RunTool(@"sysctl", @[@"-n", @"hw.fdt.serial-number"]));
    } else {
#ifdef __NetBSD__
        /* Root only, as on Linux: see AboutSerialNumberRootCommand. */
        serial = AboutUsableSerial(SMBIOSValue(nil, @"machdep.dmi.system-serial", nil));
        product = SMBIOSValue(nil, @"machdep.dmi.system-product", nil);
        manufacturer = SMBIOSValue(nil, @"machdep.dmi.system-vendor", nil);
#else
        serial = AboutUsableSerial(SMBIOSValue(nil, @"hw.serialno", @"smbios.system.serial"));
#ifdef __OpenBSD__
        product = SMBIOSValue(nil, @"hw.product", nil);
        manufacturer = SMBIOSValue(nil, @"hw.vendor", nil);
#else
        product = SMBIOSValue(nil, @"hw.smbios.product", @"smbios.system.product");
        manufacturer = SMBIOSValue(nil, @"hw.smbios.maker", @"smbios.system.maker");
#endif
#endif
    }
    processor = AboutProcessorDescription(soc, core, cores);
#ifdef __NetBSD__
    /* hw.model is only the class there, such as "Intel 686-class". */
    if (processor == nil) {
        processor = RunTool(@"sysctl", @[@"-n", @"machdep.cpu_brand"]);
    }
#endif
    if (processor == nil) {
        processor = RunTool(@"sysctl", @[@"-n", @"hw.model"]);
    }
#endif
    /* Device trees have no maker field.  Raspberry Pi keeps its own rule
     * below, whose model names begin with the maker's name. */
    if (![product hasPrefix:@"Raspberry Pi"]) {
        NSString *boardVendor = AboutVendorFromCompatible(compatible);
        if (boardVendor) {
            manufacturer = boardVendor;
            product = AboutModelWithoutVendor(product, boardVendor);
        }
    }
    /* Some firmware puts the marketing name into the version field. */
    if (productVersion == nil) {
        productVersion = product;
    }
    if ([product hasPrefix:@"Raspberry Pi"]) {
        manufacturer = @"Raspberry Pi Ltd";
        if (memory == nil) {
            memory = AboutPiMarketedMemory([[NSProcessInfo processInfo] physicalMemory]);
        }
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
    info[AboutMemoryKey] = memory ?: AboutMemoryDescription(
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
