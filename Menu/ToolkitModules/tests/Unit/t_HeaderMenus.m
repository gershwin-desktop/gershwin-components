/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <string.h>
#include "../../core/node.c"
#include "../../gtk/headerrules.c"

/* Items are named by letters: "-" a separator, a capital letter one for Help. */
static GadHeaderMenu Menu(const char *title, int primary, const char *letters)
{
  GadHeaderMenu m = { title ? strdup(title) : NULL, primary, gad_node_new(), NULL };
  m.is_help = calloc(strlen(letters) + 1, 1);
  for (int i = 0; letters[i]; i++)
    {
      GadNode *item = gad_node_new();
      if (letters[i] == '-')
        {
          item->separator = 1;
        }
      else
        {
          item->title = strndup(letters + i, 1);
          m.is_help[i] = letters[i] >= 'A' && letters[i] <= 'Z';
        }
      gad_node_add_child(m.menu, item);
    }
  return m;
}

/* "File:ab-c Other:d" */
static NSString *Bar(GadHeaderMenu *menus, int count)
{
  GadNode *bar = gad_header_bar(menus, count, "File", "Help");
  NSMutableArray *out = [NSMutableArray array];
  for (int i = 0; bar && i < bar->nchildren; i++)
    {
      NSMutableString *text = [NSMutableString stringWithFormat:@"%s:", bar->children[i]->title];
      for (int j = 0; j < bar->children[i]->nchildren; j++)
        {
          GadNode *item = bar->children[i]->children[j];
          [text appendString:item->separator ? @"-" : [NSString stringWithUTF8String:item->title]];
        }
      [out addObject:text];
    }
  gad_node_free(bar);
  return [out componentsJoinedByString:@" "];
}

static int TitleIs(const char *tooltip, const char *label, const char *expected)
{
  char *title = gad_header_title(tooltip, label);
  int same = title && expected ? strcmp(title, expected) == 0 : title == NULL && expected == NULL;
  free(title);
  return same;
}

int main(void)
{
  @autoreleasepool
    {
      START_SET("the menus of a header bar")
        GadHeaderMenu one[] = { Menu("Main Menu", 1, "a-b-CD") };
        PASS_EQUAL(Bar(one, 1), @"File:a-b Help:CD", "the main menu becomes File and Help");

        GadHeaderMenu order[] = { Menu("View", 0, "c"), Menu("Main Menu", 1, "aB"), Menu("Sort", 0, "d") };
        PASS_EQUAL(Bar(order, 3), @"File:a View:c Sort:d Help:B",
                   "File is first, Help last, the others keep their order");

        GadHeaderMenu unnamed[] = { Menu("Main Menu", 1, "a"), Menu(NULL, 0, "b") };
        PASS_EQUAL(Bar(unnamed, 2), @"File:a-b", "a button without a name adds to File");

        GadHeaderMenu own[] = { Menu("View", 0, "cH") };
        PASS_EQUAL(Bar(own, 1), @"View:cH", "a named menu keeps its help items");

        GadHeaderMenu lines[] = { Menu("Main Menu", 1, "-a-B-c-") };
        PASS_EQUAL(Bar(lines, 1), @"File:a-c Help:B", "no separator is left at an edge or doubled");

        GadHeaderMenu help[] = { Menu("Main Menu", 1, "AB") };
        PASS_EQUAL(Bar(help, 1), @"Help:AB", "a menu without items is left out");

        GadHeaderMenu empty[] = { Menu("Main Menu", 1, "") };
        PASS(gad_header_bar(empty, 1, "File", "Help") == NULL, "no items, no menu bar");
        PASS(gad_header_bar(NULL, 0, "File", "Help") == NULL, "no buttons, no menu bar");
      END_SET("the menus of a header bar")

      START_SET("titles")
        PASS(TitleIs("View Options", "Open", "View Options"), "a tooltip names the button");
        PASS(TitleIs(NULL, "_Open", "Open"), "else its label, without mnemonic");
        PASS(TitleIs("Select a Media File, Folder or URL", "Open", "Open"),
             "a tooltip that is a sentence gives way to the label");
        PASS(TitleIs("Select a Media File, Folder or URL", "", "Select a Media File, Folder or URL"),
             "unless there is no label");
        PASS(TitleIs("Ge\303\266ffnete Dateien w\303\244hlen", "x", "Ge\303\266ffnete Dateien w\303\244hlen"),
             "characters are counted, not bytes");
        PASS(TitleIs("", "", NULL), "a button without both has no name");
      END_SET("titles")

      START_SET("actions")
        PASS(gad_action_is_help("app.about") && gad_action_is_help("win.show-help-overlay")
             && gad_action_is_help("app.shortcuts") && !gad_action_is_help("win.save"),
             "about, help and shortcuts are for Help");
        PASS(!gad_action_is_help("help.save") && !gad_action_is_help(NULL),
             "the group of an action does not count");
        PASS(gad_action_is_about("app.show-about") && !gad_action_is_about("app.help"), "about is about");
      END_SET("actions")

      START_SET("items of a model")
        GadModelList list = { NULL, 0, 0 };
        for (int i = 0; i < 3; i++)
          {
            GadModelItem *item = gad_model_list_add(&list);
            item->label = strdup(i == 1 ? "Other" : "Same");
            item->accel = strdup(i == 0 ? "1" : "3");
          }
        const GadModelItem *found = gad_model_list_find(&list, "Same");
        PASS(found && strcmp(found->accel, "1") == 0, "an item is found by its label");
        PASS(gad_model_list_find(&list, "Hidden") == NULL, "one that is not there is not");
        found = gad_model_list_find(&list, "Same");
        PASS(found && strcmp(found->accel, "3") == 0, "the next of the same name is another item");
        gad_model_list_clear(&list);
        PASS(list.count == 0 && list.next == 0, "a cleared list starts over");

        char *plain = gad_strip_mnemonic("_Save __all__ _As");
        PASS_EQUAL([NSString stringWithUTF8String:plain], @"Save _all_ As", "mnemonics are taken out");
        free(plain);
      END_SET("items of a model")
    }
  return 0;
}
