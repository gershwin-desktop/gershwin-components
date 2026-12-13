/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "SoundAudiod.h"

#include <stdio.h>
#include <string.h>

#define SoundAudiodShiftLevels 8

static void
SoundAudiodCopy(char *to, size_t size, const char *from, size_t length)
{
  if (length >= size)
    {
      length = size - 1;
    }
  memcpy(to, from, length);
  to[length] = '\0';
}

/* "(play/rec)", or with hw.snd.verbose "(1p:1v/1r:0v)" */
static void
SoundAudiodParseMode(const char *mode, int *play, int *record)
{
  int p = 0, r = 0;

  if (mode != NULL && sscanf(mode, "(%dp:%*dv/%dr:", &p, &r) == 2)
    {
      *play = p > 0;
      *record = r > 0;
    }
  else
    {
      *play = mode != NULL && strstr(mode, "play") != NULL;
      *record = mode != NULL && strstr(mode, "rec") != NULL;
    }
}

/* One line, "pcm2: <Realtek ALC897 (Analog)> (play/rec) default". Returns
   0 for a line that is not a device. */
static int
SoundAudiodParseLine(const char *line, size_t length, int userspace,
                     SoundAudiodDevice *d)
{
  const char *end = line + length;
  const char *colon, *lt = NULL, *gt = NULL, *p;
  char mode[64];

  /* indented lines are a device's details (hw.snd.verbose) */
  if (length == 0 || line[0] == ' ' || line[0] == '\t')
    {
      return 0;
    }
  colon = memchr(line, ':', length);
  if (colon == NULL || colon == line)
    {
      return 0;
    }
  for (p = colon; p < end; p++)
    {
      if (*p == '<' && lt == NULL)
        {
          lt = p;
        }
      if (*p == '>' && lt != NULL)
        {
          gt = p;
        }
    }
  if (lt == NULL || gt == NULL)
    {
      return 0;
    }
  memset(d, 0, sizeof(*d));
  SoundAudiodCopy(d->ident, sizeof(d->ident), line, (size_t)(colon - line));
  SoundAudiodCopy(d->desc, sizeof(d->desc), lt + 1, (size_t)(gt - lt - 1));
  p = memchr(gt, '(', (size_t)(end - gt));
  if (p != NULL)
    {
      SoundAudiodCopy(mode, sizeof(mode), p, (size_t)(end - p));
    }
  SoundAudiodParseMode(p != NULL ? mode : NULL, &d->play, &d->record);
  d->userspace = userspace;
  d->unit = -1;
  if (!userspace && sscanf(d->ident, "pcm%d", &d->unit) != 1)
    {
      return 0;
    }
  return 1;
}

static const SoundAudiodHeadset *
SoundAudiodHeadsetFor(const char *node, const SoundAudiodHeadset *headsets,
                      int nheadsets)
{
  int i;

  for (i = 0; headsets != NULL && i < nheadsets; i++)
    {
      if (strcmp(headsets[i].node, node) == 0)
        {
          return &headsets[i];
        }
    }
  return NULL;
}

int
SoundAudiodParseSndstat(const char *text, const SoundAudiodHeadset *headsets,
                        int nheadsets, SoundAudiodDevice *devices, int max)
{
  const char *line, *next;
  int count = 0, userspace = 0, same, i;

  for (line = text; line != NULL && *line != '\0' && count < max;
       line = next)
    {
      const char *newline = strchr(line, '\n');
      size_t length = newline ? (size_t)(newline - line) : strlen(line);
      SoundAudiodDevice *d = &devices[count];

      next = newline ? newline + 1 : NULL;
      if (strncmp(line, "Installed devices from userspace", 32) == 0)
        {
          userspace = 1;
          continue;
        }
      if (!SoundAudiodParseLine(line, length, userspace, d))
        {
          continue;
        }
      if (strcmp(d->ident, "dsp") == 0)
        {
          continue;
        }
      if (strncmp(d->ident, "dsp.bt", 6) == 0)
        {
          /* a headset's mixer says "virtual_oss device" and (play/rec)
             whatever it carries */
          const SoundAudiodHeadset *h
            = SoundAudiodHeadsetFor(d->ident, headsets, nheadsets);

          if (h == NULL)
            {
              continue;
            }
          snprintf(d->desc, sizeof(d->desc), "%s", h->name);
          d->bluetooth = 1;
          d->play = 1;
          d->record = h->handsfree && h->address[0] != '\0';
        }
      if (!d->play && !d->record)
        {
          continue;
        }
      for (same = 0, i = 0; i < count; i++)
        {
          if (strcmp(devices[i].desc, d->desc) == 0)
            {
              same++;
            }
        }
      if (same == 0)
        {
          snprintf(d->name, sizeof(d->name), "%s", d->desc);
        }
      else
        {
          snprintf(d->name, sizeof(d->name), "%s #%d", d->desc, same + 1);
        }
      count++;
    }
  return count;
}

int
SoundAudiodIndexOfName(const SoundAudiodDevice *devices, int count,
                       const char *name, int play)
{
  int i;

  if (name == NULL || name[0] == '\0')
    {
      return -1;
    }
  for (i = 0; i < count; i++)
    {
      if ((play ? devices[i].play : devices[i].record)
          && strcmp(devices[i].name, name) == 0)
        {
          return i;
        }
    }
  return -1;
}

int
SoundAudiodScutilValue(const char *text, const char *key, char *value,
                       size_t size)
{
  size_t keyLength = strlen(key);
  const char *line, *end;

  for (line = text; line != NULL && *line != '\0';
       line = end ? end + 1 : NULL)
    {
      end = strchr(line, '\n');
      /* the dictionary's own keys are indented by two spaces; deeper
         ones belong to a nested array or dictionary */
      if (strncmp(line, "  ", 2) == 0 && line[2] != ' '
          && strncmp(line + 2, key, keyLength) == 0
          && strncmp(line + 2 + keyLength, " : ", 3) == 0)
        {
          const char *start = line + 2 + keyLength + 3;
          size_t length = end ? (size_t)(end - start) : strlen(start);

          SoundAudiodCopy(value, size, start, length);
          return 1;
        }
    }
  return 0;
}

int
SoundAudiodVolumeForShift(int shift)
{
  if (shift >= 0)
    {
      return 100;
    }
  if (shift <= -SoundAudiodShiftLevels)
    {
      return 0;
    }
  /* 100 * (levels + shift) / levels, rounded half up */
  return (200 * (SoundAudiodShiftLevels + shift) + SoundAudiodShiftLevels)
    / (2 * SoundAudiodShiftLevels);
}

int
SoundAudiodShiftForVolume(int volume)
{
  int shift;

  if (volume <= 0)
    {
      return SoundAudiodSilentShift;
    }
  if (volume >= 100)
    {
      return 0;
    }
  /* (volume - 100) * levels / 100, rounded to the nearest step */
  shift = -(((100 - volume) * SoundAudiodShiftLevels + 50) / 100);
  return shift <= -SoundAudiodShiftLevels ? SoundAudiodSilentShift : shift;
}
