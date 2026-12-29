/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Qt's file dialogs become the desktop's file panel.
 *
 * Qt asks its platform theme for a native file dialog helper before it shows a
 * QFileDialog (also the static getOpenFileName and friends).  The module does
 * not replace the theme Qt picked: it gives that theme object a copy of its own
 * virtual table in which two entries differ, usePlatformNativeDialog and
 * createPlatformDialogHelper, and only for file dialogs.  Everything else stays
 * with the theme.
 *
 * The helper is a QPlatformFileDialogHelper built without Qt headers: the
 * QPlatformDialogHelper constructor of the loaded Qt makes the QObject, and the
 * helper's virtual table is a copy of Qt's with the pure virtual entries filled
 * in here.  Which entry is which is checked against the entries Qt does
 * implement, so a Qt whose table looks different is left alone.
 *
 * When the panel service does not answer within SERVER_WAIT_MS, show() says no
 * and Qt shows its own dialog. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <elf.h>
#include <link.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "panelclient.h"
#include "qt-private.h"

/* glibc and FreeBSD name the ELF types of the running word size, OpenBSD does not. */
#ifndef ElfW
#if UINTPTR_MAX == 0xffffffffffffffffu
#define ElfW(type) Elf64_##type
#else
#define ElfW(type) Elf32_##type
#endif
#endif

#define SERVER_WAIT_MS 200
#define DECLINE_SECONDS 2.0

/* QPlatformTheme::DialogType */
enum { DIALOG_FILE = 0 };
/* QFileDialogOptions::FileMode, AcceptMode, FileDialogOption, DialogLabel */
enum { MODE_DIRECTORY = 2, MODE_EXISTING_FILES = 3, MODE_DIRECTORY_ONLY = 4 };
enum { ACCEPT_SAVE = 1 };
enum { OPTION_DONT_CONFIRM_OVERWRITE = 0x4 };
enum { LABEL_ACCEPT = 3 };

/* QPlatformFileDialogHelper is 32 bytes in Qt 5 and 6 (QObject and the shared
   pointer to its options); the room is checked when a helper is made. */
#define OBJECT_SIZE 64

/* Entries of the helper's virtual table, counted from styleHint, the last one
   of QPlatformDialogHelper that is not pure. */
enum {
  SLOT_EXEC = 1, SLOT_SHOW, SLOT_HIDE, SLOT_DEFAULT_NAME_FILTER_DISABLES, SLOT_SET_DIRECTORY,
  SLOT_DIRECTORY, SLOT_SELECT_FILE, SLOT_SELECTED_FILES, SLOT_SET_FILTER,
  SLOT_SELECT_MIME_TYPE_FILTER, SLOT_SELECT_NAME_FILTER, SLOT_SELECTED_MIME_TYPE_FILTER,
  SLOT_SELECTED_NAME_FILTER, SLOT_IS_SUPPORTED_URL
};
/* QObject's destructors */
enum { SLOT_DESTRUCTOR = 3, SLOT_DELETING_DESTRUCTOR = 4 };

/* ---- Qt ---- */

static void **gThemeVariable; /* QGuiApplicationPrivate::platform_theme */
static void (*p_dialogHelperCtor)(void *);
static void (*p_dialogHelperDtor)(void *);
static void (*p_accept)(void *);
static void (*p_reject)(void *);
static const void *(*p_helperOptions)(const void *);
static void (*p_helperSetOptions)(void *, const void *);
static void (*p_optWindowTitle)(void *ret, const void *);
static int (*p_optFileMode)(const void *);
static int (*p_optAcceptMode)(const void *);
static _Bool (*p_optTestOption)(const void *, int);
static void (*p_optNameFilters)(void *ret, const void *);
static void (*p_optInitialDirectory)(void *ret, const void *);
static void (*p_optInitialNameFilter)(void *ret, const void *);
static void (*p_optInitialFiles)(void *ret, const void *);
static void (*p_optLabelText)(void *ret, const void *, int);
static _Bool (*p_optLabelSet)(const void *, int);
static void (*p_urlFromLocalFile)(void *ret, const void *path);
static void (*p_urlToLocalFile)(void *ret, const void *url);
static void (*p_urlDtor)(void *);
static uintptr_t (*p_windowWinId)(const void *);
static void (*p_platformName)(void *ret);
static void (*p_loopCtor)(void *, void *parent);
static int (*p_loopExec)(void *, int flags);
static void (*p_loopQuit)(void *);
static void (*p_loopDtor)(void *);
static void (*p_addPreRoutine)(void (*)(void));
/* Qt 5 lists */
static void *(*p_listDetach)(void *list, int alloc);
static void **(*p_listAppend)(void *list);
static void *gListSharedNull;
/* Qt 6 lists */
static void *(*p_arrayAllocate)(void **data, long size, long align, long capacity, int option);

