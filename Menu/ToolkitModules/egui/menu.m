/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the control server says about the menus, without any connection to it.
 *
 * ui.menu.list returns a flat list in menu order, each row with the titles of
 * the menus above it ("path").  Two shapes are in use:
 *   photocraft   id, label, path, shortcut, enabled, checked, mixed;
 *                separators have the label "---" and no id
 *   vectorcraft  command, params, label, path, shortcut, enabled
 *
 * A program with a ribbon has no menus.  engine.commands lists what its ribbon
 * can do, so the tabs become menus and their groups are set apart by lines:
 *   wordcraft    id, label, location ("Home \u203a Font"), shortcut, enabled,
 *                params (a description for people: {"value"?: bool}) */

#import "menu.h"
#include <string.h>

static id Value(NSDictionary *row, NSString *key, Class kind)
{
  id value = [row objectForKey:key];
  return [value isKindOfClass:kind] ? value : nil;
}

static BOOL Flag(NSDictionary *row, NSString *key)
{
  return [Value(row, key, [NSNumber class]) boolValue];
}

static void ReleaseRow(void *widget)
{
  (void)(__bridge_transfer NSDictionary *)widget;
}

NSDictionary *GadEguiRowForWidget(void *widget)
{
  return (__bridge NSDictionary *)widget;
}

int GadEguiShortcut(NSDictionary *row, unsigned *keyval, unsigned *mods)
{
  static const struct { const char *name; unsigned keysym; } named[] = {
    { "F1", 0xffbe }, { "F2", 0xffbf }, { "F3", 0xffc0 }, { "F4", 0xffc1 },
    { "F5", 0xffc2 }, { "F6", 0xffc3 }, { "F7", 0xffc4 }, { "F8", 0xffc5 },
    { "F9", 0xffc6 }, { "F10", 0xffc7 }, { "F11", 0xffc8 }, { "F12", 0xffc9 },
    { "Enter", 0xff0d }, { "Delete", 0xffff }, { "Space", ' ' },
  };
  /* Several shortcuts for one command are separated by " / ". */
  NSString *shortcut = [[Value(row, @"shortcut", [NSString class])
      componentsSeparatedByString:@" / "] firstObject];
  /* The programs write Cmd or Mod for the primary modifier. */
  for (NSString *primary in @[ @"Cmd+", @"Mod+" ])
    {
      shortcut = [shortcut stringByReplacingOccurrencesOfString:primary withString:@"Ctrl+"];
    }
  for (size_t i = 0; i < sizeof named / sizeof named[0]; i++)
    {
      NSString *key = [NSString stringWithUTF8String:named[i].name];
      if ([shortcut isEqualToString:key]
          || [shortcut hasSuffix:[@"+" stringByAppendingString:key]])
        {
          /* The parser knows single characters, so one stands in for the key. */
          NSUInteger length = [shortcut length] - [key length];
          shortcut = [[shortcut substringToIndex:length] stringByAppendingString:@"x"];
          if (!gad_parse_accel_label([shortcut UTF8String], NULL, keyval, mods))
            {
              return 0;
            }
          *keyval = named[i].keysym;
          return 1;
        }
    }
  return gad_parse_accel_label([shortcut UTF8String], NULL, keyval, mods);
}

static GadNode *Submenu(GadNode *parent, NSString *title)
{
  const char *name = [title UTF8String];
  GadNode *node;
  for (int i = 0; i < parent->nchildren; i++)
    {
      if (parent->children[i]->has_submenu && strcmp(parent->children[i]->title, name) == 0)
        {
          return parent->children[i];
        }
    }
  node = gad_node_new();
  if (node == NULL)
    {
      return NULL;
    }
  node->title = strdup(name);
  node->enabled = 1;
  node->has_submenu = 1;
  gad_node_add_child(parent, node);
  return node;
}

/* Where the row belongs as titles from the menu bar down, nil when nowhere.
   *group is the part of the menu that lines set apart. */
static NSArray *PathForRow(NSDictionary *row, NSString **group)
{
  NSString *location = Value(row, @"location", [NSString class]);
  NSArray *parts;
  NSString *menu;

  *group = nil;
  if (location == nil)
    {
      /* Commands outside the menus are listed with an empty path. */
      NSArray *path = Value(row, @"path", [NSArray class]);
      return [path count] > 0 ? path : nil;
    }
  parts = [location componentsSeparatedByString:@" \u203a "];
  menu = [parts objectAtIndex:0];
  /* Undo, Redo and Repeat. */
  if ([menu isEqualToString:@"Quick Access Toolbar"])
    {
      menu = @"Edit";
    }
  *group = [parts count] > 1 ? [parts objectAtIndex:1] : @"";
  return [parts count] > 2 ? @[ menu, [parts objectAtIndex:2] ] : @[ menu ];
}

/* A ribbon command that needs a value (a font, a color) has its own control in
   the ribbon and cannot be a menu item. */
static BOOL CanRun(NSDictionary *row)
{
  NSString *params = Value(row, @"params", [NSString class]);
  unsigned keyval, mods;
  return GadEguiShortcut(row, &keyval, &mods) || [params isEqualToString:@"{}"]
         || [params isEqualToString:@"{\"value\"?: bool}"];
}

