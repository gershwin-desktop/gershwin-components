/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#define _GNU_SOURCE
#include <string.h>
#include "chooser.h"

int gad_selection_is_save(const char *title, const char *proposed_name)
{
  /* The verb of the title in the languages GTK 2 programs mostly come in. */
  static const char *const verbs[] = { "save", "speichern", "enregistrer", "guardar", "salvar",
                                       "salva", "opslaan", "spara", "lagre", "tallenna", "zapisz",
                                       "export", NULL };
  if (proposed_name && proposed_name[0] != '\0')
    {
      return 1;
    }
  for (int i = 0; title && verbs[i]; i++)
    {
      if (strcasestr(title, verbs[i]))
        {
          return 1;
        }
    }
  return 0;
}

int gad_same_paths(char *const *a, int na, char *const *b, int nb)
{
  if (na != nb)
    {
      return 0;
    }
  for (int i = 0; i < na; i++)
    {
      int found = 0;
      for (int j = 0; j < nb && !found; j++)
        {
          found = strcmp(a[i], b[j]) == 0;
        }
      if (!found)
        {
          return 0;
        }
    }
  return 1;
}