static void **gHelperTable; /* the helper's virtual table, with its two leading words */
static int gThemeSlot;      /* usePlatformNativeDialog; createPlatformDialogHelper follows */
static int (*gThemeUseNative)(const void *, int);
static void *(*gThemeCreateHelper)(const void *, int);
static int gThemePatched;

/* ---- value types ---- */

static void qstring_set(void *ret, const char *text)
{
  long n = text ? (long)strlen(text) : 0;
  if (gQt6)
    p_fromUtf8Qt6(ret, n, text);
  else
    p_fromUtf8Qt5(ret, text, (int)n);
}

static void url_set_path(void *url, const char *path)
{
  unsigned char str[32] = { 0 };
  qstring_set(str, path ? path : "");
  p_urlFromLocalFile(url, str);
  qstring_free(str);
}

static char *url_path(const void *url)
{
  unsigned char str[32] = { 0 };
  char *path;
  p_urlToLocalFile(str, url);
  path = qstring_to_utf8(str, 0);
  qstring_free(str);
  if (path && path[0] == '\0')
    {
      free(path);
      path = NULL;
    }
  return path;
}

/* QList<QString> and QList<QUrl>.  In Qt 5 both keep a pointer-sized value per
   element; in Qt 6 the elements lie side by side, QString taking 24 bytes. */
static long list_size(const void *list)
{
  const unsigned char *l = list;
  if (gQt6)
    return *(const long *)(l + 16);
  const char *d = *(char *const *)l;
  return *(const int *)(d + 12) - *(const int *)(d + 8);
}

static void *list_at(const void *list, long i, long qt6_size)
{
  const unsigned char *l = list;
  if (gQt6)
    return *(char *const *)(l + 8) + i * qt6_size;
  char *d = *(char *const *)l;
  return d + 16 + sizeof(void *) * (size_t)(*(const int *)(d + 8) + i);
}

static void list_release(void *list, long qt6_size, void (*dtor)(void *))
{
  void *d = *(void **)list;
  if (d != NULL && ref_release((int *)d))
    {
      long n = list_size(list);
      for (long i = 0; i < n; i++)
        dtor(list_at(list, i, qt6_size));
      if (gQt6)
        p_arrayDeallocate(d, qt6_size, 8);
      else
        p_listDispose(d);
    }
  *(void **)list = NULL;
}

/* The elements of a QStringList as UTF-8; the list is released. */
static char **stringlist_take(void *list, int *count)
{
  long n = *(void **)list ? list_size(list) : 0;
  char **out = calloc((size_t)n + 1, sizeof(char *));
  *count = 0;
  for (long i = 0; out && i < n; i++)
    {
      char *s = qstring_to_utf8(list_at(list, i, 24), 0);
      if (s)
        out[(*count)++] = s;
    }
  list_release(list, 24, qstring_free);
  return out;
}

/* Local paths of a QList<QUrl>; the list is released. */
static char **urllist_take(void *list, int *count)
{
  long n = *(void **)list ? list_size(list) : 0;
  char **out = calloc((size_t)n + 1, sizeof(char *));
  *count = 0;
  for (long i = 0; out && i < n; i++)
    {
      char *s = url_path(list_at(list, i, 8));
      if (s)
        out[(*count)++] = s;
    }
  list_release(list, 8, p_urlDtor);
  return out;
}

static void urllist_make(void *ret, char *const *paths, int n)
{
  unsigned char *l = ret;
  memset(l, 0, gQt6 ? 24 : 8);
  if (gQt6)
    {
      if (n == 0)
        return;
      void *d = NULL;
      char *data = p_arrayAllocate(&d, 8, 8, n, 1 /* KeepSize */);
      for (int i = 0; i < n; i++)
        url_set_path(data + 8 * i, paths[i]);
      *(void **)l = d;
      *(void **)(l + 8) = data;
      *(long *)(l + 16) = n;
      return;
    }
  *(void **)l = gListSharedNull;
  if (n == 0)
    return;
  p_listDetach(l, n);
  for (int i = 0; i < n; i++)
    url_set_path(p_listAppend(l), paths[i]);
}

