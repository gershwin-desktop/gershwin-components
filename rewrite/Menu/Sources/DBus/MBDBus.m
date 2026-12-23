/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBDBus.h"
#include <dbus/dbus.h>
#include <math.h>
#include <time.h>

const int MBDBusCallTimeout = 2000;

NSString *const MBDBusNoReply = @"org.freedesktop.DBus.Error.NoReply";

const NSTimeInterval MBDBusOpeningReplyWait = 0.5;
const NSTimeInterval MBDBusOpeningChangeWait = 0.1;
const NSTimeInterval MBDBusSilenceLimit = 10.0;

NSTimeInterval MBDBusNow(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (NSTimeInterval)now.tv_sec + (NSTimeInterval)now.tv_nsec / 1e9;
}

#pragma mark - Values

@implementation MBDBusVariant

+ (instancetype)variantWithValue:(id)value signature:(NSString *)signature
{
    MBDBusVariant *variant = [[self alloc] init];
    if (variant != nil) {
        variant->_value = value;
        variant->_signature = [signature copy];
    }
    return variant;
}

@end

static id MBDecode(DBusMessageIter *it);

static NSArray *MBDecodeAll(DBusMessageIter *it, BOOL keepNil)
{
    NSMutableArray *values = [NSMutableArray array];
    while (dbus_message_iter_get_arg_type(it) != DBUS_TYPE_INVALID) {
        id value = MBDecode(it);
        if (value != nil) {
            [values addObject:value];
        } else if (keepNil) {
            /* A struct keeps its places, so field n stays field n. */
            [values addObject:[NSNull null]];
        }
        dbus_message_iter_next(it);
    }
    return values;
}

static id MBDecode(DBusMessageIter *it)
{
    DBusBasicValue v;
    DBusMessageIter sub;
    switch (dbus_message_iter_get_arg_type(it)) {
        case DBUS_TYPE_BYTE: dbus_message_iter_get_basic(it, &v); return @(v.byt);
        case DBUS_TYPE_BOOLEAN: dbus_message_iter_get_basic(it, &v); return @(v.bool_val != 0);
        case DBUS_TYPE_INT16: dbus_message_iter_get_basic(it, &v); return @(v.i16);
        case DBUS_TYPE_UINT16: dbus_message_iter_get_basic(it, &v); return @(v.u16);
        case DBUS_TYPE_INT32: dbus_message_iter_get_basic(it, &v); return @(v.i32);
        case DBUS_TYPE_UINT32: dbus_message_iter_get_basic(it, &v); return @(v.u32);
        case DBUS_TYPE_INT64: dbus_message_iter_get_basic(it, &v); return @(v.i64);
        case DBUS_TYPE_UINT64: dbus_message_iter_get_basic(it, &v); return @(v.u64);
        case DBUS_TYPE_DOUBLE: dbus_message_iter_get_basic(it, &v); return @(v.dbl);
        case DBUS_TYPE_STRING:
        case DBUS_TYPE_OBJECT_PATH:
        case DBUS_TYPE_SIGNATURE:
            dbus_message_iter_get_basic(it, &v);
            return [NSString stringWithUTF8String:v.str ? v.str : ""];
        case DBUS_TYPE_VARIANT:
            dbus_message_iter_recurse(it, &sub);
            return MBDecode(&sub);
        case DBUS_TYPE_STRUCT:
            dbus_message_iter_recurse(it, &sub);
            return MBDecodeAll(&sub, YES);
        case DBUS_TYPE_ARRAY: {
            int element = dbus_message_iter_get_element_type(it);
            dbus_message_iter_recurse(it, &sub);
            if (element == DBUS_TYPE_BYTE) {
                const unsigned char *bytes = NULL;
                int count = 0;
                dbus_message_iter_get_fixed_array(&sub, &bytes, &count);
                return [NSData dataWithBytes:bytes length:(NSUInteger)count];
            }
            if (element != DBUS_TYPE_DICT_ENTRY) {
                return MBDecodeAll(&sub, NO);
            }
            NSMutableDictionary *dict = [NSMutableDictionary dictionary];
            while (dbus_message_iter_get_arg_type(&sub) == DBUS_TYPE_DICT_ENTRY) {
                DBusMessageIter entry;
                dbus_message_iter_recurse(&sub, &entry);
                id key = MBDecode(&entry);
                dbus_message_iter_next(&entry);
                id value = MBDecode(&entry);
                if (key != nil && value != nil) {
                    dict[key] = value;
                }
                dbus_message_iter_next(&sub);
            }
            return dict;
        }
        default:
            return nil;
    }
}

