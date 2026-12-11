/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NextBSDBluetoothOutputParser.h"
#import "BluetoothCommand.h"

/* "key:   value" -> key and value, both trimmed; NO for other lines. */
static BOOL splitKeyValue(NSString *line, NSString **key, NSString **value)
{
    NSRange colon = [line rangeOfString:@":"];
    if (colon.location == NSNotFound || colon.location == 0) {
        return NO;
    }
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    *key = [[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:spaces];
    *value = [[line substringFromIndex:NSMaxRange(colon)] stringByTrimmingCharactersInSet:spaces];
    return [*key length] > 0;
}

static NSString *nameOrNil(NSString *name)
{
    if ([name length] == 0 || [name isEqualToString:@"-"]) {
        return nil;
    }
    return name;
}

@implementation NextBSDBluetoothOutputParser

+ (NSDictionary *)batteriesFromStatusOutput:(NSString *)text
{
    NSMutableDictionary *batteries = [NSMutableDictionary dictionary];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        /* "connected:     <name> <address> (<profiles>), battery 80%" */
        if (![line hasPrefix:@"connected:"]) {
            continue;
        }
        NSRange battery = [line rangeOfString:@"), battery " options:NSBackwardsSearch];
        NSRange open = [line rangeOfString:@" (" options:NSBackwardsSearch];
        if (battery.location == NSNotFound || open.location == NSNotFound
            || open.location > battery.location) {
            continue;
        }
        NSString *before = [line substringToIndex:open.location];
        NSRange space = [before rangeOfString:@" " options:NSBackwardsSearch];
        if (space.location == NSNotFound) {
            continue;
        }
        NSString *address = [before substringFromIndex:NSMaxRange(space)];
        NSInteger percent = [[line substringFromIndex:NSMaxRange(battery)] integerValue];
        if ([address length] >= 17 && percent >= 0 && percent <= 100) {
            [batteries setObject:[NSNumber numberWithInteger:percent] forKey:address];
        }
    }
    return batteries;
}

+ (BluetoothAdapterState *)adapterStateFromStatusOutput:(NSString *)text
{
    BluetoothAdapterState *state = nil;
    BOOL inController = NO;
    BOOL sawPowered = NO;
    NSString *controllerState = nil;

    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *key = nil;
        NSString *value = nil;
        if (!splitKeyValue(line, &key, &value)) {
            continue;
        }
        BOOL indented = [line hasPrefix:@" "];
        if (!indented) {
            if ([key isEqualToString:@"controller"]) {
                if (state != nil) {
                    /* bluetooth(8) acts on the first controller when no
                       node is named, and so does the pane. */
                    break;
                }
                state = [[[BluetoothAdapterState alloc] init] autorelease];
                inController = YES;
            } else {
                inController = NO;
            }
            continue;
        }
        if (!inController) {
            continue;
        }
        if ([key isEqualToString:@"state"]) {
            controllerState = value;
        } else if ([key isEqualToString:@"address"]) {
            [state setAddress:value];
        } else if ([key isEqualToString:@"name"]) {
            [state setName:value];
        } else if ([key isEqualToString:@"powered"]) {
            sawPowered = YES;
            [state setPowered:[value hasPrefix:@"on"]];
        } else if ([key isEqualToString:@"discoverable"]) {
            [state setDiscoverable:[value hasPrefix:@"on"]];
        }
    }
    if (state == nil) {
        return nil;
    }

    /* The flags are only printed once the controller answers; until then
       its state is all there is. */
    if (!sawPowered) {
        [state setPowered:[controllerState isEqualToString:@"on"]];
    }
    if ([controllerState isEqualToString:@"loading firmware"]) {
        [state setNote:@"The Bluetooth controller is loading its firmware..."];
    } else if ([controllerState isEqualToString:@"arrived"]
               || [controllerState isEqualToString:@"initializing"]) {
        [state setNote:@"The Bluetooth controller is starting..."];
    } else if ([controllerState isEqualToString:@"error"]) {
        [state setNote:@"The Bluetooth controller failed to start."];
    }
    if ([state note] != nil) {
        [state setPowered:NO];
        [state setDiscoverable:NO];
    }
    return state;
}

