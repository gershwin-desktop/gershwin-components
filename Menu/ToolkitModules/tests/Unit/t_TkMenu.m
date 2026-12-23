/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <string.h>
#include "../../core/node.c"
#include "../../tk/menu.c"

#define F "\x1f"
#define R "\x1e"
#define CTRL GAD_GDK_CONTROL_MASK
#define SHIFT GAD_GDK_SHIFT_MASK
#define ALT GAD_GDK_MOD1_MASK

static int Reads(const char *text, unsigned key, unsigned mods)
{
  unsigned gotKey = 0, gotMods = 0;
  return gad_tk_accel(text, &gotKey, &gotMods) && gotKey == key && gotMods == mods;
}

static int Refuses(const char *text)
{
  unsigned key, mods;
  return !gad_tk_accel(text, &key, &mods);
}

static GadNode *At(GadNode *root, int menu, int item)
{
  int path[2] = { menu, item };
  return gad_node_at_path(root, path, 2);
}

/* Shown with Control, not taken by Menu.app. */
static int Kept(const GadNode *node, char key)
{
  return node->key[0] == key && node->key_is_own && node->mods == (1UL << 18);
}

int main(void)
{
  @autoreleasepool
    {
      START_SET("accelerator texts")
        PASS(Reads("Ctrl+O", 'O', CTRL) && Reads("Ctrl-O", 'O', CTRL) && Reads("Control-o", 'o', CTRL)
             && Reads("CTRL + O", 'O', CTRL) && Reads("Ctrl O", 'O', CTRL) && Reads("^O", 'O', CTRL)
             && Reads("C-o", 'o', CTRL), "the ways to write Control and a letter");
        PASS(Reads("Ctrl+Shift+S", 'S', CTRL | SHIFT) && Reads("Shift-Ctrl-S", 'S', CTRL | SHIFT)
             && Reads("<Control-Shift-Key-S>", 'S', CTRL | SHIFT), "several modifiers");
        PASS(Reads("Ctrl--", '-', CTRL) && Reads("Ctrl++", '+', CTRL) && Reads("Ctrl-+", '+', CTRL)
             && Reads("Ctrl+-", '-', CTRL) && Reads("Ctrl-=", '=', CTRL) && Reads("Ctrl+plus", '+', CTRL)
             && Reads("^^", '^', CTRL), "the separators as keys");
        PASS(Reads("F5", 0xffc2, 0) && Reads("Shift-F5", 0xffc2, SHIFT) && Reads("Alt+F4", 0xffc1, ALT)
             && Reads("Ctrl-Return", 0xff0d, CTRL) && Reads("Del", 0xffff, 0)
             && Reads("Ctrl+Page Up", 0xff55, CTRL), "named keys");
        PASS(Reads("q", 'q', 0) && Reads("Meta+Q", 'Q', ALT) && Reads("Cmd-Q", 'Q', GAD_GDK_SUPER_MASK)
             && Reads("-", '-', 0) && Reads("^", '^', 0), "a bare key, Meta and Command");
        PASS(Refuses("Double-Click") && Refuses("C-x C-s") && Refuses("") && Refuses(" ")
             && Refuses("Button-1") && Refuses("Ctrl+") && Refuses("F99") && Refuses("Ctrl+Foo"),
             "what is no single key is refused");
      END_SET("accelerator texts")

      START_SET("bindings")
        PASS(gad_tk_binding_takes("<Alt-Key-c>", 'c', 0) && gad_tk_binding_takes("<Meta-Key-c>", 'c', 0)
             && gad_tk_binding_takes("<Alt-c>", 'c', 0) && gad_tk_binding_takes("<Alt-Key-F3>", 0xffc0, 0)
             && gad_tk_binding_takes("<Meta-Key->>", '>', 0) && gad_tk_binding_takes("<Alt-Key-x><Key-y>", 'x', 0),
             "Alt with the key");
        PASS(gad_tk_binding_takes("<Alt-Key-C>", 'c', 1) && gad_tk_binding_takes("<Alt-Shift-Key-s>", 's', 1)
             && !gad_tk_binding_takes("<Alt-Key-C>", 'c', 0) && !gad_tk_binding_takes("<Alt-Key-c>", 'c', 1),
             "Shift makes a letter another keysym");
        PASS(!gad_tk_binding_takes("<Alt-Key>", 'c', 0) && !gad_tk_binding_takes("<Control-Alt-Key-c>", 'c', 0)
             && !gad_tk_binding_takes("<Control-Key-c>", 'c', 0) && !gad_tk_binding_takes("<Key-c>", 'c', 0)
             && !gad_tk_binding_takes("<Alt-Button-1>", '1', 0) && !gad_tk_binding_takes("", 'c', 0),
             "other events and any key are not meant");
      END_SET("bindings")

      START_SET("tree")
        int dynamic, interp;
        GadNode *root = gad_tk_tree("M" F ".m.file" F "0" F "File" F "1" R
                                    "I" F ".m.file" F "1" F "Open..." F "Ctrl+O" F "1" F "0" R "S" R
                                    "D" R "M" F ".m.file" F "3" F "Recent" F "0" R
                                    "I" F ".m.file.r" F "0" F "a+b.txt" F "" F "1" F "0" R "E" R
                                    "I" F ".m.file" F "4" F "Wrap" F "" F "0" F "1" R "E" R
                                    "I" F ".m" F "1" F "About This Program" F "" F "1" F "0" R, &interp, &dynamic);
        GadTkTarget *target;
        PASS(root->nchildren == 2 && root->children[0]->nchildren == 4 && dynamic == 1
             && !root->children[1]->has_submenu
             && [[NSString stringWithUTF8String:root->children[1]->title] isEqualToString:@"About This Program"],
             "structure, also with an item in the bar itself");
        PASS(At(root, 0, 0)->key[0] == 'o' && At(root, 0, 0)->mods == (1UL << 20), "key equivalent");
        PASS(At(root, 0, 1)->separator && At(root, 0, 2)->has_submenu && !At(root, 0, 2)->enabled
             && !At(root, 0, 3)->enabled && At(root, 0, 3)->state == 1, "separator and states");
        target = At(root, 0, 2)->children[0]->widget;
        PASS(target->interp == &interp && target->index == 0 && strcmp(target->menu, ".m.file.r") == 0,
             "an item knows its menu and its index there");
        gad_node_free(root);
        root = gad_tk_tree("M" F ".m" F "0" F "\xed\xa0\xbd\xed\xb8\x80 \xc3\xa9" F "1" R, NULL, &dynamic);
        PASS(strcmp(root->children[0]->title, "\xf0\x9f\x98\x80 \xc3\xa9") == 0,
             "surrogates of Tcl 8.6 become UTF-8");
        gad_node_free(root);
        root = gad_tk_tree("", NULL, &dynamic);
        PASS(root->nchildren == 0, "no menus");
        gad_node_free(root);
        root = gad_tk_tree("E" R "I" F "x" R "M" R "K" R "?" R R "S", NULL, &dynamic);
        PASS(root->nchildren == 1, "damaged records are left out");
        gad_node_free(root);
      END_SET("tree")

      START_SET("keys that stay with the program")
        int dynamic;
#define ITEM(title, accel) "I" F ".m" F "0" F title F accel F "1" F "0" R
        /* The bindings of IDLE's Python Shell. */
        GadNode *root = gad_tk_tree("M" F ".b" F "0" F "All" F "1" R ITEM("New File", "Ctrl+N")
          ITEM("Print Window", "Ctrl+P") ITEM("Cut", "Ctrl+X") ITEM("Copy", "Ctrl+C") ITEM("Paste", "Ctrl+V")
          ITEM("Module Browser", "Alt+C") ITEM("Save", "Ctrl+S") ITEM("Save As...", "Ctrl+Shift+S") "E" R
          "K" F "<Alt-Key-n>" R "K" F "<Alt-Key-p>" R "K" F "<Alt-Key-x>" R "K" F "<Alt-Key-c>" R
          "K" F "<Meta-Key-N>" R "K" F "<Alt-Shift-Key-S>" R "K" F "<Alt-Key>" R, NULL, &dynamic);
        PASS(Kept(At(root, 0, 0), 'n') && Kept(At(root, 0, 1), 'p') && Kept(At(root, 0, 2), 'x')
             && Kept(At(root, 0, 3), 'c'), "IDLE: Alt+N, Alt+P, Alt+X and Alt+C stay IDLE's");
        PASS(At(root, 0, 4)->key[0] == 'v' && !At(root, 0, 4)->key_is_own
             && At(root, 0, 6)->key[0] == 's' && !At(root, 0, 6)->key_is_own, "the others go to Menu.app");
        PASS(At(root, 0, 5)->key_is_own && At(root, 0, 5)->mods == (1UL << 19),
             "an accelerator with Alt reaches the program itself");
        PASS(At(root, 0, 7)->key_is_own, "with Shift too");
        gad_node_free(root);
        /* git-gui: Ctrl-A depends on where the user types. */
        root = gad_tk_tree("M" F ".b" F "0" F "All" F "1" R ITEM("Select All", "Ctrl-A") ITEM("Add...", "Ctrl-a")
          ITEM("Next", "n") ITEM("First", "Shift-N") "E" R, NULL, &dynamic);
        PASS(At(root, 0, 0)->key_is_own && At(root, 0, 1)->key_is_own, "a key two items claim");
        PASS(At(root, 0, 2)->key[0] == 'n' && At(root, 0, 2)->mods == 0,
             "a bare key is shown, Menu.app takes none of those");
        PASS(At(root, 0, 3)->key_is_own, "Shift with a letter types a capital");
        gad_node_free(root);
      END_SET("keys that stay with the program")
    }
  return 0;
}