static BOOL MBEncode(DBusMessageIter *it, DBusSignatureIter *sig, id value);

static BOOL MBEncodeContainer(DBusMessageIter *it, int type, DBusSignatureIter *sig,
                              BOOL (^fill)(DBusMessageIter *inner))
{
    char *contained = NULL;
    if (type == DBUS_TYPE_ARRAY) {
        DBusSignatureIter element;
        dbus_signature_iter_recurse(sig, &element);
        contained = dbus_signature_iter_get_signature(&element);
    }
    DBusMessageIter inner;
    if (!dbus_message_iter_open_container(it, type, contained, &inner)) {
        dbus_free(contained);
        return NO;
    }
    BOOL ok = fill(&inner);
    dbus_free(contained);
    if (!ok) {
        dbus_message_iter_abandon_container(it, &inner);
        return NO;
    }
    return dbus_message_iter_close_container(it, &inner);
}

/* The signature a variant gets for a value: what Menu itself puts in one
   (Event's data, the status notifier watcher's properties). */
static const char *MBVariantSignature(id value)
{
    if ([value isKindOfClass:[NSString class]]) {
        return "s";
    }
    if ([value isKindOfClass:[NSArray class]]) {
        for (id item in value) {
            if (![item isKindOfClass:[NSString class]]) {
                return NULL;
            }
        }
        return "as";
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        const char *type = [value objCType];
        if (strcmp(type, @encode(BOOL)) == 0) {
            return "b";
        }
        return (type[0] == 'd' || type[0] == 'f') ? "d" : "i";
    }
    return NULL;
}

static BOOL MBEncodeArray(DBusMessageIter *it, DBusSignatureIter *sig, id value)
{
    DBusSignatureIter element;
    dbus_signature_iter_recurse(sig, &element);
    int elementType = dbus_signature_iter_get_current_type(&element);
    if (elementType == DBUS_TYPE_BYTE && [value isKindOfClass:[NSData class]]) {
        return MBEncodeContainer(it, DBUS_TYPE_ARRAY, sig, ^BOOL(DBusMessageIter *inner) {
            const unsigned char *bytes = [value bytes];
            return dbus_message_iter_append_fixed_array(inner, DBUS_TYPE_BYTE, &bytes,
                                                        (int)[value length]);
        });
    }
    if (elementType == DBUS_TYPE_DICT_ENTRY) {
        if (![value isKindOfClass:[NSDictionary class]]) {
            return NO;
        }
        return MBEncodeContainer(it, DBUS_TYPE_ARRAY, sig, ^BOOL(DBusMessageIter *inner) {
            for (id key in value) {
                DBusSignatureIter field;
                dbus_signature_iter_recurse(&element, &field);
                BOOL ok = MBEncodeContainer(inner, DBUS_TYPE_DICT_ENTRY, &field,
                                            ^BOOL(DBusMessageIter *entry) {
                    DBusSignatureIter keySig = field;
                    DBusSignatureIter valueSig = field;
                    dbus_signature_iter_next(&valueSig);
                    return MBEncode(entry, &keySig, key)
                        && MBEncode(entry, &valueSig, value[key]);
                });
                if (!ok) {
                    return NO;
                }
            }
            return YES;
        });
    }
    if (![value isKindOfClass:[NSArray class]]) {
        return NO;
    }
    return MBEncodeContainer(it, DBUS_TYPE_ARRAY, sig, ^BOOL(DBusMessageIter *inner) {
        for (id item in value) {
            DBusSignatureIter each = element;
            if (!MBEncode(inner, &each, item)) {
                return NO;
            }
        }
        return YES;
    });
}

