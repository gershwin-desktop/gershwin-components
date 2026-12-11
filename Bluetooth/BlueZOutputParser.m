/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BlueZOutputParser.h"
#include <ctype.h>

static BOOL isYes(NSString *value)
{
    return [value length] > 0
        && [value rangeOfString:@"yes" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

/* "AA:BB:CC:DD:EE:FF": BlueZ always prints addresses this way. */
static BOOL looksLikeAddress(NSString *s)
{
    if ([s length] != 17) {
        return NO;
    }
    for (NSUInteger i = 0; i < 17; i++) {
        unichar c = [s characterAtIndex:i];
        if (i % 3 == 2) {
            if (c != ':') {
                return NO;
            }
        } else if (c > 0x7f || !isxdigit((int)c)) {
            return NO;
        }
    }
    return YES;
}

static unsigned int scanHex(NSString *value)
{
    unsigned int number = 0;
    NSScanner *scanner = [NSScanner scannerWithString:value ?: @""];
    if (![scanner scanHexInt:&number]) {
        return 0;
    }
    return number;
}

@implementation BlueZOutputParser

+ (NSString *)stringByRemovingTerminalEscapes:(NSString *)text
{
    if (text == nil) {
        return @"";
    }
    NSMutableString *clean = [NSMutableString stringWithCapacity:[text length]];
    NSUInteger length = [text length];
    NSUInteger i = 0;
    while (i < length) {
        unichar c = [text characterAtIndex:i];
        if (c == 0x1b && i + 1 < length && [text characterAtIndex:i + 1] == '[') {
            /* A CSI sequence runs to its final byte, a letter or one of
               the few symbols in 0x40-0x7e. */
            i += 2;
            while (i < length) {
                unichar f = [text characterAtIndex:i];
                i++;
                if (f >= 0x40 && f <= 0x7e) {
                    break;
                }
            }
            continue;
        }
        /* Redrawing the prompt uses carriage returns and the odd lone
           control byte; none of them is part of a line. */
        if (c == '\r' || c == 0x01 || c == 0x02) {
            i++;
            continue;
        }
        [clean appendFormat:@"%C", c];
        i++;
    }
    return clean;
}

+ (BluetoothAdapterState *)adapterStateFromShowOutput:(NSString *)text
{
    NSString *clean = [self stringByRemovingTerminalEscapes:text];
    BluetoothAdapterState *state = nil;
    for (NSString *line in [clean componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed hasPrefix:@"Controller "]) {
            if (state != nil) {
                /* Only the default controller, the first one, is shown. */
                break;
            }
            state = [[[BluetoothAdapterState alloc] init] autorelease];
            NSArray *words = [trimmed componentsSeparatedByString:@" "];
            if ([words count] > 1) {
                [state setAddress:[words objectAtIndex:1]];
            }
            continue;
        }
        if (state == nil) {
            continue;
        }
        if ([trimmed hasPrefix:@"Powered:"]) {
            [state setPowered:isYes([trimmed substringFromIndex:8])];
        } else if ([trimmed hasPrefix:@"Discoverable:"]) {
            [state setDiscoverable:isYes([trimmed substringFromIndex:13])];
        } else if ([trimmed hasPrefix:@"Name:"]) {
            [state setName:[[trimmed substringFromIndex:5] stringByTrimmingCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]]];
        }
    }
    return state;
}

