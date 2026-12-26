/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Asks for files the way rfd, the file dialog library of the egui programs,
 * does: libdbus by dlopen() and dlsym(), a call of OpenFile or SaveFile of
 * the FileChooser portal, then the Response signal of the request.  Built as
 * obj/rfd/photocraft, a name egui/preload.c knows.  Prints RESULT and the
 * URIs, RESULT NONE when libdbus or the call failed, RESULT CANCEL. */

#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct
{
  const char *name, *message;
  unsigned dummy;
  void *padding;
} Error;

typedef struct
{
  void *dummy[2];
  uint32_t more[14];
  void *pad;
} Iter;

static struct
{
  void *(*bus_get_private)(int, Error *);
  const char *(*get_unique_name)(void *);
  void (*add_match)(void *, const char *, Error *);
  void *(*send)(void *, void *, int, Error *);
  unsigned (*read_write)(void *, int);
  void *(*pop)(void *);
  void (*close)(void *);
  void *(*new_call)(const char *, const char *, const char *, const char *);
  void (*unref)(void *);
  unsigned (*is_signal)(void *, const char *, const char *);
  void (*init_append)(void *, Iter *);
  unsigned (*append)(Iter *, int, const void *);
  unsigned (*open)(Iter *, int, const char *, Iter *);
  unsigned (*close_container)(Iter *, Iter *);
  unsigned (*init)(void *, Iter *);
  int (*type)(Iter *);
  void (*get)(Iter *, void *);
  unsigned (*next)(Iter *);
  void (*recurse)(Iter *, Iter *);
} D;

static int load(void)
{
  void *lib = dlopen("libdbus-1.so.3", RTLD_LAZY | RTLD_LOCAL);
  struct
  {
    void **slot;
    const char *name;
  } table[] = { { (void **)&D.bus_get_private, "dbus_bus_get_private" },
                { (void **)&D.get_unique_name, "dbus_bus_get_unique_name" },
                { (void **)&D.add_match, "dbus_bus_add_match" },
                { (void **)&D.send, "dbus_connection_send_with_reply_and_block" },
                { (void **)&D.read_write, "dbus_connection_read_write" },
                { (void **)&D.pop, "dbus_connection_pop_message" },
                { (void **)&D.close, "dbus_connection_close" },
                { (void **)&D.new_call, "dbus_message_new_method_call" },
                { (void **)&D.unref, "dbus_message_unref" },
                { (void **)&D.is_signal, "dbus_message_is_signal" },
                { (void **)&D.init_append, "dbus_message_iter_init_append" },
                { (void **)&D.append, "dbus_message_iter_append_basic" },
                { (void **)&D.open, "dbus_message_iter_open_container" },
                { (void **)&D.close_container, "dbus_message_iter_close_container" },
                { (void **)&D.init, "dbus_message_iter_init" },
                { (void **)&D.type, "dbus_message_iter_get_arg_type" },
                { (void **)&D.get, "dbus_message_iter_get_basic" },
                { (void **)&D.next, "dbus_message_iter_next" },
                { (void **)&D.recurse, "dbus_message_iter_recurse" } };
  for (size_t i = 0; lib != NULL && i < sizeof table / sizeof table[0]; i++)
    {
      if ((*table[i].slot = dlsym(lib, table[i].name)) == NULL)
        {
          return 0;
        }
    }
  return lib != NULL;
}

static void text(Iter *iter, const char *value)
{
  D.append(iter, 's', &value);
}

static void option_text(Iter *dict, const char *key, const char *value)
{
  Iter entry, variant;
  D.open(dict, 'e', NULL, &entry);
  text(&entry, key);
  D.open(&entry, 'v', "s", &variant);
  text(&variant, value);
  D.close_container(&entry, &variant);
  D.close_container(dict, &entry);
}

