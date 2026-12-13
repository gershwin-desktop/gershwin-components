/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "SessionAgent.h"

#define VALUE_START "<string>~/"

int GSSessionAgentLabel(const char *name, char *buf, size_t size)
{
  const char *slash = strrchr(name, '/');
  const char *base = slash != NULL ? slash + 1 : name;
  int n = snprintf(buf, size, "%s%s", GS_SESSION_AGENT_PREFIX, base);

  return (n < 0 || (size_t)n >= size) ? -1 : 0;
}

/* home as XML character data, malloc()ed */
static char *escapedForXML(const char *s)
{
  char *out = malloc(strlen(s) * 5 + 1);   /* "&amp;" is the longest */
  char *o = out;

  if (out == NULL)
    {
      return NULL;
    }
  for (; *s != '\0'; s++)
    {
      if (*s == '&')
        {
          memcpy(o, "&amp;", 5);
          o += 5;
        }
      else if (*s == '<')
        {
          memcpy(o, "&lt;", 4);
          o += 4;
        }
      else if (*s == '>')
        {
          memcpy(o, "&gt;", 4);
          o += 4;
        }
      else
        {
          *o++ = *s;
        }
    }
  *o = '\0';
  return out;
}

char *GSSessionAgentExpandHome(const char *plist, const char *home)
{
  size_t startLen = strlen(VALUE_START);
  char *xmlHome = escapedForXML(home);
  size_t homeLen;
  size_t count = 0;
  const char *p;
  char *out, *o;

  if (xmlHome == NULL)
    {
      return NULL;
    }
  homeLen = strlen(xmlHome);
  for (p = strstr(plist, VALUE_START); p != NULL; p = strstr(p + startLen, VALUE_START))
    {
      count++;
    }
  /* Each "~" becomes the home: at most homeLen - 1 bytes more each */
  out = malloc(strlen(plist) + count * homeLen + 1);
  if (out == NULL)
    {
      free(xmlHome);
      return NULL;
    }
  o = out;
  for (p = plist; *p != '\0'; )
    {
      if (strncmp(p, VALUE_START, startLen) == 0)
        {
          memcpy(o, "<string>", 8);
          o += 8;
          memcpy(o, xmlHome, homeLen);
          o += homeLen;
          p += startLen - 1;       /* continue at the "/" */
        }
      else
        {
          *o++ = *p++;
        }
    }
  *o = '\0';
  free(xmlHome);
  return out;
}

int GSSessionAgentWriteExpandedCopy(const char *src, const char *dst, const char *home)
{
  FILE *in = fopen(src, "r");
  FILE *out;
  char *text = NULL;
  char *expanded;
  size_t len = 0, cap = 0, n;
  int err;

  if (in == NULL)
    {
      return -1;
    }
  do
    {
      if (len + 4096 + 1 > cap)
        {
          char *bigger = realloc(text, cap + 8192);

          if (bigger == NULL)
            {
              err = errno;
              free(text);
              fclose(in);
              errno = err;
              return -1;
            }
          text = bigger;
          cap += 8192;
        }
      n = fread(text + len, 1, 4096, in);
      len += n;
    }
  while (n > 0);
  err = ferror(in) ? EIO : 0;
  fclose(in);
  if (err != 0)
    {
      free(text);
      errno = err;
      return -1;
    }
  text[len] = '\0';

  expanded = GSSessionAgentExpandHome(text, home);
  free(text);
  if (expanded == NULL)
    {
      errno = ENOMEM;
      return -1;
    }
  out = fopen(dst, "w");
  if (out == NULL)
    {
      err = errno;
      free(expanded);
      errno = err;
      return -1;
    }
  n = strlen(expanded);
  err = fwrite(expanded, 1, n, out) != n ? EIO : 0;
  free(expanded);
  if (fclose(out) != 0 && err == 0)
    {
      err = errno;
    }
  if (err != 0)
    {
      unlink(dst);
      errno = err;
      return -1;
    }
  return 0;
}
