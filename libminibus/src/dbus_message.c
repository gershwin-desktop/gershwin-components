/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "internal.h"

#include <fcntl.h>
#include <stdarg.h>
#include <string.h>
#include <unistd.h>

/* ---------------------------------------------------------------- basics */

DBusMessage *lmb_message_new(int type)
{
    DBusMessage *m = calloc(1, sizeof *m);
    if (!m) {
        return NULL;
    }
    m->refs = 1;
    m->type = type;
    m->big = lmb_host_big();
    m->sig = strdup("");
    m->sigcap = 1;
    if (!m->sig) {
        free(m);
        return NULL;
    }
    return m;
}

bool lmb_message_set_str(char **field, const char *value)
{
    char *copy = NULL;
    if (value) {
        copy = strdup(value);
        if (!copy) {
            return false;
        }
    }
    free(*field);
    *field = copy;
    return true;
}

DBusMessage *dbus_message_ref(DBusMessage *m)
{
    __atomic_add_fetch(&m->refs, 1, __ATOMIC_RELAXED);
    return m;
}

void dbus_message_unref(DBusMessage *m)
{
    if (!m || __atomic_sub_fetch(&m->refs, 1, __ATOMIC_ACQ_REL) != 0) {
        return;
    }
    free(m->path);
    free(m->interface);
    free(m->member);
    free(m->error_name);
    free(m->destination);
    free(m->sender);
    free(m->sig);
    free(m->body);
    for (int i = 0; i < m->nfds; i++) {
        close(m->fds[i]);
    }
    free(m->fds);
    free(m);
}

DBusMessage *dbus_message_new_method_call(const char *bus_name, const char *path,
                                          const char *iface, const char *method)
{
    if (!path || !method || !mb_valid_object_path(path) || !mb_valid_member(method)
        || (iface && !mb_valid_interface(iface)) || (bus_name && !mb_valid_bus_name(bus_name))) {
        return NULL;
    }
    DBusMessage *m = lmb_message_new(DBUS_MESSAGE_TYPE_METHOD_CALL);
    if (m && lmb_message_set_str(&m->path, path) && lmb_message_set_str(&m->member, method)
        && lmb_message_set_str(&m->interface, iface)
        && lmb_message_set_str(&m->destination, bus_name)) {
        return m;
    }
    dbus_message_unref(m);
    return NULL;
}

DBusMessage *dbus_message_new_signal(const char *path, const char *iface, const char *name)
{
    if (!path || !iface || !name || !mb_valid_object_path(path) || !mb_valid_interface(iface)
        || !mb_valid_member(name)) {
        return NULL;
    }
    DBusMessage *m = lmb_message_new(DBUS_MESSAGE_TYPE_SIGNAL);
    if (m && lmb_message_set_str(&m->path, path) && lmb_message_set_str(&m->interface, iface)
        && lmb_message_set_str(&m->member, name)) {
        m->flags = MB_FLAG_NO_REPLY;
        return m;
    }
    dbus_message_unref(m);
    return NULL;
}

DBusMessage *dbus_message_new_method_return(DBusMessage *call)
{
    DBusMessage *m = lmb_message_new(DBUS_MESSAGE_TYPE_METHOD_RETURN);
    if (m && lmb_message_set_str(&m->destination, call->sender)) {
        m->flags = MB_FLAG_NO_REPLY;
        m->reply_serial = call->serial;
        m->has_reply_serial = true;
        return m;
    }
    dbus_message_unref(m);
    return NULL;
}

DBusMessage *lmb_message_error_reply(uint32_t reply_serial, const char *dest, const char *name,
                                     const char *text)
{
    DBusMessage *m = lmb_message_new(DBUS_MESSAGE_TYPE_ERROR);
    if (m && lmb_message_set_str(&m->destination, dest)
        && lmb_message_set_str(&m->error_name, name)) {
        m->flags = MB_FLAG_NO_REPLY;
        m->reply_serial = reply_serial;
        m->has_reply_serial = true;
        if (text) {
            DBusMessageIter it;
            dbus_message_iter_init_append(m, &it);
            if (!dbus_message_iter_append_basic(&it, DBUS_TYPE_STRING, &text)) {
                dbus_message_unref(m);
                return NULL;
            }
        }
        return m;
    }
    dbus_message_unref(m);
    return NULL;
}