+ (NSArray *)rowsFromTableOutput:(NSData *)output
{
    NSMutableArray *rows = [NSMutableArray array];
    const char *bytes = [output bytes];
    NSUInteger length = [output length];
    NSMutableArray *names = nil;
    NSMutableArray *starts = nil;

    NSUInteger lineStart = 0;
    while (lineStart < length) {
        NSUInteger lineEnd = lineStart;
        while (lineEnd < length && bytes[lineEnd] != '\n') {
            lineEnd++;
        }
        const char *line = bytes + lineStart;
        NSUInteger lineLength = lineEnd - lineStart;
        lineStart = lineEnd + 1;
        if (lineLength == 0) {
            continue;
        }

        if (names == nil) {
            /* Columns start where the header's words start; the rows are
               padded to the same byte offsets. */
            if (lineLength < 7 || strncmp(line, "ADDRESS", 7) != 0) {
                continue;
            }
            names = [NSMutableArray array];
            starts = [NSMutableArray array];
            for (NSUInteger i = 0; i < lineLength; i++) {
                if (line[i] != ' ' && (i == 0 || line[i - 1] == ' ')) {
                    NSUInteger end = i;
                    while (end < lineLength && line[end] != ' ') {
                        end++;
                    }
                    [starts addObject:[NSNumber numberWithUnsignedInteger:i]];
                    [names addObject:[[[NSString alloc] initWithBytes:line + i
                                                               length:end - i
                                                             encoding:NSASCIIStringEncoding] autorelease]];
                    i = end;
                }
            }
            continue;
        }

        NSMutableDictionary *row = [NSMutableDictionary dictionary];
        NSUInteger count = [starts count];
        for (NSUInteger c = 0; c < count; c++) {
            NSUInteger from = [[starts objectAtIndex:c] unsignedIntegerValue];
            NSUInteger to = (c + 1 < count) ? [[starts objectAtIndex:c + 1] unsignedIntegerValue] : lineLength;
            if (to > lineLength) {
                to = lineLength;
            }
            NSString *field = @"";
            /* A field that reaches the separator filled its column, so the
               tool may have cut it there. */
            if (c + 1 < count && to == [[starts objectAtIndex:c + 1] unsignedIntegerValue]
                && to >= 2 && to - 2 >= from && line[to - 2] != ' ') {
                [row setObject:@"yes" forKey:[[names objectAtIndex:c] stringByAppendingString:@" filled"]];
            }
            if (from < to) {
                field = [BluetoothCommand stringFromData:[NSData dataWithBytes:line + from length:to - from]];
                field = [field stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            }
            [row setObject:field forKey:[names objectAtIndex:c]];
        }
        if ([[row objectForKey:@"ADDRESS"] length] > 0) {
            [rows addObject:row];
        }
    }
    return rows;
}

+ (NSArray *)devicesFromListOutput:(NSData *)output
{
    NSMutableArray *devices = [NSMutableArray array];
    for (NSDictionary *row in [self rowsFromTableOutput:output]) {
        BluetoothDevice *device = [[[BluetoothDevice alloc] init] autorelease];
        [device setAddress:[row objectForKey:@"ADDRESS"]];
        [device setName:nameOrNil([row objectForKey:@"NAME"])];
        [device setNameTruncated:[device name] != nil && [row objectForKey:@"NAME filled"] != nil];
        unsigned int cod = 0;
        [[NSScanner scannerWithString:[row objectForKey:@"CLASS"] ?: @""] scanHexInt:&cod];
        [device setKind:BluetoothKindName(cod, 0)];
        [device setPaired:YES];
        [device setConnected:[[row objectForKey:@"STATE"] isEqualToString:@"connected"]];
        [device setTrusted:[[row objectForKey:@"AUTO"] isEqualToString:@"yes"]];
        [device setProfiles:nameOrNil([row objectForKey:@"PROFILES"])];
        [devices addObject:device];
    }
    return devices;
}

+ (NSArray *)devicesFromScanOutput:(NSData *)output
{
    NSMutableArray *devices = [NSMutableArray array];
    for (NSDictionary *row in [self rowsFromTableOutput:output]) {
        BluetoothDevice *device = [[[BluetoothDevice alloc] init] autorelease];
        [device setAddress:[row objectForKey:@"ADDRESS"]];
        [device setName:nameOrNil([row objectForKey:@"NAME"])];
        [device setNameTruncated:[device name] != nil && [row objectForKey:@"NAME filled"] != nil];
        [device setKind:[self kindFromToolKind:[row objectForKey:@"CLASS"]]];
        [device setPaired:[[row objectForKey:@"PAIRED"] isEqualToString:@"yes"]];
        [devices addObject:device];
    }
    return devices;
}

+ (void)applyDeviceOutput:(NSString *)text toDevice:(BluetoothDevice *)device
{
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *key = nil;
        NSString *value = nil;
        if (![line hasPrefix:@" "] || !splitKeyValue(line, &key, &value)) {
            continue;
        }
        if ([key isEqualToString:@"name"]) {
            /* "list" cuts names to its column; this one is whole. */
            if (nameOrNil(value) != nil) {
                [device setName:value];
                [device setNameTruncated:NO];
            }
        } else if ([key isEqualToString:@"class"]) {
            unsigned int cod = 0;
            [[NSScanner scannerWithString:value] scanHexInt:&cod];
            NSString *kind = BluetoothKindName(cod, 0);
            if (kind != nil) {
                [device setKind:kind];
            }
        } else if ([key isEqualToString:@"paired"]) {
            [device setPaired:[value isEqualToString:@"yes"]];
        } else if ([key isEqualToString:@"state"]) {
            [device setConnected:[value isEqualToString:@"connected"]];
        } else if ([key isEqualToString:@"profiles"]) {
            [device setProfiles:nameOrNil(value)];
        } else if ([key isEqualToString:@"battery"]) {
            /* "80% (hands-free)": a headset's own report or the LE
               Battery Service, the percentage either way. */
            NSInteger percent = [value integerValue];
            if ([value hasSuffix:@")"] && percent >= 0 && percent <= 100) {
                [device setBatteryPercent:percent];
            }
        }
    }
}