static BOOL MBEncode(DBusMessageIter *it, DBusSignatureIter *sig, id value)
{
    int type = dbus_signature_iter_get_current_type(sig);
    DBusBasicValue v;
    memset(&v, 0, sizeof(v));
    if (type == DBUS_TYPE_STRING || type == DBUS_TYPE_OBJECT_PATH
        || type == DBUS_TYPE_SIGNATURE) {
        if (![value isKindOfClass:[NSString class]]) {
            return NO;
        }
        v.str = (char *)[value UTF8String];
        return dbus_message_iter_append_basic(it, type, &v);
    }
    if (dbus_type_is_basic(type)) {
        if (![value isKindOfClass:[NSNumber class]]) {
            return NO;
        }
        switch (type) {
            case DBUS_TYPE_BYTE: v.byt = [value unsignedCharValue]; break;
            case DBUS_TYPE_BOOLEAN: v.bool_val = [value boolValue]; break;
            case DBUS_TYPE_INT16: v.i16 = [value shortValue]; break;
            case DBUS_TYPE_UINT16: v.u16 = [value unsignedShortValue]; break;
            case DBUS_TYPE_INT32: v.i32 = [value intValue]; break;
            case DBUS_TYPE_UINT32: v.u32 = [value unsignedIntValue]; break;
            case DBUS_TYPE_INT64: v.i64 = [value longLongValue]; break;
            case DBUS_TYPE_UINT64: v.u64 = [value unsignedLongLongValue]; break;
            case DBUS_TYPE_DOUBLE: v.dbl = [value doubleValue]; break;
            default: return NO;
        }
        return dbus_message_iter_append_basic(it, type, &v);
    }
    if (type == DBUS_TYPE_ARRAY) {
        return MBEncodeArray(it, sig, value);
    }
    if (type == DBUS_TYPE_STRUCT) {
        if (![value isKindOfClass:[NSArray class]]) {
            return NO;
        }
        return MBEncodeContainer(it, DBUS_TYPE_STRUCT, sig, ^BOOL(DBusMessageIter *inner) {
            DBusSignatureIter field;
            dbus_signature_iter_recurse(sig, &field);
            for (NSUInteger i = 0; i < [value count]; i++) {
                if (!MBEncode(inner, &field, value[i])) {
                    return NO;
                }
                if (!dbus_signature_iter_next(&field) && i + 1 < [value count]) {
                    return NO;
                }
            }
            return YES;
        });
    }
    if (type == DBUS_TYPE_VARIANT) {
        const char *contained = [value isKindOfClass:[MBDBusVariant class]]
            ? [[value signature] UTF8String] : MBVariantSignature(value);
        id carried = [value isKindOfClass:[MBDBusVariant class]] ? [value value] : value;
        DBusMessageIter inner;
        /* The signature of an MBDBusVariant may come from another program. */
        if (contained == NULL || !dbus_signature_validate_single(contained, NULL)
            || !dbus_message_iter_open_container(it, DBUS_TYPE_VARIANT, contained, &inner)) {
            return NO;
        }
        DBusSignatureIter innerSig;
        dbus_signature_iter_init(&innerSig, contained);
        if (!MBEncode(&inner, &innerSig, carried)) {
            dbus_message_iter_abandon_container(it, &inner);
            return NO;
        }
        return dbus_message_iter_close_container(it, &inner);
    }
    return NO;
}

static BOOL MBAppendArguments(DBusMessage *message, NSString *signature, NSArray *arguments)
{
    if ([signature length] == 0) {
        return [arguments count] == 0;
    }
    if (!dbus_signature_validate([signature UTF8String], NULL)) {
        return NO;
    }
    DBusMessageIter it;
    DBusSignatureIter sig;
    dbus_message_iter_init_append(message, &it);
    dbus_signature_iter_init(&sig, [signature UTF8String]);
    for (NSUInteger i = 0; i < [arguments count]; i++) {
        if (!MBEncode(&it, &sig, arguments[i])) {
            return NO;
        }
        if (!dbus_signature_iter_next(&sig)) {
            return i + 1 == [arguments count];
        }
    }
    return NO;
}

static NSString *MBString(const char *text)
{
    return text != NULL ? [NSString stringWithUTF8String:text] : nil;
}

#pragma mark - Messages

@interface MBDBusMessage ()
- (instancetype)initWithMessage:(DBusMessage *)message connection:(DBusConnection *)connection;
@end

@implementation MBDBusMessage {
    DBusMessage *_message;
    DBusConnection *_connection;
}