DBusMessage *dbus_message_new_error(DBusMessage *reply_to, const char *error_name,
                                    const char *error_message)
{
    if (!error_name || !mb_valid_interface(error_name)) {
        return NULL;
    }
    return lmb_message_error_reply(reply_to->serial, reply_to->sender, error_name, error_message);
}

int dbus_message_get_type(DBusMessage *m) { return m->type; }
const char *dbus_message_get_path(DBusMessage *m) { return m->path; }
const char *dbus_message_get_interface(DBusMessage *m) { return m->interface; }
const char *dbus_message_get_member(DBusMessage *m) { return m->member; }
const char *dbus_message_get_sender(DBusMessage *m) { return m->sender; }
const char *dbus_message_get_error_name(DBusMessage *m) { return m->error_name; }
const char *dbus_message_get_signature(DBusMessage *m) { return m->sig; }

dbus_bool_t dbus_message_get_no_reply(DBusMessage *m)
{
    return (m->flags & MB_FLAG_NO_REPLY) != 0;
}

void dbus_message_set_no_reply(DBusMessage *m, dbus_bool_t no_reply)
{
    if (no_reply) {
        m->flags |= MB_FLAG_NO_REPLY;
    } else {
        m->flags &= (uint8_t)~MB_FLAG_NO_REPLY;
    }
}

dbus_bool_t dbus_message_has_signature(DBusMessage *m, const char *signature)
{
    return strcmp(m->sig, signature) == 0;
}

dbus_bool_t dbus_message_is_signal(DBusMessage *m, const char *iface, const char *name)
{
    return m->type == DBUS_MESSAGE_TYPE_SIGNAL && m->interface && m->member
           && strcmp(m->interface, iface) == 0 && strcmp(m->member, name) == 0;
}

/* ------------------------------------------------------------------ wire */

DBusMessage *lmb_message_from_wire(const mb_msg *v, const uint8_t *packet, int *fds, int nfds)
{
    DBusMessage *m = lmb_message_new(v->type);
    if (!m) {
        return NULL;
    }
    m->flags = v->flags;
    m->serial = v->serial;
    m->reply_serial = v->reply_serial;
    m->has_reply_serial = v->has_reply_serial;
    m->big = v->big;
    bool ok = lmb_message_set_str(&m->path, v->path) && lmb_message_set_str(&m->interface, v->interface)
              && lmb_message_set_str(&m->member, v->member)
              && lmb_message_set_str(&m->error_name, v->error_name)
              && lmb_message_set_str(&m->destination, v->destination)
              && lmb_message_set_str(&m->sender, v->sender)
              && lmb_message_set_str(&m->sig, v->signature ? v->signature : "");
    if (ok) {
        m->siglen = strlen(m->sig);
        m->sigcap = m->siglen + 1;
        if (v->body_len) {
            m->body = malloc(v->body_len);
            ok = m->body != NULL;
            if (ok) {
                memcpy(m->body, packet + v->body_off, v->body_len);
                m->blen = m->bcap = v->body_len;
            }
        }
    }
    if (ok && v->unix_fds) {
        if ((int)v->unix_fds > nfds) {
            ok = false;
        } else {
            m->fds = malloc(sizeof(int) * v->unix_fds);
            ok = m->fds != NULL;
            if (ok) {
                memcpy(m->fds, fds, sizeof(int) * v->unix_fds);
                m->nfds = (int)v->unix_fds;
            }
        }
    }
    if (!ok) {
        dbus_message_unref(m);
        return NULL;
    }
    return m;
}

mb_msg *lmb_message_to_wire(DBusMessage *m, uint32_t serial)
{
    mb_msg_spec s;
    memset(&s, 0, sizeof s);
    m->serial = serial;
    s.big = m->big;
    s.type = (uint8_t)m->type;
    s.flags = m->flags;
    s.serial = serial;
    s.reply_serial = m->reply_serial;
    s.has_reply_serial = m->has_reply_serial;
    s.path = m->path;
    s.interface = m->interface;
    s.member = m->member;
    s.error_name = m->error_name;
    s.destination = m->destination;
    s.signature = m->sig;
    s.unix_fds = (uint32_t)m->nfds;
    s.body = m->body;
    s.body_len = m->blen;
    return mb_msg_build(&s);
}

