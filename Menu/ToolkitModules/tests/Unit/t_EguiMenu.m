/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <string.h>
#include "../../core/node.c"
#import "../../egui/menu.h"

static NSArray *Rows(NSString *json)
{
  return [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding]
                                         options:0 error:NULL];
}

static GadNode *At(GadNode *root, int menu, int item)
{
  int path[2] = { menu, item };
  return gad_node_at_path(root, path, 2);
}

static NSDictionary *Shortcut(NSString *text)
{
  return @{ @"id" : @"x", @"shortcut" : text };
}

int main(void)
{
  @autoreleasepool
    {
      unsigned key, mods;

      START_SET("menus with ids")
        GadNode *root = GadEguiTreeForRows(Rows(@"["
          "{\"id\":\"file.new\",\"label\":\"New\",\"path\":[\"File\"],\"shortcut\":\"Cmd+N\",\"enabled\":true,\"checked\":null},"
          "{\"id\":\"\",\"label\":\"---\",\"path\":[\"File\"]},"
          "{\"id\":\"a\",\"label\":\"A\",\"path\":[\"File\",\"Export\"],\"shortcut\":null,\"enabled\":false,\"checked\":null},"
          "{\"id\":\"b\",\"label\":\"B\",\"path\":[\"View\"],\"enabled\":true,\"checked\":true},"
          "{\"id\":\"c\",\"label\":\"C\",\"path\":[\"View\"],\"enabled\":true,\"checked\":false,\"mixed\":true},"
          "{\"id\":\"d\",\"label\":\"D\",\"path\":[\"File\"],\"enabled\":true},"
          "{\"id\":\"p\",\"label\":\"Palette only\",\"path\":[],\"enabled\":true}]"));
        PASS(root && root->nchildren == 2, "one menu per title, in order");
        PASS(root->children[0]->nchildren == 4 && strcmp(At(root, 0, 3)->title, "D") == 0,
             "a row after a submenu goes back into the menu above it");
        PASS(strcmp(At(root, 0, 0)->key, "n") == 0 && At(root, 0, 0)->mods == (1UL << 20), "Cmd+N");
        PASS(At(root, 0, 1)->separator, "a separator");
        PASS(At(root, 0, 2)->has_submenu && At(root, 0, 2)->enabled
             && !At(root, 0, 2)->children[0]->enabled, "a submenu with a disabled item");
        PASS(At(root, 1, 0)->state == 1 && At(root, 1, 1)->state == -1 && At(root, 0, 0)->state == 0,
             "checked, mixed and neither");
        PASS_EQUAL([GadEguiRowForWidget(At(root, 1, 0)->widget) objectForKey:@"id"], @"b",
                   "an item knows its row");
        gad_node_free(root);
      END_SET("menus with ids")

      START_SET("bad answers")
        PASS(GadEguiTreeForRows((NSArray *)@"text") == NULL && GadEguiTreeForRows(nil) == NULL
             && GadEguiTreeForRows(@[]) == NULL && GadEguiTreeForRows(@[ @1, @{} ]) == NULL,
             "no menu from no rows");
      END_SET("bad answers")

      START_SET("shortcuts")
        PASS(GadEguiShortcut(Shortcut(@"Cmd+Alt+Shift+O"), &key, &mods) && key == 'O'
             && mods == (GAD_GDK_CONTROL_MASK | GAD_GDK_MOD1_MASK | GAD_GDK_SHIFT_MASK),
             "Cmd is the primary modifier");
        PASS(GadEguiShortcut(Shortcut(@"Mod+P / Mod+F2"), &key, &mods) && key == 'P'
             && mods == GAD_GDK_CONTROL_MASK, "the first of several");
        PASS(GadEguiShortcut(Shortcut(@"F12 / Alt+F2"), &key, &mods) && key == 0xffc9 && mods == 0,
             "F12 is not taken for F2");
        PASS(GadEguiShortcut(Shortcut(@"Shift+F1"), &key, &mods) && key == 0xffbe
             && mods == GAD_GDK_SHIFT_MASK, "a function key with a modifier");
        PASS(!GadEguiShortcut(Shortcut(@""), &key, &mods) && !GadEguiShortcut(@{}, &key, &mods)
             && !GadEguiShortcut(@{ @"shortcut" : [NSNull null] }, &key, &mods), "none");
      END_SET("shortcuts")

      START_SET("how an item is chosen")
        NSDictionary *open = @{ @"id" : @"file.open", @"shortcut" : @"Cmd+O" };
        NSDictionary *place = @{ @"id" : @"file.placeEmbedded", @"shortcut" : [NSNull null] };
        NSDictionary *rulers = @{ @"id" : @"view.rulers", @"shortcut" : @"Cmd+R" };
        NSDictionary *vector = @{ @"command" : @"file.open", @"params" : @{ @"a" : @1 }, @"shortcut" : @"Cmd+O" };
        PASS(GadEguiRouteForRow(open) == GadEguiPressKeys, "opening a file is input to the window");
        PASS(GadEguiRouteForRow(place) == GadEguiOpenMenu, "without a shortcut the user picks it in the window");
        PASS(GadEguiRouteForRow(rulers) == GadEguiRunCommand, "anything else is a command");
        PASS(GadEguiRouteForRow(vector) == GadEguiRunCommand, "a program that takes file commands gets them");
        PASS_EQUAL([GadEguiInvokeParams(vector) objectForKey:@"params"], @{ @"a" : @1 },
                   "the row's own parameters go along");
      END_SET("how an item is chosen")

      START_SET("ribbon")
        GadNode *root = GadEguiTreeForRows(Rows(@"["
          "{\"id\":\"caret.left\",\"label\":\"Left\",\"location\":\"Navigation\",\"shortcut\":\"Left\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"v\",\"label\":\"V\",\"location\":\"View \u203a Show\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"b\",\"label\":\"Bold\",\"location\":\"Home \u203a Font\",\"shortcut\":\"Mod+B\",\"params\":\"{\\\"value\\\"?: bool}\",\"enabled\":true},"
          "{\"id\":\"p\",\"label\":\"P\",\"location\":\"Home \u203a Paragraph\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"s\",\"label\":\"Size\",\"location\":\"Home \u203a Font\",\"shortcut\":\"\",\"params\":\"{\\\"size\\\": number}\",\"enabled\":true},"
          "{\"id\":\"r\",\"label\":\"Reset\",\"location\":\"File\",\"shortcut\":\"\",\"params\":\"{} - deletes the template\",\"enabled\":true},"
          "{\"id\":\"c\",\"label\":\"Caps\",\"location\":\"Home \u203a Font \u203a Effects\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"edit.undo\",\"label\":\"Undo\",\"location\":\"Quick Access Toolbar\",\"shortcut\":\"Mod+Z\",\"params\":\"{}\",\"enabled\":true}]"));
        PASS(root && root->nchildren == 3 && strcmp(root->children[0]->title, "Edit") == 0
             && strcmp(root->children[1]->title, "Home") == 0 && strcmp(root->children[2]->title, "View") == 0,
             "the ribbon's tabs in the ribbon's order");
        PASS(root->children[1]->nchildren == 4 && strcmp(At(root, 1, 0)->title, "Bold") == 0
             && At(root, 1, 1)->has_submenu && At(root, 1, 2)->separator
             && strcmp(At(root, 1, 3)->title, "P") == 0,
             "groups stay together, a line between them, what needs a value is left out");
        PASS(GadEguiRouteForRow(GadEguiRowForWidget(At(root, 1, 0)->widget)) == GadEguiPressKeys
             && GadEguiRouteForRow(GadEguiRowForWidget(At(root, 1, 3)->widget)) == GadEguiRunCommand,
             "by shortcut when there is one");
        PASS_EQUAL(GadEguiInvokeParams(GadEguiRowForWidget(At(root, 1, 3)->widget)), @{ @"command" : @"p" },
                   "the command's name otherwise");
        gad_node_free(root);
      END_SET("ribbon")
    }
  return 0;
}