- (instancetype)initWithMessage:(DBusMessage *)message connection:(DBusConnection *)connection
{
    if ((self = [super init])) {
        _message = dbus_message_ref(message);
        _connection = connection != NULL ? dbus_connection_ref(connection) : NULL;
        _sender = MBString(dbus_message_get_sender(message));
        _path = MBString(dbus_message_get_path(message));
        _interface = MBString(dbus_message_get_interface(message));
        _member = MBString(dbus_message_get_member(message));
        _errorName = MBString(dbus_message_get_error_name(message));
        DBusMessageIter it;
        _arguments = dbus_message_iter_init(message, &it) ? MBDecodeAll(&it, NO) : @[];
    }
    return self;
}

- (void)dealloc
{
    dbus_message_unref(_message);
    if (_connection != NULL) {
        dbus_connection_unref(_connection);
    }
}

- (BOOL)wantsReply
{
    return dbus_message_get_type(_message) == DBUS_MESSAGE_TYPE_METHOD_CALL
        && !dbus_message_get_no_reply(_message);
}

- (void)reply:(NSString *)signature arguments:(NSArray *)arguments
{
    if (_connection == NULL || ![self wantsReply]) {
        return;
    }
    DBusMessage *reply = dbus_message_new_method_return(_message);
    if (reply != NULL && !MBAppendArguments(reply, signature, arguments)) {
        dbus_message_unref(reply);
        reply = dbus_message_new_error(_message, DBUS_ERROR_FAILED, "Menu could not encode the answer");
    }
    if (reply != NULL) {
        dbus_connection_send(_connection, reply, NULL);
        dbus_message_unref(reply);
    }
}

- (void)replyError:(NSString *)name text:(NSString *)text
{
    if (_connection == NULL || ![self wantsReply]) {
        return;
    }
    DBusMessage *reply = dbus_message_new_error(_message, [name UTF8String], [text UTF8String]);
    if (reply != NULL) {
        dbus_connection_send(_connection, reply, NULL);
        dbus_message_unref(reply);
    }
}

@end

#pragma mark - The run loop side

/* A libdbus watch or timeout as the run loop sees it. */
@interface MBDBusWatch : NSObject <RunLoopEvents>
@property (nonatomic, weak) MBDBus *bus;
@property (nonatomic, assign) DBusWatch *watch;
@property (nonatomic, assign) DBusTimeout *timeout;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) BOOL armed;
/* What the run loop was given, kept for taking it back: when the
   connection is lost the library may already report no socket (-1) and
   no writing while it removes the watch, and the run loop would go on
   calling this freed object. */
@property (nonatomic, assign) int fd;
@property (nonatomic, assign) unsigned flags;
@end

@interface MBDBusMatch : NSObject
@property (nonatomic, copy) NSDictionary *rule;
@property (nonatomic, copy) void (^handler)(MBDBusMessage *signal);
@end

@implementation MBDBusMatch
@end

@interface MBDBus ()
- (void)arm:(MBDBusWatch *)watch;
- (void)disarm:(MBDBusWatch *)watch;
- (void)dispatchSoon;
- (void)dispatchNow;
- (void)deliverSignal:(DBusMessage *)message;
- (BOOL)deliverCall:(DBusMessage *)message;
@end

@implementation MBDBusWatch

- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra
              forMode:(NSString *)mode
{
    MBDBus *bus = self.bus;
    if (self.watch != NULL) {
        dbus_watch_handle(self.watch, type == ET_WDESC ? DBUS_WATCH_WRITABLE : DBUS_WATCH_READABLE);
    }
    [bus dispatchNow];
}

- (void)fire:(NSTimer *)timer
{
    if (self.timeout != NULL) {
        dbus_timeout_handle(self.timeout);
    }
    [self.bus dispatchNow];
}

@end

static dbus_bool_t MBAddWatch(DBusWatch *watch, void *data)
{
    MBDBusWatch *item = [[MBDBusWatch alloc] init];
    item.bus = (__bridge MBDBus *)data;
    item.watch = watch;
    dbus_watch_set_data(watch, (__bridge_retained void *)item, NULL);
    if (dbus_watch_get_enabled(watch)) {
        [item.bus arm:item];
    }
    return TRUE;
}

static void MBRemoveWatch(DBusWatch *watch, void *data)
{
    MBDBusWatch *item = (__bridge_transfer MBDBusWatch *)dbus_watch_get_data(watch);
    dbus_watch_set_data(watch, NULL, NULL);
    [item.bus disarm:item];
    item.watch = NULL;
}