/* ---------------------------------------------------------------- reading */

#define MODE_READ 1
#define MODE_WRITE 2
enum { K_TOP, K_ARRAY, K_VARIANT, K_STRUCT, K_DICT };

typedef struct {
    int mode, kind;
    const DBusMessage *msg;
    size_t pos, end;
    const char *sig, *sig_end;
} rit;

typedef struct {
    int mode, kind;
    DBusMessage *msg;
    char *sig;
    size_t siglen;
    int count;
    size_t len_off, data_start, rollback;
} wit;

/* libdbus defines DBusMessageIter as 72 bytes. Programs built against the real
 * header pass iterators of that size, so the state must fit in it. */
_Static_assert(sizeof(rit) <= 72, "reader state fits the iterator of the real header");
_Static_assert(sizeof(wit) <= 72, "writer state fits the iterator of the real header");

static size_t align_up(size_t p, size_t a)
{
    return (p + a - 1) & ~(a - 1);
}

static uint32_t rd32(const DBusMessage *m, size_t p)
{
    uint32_t v;
    memcpy(&v, m->body + p, 4);
    return m->big == lmb_host_big() ? v : __builtin_bswap32(v);
}

static uint64_t rd64(const DBusMessage *m, size_t p)
{
    uint64_t v;
    memcpy(&v, m->body + p, 8);
    return m->big == lmb_host_big() ? v : __builtin_bswap64(v);
}

static uint16_t rd16(const DBusMessage *m, size_t p)
{
    uint16_t v;
    memcpy(&v, m->body + p, 2);
    return m->big == lmb_host_big() ? v : __builtin_bswap16(v);
}

/* Advance *pp over one value of the type at s. */
static bool skip_one(const DBusMessage *m, const char *s, const char *se, size_t *pp)
{
    size_t p = align_up(*pp, lmb_type_align(*s)), n = m->blen;
    switch (*s) {
    case 'y':
        p += 1;
        break;
    case 'n': case 'q':
        p += 2;
        break;
    case 'b': case 'i': case 'u': case 'h':
        p += 4;
        break;
    case 'x': case 't': case 'd':
        p += 8;
        break;
    case 's': case 'o':
        if (p + 4 > n) {
            return false;
        }
        p += 4 + (size_t)rd32(m, p) + 1;
        break;
    case 'g':
        if (p + 1 > n) {
            return false;
        }
        p += 1 + (size_t)m->body[p] + 1;
        break;
    case 'a': {
        if (p + 4 > n) {
            return false;
        }
        uint32_t len = rd32(m, p);
        p = align_up(p + 4, lmb_type_align(s[1])) + len;
        break;
    }
    case '(': case '{':
        for (const char *q = s + 1; q < se && *q != ')' && *q != '}'; q = lmb_type_end(q, se)) {
            if (!skip_one(m, q, se, &p)) {
                return false;
            }
        }
        break;
    case 'v': {
        if (p + 1 > n) {
            return false;
        }
        size_t len = m->body[p];
        const char *vs = (const char *)m->body + p + 1;
        p += 1 + len + 1;
        if (p > n || !skip_one(m, vs, vs + len, &p)) {
            return false;
        }
        break;
    }
    default:
        return false;
    }
    if (p > n) {
        return false;
    }
    *pp = p;
    return true;
}

static int rit_type(const rit *r)
{
    if (r->kind == K_ARRAY ? r->pos >= r->end : r->sig >= r->sig_end) {
        return DBUS_TYPE_INVALID;
    }
    return lmb_type_code(*r->sig);
}

dbus_bool_t dbus_message_iter_init(DBusMessage *m, DBusMessageIter *iter)
{
    rit *r = (rit *)iter;
    memset(r, 0, sizeof *r);
    r->mode = MODE_READ;
    r->kind = K_TOP;
    r->msg = m;
    r->end = m->blen;
    r->sig = m->sig;
    r->sig_end = m->sig + m->siglen;
    return rit_type(r) != DBUS_TYPE_INVALID;
}

