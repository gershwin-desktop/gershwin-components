/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LMB_INTERNAL_H
#define LMB_INTERNAL_H

#ifndef _GNU_SOURCE
#define _GNU_SOURCE 1
#endif

#include <dbus/dbus.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>

/* The wire code is shared with the minibus daemon (../minibus/src/mb_msg.c). */
#include "mb.h"

struct DBusMessage {
    int refs;
    int type;
    uint8_t flags;
    uint32_t serial;
    uint32_t reply_serial;
    bool has_reply_serial;
    char *path, *interface, *member, *error_name, *destination, *sender;
    char *sig;                 /* never NULL */
    size_t siglen, sigcap;
    uint8_t *body;
    size_t blen, bcap;
    bool big;                  /* byte order of body */
    int *fds;                  /* owned descriptors, referenced by index from the body */
    int nfds;
};

/* dbus_message.c */
DBusMessage *lmb_message_new(int type);
bool lmb_message_set_str(char **field, const char *value);
/* Convert a validated wire message; takes the descriptors it needs from fds. */
DBusMessage *lmb_message_from_wire(const mb_msg *view, const uint8_t *packet, int *fds, int nfds);
mb_msg *lmb_message_to_wire(DBusMessage *m, uint32_t serial);
DBusMessage *lmb_message_error_reply(uint32_t reply_serial, const char *dest,
                                     const char *name, const char *text);

/* dbus_connection.c: used by the bus functions */
DBusConnection *lmb_connection_open(const char *address, DBusError *error);
void lmb_connection_set_unique_name(DBusConnection *c, const char *name);
DBusConnection *lmb_shared_ref(int slot);
/* Returns false (and leaves c alone) when another thread stored one first. */
bool lmb_shared_store(int slot, DBusConnection *c);

/* dbus_misc.c */
bool lmb_set_error(DBusError *e, const char *name, const char *fmt, ...)
    __attribute__((format(printf, 3, 4)));
int64_t lmb_now_ms(void);
bool lmb_host_big(void);
int lmb_type_code(char sigchar);                       /* '(' -> 'r', '{' -> 'e' */
const char *lmb_type_end(const char *s, const char *end); /* after one complete type */
size_t lmb_type_align(char sigchar);

#endif
