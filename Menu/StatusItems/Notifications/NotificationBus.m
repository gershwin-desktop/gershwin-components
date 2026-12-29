/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationBus.h"

#import <AppKit/AppKit.h>
#import <dbus/dbus.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/select.h>
#include <unistd.h>

#import "NotificationCenter.h"

static const char *kServiceName = "org.freedesktop.Notifications";
static const char *kObjectPath = "/org/freedesktop/Notifications";
static const char *kInterface = "org.freedesktop.Notifications";

static const char *kIntrospection =
    "<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\" "
    "\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n"
    "<node>\n"
    "  <interface name=\"org.freedesktop.Notifications\">\n"
    "    <method name=\"GetCapabilities\"><arg direction=\"out\" type=\"as\"/></method>\n"
    "    <method name=\"Notify\">\n"
    "      <arg direction=\"in\" type=\"s\"/><arg direction=\"in\" type=\"u\"/>\n"
    "      <arg direction=\"in\" type=\"s\"/><arg direction=\"in\" type=\"s\"/>\n"
    "      <arg direction=\"in\" type=\"s\"/><arg direction=\"in\" type=\"as\"/>\n"
    "      <arg direction=\"in\" type=\"a{sv}\"/><arg direction=\"in\" type=\"i\"/>\n"
    "      <arg direction=\"out\" type=\"u\"/>\n"
    "    </method>\n"
    "    <method name=\"CloseNotification\"><arg direction=\"in\" type=\"u\"/></method>\n"
    "    <method name=\"GetServerInformation\">\n"
    "      <arg direction=\"out\" type=\"s\"/><arg direction=\"out\" type=\"s\"/>\n"
    "      <arg direction=\"out\" type=\"s\"/><arg direction=\"out\" type=\"s\"/>\n"
    "    </method>\n"
    "    <signal name=\"NotificationClosed\"><arg type=\"u\"/><arg type=\"u\"/></signal>\n"
    "    <signal name=\"ActionInvoked\"><arg type=\"u\"/><arg type=\"s\"/></signal>\n"
    "  </interface>\n"
    "  <interface name=\"org.freedesktop.DBus.Introspectable\">\n"
    "    <method name=\"Introspect\"><arg direction=\"out\" type=\"s\"/></method>\n"
    "  </interface>\n"
    "</node>\n";

static NSString *StringFromIter(DBusMessageIter *iter)
{
    const char *value = NULL;
    dbus_message_iter_get_basic(iter, &value);
    return [NSString stringWithUTF8String:(value != NULL ? value : "")];
}

/* The image-data hint is (iiibiiay): width, height, rowstride, has alpha,
   bits per sample, channels, pixels.  Anything that could make the panel
   read past the pixels is refused here, because the client is not trusted. */
static NSDictionary *ImageFromStruct(DBusMessageIter *variant)
{
    DBusMessageIter s;
    dbus_message_iter_recurse(variant, &s);
    dbus_int32_t v[3] = { 0, 0, 0 };
    dbus_bool_t alpha = FALSE;
    dbus_int32_t bps = 0;
    dbus_int32_t channels = 0;

    for (int i = 0; i < 3; i++) {
        if (dbus_message_iter_get_arg_type(&s) != DBUS_TYPE_INT32) {
            return nil;
        }
        dbus_message_iter_get_basic(&s, &v[i]);
        dbus_message_iter_next(&s);
    }
    if (dbus_message_iter_get_arg_type(&s) != DBUS_TYPE_BOOLEAN) {
        return nil;
    }
    dbus_message_iter_get_basic(&s, &alpha);
    dbus_message_iter_next(&s);
    if (dbus_message_iter_get_arg_type(&s) != DBUS_TYPE_INT32) {
        return nil;
    }
    dbus_message_iter_get_basic(&s, &bps);
    dbus_message_iter_next(&s);
    if (dbus_message_iter_get_arg_type(&s) != DBUS_TYPE_INT32) {
        return nil;
    }
    dbus_message_iter_get_basic(&s, &channels);
    dbus_message_iter_next(&s);
    if (dbus_message_iter_get_arg_type(&s) != DBUS_TYPE_ARRAY) {
        return nil;
    }
    DBusMessageIter bytes;
    dbus_message_iter_recurse(&s, &bytes);
    const unsigned char *pixels = NULL;
    int length = 0;
    dbus_message_iter_get_fixed_array(&bytes, &pixels, &length);

    long width = v[0];
    long height = v[1];
    long rowstride = v[2];
    if (width <= 0 || height <= 0 || width > 512 || height > 512 || bps != 8 ||
        (channels != 3 && channels != 4) || rowstride < width * channels ||
        pixels == NULL || length < rowstride * (height - 1) + width * channels) {
        return nil;
    }
    return @{ @"width": @(width), @"height": @(height), @"rowstride": @(rowstride),
              @"hasAlpha": @(alpha ? YES : NO), @"channels": @(channels),
              @"data": [NSData dataWithBytes:pixels length:length] };
}

