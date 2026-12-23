/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include "menu.h"

#pragma mark Text

static size_t put_utf8(char *out, uint32_t c)
{
  if (c < 0x80)
    {
      out[0] = (char)c;
      return 1;
    }
  if (c < 0x800)
    {
      out[0] = (char)(0xc0 | (c >> 6));
      out[1] = (char)(0x80 | (c & 0x3f));
      return 2;
    }
  if (c < 0x10000)
    {
      out[0] = (char)(0xe0 | (c >> 12));
      out[1] = (char)(0x80 | ((c >> 6) & 0x3f));
      out[2] = (char)(0x80 | (c & 0x3f));
      return 3;
    }
  out[0] = (char)(0xf0 | (c >> 18));
  out[1] = (char)(0x80 | ((c >> 12) & 0x3f));
  out[2] = (char)(0x80 | ((c >> 6) & 0x3f));
  out[3] = (char)(0x80 | (c & 0x3f));
  return 4;
}

static void strip_html(char *text)
{
  static const struct { const char *name; char character; } entities[] = {
    { "&amp;", '&' }, { "&lt;", '<' }, { "&gt;", '>' }, { "&quot;", '"' }, { "&nbsp;", ' ' }
  };
  char *out = text;
  while (*text != '\0')
    {
      const char *end = *text == '<' ? strchr(text, '>') : NULL;
      size_t length = 1;
      char c = *text;
      if (end != NULL)
        {
          text += end - text + 1;
          continue;
        }
      for (size_t i = 0; i < sizeof entities / sizeof entities[0]; i++)
        {
          if (strncmp(text, entities[i].name, strlen(entities[i].name)) == 0)
            {
              length = strlen(entities[i].name);
              c = entities[i].character;
            }
        }
      *out++ = c;
      text += length;
    }
  *out = '\0';
}

char *gad_java_title(const uint16_t *text, size_t length)
{
  /* One UTF-16 unit never needs more than three bytes. */
  char *title = malloc(length * 3 + 1);
  size_t out = 0;
  if (title == NULL)
    {
      return NULL;
    }
  for (size_t i = 0; i < length; i++)
    {
      uint32_t c = text[i];
      if (c >= 0xd800 && c < 0xdc00 && i + 1 < length && text[i + 1] >= 0xdc00 && text[i + 1] < 0xe000)
        {
          c = 0x10000 + ((c - 0xd800) << 10) + (text[++i] - 0xdc00u);
        }
      else if (c >= 0xd800 && c < 0xe000)
        {
          c = 0xfffd; /* half a character */
        }
      /* A menu title is one line of text. */
      if (c < 0x20)
        {
          c = ' ';
        }
      out += put_utf8(title + out, c);
    }
  title[out] = '\0';
  if (strncasecmp(title, "<html>", 6) == 0)
    {
      strip_html(title);
    }
  return title;
}

#pragma mark Keys

/* The codes of java.awt.event.KeyEvent that are not the character itself. */
static const struct { int code; unsigned keyval; } kKeys[] = {
  { 0x0a, 0xff0d }, { 0x08, 0xff08 }, { 0x09, 0xff09 }, { 0x1b, 0xff1b }, /* Enter, BackSpace, Tab, Escape */
  { 0x21, 0xff55 }, { 0x22, 0xff56 }, { 0x23, 0xff57 }, { 0x24, 0xff50 }, /* Page Up, Page Down, End, Home */
  { 0x25, 0xff51 }, { 0x26, 0xff52 }, { 0x27, 0xff53 }, { 0x28, 0xff54 }, /* Left, Up, Right, Down */
  { 0xe0, 0xff52 }, { 0xe1, 0xff54 }, { 0xe2, 0xff51 }, { 0xe3, 0xff53 }, /* the same on the keypad */
  { 0x7f, 0xffff }, { 0x9b, 0xff63 },                                     /* Delete, Insert */
  { 0x6a, '*' }, { 0x6b, '+' }, { 0x6d, '-' }, { 0x6e, '.' }, { 0x6f, '/' }, /* on the keypad */
  { 0xde, '\'' }, { 0xc0, '`' }, { 0x96, '&' }, { 0x97, '*' }, { 0x98, '"' }, { 0x99, '<' }, { 0xa0, '>' },
  { 0xa1, '{' }, { 0xa2, '}' }, { 0x200, '@' }, { 0x201, ':' }, { 0x202, '^' }, { 0x203, '$' }, { 0x205, '!' },
  { 0x207, '(' }, { 0x208, '#' }, { 0x209, '+' }, { 0x20a, ')' }, { 0x20b, '_' }
};

