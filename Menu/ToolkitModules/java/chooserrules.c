/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the values of a JFileChooser mean for the desktop's panel, without
 * any call into Java. */

#include <stdlib.h>
#include <string.h>
#include "chooser.h"
#include "panelclient.h"

char *gad_java_utf8(const uint16_t *text, size_t length)
{
  char *out = malloc(length * 3 + 1);
  size_t n = 0;
  if (out == NULL)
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
          /* A lone half of a pair names no character. */
          c = 0xfffd;
        }
      if (c < 0x80)
        {
          out[n++] = (char)c;
        }
      else if (c < 0x800)
        {
          out[n++] = (char)(0xc0 | c >> 6);
          out[n++] = (char)(0x80 | (c & 0x3f));
        }
      else if (c < 0x10000)
        {
          out[n++] = (char)(0xe0 | c >> 12);
          out[n++] = (char)(0x80 | (c >> 6 & 0x3f));
          out[n++] = (char)(0x80 | (c & 0x3f));
        }
      else
        {
          out[n++] = (char)(0xf0 | c >> 18);
          out[n++] = (char)(0x80 | (c >> 12 & 0x3f));
          out[n++] = (char)(0x80 | (c >> 6 & 0x3f));
          out[n++] = (char)(0x80 | (c & 0x3f));
        }
    }
  out[n] = '\0';
  return out;
}

uint16_t *gad_java_utf16(const char *text, size_t *length)
{
  const unsigned char *s = (const unsigned char *)text;
  size_t size = strlen(text);
  uint16_t *out = malloc(sizeof *out * (size + 1));
  size_t n = 0;
  if (out == NULL)
    {
      return NULL;
    }
  for (size_t i = 0; i < size;)
    {
      uint32_t c = s[i];
      int more = c < 0x80 ? 0 : c >= 0xf8 ? -1 : c >= 0xf0 ? 3 : c >= 0xe0 ? 2 : c >= 0xc0 ? 1 : -1;
      int valid = more >= 0 && i + (size_t)more < size;
      for (int k = 1; valid && k <= more; k++)
        {
          valid = (s[i + (size_t)k] & 0xc0) == 0x80;
        }
      if (!valid)
        {
          /* Not UTF-8: one replacement character per byte. */
          out[n++] = 0xfffd;
          i++;
          continue;
        }
      c &= more == 0 ? 0x7f : 0x3f >> more;
      for (int k = 1; k <= more; k++)
        {
          c = c << 6 | (s[i + (size_t)k] & 0x3f);
        }
      i += (size_t)more + 1;
      if (c >= 0x10000)
        {
          c -= 0x10000;
          out[n++] = (uint16_t)(0xd800 + (c >> 10));
          out[n++] = (uint16_t)(0xdc00 + (c & 0x3ff));
        }
      else
        {
          out[n++] = (uint16_t)c;
        }
    }
  *length = n;
  return out;
}

int gad_java_panel_mode(int dialog_type, int selection_mode)
{
  if (selection_mode == GAD_JAVA_DIRECTORIES_ONLY)
    {
      return GAD_PANEL_FOLDER;
    }
  return dialog_type == GAD_JAVA_SAVE_DIALOG ? GAD_PANEL_SAVE : GAD_PANEL_OPEN;
}

char *gad_java_extension_pattern(const char *extension)
{
  size_t length = strlen(extension);
  char *pattern;
  if (length == 0)
    {
      return NULL;
    }
  if (strchr(extension, '*') != NULL)
    {
      return strdup(extension);
    }
  pattern = malloc(length + 3);
  if (pattern == NULL)
    {
      return NULL;
    }
  strcpy(pattern, extension[0] == '.' ? "*" : "*.");
  strcat(pattern, extension);
  return pattern;
}
