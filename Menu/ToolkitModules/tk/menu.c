/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu tree from the text tk.c's scripts return, without Tcl. */

#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include "menu.h"

#define MAX_FIELDS 7
#define MAX_DEPTH 16

#pragma mark Keys

static const struct
{
  const char *name;
  unsigned mask;
} kModifiers[] = {
  { "ctrl", GAD_GDK_CONTROL_MASK },    { "control", GAD_GDK_CONTROL_MASK },
  { "ctl", GAD_GDK_CONTROL_MASK },     { "c", GAD_GDK_CONTROL_MASK },
  { "shift", GAD_GDK_SHIFT_MASK },     { "shft", GAD_GDK_SHIFT_MASK },
  { "s", GAD_GDK_SHIFT_MASK },         { "alt", GAD_GDK_MOD1_MASK },
  /* X keyboards have Meta on the Alt key. */
  { "meta", GAD_GDK_MOD1_MASK },       { "m", GAD_GDK_MOD1_MASK },
  { "mod1", GAD_GDK_MOD1_MASK },       { "m1", GAD_GDK_MOD1_MASK },
  { "option", GAD_GDK_MOD1_MASK },     { "opt", GAD_GDK_MOD1_MASK },
  { "cmd", GAD_GDK_SUPER_MASK },       { "command", GAD_GDK_SUPER_MASK },
  { "super", GAD_GDK_SUPER_MASK },     { "win", GAD_GDK_SUPER_MASK },
};

/* GDK keyvals are X keysyms. */
static const struct
{
  const char *name;
  unsigned keyval;
} kKeys[] = {
  { "return", 0xff0d },    { "enter", 0xff0d },    { "tab", 0xff09 },
  { "esc", 0xff1b },       { "escape", 0xff1b },   { "backspace", 0xff08 },
  { "del", 0xffff },       { "delete", 0xffff },   { "ins", 0xff63 },
  { "insert", 0xff63 },    { "home", 0xff50 },     { "end", 0xff57 },
  { "left", 0xff51 },      { "up", 0xff52 },       { "right", 0xff53 },
  { "down", 0xff54 },      { "pgup", 0xff55 },     { "pageup", 0xff55 },
  { "page up", 0xff55 },   { "prior", 0xff55 },    { "pgdn", 0xff56 },
  { "pgdown", 0xff56 },    { "pagedown", 0xff56 }, { "page down", 0xff56 },
  { "next", 0xff56 },      { "space", ' ' },       { "plus", '+' },
  { "minus", '-' },        { "equal", '=' },       { "comma", ',' },
  { "period", '.' },       { "slash", '/' },       { "backslash", '\\' },
  { "semicolon", ';' },    { "bracketleft", '[' }, { "bracketright", ']' },
  { "less", '<' },         { "greater", '>' },     { "question", '?' },
  { "exclam", '!' },       { "asterisk", '*' },    { "underscore", '_' },
};

static unsigned key_named(const char *name)
{
  char *end;
  long number;
  if (name[0] > 0x20 && name[0] <= 0x7e && name[1] == '\0')
    {
      return (unsigned char)name[0];
    }
  if ((name[0] == 'F' || name[0] == 'f') && isdigit((unsigned char)name[1]))
    {
      number = strtol(name + 1, &end, 10);
      return *end == '\0' && number >= 1 && number <= 35 ? 0xffbe + (unsigned)number - 1 : 0;
    }
  for (size_t i = 0; i < sizeof kKeys / sizeof kKeys[0]; i++)
    {
      if (strcasecmp(name, kKeys[i].name) == 0)
        {
          return kKeys[i].keyval;
        }
    }
  return 0;
}

static unsigned modifier_named(const char *name, size_t length)
{
  for (size_t i = 0; i < sizeof kModifiers / sizeof kModifiers[0]; i++)
    {
      if (strlen(kModifiers[i].name) == length && strncasecmp(name, kModifiers[i].name, length) == 0)
        {
          return kModifiers[i].mask;
        }
    }
  return 0;
}

