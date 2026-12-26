/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The rules of the GTK file dialogs that need no GTK (gtk/chooserrules.c):
 * whether a GTK 2 GtkFileSelection saves, which it does not say, and whether
 * the dialog shows the files the panel chose, in any order. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../gtk/chooser.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* A constant string, as the runtime's link sections need one in the tool. */
  [[NSProcessInfo processInfo] setProcessName:@"t_GtkChooser"];

  START_SET("GtkFileSelection")
  PASS(gad_selection_is_save("Save Picture As", NULL), "a title that speaks of saving is Save");
  PASS(gad_selection_is_save("Datei speichern", ""), "also in German");
  PASS(gad_selection_is_save("Choose", "draft.txt"), "a proposed name is Save");
  PASS(!gad_selection_is_save("Open Picture", ""), "anything else is Open");
  PASS(!gad_selection_is_save(NULL, NULL), "a selection without title is Open");
  END_SET("GtkFileSelection")

  START_SET("chosen files")
  char *ab[] = { "/a", "/b" }, *ba[] = { "/b", "/a" }, *aa[] = { "/a", "/a" };
  PASS(gad_same_paths(ab, 2, ba, 2), "the order of the files does not matter");
  PASS(!gad_same_paths(ab, 2, ab, 1), "a missing file does");
  PASS(!gad_same_paths(ab, 2, aa, 2), "and a different one");
  PASS(gad_same_paths(NULL, 0, NULL, 0), "no files are the same as no files");
  END_SET("chosen files")

  [pool release];
  return 0;
}
