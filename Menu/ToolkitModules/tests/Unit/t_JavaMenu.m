/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the values of Swing become in the menu tree: texts, keys and who acts
   on a key.  No Java needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../java/menu.h"

static NSString *Title(NSString *text)
{
  uint16_t units[64];
  char *title;
  NSString *result;
  [text getCharacters: units range: NSMakeRange(0, [text length])];
  title = gad_java_title(units, [text length]);
  result = [NSString stringWithUTF8String: title];
  free(title);
  return result;
}

/* "key mods own" of an item with that KeyStroke, "none" without a key */
static NSString *Key(int code, int character, int modifiers)
{
  GadNode *node = gad_node_new();
  NSString *result = @"none";
  unsigned keyval, mods;
  if (gad_java_accel(code, character, modifiers, &keyval, &mods))
    {
      gad_java_set_accel(node, keyval, mods);
      result = [NSString stringWithFormat: @"%s %lu %d", node->key, node->mods >> 17, node->key_is_own];
    }
  gad_node_free(node);
  return result;
}

static NSString *TextKey(const char *text)
{
  GadNode *node = gad_node_new();
  NSString *result = @"none";
  unsigned keyval, mods;
  if (gad_java_accel_text(text, &keyval, &mods))
    {
      gad_java_set_accel(node, keyval, mods);
      result = [NSString stringWithFormat: @"%s %lu %d", node->key, node->mods >> 17, node->key_is_own];
    }
  gad_node_free(node);
  return result;
}

static GadNode *Item(GadNode *menu, unsigned keyval, unsigned mods)
{
  GadNode *node = gad_node_new();
  gad_java_set_accel(node, keyval, mods);
  gad_node_add_child(menu, node);
  return node;
}

/* Shift, Control, Option and Command, shifted down to small numbers */
enum { SHIFT = 1, CONTROL = 2, OPTION = 4, COMMAND = 8 };
#define KEY(name, mods, own) [NSString stringWithFormat: @"%s %d %d", name, mods, own]

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("titles")
    unichar emoji[] = { 0xd83d, 0xde00, 0xd83d };
    PASS_EQUAL(Title(@"Open\u2026"), @"Open\u2026", "text stays as it is");
    PASS_EQUAL(Title([NSString stringWithCharacters: emoji length: 2]),
               [NSString stringWithCharacters: emoji length: 2], "a character of two units");
    uint16_t half = 0xd83d;
    char *title = gad_java_title(&half, 1);
    PASS_EQUAL([NSString stringWithUTF8String: title], @"\ufffd", "half a character is replaced");
    free(title);
    PASS_EQUAL(Title(@"<html><b>Bold</b> &amp; plain"), @"Bold & plain", "formatted text loses its tags");
    PASS_EQUAL(Title(@"a < b &amp; c"), @"a < b &amp; c", "other text keeps them");
    PASS_EQUAL(Title(@"<HTML>1 &lt; 2 <b"), @"1 < 2 <b", "an open tag at the end is no tag");
    PASS_EQUAL(Title(@"two\nlines"), @"two lines", "a title is one line");
  END_SET("titles")

  START_SET("keys")
    PASS_EQUAL(Key('S', 0, 2 | 128), KEY("s", COMMAND, 0), "Control becomes Command, which Menu adds");
    PASS_EQUAL(Key('S', 0, 2 | 128 | 1 | 64), KEY("s", COMMAND | SHIFT, 0), "with Shift");
    PASS_EQUAL(Key('O', 0, 8 | 512), KEY("o", OPTION, 1), "Alt is the program's own");
    PASS_EQUAL(Key(0x74, 0, 0), KEY("F5", 0, 1), "a function key too, or it ran twice");
    PASS_EQUAL(Key(0xf000, 0, 0), KEY("F13", 0, 1), "F13 has its code elsewhere");
    PASS_EQUAL(Key(0x25, 0, 2), KEY("Left", COMMAND, 0), "an arrow");
    PASS_EQUAL(Key(0x7f, 0, 0), KEY("Delete", 0, 1), "Delete");
    PASS_EQUAL(Key(0, 'x', 0), KEY("x", 0, 1), "a KeyStroke of a character");
    PASS_EQUAL(Key(0xffff, 0, 2), @"none", "a key Menu cannot show");
    PASS_EQUAL(Key(0, 0xffff, 0), @"none", "no key at all");
  END_SET("keys")

  START_SET("keys that are only text")
    PASS_EQUAL(TextKey("Ctrl+O"), KEY("o", COMMAND, 0), "as GTK writes them");
    PASS_EQUAL(TextKey("C+o"), KEY("o", COMMAND, 0), "as jEdit writes them");
    PASS_EQUAL(TextKey("CS+PAGE_UP"), KEY("Page_Up", COMMAND | SHIFT, 0), "with a key by its Java name");
    PASS_EQUAL(TextKey("F5"), KEY("F5", 0, 1), "a function key");
    PASS_EQUAL(TextKey("C+e C+w"), @"none", "a sequence of keys is left out");
    PASS_EQUAL(TextKey("XY+o"), @"none", "unknown letters are no modifiers");
  END_SET("keys that are only text")

  START_SET("the Alt key of another item")
    GadNode *root = gad_node_new();
    GadNode *open = Item(root, 'o', GAD_GDK_CONTROL_MASK);
    GadNode *save = Item(root, 's', GAD_GDK_CONTROL_MASK);
    GadNode *submenu = Item(root, 0, 0);
    Item(submenu, 'o', GAD_GDK_MOD1_MASK);
    gad_java_keep_alt_keys(root);
    PASS(open->key_is_own, "Menu must not take Alt+O from the item that has it");
    PASS(open->mods == 1UL << 18, "and shows it with Control, which works");
    PASS(!save->key_is_own, "and still takes Alt+S for Control+S");
    gad_node_free(root);
  END_SET("the Alt key of another item")

  [pool release];
  return 0;
}