int dbus_message_iter_get_arg_type(DBusMessageIter *iter)
{
    rit *r = (rit *)iter;
    return r->mode == MODE_READ ? rit_type(r) : DBUS_TYPE_INVALID;
}

dbus_bool_t dbus_message_iter_next(DBusMessageIter *iter)
{
    rit *r = (rit *)iter;
    if (r->mode != MODE_READ || rit_type(r) == DBUS_TYPE_INVALID) {
        return FALSE;
    }
    if (!skip_one(r->msg, r->sig, r->sig_end, &r->pos)) {
        r->pos = r->end;
        r->sig = r->sig_end;
        return FALSE;
    }
    if (r->kind != K_ARRAY) {
        r->sig = lmb_type_end(r->sig, r->sig_end);
    }
    return rit_type(r) != DBUS_TYPE_INVALID;
}

int dbus_message_iter_get_element_type(DBusMessageIter *iter)
{
    rit *r = (rit *)iter;
    if (rit_type(r) != DBUS_TYPE_ARRAY) {
        return DBUS_TYPE_INVALID;
    }
    return lmb_type_code(r->sig[1]);
}

char *dbus_message_iter_get_signature(DBusMessageIter *iter)
{
    rit *r = (rit *)iter;
    return strndup(r->sig, (size_t)(r->sig_end - r->sig));
}

void dbus_message_iter_recurse(DBusMessageIter *iter, DBusMessageIter *sub)
{
    rit *r = (rit *)iter;
    rit s;
    memset(&s, 0, sizeof s);
    s.mode = MODE_READ;
    s.msg = r->msg;
    s.end = r->end;
    const char *te = lmb_type_end(r->sig, r->sig_end);
    switch (*r->sig) {
    case 'a': {
        size_t p = align_up(r->pos, 4);
        size_t len = rd32(r->msg, p);
        s.kind = K_ARRAY;
        s.sig = r->sig + 1;
        s.sig_end = te;
        s.pos = align_up(p + 4, lmb_type_align(*s.sig));
        s.end = s.pos + len;
        break;
    }
    case 'v': {
        size_t len = r->msg->body[r->pos];
        s.kind = K_VARIANT;
        s.sig = (const char *)r->msg->body + r->pos + 1;
        s.sig_end = s.sig + len;
        s.pos = r->pos + 1 + len + 1;
        break;
    }
    case '(': case '{':
        s.kind = *r->sig == '(' ? K_STRUCT : K_DICT;
        s.sig = r->sig + 1;
        s.sig_end = te - 1;
        s.pos = align_up(r->pos, 8);
        break;
    default:
        s.kind = K_TOP;
        break;
    }
    *(rit *)sub = s;
}

void dbus_message_iter_get_basic(DBusMessageIter *iter, void *value)
{
    rit *r = (rit *)iter;
    const DBusMessage *m = r->msg;
    if (r->mode != MODE_READ || rit_type(r) == DBUS_TYPE_INVALID) {
        return;
    }
    size_t p = align_up(r->pos, lmb_type_align(*r->sig));
    switch (*r->sig) {
    case 'y':
        *(uint8_t *)value = m->body[p];
        break;
    case 'n': case 'q':
        *(uint16_t *)value = rd16(m, p);
        break;
    case 'b':
        *(dbus_bool_t *)value = rd32(m, p) != 0;
        break;
    case 'i': case 'u':
        *(uint32_t *)value = rd32(m, p);
        break;
    case 'x': case 't': case 'd':
        *(uint64_t *)value = rd64(m, p);
        break;
    case 's': case 'o':
        *(const char **)value = (const char *)m->body + p + 4;
        break;
    case 'g':
        *(const char **)value = (const char *)m->body + p + 1;
        break;
    case 'h': {
        uint32_t idx = rd32(m, p);
        *(int *)value = idx < (uint32_t)m->nfds ? fcntl(m->fds[idx], F_DUPFD_CLOEXEC, 3) : -1;
        break;
    }
    default:
        break;
    }
}