static void option_path(Iter *dict, const char *key, const char *path)
{
  Iter entry, variant, bytes;
  D.open(dict, 'e', NULL, &entry);
  text(&entry, key);
  D.open(&entry, 'v', "ay", &variant);
  D.open(&variant, 'a', "y", &bytes);
  for (size_t i = 0; i <= strlen(path); i++)
    {
      uint8_t byte = (uint8_t)path[i];
      D.append(&bytes, 'y', &byte);
    }
  D.close_container(&variant, &bytes);
  D.close_container(&entry, &variant);
  D.close_container(dict, &entry);
}

static void option_filter(Iter *dict, const char *name, const char *pattern)
{
  Iter entry, variant, list, filter, patterns, one;
  uint32_t glob = 0;
  D.open(dict, 'e', NULL, &entry);
  text(&entry, "filters");
  D.open(&entry, 'v', "a(sa(us))", &variant);
  D.open(&variant, 'a', "(sa(us))", &list);
  D.open(&list, 'r', NULL, &filter);
  text(&filter, name);
  D.open(&filter, 'a', "(us)", &patterns);
  D.open(&patterns, 'r', NULL, &one);
  D.append(&one, 'u', &glob);
  text(&one, pattern);
  D.close_container(&patterns, &one);
  D.close_container(&filter, &patterns);
  D.close_container(&list, &filter);
  D.close_container(&variant, &list);
  D.close_container(&entry, &variant);
  D.close_container(dict, &entry);
}

static void ask(const char *method, const char *label)
{
  Error error = { 0 };
  void *bus = D.bus_get_private(0, &error), *call, *reply, *signal;
  Iter args, dict, iter, results, item, variant, uris;
  char path[256];
  const char *got = NULL;
  uint32_t code = 2;
  int save = strcmp(method, "SaveFile") == 0;

  if (bus == NULL || error.name != NULL)
    {
      printf("%s RESULT NONE\n", label);
      return;
    }
  snprintf(path, sizeof path, "/org/freedesktop/portal/desktop/request/%s/rfd_%s",
           D.get_unique_name(bus) + 1, label);
  for (char *p = path; *p != '\0'; p++)
    {
      *p = *p == '.' ? '_' : *p;
    }
  call = D.new_call("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                    "org.freedesktop.portal.FileChooser", method);
  D.init_append(call, &args);
  text(&args, "x11:2a00004");
  text(&args, save ? "Save Picture" : "Open Picture");
  D.open(&args, 'a', "{sv}", &dict);
  option_text(&dict, "handle_token", strrchr(path, '/') + 1);
  option_path(&dict, "current_folder", "/tmp");
  if (save)
    {
      option_text(&dict, "current_name", "picture.png");
    }
  option_filter(&dict, "Pictures", "*.png");
  D.close_container(&args, &dict);
  reply = D.send(bus, call, -1, &error);
  D.unref(call);
  if (reply == NULL)
    {
      printf("%s RESULT NONE %s\n", label, error.name ? error.name : "");
      D.close(bus);
      return;
    }
  D.init(reply, &iter);
  D.get(&iter, &got);
  printf("%s HANDLE %s\n", label, got && strcmp(got, path) == 0 ? "matches" : "differs");
  D.unref(reply);
  for (;;)
    {
      D.read_write(bus, -1);
      if ((signal = D.pop(bus)) != NULL && D.is_signal(signal, "org.freedesktop.portal.Request", "Response"))
        {
          break;
        }
      if (signal != NULL)
        {
          D.unref(signal);
        }
    }
  D.init(signal, &iter);
  D.get(&iter, &code);
  printf("%s RESULT%s", label, code == 0 ? "" : " CANCEL");
  if (code == 0 && D.next(&iter))
    {
      D.recurse(&iter, &results);
      D.recurse(&results, &item);
      D.next(&item);
      D.recurse(&item, &variant);
      D.recurse(&variant, &uris);
      while (D.type(&uris) == 's')
        {
          D.get(&uris, &got);
          printf(" %s", got);
          D.next(&uris);
        }
    }
  printf("\n");
  D.unref(signal);
  D.close(bus);
}

int main(void)
{
  if (!load())
    {
      printf("NO LIBDBUS\n");
      return 0;
    }
  ask("OpenFile", "open");
  ask("SaveFile", "save");
  ask("OpenFile", "cancelled");
  return 0;
}
