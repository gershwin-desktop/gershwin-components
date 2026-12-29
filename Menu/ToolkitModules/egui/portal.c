/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What rfd, the file dialog library of the egui programs, calls of libdbus,
 * answered by the desktop's panels over Distributed Objects instead of by a
 * portal over D-Bus.  egui/dialogs.c hands this library to rfd when it opens
 * libdbus.
 *
 * rfd builds a call of OpenFile or SaveFile of the FileChooser portal, sends
 * it and waits for the Response signal of the request it names.  Here a
 * message is a tree of values in memory and nothing goes over a bus: sending
 * the call shows the panel, and the signal is made from its answer.  Only the
 * functions and the types of values rfd uses are there, each under its name
 * in libdbus with gad_ in front. */

#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "gad.h"
#include "panelclient.h"

#define EXPORT __attribute__((visibility("default")))
/* How long the server has to say that it is there. */
#define CONNECT_MS 200
#define MAX_FILTERS 64
#define UNIQUE_NAME ":1.gad"
#define REQUEST_PATH "/org/freedesktop/portal/desktop/request/1_gad/"

enum
{
  TYPE_INVALID = 0,
  TYPE_ARRAY = 'a',
  TYPE_BOOLEAN = 'b',
  TYPE_BYTE = 'y',
  TYPE_DICT_ENTRY = 'e',
  TYPE_INT32 = 'i',
  TYPE_UINT32 = 'u',
  TYPE_INT64 = 'x',
  TYPE_UINT64 = 't',
  TYPE_DOUBLE = 'd',
  TYPE_OBJECT_PATH = 'o',
  TYPE_SIGNATURE = 'g',
  TYPE_STRING = 's',
  TYPE_STRUCT = 'r',
  TYPE_VARIANT = 'v'
};

typedef struct Value
{
  int type;
  uint64_t number;
  char *text;
  struct Value **children;
  int nchildren;
} Value;

typedef struct
{
  int is_signal;
  char *path;
  char *interface;
  char *member;
  Value body; /* a struct of the arguments */
} Message;

/* Fits into DBusMessageIter, which the caller allocates and copies. */
typedef struct
{
  Value *container;
  void *unused;
  int index;
} Iter;

/* As DBusError. */
typedef struct
{
  const char *name;
  const char *message;
  unsigned dummy;
  void *padding;
} Error;

typedef struct
{
  pthread_mutex_t lock;
  pthread_cond_t cond;
  char *path; /* of the request whose answer is awaited */
  int answered;
  int delivered;
  GadPanelReply *reply;
} Connection;

#pragma mark Values

static Value *value_add(Value *container, int type)
{
  Value *child = calloc(1, sizeof *child);
  Value **grown;
  if (child == NULL)
    {
      return NULL;
    }
  grown = realloc(container->children, sizeof *grown * (size_t)(container->nchildren + 1));
  if (grown == NULL)
    {
      free(child);
      return NULL;
    }
  child->type = type;
  container->children = grown;
  grown[container->nchildren++] = child;
  return child;
}

static Value *value_add_text(Value *container, int type, const char *text)
{
  Value *child = value_add(container, type);
  if (child != NULL)
    {
      child->text = strdup(text);
    }
  return child;
}

static void value_clear(Value *value)
{
  for (int i = 0; i < value->nchildren; i++)
    {
      value_clear(value->children[i]);
      free(value->children[i]);
    }
  free(value->children);
  free(value->text);
  value->children = NULL;
  value->nchildren = 0;
  value->text = NULL;
}

static Value *child_at(const Value *container, int index)
{
  return container != NULL && index >= 0 && index < container->nchildren ? container->children[index]
                                                                          : NULL;
}

/* The value under key in a dictionary of variants (a{sv}). */
static const Value *entry(const Value *dictionary, const char *key)
{
  for (int i = 0; dictionary != NULL && i < dictionary->nchildren; i++)
    {
      const Value *k = child_at(dictionary->children[i], 0), *v = child_at(dictionary->children[i], 1);
      if (k != NULL && k->text != NULL && strcmp(k->text, key) == 0)
        {
          return child_at(v, 0);
        }
    }
  return NULL;
}

static char *entry_text(const Value *dictionary, const char *key)
{
  const Value *v = entry(dictionary, key);
  return v != NULL && v->text != NULL && v->text[0] != '\0' ? strdup(v->text) : NULL;
}