static size_t fixed_size(char c)
{
    switch (c) {
    case 'y': return 1;
    case 'n': case 'q': return 2;
    case 'b': case 'i': case 'u': case 'h': return 4;
    case 'x': case 't': case 'd': return 8;
    default: return 0;
    }
}

void dbus_message_iter_get_fixed_array(DBusMessageIter *iter, void *value, int *n_elements)
{
    rit *r = (rit *)iter;
    size_t sz = r->kind == K_ARRAY ? fixed_size(*r->sig) : 0;
    if (r->mode != MODE_READ || sz == 0) {
        *(const void **)value = NULL;
        *n_elements = 0;
        return;
    }
    *(const void **)value = r->msg->body + r->pos;
    *n_elements = (int)((r->end - r->pos) / sz);
}

/* ---------------------------------------------------------------- writing */

static bool body_reserve(DBusMessage *m, size_t extra)
{
    if (m->blen + extra <= m->bcap) {
        return true;
    }
    size_t cap = m->bcap ? m->bcap : 64;
    while (cap < m->blen + extra) {
        cap *= 2;
    }
    uint8_t *p = realloc(m->body, cap);
    if (!p) {
        return false;
    }
    m->body = p;
    m->bcap = cap;
    return true;
}

static bool body_pad(DBusMessage *m, size_t a)
{
    size_t pad = align_up(m->blen, a) - m->blen;
    if (!body_reserve(m, pad)) {
        return false;
    }
    if (pad) {
        memset(m->body + m->blen, 0, pad);
        m->blen += pad;
    }
    return true;
}

static bool body_put(DBusMessage *m, const void *d, size_t n)
{
    if (!body_reserve(m, n)) {
        return false;
    }
    if (n) {
        memcpy(m->body + m->blen, d, n);
    }
    m->blen += n;
    return true;
}

static bool sig_cat(char **sig, size_t *len, const char *add, size_t n, size_t *cap)
{
    if (*len + n + 1 > *cap) {
        size_t c = (*len + n + 1) * 2;
        char *p = realloc(*sig, c);
        if (!p) {
            return false;
        }
        *sig = p;
        *cap = c;
    }
    memcpy(*sig + *len, add, n);
    *len += n;
    (*sig)[*len] = 0;
    return true;
}

void dbus_message_iter_init_append(DBusMessage *m, DBusMessageIter *iter)
{
    wit *w = (wit *)iter;
    memset(w, 0, sizeof *w);
    w->mode = MODE_WRITE;
    w->kind = K_TOP;
    w->msg = m;
}

/* May a value of this complete type be written at this level now? */
static bool w_check(const wit *w, const char *t, size_t n)
{
    switch (w->kind) {
    case K_STRUCT:
        return true;
    case K_DICT:
        return w->count < 2 && (w->count == 1 || (n == 1 && dbus_type_is_basic(t[0])));
    case K_ARRAY:
        return n == w->siglen && memcmp(w->sig, t, n) == 0;
    case K_VARIANT:
        return w->count == 0 && n == w->siglen && memcmp(w->sig, t, n) == 0;
    default:
        return w->msg->siglen + n <= DBUS_MAXIMUM_SIGNATURE_LENGTH;
    }
}

static bool w_commit(wit *w, const char *t, size_t n)
{
    w->count++;
    if (w->kind == K_TOP) {
        return sig_cat(&w->msg->sig, &w->msg->siglen, t, n, &w->msg->sigcap);
    }
    if (w->kind == K_STRUCT || w->kind == K_DICT) {
        size_t cap = w->siglen + n + 1;
        char *p = realloc(w->sig, cap);
        if (!p) {
            return false;
        }
        w->sig = p;
        memcpy(w->sig + w->siglen, t, n);
        w->siglen += n;
        w->sig[w->siglen] = 0;
    }
    return true;
}

static bool put_string(DBusMessage *m, const char *s, bool lenbyte)
{
    size_t n = strlen(s);
    uint32_t l32 = (uint32_t)n;
    uint8_t l8 = (uint8_t)n;
    return body_pad(m, lenbyte ? 1 : 4) && body_put(m, lenbyte ? (void *)&l8 : (void *)&l32, lenbyte ? 1 : 4)
           && body_put(m, s, n + 1);
}