static void strings_free(char **strings, int n)
{
  for (int i = 0; strings && i < n; i++)
    free(strings[i]);
  free(strings);
}

/* A list made here has to read back the same, or the layout is not the one
   this file knows. */
static int list_layout_ok(void)
{
  static char *const paths[] = { "/tmp/g\xc3\xa4" "d one", "/two" };
  unsigned char list[32];
  char **back;
  int n, ok;
  urllist_make(list, paths, 2);
  back = urllist_take(list, &n);
  ok = back && n == 2 && strcmp(back[0], paths[0]) == 0 && strcmp(back[1], paths[1]) == 0;
  strings_free(back, n);
  return ok;
}

/* ---- the helper ---- */

typedef struct Helper Helper;

/* One panel on its way; outlives the helper when Qt drops it first. */
typedef struct Pending
{
  Helper *helper;
} Pending;

struct Helper
{
  void *object[OBJECT_SIZE / sizeof(void *)]; /* the C++ object, virtual table first */
  Pending *pending;
  char id[32];
  char *directory;    /* setDirectory */
  char *selected;     /* selectFile */
  char *name_filter;  /* selectNameFilter */
  char **filters;     /* the name filters shown, to name the one chosen */
  int nfilters;
  char **paths;       /* what the user chose */
  int npaths;
  int chosen_filter;
  double declined_at; /* when the server last did not answer */
  void *loop;         /* the QEventLoop exec waits in */
  int *alive;         /* cleared when the helper goes while exec waits */
};

static void set_string(char **slot, char *value)
{
  free(*slot);
  *slot = value;
}

/* "Text files (*.txt *.text)" -> "Text files" and its patterns */
static void parse_filter(const char *text, GadPanelFilter *f)
{
  const char *open = strrchr(text, '(');
  const char *close = open ? strchr(open, ')') : NULL;
  const char *p, *end;
  size_t len;
  if (open && close)
    {
      len = (size_t)(open - text);
      while (len > 0 && text[len - 1] == ' ')
        len--;
      f->name = strndup(text, len);
      p = open + 1;
      end = close;
    }
  else
    {
      f->name = strdup(text);
      p = text;
      end = text + strlen(text);
    }
  f->patterns = calloc(strlen(text) / 2 + 2, sizeof(char *));
  f->npatterns = 0;
  while (f->patterns && p < end)
    {
      while (p < end && (*p == ' ' || *p == '\t'))
        p++;
      const char *start = p;
      while (p < end && *p != ' ' && *p != '\t')
        p++;
      if (p > start)
        f->patterns[f->npatterns++] = strndup(start, (size_t)(p - start));
    }
}

static int platform_is_x11(void)
{
  unsigned char str[32] = { 0 };
  char *name;
  int x11;
  p_platformName(str);
  name = qstring_to_utf8(str, 0);
  qstring_free(str);
  x11 = name && strcmp(name, "xcb") == 0;
  free(name);
  return x11;
}

static char *options_string(void (*getter)(void *, const void *), const void *opts)
{
  unsigned char str[32] = { 0 };
  char *s;
  getter(str, opts);
  s = qstring_to_utf8(str, 0);
  qstring_free(str);
  return s;
}

static double now(void)
{
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (double)t.tv_sec + t.tv_nsec / 1e9;
}

static void panel_done(GadPanelReply *reply, void *ctx)
{
  Pending *pending = ctx;
  Helper *h = pending->helper;
  free(pending);
  if (h == NULL)
    {
      gad_panel_reply_free(reply);
      return;
    }
  h->pending = NULL;
  int ok = reply && reply->ok && reply->npaths > 0;
  if (ok)
    {
      strings_free(h->paths, h->npaths);
      h->paths = reply->paths;
      h->npaths = reply->npaths;
      reply->paths = NULL;
      reply->npaths = 0;
      h->chosen_filter = reply->current_filter;
    }
  gad_panel_reply_free(reply);
  TRACE("file panel %s\n", ok ? "chosen" : "cancelled");
  if (h->loop)
    p_loopQuit(h->loop);
  /* Qt answers the signal by reading the result and closing the dialog, which
     may delete the helper: nothing here may touch it afterwards. */
  if (ok)
    p_accept(h);
  else
    p_reject(h);
}