static void ReadHints(DBusMessageIter *array, GWNotification *notification)
{
    DBusMessageIter dict;
    dbus_message_iter_recurse(array, &dict);
    while (dbus_message_iter_get_arg_type(&dict) == DBUS_TYPE_DICT_ENTRY) {
        DBusMessageIter entry, value;
        dbus_message_iter_recurse(&dict, &entry);
        NSString *key = StringFromIter(&entry);
        dbus_message_iter_next(&entry);
        dbus_message_iter_recurse(&entry, &value);
        int type = dbus_message_iter_get_arg_type(&value);

        if ([key isEqualToString:@"urgency"] && type == DBUS_TYPE_BYTE) {
            unsigned char urgency = 1;
            dbus_message_iter_get_basic(&value, &urgency);
            [notification setUrgency:(urgency > GWNotificationUrgencyCritical
                                          ? GWNotificationUrgencyCritical : urgency)];
        } else if ([key isEqualToString:@"desktop-entry"] && type == DBUS_TYPE_STRING) {
            [notification setDesktopEntry:StringFromIter(&value)];
        } else if (([key isEqualToString:@"image-path"] || [key isEqualToString:@"image_path"]) &&
                   type == DBUS_TYPE_STRING) {
            [notification setImagePath:StringFromIter(&value)];
        } else if (([key isEqualToString:@"image-data"] || [key isEqualToString:@"image_data"] ||
                    [key isEqualToString:@"icon_data"]) && type == DBUS_TYPE_STRUCT) {
            [notification setImageData:ImageFromStruct(&value)];
        }
        dbus_message_iter_next(&dict);
    }
}

static DBusHandlerResult GWNotificationBusMessage(DBusConnection *connection,
                                                  DBusMessage *message, void *userData);

/* Menu's crash handler gives a thread an alternate signal stack, so a stack
   overflow on it is reported (QUIRKS S38); weak, since the test tools
   that load this code have none. */
extern void MBCrashHandlerPrepareThread(void) __attribute__((weak));

@implementation GWNotificationBus
{
    GWNotificationCenter *_center;
    DBusConnection *_connection;
    NSThread *_thread;
    volatile BOOL _stopping;
    /* Wakes the serving thread, which otherwise sleeps until the bus has
       something for it: for a stop, and for a signal sent from the main
       thread that it is to write out. */
    int _wakePipe[2];
}

- (instancetype)initWithCenter:(GWNotificationCenter *)center
{
    self = [super init];
    if (self != nil) {
        _center = center;
        _wakePipe[0] = -1;
        _wakePipe[1] = -1;
    }
    return self;
}

- (void)dealloc
{
    [self stop];
}

