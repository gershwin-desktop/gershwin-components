/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Hands the tray icons of a Qt program (QSystemTrayIcon) to tray.m.  Without a
 * session bus Qt draws them in an X system tray window of its own, which is
 * hidden while they are shown this way.  Qt keeps no list of its icons: they
 * are found below the application and its windows.  When that does not account
 * for every tray window, the program keeps the X system tray for all, as one
 * icon must not show twice and none may get lost. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <xcb/xcb.h>
#include "gad.h"
#include "qt-private.h"

#define TICK_MS 500
#define ICON_PIXELS 18
#define MAX_ITEMS 16

static const void *gTrayMeta;
static void *const *gApplication;
static void (*p_applicationName)(void *ret);
static unsigned (*p_g_idle_add)(int (*)(void *), void *);
static int (*p_trayIsVisible)(const void *);
static void *(*p_trayMenu)(const void *);
static void (*p_trayIcon)(void *ret, const void *tray);
static void (*p_trayToolTip)(void *ret, const void *tray);
static void (*p_iconPixmap)(void *ret, const void *icon, const int *size, int mode, int state);
static void (*p_iconDtor)(void *);
static int (*p_pixmapIsNull)(const void *);
static int (*p_pixmapSave)(const void *, const void *file, const char *format, int quality);
static void (*p_pixmapDtor)(void *);

static unsigned long long gSent;

/* The X tray windows said to be hidden. */
static unsigned long gHidden[MAX_ITEMS];
static int gHiddenCount;
static xcb_connection_t *gConnection;
static xcb_atom_t gInfoAtom;

/* A tray (Menu.app's too) goes by the XEmbed "mapped" flag of the icon's
   window, not by whether the window is mapped: hiding the widget would leave
   an empty place. */
static void set_docked_shown(unsigned long window, int shown)
{
  int at = 0;
  while (at < gHiddenCount && gHidden[at] != window)
    {
      at++;
    }
  if ((at < gHiddenCount) == !shown || (!shown && at == MAX_ITEMS))
    {
      return;
    }
  if (gConnection == NULL)
    {
      static const char name[] = "_XEMBED_INFO";
      gConnection = xcb_connect(NULL, NULL);
      xcb_intern_atom_reply_t *atom = xcb_intern_atom_reply(
          gConnection, xcb_intern_atom(gConnection, 0, sizeof name - 1, name), NULL);
      if (atom == NULL)
        {
          return;
        }
      gInfoAtom = atom->atom;
      free(atom);
    }
  /* protocol version 0, XEMBED_MAPPED */
  uint32_t info[2] = { 0, shown ? 1 : 0 };
  xcb_change_property(gConnection, XCB_PROP_MODE_REPLACE, (xcb_window_t)window, gInfoAtom,
                      gInfoAtom, 32, 2, info);
  xcb_flush(gConnection);
  if (shown)
    {
      gHidden[at] = gHidden[--gHiddenCount];
    }
  else
    {
      gHidden[gHiddenCount++] = window;
    }
}

/* The name of the program's executable, unless it chose another. */
static char *program_name(void)
{
  unsigned char name[32] = { 0 };
  p_applicationName(name);
  char *program = qstring_to_utf8(name, 0);
  qstring_free(name);
  return program != NULL ? program : strdup("");
}

/* The icons of the program, and the X tray windows Qt made for them. */
static int find_trays(void **trays, void **windows, int *nwindows)
{
  int count = 0, found = 0, n = 0;
  void **tops = gad_qt_top_widgets(&n);
  *nwindows = 0;
  for (int i = -1; i < n; i++)
    {
      const void *parent = i < 0 ? *gApplication : tops[i];
      if (i >= 0 && gad_qt_is_class(tops[i], "QSystemTrayIconSys"))
        {
          if (*nwindows < MAX_ITEMS)
            {
              windows[(*nwindows)++] = tops[i];
            }
          continue;
        }
      void **children = gad_qt_find_children(parent, gTrayMeta, &found);
      for (int j = 0; j < found && count < MAX_ITEMS; j++)
        {
          int known = 0;
          for (int k = 0; k < count; k++)
            {
              known |= trays[k] == children[j];
            }
          if (!known)
            {
              trays[count++] = children[j];
            }
        }
      free(children);
    }
  free(tops);
  return count;
}

