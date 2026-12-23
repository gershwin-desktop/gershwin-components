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

static GadNode *Tree(const char *program, NSArray *rows, NSArray *states)
{
  return GadEguiTreeForRows(GadEguiProgramNamed(program), rows, states);
}

static GadNode *Named(GadNode *node, const char *title)
{
  for (int i = 0; node != NULL && i < node->nchildren; i++)
    {
      if (!node->children[i]->separator && strcmp(node->children[i]->title, title) == 0)
        {
          return node->children[i];
        }
    }
  return NULL;
}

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
        GadNode *root = Tree("photocraft", Rows(@"["
          "{\"id\":\"file.new\",\"label\":\"New\",\"path\":[\"File\"],\"shortcut\":\"Cmd+N\",\"enabled\":true,\"checked\":null},"
          "{\"id\":\"\",\"label\":\"---\",\"path\":[\"File\"]},"
          "{\"id\":\"a\",\"label\":\"A\",\"path\":[\"File\",\"Export\"],\"shortcut\":null,\"enabled\":false,\"checked\":null},"
          "{\"id\":\"b\",\"label\":\"B\",\"path\":[\"View\"],\"enabled\":true,\"checked\":true},"
          "{\"id\":\"c\",\"label\":\"C\",\"path\":[\"View\"],\"enabled\":true,\"checked\":false,\"mixed\":true},"
          "{\"id\":\"d\",\"label\":\"D\",\"path\":[\"File\"],\"enabled\":true},"
          "{\"id\":\"p\",\"label\":\"Palette only\",\"path\":[],\"enabled\":true}]"), nil);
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
        PASS(Tree("photocraft", (NSArray *)@"text", nil) == NULL && Tree("wordcraft", nil, nil) == NULL
             && Tree("wordcraft", @[], nil) == NULL && Tree("photocraft", @[ @1, @{} ], nil) == NULL,
             "no menu from no rows");
        PASS(Tree("vectorcraft", @[ @1 ], (@[ @"text", @[] ])) == NULL
             && Tree("gridcraft", @[ @1 ], @[ [NSNull null] ]) == NULL, "states of the wrong kind");
        PASS(GadEguiProgramNamed("othercraft") == NULL, "another program");
      END_SET("bad answers")

      START_SET("the row the title bar makes redundant")
        const GadEguiProgram *photo = GadEguiProgramNamed("photocraft");
        PASS_EQUAL([GadEguiScaleRequest(photo) objectForKey:@"method"], @"ui.inspect", "the scale is asked for");
        PASS(GadEguiRedundantTop(photo, @{ @"window" : @{ @"pixelsPerPoint" : @1 } }) == 32
             && GadEguiRedundantTop(photo, @{ @"window" : @{ @"pixelsPerPoint" : @1.3 } }) == 41,
             "and counts, without a cut line of the content");
        PASS(GadEguiRedundantTop(photo, @[]) == 0 && GadEguiRedundantTop(photo, nil) == 0
             && GadEguiRedundantTop(photo, @{ @"window" : @{ @"pixelsPerPoint" : @"2" } }) == 0
             && GadEguiRedundantTop(photo, @{ @"window" : @{ @"pixelsPerPoint" : @-1 } }) == 0
             && GadEguiRedundantTop(photo, @{ @"window" : @{ @"pixelsPerPoint" : @1e9 } }) == 0,
             "nothing is hidden without a sound answer");
        PASS(GadEguiScaleRequest(GadEguiProgramNamed("wordcraft")) == nil
             && GadEguiRedundantTop(GadEguiProgramNamed("wordcraft"), @{ @"window" : @{ @"pixelsPerPoint" : @1 } }) == 0,
             "a row that holds more stays");
      END_SET("the row the title bar makes redundant")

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
        PASS_EQUAL(GadEguiRunRequest(GadEguiProgramNamed("vectorcraft"), vector),
                   (@{ @"method" : @"ui.menu.invoke",
                       @"params" : @{ @"command" : @"file.open", @"params" : @{ @"a" : @1 } } }),
                   "the row's own parameters go along");
      END_SET("how an item is chosen")

      START_SET("ribbon")
        GadNode *root = Tree("wordcraft", Rows(@"["
          "{\"id\":\"caret.left\",\"label\":\"Left\",\"location\":\"Navigation\",\"shortcut\":\"Left\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"v\",\"label\":\"V\",\"location\":\"View \u203a Show\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"b\",\"label\":\"Bold\",\"location\":\"Home \u203a Font\",\"shortcut\":\"Mod+B\",\"params\":\"{\\\"value\\\"?: bool}\",\"enabled\":true},"
          "{\"id\":\"p\",\"label\":\"P\",\"location\":\"Home \u203a Paragraph\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"s\",\"label\":\"Size\",\"location\":\"Home \u203a Font\",\"shortcut\":\"\",\"params\":\"{\\\"size\\\": number}\",\"enabled\":true},"
          "{\"id\":\"r\",\"label\":\"Reset\",\"location\":\"File\",\"shortcut\":\"\",\"params\":\"{} - deletes the template\",\"enabled\":true},"
          "{\"id\":\"c\",\"label\":\"Caps\",\"location\":\"Home \u203a Font \u203a Effects\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"edit.undo\",\"label\":\"Undo\",\"location\":\"Quick Access Toolbar\",\"shortcut\":\"Mod+Z\",\"params\":\"{}\",\"enabled\":true}]"), nil);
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
        PASS_EQUAL(GadEguiRunRequest(GadEguiProgramNamed("wordcraft"), GadEguiRowForWidget(At(root, 1, 3)->widget)),
                   (@{ @"method" : @"engine.execute", @"params" : @{ @"command" : @"p" } }),
                   "the command's name otherwise");
        gad_node_free(root);
      END_SET("ribbon")

      /* Rows and states as the released programs answer them, shortened. */
      START_SET("marks of WordCraft")
        NSArray *rows = Rows(@"["
          "{\"id\":\"format.bold\",\"label\":\"Bold\",\"location\":\"Home \u203a Font\",\"shortcut\":\"Mod+B\",\"params\":\"{\\\"value\\\"?: bool}\",\"enabled\":true},"
          "{\"id\":\"format.italic\",\"label\":\"Italic\",\"location\":\"Home \u203a Font\",\"shortcut\":\"Mod+I\",\"params\":\"{\\\"value\\\"?: bool}\",\"enabled\":true},"
          "{\"id\":\"format.state\",\"label\":\"Formatting at Selection\",\"location\":\"Home \u203a Font\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"view.printLayout\",\"label\":\"Print Layout\",\"location\":\"View \u203a Views\",\"shortcut\":\"Mod+Alt+P\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"view.draft\",\"label\":\"Draft\",\"location\":\"View \u203a Views\",\"shortcut\":\"Mod+Alt+N\",\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"view.ruler\",\"label\":\"Ruler\",\"location\":\"View \u203a Show\",\"shortcut\":\"\",\"params\":\"{}\",\"enabled\":true}]");
        NSArray *states = @[ @{ @"bold" : @YES, @"italic" : @NO }, @{ @"mode" : @"print", @"ruler" : @YES } ];
        GadNode *root = Tree("wordcraft", rows, states);
        GadNode *plain = Tree("wordcraft", rows, (@[ [NSNull null], [NSNull null] ]));
        PASS_EQUAL([GadEguiStateRequests(GadEguiProgramNamed("wordcraft")) firstObject],
                   (@{ @"method" : @"engine.execute", @"params" : @{ @"command" : @"format.state", @"params" : @{} } }),
                   "the state is asked for with a command that only answers");
        PASS(At(root, 0, 0)->state == 1 && At(root, 0, 1)->state == 0, "bold is on, italic is not");
        PASS(root->children[0]->nchildren == 2, "a command that only answers is no item");
        PASS(Named(root->children[1], "Print Layout")->state == 1 && Named(root->children[1], "Draft")->state == 0
             && Named(root->children[1], "Ruler")->state == 1, "one of several, and a switch");
        PASS(At(plain, 0, 0)->state == 0 && Named(plain->children[1], "Ruler")->state == 0,
             "no mark without a state");
        gad_node_free(root);
        gad_node_free(plain);
      END_SET("marks of WordCraft")

      START_SET("marks of VectorCraft")
        NSArray *rows = Rows(@"["
          "{\"command\":\"view.smartGuides\",\"params\":null,\"label\":\"Smart Guides\",\"path\":[\"View\"],\"shortcut\":\"Cmd+U\",\"enabled\":true},"
          "{\"command\":\"view.snapToGrid\",\"params\":null,\"label\":\"Snap to Grid\",\"path\":[\"View\"],\"shortcut\":null,\"enabled\":true},"
          "{\"command\":\"window.panel\",\"params\":{\"panel\":\"properties\",\"toggle\":true},\"label\":\"Properties\",\"path\":[\"Window\"],\"enabled\":true},"
          "{\"command\":\"window.panel\",\"params\":{\"panel\":\"layers\",\"toggle\":true},\"label\":\"Layers\",\"path\":[\"Window\"],\"enabled\":true},"
          "{\"command\":\"window.panel\",\"params\":{\"panel\":\"color\",\"toggle\":true},\"label\":\"Color\",\"path\":[\"Window\"],\"enabled\":true},"
          "{\"command\":\"window.panel\",\"params\":{\"panel\":\"stroke\",\"toggle\":true},\"label\":\"Stroke\",\"path\":[\"Window\"],\"enabled\":true},"
          "{\"command\":\"window.toolbar\",\"params\":null,\"label\":\"Tools\",\"path\":[\"Window\"],\"enabled\":true}]");
        NSDictionary *inspect = @{ @"ui" : @{ @"view" : @{ @"smart_guides" : @YES, @"snap_to_grid" : @NO } } };
        NSMutableDictionary *docking = [[(id)Rows(@"{\"flyout\":\"stroke\",\"panelsShown\":true,\"layout\":{\"floating\":[],"
          "\"root\":{\"Split\":{\"axis\":\"X\",\"first\":{\"Tabs\":{\"active\":0,\"panels\":[\"canvas\"]}},"
          "\"second\":{\"Dock\":{\"side\":\"End\",\"columns\":["
          "{\"iconic\":false,\"groups\":[{\"active\":0,\"minimized\":false,\"panels\":[\"tools\"]}]},"
          "{\"iconic\":false,\"groups\":[{\"active\":0,\"minimized\":false,\"panels\":[\"properties\",\"layers\"]}]},"
          "{\"iconic\":true,\"groups\":[{\"active\":0,\"minimized\":false,\"panels\":[\"color\"]},"
          "{\"active\":0,\"minimized\":false,\"panels\":[\"stroke\"]}]}]}}}}}}") mutableCopy] autorelease];
        GadNode *root = Tree("vectorcraft", rows, (@[ inspect, docking ]));
        PASS(root && At(root, 0, 0)->state == 1 && At(root, 0, 1)->state == 0, "switches of the view");
        PASS(At(root, 1, 0)->state == 1 && At(root, 1, 1)->state == 0, "the panel in front of its group");
        PASS(At(root, 1, 2)->state == 0 && At(root, 1, 3)->state == 1, "of a column of icons the open one");
        PASS(At(root, 1, 4)->state == 1, "the docked tools");
        gad_node_free(root);
        [docking setObject:@NO forKey:@"panelsShown"];
        root = Tree("vectorcraft", rows, (@[ inspect, docking ]));
        PASS(At(root, 1, 0)->state == 0 && At(root, 0, 0)->state == 1, "all panels hidden");
        gad_node_free(root);
      END_SET("marks of VectorCraft")

      START_SET("GridCraft")
        const GadEguiProgram *grid = GadEguiProgramNamed("gridcraft");
        GadNode *root = Tree("gridcraft", Rows(@"["
          "{\"id\":\"view.gridlines\",\"label\":\"Gridlines\",\"menu\":[\"View\",\"Show\"],\"shortcut\":null,\"params\":\"{on?}\",\"enabled\":true},"
          "{\"id\":\"view.zoom\",\"label\":\"Zoom\",\"menu\":[\"View\",\"Zoom\"],\"shortcut\":null,\"params\":\"{percent: 10..400}\",\"enabled\":true},"
          "{\"id\":\"edit.pasteSpecial\",\"label\":\"Paste Special\u2026\",\"menu\":[\"Home\",\"Clipboard\"],\"shortcut\":\"Ctrl+Alt+V\",\"params\":\"{what: all|formulas}\",\"enabled\":false},"
          "{\"id\":\"home.underline\",\"label\":\"Underline\",\"menu\":[\"Home\",\"Font\"],\"shortcut\":\"Cmd+U\",\"params\":\"{range?, on?, style?: single|double}\",\"enabled\":true},"
          "{\"id\":\"home.doubleUnderline\",\"label\":\"Double Underline\",\"menu\":[\"Home\",\"Font\"],\"shortcut\":null,\"params\":\"{range?}\",\"enabled\":true},"
          "{\"id\":\"home.fontColor\",\"label\":\"Font Color\",\"menu\":[\"Home\",\"Font\"],\"shortcut\":null,\"params\":\"{range?, color: \\\"#C00000\\\" | {theme: 4, tint: -0.25}}\",\"enabled\":true},"
          "{\"id\":\"home.hideRows\",\"label\":\"Hide Rows\",\"menu\":[\"Home\",\"Cells\",\"Format\",\"Hide & Unhide\"],\"shortcut\":\"Cmd+9\",\"params\":\"{sheet?, rows?}\",\"enabled\":true},"
          "{\"id\":\"home.insertColumns\",\"label\":\"Insert Sheet Columns\",\"menu\":[\"Home\",\"Cells\",\"Insert\"],\"shortcut\":null,\"params\":\"{cols?: \\\"B:C, D\\\"}\",\"enabled\":true},"
          "{\"id\":\"formulas.text\",\"label\":\"Text\",\"menu\":[\"Formulas\",\"Function Library\"],\"shortcut\":null,\"params\":\"{}\",\"enabled\":true},"
          "{\"id\":\"insert.chart\",\"label\":\"Insert Chart\",\"menu\":[\"Insert\",\"Charts\"],\"shortcut\":null,\"params\":\"{range?, type?: column|bar}\",\"enabled\":true},"
          "{\"id\":\"chart.delete\",\"label\":\"Delete Chart\",\"menu\":[\"Chart Design\",\"Data\"],\"shortcut\":null,\"params\":\"{chart?}\",\"enabled\":true},"
          "{\"id\":\"ui.dialog\",\"label\":\"Open Dialog\",\"params\":\"\",\"enabled\":true,\"ui\":true}]"),
          @[ @{ @"style" : @{ @"font" : @{ @"underline" : @"Double" } } } ]);
        GadNode *home = root->children[0], *view = root->children[1];
        PASS(root->nchildren == 2 && strcmp(home->title, "Home") == 0 && strcmp(view->title, "View") == 0,
             "no menu for answers, choices and the tabs of a selection");
        PASS(home->nchildren == 7 && home->children[1]->separator && home->children[4]->separator
             && !home->children[0]->enabled && Named(home, "Font Color") == NULL, "groups with lines between them");
        PASS(Named(Named(home, "Format"), "Hide & Unhide") != NULL && Named(home, "Insert") != NULL,
             "menus in menus");
        PASS(Named(home, "Underline")->state == 0 && Named(home, "Double Underline")->state == 1, "double underline is on");
        PASS_EQUAL(GadEguiRunRequest(grid, GadEguiRowForWidget(Named(view, "Zoom")->widget)),
                   (@{ @"method" : @"ui.dialog", @"params" : @{ @"name" : @"zoom" } }), "a command that asks opens its dialog");
        PASS_EQUAL(GadEguiRunRequest(grid, GadEguiRowForWidget(Named(view, "Gridlines")->widget)),
                   (@{ @"method" : @"engine.execute", @"params" : @{ @"command" : @"view.gridlines" } }), "a switch runs by name");
        PASS(GadEguiRouteForRow(GadEguiRowForWidget(Named(view, "Zoom")->widget)) == GadEguiRunCommand
             && GadEguiRouteForRow(GadEguiRowForWidget(Named(home, "Underline")->widget)) == GadEguiPressKeys,
             "a shortcut is pressed");
        gad_node_free(root);
      END_SET("GridCraft")
    }
  return 0;
}