/* Paths are sent as bytes that end with a zero. */
static char *entry_path(const Value *dictionary, const char *key)
{
  const Value *v = entry(dictionary, key);
  char *path;
  if (v == NULL || v->type != TYPE_ARRAY || v->nchildren == 0)
    {
      return NULL;
    }
  path = calloc(1, (size_t)v->nchildren + 1);
  for (int i = 0; path != NULL && i < v->nchildren; i++)
    {
      path[i] = (char)v->children[i]->number;
    }
  return path;
}

static int entry_bool(const Value *dictionary, const char *key)
{
  const Value *v = entry(dictionary, key);
  return v != NULL && v->number != 0;
}

#pragma mark Panel

typedef struct
{
  GadPanelRequest panel;
  char *title, *prompt, *folder, *name, *file;
  GadPanelFilter filters[MAX_FILTERS];
} Request;

static void request_free(Request *request)
{
  if (request == NULL)
    {
      return;
    }
  for (int i = 0; i < request->panel.nfilters; i++)
    {
      free(request->filters[i].name);
      free(request->filters[i].patterns);
    }
  free(request->title);
  free(request->prompt);
  free(request->folder);
  free(request->name);
  free(request->file);
  free(request);
}

/* The arguments of OpenFile and SaveFile: parent window, title, options.  The
   patterns stay in the message, which outlives the request. */
static Request *request_for(const Message *call)
{
  const Value *parent = child_at(&call->body, 0), *title = child_at(&call->body, 1);
  const Value *options = child_at(&call->body, 2), *filters = entry(options, "filters");
  int save = strcmp(call->member, "SaveFile") == 0;
  Request *request;

  if ((!save && strcmp(call->member, "OpenFile") != 0) || (request = calloc(1, sizeof *request)) == NULL)
    {
      return NULL;
    }
  request->panel.mode = save ? GAD_PANEL_SAVE
                             : entry_bool(options, "directory") ? GAD_PANEL_FOLDER : GAD_PANEL_OPEN;
  request->panel.current_filter = -1;
  /* As with any program that asks the portal: it confirms nothing itself. */
  request->panel.confirm_overwrite = 1;
  if (parent != NULL && parent->text != NULL && strncmp(parent->text, "x11:", 4) == 0)
    {
      request->panel.parent_window = strtoul(parent->text + 4, NULL, 16);
    }
  if (title != NULL && title->text != NULL && title->text[0] != '\0')
    {
      request->title = strdup(title->text);
    }
  request->prompt = entry_text(options, "accept_label");
  request->panel.allows_multiple = entry_bool(options, "multiple");
  request->name = entry_text(options, "current_name");
  request->folder = entry_path(options, "current_folder");
  request->file = entry_path(options, "current_file");
  for (int i = 0; filters != NULL && i < filters->nchildren && i < MAX_FILTERS; i++)
    {
      const Value *label = child_at(filters->children[i], 0);
      const Value *patterns = child_at(filters->children[i], 1);
      GadPanelFilter *filter = &request->filters[request->panel.nfilters];
      filter->name = strdup(label != NULL && label->text != NULL ? label->text : "");
      filter->patterns = calloc((size_t)(patterns ? patterns->nchildren : 0) + 1, sizeof(char *));
      if (filter->name == NULL || filter->patterns == NULL)
        {
          free(filter->name);
          free(filter->patterns);
          break;
        }
      request->panel.nfilters++;
      for (int k = 0; patterns != NULL && k < patterns->nchildren; k++)
        {
          const Value *kind = child_at(patterns->children[k], 0);
          const Value *text = child_at(patterns->children[k], 1);
          /* Kind 0 is a pattern, 1 a MIME type, which the panel does not take. */
          if (kind != NULL && kind->number == 0 && text != NULL && text->text != NULL)
            {
              filter->patterns[filter->npatterns++] = text->text;
            }
        }
    }
  if (request->panel.nfilters > 0)
    {
      request->panel.current_filter = 0;
    }
  request->panel.title = request->title;
  request->panel.prompt = request->prompt;
  request->panel.folder = request->folder;
  request->panel.name = request->name;
  request->panel.file = request->file;
  request->panel.filters = request->filters;
  return request;
}

static void panel_closed(GadPanelReply *reply, void *ctx)
{
  Connection *connection = ctx;
  pthread_mutex_lock(&connection->lock);
  connection->reply = reply;
  connection->answered = 1;
  pthread_cond_broadcast(&connection->cond);
  pthread_mutex_unlock(&connection->lock);
}

/* The answer is taken on the thread that talked to the server; the program
   waits for it in dbus_connection_read_write. */