int gad_tk_accel(const char *text, unsigned *keyval, unsigned *gdk_mods)
{
  char copy[64];
  char *rest = copy;
  size_t length;
  unsigned mods = 0, key;

  while (*text == ' ')
    {
      text++;
    }
  length = strlen(text);
  while (length > 0 && text[length - 1] == ' ')
    {
      length--;
    }
  if (length > 2 && text[0] == '<' && text[length - 1] == '>')
    {
      text++;
      length -= 2;
    }
  if (length == 0 || length >= sizeof copy)
    {
      return 0;
    }
  memcpy(copy, text, length);
  copy[length] = '\0';
  if (rest[0] == '^' && rest[1] != '\0')
    {
      mods |= GAD_GDK_CONTROL_MASK;
      rest++;
    }
  for (;;)
    {
      /* "Ctrl--" is Control and the minus key, so a separator ends a modifier
         and never stands alone; "Ctrl + O" has spaces around it. */
      size_t name = strcspn(rest, "+- ");
      size_t after = name + strspn(rest + name, " ");
      unsigned mask;
      if (rest[name] == '\0' || name == 0)
        {
          break;
        }
      if (strncasecmp(rest, "Key-", 4) == 0 && rest[4] != '\0')
        {
          rest += 4;
          continue;
        }
      mask = modifier_named(rest, name);
      if (mask == 0)
        {
          break;
        }
      if (rest[after] == '+' || rest[after] == '-')
        {
          after++;
          if (rest[after] != '\0' && rest[after + 1] != '\0')
            {
              after += strspn(rest + after, " ");
            }
        }
      mods |= mask;
      rest += after;
    }
  key = key_named(rest);
  if (key == 0)
    {
      return 0;
    }
  *keyval = key;
  *gdk_mods = mods;
  return 1;
}

int gad_tk_binding_takes(const char *sequence, unsigned keyval, int shift)
{
  static const char *const alt[] = { "Alt-", "Meta-", "Mod1-", "M1-", "M-", "Option-" };
  const char *rest = sequence;
  char name[32];
  size_t length;
  unsigned key;
  int has_alt = 0, needs_shift = 0, found;

  if (*rest++ != '<')
    {
      return 0;
    }
  do
    {
      found = 0;
      for (size_t i = 0; i < sizeof alt / sizeof alt[0] && !found; i++)
        {
          if (strncmp(rest, alt[i], strlen(alt[i])) == 0)
            {
              rest += strlen(alt[i]);
              has_alt = found = 1;
            }
        }
      if (!found && strncmp(rest, "Shift-", 6) == 0)
        {
          rest += 6;
          needs_shift = found = 1;
        }
    }
  while (found);
  if (!has_alt || (needs_shift && !shift))
    {
      return 0;
    }
  if (strncmp(rest, "Key-", 4) == 0)
    {
      rest += 4;
    }
  else if (strncmp(rest, "KeyPress-", 9) == 0)
    {
      rest += 9;
    }
  /* The end is found from the second character on: <Alt-Key->> is the > key. */
  length = rest[0] != '\0' ? 1 + strcspn(rest + 1, ">") : 0;
  if (length == 0 || length >= sizeof name || rest[length] != '>')
    {
      return 0;
    }
  memcpy(name, rest, length);
  name[length] = '\0';
  key = key_named(name);
  /* The keysym of a letter pressed with Shift is the capital one. */
  if (keyval < 0x7f && isalpha((int)keyval))
    {
      keyval = (unsigned)(shift ? toupper((int)keyval) : tolower((int)keyval));
      if (needs_shift && key < 0x7f)
        {
          key = (unsigned)toupper((int)key);
        }
    }
  return key != 0 && key == keyval;
}

#pragma mark Tree

typedef struct
{
  GadNode *node;
  unsigned keyval;
  unsigned mods;
} Accel;

typedef struct
{
  Accel *accels;
  int naccels;
  char **bindings;
  int nbindings;
} Keys;

static void *append(void *array, int *count, size_t size, const void *element)
{
  char *grown = realloc(array, size * (size_t)(*count + 1));
  if (grown == NULL)
    {
      return array;
    }
  memcpy(grown + size * (size_t)*count, element, size);
  ++*count;
  return grown;
}

/* Menu.app takes Alt with the key from the whole desktop for an accelerator
   with Control, and shift or alt accelerators as they are.  These stay with
   the program: a key it reacts to itself, a key bound to something else where
   the user types (IDLE: Alt+C, Alt+X, Alt+N and Alt+P are not its Copy, Cut,
   New File and Print), and one that two items claim, which only the program
   can tell apart (git-gui: Ctrl-A is Select All in a text field, else Add
   Remote). */
static int is_own_key(const Accel *accel, const Keys *keys)
{
  int shift = (accel->mods & GAD_GDK_SHIFT_MASK) != 0;
  if (!(accel->mods & (GAD_GDK_CONTROL_MASK | GAD_GDK_SUPER_MASK)))
    {
      return accel->mods != 0;
    }
  for (int i = 0; i < keys->nbindings; i++)
    {
      if (gad_tk_binding_takes(keys->bindings[i], accel->keyval, shift))
        {
          return 1;
        }
    }
  for (int i = 0; i < keys->naccels; i++)
    {
      const Accel *other = &keys->accels[i];
      if (other != accel && other->mods == accel->mods && other->keyval == accel->keyval)
        {
          return 1;
        }
    }
  return 0;
}