static void MBToggleWatch(DBusWatch *watch, void *data)
{
    MBDBusWatch *item = (__bridge MBDBusWatch *)dbus_watch_get_data(watch);
    if (dbus_watch_get_enabled(watch)) {
        [item.bus arm:item];
    } else {
        [item.bus disarm:item];
    }
}

static dbus_bool_t MBAddTimeout(DBusTimeout *timeout, void *data)
{
    MBDBusWatch *item = [[MBDBusWatch alloc] init];
    item.bus = (__bridge MBDBus *)data;
    item.timeout = timeout;
    dbus_timeout_set_data(timeout, (__bridge_retained void *)item, NULL);
    if (dbus_timeout_get_enabled(timeout)) {
        [item.bus arm:item];
    }
    return TRUE;
}

static void MBRemoveTimeout(DBusTimeout *timeout, void *data)
{
    MBDBusWatch *item = (__bridge_transfer MBDBusWatch *)dbus_timeout_get_data(timeout);
    dbus_timeout_set_data(timeout, NULL, NULL);
    [item.bus disarm:item];
    item.timeout = NULL;
}

static void MBToggleTimeout(DBusTimeout *timeout, void *data)
{
    MBDBusWatch *item = (__bridge MBDBusWatch *)dbus_timeout_get_data(timeout);
    /* Re-armed so a changed interval starts over, as libdbus expects. */
    [item.bus disarm:item];
    if (dbus_timeout_get_enabled(timeout)) {
        [item.bus arm:item];
    }
}

static void MBDispatchStatus(DBusConnection *connection, DBusDispatchStatus status, void *data)
{
    if (status == DBUS_DISPATCH_DATA_REMAINS) {
        [(__bridge MBDBus *)data dispatchSoon];
    }
}