- (BOOL)start:(NSString **)error
{
    dbus_threads_init_default();
    DBusError dbusError;
    dbus_error_init(&dbusError);
    _connection = dbus_bus_get_private(DBUS_BUS_SESSION, &dbusError);
    if (_connection == NULL) {
        if (error != NULL) {
            /* Shown in the Notifications status item's menu, so it is localized. */
            *error = [NSString stringWithFormat:NSLocalizedString(@"No session bus (%s)", @"Notifications extra: D-Bus problem"),
                      dbus_error_is_set(&dbusError) ? dbusError.message : "unknown"];
        }
        dbus_error_free(&dbusError);
        return NO;
    }
    dbus_connection_set_exit_on_disconnect(_connection, FALSE);

    int result = dbus_bus_request_name(_connection, kServiceName,
                                       DBUS_NAME_FLAG_DO_NOT_QUEUE, &dbusError);
    if (dbus_error_is_set(&dbusError)) {
        dbus_error_free(&dbusError);
    }
    if (result != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER) {
        if (error != NULL) {
            *error = NSLocalizedString(@"Another notification service is already running.", @"Notifications extra: D-Bus problem");
        }
        dbus_connection_close(_connection);
        dbus_connection_unref(_connection);
        _connection = NULL;
        return NO;
    }

    static DBusObjectPathVTable vtable;
    vtable.message_function = GWNotificationBusMessage;
    if (!dbus_connection_register_object_path(_connection, kObjectPath, &vtable,
                                              (__bridge void *)self)) {
        if (error != NULL) {
            *error = NSLocalizedString(@"Cannot register the notifications object path", @"Notifications extra: D-Bus problem");

        }
        dbus_connection_close(_connection);
        dbus_connection_unref(_connection);
        _connection = NULL;
        return NO;
    }

    _stopping = NO;
    if (_wakePipe[0] < 0 && pipe(_wakePipe) == 0) {
        for (int i = 0; i < 2; i++) {
            fcntl(_wakePipe[i], F_SETFL, O_NONBLOCK);
            fcntl(_wakePipe[i], F_SETFD, FD_CLOEXEC);
        }
    }
    _thread = [[NSThread alloc] initWithTarget:self selector:@selector(serve) object:nil];
    [_thread setName:@"Notifications"];
    [_thread start];
    return YES;
}

- (void)stop
{
    if (_connection == NULL) {
        return;
    }
    _stopping = YES;
    [self wake];
    /* The connection is closed only after the thread has left, as libdbus
       forbids using a closed one from a second thread. */
    while (![_thread isFinished]) {
        [NSThread sleepForTimeInterval:0.02];
    }
    _thread = nil;
    dbus_connection_close(_connection);
    dbus_connection_unref(_connection);
    _connection = NULL;
    for (int i = 0; i < 2; i++) {
        if (_wakePipe[i] >= 0) {
            close(_wakePipe[i]);
            _wakePipe[i] = -1;
        }
    }
}

- (void)wake
{
    if (_wakePipe[1] >= 0) {
        char byte = 1;
        ssize_t written = write(_wakePipe[1], &byte, 1);
        (void)written; /* a full pipe already wakes the thread */
    }
}

- (void)serve
{
    if (MBCrashHandlerPrepareThread != NULL) {
        MBCrashHandlerPrepareThread();
    }
    int busFd = -1;
    if (!dbus_connection_get_unix_fd(_connection, &busFd) || _wakePipe[0] < 0) {
        busFd = -1;
    }
    while (!_stopping) {
        if (busFd < 0) {
            /* Without the descriptors, poll every 200 ms. */
            if (!dbus_connection_read_write_dispatch(_connection, 200)) {
                break;
            }
            continue;
        }
        if (!dbus_connection_read_write_dispatch(_connection, 0)) {
            break;
        }
        /* Messages libdbus has already read are not on the socket any more. */
        if (dbus_connection_get_dispatch_status(_connection) == DBUS_DISPATCH_DATA_REMAINS) {
            continue;
        }
        /* Sleep until the bus or the main thread has something; idle, the
           thread used to wake five times a second to find nothing.  What is
           still waiting to be written is retried soon. */
        fd_set readable;
        FD_ZERO(&readable);
        FD_SET(busFd, &readable);
        FD_SET(_wakePipe[0], &readable);
        struct timeval retry = { 0, 50000 };
        int highest = busFd > _wakePipe[0] ? busFd : _wakePipe[0];
        int ready = select(highest + 1, &readable, NULL, NULL,
                           dbus_connection_has_messages_to_send(_connection) ? &retry : NULL);
        if (ready < 0 && errno != EINTR) {
            break;
        }
        if (ready > 0 && FD_ISSET(_wakePipe[0], &readable)) {
            char buffer[64];
            while (read(_wakePipe[0], buffer, sizeof(buffer)) > 0) {
            }
        }
    }
}