static GadNode *NewItem(NSDictionary *row, NSString *label)
{
  GadNode *node = gad_node_new();
  unsigned keyval, mods;
  if (node == NULL)
    {
      return NULL;
    }
  if ([label isEqualToString:@"---"])
    {
      node->separator = 1;
      return node;
    }
  node->title = strdup([label UTF8String]);
  node->enabled = Flag(row, @"enabled");
  node->state = Flag(row, @"mixed") ? -1 : Flag(row, @"checked");
  if (GadEguiShortcut(row, &keyval, &mods) && keyval < 0x7f)
    {
      gad_node_set_accel(node, keyval, mods);
    }
  node->widget = (__bridge_retained void *)row;
  node->widget_free = ReleaseRow;
  return node;
}

/* The rows of a ribbon as rows of menus: in the order of the ribbon's tabs
   and with a line between groups.  The commands come sorted by subject, not
   by place, so that a tab's groups are spread over the list.

   Commands at other places are left out: tabs that show only while a table or
   a picture is selected, keys for moving the caret, what only automation asks
   for. */
static NSArray *MenuRowsForCommands(NSArray *commands)
{
  static NSString *const tabs[] = { @"File", @"Edit", @"Home", @"Insert", @"Draw", @"Design",
    @"Layout", @"References", @"Mailings", @"Review", @"View", @"Developer" };
  NSMutableArray *rows = [NSMutableArray array];

  for (size_t i = 0; i < sizeof tabs / sizeof tabs[0]; i++)
    {
      NSMutableArray *names = [NSMutableArray array];
      NSMutableDictionary *groups = [NSMutableDictionary dictionary];
      for (NSDictionary *row in commands)
        {
          NSString *group;
          NSArray *path = [row isKindOfClass:[NSDictionary class]] ? PathForRow(row, &group) : nil;
          NSMutableDictionary *item;
          if (![[path firstObject] isEqual:tabs[i]] || !CanRun(row))
            {
              continue;
            }
          if (![names containsObject:group])
            {
              [names addObject:group];
              [groups setObject:[NSMutableArray array] forKey:group];
            }
          item = [row mutableCopy];
          [item removeObjectForKey:@"location"];
          [item setObject:path forKey:@"path"];
          [item setObject:@YES forKey:@"ribbon"];
          [[groups objectForKey:group] addObject:item];
        }
      for (NSString *name in names)
        {
          if (name != [names firstObject])
            {
              [rows addObject:@{ @"label" : @"---", @"path" : @[ tabs[i] ] }];
            }
          [rows addObjectsFromArray:[groups objectForKey:name]];
        }
    }
  return rows;
}

GadNode *GadEguiTreeForRows(NSArray *rows)
{
  GadNode *root;

  if (![rows isKindOfClass:[NSArray class]] || (root = gad_node_new()) == NULL)
    {
      return NULL;
    }
  root->has_submenu = 1;
  if ([[rows firstObject] isKindOfClass:[NSDictionary class]]
      && [[rows firstObject] objectForKey:@"location"] != nil)
    {
      rows = MenuRowsForCommands(rows);
    }
  for (NSDictionary *row in rows)
    {
      NSString *group;
      NSArray *path = [row isKindOfClass:[NSDictionary class]] ? PathForRow(row, &group) : nil;
      NSString *label = path ? Value(row, @"label", [NSString class]) : nil;
      GadNode *parent = root;
      GadNode *node;
      if (label == nil)
        {
          continue;
        }
      for (NSString *title in path)
        {
          if (parent != NULL && [title isKindOfClass:[NSString class]])
            {
              parent = Submenu(parent, title);
            }
        }
      node = parent != NULL ? NewItem(row, label) : NULL;
      if (node == NULL)
        {
          gad_node_free(root);
          return NULL;
        }
      gad_node_add_child(parent, node);
    }
  if (root->nchildren == 0)
    {
      gad_node_free(root);
      return NULL;
    }
  return root;
}

GadEguiRoute GadEguiRouteForRow(NSDictionary *row)
{
  unsigned keyval, mods;
  /* PhotoCraft lets only the person at the window open and save files: over
     the control server its file.* commands are refused, so that automation
     cannot choose paths.  Here a person did choose the item, and the file
     dialog that follows is theirs, so the choice is passed on as what it is,
     input to the window. */
  BOOL file = [Value(row, @"id", [NSString class]) hasPrefix:@"file."];
  /* A ribbon command run by name acts at once with default values, where the
     same command by its shortcut asks the user in a dialog. */
  if ((file || Flag(row, @"ribbon")) && GadEguiShortcut(row, &keyval, &mods))
    {
      return GadEguiPressKeys;
    }
  return file && !Flag(row, @"ribbon") ? GadEguiOpenMenu : GadEguiRunCommand;
}

NSDictionary *GadEguiInvokeParams(NSDictionary *row)
{
  NSString *identifier = Value(row, @"id", [NSString class]);
  NSString *command = Value(row, @"command", [NSString class]);
  if (Flag(row, @"ribbon"))
    {
      return @{ @"command" : identifier };
    }
  if (identifier != nil)
    {
      /* A filter would otherwise hold its reply back until it is done. */
      return @{ @"id" : identifier, @"wait" : @NO };
    }
  if (command == nil)
    {
      return nil;
    }
  return @{ @"command" : command, @"params" : [row objectForKey:@"params"] ?: [NSNull null] };
}