dbus_bool_t dbus_message_iter_append_basic(DBusMessageIter *iter, int type, const void *value)
{
    wit *w = (wit *)iter;
    char c = (char)type;
    if (w->mode != MODE_WRITE || !dbus_type_is_basic(type) || !w_check(w, &c, 1)) {
        return FALSE;
    }
    DBusMessage *m = w->msg;
    bool ok;
    switch (c) {
    case 'y':
        ok = body_put(m, value, 1);
        break;
    case 'n': case 'q':
        ok = body_pad(m, 2) && body_put(m, value, 2);
        break;
    case 'i': case 'u':
        ok = body_pad(m, 4) && body_put(m, value, 4);
        break;
    case 'b': {
        uint32_t v = *(const dbus_bool_t *)value ? 1 : 0;
        ok = body_pad(m, 4) && body_put(m, &v, 4);
        break;
    }
    case 'x': case 't': case 'd':
        ok = body_pad(m, 8) && body_put(m, value, 8);
        break;
    case 's': case 'o': case 'g': {
        const char *s = *(const char *const *)value;
        if (!s) {
            return FALSE;
        }
        size_t n = strlen(s);
        if (c == 's' ? !mb_valid_utf8((const uint8_t *)s, n)
                     : c == 'o' ? !mb_valid_object_path(s)
                                : (n > DBUS_MAXIMUM_SIGNATURE_LENGTH || !mb_valid_signature(s, n))) {
            return FALSE;
        }
        ok = put_string(m, s, c == 'g');
        break;
    }
    case 'h': {
        int fd = fcntl(*(const int *)value, F_DUPFD_CLOEXEC, 3);
        if (fd < 0) {
            return FALSE;
        }
        int *nf = realloc(m->fds, sizeof(int) * (size_t)(m->nfds + 1));
        if (!nf) {
            close(fd);
            return FALSE;
        }
        m->fds = nf;
        m->fds[m->nfds] = fd;
        uint32_t idx = (uint32_t)m->nfds++;
        ok = body_pad(m, 4) && body_put(m, &idx, 4);
        break;
    }
    default:
        return FALSE;
    }
    return ok && w_commit(w, &c, 1);
}

dbus_bool_t dbus_message_iter_append_fixed_array(DBusMessageIter *iter, int element_type,
                                                 const void *value, int n_elements)
{
    wit *w = (wit *)iter;
    size_t sz = fixed_size((char)element_type);
    if (w->mode != MODE_WRITE || w->kind != K_ARRAY || sz == 0 || element_type == 'h'
        || w->siglen != 1 || w->sig[0] != (char)element_type || n_elements < 0) {
        return FALSE;
    }
    const void *data = *(const void *const *)value;
    return body_put(w->msg, data, sz * (size_t)n_elements);
}

dbus_bool_t dbus_message_iter_open_container(DBusMessageIter *iter, int type,
                                             const char *contained_signature, DBusMessageIter *sub)
{
    wit *p = (wit *)iter;
    wit s;
    memset(&s, 0, sizeof s);
    if (p->mode != MODE_WRITE) {
        return FALSE;
    }
    DBusMessage *m = p->msg;
    s.mode = MODE_WRITE;
    s.msg = m;
    s.rollback = m->blen;
    size_t cl = contained_signature ? strlen(contained_signature) : 0;
    bool ok;
    if (type == DBUS_TYPE_ARRAY || type == DBUS_TYPE_VARIANT) {
        if (!contained_signature || cl > DBUS_MAXIMUM_SIGNATURE_LENGTH - 2) {
            return FALSE;
        }
        /* An element type may be a dict entry, which is only valid behind an 'a'. */
        char t[DBUS_MAXIMUM_SIGNATURE_LENGTH + 2];
        t[0] = type == DBUS_TYPE_ARRAY ? 'a' : 'v';
        size_t tn = 1;
        if (type == DBUS_TYPE_ARRAY) {
            memcpy(t + 1, contained_signature, cl);
            tn += cl;
        }
        if (!mb_valid_single_type(type == DBUS_TYPE_ARRAY ? t : contained_signature,
                                  type == DBUS_TYPE_ARRAY ? tn : cl)) {
            return FALSE;
        }
        if (!w_check(p, t, tn)) {
            return FALSE;
        }
        s.sig = strdup(contained_signature);
        s.siglen = cl;
        if (!s.sig) {
            return FALSE;
        }
        if (type == DBUS_TYPE_ARRAY) {
            uint32_t zero = 0;
            s.kind = K_ARRAY;
            ok = body_pad(m, 4) && (s.len_off = m->blen, body_put(m, &zero, 4))
                 && body_pad(m, lmb_type_align(contained_signature[0]));
            s.data_start = m->blen;
        } else {
            s.kind = K_VARIANT;
            ok = put_string(m, contained_signature, true);
        }
    } else if (type == DBUS_TYPE_STRUCT || type == DBUS_TYPE_DICT_ENTRY) {
        if (contained_signature) {
            return FALSE;
        }
        s.kind = type == DBUS_TYPE_STRUCT ? K_STRUCT : K_DICT;
        ok = body_pad(m, 8);
    } else {
        return FALSE;
    }
    if (!ok) {
        m->blen = s.rollback;
        free(s.sig);
        return FALSE;
    }
    *(wit *)sub = s;
    return TRUE;
}

