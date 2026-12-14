/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "ProfileParser.h"

#include <lcms2.h>
#include <wchar.h>

/* One text of the profile in any language.  lcms2's ASCII variant cuts
 * every character down to its low byte, which turned a name with umlauts
 * into bytes that are no UTF-8, so the pane raised an exception adding nil
 * to the dictionary; the wide variant keeps the characters, and those
 * outside the BMP become surrogate pairs. */
static NSString *ProfileInfo(cmsHPROFILE profile, cmsInfoType which)
{
    wchar_t buf[256];
    if (cmsGetProfileInfo(profile, which, "en", "US", buf, sizeof(buf)) == 0) {
        return nil;
    }
    buf[(sizeof(buf) / sizeof(buf[0])) - 1] = 0;

    NSMutableString *text = [NSMutableString string];
    for (size_t i = 0; buf[i] != 0; i++) {
        unsigned long c = (unsigned long)buf[i];
        if (c >= 0x10000 && c <= 0x10FFFF) {
            unichar pair[2];
            c -= 0x10000;
            pair[0] = (unichar)(0xD800 + (c >> 10));
            pair[1] = (unichar)(0xDC00 + (c & 0x3FF));
            [text appendString:[NSString stringWithCharacters:pair length:2]];
        } else if (c < 0x10000) {
            unichar u = (unichar)c;
            [text appendString:[NSString stringWithCharacters:&u length:1]];
        }
    }
    return [text length] > 0 ? text : nil;
}

@implementation ProfileParser

- (NSDictionary *)parseProfileAtPath:(NSString *)path
{
    if (!path || ![path length]) return nil;

    const char *cpath = [path UTF8String];
    cmsHPROFILE hProfile = cmsOpenProfileFromFile(cpath, "r");
    if (!hProfile) return nil;

    NSMutableDictionary *info = [NSMutableDictionary dictionary];

    NSDictionary *keys = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInt:cmsInfoDescription], @"description",
        [NSNumber numberWithInt:cmsInfoCopyright], @"copyright",
        [NSNumber numberWithInt:cmsInfoManufacturer], @"manufacturer",
        [NSNumber numberWithInt:cmsInfoModel], @"model", nil];
    for (NSString *key in keys) {
        NSString *value = ProfileInfo(hProfile, (cmsInfoType)[[keys objectForKey:key] intValue]);
        if (value != nil) {
            [info setObject:value forKey:key];
        }
    }

    int deviceClass = cmsGetDeviceClass(hProfile);
    NSString *classStr = nil;
    switch (deviceClass) {
        case cmsSigDisplayClass:      classStr = PPLocalizedString(@"Display"); break;
        case cmsSigInputClass:        classStr = PPLocalizedString(@"Input"); break;
        case cmsSigOutputClass:       classStr = PPLocalizedString(@"Output"); break;
        case cmsSigLinkClass:         classStr = @"DeviceLink"; break;
        case cmsSigAbstractClass:     classStr = PPLocalizedString(@"Abstract"); break;
        case cmsSigColorSpaceClass:   classStr = @"ColorSpace"; break;
        case cmsSigNamedColorClass:   classStr = @"NamedColor"; break;
        default:                      classStr = PPLocalizedString(@"Unknown"); break;
    }
    [info setObject:classStr forKey:@"deviceClass"];

    BOOL hasVCGT = cmsIsTag(hProfile, cmsSigVcgtTag);
    [info setObject:[NSNumber numberWithBool:hasVCGT] forKey:@"hasVCGT"];

    cmsCloseProfile(hProfile);

    return info;
}

@end
