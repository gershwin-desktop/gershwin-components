/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Info submenu of a GNUstep program's application menu, moved into the
   application menu with its first item named "About <Name>": the order and
   separators, the actions kept, and menus left alone. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MenuInfoSubmenu.h"

static NSMenuItem *Item(NSString *title)
{
  NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""] autorelease];
  [item setRepresentedObject: [NSString stringWithFormat: @"path of %@", title]];
  return item;
}

static NSMenuItem *Submenu(NSString *title, NSArray *items)
{
  NSMenuItem *top = [[[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""] autorelease];
  NSMenu *sub = [[[NSMenu alloc] initWithTitle: title] autorelease];
  for (NSMenuItem *item in items)
    {
      [sub addItem: item];
    }
  [top setSubmenu: sub];
  return top;
}

static NSMenu *Bar(NSArray *menus)
{
  NSMenu *bar = [[[NSMenu alloc] initWithTitle: @""] autorelease];
  for (NSMenuItem *item in menus)
    {
      [bar addItem: item];
    }
  return bar;
}

/* "-" for a separator, ">" before the title of an item with a submenu. */
/* As the importer applies it: to the first menu, named by its title. */
static BOOL Inline(NSMenu *bar)
{
  if ([bar numberOfItems] == 0 || ![[bar itemAtIndex: 0] hasSubmenu])
    {
      return MenuInlineInfoSubmenu(nil, nil);
    }
  return MenuInlineInfoSubmenu([[bar itemAtIndex: 0] submenu], [[bar itemAtIndex: 0] title]);
}

static NSString *Layout(NSMenu *menu)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray])
    {
      if ([item isSeparatorItem])
        {
          [parts addObject: @"-"];
        }
      else
        {
          [parts addObject: [NSString stringWithFormat: @"%@%@",
            [item hasSubmenu] ? @">" : @"", [item title]]];
        }
    }
  return [parts componentsJoinedByString: @"|"];
}