+ (NSArray *)devicesFromDeviceLines:(NSString *)text
{
    NSString *clean = [self stringByRemovingTerminalEscapes:text];
    NSMutableArray *devices = [NSMutableArray array];
    NSMutableDictionary *byAddress = [NSMutableDictionary dictionary];
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    for (NSString *line in [clean componentsSeparatedByString:@"\n"]) {
        /* Property changes and removals name a device that is already
           listed, or one that is gone. */
        if ([line rangeOfString:@"[CHG]"].location != NSNotFound
            || [line rangeOfString:@"[DEL]"].location != NSNotFound) {
            continue;
        }
        NSRange tag = [line rangeOfString:@"Device "];
        if (tag.location == NSNotFound) {
            continue;
        }
        NSString *rest = [line substringFromIndex:NSMaxRange(tag)];
        NSRange space = [rest rangeOfString:@" "];
        NSString *address = space.location == NSNotFound ? rest : [rest substringToIndex:space.location];
        address = [address stringByTrimmingCharactersInSet:spaces];
        if (!looksLikeAddress(address)) {
            continue;
        }
        NSString *name = nil;
        if (space.location != NSNotFound) {
            name = [[rest substringFromIndex:NSMaxRange(space)] stringByTrimmingCharactersInSet:spaces];
        }
        /* BlueZ names a device it has no name for after its address. */
        if ([name length] == 0
            || [[name stringByReplacingOccurrencesOfString:@"-" withString:@":"] isEqualToString:address]) {
            name = nil;
        }
        BluetoothDevice *device = [byAddress objectForKey:address];
        if (device == nil) {
            device = [[[BluetoothDevice alloc] init] autorelease];
            [device setAddress:address];
            [byAddress setObject:device forKey:address];
            [devices addObject:device];
        }
        if (name != nil) {
            [device setName:name];
        }
    }
    return devices;
}

+ (NSDictionary *)propertiesFromInfoOutput:(NSString *)text
{
    NSString *clean = [self stringByRemovingTerminalEscapes:text];
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    for (NSString *line in [clean componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:spaces];
        NSRange colon = [trimmed rangeOfString:@": "];
        if (colon.location == NSNotFound || colon.location == 0) {
            continue;
        }
        NSString *key = [trimmed substringToIndex:colon.location];
        NSString *value = [[trimmed substringFromIndex:NSMaxRange(colon)]
                           stringByTrimmingCharactersInSet:spaces];
        /* UUID lines repeat their key; the first of each key is enough. */
        if ([info objectForKey:key] == nil) {
            [info setObject:value forKey:key];
        }
    }
    return info;
}

+ (void)applyInfoProperties:(NSDictionary *)properties toDevice:(BluetoothDevice *)device
{
    NSString *name = [properties objectForKey:@"Name"];
    if ([name length] > 0) {
        [device setName:name];
    }
    [device setPaired:isYes([properties objectForKey:@"Paired"])
                      || isYes([properties objectForKey:@"Bonded"])];
    [device setConnected:isYes([properties objectForKey:@"Connected"])];
    [device setTrusted:isYes([properties objectForKey:@"Trusted"])];
    uint32_t cod = scanHex([properties objectForKey:@"Class"]);
    uint16_t appearance = (uint16_t)scanHex([properties objectForKey:@"Appearance"]);
    NSString *kind = BluetoothKindName(cod, appearance);
    if (kind != nil) {
        [device setKind:kind];
    }
    /* "0x64 (100)": the decimal is in parentheses; older BlueZ prints only
       the hexadecimal. */
    NSString *battery = [properties objectForKey:@"Battery Percentage"];
    if ([battery length] > 0) {
        NSRange open = [battery rangeOfString:@"("];
        NSInteger percent = open.location != NSNotFound
            ? [[battery substringFromIndex:NSMaxRange(open)] integerValue]
            : (NSInteger)scanHex(battery);
        if (percent >= 0 && percent <= 100) {
            [device setBatteryPercent:percent];
        }
    }
}

/* The number after "label" up to the end of the digits, nil if none. */
static NSString *digitsAfter(NSString *line, NSString *label)
{
    NSRange r = [line rangeOfString:label];
    if (r.location == NSNotFound) {
        return nil;
    }
    NSScanner *scanner = [NSScanner scannerWithString:[line substringFromIndex:NSMaxRange(r)]];
    NSString *digits = nil;
    [scanner scanCharactersFromSet:[NSCharacterSet decimalDigitCharacterSet] intoString:&digits];
    return digits;
}

+ (NSString *)messageForBlueZError:(NSString *)error
{
    /* org.bluez.Error.<Name> [description] */
    NSString *name = [[error componentsSeparatedByString:@" "] objectAtIndex:0];
    if ([name hasPrefix:@"org.bluez.Error."]) {
        name = [name substringFromIndex:16];
    }
    NSDictionary *messages = [NSDictionary dictionaryWithObjectsAndKeys:
        @"The device refused the pairing", @"AuthenticationRejected",
        @"Pairing cancelled", @"AuthenticationCanceled",
        @"Pairing failed: the codes did not match", @"AuthenticationFailed",
        @"Pairing timed out", @"AuthenticationTimeout",
        @"The device could not be reached", @"ConnectionAttemptFailed",
        @"The device could not be reached", @"PageTimeout",
        @"Bluetooth is busy; try again", @"InProgress",
        @"The device is not available; scan again", @"DoesNotExist",
        nil];
    return [messages objectForKey:name] ?: @"Pairing failed";
}