#pragma mark - Messages

static DBusHandlerResult GWNotificationBusMessage(DBusConnection *connection,
                                                  DBusMessage *message, void *userData)
{
    (void)connection;
    if (dbus_message_get_type(message) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    @autoreleasepool {
        GWNotificationBus *bus = (__bridge GWNotificationBus *)userData;
        return [bus handle:message];
    }
}

- (DBusHandlerResult)handle:(DBusMessage *)message
{
    const char *iface = dbus_message_get_interface(message);
    const char *member = dbus_message_get_member(message);
    if (member == NULL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    DBusMessage *reply = NULL;

    if (iface != NULL && strcmp(iface, "org.freedesktop.DBus.Introspectable") == 0 &&
        strcmp(member, "Introspect") == 0) {
        reply = dbus_message_new_method_return(message);
        dbus_message_append_args(reply, DBUS_TYPE_STRING, &kIntrospection, DBUS_TYPE_INVALID);
    } else if (iface != NULL && strcmp(iface, kInterface) != 0) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    } else if (strcmp(member, "GetCapabilities") == 0) {
        reply = dbus_message_new_method_return(message);
        const char *caps[] = { "body", "actions", "icon-static" };
        const char **list = caps;
        dbus_message_append_args(reply, DBUS_TYPE_ARRAY, DBUS_TYPE_STRING, &list, 3,
                                 DBUS_TYPE_INVALID);
    } else if (strcmp(member, "GetServerInformation") == 0) {
        reply = dbus_message_new_method_return(message);
        const char *name = "Gershwin Notifications";
        const char *vendor = "gershwin-desktop";
        const char *version = "1.0";
        const char *spec = "1.2";
        dbus_message_append_args(reply, DBUS_TYPE_STRING, &name, DBUS_TYPE_STRING, &vendor,
                                 DBUS_TYPE_STRING, &version, DBUS_TYPE_STRING, &spec,
                                 DBUS_TYPE_INVALID);
    } else if (strcmp(member, "CloseNotification") == 0) {
        dbus_uint32_t identifier = 0;
        if (!dbus_message_get_args(message, NULL, DBUS_TYPE_UINT32, &identifier,
                                   DBUS_TYPE_INVALID)) {
            reply = dbus_message_new_error(message, DBUS_ERROR_INVALID_ARGS, "expected u");
        } else {
            [self performSelectorOnMainThread:@selector(closeOnMainThread:)
                                   withObject:@(identifier)
                                waitUntilDone:NO
                                        modes:[GWNotificationBus runLoopModes]];
            reply = dbus_message_new_method_return(message);
        }
    } else if (strcmp(member, "Notify") == 0) {
        reply = [self replyToNotify:message];
    } else {
        reply = dbus_message_new_error(message, DBUS_ERROR_UNKNOWN_METHOD, member);
    }

    if (reply == NULL) {
        return DBUS_HANDLER_RESULT_NEED_MEMORY;
    }
    dbus_connection_send(_connection, reply, NULL);
    dbus_message_unref(reply);
    return DBUS_HANDLER_RESULT_HANDLED;
}

- (DBusMessage *)replyToNotify:(DBusMessage *)message
{
    DBusMessageIter iter;
    if (!dbus_message_iter_init(message, &iter)) {
        return dbus_message_new_error(message, DBUS_ERROR_INVALID_ARGS, "no arguments");
    }
    GWNotification *notification = [[GWNotification alloc] init];
    dbus_uint32_t replaces = 0;
    dbus_int32_t timeout = -1;
    BOOL ok = YES;

    ok = ok && dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_STRING;
    if (ok) {
        [notification setAppName:StringFromIter(&iter)];
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_UINT32;
    }
    if (ok) {
        dbus_message_iter_get_basic(&iter, &replaces);
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_STRING;
    }
    if (ok) {
        [notification setAppIcon:StringFromIter(&iter)];
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_STRING;
    }
    if (ok) {
        [notification setSummary:StringFromIter(&iter)];
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_STRING;
    }
    if (ok) {
        [notification setBody:StringFromIter(&iter)];
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_ARRAY;
    }
    if (ok) {
        NSMutableArray *actions = [NSMutableArray array];
        DBusMessageIter list;
        dbus_message_iter_recurse(&iter, &list);
        while (dbus_message_iter_get_arg_type(&list) == DBUS_TYPE_STRING) {
            [actions addObject:StringFromIter(&list)];
            dbus_message_iter_next(&list);
        }
        [notification setActions:actions];
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_ARRAY;
    }
    if (ok) {
        ReadHints(&iter, notification);
        dbus_message_iter_next(&iter);
        ok = dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_INT32;
    }
    if (!ok) {
        return dbus_message_new_error(message, DBUS_ERROR_INVALID_ARGS,
                                      "expected (susssasa{sv}i)");
    }
    dbus_message_iter_get_basic(&iter, &timeout);
    [notification setTimeoutMs:timeout];

    [notification setSenderPid:[self processIdOfSender:dbus_message_get_sender(message)]];
    dbus_uint32_t identifier = [_center allocateIdentifierReplacing:replaces];
    [notification setIdentifier:identifier];
    [self performSelectorOnMainThread:@selector(postOnMainThread:)
                           withObject:notification
                        waitUntilDone:NO
                                modes:[GWNotificationBus runLoopModes]];

    DBusMessage *reply = dbus_message_new_method_return(message);
    dbus_message_append_args(reply, DBUS_TYPE_UINT32, &identifier, DBUS_TYPE_INVALID);
    return reply;
}

/* Which process sent the call, so that a click on its notification can raise
   that program's window.  0 when the bus cannot say. */
- (int)processIdOfSender:(const char *)sender
{
    if (sender == NULL) {
        return 0;
    }
    DBusMessage *question = dbus_message_new_method_call("org.freedesktop.DBus",
                                                         "/org/freedesktop/DBus",
                                                         "org.freedesktop.DBus",
                                                         "GetConnectionUnixProcessID");
    dbus_message_append_args(question, DBUS_TYPE_STRING, &sender, DBUS_TYPE_INVALID);
    DBusError error;
    dbus_error_init(&error);
    DBusMessage *answer = dbus_connection_send_with_reply_and_block(_connection, question, 500, &error);
    dbus_message_unref(question);
    dbus_uint32_t pid = 0;
    if (answer != NULL) {
        dbus_message_get_args(answer, NULL, DBUS_TYPE_UINT32, &pid, DBUS_TYPE_INVALID);
        dbus_message_unref(answer);
    }
    if (dbus_error_is_set(&error)) {
        dbus_error_free(&error);
    }
    return (int)pid;
}

/* A menu that is open runs the main thread in the event tracking mode, and
   a notification that arrives meanwhile must not wait for it to close. */
+ (NSArray *)runLoopModes
{
    return @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ];
}