static NSMenu *TerminalBar(void)
{
  return Bar(@[Submenu(@"Terminal", @[
                 Submenu(@"Info", @[Item(@"Info Panel..."), Item(@"Preferences..."),
                                    Item(@"Terminal Services..."), Item(@"Benchmark")]),
                 Submenu(@"Services", @[Item(@"Open in Terminal")]),
                 Item(@"Hide"), Item(@"Quit")]),
               Submenu(@"Shell", @[Item(@"New")])]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* A submenu sets up its panel, which needs the application. */
  [NSApplication sharedApplication];

  START_SET("the label of the info panel item")
    PASS(MenuInfoLabelOpensInfoPanel(@"Info Panel..."), "Info Panel... opens the info panel");
    PASS(MenuInfoLabelOpensInfoPanel(@"Info..."), "Info... does");
    PASS(MenuInfoLabelOpensInfoPanel(@"info panel…"), "so does it with an ellipsis, in any case");
    PASS(MenuInfoLabelOpensInfoPanel(@"About..."), "About... does");
    PASS(!MenuInfoLabelOpensInfoPanel(@"Preferences..."), "Preferences... does not");
    PASS(!MenuInfoLabelOpensInfoPanel(@"Information Center"), "nor a longer label");
    PASS(!MenuInfoLabelOpensInfoPanel(nil), "nor no label");
  END_SET("the label of the info panel item")

  START_SET("Terminal's application menu")
    NSMenu *bar = TerminalBar();
    NSMenuItem *infoPanel = [[[[[bar itemAtIndex: 0] submenu] itemAtIndex: 0] submenu] itemAtIndex: 0];
    PASS(Inline(bar), "the menu changes");
    NSMenu *app = [[bar itemAtIndex: 0] submenu];
    PASS_EQUAL(Layout(app),
               @"About Terminal|-|Preferences...|Terminal Services...|Benchmark|-|>Services|Hide|Quit",
               "the Info items stand in the application menu, About first");
    PASS([app itemAtIndex: 0] == infoPanel, "About Terminal is the program's Info Panel item");
    PASS_EQUAL([infoPanel representedObject], @"path of Info Panel...",
               "which still names the item of the program's own menu");
    PASS([infoPanel menu] == app, "and belongs to the application menu now");
    PASS_EQUAL(Layout([[bar itemAtIndex: 1] submenu]), @"New", "other menus stay as they are");
    PASS(!Inline(bar), "a second pass changes nothing");
    PASS_EQUAL(Layout(app),
               @"About Terminal|-|Preferences...|Terminal Services...|Benchmark|-|>Services|Hide|Quit",
               "and leaves the menu as it was");
  END_SET("Terminal's application menu")

  START_SET("separators")
    NSMenu *bar = Bar(@[Submenu(@"Ink", @[
                         Item(@"Open Recent"), [NSMenuItem separatorItem],
                         Submenu(@"Info", @[[NSMenuItem separatorItem], Item(@"Info..."),
                                            [NSMenuItem separatorItem], [NSMenuItem separatorItem],
                                            Item(@"Help"), [NSMenuItem separatorItem]]),
                         [NSMenuItem separatorItem], Item(@"Quit")])]);
    PASS(Inline(bar), "the menu changes");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]),
               @"Open Recent|-|About Ink|-|Help|-|Quit",
               "never two separators in a row, none added beside one there");

    bar = Bar(@[Submenu(@"Ink", @[Item(@"Open"),
                         Submenu(@"Info", @[Item(@"Preferences..."), Item(@"Info Panel...")]),
                         Item(@"Quit")])]);
    Inline(bar);
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]),
               @"Open|-|Preferences...|About Ink|-|Quit",
               "a separator on each side of the moved items; About renamed where it is");

    bar = Bar(@[Submenu(@"Ink", @[Submenu(@"Info", @[Item(@"Info Panel..."), Item(@"Info Panel...")])])]);
    Inline(bar);
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"About Ink|-|Info Panel...",
               "only one item is named About");

    bar = Bar(@[Submenu(@"Ink", @[Submenu(@"Info", @[])]), Submenu(@"Edit", @[Item(@"Copy")])]);
    PASS(Inline(bar), "an empty Info submenu goes away");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"", "and leaves nothing behind");

    bar = Bar(@[Submenu(@"Ink", @[Submenu(@"Info", @[Item(@"Info Panel...")])])]);
    MenuInlineInfoSubmenu([[bar itemAtIndex: 0] submenu], nil);
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"Info Panel...",
               "without the program's name the item keeps its label");
  END_SET("separators")

  START_SET("menus left alone")
    NSMenu *bar = Bar(@[Submenu(@"File", @[Item(@"Open")]),
                        Submenu(@"Edit", @[Submenu(@"Info", @[Item(@"Info Panel...")])])]);
    PASS(!Inline(bar), "an Info submenu beyond the first menu stays");
    PASS_EQUAL(Layout([[bar itemAtIndex: 1] submenu]), @">Info", "where it is");

    bar = Bar(@[Submenu(@"Ink", @[Item(@"Info"), Item(@"Quit")])]);
    PASS(!Inline(bar), "an Info item without a submenu stays");
    bar = Bar(@[Item(@"Info")]);
    PASS(!Inline(bar), "a bar whose first item has no menu stays");
    PASS(!Inline(Bar(@[])), "an empty bar stays");
    PASS(!MenuInlineInfoSubmenu(nil, @"Ink"), "no bar at all is fine");
  END_SET("menus left alone")

  START_SET("a bar laid out for a vertical menu")
    /* What a GNUstep program sends under a theme that leaves its main
       menu as GNUstep lays it out vertically. */
    NSMenu *bar = Bar(@[Item(@"About"), Submenu(@"File", @[Item(@"New")]),
                        Submenu(@"Edit", @[Item(@"Copy")]), Item(@"Quit gs-client")]);
    NSMenuItem *quit = [bar itemAtIndex: 3];
    PASS(MenuGatherApplicationMenu(bar, @"gs-client"), "the bar changes");
    PASS_EQUAL(Layout(bar), @">gs-client|>File|>Edit",
               "an application menu named after the program stands first");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"About|Quit gs-client",
               "holding the items that stood in the bar, in their order");
    PASS([quit menu] == [[bar itemAtIndex: 0] submenu]
         && [[quit representedObject] isEqual: @"path of Quit gs-client"],
         "they are the program's own items, still naming their place in its menu");
    PASS(!MenuGatherApplicationMenu(bar, @"gs-client"), "a second pass changes nothing");
    PASS_EQUAL(Layout(bar), @">gs-client|>File|>Edit", "and leaves the bar as it was");

    bar = Bar(@[Submenu(@"Info", @[Item(@"Info Panel..."), Item(@"Preferences...")]),
                Submenu(@"File", @[Item(@"Open")]), [NSMenuItem separatorItem],
                Submenu(@"Services", @[Item(@"Open in Ink")]), Item(@"Hide"), Item(@"Quit")]);
    PASS(MenuGatherApplicationMenu(bar, @"Ink"), "Info and Services go too");
    PASS_EQUAL(Layout(bar), @">Ink|>File", "only the program's own menus stay in the bar");
    Inline(bar);
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]),
               @"About Ink|-|Preferences...|-|>Services|Hide|Quit",
               "and the Info items then stand in the application menu as under any theme");

    bar = Bar(@[Submenu(@"File", @[Item(@"Open")]), Submenu(@"Ink", @[Item(@"About Ink")]),
                Item(@"Quit")]);
    PASS(MenuGatherApplicationMenu(bar, @"Ink"), "an application menu further on is used");
    PASS_EQUAL(Layout(bar), @">Ink|>File", "and moved to the front");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"About Ink|Quit",
               "with the gathered items after its own");
  END_SET("a bar laid out for a vertical menu")

  START_SET("bars that need no gathering")
    NSMenu *bar = TerminalBar();
    PASS(!MenuGatherApplicationMenu(bar, @"Terminal"),
         "a bar with an application menu and nothing else outside a menu stays");
    PASS_EQUAL(Layout(bar), @">Terminal|>Shell", "as it is");
    bar = Bar(@[Submenu(@"File", @[Item(@"Open")]), [NSMenuItem separatorItem]]);
    PASS(!MenuGatherApplicationMenu(bar, @"Ink"), "a separator alone is nothing to gather");
    bar = Bar(@[Item(@"Quit")]);
    PASS(!MenuGatherApplicationMenu(bar, @""), "without a name nothing changes");
    PASS(!MenuGatherApplicationMenu(bar, nil), "nor with no name at all");
    PASS_EQUAL(Layout(bar), @"Quit", "the bar stays as it is");
    PASS(!MenuGatherApplicationMenu(nil, @"Ink"), "no bar at all is fine");
  END_SET("bars that need no gathering")

  START_SET("Quit kept in File")
    /* Under the plain theme: no application menu, Quit at the end of File. */
    NSMenu *bar = Bar(@[Submenu(@"File", @[Item(@"New"), [NSMenuItem separatorItem], Item(@"Quit gs-client")]),
                        Submenu(@"Edit", @[Item(@"Copy")])]);
    NSMenuItem *quit = [[[bar itemAtIndex: 0] submenu] itemAtIndex: 2];
    PASS(MenuMoveQuitToApplicationMenu(bar, @"gs-client"), "the bar changes");
    PASS_EQUAL(Layout(bar), @">gs-client|>File|>Edit", "an application menu is made at the front");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"Quit gs-client", "Quit stands in it");
    PASS([quit menu] == [[bar itemAtIndex: 0] submenu]
         && [[quit representedObject] isEqual: @"path of Quit gs-client"],
         "the program's own Quit, still naming its place in the program's menu");
    PASS_EQUAL(Layout([[bar itemAtIndex: 1] submenu]), @"New",
               "File keeps the rest, without the separator that stood before Quit");
    PASS(!MenuMoveQuitToApplicationMenu(bar, @"gs-client"), "a second pass changes nothing");

    /* Under Eau: an empty application menu first, as that theme makes one. */
    bar = Bar(@[Submenu(@"gs-client", @[]), Submenu(@"File", @[Item(@"Open"), Item(@"Quit")])]);
    PASS(MenuMoveQuitToApplicationMenu(bar, @"gs-client"), "an empty application menu gets the Quit");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"Quit", "and is empty no longer");
    PASS_EQUAL(Layout(bar), @">gs-client|>File", "no second application menu");

    bar = Bar(@[Submenu(@"Ink", @[Item(@"About Ink")]), Submenu(@"File", @[Item(@"Quit")])]);
    MenuMoveQuitToApplicationMenu(bar, @"Ink");
    PASS_EQUAL(Layout([[bar itemAtIndex: 0] submenu]), @"About Ink|-|Quit",
               "a separator keeps it apart from what the menu holds");
  END_SET("Quit kept in File")

  START_SET("Quit left where it is")
    NSMenu *bar = Bar(@[Submenu(@"Ink", @[Item(@"Quit Ink")]), Submenu(@"File", @[Item(@"Quit")])]);
    PASS(!MenuMoveQuitToApplicationMenu(bar, @"Ink"), "an application menu with Quit keeps its own");
    PASS_EQUAL(Layout([[bar itemAtIndex: 1] submenu]), @"Quit", "and File is not touched");

    bar = Bar(@[Submenu(@"Workspace", @[Item(@"About")]), Submenu(@"File", @[Item(@"Open")])]);
    PASS(!MenuMoveQuitToApplicationMenu(bar, @"Workspace"), "a program without Quit gets none");
    PASS_EQUAL(Layout(bar), @">Workspace|>File", "and its bar stays");

    bar = Bar(@[Submenu(@"File", @[Item(@"Open")]), Submenu(@"Edit", @[Item(@"Quit")])]);
    PASS(!MenuMoveQuitToApplicationMenu(bar, @"Ink"), "only the first menu's Quit moves");
    bar = Bar(@[Submenu(@"File", @[Submenu(@"Recent", @[Item(@"Quit")])])]);
    PASS(!MenuMoveQuitToApplicationMenu(bar, @"Ink"), "nor one in a submenu of it");
    PASS(!MenuMoveQuitToApplicationMenu(Bar(@[Submenu(@"File", @[Item(@"Quit")])]), nil),
         "nothing changes without a name");
    PASS(!MenuMoveQuitToApplicationMenu(Bar(@[]), @"Ink"), "nor in an empty bar");
  END_SET("Quit left where it is")

  [pool release];
  return 0;
}
