/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the poller sends and when, with a toolkit and a Menu.app made up here.
   Everything runs at once on this thread. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../core/node.c"
#include "../../core/mainsync.c"
#define gIdleAdd gPollerIdleAdd
#include "../../core/poller.c"

static int gPushes, gLastEnabled, gLastCount;
static int gConnected = 1, gItemEnabled = 1, gItems = 2, gHasWindow = 1, gShown = 1;
static int (*gTickFn)(void *);

void gad_bridge_start(void) {}
int gad_bridge_connected(void) { return gConnected; }
void gad_bridge_unregister(unsigned long xid) { (void)xid; }
void gad_bridge_push(unsigned long xid, const GadNode *root)
{
  (void)xid;
  gPushes++;
  gLastCount = root->children[0]->nchildren;
  gLastEnabled = root->children[0]->children[0]->enabled;
}

static void Enumerate(void (*found)(void *, void *, unsigned long, void *), void *ctx)
{
  if (gHasWindow)
    {
      found(&gItems, &gItems, 7, ctx);
    }
}

/* A menu of items that are all called Paste, which Menu.app cannot tell apart
   when it asks for the states only. */
static GadNode *Build(void *bar, void *window, int mode, int *dynamic)
{
  GadNode *root = gad_node_new(), *menu = gad_node_new();
  (void)bar; (void)window; (void)mode;
  menu->title = strdup("Edit");
  menu->has_submenu = 1;
  gad_node_add_child(root, menu);
  for (int i = 0; i < gItems; i++)
    {
      GadNode *item = gad_node_new();
      item->title = strdup("Paste");
      item->enabled = i > 0 || gItemEnabled;
      gad_node_add_child(menu, item);
    }
  *dynamic = 1;
  return root;
}

static int IsShown(void *bar, void *window) { (void)bar; (void)window; return gShown; }
static void SetShown(void *bar, void *window, int shown) { (void)bar; (void)window; gShown = shown; }
static void Activate(void *target) { (void)target; }
static unsigned RunNow(int (*fn)(void *), void *data) { fn(data); return 1; }
static unsigned KeepTick(unsigned ms, int (*fn)(void *), void *data) { (void)ms; (void)data; gTickFn = fn; return 1; }

int main(void)
{
  @autoreleasepool
    {
      static const GadToolkit toolkit = { Enumerate, Build, IsShown, SetShown, Activate };
      NSString *suite = @"the poller and Menu.app";
      int changed = 0;
      GadNode *tree;

      gad_poller_start(&toolkit, RunNow, KeepTick, 500);
      gTickFn(NULL);
      PASS(gPushes == 1 && gLastEnabled, "%s: a new window's menu is sent", [suite UTF8String]);
      PASS(!gShown, "and the bar in the window goes");
      gTickFn(NULL);
      PASS(gPushes == 1, "nothing new, nothing sent");

      gItemEnabled = 0;
      tree = gad_module_refresh(7, &changed);
      PASS(tree == NULL && !changed, "a state alone is no new structure for the use of the menu bar");
      gTickFn(NULL);
      PASS(gPushes == 2 && !gLastEnabled, "the next look sends that state");

      gItems = 3;
      tree = gad_module_refresh(7, &changed);
      PASS(tree != NULL && changed, "a new item is handed over when the menu bar is used");
      gad_node_free(tree);

      gConnected = 0;
      gTickFn(NULL);
      PASS(gShown, "without Menu.app the bar comes back");
      gHasWindow = 0;
      gTickFn(NULL);
      PASS(gad_module_has_dynamic_menus() == 0, "a closed window leaves nothing to refresh");
    }
  return 0;
}