- (void)postOnMainThread:(GWNotification *)notification
{
    [_center post:notification];
}

- (void)closeOnMainThread:(NSNumber *)identifier
{
    /* A close for something already gone is not an error to the client. */
    [_center closeIdentifier:[identifier unsignedIntValue] reason:GWNotificationClosedByCall];
}

#pragma mark - Signals

- (void)sendSignal:(const char *)name
        identifier:(uint32_t)identifier
          argument:(int)type
             value:(const void *)value
{
    if (_connection == NULL) {
        return;
    }
    DBusMessage *signal = dbus_message_new_signal(kObjectPath, kInterface, name);
    if (signal == NULL) {
        return;
    }
    dbus_message_append_args(signal, DBUS_TYPE_UINT32, &identifier, type, value, DBUS_TYPE_INVALID);
    dbus_connection_send(_connection, signal, NULL);
    dbus_message_unref(signal);
    /* The serving thread writes it out. */
    [self wake];
}

- (void)sendClosedForIdentifier:(uint32_t)identifier reason:(uint32_t)reason
{
    [self sendSignal:"NotificationClosed" identifier:identifier
            argument:DBUS_TYPE_UINT32 value:&reason];
}

- (void)sendActionKey:(NSString *)key forIdentifier:(uint32_t)identifier
{
    const char *utf8 = [key UTF8String];
    [self sendSignal:"ActionInvoked" identifier:identifier argument:DBUS_TYPE_STRING value:&utf8];
}

@end
