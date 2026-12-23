/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* libminibus: the part of the libdbus API that Gershwin uses, with the
 * names, values and layouts of libdbus 1.x so that code written for libdbus
 * compiles and links unchanged. Everything not declared here is not
 * implemented on purpose. */

#ifndef DBUS_H
#define DBUS_H

#include <stddef.h>
#include <stdint.h>
#include <limits.h>

#ifdef __cplusplus
extern "C" {
#endif

#define DBUS_EXPORT __attribute__((visibility("default")))

#ifndef TRUE
#define TRUE 1
#endif
#ifndef FALSE
#define FALSE 0
#endif
#ifndef NULL
#define NULL ((void *)0)
#endif

typedef uint32_t dbus_bool_t;
typedef int16_t dbus_int16_t;
typedef uint16_t dbus_uint16_t;
typedef int32_t dbus_int32_t;
typedef uint32_t dbus_uint32_t;
typedef int64_t dbus_int64_t;
typedef uint64_t dbus_uint64_t;

#define DBUS_INT16_MODIFIER "h"
#define DBUS_INT32_MODIFIER ""
#define DBUS_INT64_MODIFIER "l"

typedef void (*DBusFreeFunction)(void *memory);

/* ---------------------------------------------------------------- types */

#define DBUS_TYPE_INVALID       0
#define DBUS_TYPE_BYTE          ((int)'y')
#define DBUS_TYPE_BOOLEAN       ((int)'b')
#define DBUS_TYPE_INT16         ((int)'n')
#define DBUS_TYPE_UINT16        ((int)'q')
#define DBUS_TYPE_INT32         ((int)'i')
#define DBUS_TYPE_UINT32        ((int)'u')
#define DBUS_TYPE_INT64         ((int)'x')
#define DBUS_TYPE_UINT64        ((int)'t')
#define DBUS_TYPE_DOUBLE        ((int)'d')
#define DBUS_TYPE_STRING        ((int)'s')
#define DBUS_TYPE_OBJECT_PATH   ((int)'o')
#define DBUS_TYPE_SIGNATURE     ((int)'g')
#define DBUS_TYPE_UNIX_FD       ((int)'h')
#define DBUS_TYPE_ARRAY         ((int)'a')
#define DBUS_TYPE_VARIANT       ((int)'v')
#define DBUS_TYPE_STRUCT        ((int)'r')
#define DBUS_TYPE_DICT_ENTRY    ((int)'e')

#define DBUS_NUMBER_OF_TYPES    16

#define DBUS_STRUCT_BEGIN_CHAR  ((int)'(')
#define DBUS_STRUCT_END_CHAR    ((int)')')
#define DBUS_DICT_ENTRY_BEGIN_CHAR ((int)'{')
#define DBUS_DICT_ENTRY_END_CHAR   ((int)'}')

#define DBUS_MAXIMUM_NAME_LENGTH 255
#define DBUS_MAXIMUM_SIGNATURE_LENGTH 255

#define DBUS_MESSAGE_TYPE_INVALID       0
#define DBUS_MESSAGE_TYPE_METHOD_CALL   1
#define DBUS_MESSAGE_TYPE_METHOD_RETURN 2
#define DBUS_MESSAGE_TYPE_ERROR         3
#define DBUS_MESSAGE_TYPE_SIGNAL        4

#define DBUS_TIMEOUT_INFINITE   ((int)0x7fffffff)
#define DBUS_TIMEOUT_USE_DEFAULT (-1)

typedef union {
  unsigned char bytes[8];
  dbus_int16_t i16;
  dbus_uint16_t u16;
  dbus_int32_t i32;
  dbus_uint32_t u32;
  dbus_bool_t bool_val;
  dbus_int64_t i64;
  dbus_uint64_t u64;
  double dbl;
  unsigned char byt;
  char *str;
  int fd;
} DBusBasicValue;

/* ----------------------------------------------------------- well known */

#define DBUS_SERVICE_DBUS   "org.freedesktop.DBus"
#define DBUS_PATH_DBUS      "/org/freedesktop/DBus"
#define DBUS_PATH_LOCAL     "/org/freedesktop/DBus/Local"
#define DBUS_INTERFACE_DBUS "org.freedesktop.DBus"
#define DBUS_INTERFACE_PROPERTIES "org.freedesktop.DBus.Properties"
#define DBUS_INTERFACE_PEER "org.freedesktop.DBus.Peer"
#define DBUS_INTERFACE_LOCAL "org.freedesktop.DBus.Local"

#define DBUS_NAME_FLAG_ALLOW_REPLACEMENT 0x1
#define DBUS_NAME_FLAG_REPLACE_EXISTING  0x2
#define DBUS_NAME_FLAG_DO_NOT_QUEUE      0x4

#define DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER 1
#define DBUS_REQUEST_NAME_REPLY_IN_QUEUE      2
#define DBUS_REQUEST_NAME_REPLY_EXISTS        3
#define DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER 4

#define DBUS_ERROR_FAILED           "org.freedesktop.DBus.Error.Failed"
#define DBUS_ERROR_NO_MEMORY        "org.freedesktop.DBus.Error.NoMemory"
#define DBUS_ERROR_NO_SERVER        "org.freedesktop.DBus.Error.NoServer"
#define DBUS_ERROR_NO_REPLY         "org.freedesktop.DBus.Error.NoReply"
#define DBUS_ERROR_DISCONNECTED     "org.freedesktop.DBus.Error.Disconnected"
#define DBUS_ERROR_INVALID_ARGS     "org.freedesktop.DBus.Error.InvalidArgs"
#define DBUS_ERROR_NOT_SUPPORTED    "org.freedesktop.DBus.Error.NotSupported"
#define DBUS_ERROR_UNKNOWN_METHOD   "org.freedesktop.DBus.Error.UnknownMethod"
#define DBUS_ERROR_UNKNOWN_OBJECT   "org.freedesktop.DBus.Error.UnknownObject"
#define DBUS_ERROR_ADDRESS_IN_USE   "org.freedesktop.DBus.Error.AddressInUse"
#define DBUS_ERROR_INVALID_SIGNATURE "org.freedesktop.DBus.Error.InvalidSignature"
#define DBUS_ERROR_AUTH_FAILED      "org.freedesktop.DBus.Error.AuthFailed"
#define DBUS_ERROR_IO_ERROR         "org.freedesktop.DBus.Error.IOError"

typedef struct DBusMessage DBusMessage;

/* --------------------------------------------------------------- errors */

typedef struct DBusError DBusError;
struct DBusError {
  const char *name;
  const char *message;
  unsigned int dummy1 : 1;
  unsigned int dummy2 : 1;
  unsigned int dummy3 : 1;
  unsigned int dummy4 : 1;
  unsigned int dummy5 : 1;
  void *padding1;
};

DBUS_EXPORT void dbus_error_init(DBusError *error);
DBUS_EXPORT void dbus_error_free(DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_error_is_set(const DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_set_error_from_message(DBusError *error, DBusMessage *message);
DBUS_EXPORT void dbus_set_error(DBusError *error, const char *name, const char *format, ...)
  __attribute__((format(printf, 3, 4)));

/* --------------------------------------------------------------- memory */

DBUS_EXPORT void *dbus_malloc(size_t bytes);
DBUS_EXPORT void *dbus_malloc0(size_t bytes);
DBUS_EXPORT void *dbus_realloc(void *memory, size_t bytes);
DBUS_EXPORT void dbus_get_version(int *major_version, int *minor_version, int *micro_version);
DBUS_EXPORT dbus_bool_t dbus_error_has_name(const DBusError *error, const char *name);
DBUS_EXPORT void dbus_set_error_const(DBusError *error, const char *name, const char *message);
DBUS_EXPORT void dbus_move_error(DBusError *src, DBusError *dest);
DBUS_EXPORT dbus_bool_t dbus_validate_interface(const char *name, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_validate_error_name(const char *name, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_validate_member(const char *name, DBusError *error);
DBUS_EXPORT char *dbus_address_escape_value(const char *value);
DBUS_EXPORT void dbus_free(void *memory);
DBUS_EXPORT void dbus_free_string_array(char **str_array);
DBUS_EXPORT dbus_bool_t dbus_threads_init_default(void);
DBUS_EXPORT char *dbus_get_local_machine_id(void);

/* ----------------------------------------------------------- validation */

DBUS_EXPORT dbus_bool_t dbus_validate_path(const char *path, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_validate_bus_name(const char *name, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_signature_validate(const char *signature, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_signature_validate_single(const char *signature, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_type_is_basic(int typecode);
DBUS_EXPORT dbus_bool_t dbus_type_is_container(int typecode);
DBUS_EXPORT dbus_bool_t dbus_type_is_fixed(int typecode);
DBUS_EXPORT dbus_bool_t dbus_type_is_valid(int typecode);

/* ----------------------------------------------------------- signatures */

typedef struct DBusSignatureIter DBusSignatureIter;
struct DBusSignatureIter {
  void *dummy1;
  void *dummy2;
  dbus_uint32_t dummy8;
  int dummy12;
  int dummy17;
};

DBUS_EXPORT void dbus_signature_iter_init(DBusSignatureIter *iter, const char *signature);
DBUS_EXPORT int dbus_signature_iter_get_current_type(const DBusSignatureIter *iter);
DBUS_EXPORT char *dbus_signature_iter_get_signature(const DBusSignatureIter *iter);
DBUS_EXPORT dbus_bool_t dbus_signature_iter_next(DBusSignatureIter *iter);
DBUS_EXPORT void dbus_signature_iter_recurse(const DBusSignatureIter *iter, DBusSignatureIter *subiter);

/* ------------------------------------------------------------- messages */

typedef struct DBusMessageIter DBusMessageIter;
struct DBusMessageIter {
  void *dummy[16]; /* opaque; large enough for the reading and writing states */
};

DBUS_EXPORT DBusMessage *dbus_message_new(int message_type);
DBUS_EXPORT DBusMessage *dbus_message_copy(const DBusMessage *message);
DBUS_EXPORT DBusMessage *dbus_message_new_error_printf(DBusMessage *reply_to, const char *error_name,
                                                       const char *format, ...)
  __attribute__((format(printf, 3, 4)));
DBUS_EXPORT const char *dbus_message_type_to_string(int type);
DBUS_EXPORT int dbus_message_type_from_string(const char *type_str);
DBUS_EXPORT const char *dbus_message_get_destination(DBusMessage *message);
DBUS_EXPORT dbus_uint32_t dbus_message_get_serial(DBusMessage *message);
DBUS_EXPORT dbus_uint32_t dbus_message_get_reply_serial(DBusMessage *message);
DBUS_EXPORT void dbus_message_set_auto_start(DBusMessage *message, dbus_bool_t auto_start);
DBUS_EXPORT dbus_bool_t dbus_message_get_auto_start(DBusMessage *message);
DBUS_EXPORT dbus_bool_t dbus_message_contains_unix_fds(DBusMessage *message);
DBUS_EXPORT dbus_bool_t dbus_message_has_destination(DBusMessage *message, const char *name);
DBUS_EXPORT dbus_bool_t dbus_message_has_path(DBusMessage *message, const char *path);
DBUS_EXPORT dbus_bool_t dbus_message_has_sender(DBusMessage *message, const char *name);
DBUS_EXPORT dbus_bool_t dbus_message_is_method_call(DBusMessage *message, const char *iface,
                                                    const char *method);
DBUS_EXPORT dbus_bool_t dbus_message_set_path(DBusMessage *message, const char *object_path);
DBUS_EXPORT dbus_bool_t dbus_message_set_interface(DBusMessage *message, const char *iface);
DBUS_EXPORT dbus_bool_t dbus_message_set_member(DBusMessage *message, const char *member);
DBUS_EXPORT dbus_bool_t dbus_message_set_error_name(DBusMessage *message, const char *name);
DBUS_EXPORT dbus_bool_t dbus_message_set_destination(DBusMessage *message, const char *destination);
DBUS_EXPORT dbus_bool_t dbus_message_set_sender(DBusMessage *message, const char *sender);
DBUS_EXPORT dbus_bool_t dbus_message_set_reply_serial(DBusMessage *message, dbus_uint32_t reply_serial);
DBUS_EXPORT void dbus_message_set_serial(DBusMessage *message, dbus_uint32_t serial);
DBUS_EXPORT dbus_bool_t dbus_message_marshal(DBusMessage *msg, char **marshalled_data_p, int *len_p);
DBUS_EXPORT DBusMessage *dbus_message_demarshal(const char *str, int len, DBusError *error);
DBUS_EXPORT DBusMessage *dbus_message_new_method_call(const char *bus_name, const char *path,
                                                      const char *iface, const char *method);
DBUS_EXPORT DBusMessage *dbus_message_new_method_return(DBusMessage *method_call);
DBUS_EXPORT DBusMessage *dbus_message_new_signal(const char *path, const char *iface,
                                                 const char *name);
DBUS_EXPORT DBusMessage *dbus_message_new_error(DBusMessage *reply_to, const char *error_name,
                                                const char *error_message);
DBUS_EXPORT DBusMessage *dbus_message_ref(DBusMessage *message);
DBUS_EXPORT void dbus_message_unref(DBusMessage *message);

DBUS_EXPORT int dbus_message_get_type(DBusMessage *message);
DBUS_EXPORT const char *dbus_message_get_path(DBusMessage *message);
DBUS_EXPORT const char *dbus_message_get_interface(DBusMessage *message);
DBUS_EXPORT const char *dbus_message_get_member(DBusMessage *message);
DBUS_EXPORT const char *dbus_message_get_sender(DBusMessage *message);
DBUS_EXPORT const char *dbus_message_get_signature(DBusMessage *message);
DBUS_EXPORT const char *dbus_message_get_error_name(DBusMessage *message);
DBUS_EXPORT dbus_bool_t dbus_message_get_no_reply(DBusMessage *message);
DBUS_EXPORT void dbus_message_set_no_reply(DBusMessage *message, dbus_bool_t no_reply);
DBUS_EXPORT dbus_bool_t dbus_message_has_signature(DBusMessage *message, const char *signature);
DBUS_EXPORT dbus_bool_t dbus_message_is_signal(DBusMessage *message, const char *iface,
                                               const char *signal_name);

DBUS_EXPORT dbus_bool_t dbus_message_append_args(DBusMessage *message, int first_arg_type, ...);
DBUS_EXPORT dbus_bool_t dbus_message_get_args(DBusMessage *message, DBusError *error,
                                              int first_arg_type, ...);

DBUS_EXPORT dbus_bool_t dbus_message_iter_init(DBusMessage *message, DBusMessageIter *iter);
DBUS_EXPORT dbus_bool_t dbus_message_iter_next(DBusMessageIter *iter);
DBUS_EXPORT int dbus_message_iter_get_arg_type(DBusMessageIter *iter);
DBUS_EXPORT int dbus_message_iter_get_element_type(DBusMessageIter *iter);
DBUS_EXPORT char *dbus_message_iter_get_signature(DBusMessageIter *iter);
DBUS_EXPORT void dbus_message_iter_recurse(DBusMessageIter *iter, DBusMessageIter *sub);
DBUS_EXPORT void dbus_message_iter_get_basic(DBusMessageIter *iter, void *value);
DBUS_EXPORT void dbus_message_iter_get_fixed_array(DBusMessageIter *iter, void *value,
                                                   int *n_elements);

DBUS_EXPORT void dbus_message_iter_init_append(DBusMessage *message, DBusMessageIter *iter);
DBUS_EXPORT dbus_bool_t dbus_message_iter_append_basic(DBusMessageIter *iter, int type,
                                                       const void *value);
DBUS_EXPORT dbus_bool_t dbus_message_iter_append_fixed_array(DBusMessageIter *iter,
                                                             int element_type, const void *value,
                                                             int n_elements);
DBUS_EXPORT dbus_bool_t dbus_message_iter_open_container(DBusMessageIter *iter, int type,
                                                         const char *contained_signature,
                                                         DBusMessageIter *sub);
DBUS_EXPORT dbus_bool_t dbus_message_iter_close_container(DBusMessageIter *iter,
                                                          DBusMessageIter *sub);
DBUS_EXPORT void dbus_message_iter_abandon_container(DBusMessageIter *iter, DBusMessageIter *sub);

/* ----------------------------------------------------------- connection */

typedef struct DBusConnection DBusConnection;
typedef struct DBusPendingCall DBusPendingCall;
typedef struct DBusWatch DBusWatch;
typedef struct DBusTimeout DBusTimeout;

typedef enum {
  DBUS_HANDLER_RESULT_HANDLED = 0,
  DBUS_HANDLER_RESULT_NOT_YET_HANDLED = 1,
  DBUS_HANDLER_RESULT_NEED_MEMORY = 2
} DBusHandlerResult;

typedef enum {
  DBUS_DISPATCH_DATA_REMAINS = 0,
  DBUS_DISPATCH_COMPLETE = 1,
  DBUS_DISPATCH_NEED_MEMORY = 2
} DBusDispatchStatus;

typedef enum {
  DBUS_WATCH_READABLE = 1 << 0,
  DBUS_WATCH_WRITABLE = 1 << 1,
  DBUS_WATCH_ERROR    = 1 << 2,
  DBUS_WATCH_HANGUP   = 1 << 3
} DBusWatchFlags;

typedef dbus_bool_t (*DBusAddWatchFunction)(DBusWatch *watch, void *data);
typedef void (*DBusWatchToggledFunction)(DBusWatch *watch, void *data);
typedef void (*DBusRemoveWatchFunction)(DBusWatch *watch, void *data);
typedef dbus_bool_t (*DBusAddTimeoutFunction)(DBusTimeout *timeout, void *data);
typedef void (*DBusTimeoutToggledFunction)(DBusTimeout *timeout, void *data);
typedef void (*DBusRemoveTimeoutFunction)(DBusTimeout *timeout, void *data);
typedef void (*DBusWakeupMainFunction)(void *data);
typedef void (*DBusDispatchStatusFunction)(DBusConnection *connection,
                                           DBusDispatchStatus new_status, void *data);
typedef DBusHandlerResult (*DBusHandleMessageFunction)(DBusConnection *connection,
                                                       DBusMessage *message, void *user_data);
typedef void (*DBusPendingCallNotifyFunction)(DBusPendingCall *pending, void *user_data);
typedef void (*DBusObjectPathUnregisterFunction)(DBusConnection *connection, void *user_data);
typedef DBusHandlerResult (*DBusObjectPathMessageFunction)(DBusConnection *connection,
                                                           DBusMessage *message, void *user_data);

typedef struct DBusObjectPathVTable DBusObjectPathVTable;
struct DBusObjectPathVTable {
  DBusObjectPathUnregisterFunction unregister_function;
  DBusObjectPathMessageFunction message_function;
  void (*dbus_internal_pad1)(void *);
  void (*dbus_internal_pad2)(void *);
  void (*dbus_internal_pad3)(void *);
  void (*dbus_internal_pad4)(void *);
};

DBUS_EXPORT DBusConnection *dbus_connection_ref(DBusConnection *connection);
DBUS_EXPORT void dbus_connection_unref(DBusConnection *connection);
DBUS_EXPORT void dbus_connection_close(DBusConnection *connection);
DBUS_EXPORT dbus_bool_t dbus_connection_get_is_connected(DBusConnection *connection);
DBUS_EXPORT dbus_bool_t dbus_connection_get_unix_fd(DBusConnection *connection, int *fd);
DBUS_EXPORT void dbus_connection_set_exit_on_disconnect(DBusConnection *connection,
                                                        dbus_bool_t exit_on_disconnect);

DBUS_EXPORT dbus_bool_t dbus_connection_send(DBusConnection *connection, DBusMessage *message,
                                             dbus_uint32_t *client_serial);
DBUS_EXPORT dbus_bool_t dbus_connection_send_with_reply(DBusConnection *connection,
                                                        DBusMessage *message,
                                                        DBusPendingCall **pending_return,
                                                        int timeout_milliseconds);
DBUS_EXPORT DBusMessage *dbus_connection_send_with_reply_and_block(DBusConnection *connection,
                                                                    DBusMessage *message,
                                                                    int timeout_milliseconds,
                                                                    DBusError *error);
DBUS_EXPORT void dbus_connection_flush(DBusConnection *connection);
DBUS_EXPORT dbus_bool_t dbus_connection_has_messages_to_send(DBusConnection *connection);

DBUS_EXPORT dbus_bool_t dbus_connection_read_write(DBusConnection *connection,
                                                   int timeout_milliseconds);
DBUS_EXPORT dbus_bool_t dbus_connection_read_write_dispatch(DBusConnection *connection,
                                                            int timeout_milliseconds);
DBUS_EXPORT DBusMessage *dbus_connection_pop_message(DBusConnection *connection);
DBUS_EXPORT DBusDispatchStatus dbus_connection_get_dispatch_status(DBusConnection *connection);
DBUS_EXPORT DBusDispatchStatus dbus_connection_dispatch(DBusConnection *connection);
DBUS_EXPORT void dbus_connection_set_dispatch_status_function(DBusConnection *connection,
                                                              DBusDispatchStatusFunction function,
                                                              void *data,
                                                              DBusFreeFunction free_data_function);

DBUS_EXPORT dbus_bool_t dbus_connection_set_watch_functions(DBusConnection *connection,
                                                            DBusAddWatchFunction add_function,
                                                            DBusRemoveWatchFunction remove_function,
                                                            DBusWatchToggledFunction toggled_function,
                                                            void *data,
                                                            DBusFreeFunction free_data_function);
DBUS_EXPORT dbus_bool_t dbus_connection_set_timeout_functions(DBusConnection *connection,
                                                              DBusAddTimeoutFunction add_function,
                                                              DBusRemoveTimeoutFunction remove_function,
                                                              DBusTimeoutToggledFunction toggled_function,
                                                              void *data,
                                                              DBusFreeFunction free_data_function);

DBUS_EXPORT dbus_bool_t dbus_connection_add_filter(DBusConnection *connection,
                                                   DBusHandleMessageFunction function,
                                                   void *user_data,
                                                   DBusFreeFunction free_data_function);
DBUS_EXPORT void dbus_connection_remove_filter(DBusConnection *connection,
                                               DBusHandleMessageFunction function,
                                               void *user_data);
DBUS_EXPORT dbus_bool_t dbus_connection_register_object_path(DBusConnection *connection,
                                                             const char *path,
                                                             const DBusObjectPathVTable *vtable,
                                                             void *user_data);
DBUS_EXPORT dbus_bool_t dbus_connection_try_register_object_path(
  DBusConnection *connection, const char *path, const DBusObjectPathVTable *vtable,
  void *user_data, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_connection_register_fallback(DBusConnection *connection,
                                                          const char *path,
                                                          const DBusObjectPathVTable *vtable,
                                                          void *user_data);
DBUS_EXPORT dbus_bool_t dbus_connection_try_register_fallback(DBusConnection *connection,
                                                              const char *path,
                                                              const DBusObjectPathVTable *vtable,
                                                              void *user_data, DBusError *error);
DBUS_EXPORT DBusConnection *dbus_connection_open(const char *address, DBusError *error);
DBUS_EXPORT DBusConnection *dbus_connection_open_private(const char *address, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_connection_get_socket(DBusConnection *connection, int *fd);
DBUS_EXPORT dbus_bool_t dbus_connection_can_send_type(DBusConnection *connection, int type);
DBUS_EXPORT dbus_bool_t dbus_connection_allocate_data_slot(dbus_int32_t *slot_p);
DBUS_EXPORT void dbus_connection_free_data_slot(dbus_int32_t *slot_p);
DBUS_EXPORT dbus_bool_t dbus_connection_set_data(DBusConnection *connection, dbus_int32_t slot,
                                                 void *data, DBusFreeFunction free_data_func);
DBUS_EXPORT void *dbus_connection_get_data(DBusConnection *connection, dbus_int32_t slot);
DBUS_EXPORT void dbus_connection_set_wakeup_main_function(DBusConnection *connection,
                                                          DBusWakeupMainFunction wakeup_main_function,
                                                          void *data,
                                                          DBusFreeFunction free_data_function);
DBUS_EXPORT dbus_bool_t dbus_connection_unregister_object_path(DBusConnection *connection,
                                                               const char *path);
/* Exported by libdbus for dbus-run-session and the like; the real header keeps it private. */
DBUS_EXPORT dbus_bool_t dbus_setenv(const char *variable, const char *value);
DBUS_EXPORT void dbus_connection_set_builtin_filters_enabled(DBusConnection *connection,
                                                               dbus_bool_t enabled);
DBUS_EXPORT dbus_bool_t dbus_connection_get_object_path_data(DBusConnection *connection,
                                                              const char *path, void **data_p);
DBUS_EXPORT dbus_bool_t dbus_connection_list_registered(DBusConnection *connection,
                                                         const char *parent_path,
                                                         char ***child_entries);

/* -------------------------------------------------------- pending calls */

DBUS_EXPORT DBusPendingCall *dbus_pending_call_ref(DBusPendingCall *pending);
DBUS_EXPORT void dbus_pending_call_unref(DBusPendingCall *pending);
DBUS_EXPORT dbus_bool_t dbus_pending_call_set_notify(DBusPendingCall *pending,
                                                     DBusPendingCallNotifyFunction function,
                                                     void *user_data,
                                                     DBusFreeFunction free_user_data);
DBUS_EXPORT void dbus_pending_call_cancel(DBusPendingCall *pending);
DBUS_EXPORT dbus_bool_t dbus_pending_call_get_completed(DBusPendingCall *pending);
DBUS_EXPORT DBusMessage *dbus_pending_call_steal_reply(DBusPendingCall *pending);

/* --------------------------------------------------------- watch, timeout */

DBUS_EXPORT int dbus_watch_get_unix_fd(DBusWatch *watch);
DBUS_EXPORT int dbus_watch_get_socket(DBusWatch *watch);
DBUS_EXPORT unsigned int dbus_watch_get_flags(DBusWatch *watch);
DBUS_EXPORT void *dbus_watch_get_data(DBusWatch *watch);
DBUS_EXPORT void dbus_watch_set_data(DBusWatch *watch, void *data, DBusFreeFunction free_data_function);
DBUS_EXPORT dbus_bool_t dbus_watch_get_enabled(DBusWatch *watch);
DBUS_EXPORT dbus_bool_t dbus_watch_handle(DBusWatch *watch, unsigned int flags);

DBUS_EXPORT int dbus_timeout_get_interval(DBusTimeout *timeout);
DBUS_EXPORT void *dbus_timeout_get_data(DBusTimeout *timeout);
DBUS_EXPORT void dbus_timeout_set_data(DBusTimeout *timeout, void *data,
                                       DBusFreeFunction free_data_function);
DBUS_EXPORT dbus_bool_t dbus_timeout_handle(DBusTimeout *timeout);
DBUS_EXPORT dbus_bool_t dbus_timeout_get_enabled(DBusTimeout *timeout);

/* ------------------------------------------------------------------ bus */

typedef enum {
  DBUS_BUS_SESSION,
  DBUS_BUS_SYSTEM,
  DBUS_BUS_STARTER
} DBusBusType;

DBUS_EXPORT DBusConnection *dbus_bus_get(DBusBusType type, DBusError *error);
DBUS_EXPORT DBusConnection *dbus_bus_get_private(DBusBusType type, DBusError *error);
DBUS_EXPORT const char *dbus_bus_get_unique_name(DBusConnection *connection);
DBUS_EXPORT dbus_bool_t dbus_bus_register(DBusConnection *connection, DBusError *error);
DBUS_EXPORT int dbus_bus_release_name(DBusConnection *connection, const char *name, DBusError *error);
DBUS_EXPORT int dbus_bus_request_name(DBusConnection *connection, const char *name,
                                      unsigned int flags, DBusError *error);
DBUS_EXPORT dbus_bool_t dbus_bus_name_has_owner(DBusConnection *connection, const char *name,
                                                DBusError *error);
DBUS_EXPORT void dbus_bus_add_match(DBusConnection *connection, const char *rule, DBusError *error);
DBUS_EXPORT void dbus_bus_remove_match(DBusConnection *connection, const char *rule,
                                       DBusError *error);

#ifdef __cplusplus
}
#endif

#endif /* DBUS_H */
