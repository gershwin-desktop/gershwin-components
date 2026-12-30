/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ModifierKeySettings.h"

static NSString *const kNoKey = @"NoSymbol";

static NSDictionary *Choice(NSString *title, NSString *keysym)
{
    return @{@"title": title, @"keysym": keysym};
}

NSArray *ModifierKeyChoices(void)
{
    return @[
        Choice(@"None", kNoKey),
        Choice(@"Left Control", @"Control_L"),
        Choice(@"Right Control", @"Control_R"),
        Choice(@"Left Alt", @"Alt_L"),
        Choice(@"Right Alt", @"Alt_R"),
        Choice(@"AltGr", @"ISO_Level3_Shift"),
        Choice(@"Left Super", @"Super_L"),
        Choice(@"Right Super", @"Super_R"),
        Choice(@"Left Meta", @"Meta_L"),
        Choice(@"Right Meta", @"Meta_R"),
        Choice(@"Left Hyper", @"Hyper_L"),
        Choice(@"Right Hyper", @"Hyper_R"),
        Choice(@"Mode Switch", @"Mode_switch"),
        Choice(@"Multi-Key", @"Multi_key"),
    ];
}

NSString *ModifierKeyInEffect(NSString *defaultName, NSString *stored)
{
    if (stored != nil) {
        return [stored length] > 0 ? stored : kNoKey;
    }
    /* Keep in step with initialize_keyboard() in the back end's
       XGServerEvent.m; what is not listed there has no key. */
    NSString *builtIn = [@{
        @"GSFirstControlKey": @"Control_L",
        @"GSSecondControlKey": @"Control_R",
        @"GSFirstCommandKey": @"Alt_L",
        @"GSFirstAlternateKey": @"Alt_R",
    } objectForKey:defaultName];
    return builtIn != nil ? builtIn : kNoKey;
}

NSDictionary *ModifierKeyDomain(NSDictionary *domain, NSString *defaultName, NSString *keysym)
{
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:domain];
    [result setObject:keysym forKey:defaultName];
    return result;
}