static DBusHandlerResult MBFilter(DBusConnection *connection, DBusMessage *message, void *data)
{
    if (dbus_message_get_type(message) == DBUS_MESSAGE_TYPE_SIGNAL) {
        [(__bridge MBDBus *)data deliverSignal:message];
    }
    /* Other parts of libdbus (pending calls, object paths) see it too. */
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

/* Object paths are registered with libdbus so a method call is routed
   while it dispatches; a call nobody handles is answered UnknownMethod by
   libdbus at once (Q140, Q144). */
static DBusHandlerResult MBObjectMessage(DBusConnection *connection, DBusMessage *message,
                                         void *data)
{
    if (dbus_message_get_type(message) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    BOOL handled = [(__bridge MBDBus *)data deliverCall:message];
    return handled ? DBUS_HANDLER_RESULT_HANDLED : DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static void MBPendingNotify(DBusPendingCall *pending, void *data)
{
    MBDBusReply reply = (__bridge MBDBusReply)data;
    DBusMessage *message = dbus_pending_call_steal_reply(pending);
    if (reply == nil) {
        if (message != NULL) {
            dbus_message_unref(message);
        }
        return;
    }
    if (message == NULL) {
        reply(nil, @DBUS_ERROR_NO_REPLY);
        return;
    }
    /* The connection is only needed for answering calls; a reply is never
       answered, so the message keeps none. */
    MBDBusMessage *decoded = [[MBDBusMessage alloc] initWithMessage:message connection:NULL];
    dbus_message_unref(message);
    if (decoded.errorName != nil) {
        reply(nil, decoded.errorName);
    } else {
        reply(decoded, nil);
    }
}

static void MBReleaseBlock(void *data)
{
    (void)(__bridge_transfer id)data;
}

@implementation MBDBus {
    DBusConnection *_connection;
    NSMutableArray *_matches;
    NSMutableDictionary *_exports;
    NSMutableSet *_watches;
    BOOL _started;
    BOOL _dispatching;
    BOOL _dispatchQueued;
    BOOL _lost;
}

+ (instancetype)sessionBus
{
    DBusError error;
    dbus_error_init(&error);
    DBusConnection *connection = dbus_bus_get_private(DBUS_BUS_SESSION, &error);
    if (connection == NULL) {
        NSLog(@"MenuNext: no session bus (%s); programs' D-Bus menus are not shown",
              error.message ? error.message : "unknown");
        dbus_error_free(&error);
        return nil;
    }
    MBDBus *bus = [[self alloc] init];
    bus->_connection = connection;
    bus->_uniqueName = MBString(dbus_bus_get_unique_name(connection));
    return bus;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _matches = [NSMutableArray array];
        _exports = [NSMutableDictionary dictionary];
        _watches = [NSMutableSet set];
        _runLoopModes = @[ NSDefaultRunLoopMode ];
    }
    return self;
}

- (void)dealloc
{
    [self close];
}

- (void)start
{
    if (_started || _connection == NULL) {
        return;
    }
    _started = YES;
    /* A lost bus is a state, not a reason to exit (Q146, Q350). */
    dbus_connection_set_exit_on_disconnect(_connection, FALSE);
    void *me = (__bridge void *)self;
    dbus_connection_add_filter(_connection, MBFilter, me, NULL);
    dbus_connection_set_watch_functions(_connection, MBAddWatch, MBRemoveWatch, MBToggleWatch,
                                        me, NULL);
    dbus_connection_set_timeout_functions(_connection, MBAddTimeout, MBRemoveTimeout,
                                          MBToggleTimeout, me, NULL);
    dbus_connection_set_dispatch_status_function(_connection, MBDispatchStatus, me, NULL);
    __weak MBDBus *weakSelf = self;
    [self addMatch:@{ @"path": @DBUS_PATH_LOCAL, @"interface": @DBUS_INTERFACE_LOCAL,
                      @"member": @"Disconnected" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf connectionLost];
           }];
    [self dispatchSoon];
}

- (void)connectionLost
{
    if (_lost) {
        return;
    }
    _lost = YES;
    NSLog(@"MenuNext: the session bus went away");
    if (self.disconnected != nil) {
        self.disconnected();
    }
}

- (void)close
{
    if (_connection == NULL) {
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    /* Before libdbus drops its watches: in -dealloc the watches' weak
       reference to the bus is already nil, so they could not leave the run
       loop themselves. */
    for (MBDBusWatch *item in [_watches allObjects]) {
        [self disarm:item];
    }
    if (_started) {
        dbus_connection_set_watch_functions(_connection, NULL, NULL, NULL, NULL, NULL);
        dbus_connection_set_timeout_functions(_connection, NULL, NULL, NULL, NULL, NULL);
        dbus_connection_set_dispatch_status_function(_connection, NULL, NULL, NULL);
        dbus_connection_remove_filter(_connection, MBFilter, (__bridge void *)self);
        for (NSString *path in _exports) {
            dbus_connection_unregister_object_path(_connection, [path UTF8String]);
        }
    }
    dbus_connection_close(_connection);
    dbus_connection_unref(_connection);
    _connection = NULL;
}

- (void)arm:(MBDBusWatch *)item
{
    if (item.armed) {
        return;
    }
    item.armed = YES;
    [_watches addObject:item];
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    if (item.timeout != NULL) {
        NSTimeInterval interval = dbus_timeout_get_interval(item.timeout) / 1000.0;
        item.timer = [NSTimer timerWithTimeInterval:interval target:item selector:@selector(fire:)
                                           userInfo:nil repeats:YES];
        for (NSString *mode in self.runLoopModes) {
            [loop addTimer:item.timer forMode:mode];
        }
        return;
    }
    unsigned flags = dbus_watch_get_flags(item.watch);
    int fd = dbus_watch_get_unix_fd(item.watch);
    item.fd = fd;
    item.flags = flags;
    for (NSString *mode in self.runLoopModes) {
        if (flags & DBUS_WATCH_READABLE) {
            [loop addEvent:(void *)(uintptr_t)fd type:ET_RDESC watcher:item forMode:mode];
        }
        if (flags & DBUS_WATCH_WRITABLE) {
            [loop addEvent:(void *)(uintptr_t)fd type:ET_WDESC watcher:item forMode:mode];
        }
    }
}

- (void)disarm:(MBDBusWatch *)item
{
    if (!item.armed) {
        return;
    }
    item.armed = NO;
    [_watches removeObject:item];
    if (item.timer != nil) {
        [item.timer invalidate];
        item.timer = nil;
        return;
    }
    NSRunLoop *loop = [NSRunLoop mainRunLoop];
    int fd = item.fd;
    unsigned flags = item.flags;
    for (NSString *mode in self.runLoopModes) {
        if (flags & DBUS_WATCH_READABLE) {
            [loop removeEvent:(void *)(uintptr_t)fd type:ET_RDESC forMode:mode all:NO];
        }
        if (flags & DBUS_WATCH_WRITABLE) {
            [loop removeEvent:(void *)(uintptr_t)fd type:ET_WDESC forMode:mode all:NO];
        }
    }
}

- (void)dispatchSoon
{
    if (_dispatchQueued || _connection == NULL) {
        return;
    }
    _dispatchQueued = YES;
    [self performSelector:@selector(dispatchQueued) withObject:nil afterDelay:0
                  inModes:self.runLoopModes];
}

- (void)dispatchQueued
{
    _dispatchQueued = NO;
    [self dispatchNow];
}

/* libdbus must not dispatch inside its own dispatch (a handler that runs
   a nested run loop would deadlock it); such a turn is put off. */
- (void)dispatchNow
{
    if (_connection == NULL) {
        return;
    }
    if (_dispatching) {
        [self dispatchSoon];
        return;
    }
    _dispatching = YES;
    while (_connection != NULL && dbus_connection_dispatch(_connection) == DBUS_DISPATCH_DATA_REMAINS) {
    }
    _dispatching = NO;
}

- (BOOL)serveUntil:(BOOL (^)(void))done within:(NSTimeInterval)seconds
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done()) {
        NSTimeInterval left = [end timeIntervalSinceNow];
        if (left <= 0 || _dispatching || _lost || _connection == NULL) {
            return NO;
        }
        _dispatching = YES;
        dbus_connection_read_write_dispatch(_connection, (int)ceil(left * 1000));
        _dispatching = NO;
    }
    return YES;
}