/* Qt writes the picture to a file: saving to memory would need the layout of
   QBuffer and QByteArray. */
static void *icon_png(const void *tray, size_t *length)
{
  unsigned char icon[32] = { 0 }, pixmap[96] = { 0 }, path[32] = { 0 };
  char name[] = "/tmp/gad-tray-XXXXXX";
  int size[2] = { ICON_PIXELS, ICON_PIXELS };
  void *png = NULL;
  p_trayIcon(icon, tray);
  p_iconPixmap(pixmap, icon, size, 0 /* Normal */, 0 /* On */);
  if (!p_pixmapIsNull(pixmap))
    {
      int fd = mkstemp(name);
      if (fd >= 0)
        {
          if (gQt6)
            p_fromUtf8Qt6(path, (long)strlen(name), name);
          else
            p_fromUtf8Qt5(path, name, (int)strlen(name));
          if (p_pixmapSave(pixmap, path, "PNG", -1))
            {
              off_t end = lseek(fd, 0, SEEK_END);
              png = end > 0 ? malloc((size_t)end) : NULL;
              if (png != NULL && pread(fd, png, (size_t)end, 0) == end)
                {
                  *length = (size_t)end;
                }
              else
                {
                  free(png);
                  png = NULL;
                }
            }
          qstring_free(path);
          close(fd);
          unlink(name);
        }
    }
  p_pixmapDtor(pixmap);
  p_iconDtor(icon);
  return png;
}

static int tick(void *data)
{
  void *trays[MAX_ITEMS], *windows[MAX_ITEMS];
  GadTrayItem items[MAX_ITEMS];
  char ids[MAX_ITEMS][128];
  int nwindows = 0;
  unsigned long long hash = GAD_SIGNATURE_SEED;
  int connected = gad_tray_connected();
  (void)data;
  if (*gApplication == NULL)
    {
      return 1;
    }
  int count = find_trays(trays, windows, &nwindows);
  char *program = program_name();
  int shown = 0;
  for (int i = 0; i < count; i++)
    {
      shown += p_trayIsVisible(trays[i]);
    }
  if (shown < nwindows)
    {
      count = 0;
    }
  for (int i = 0; i < nwindows; i++)
    {
      set_docked_shown(gad_qt_window_id(windows[i]), count == 0);
    }
  memset(items, 0, sizeof items);
  for (int i = 0; i < count; i++)
    {
      unsigned char tip[32] = { 0 };
      void *menu = p_trayMenu(trays[i]);
      size_t length = 0;
      p_trayToolTip(tip, trays[i]);
      snprintf(ids[i], sizeof ids[i], i ? "%s %d" : "%s", program, i + 1);
      items[i].id = ids[i];
      items[i].title = qstring_to_utf8(tip, 0);
      qstring_free(tip);
      items[i].visible = p_trayIsVisible(trays[i]);
      items[i].png = icon_png(trays[i], &length);
      items[i].png_length = length;
      if (menu != NULL)
        {
          items[i].menu = gad_node_new();
          gad_qt_fill_menu(items[i].menu, menu);
          hash = gad_node_signature(items[i].menu, 1, hash);
        }
      for (const char *c = items[i].title ? items[i].title : ""; *c; c++)
        {
          hash = (hash ^ (unsigned char)*c) * 1099511628211ULL;
        }
      for (size_t c = 0; c < length; c++)
        {
          hash = (hash ^ ((const unsigned char *)items[i].png)[c]) * 1099511628211ULL;
        }
      hash = (hash ^ (unsigned)(items[i].visible + 2 * (i + 1))) * 1099511628211ULL;
    }
  /* A new connection has heard nothing yet. */
  hash = (hash ^ (unsigned)connected) * 1099511628211ULL;
  if (hash != gSent && (count > 0 || gSent != 0))
    {
      gSent = hash;
      gad_tray_send(items, count, program);
    }
  for (int i = 0; i < count; i++)
    {
      free((char *)items[i].title);
      free((void *)items[i].png);
      gad_node_free(items[i].menu);
    }
  free(program);
  return 1;
}