/* The only place that decides what happens to a key that stays with the
   program. */
static void set_key(const Accel *accel, int is_own)
{
  gad_node_set_accel(accel->node, accel->keyval, accel->mods);
  if (is_own && (accel->mods & GAD_GDK_CONTROL_MASK))
    {
      gad_node_keep_control_key(accel->node);
    }
  accel->node->key_is_own = is_own;
}

/* Tcl 8.6 writes a character beyond U+FFFF as two surrogates of three bytes,
   which is not UTF-8. */
static char *title_from(const char *text)
{
  const unsigned char *in = (const unsigned char *)text;
  char *title = malloc(strlen(text) + 1);
  char *out = title;
  if (title == NULL)
    {
      return NULL;
    }
  while (*in != '\0')
    {
      if (in[0] == 0xed && (in[1] & 0xf0) == 0xa0 && in[2] != '\0' && in[3] == 0xed && (in[4] & 0xf0) == 0xb0
          && in[5] != '\0')
        {
          unsigned high = ((in[1] & 0x0fu) << 6) | (in[2] & 0x3fu);
          unsigned low = ((in[4] & 0x0fu) << 6) | (in[5] & 0x3fu);
          unsigned c = 0x10000 + (high << 10) + low;
          *out++ = (char)(0xf0 | (c >> 18));
          *out++ = (char)(0x80 | ((c >> 12) & 0x3f));
          *out++ = (char)(0x80 | ((c >> 6) & 0x3f));
          *out++ = (char)(0x80 | (c & 0x3f));
          in += 6;
        }
      else
        {
          *out++ = (char)*in++;
        }
    }
  *out = '\0';
  return title;
}

static GadNode *node_from(char *const *fields, void *interp)
{
  GadNode *node = gad_node_new();
  size_t length = strlen(fields[1]) + 1;
  GadTkTarget *target = malloc(sizeof *target + length);
  if (node == NULL || target == NULL)
    {
      free(target);
      gad_node_free(node);
      return NULL;
    }
  target->interp = interp;
  target->index = atoi(fields[2]);
  memcpy(target->menu, fields[1], length);
  node->widget = target;
  node->widget_free = free;
  node->title = title_from(fields[3]);
  return node;
}

GadNode *gad_tk_tree(const char *records, void *interp, int *dynamic)
{
  GadNode *open[MAX_DEPTH];
  int depth = 0;
  Keys keys = { 0 };
  char *copy = strdup(records);
  char *next = copy;

  open[0] = gad_node_new();
  *dynamic = 0;
  while (next != NULL && *next != '\0' && open[0] != NULL)
    {
      char *fields[MAX_FIELDS];
      char *field = next;
      int count = 0;
      GadNode *node = NULL;
      next = strchr(next, GAD_TK_RECORD);
      if (next != NULL)
        {
          *next++ = '\0';
        }
      while (field != NULL && count < MAX_FIELDS)
        {
          fields[count++] = field;
          field = strchr(field, GAD_TK_FIELD);
          if (field != NULL)
            {
              *field++ = '\0';
            }
        }
      switch (fields[0][0])
        {
          case 'I':
            if (count == 7 && (node = node_from(fields, interp)) != NULL)
              {
                Accel accel = { node, 0, 0 };
                node->enabled = atoi(fields[5]);
                node->state = atoi(fields[6]);
                if (gad_tk_accel(fields[4], &accel.keyval, &accel.mods))
                  {
                    if (accel.keyval < 0x7f)
                      {
                        accel.keyval = (unsigned)tolower((int)accel.keyval);
                      }
                    keys.accels = append(keys.accels, &keys.naccels, sizeof accel, &accel);
                  }
              }
            break;
          case 'M':
            if (count == 5 && depth + 1 < MAX_DEPTH && (node = node_from(fields, interp)) != NULL)
              {
                node->enabled = atoi(fields[4]);
                node->has_submenu = 1;
              }
            break;
          case 'E':
            depth -= depth > 0;
            break;
          case 'S':
            node = gad_node_new();
            if (node != NULL)
              {
                node->separator = 1;
              }
            break;
          case 'D':
            ++*dynamic;
            break;
          case 'K':
            if (count == 2)
              {
                keys.bindings = append(keys.bindings, &keys.nbindings, sizeof fields[1], &fields[1]);
              }
            break;
        }
      if (node != NULL)
        {
          gad_node_add_child(open[depth], node);
          if (node->has_submenu)
            {
              open[++depth] = node;
            }
        }
    }
  for (int i = 0; i < keys.naccels; i++)
    {
      set_key(&keys.accels[i], is_own_key(&keys.accels[i], &keys));
    }
  free(keys.accels);
  free(keys.bindings);
  free(copy);
  return open[0];
}
