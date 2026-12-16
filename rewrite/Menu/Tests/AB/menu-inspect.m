/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Prints what the running Menu's inspector answers, as JSON, for the A/B
 * scripts:
 *
 *   menu-inspect snapshot          what the bar shows now
 *   menu-inspect events [INDEX]    the events since INDEX (default 0)
 *   menu-inspect now               this machine's monotonic milliseconds,
 *                                  the clock the events carry
 *
 * Talks to the inspector of the Menu on $DISPLAY (Menu started with
 * -MenuInspectorEnabled YES).  Exits 2 when no inspector answers. */

#import <Foundation/Foundation.h>

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

@protocol MenuInspecting
- (bycopy NSDictionary *)snapshot;
- (bycopy NSDictionary *)eventsSince:(unsigned long)index;
@end

static NSString *ServiceName(void)
{
    NSMutableString *name =
        [NSMutableString stringWithString:@"io.github.gershwin-desktop.MenuInspector"];
    const char *display = getenv("DISPLAY");
    if (display != NULL) {
        NSMutableString *suffix = [NSMutableString string];
        for (const char *c = display; *c != '\0'; c++) {
            if (isalnum((unsigned char)*c)) {
                [suffix appendFormat:@"%c", *c];
            }
        }
        if ([suffix length] > 0) {
            [name appendFormat:@".%@", suffix];
        }
    }
    return name;
}

static int PrintJSON(id object)
{
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:&error];
    if (data == nil) {
        fprintf(stderr, "menu-inspect: %s\n", [[error description] UTF8String]);
        return 1;
    }
    fwrite([data bytes], 1, [data length], stdout);
    fputc('\n', stdout);
    return 0;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSString *command = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"snapshot";
        if ([command isEqualToString:@"now"]) {
            struct timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            printf("%.3f\n", (double)now.tv_sec * 1000.0 + (double)now.tv_nsec / 1.0e6);
            return 0;
        }
        id proxy = [NSConnection rootProxyForConnectionWithRegisteredName:ServiceName()
                                                                     host:nil
                                                          usingNameServer:[NSMessagePortNameServer sharedInstance]];
        if (proxy == nil) {
            fprintf(stderr, "menu-inspect: no inspector answers as %s\n", [ServiceName() UTF8String]);
            return 2;
        }
        [proxy setProtocolForProxy:@protocol(MenuInspecting)];
        id<MenuInspecting> inspector = (id<MenuInspecting>)proxy;
        if ([command isEqualToString:@"snapshot"]) {
            return PrintJSON([inspector snapshot]);
        }
        if ([command isEqualToString:@"events"]) {
            unsigned long since = argc > 2 ? strtoul(argv[2], NULL, 10) : 0;
            return PrintJSON([inspector eventsSince:since]);
        }
        fprintf(stderr, "usage: menu-inspect snapshot | events [INDEX] | now\n");
        return 64;
    }
}