+ (NSDictionary *)fieldsOfPromptLine:(NSString *)text
{
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    NSString *line = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    /* Only the last line: anything printed before it is not the prompt. */
    line = [[line componentsSeparatedByString:@"\n"] lastObject];
    for (NSString *word in [line componentsSeparatedByString:@" "]) {
        NSRange eq = [word rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) {
            continue;
        }
        [fields setObject:[word substringFromIndex:NSMaxRange(eq)]
                   forKey:[word substringToIndex:eq.location]];
    }
    return fields;
}

+ (BluetoothPairingStep *)pairingStepFromPromptLine:(NSString *)text
{
    NSDictionary *fields = [self fieldsOfPromptLine:text];
    NSString *method = [fields objectForKey:@"method"];
    if ([fields objectForKey:@"address"] == nil || method == nil) {
        return nil;
    }
    BluetoothPairingStep *step = [BluetoothPairingStep stepWithState:BluetoothPairingNeedsAnswer];
    if ([method isEqualToString:@"numeric-comparison"]) {
        [step setMethod:BluetoothPairingMethodNumericComparison];
    } else if ([method isEqualToString:@"passkey-entry"]) {
        [step setMethod:BluetoothPairingMethodPasskeyEntry];
    } else if ([method isEqualToString:@"passkey-display"]) {
        /* The user types the passkey on the device; the daemon goes on by
           itself, so nothing is answered here. */
        [step setMethod:BluetoothPairingMethodPasskeyDisplay];
        [step setState:BluetoothPairingWaitingForDevice];
    } else if ([method isEqualToString:@"pin"]) {
        [step setMethod:BluetoothPairingMethodPIN];
    } else {
        return nil;
    }
    NSString *passkey = [fields objectForKey:@"passkey"];
    if ([passkey length] > 0) {
        [step setPasskey:passkey];
    } else if ([step method] == BluetoothPairingMethodNumericComparison
               || [step method] == BluetoothPairingMethodPasskeyDisplay) {
        /* Without the number there is nothing to show the user. */
        return nil;
    }
    [step setAnswerTimeout:[[fields objectForKey:@"expires"] doubleValue]];
    return step;
}

+ (BOOL)errorOutputMeansServiceDown:(NSString *)text
{
    return [text rangeOfString:@"cannot reach org.nextbsd.bluetooth"].location != NSNotFound
        || [text rangeOfString:@"is bluetoothd running"].location != NSNotFound
        || [text rangeOfString:@": RPC failed"].location != NSNotFound;
}

+ (NSString *)messageFromErrorOutput:(NSString *)text
{
    NSString *line = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    line = [[line componentsSeparatedByString:@"\n"] lastObject];
    if ([line hasPrefix:@"bluetooth: "]) {
        line = [line substringFromIndex:11];
    }
    if ([self errorOutputMeansServiceDown:text]) {
        return @"The Bluetooth service is not running";
    }
    /* "pair: pairing rejected": the verb is what the user just did. */
    NSRange colon = [line rangeOfString:@": "];
    if (colon.location != NSNotFound
        && [[line substringToIndex:colon.location] rangeOfString:@" "].location == NSNotFound) {
        line = [line substringFromIndex:NSMaxRange(colon)];
    }
    if ([line length] == 0) {
        return nil;
    }
    return [[[line substringToIndex:1] uppercaseString] stringByAppendingString:[line substringFromIndex:1]];
}

+ (NSString *)kindFromToolKind:(NSString *)kind
{
    if (nameOrNil(kind) == nil) {
        return nil;
    }
    if ([kind isEqualToString:@"hifi audio"]) {
        return @"Hi-Fi Audio";
    }
    if ([kind isEqualToString:@"keyboard+mouse"]) {
        return @"Keyboard and Mouse";
    }
    if ([kind isEqualToString:@"hands-free"]) {
        return @"Hands-Free";
    }
    return [[[kind substringToIndex:1] uppercaseString] stringByAppendingString:[kind substringFromIndex:1]];
}

@end