static int helper_show(void *self, int flags, int modality, void *parent)
{
  Helper *h = self;
  const void *opts = *(void *const *)p_helperOptions(h);
  GadPanelRequest r;
  GadPanelFilter *filters = NULL;
  char *title = NULL, *prompt = NULL, *folder = NULL, *file = NULL, *initial_filter = NULL;
  char **initial = NULL;
  int ninitial = 0, started;
  Pending *pending;
  (void)flags;

  if (h->pending)
    return 1;
  /* Qt shows a dialog in more than one step and asks each time; the server
     that just did not answer is not waited for again. */
  if (h->declined_at > 0 && now() - h->declined_at < DECLINE_SECONDS)
    return 0;
  memset(&r, 0, sizeof r);
  r.mode = GAD_PANEL_OPEN;
  r.confirm_overwrite = 1;
  r.current_filter = -1;
  if (opts)
    {
      unsigned char list[32] = { 0 };
      int file_mode = p_optFileMode(opts);
      title = options_string(p_optWindowTitle, opts);
      if (p_optLabelSet(opts, LABEL_ACCEPT))
        {
          unsigned char str[32] = { 0 };
          p_optLabelText(str, opts, LABEL_ACCEPT);
          prompt = qstring_to_utf8(str, 1);
          qstring_free(str);
        }
      if (p_optAcceptMode(opts) == ACCEPT_SAVE)
        r.mode = GAD_PANEL_SAVE;
      else if (file_mode == MODE_DIRECTORY || file_mode == MODE_DIRECTORY_ONLY)
        r.mode = GAD_PANEL_FOLDER;
      r.allows_multiple = file_mode == MODE_EXISTING_FILES;
      r.confirm_overwrite = !p_optTestOption(opts, OPTION_DONT_CONFIRM_OVERWRITE);

      strings_free(h->filters, h->nfilters);
      p_optNameFilters(list, opts);
      h->filters = stringlist_take(list, &h->nfilters);
      filters = calloc((size_t)h->nfilters + 1, sizeof *filters);
      for (int i = 0; filters && i < h->nfilters; i++)
        parse_filter(h->filters[i], &filters[i]);
      r.filters = filters;
      r.nfilters = filters ? h->nfilters : 0;
      initial_filter = h->name_filter ? strdup(h->name_filter)
                                      : options_string(p_optInitialNameFilter, opts);
      for (int i = 0; initial_filter && i < r.nfilters; i++)
        if (strcmp(h->filters[i], initial_filter) == 0)
          r.current_filter = i;

      if (!h->directory)
        {
          unsigned char url[16] = { 0 };
          p_optInitialDirectory(url, opts);
          folder = url_path(url);
          p_urlDtor(url);
        }
      if (!h->selected)
        {
          p_optInitialFiles(list, opts);
          initial = urllist_take(list, &ninitial);
        }
    }
  if (h->directory)
    set_string(&folder, strdup(h->directory));
  if (h->selected)
    file = strdup(h->selected);
  else if (ninitial > 0)
    file = strdup(initial[0]);
  r.title = title;
  r.prompt = prompt;
  r.folder = folder;
  if (file && r.mode == GAD_PANEL_SAVE)
    {
      /* A save panel is given the folder and the name apart. */
      char *slash = strrchr(file, '/');
      r.name = slash ? slash + 1 : file;
      if (slash && slash != file)
        {
          *slash = '\0';
          set_string(&folder, strdup(file));
          r.folder = folder;
        }
      else if (slash)
        r.folder = "/";
    }
  else if (file && file[0] == '/')
    r.file = file;
  if (parent && platform_is_x11())
    r.parent_window = (unsigned long)p_windowWinId(parent);
  TRACE("file dialog mode %d modality %d parent %#lx\n", r.mode, modality, r.parent_window);

  pending = calloc(1, sizeof *pending);
  started = 0;
  if (pending)
    {
      pending->helper = h;
      started = gad_panel_run(&r, SERVER_WAIT_MS, h->id, panel_done, pending);
      if (started)
        h->pending = pending;
      else
        free(pending);
    }
  h->declined_at = started ? 0 : now();
  TRACE("file panel server %s\n", started ? "answered" : "did not answer, Qt shows its dialog");

  for (int i = 0; filters && i < r.nfilters; i++)
    {
      strings_free(filters[i].patterns, filters[i].npatterns);
      free(filters[i].name);
    }
  free(filters);
  strings_free(initial, ninitial);
  free(title);
  free(prompt);
  free(folder);
  free(file);
  free(initial_filter);
  return started;
}