#pragma mark Calls

- (void)call:(NSString *)service path:(NSString *)path interface:(NSString *)interface
      method:(NSString *)method signature:(NSString *)signature arguments:(NSArray *)arguments
       reply:(MBDBusReply)reply
{
    DBusMessage *message = NULL;
    if (_connection != NULL && dbus_validate_bus_name([service UTF8String], NULL)
        && dbus_validate_path([path UTF8String], NULL)) {
        message = dbus_message_new_method_call([service UTF8String], [path UTF8String],
                                               [interface UTF8String], [method UTF8String]);
    }
    if (message != NULL && !MBAppendArguments(message, signature, arguments ?: @[])) {
        dbus_message_unref(message);
        message = NULL;
    }
    DBusPendingCall *pending = NULL;
    if (message != NULL) {
        if (reply == nil) {
            dbus_message_set_no_reply(message, TRUE);
            dbus_connection_send(_connection, message, NULL);
            dbus_message_unref(message);
            return;
        }
        dbus_connection_send_with_reply(_connection, message, &pending, MBDBusCallTimeout);
        dbus_message_unref(message);
    }
    if (pending == NULL) {
        /* Failed at once: still answered from the run loop, so a caller is
           never re-entered from its own call. */
        if (reply != nil) {
            NSString *error = message == NULL ? @DBUS_ERROR_INVALID_ARGS : @DBUS_ERROR_DISCONNECTED;
            [[NSRunLoop mainRunLoop] performSelector:@selector(runReply:) target:self
                                            argument:@[ [reply copy], error ] order:0
                                               modes:self.runLoopModes];
        }
        return;
    }
    dbus_pending_call_set_notify(pending, MBPendingNotify, (__bridge_retained void *)[reply copy],
                                 MBReleaseBlock);
    dbus_pending_call_unref(pending);
}

- (void)runReply:(NSArray *)replyAndError
{
    MBDBusReply reply = replyAndError[0];
    reply(nil, replyAndError[1]);
}

- (void)requestName:(NSString *)name flags:(unsigned)flags reply:(void (^)(unsigned result))reply
{
    [self call:@DBUS_SERVICE_DBUS path:@DBUS_PATH_DBUS interface:@DBUS_INTERFACE_DBUS
        method:@"RequestName" signature:@"su" arguments:@[ name, @(flags) ]
         reply:^(MBDBusMessage *answer, NSString *error) {
             id result = [answer.arguments firstObject];
             if (reply != nil) {
                 reply([result isKindOfClass:[NSNumber class]] ? [result unsignedIntValue] : 0);
             }
         }];
}

