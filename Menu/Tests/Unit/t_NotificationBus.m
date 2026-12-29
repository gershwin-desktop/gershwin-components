/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_NotificationBus.m - the notification server's D-Bus side on a
 * dbus-daemon of the test's own: it answers, it sends a signal from the main
 * thread out at once (its thread sleeps until there is something to do
 * instead of polling), and a stop is quick and gives up the name.  Headless;
 * says SKIP when there is no dbus-daemon. */

#import <Foundation/Foundation.h>
#import <dbus/dbus.h>
#include <stdio.h>
#include <string.h>
#import "Testing.h"
#import "NotificationBus.h"
#import "NotificationCenter.h"

static NSTask *privateBus;

static void StopPrivateBus(void)
{
    if (privateBus != nil && [privateBus isRunning]) {
        [privateBus terminate];
        [privateBus waitUntilExit];
    }
}

/* Where dbus-daemon is: /usr/bin on Linux, /usr/local/bin on the BSDs. */
static NSString *DBusDaemonPath(void)
{
    NSString *searchPath = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    NSMutableArray *dirs = [NSMutableArray arrayWithArray:[searchPath componentsSeparatedByString:@":"]];
    [dirs addObjectsFromArray:[NSArray arrayWithObjects:@"/usr/local/bin", @"/usr/bin", @"/bin", nil]];
    for (NSString *dir in dirs) {
        if ([dir length] == 0) {
            continue;
        }
        NSString *candidate = [dir stringByAppendingPathComponent:@"dbus-daemon"];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
            return candidate;
        }
    }
    return nil;
}

/* Starts a dbus-daemon and makes it the session bus of this process. */
static BOOL StartPrivateBus(void)
{
    NSString *daemon = DBusDaemonPath();
    if (daemon == nil) {
        return NO;
    }
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:daemon];
    [task setArguments:[NSArray arrayWithObjects:@"--session", @"--print-address", @"--nofork", nil]];
    NSPipe *out = [NSPipe pipe];
    [task setStandardOutput:out];
    [task setStandardError:[NSPipe pipe]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        [task release];
        return NO;
    }
    NSMutableData *address = [NSMutableData data];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5.0];
    while ([deadline timeIntervalSinceNow] > 0
           && memchr([address bytes], '\n', [address length]) == NULL) {
        NSData *chunk = [[out fileHandleForReading] availableData];
        if ([chunk length] == 0 && ![task isRunning]) {
            break;
        }
        [address appendData:chunk];
    }
    NSString *line = [[[NSString alloc] initWithData:address encoding:NSUTF8StringEncoding] autorelease];
    line = [[[line componentsSeparatedByString:@"\n"] objectAtIndex:0]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([line length] == 0) {
        [task terminate];
        [task release];
        return NO;
    }
    setenv("DBUS_SESSION_BUS_ADDRESS", [line UTF8String], 1);
    privateBus = task;
    return YES;
}

/* Waits on the client connection for a NotificationClosed signal and
   answers how long it took, or -1. */
static double SecondsUntilClosedSignal(DBusConnection *client, NSDate *since)
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
    while ([deadline timeIntervalSinceNow] > 0) {
        dbus_connection_read_write(client, 10);
        DBusMessage *message;
        while ((message = dbus_connection_pop_message(client)) != NULL) {
            BOOL closed = dbus_message_is_signal(message, "org.freedesktop.Notifications",
                                                 "NotificationClosed");
            dbus_message_unref(message);
            if (closed) {
                return -[since timeIntervalSinceNow];
            }
        }
    }
    return -1;
}

static BOOL NameHasOwner(DBusConnection *client, const char *name)
{
    DBusMessage *question = dbus_message_new_method_call("org.freedesktop.DBus", "/org/freedesktop/DBus",
                                                         "org.freedesktop.DBus", "NameHasOwner");
    dbus_message_append_args(question, DBUS_TYPE_STRING, &name, DBUS_TYPE_INVALID);
    DBusMessage *answer = dbus_connection_send_with_reply_and_block(client, question, 2000, NULL);
    dbus_message_unref(question);
    dbus_bool_t owned = FALSE;
    if (answer != NULL) {
        dbus_message_get_args(answer, NULL, DBUS_TYPE_BOOLEAN, &owned, DBUS_TYPE_INVALID);
        dbus_message_unref(answer);
    }
    return owned ? YES : NO;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    if (!StartPrivateBus()) {
        /* At the start of a line, where Tests/run-unit.sh looks for it. */
        printf("SKIP: no dbus-daemon for the notification bus test\n");
        [arp release];
        return 0;
    }

    GWNotificationCenter *center = [[GWNotificationCenter alloc] init];
    GWNotificationBus *bus = [[GWNotificationBus alloc] initWithCenter:center];
    NSString *problem = nil;
    PASS([bus start:&problem], "the server takes org.freedesktop.Notifications on a free bus");

    DBusConnection *client = dbus_bus_get_private(DBUS_BUS_SESSION, NULL);
    PASS(client != NULL, "a client connects");
    if (client == NULL) {
        StopPrivateBus();
        [arp release];
        return 0;
    }
    dbus_bus_add_match(client, "type='signal',interface='org.freedesktop.Notifications'", NULL);
    dbus_connection_flush(client);

    DBusMessage *question = dbus_message_new_method_call("org.freedesktop.Notifications",
                                                         "/org/freedesktop/Notifications",
                                                         "org.freedesktop.Notifications",
                                                         "GetServerInformation");
    DBusMessage *answer = dbus_connection_send_with_reply_and_block(client, question, 2000, NULL);
    dbus_message_unref(question);
    PASS(answer != NULL, "the server answers GetServerInformation");
    if (answer != NULL) {
        dbus_message_unref(answer);
    }

    /* A thread that looked at its connection only five times a second
       would hold a signal sent from the main thread up to 200 ms; five in
       a row all getting out quickly does not happen by chance. */
    double slowest = 0;
    BOOL allArrived = YES;
    for (int i = 0; i < 5; i++) {
        [NSThread sleepForTimeInterval:0.03];
        NSDate *sent = [NSDate date];
        [bus sendClosedForIdentifier:(uint32_t)(i + 1) reason:3];
        double seconds = SecondsUntilClosedSignal(client, sent);
        if (seconds < 0) {
            allArrived = NO;
        } else if (seconds > slowest) {
            slowest = seconds;
        }
    }
    PASS(allArrived, "every NotificationClosed sent from the main thread arrives");
    PASS(slowest < 0.1, "a signal from the main thread is sent out at once (slowest %.0f ms)", slowest * 1000);

    NSDate *stopping = [NSDate date];
    [bus stop];
    double stopSeconds = -[stopping timeIntervalSinceNow];
    PASS(stopSeconds < 0.5, "stop returns quickly (%.0f ms)", stopSeconds * 1000);
    PASS(!NameHasOwner(client, "org.freedesktop.Notifications"), "after stop the name is free again");

    dbus_connection_close(client);
    dbus_connection_unref(client);
    [bus release];
    [center release];
    StopPrivateBus();
    [arp release];
    return 0;
}