static void helper_hide(void *self)
{
  Helper *h = self;
  if (h->pending == NULL)
    return;
  /* The program closed its dialog itself: so does the panel, and its answer
     is dropped. */
  h->pending->helper = NULL;
  h->pending = NULL;
  gad_panel_cancel(h->id);
  if (h->loop)
    p_loopQuit(h->loop);
}

static void helper_exec(void *self)
{
  Helper *h = self;
  unsigned char loop[64] __attribute__((aligned(16))) = { 0 };
  int alive = 1;
  if (h->pending == NULL)
    return;
  p_loopCtor(loop, NULL);
  h->loop = loop;
  h->alive = &alive;
  p_loopExec(loop, 0);
  if (alive)
    {
      h->loop = NULL;
      h->alive = NULL;
    }
  p_loopDtor(loop);
}

static int helper_default_name_filter_disables(const void *self)
{
  (void)self;
  return 0;
}

static void helper_set_directory(void *self, const void *url)
{
  Helper *h = self;
  set_string(&h->directory, url_path(url));
}

static void helper_directory(void *ret, const void *self)
{
  const Helper *h = self;
  url_set_path(ret, h->directory);
}

static void helper_select_file(void *self, const void *url)
{
  Helper *h = self;
  set_string(&h->selected, url_path(url));
}

static void helper_selected_files(void *ret, const void *self)
{
  const Helper *h = self;
  if (h->npaths > 0)
    urllist_make(ret, h->paths, h->npaths);
  else
    urllist_make(ret, &h->selected, h->selected ? 1 : 0);
}

static void helper_set_filter(void *self)
{
  (void)self;
}

static void helper_select_name_filter(void *self, const void *filter)
{
  Helper *h = self;
  set_string(&h->name_filter, qstring_to_utf8(filter, 0));
}

static void helper_selected_name_filter(void *ret, const void *self)
{
  const Helper *h = self;
  if (h->chosen_filter >= 0 && h->chosen_filter < h->nfilters)
    qstring_set(ret, h->filters[h->chosen_filter]);
  else
    qstring_set(ret, h->name_filter ? h->name_filter : "");
}

static void helper_destroy(void *self)
{
  Helper *h = self;
  static const void *const no_options[2];
  helper_hide(h);
  if (h->alive)
    {
      *h->alive = 0;
      if (h->loop)
        p_loopQuit(h->loop);
    }
  free(h->directory);
  free(h->selected);
  free(h->name_filter);
  strings_free(h->filters, h->nfilters);
  strings_free(h->paths, h->npaths);
  /* What the implicit destructor of QPlatformFileDialogHelper does: drop the
     options, then the base class. */
  p_helperSetOptions(h, no_options);
  p_dialogHelperDtor(h);
}

static void helper_delete(void *self)
{
  helper_destroy(self);
  free(self);
}

static void *helper_new(void)
{
  Helper *h = calloc(1, sizeof *h);
  const char *options;
  if (h == NULL)
    return NULL;
  p_dialogHelperCtor(h);
  h->object[0] = gHelperTable + 2;
  h->chosen_filter = -1;
  /* The options must lie inside the room this file gave the C++ object. */
  options = p_helperOptions(h);
  if (options < (const char *)h || options + 16 > (const char *)h + OBJECT_SIZE)
    {
      fprintf(stderr, "qt-appmenu-do: QPlatformFileDialogHelper is larger than expected, no file panels\n");
      gHelperTable = NULL;
      p_dialogHelperDtor(h);
      free(h);
      return NULL;
    }
  return h;
}

/* ---- the virtual tables ---- */

/* The size of a symbol as the dynamic symbol table of its object states it.
   Read from the table itself: dladdr1, which would tell it, is glibc's own. */
typedef struct
{
  uintptr_t address;
  const char *name;
  size_t size;
} SymbolQuery;

/* glibc makes the addresses of the dynamic section absolute, the BSDs leave
   them relative to where the object was loaded. */
static uintptr_t dynamic_address(const struct dl_phdr_info *info, uintptr_t address)
{
  return address < info->dlpi_addr ? info->dlpi_addr + address : address;
}

/* The number of entries in the dynamic symbol table, from either hash table
   (an object has at least one of them). */