#pragma mark Signals

static NSString *MBRuleString(NSDictionary *rule)
{
    NSMutableString *text = [NSMutableString stringWithString:@"type='signal'"];
    for (NSString *key in @[ @"sender", @"path", @"interface", @"member", @"arg0" ]) {
        if (rule[key] != nil) {
            [text appendFormat:@",%@='%@'", key, rule[key]];
        }
    }
    return text;
}

- (id)addMatch:(NSDictionary *)rule handler:(void (^)(MBDBusMessage *signal))handler
{
    MBDBusMatch *match = [[MBDBusMatch alloc] init];
    match.rule = rule;
    match.handler = handler;
    [_matches addObject:match];
    /* Local signals come from libdbus itself; the bus has no rule for them. */
    if (_connection != NULL && ![rule[@"path"] isEqual:@DBUS_PATH_LOCAL]) {
        /* Not waited for; a refusal is said, since without its rule no
           such signal ever comes (Q347, Q348). */
        NSString *text = MBRuleString(rule);
        [self call:@DBUS_SERVICE_DBUS path:@DBUS_PATH_DBUS interface:@DBUS_INTERFACE_DBUS
            method:@"AddMatch" signature:@"s" arguments:@[ text ]
             reply:^(MBDBusMessage *reply, NSString *error) {
                 if (error != nil) {
                     NSLog(@"MenuNext: the bus refused the signal rule %@: %@", text, error);
                 }
             }];
    }
    return match;
}

- (void)removeMatch:(id)token
{
    MBDBusMatch *match = token;
    if (![_matches containsObject:match]) {
        return;
    }
    [_matches removeObject:match];
    if (_connection != NULL && ![match.rule[@"path"] isEqual:@DBUS_PATH_LOCAL]) {
        dbus_bus_remove_match(_connection, [MBRuleString(match.rule) UTF8String], NULL);
    }
}

- (void)deliverSignal:(DBusMessage *)raw
{
    MBDBusMessage *signal = nil;
    for (MBDBusMatch *match in [_matches copy]) {
        NSDictionary *rule = match.rule;
        if (signal == nil) {
            signal = [[MBDBusMessage alloc] initWithMessage:raw connection:_connection];
        }
        BOOL matches = (rule[@"sender"] == nil || [rule[@"sender"] isEqual:signal.sender])
            && (rule[@"path"] == nil || [rule[@"path"] isEqual:signal.path])
            && (rule[@"interface"] == nil || [rule[@"interface"] isEqual:signal.interface])
            && (rule[@"member"] == nil || [rule[@"member"] isEqual:signal.member])
            && (rule[@"arg0"] == nil || [rule[@"arg0"] isEqual:[signal.arguments firstObject]]);
        if (matches) {
            match.handler(signal);
        }
    }
}

#pragma mark Exported objects

- (BOOL)exportPath:(NSString *)path handler:(BOOL (^)(MBDBusMessage *call))handler
{
    static const DBusObjectPathVTable table = { NULL, MBObjectMessage, NULL, NULL, NULL, NULL };
    if (_connection == NULL || _exports[path] != nil
        || !dbus_connection_register_object_path(_connection, [path UTF8String], &table,
                                                 (__bridge void *)self)) {
        return NO;
    }
    _exports[path] = [handler copy];
    return YES;
}

- (void)emitSignal:(NSString *)path interface:(NSString *)interface member:(NSString *)member
         signature:(NSString *)signature arguments:(NSArray *)arguments
{
    if (_connection == NULL || !dbus_validate_path([path UTF8String], NULL)) {
        return;
    }
    DBusMessage *signal = dbus_message_new_signal([path UTF8String], [interface UTF8String],
                                                  [member UTF8String]);
    if (signal != NULL && MBAppendArguments(signal, signature, arguments ?: @[])) {
        dbus_connection_send(_connection, signal, NULL);
    }
    if (signal != NULL) {
        dbus_message_unref(signal);
    }
}

- (BOOL)deliverCall:(DBusMessage *)raw
{
    MBDBusMessage *call = [[MBDBusMessage alloc] initWithMessage:raw connection:_connection];
    BOOL (^handler)(MBDBusMessage *) = call.path != nil ? _exports[call.path] : nil;
    return handler != nil && handler(call);
}

@end