static unsigned run_now(int (*fn)(void *), void *data)
{
  fn(data);
  return 1;
}

static char *file_uri(const char *path)
{
  static const char hex[] = "0123456789ABCDEF";
  char *uri = malloc(strlen(path) * 3 + 8);
  char *out = uri;
  if (uri == NULL)
    {
      return NULL;
    }
  out += sprintf(out, "file://");
  for (const unsigned char *p = (const unsigned char *)path; *p != '\0'; p++)
    {
      if ((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9')
          || strchr("/-._~", *p) != NULL)
        {
          *out++ = (char)*p;
        }
      else
        {
          *out++ = '%';
          *out++ = hex[*p >> 4];
          *out++ = hex[*p & 15];
        }
    }
  *out = '\0';
  return uri;
}

/* The Response signal: 0 and the files as URIs, or 1 for Cancel. */
static Message *response_for(const char *path, const GadPanelReply *reply)
{
  Message *signal = calloc(1, sizeof *signal);
  Value *code, *results, *e, *v, *uris;
  if (signal == NULL)
    {
      return NULL;
    }
  signal->is_signal = 1;
  signal->path = strdup(path);
  signal->interface = strdup("org.freedesktop.portal.Request");
  signal->member = strdup("Response");
  signal->body.type = TYPE_STRUCT;
  code = value_add(&signal->body, TYPE_UINT32);
  results = value_add(&signal->body, TYPE_ARRAY);
  if (code == NULL || results == NULL)
    {
      return signal;
    }
  code->number = reply != NULL && reply->ok ? 0 : 1;
  if (code->number != 0 || (e = value_add(results, TYPE_DICT_ENTRY)) == NULL
      || value_add_text(e, TYPE_STRING, "uris") == NULL || (v = value_add(e, TYPE_VARIANT)) == NULL
      || (uris = value_add(v, TYPE_ARRAY)) == NULL)
    {
      return signal;
    }
  for (int i = 0; i < reply->npaths; i++)
    {
      char *uri = file_uri(reply->paths[i]);
      if (uri != NULL)
        {
          value_add_text(uris, TYPE_STRING, uri);
        }
      free(uri);
    }
  return signal;
}

static void set_error(Error *error, const char *name, const char *message)
{
  if (error != NULL)
    {
      error->name = name;
      error->message = message;
    }
}

#pragma mark Connection

/* 1 when the desktop shows file panels, so that rfd is to get this library. */
EXPORT int gad_egui_portal_usable(void);
int gad_egui_portal_usable(void)
{
  gad_foundation_init();
  gad_panel_init(run_now);
  return gad_panel_reachable(CONNECT_MS);
}

EXPORT void gad_dbus_error_init(Error *error);
void gad_dbus_error_init(Error *error)
{
  memset(error, 0, sizeof *error);
}

EXPORT void gad_dbus_error_free(Error *error);
void gad_dbus_error_free(Error *error)
{
  /* The texts are constants. */
  memset(error, 0, sizeof *error);
}

EXPORT Connection *gad_dbus_bus_get_private(int type, Error *error);
Connection *gad_dbus_bus_get_private(int type, Error *error)
{
  Connection *connection = calloc(1, sizeof *connection);
  (void)type;
  if (connection == NULL)
    {
      set_error(error, "org.freedesktop.DBus.Error.NoMemory", "out of memory");
      return NULL;
    }
  pthread_mutex_init(&connection->lock, NULL);
  pthread_cond_init(&connection->cond, NULL);
  return connection;
}

EXPORT const char *gad_dbus_bus_get_unique_name(Connection *connection);
const char *gad_dbus_bus_get_unique_name(Connection *connection)
{
  (void)connection;
  return UNIQUE_NAME;
}

EXPORT void gad_dbus_bus_add_match(Connection *connection, const char *rule, Error *error);
void gad_dbus_bus_add_match(Connection *connection, const char *rule, Error *error)
{
  /* The one signal there is goes to the request it answers. */
  (void)connection;
  (void)rule;
  (void)error;
}

EXPORT void gad_dbus_connection_flush(Connection *connection);
void gad_dbus_connection_flush(Connection *connection)
{
  (void)connection;
}

EXPORT void gad_dbus_connection_close(Connection *connection);
void gad_dbus_connection_close(Connection *connection)
{
  /* The panel thread may still hold the connection until it has answered. */
  pthread_mutex_lock(&connection->lock);
  while (connection->path != NULL && !connection->answered)
    {
      pthread_cond_wait(&connection->cond, &connection->lock);
    }
  pthread_mutex_unlock(&connection->lock);
  gad_panel_reply_free(connection->reply);
  free(connection->path);
  pthread_mutex_destroy(&connection->lock);
  pthread_cond_destroy(&connection->cond);
  free(connection);
}

/* Shows the panel.  The reply names the request path rfd made from its
   handle_token and the unique name, so rfd waits for the right signal. */
EXPORT Message *gad_dbus_connection_send_with_reply_and_block(Connection *connection, Message *call,
                                                          int timeout, Error *error);
Message *gad_dbus_connection_send_with_reply_and_block(Connection *connection, Message *call, int timeout,
                                                   Error *error)
{
  Request *request = connection->path == NULL ? request_for(call) : NULL;
  char *token = entry_text(child_at(&call->body, 2), "handle_token");
  char id[32];
  Message *reply;
  (void)timeout;

  if (request != NULL && token != NULL
      && (connection->path = malloc(strlen(REQUEST_PATH) + strlen(token) + 1)) != NULL)
    {
      sprintf(connection->path, "%s%s", REQUEST_PATH, token);
    }
  free(token);
  if (connection->path == NULL)
    {
      request_free(request);
      set_error(error, "org.freedesktop.DBus.Error.UnknownMethod", "OpenFile or SaveFile only");
      return NULL;
    }
  if (!gad_panel_run(&request->panel, CONNECT_MS, id, panel_closed, connection))
    {
      request_free(request);
      free(connection->path);
      connection->path = NULL;
      set_error(error, "org.freedesktop.DBus.Error.ServiceUnknown", "the desktop shows no panel");
      return NULL;
    }
  request_free(request);
  reply = calloc(1, sizeof *reply);
  if (reply != NULL)
    {
      reply->path = strdup("");
      reply->interface = strdup("");
      reply->member = strdup("");
      reply->body.type = TYPE_STRUCT;
      value_add_text(&reply->body, TYPE_OBJECT_PATH, connection->path);
    }
  return reply;
}

EXPORT unsigned gad_dbus_connection_read_write(Connection *connection, int timeout_ms);
unsigned gad_dbus_connection_read_write(Connection *connection, int timeout_ms)
{
  struct timespec deadline;
  clock_gettime(CLOCK_REALTIME, &deadline);
  if (timeout_ms > 0)
    {
      deadline.tv_sec += timeout_ms / 1000;
      deadline.tv_nsec += (long)(timeout_ms % 1000) * 1000000L;
      deadline.tv_sec += deadline.tv_nsec / 1000000000L;
      deadline.tv_nsec %= 1000000000L;
    }
  pthread_mutex_lock(&connection->lock);
  while (connection->path != NULL && !connection->answered)
    {
      if (timeout_ms < 0)
        {
          pthread_cond_wait(&connection->cond, &connection->lock);
        }
      else if (pthread_cond_timedwait(&connection->cond, &connection->lock, &deadline) != 0)
        {
          break;
        }
    }
  pthread_mutex_unlock(&connection->lock);
  return 1;
}

EXPORT Message *gad_dbus_connection_pop_message(Connection *connection);
Message *gad_dbus_connection_pop_message(Connection *connection)
{
  Message *signal = NULL;
  pthread_mutex_lock(&connection->lock);
  if (connection->answered && !connection->delivered)
    {
      connection->delivered = 1;
      signal = response_for(connection->path, connection->reply);
    }
  pthread_mutex_unlock(&connection->lock);
  return signal;
}

#pragma mark Messages

EXPORT Message *gad_dbus_message_new_method_call(const char *destination, const char *path,
                                             const char *interface, const char *method);
Message *gad_dbus_message_new_method_call(const char *destination, const char *path, const char *interface,
                                      const char *method)
{
  Message *message = calloc(1, sizeof *message);
  (void)destination;
  if (message == NULL)
    {
      return NULL;
    }
  message->path = strdup(path != NULL ? path : "");
  message->interface = strdup(interface != NULL ? interface : "");
  message->member = strdup(method != NULL ? method : "");
  message->body.type = TYPE_STRUCT;
  if (message->path == NULL || message->interface == NULL || message->member == NULL)
    {
      free(message->path);
      free(message->interface);
      free(message->member);
      free(message);
      return NULL;
    }
  return message;
}

EXPORT void gad_dbus_message_unref(Message *message);
void gad_dbus_message_unref(Message *message)
{
  if (message == NULL)
    {
      return;
    }
  value_clear(&message->body);
  free(message->path);
  free(message->interface);
  free(message->member);
  free(message);
}

EXPORT const char *gad_dbus_message_get_path(Message *message);
const char *gad_dbus_message_get_path(Message *message)
{
  return message->path;
}

EXPORT unsigned gad_dbus_message_is_signal(Message *message, const char *interface, const char *member);
unsigned gad_dbus_message_is_signal(Message *message, const char *interface, const char *member)
{
  return message->is_signal && strcmp(message->interface, interface) == 0
         && strcmp(message->member, member) == 0;
}

#pragma mark Iterators

EXPORT void gad_dbus_message_iter_init_append(Message *message, Iter *iter);
void gad_dbus_message_iter_init_append(Message *message, Iter *iter)
{
  memset(iter, 0, sizeof *iter);
  iter->container = &message->body;
}

EXPORT unsigned gad_dbus_message_iter_append_basic(Iter *iter, int type, const void *value);
unsigned gad_dbus_message_iter_append_basic(Iter *iter, int type, const void *value)
{
  Value *child;
  if (type == TYPE_STRING || type == TYPE_OBJECT_PATH || type == TYPE_SIGNATURE)
    {
      child = value_add_text(iter->container, type, *(const char *const *)value);
      return child != NULL && child->text != NULL;
    }
  child = value_add(iter->container, type);
  if (child == NULL)
    {
      return 0;
    }
  switch (type)
    {
    case TYPE_BYTE:
      child->number = *(const uint8_t *)value;
      return 1;
    case TYPE_BOOLEAN:
    case TYPE_INT32:
    case TYPE_UINT32:
      child->number = *(const uint32_t *)value;
      return 1;
    default:
      memcpy(&child->number, value, sizeof child->number);
      return 1;
    }
}

EXPORT unsigned gad_dbus_message_iter_open_container(Iter *iter, int type, const char *signature, Iter *sub);
unsigned gad_dbus_message_iter_open_container(Iter *iter, int type, const char *signature, Iter *sub)
{
  (void)signature;
  memset(sub, 0, sizeof *sub);
  sub->container = value_add(iter->container, type);
  return sub->container != NULL;
}

EXPORT unsigned gad_dbus_message_iter_close_container(Iter *iter, Iter *sub);
unsigned gad_dbus_message_iter_close_container(Iter *iter, Iter *sub)
{
  (void)iter;
  (void)sub;
  return 1;
}

EXPORT unsigned gad_dbus_message_iter_init(Message *message, Iter *iter);
unsigned gad_dbus_message_iter_init(Message *message, Iter *iter)
{
  memset(iter, 0, sizeof *iter);
  iter->container = &message->body;
  return message->body.nchildren > 0;
}

EXPORT int gad_dbus_message_iter_get_arg_type(Iter *iter);
int gad_dbus_message_iter_get_arg_type(Iter *iter)
{
  const Value *value = child_at(iter->container, iter->index);
  return value != NULL ? value->type : TYPE_INVALID;
}

EXPORT void gad_dbus_message_iter_get_basic(Iter *iter, void *out);
void gad_dbus_message_iter_get_basic(Iter *iter, void *out)
{
  const Value *value = child_at(iter->container, iter->index);
  if (value == NULL)
    {
      return;
    }
  switch (value->type)
    {
    case TYPE_STRING:
    case TYPE_OBJECT_PATH:
    case TYPE_SIGNATURE:
      *(const char **)out = value->text;
      break;
    case TYPE_BYTE:
      *(uint8_t *)out = (uint8_t)value->number;
      break;
    case TYPE_BOOLEAN:
    case TYPE_INT32:
    case TYPE_UINT32:
      *(uint32_t *)out = (uint32_t)value->number;
      break;
    default:
      memcpy(out, &value->number, sizeof value->number);
      break;
    }
}

EXPORT unsigned gad_dbus_message_iter_next(Iter *iter);
unsigned gad_dbus_message_iter_next(Iter *iter)
{
  if (iter->container == NULL || iter->index >= iter->container->nchildren)
    {
      return 0;
    }
  iter->index++;
  return iter->index < iter->container->nchildren;
}

EXPORT void gad_dbus_message_iter_recurse(Iter *iter, Iter *sub);
void gad_dbus_message_iter_recurse(Iter *iter, Iter *sub)
{
  memset(sub, 0, sizeof *sub);
  sub->container = child_at(iter->container, iter->index);
}