static size_t symbol_count(const uint32_t *hash, const uint32_t *gnu_hash)
{
  const uint32_t *buckets, *chain;
  uint32_t nbuckets, first, last = 0;
  if (hash != NULL)
    {
      return hash[1];
    }
  if (gnu_hash == NULL)
    {
      return 0;
    }
  nbuckets = gnu_hash[0];
  first = gnu_hash[1];
  buckets = (const uint32_t *)((const ElfW(Addr) *)(gnu_hash + 4) + gnu_hash[2]);
  chain = buckets + nbuckets;
  for (uint32_t i = 0; i < nbuckets; i++)
    {
      if (buckets[i] > last)
        {
          last = buckets[i];
        }
    }
  if (last < first)
    {
      return first;
    }
  /* The chain of the highest bucket ends at the last symbol. */
  while ((chain[last - first] & 1) == 0)
    {
      last++;
    }
  return (size_t)last + 1;
}

static int find_symbol_size(struct dl_phdr_info *info, size_t size, void *data)
{
  SymbolQuery *query = data;
  const ElfW(Dyn) *dynamic = NULL;
  const ElfW(Sym) *symbols = NULL;
  const uint32_t *hash = NULL, *gnu_hash = NULL;
  const char *names = NULL;
  size_t count;
  int inside = 0;
  (void)size;
  for (int i = 0; i < info->dlpi_phnum; i++)
    {
      const ElfW(Phdr) *header = &info->dlpi_phdr[i];
      uintptr_t start = info->dlpi_addr + header->p_vaddr;
      if (header->p_type == PT_LOAD && query->address >= start
          && query->address < start + header->p_memsz)
        {
          inside = 1;
        }
      if (header->p_type == PT_DYNAMIC)
        {
          dynamic = (const ElfW(Dyn) *)start;
        }
    }
  if (!inside)
    {
      return 0;
    }
  for (const ElfW(Dyn) *d = dynamic; d != NULL && d->d_tag != DT_NULL; d++)
    {
      switch (d->d_tag)
        {
        case DT_SYMTAB:
          symbols = (const ElfW(Sym) *)dynamic_address(info, d->d_un.d_ptr);
          break;
        case DT_STRTAB:
          names = (const char *)dynamic_address(info, d->d_un.d_ptr);
          break;
        case DT_HASH:
          hash = (const uint32_t *)dynamic_address(info, d->d_un.d_ptr);
          break;
        case DT_GNU_HASH:
          gnu_hash = (const uint32_t *)dynamic_address(info, d->d_un.d_ptr);
          break;
        default:
          break;
        }
    }
  count = symbols != NULL && names != NULL ? symbol_count(hash, gnu_hash) : 0;
  for (size_t i = 0; i < count; i++)
    {
      if (symbols[i].st_shndx != SHN_UNDEF
          && info->dlpi_addr + symbols[i].st_value == query->address
          && strcmp(names + symbols[i].st_name, query->name) == 0)
        {
          query->size = symbols[i].st_size;
          break;
        }
    }
  /* The object that holds the address is the only one to look at. */
  return 1;
}

/* Entries of a virtual table, with the two words before its address point, as
   the dynamic symbol table states its size; 0 when it does not. */
static long vtable_entries(void **table)
{
  Dl_info info;
  SymbolQuery query = { (uintptr_t)table, NULL, 0 };
  if (!dladdr(table, &info) || info.dli_saddr != (void *)table || info.dli_sname == NULL)
    {
      return 0;
    }
  query.name = info.dli_sname;
  dl_iterate_phdr(find_symbol_size, &query);
  return (long)(query.size / sizeof(void *));
}