dbus_bool_t dbus_message_iter_close_container(DBusMessageIter *iter, DBusMessageIter *sub)
{
    wit *p = (wit *)iter, *s = (wit *)sub;
    DBusMessage *m = s->msg;
    bool ok = true;
    char *t = malloc(s->siglen + 4);
    size_t tn = 0;
    if (!t) {
        return FALSE;
    }
    switch (s->kind) {
    case K_ARRAY: {
        size_t len = m->blen - s->data_start;
        uint32_t v = (uint32_t)len;
        ok = len <= MB_MAX_ARRAY;
        if (ok) {
            memcpy(m->body + s->len_off, &v, 4);
        }
        t[tn++] = 'a';
        memcpy(t + tn, s->sig, s->siglen);
        tn += s->siglen;
        break;
    }
    case K_VARIANT:
        ok = s->count == 1;
        t[tn++] = 'v';
        break;
    case K_STRUCT:
        ok = s->siglen > 0;
        t[tn++] = '(';
        memcpy(t + tn, s->sig, s->siglen);
        tn += s->siglen;
        t[tn++] = ')';
        break;
    case K_DICT:
        ok = s->count == 2;
        t[tn++] = '{';
        memcpy(t + tn, s->sig, s->siglen);
        tn += s->siglen;
        t[tn++] = '}';
        break;
    default:
        ok = false;
        break;
    }
    ok = ok && w_check(p, t, tn) && w_commit(p, t, tn);
    free(t);
    free(s->sig);
    s->sig = NULL;
    s->mode = 0;
    return ok ? TRUE : FALSE;
}

void dbus_message_iter_abandon_container(DBusMessageIter *iter, DBusMessageIter *sub)
{
    (void)iter;
    wit *s = (wit *)sub;
    s->msg->blen = s->rollback;
    free(s->sig);
    s->sig = NULL;
    s->mode = 0;
}

/* ------------------------------------------------------------ varargs API */

static bool append_args_v(DBusMessage *m, int type, va_list ap)
{
    DBusMessageIter it;
    dbus_message_iter_init_append(m, &it);
    while (type != DBUS_TYPE_INVALID) {
        if (type == DBUS_TYPE_ARRAY) {
            int elem = va_arg(ap, int);
            const void *ptr = va_arg(ap, const void *);
            int n = va_arg(ap, int);
            char es[2] = { (char)elem, 0 };
            DBusMessageIter sub;
            if (!dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, es, &sub)) {
                return false;
            }
            bool ok;
            if (fixed_size((char)elem) && elem != 'h') {
                ok = dbus_message_iter_append_fixed_array(&sub, elem, ptr, n);
            } else if (elem == 's' || elem == 'o' || elem == 'g') {
                const char *const *strs = *(const char *const *const *)ptr;
                ok = true;
                for (int i = 0; ok && i < n; i++) {
                    ok = dbus_message_iter_append_basic(&sub, elem, &strs[i]);
                }
            } else {
                ok = false;
            }
            if (!ok) {
                dbus_message_iter_abandon_container(&it, &sub);
                return false;
            }
            if (!dbus_message_iter_close_container(&it, &sub)) {
                return false;
            }
        } else if (dbus_type_is_basic(type)) {
            /* libdbus takes a pointer to the value, also for strings and descriptors */
            const void *value = va_arg(ap, const void *);
            if (!dbus_message_iter_append_basic(&it, type, value)) {
                return false;
            }
        } else {
            return false;
        }
        type = va_arg(ap, int);
    }
    return true;
}