static unsigned keyval_for_code(int code)
{
  for (size_t i = 0; i < sizeof kKeys / sizeof kKeys[0]; i++)
    {
      if (kKeys[i].code == code)
        {
          return kKeys[i].keyval;
        }
    }
  if (code >= 0x70 && code <= 0x7b) /* F1 to F12 */
    {
      return 0xffbeu + (unsigned)(code - 0x70);
    }
  if (code >= 0xf000 && code <= 0xf00b) /* F13 to F24 */
    {
      return 0xffcau + (unsigned)(code - 0xf000);
    }
  if (code >= 0x60 && code <= 0x69) /* the digits of the keypad */
    {
      return '0' + (unsigned)(code - 0x60);
    }
  if (code == ' ' || (code >= ',' && code <= '9') || code == ';' || code == '=' || (code >= 'A' && code <= ']'))
    {
      return (unsigned)code;
    }
  return 0;
}

int gad_java_accel(int key_code, int key_char, int modifiers, unsigned *keyval, unsigned *gdk_mods)
{
  /* The bits of java.awt.event.InputEvent: a KeyStroke has the old and the new
     ones, the old ones being the lower. */
  static const struct { int bits; unsigned gdk; } masks[] = {
    { 1 | 64, GAD_GDK_SHIFT_MASK }, { 2 | 128, GAD_GDK_CONTROL_MASK },
    { 4 | 256, GAD_GDK_SUPER_MASK }, { 8 | 512, GAD_GDK_MOD1_MASK }
  };
  *keyval = key_code != 0 ? keyval_for_code(key_code) : key_char >= 0x20 && key_char <= 0x7e ? (unsigned)key_char : 0;
  *gdk_mods = 0;
  for (size_t i = 0; i < sizeof masks / sizeof masks[0]; i++)
    {
      if (modifiers & masks[i].bits)
        {
          *gdk_mods |= masks[i].gdk;
        }
    }
  return *keyval != 0;
}

int gad_java_accel_text(const char *text, unsigned *keyval, unsigned *gdk_mods)
{
  /* jEdit: C, S, A and M in one word, then the key, both in its own spelling. */
  static const struct { char letter; unsigned gdk; } letters[] = {
    { 'C', GAD_GDK_CONTROL_MASK }, { 'S', GAD_GDK_SHIFT_MASK }, { 'A', GAD_GDK_MOD1_MASK }, { 'M', GAD_GDK_SUPER_MASK }
  };
  static const struct { const char *name; const char *label; } keys[] = {
    { "ENTER", "Return" }, { "DELETE", "Delete" }, { "INSERT", "Insert" }, { "HOME", "Home" }, { "END", "End" },
    { "PAGE_UP", "PgUp" }, { "PAGE_DOWN", "PgDown" }, { "UP", "Up" }, { "DOWN", "Down" }, { "LEFT", "Left" },
    { "RIGHT", "Right" }, { "TAB", "Tab" }, { "SPACE", "Space" }, { "ESCAPE", "Esc" }, { "BACK_SPACE", "Backspace" }
  };
  const char *plus = strchr(text, '+');
  unsigned mods = 0;
  if (gad_parse_accel_label(text, NULL, keyval, gdk_mods))
    {
      return 1;
    }
  if (plus != NULL && plus != text)
    {
      for (const char *c = text; c < plus; c++)
        {
          unsigned found = 0;
          for (size_t i = 0; i < sizeof letters / sizeof letters[0]; i++)
            {
              if (letters[i].letter == *c)
                {
                  found = letters[i].gdk;
                }
            }
          if (found == 0)
            {
              return 0;
            }
          mods |= found;
        }
      text = plus + 1;
    }
  for (size_t i = 0; i < sizeof keys / sizeof keys[0]; i++)
    {
      if (strcmp(text, keys[i].name) == 0)
        {
          text = keys[i].label;
        }
    }
  if (!gad_parse_accel_label(text, NULL, keyval, gdk_mods) || *gdk_mods != 0)
    {
      return 0;
    }
  *gdk_mods = mods;
  return 1;
}

void gad_java_set_accel(GadNode *node, unsigned keyval, unsigned gdk_mods)
{
  gad_node_set_accel(node, keyval, gdk_mods);
  node->key_is_own = !(gdk_mods & GAD_GDK_CONTROL_MASK);
}

#define NS_ALT     (1UL << 19)
#define NS_COMMAND (1UL << 20)

static int has_key(const GadNode *node, const char *key, unsigned long mods)
{
  if (node->mods == mods && strcmp(node->key, key) == 0)
    {
      return 1;
    }
  for (int i = 0; i < node->nchildren; i++)
    {
      if (has_key(node->children[i], key, mods))
        {
          return 1;
        }
    }
  return 0;
}

static void keep_alt_keys(GadNode *root, GadNode *node)
{
  if (node->key[0] != '\0' && !node->key_is_own && (node->mods & (NS_COMMAND | NS_ALT)) == NS_COMMAND
      && has_key(root, node->key, (node->mods & ~NS_COMMAND) | NS_ALT))
    {
      gad_node_keep_control_key(node);
    }
  for (int i = 0; i < node->nchildren; i++)
    {
      keep_alt_keys(root, node->children[i]);
    }
}

void gad_java_keep_alt_keys(GadNode *root)
{
  keep_alt_keys(root, root);
}