static int make_helper_table(void)
{
  void **base = sym("_ZTV25QPlatformFileDialogHelper");
  void *pure = sym("__cxa_pure_virtual");
  void *style = sym("_ZNK21QPlatformDialogHelper9styleHintENS_9StyleHintE");
  void *meta = sym("_ZNK25QPlatformFileDialogHelper10metaObjectEv");
  long n = base ? vtable_entries(base) : 0;
  long s = -1;
  void **table;
  if (n < 6 || pure == NULL || style == NULL || base[2] != meta)
    return 0;
  for (long i = 2; i < n; i++)
    if (base[i] == style)
      s = i;
  if (s < 0 || s + SLOT_IS_SUPPORTED_URL >= n
      || base[s + SLOT_SELECT_MIME_TYPE_FILTER]
           != sym("_ZN25QPlatformFileDialogHelper20selectMimeTypeFilterERK7QString")
      || base[s + SLOT_SELECTED_MIME_TYPE_FILTER]
           != sym("_ZNK25QPlatformFileDialogHelper22selectedMimeTypeFilterEv")
      || base[s + SLOT_IS_SUPPORTED_URL]
           != sym("_ZNK25QPlatformFileDialogHelper14isSupportedUrlERK4QUrl"))
    return 0;
  static const int pure_slots[] = { SLOT_EXEC, SLOT_SHOW, SLOT_HIDE,
    SLOT_DEFAULT_NAME_FILTER_DISABLES, SLOT_SET_DIRECTORY, SLOT_DIRECTORY, SLOT_SELECT_FILE,
    SLOT_SELECTED_FILES, SLOT_SET_FILTER, SLOT_SELECT_NAME_FILTER, SLOT_SELECTED_NAME_FILTER };
  for (size_t i = 0; i < sizeof pure_slots / sizeof pure_slots[0]; i++)
    if (base[s + pure_slots[i]] != pure)
      return 0;

  table = malloc(sizeof(void *) * (size_t)n);
  if (table == NULL)
    return 0;
  memcpy(table, base, sizeof(void *) * (size_t)n);
  table[2 + SLOT_DESTRUCTOR] = (void *)helper_destroy;
  table[2 + SLOT_DELETING_DESTRUCTOR] = (void *)helper_delete;
  table[s + SLOT_EXEC] = (void *)helper_exec;
  table[s + SLOT_SHOW] = (void *)helper_show;
  table[s + SLOT_HIDE] = (void *)helper_hide;
  table[s + SLOT_DEFAULT_NAME_FILTER_DISABLES] = (void *)helper_default_name_filter_disables;
  table[s + SLOT_SET_DIRECTORY] = (void *)helper_set_directory;
  table[s + SLOT_DIRECTORY] = (void *)helper_directory;
  table[s + SLOT_SELECT_FILE] = (void *)helper_select_file;
  table[s + SLOT_SELECTED_FILES] = (void *)helper_selected_files;
  table[s + SLOT_SET_FILTER] = (void *)helper_set_filter;
  table[s + SLOT_SELECT_NAME_FILTER] = (void *)helper_select_name_filter;
  table[s + SLOT_SELECTED_NAME_FILTER] = (void *)helper_selected_name_filter;
  gHelperTable = table;
  return 1;
}

static int theme_use_native(const void *theme, int type)
{
  if (type == DIALOG_FILE && gHelperTable)
    return 1;
  return gThemeUseNative(theme, type);
}

static void *theme_create_helper(const void *theme, int type)
{
  if (type == DIALOG_FILE && gHelperTable)
    {
      void *helper = helper_new();
      if (helper)
        return helper;
    }
  return gThemeCreateHelper(theme, type);
}

/* Where usePlatformNativeDialog sits in QPlatformTheme's table.  Functions
   with the same code can share an address, so it is the one place where both
   it and createPlatformDialogHelper after it match. */
static int find_theme_slot(void)
{
  void **base = sym("_ZTV14QPlatformTheme");
  void *use = sym("_ZNK14QPlatformTheme23usePlatformNativeDialogENS_10DialogTypeE");
  void *create = sym("_ZNK14QPlatformTheme26createPlatformDialogHelperENS_10DialogTypeE");
  long n = base ? vtable_entries(base) : 0;
  for (long i = 2; i + 1 < n; i++)
    if (base[i] == use && base[i + 1] == create)
      {
        gThemeSlot = (int)i - 2;
        return (int)n;
      }
  return 0;
}

static long gThemeEntries;

/* Runs once Qt has made its platform theme, before the program can show a
   dialog: Qt calls its startup routines at the end of building the application
   object.  Earlier calls find no theme yet and do nothing. */
static void patch_theme(void)
{
  void *theme;
  void **vptr, **table;
  long n;
  if (gThemePatched || gThemeVariable == NULL || (theme = *gThemeVariable) == NULL)
    return;
  gThemePatched = 1;
  vptr = *(void ***)theme;
  /* The table of the theme's class when its size is known, else as many entries
     as QPlatformTheme has and room for those a theme class adds. */
  n = vtable_entries(vptr - 2);
  if (n < gThemeEntries)
    n = gThemeEntries + 32;
  table = malloc(sizeof(void *) * (size_t)n);
  if (table == NULL)
    return;
  memcpy(table, vptr - 2, sizeof(void *) * (size_t)n);
  *(void **)&gThemeUseNative = vptr[gThemeSlot];
  *(void **)&gThemeCreateHelper = vptr[gThemeSlot + 1];
  table[2 + gThemeSlot] = (void *)theme_use_native;
  table[2 + gThemeSlot + 1] = (void *)theme_create_helper;
  *(void ***)theme = table + 2;
  TRACE("file dialogs go to the file panel\n");
}