dbus_bool_t dbus_message_append_args(DBusMessage *m, int first_arg_type, ...)
{
    va_list ap;
    va_start(ap, first_arg_type);
    bool ok = append_args_v(m, first_arg_type, ap);
    va_end(ap);
    return ok ? TRUE : FALSE;
}

#define MAX_OWNED 32

static bool get_args_v(DBusMessage *m, DBusError *error, int type, va_list ap)
{
    DBusMessageIter it;
    char ***owned[MAX_OWNED];
    int nowned = 0, idx = 1;
    dbus_message_iter_init(m, &it);
    while (type != DBUS_TYPE_INVALID) {
        int cur = dbus_message_iter_get_arg_type(&it);
        if (cur != type) {
            goto mismatch;
        }
        if (type == DBUS_TYPE_ARRAY) {
            int elem = va_arg(ap, int);
            void *out = va_arg(ap, void *);
            int *n = va_arg(ap, int *);
            DBusMessageIter sub;
            if (dbus_message_iter_get_element_type(&it) != elem) {
                goto mismatch;
            }
            dbus_message_iter_recurse(&it, &sub);
            if (fixed_size((char)elem) && elem != 'h') {
                dbus_message_iter_get_fixed_array(&sub, out, n);
            } else if ((elem == 's' || elem == 'o' || elem == 'g') && nowned < MAX_OWNED) {
                int count = 0;
                DBusMessageIter c = sub;
                while (dbus_message_iter_get_arg_type(&c) != DBUS_TYPE_INVALID) {
                    count++;
                    dbus_message_iter_next(&c);
                }
                char **arr = calloc((size_t)count + 1, sizeof *arr);
                if (!arr) {
                    lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
                    goto fail;
                }
                for (int i = 0; i < count; i++) {
                    const char *s;
                    dbus_message_iter_get_basic(&sub, &s);
                    arr[i] = strdup(s);
                    dbus_message_iter_next(&sub);
                }
                *(char ***)out = arr;
                *n = count;
                owned[nowned++] = (char ***)out;
            } else {
                goto mismatch;
            }
        } else if (dbus_type_is_basic(type)) {
            void *out = va_arg(ap, void *);
            DBusBasicValue v;
            dbus_message_iter_get_basic(&it, &v);
            switch (type) {
            case 'y': *(uint8_t *)out = v.byt; break;
            case 'n': case 'q': *(uint16_t *)out = v.u16; break;
            case 'b': case 'i': case 'u': *(uint32_t *)out = v.u32; break;
            case 'x': case 't': case 'd': *(uint64_t *)out = v.u64; break;
            case 'h': *(int *)out = v.fd; break;
            default: *(const char **)out = v.str; break;
            }
        } else {
            goto mismatch;
        }
        dbus_message_iter_next(&it);
        idx++;
        type = va_arg(ap, int);
    }
    return true;

mismatch:
    lmb_set_error(error, DBUS_ERROR_INVALID_ARGS,
                  "Argument %d is specified to be of type \"%c\", but is actually of type \"%c\"",
                  idx, type, dbus_message_iter_get_arg_type(&it) ? dbus_message_iter_get_arg_type(&it) : '-');
fail:
    for (int i = 0; i < nowned; i++) {
        dbus_free_string_array(*owned[i]);
        *owned[i] = NULL;
    }
    return false;
}

dbus_bool_t dbus_message_get_args(DBusMessage *m, DBusError *error, int first_arg_type, ...)
{
    va_list ap;
    va_start(ap, first_arg_type);
    bool ok = get_args_v(m, error, first_arg_type, ap);
    va_end(ap);
    return ok ? TRUE : FALSE;
}