+ (BluetoothPairingStep *)pairingStepFromSessionLine:(NSString *)line device:(NSString *)address
{
    BluetoothPairingStep *step = nil;
    NSString *digits = nil;

    if ([line rangeOfString:@"Pairing successful"].location != NSNotFound
        || ([line rangeOfString:[NSString stringWithFormat:@"[CHG] Device %@ Paired: yes", address]].location
            != NSNotFound)) {
        return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
    }
    NSRange failed = [line rangeOfString:@"Failed to pair: "];
    if (failed.location != NSNotFound) {
        NSString *error = [line substringFromIndex:NSMaxRange(failed)];
        /* Paired before, which is what was asked. */
        if ([error hasPrefix:@"org.bluez.Error.AlreadyExists"]) {
            return [BluetoothPairingStep stepWithState:BluetoothPairingSucceeded];
        }
        return [BluetoothPairingStep failureWithMessage:[self messageForBlueZError:error]];
    }
    if ([line rangeOfString:[NSString stringWithFormat:@"Device %@ not available", address]].location
        != NSNotFound) {
        return [BluetoothPairingStep failureWithMessage:@"The device is not available; scan again"];
    }

    /* "[agent] Confirm passkey 042917 (yes/no): " */
    if ((digits = digitsAfter(line, @"Confirm passkey ")) != nil && [line hasSuffix:@"(yes/no):"]) {
        step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
        [step setMethod:BluetoothPairingMethodNumericComparison];
        [step setPasskey:digits];
        return step;
    }
    if ([line rangeOfString:@"Enter PIN code:"].location != NSNotFound) {
        step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
        [step setMethod:BluetoothPairingMethodPIN];
        return step;
    }
    if ([line rangeOfString:@"Enter passkey"].location != NSNotFound) {
        step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
        [step setMethod:BluetoothPairingMethodPasskeyEntry];
        return step;
    }
    /* "[agent] Accept pairing (yes/no): " */
    if ([line rangeOfString:@"Accept pairing (yes/no):"].location != NSNotFound) {
        step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
        [step setMethod:BluetoothPairingMethodAuthorization];
        return step;
    }
    /* "[agent] Authorize service 0000110d-... (yes/no): " */
    NSRange authorize = [line rangeOfString:@"Authorize service "];
    if (authorize.location != NSNotFound && [line hasSuffix:@"(yes/no):"]) {
        step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
        [step setMethod:BluetoothPairingMethodAuthorization];
        NSString *rest = [line substringFromIndex:NSMaxRange(authorize)];
        NSString *uuid = [[rest componentsSeparatedByString:@" "] objectAtIndex:0];
        if ([uuid length] > 0 && ![uuid hasPrefix:@"("]) {
            [step setService:uuid];
        }
        return step;
    }
    /* "[agent] Passkey: 123456", printed again as keys are typed on the
       device; "[agent] PIN code: 0000" for a legacy keyboard. */
    if ((digits = digitsAfter(line, @"[agent] Passkey: ")) != nil && [digits length] > 0) {
        step = [BluetoothPairingStep stepWithState:BluetoothPairingWaitingForDevice];
        [step setMethod:BluetoothPairingMethodPasskeyDisplay];
        [step setPasskey:digits];
        return step;
    }
    NSRange pin = [line rangeOfString:@"[agent] PIN code: "];
    if (pin.location != NSNotFound) {
        NSString *code = [[line substringFromIndex:NSMaxRange(pin)] stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceCharacterSet]];
        if ([code length] > 0) {
            step = [BluetoothPairingStep stepWithState:BluetoothPairingWaitingForDevice];
            [step setMethod:BluetoothPairingMethodPasskeyDisplay];
            [step setPasskey:code];
            return step;
        }
    }
    return nil;
}

@end