static int patch_theme_idle(void *data)
{
  (void)data;
  patch_theme();
  return 0;
}

#define DSYM(var, name) do { *(void **)&(var) = sym(name); \
  if ((var) == NULL) { missing = name; } } while (0)

void gad_qt_dialogs_start(unsigned (*idle_add)(int (*)(void *), void *))
{
  const char *missing = NULL;
  if (getenv("GAD_NO_FILE_PANELS"))
    return;
  gThemeVariable = sym("_ZN22QGuiApplicationPrivate14platform_themeE");
  if (gThemeVariable == NULL)
    missing = "QGuiApplicationPrivate::platform_theme";
  DSYM(p_dialogHelperCtor, "_ZN21QPlatformDialogHelperC2Ev");
  DSYM(p_dialogHelperDtor, "_ZN21QPlatformDialogHelperD2Ev");
  DSYM(p_accept, "_ZN21QPlatformDialogHelper6acceptEv");
  DSYM(p_reject, "_ZN21QPlatformDialogHelper6rejectEv");
  DSYM(p_helperOptions, "_ZNK25QPlatformFileDialogHelper7optionsEv");
  DSYM(p_helperSetOptions, "_ZN25QPlatformFileDialogHelper10setOptionsERK14QSharedPointerI18QFileDialogOptionsE");
  DSYM(p_optWindowTitle, "_ZNK18QFileDialogOptions11windowTitleEv");
  DSYM(p_optFileMode, "_ZNK18QFileDialogOptions8fileModeEv");
  DSYM(p_optAcceptMode, "_ZNK18QFileDialogOptions10acceptModeEv");
  DSYM(p_optTestOption, "_ZNK18QFileDialogOptions10testOptionENS_16FileDialogOptionE");
  DSYM(p_optNameFilters, "_ZNK18QFileDialogOptions11nameFiltersEv");
  DSYM(p_optInitialDirectory, "_ZNK18QFileDialogOptions16initialDirectoryEv");
  DSYM(p_optInitialNameFilter, "_ZNK18QFileDialogOptions27initiallySelectedNameFilterEv");
  DSYM(p_optInitialFiles, "_ZNK18QFileDialogOptions22initiallySelectedFilesEv");
  DSYM(p_optLabelText, "_ZNK18QFileDialogOptions9labelTextENS_11DialogLabelE");
  DSYM(p_optLabelSet, "_ZN18QFileDialogOptions20isLabelExplicitlySetENS_11DialogLabelE");
  DSYM(p_urlFromLocalFile, "_ZN4QUrl13fromLocalFileERK7QString");
  DSYM(p_urlToLocalFile, "_ZNK4QUrl11toLocalFileEv");
  DSYM(p_urlDtor, "_ZN4QUrlD1Ev");
  DSYM(p_windowWinId, "_ZNK7QWindow5winIdEv");
  DSYM(p_platformName, "_ZN15QGuiApplication12platformNameEv");
  DSYM(p_loopCtor, "_ZN10QEventLoopC1EP7QObject");
  DSYM(p_loopExec, "_ZN10QEventLoop4execE6QFlagsINS_17ProcessEventsFlagEE");
  DSYM(p_loopQuit, "_ZN10QEventLoop4quitEv");
  DSYM(p_loopDtor, "_ZN10QEventLoopD1Ev");
  DSYM(p_addPreRoutine, "_Z14qAddPreRoutinePFvvE");
  if (gQt6)
    DSYM(p_arrayAllocate, "_ZN10QArrayData8allocateEPPS_xxxNS_16AllocationOptionE");
  else
    {
      DSYM(p_listDetach, "_ZN9QListData6detachEi");
      DSYM(p_listAppend, "_ZN9QListData6appendEv");
      DSYM(gListSharedNull, "_ZN9QListData11shared_nullE");
    }
  if (missing)
    {
      fprintf(stderr, "qt-appmenu-do: no file panels, Qt lacks %s\n", missing);
      return;
    }
  gThemeEntries = find_theme_slot();
  if (gThemeEntries == 0 || !make_helper_table() || !list_layout_ok())
    {
      fprintf(stderr, "qt-appmenu-do: this Qt does not have the layout the file dialog code reads, no file panels\n");
      gHelperTable = NULL;
      return;
    }
  gad_panel_init(idle_add);
  p_addPreRoutine(patch_theme);
  /* in case this Qt ran its startup routines before the theme was made */
  idle_add(patch_theme_idle, NULL);
}