typedef struct
{
  char id[128];
  int len;
  int path[];
} Choice;

static int choose_idle(void *data)
{
  Choice *choice = data;
  void *trays[MAX_ITEMS], *windows[MAX_ITEMS];
  int nwindows = 0;
  int count = find_trays(trays, windows, &nwindows);
  /* the number after the program's name; the first icon has none */
  char *program = program_name();
  size_t named = strlen(program);
  int index = strlen(choice->id) > named ? atoi(choice->id + named) - 1 : 0;
  void *menu = index >= 0 && index < count ? p_trayMenu(trays[index]) : NULL;
  free(program);
  if (menu != NULL)
    {
      GadNode *root = gad_node_new();
      gad_qt_fill_menu(root, menu);
      GadNode *node = gad_node_at_path(root, choice->path, choice->len);
      if (node != NULL && node != root && !node->has_submenu && node->enabled && node->widget)
        {
          gad_qt_activate(node->widget);
        }
      gad_node_free(root);
    }
  free(choice);
  return 0;
}

/* The id is the program's name, followed by the number of the icon when there
   are several. */
void gad_module_tray_choose(const char *id, const int *path, int len)
{
  Choice *choice = malloc(sizeof *choice + sizeof(int) * (size_t)len);
  if (choice == NULL)
    {
      return;
    }
  snprintf(choice->id, sizeof choice->id, "%s", id);
  choice->len = len;
  memcpy(choice->path, path, sizeof(int) * (size_t)len);
  p_g_idle_add(choose_idle, choice);
}

void gad_qt_tray_start(unsigned (*idle_add)(int (*)(void *), void *),
                       unsigned (*timeout_add)(unsigned, int (*)(void *), void *))
{
  const char *missing = NULL;
  p_g_idle_add = idle_add;
#define TSYM(var, name) do { *(void **)&(var) = sym(name); if ((var) == NULL) { missing = name; } } while (0)
  TSYM(gTrayMeta, "_ZN15QSystemTrayIcon16staticMetaObjectE");
  TSYM(gApplication, "_ZN16QCoreApplication4selfE");
  TSYM(p_applicationName, "_ZN16QCoreApplication15applicationNameEv");
  TSYM(p_trayIsVisible, "_ZNK15QSystemTrayIcon9isVisibleEv");
  TSYM(p_trayMenu, "_ZNK15QSystemTrayIcon11contextMenuEv");
  TSYM(p_trayIcon, "_ZNK15QSystemTrayIcon4iconEv");
  TSYM(p_trayToolTip, "_ZNK15QSystemTrayIcon7toolTipEv");
  TSYM(p_iconPixmap, "_ZNK5QIcon6pixmapERK5QSizeNS_4ModeENS_5StateE");
  TSYM(p_iconDtor, "_ZN5QIconD1Ev");
  TSYM(p_pixmapIsNull, "_ZNK7QPixmap6isNullEv");
  TSYM(p_pixmapSave, "_ZNK7QPixmap4saveERK7QStringPKci");
  TSYM(p_pixmapDtor, "_ZN7QPixmapD1Ev");
#undef TSYM
  if (missing != NULL)
    {
      TRACE("no tray icons: missing %s\n", missing);
      return;
    }
  timeout_add(TICK_MS, tick, NULL);
}
