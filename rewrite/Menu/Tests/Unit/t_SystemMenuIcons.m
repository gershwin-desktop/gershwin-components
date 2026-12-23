/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The system menu's entries carry their pictures and the Menu Items
   folder (Q073, Q443, Q444, Q446): the applications and the preference
   panes of stand-in folders name their icons, the menu made for the bar
   has the pictures when a submenu opens and not before, the Menu Items
   section sits above Force Quit and follows its folder, a folder in it is
   read when its submenu opens and read again when it changed.  Starts a
   private Xvfb (menus). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBSystemMenu.h"
#import "MBBarMenuView.h"
#import "MBMenuKeyboard.h"
#import "MBTestXvfb.h"

#include <unistd.h>

static NSString *Root;

/* What the items of the menu act on. */
@interface Recorder : NSObject
{
@public
    NSMutableArray *opened;
}
- (void)open:(id)sender;
@end

@implementation Recorder
- (instancetype)init
{
    self = [super init];
    opened = [[NSMutableArray alloc] init];
    return self;
}
- (void)open:(id)sender
{
    [opened addObject:[[(NSMenuItem *)sender representedObject] title]];
}
@end

static NSString *Make(NSString *relative, BOOL directory)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = [Root stringByAppendingPathComponent:relative];
    if (directory) {
        [fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
    } else {
        [fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES attributes:nil error:NULL];
        [fm createFileAtPath:path contents:[NSData data] attributes:nil];
    }
    return path;
}

static void Plist(NSString *relative, NSDictionary *plist)
{
    Make([relative stringByDeletingLastPathComponent], YES);
    [plist writeToFile:[Root stringByAppendingPathComponent:relative] atomically:NO];
}

static MBMenuNode *Named(NSArray *nodes, NSString *title)
{
    for (MBMenuNode *node in nodes) {
        if ([node.title isEqualToString:title]) {
            return node;
        }
    }
    return nil;
}

static NSArray *Titles(NSArray *nodes)
{
    NSMutableArray *titles = [NSMutableArray array];
    for (MBMenuNode *node in nodes) {
        [titles addObject:node.title];
    }
    return titles;
}

/* As tracking does it: the view of the menu attaches the item's submenu. */
static void OpenAndClose(NSMenu *menu, NSMenuItem *item)
{
    [[menu menuRepresentation] attachSubmenuForItemAtIndex:[menu indexOfItem:item]];
    [[item submenu] close];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the menus\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSFileManager *fm = [NSFileManager defaultManager];
    Root = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_SystemMenuIcons-%d", getpid()]];
    [fm removeItemAtPath:Root error:NULL];

    /* Stand-in applications and panes. */
    Plist(@"Apps/Editor.app/Contents/Info.plist", @{@"CFBundleIdentifier": @"test.editor"});
    Plist(@"Apps/Tools/Lens.app/Contents/Info.plist", @{@"CFBundleIdentifier": @"test.lens"});
    Plist(@"Lib/Bundles/Dock.prefPane/Resources/Info-gnustep.plist",
          @{@"NSPrefPaneIconLabel": @"Dock", @"NSPrefPaneIconFile": @"dock.png"});
    Make(@"Lib/Bundles/Dock.prefPane/Resources/dock.png", NO);
    Plist(@"Lib/Bundles/Mouse.prefPane/Resources/Info-gnustep.plist",
          @{@"NSPrefPaneIconLabel": @"Mouse", @"NSPrefPaneIconFile": @"gone.png"});
    Plist(@"Lib/Bundles/Plain.prefPane/Contents/Info.plist", @{});
    Make(@"Lib/Bundles/Std.prefPane/Contents/Resources/p.png", NO);
    Plist(@"Lib/Bundles/Std.prefPane/Contents/Info.plist",
          @{@"NSPrefPaneIconLabel": @"Std", @"NSPrefPaneIconFile": @"p.png"});
    NSString *apps = [Root stringByAppendingPathComponent:@"Apps"];
    NSString *lib = [Root stringByAppendingPathComponent:@"Lib"];

    START_SET("applications and panes name their icons")
        NSArray *items = MBSystemMenuApplicationItems(@[ apps ]);
        MBMenuNode *editor = Named(items, @"Editor");
        PASS_EQUAL(editor.iconFile, [apps stringByAppendingPathComponent:@"Editor.app"],
                   "an application's icon is the workspace's icon for its bundle");
        PASS(editor.iconPath == nil, "and no image file");
        MBMenuNode *tools = Named(items, @"Tools");
        PASS(tools.children != nil && tools.iconFile == nil && tools.iconPath == nil,
             "a folder has no icon of its own");
        PASS_EQUAL([Named(tools.children, @"Lens") iconFile],
                   [apps stringByAppendingPathComponent:@"Tools/Lens.app"],
                   "one in a subfolder has its icon too");

        NSArray *panes = MBSystemMenuPreferencePaneItems(@[ lib ]);
        PASS_EQUAL(Titles(panes), (@[ @"Dock", @"Mouse", @"Plain", @"Std" ]), "the panes by label");
        PASS_EQUAL([Named(panes, @"Dock") iconPath],
                   [lib stringByAppendingPathComponent:@"Bundles/Dock.prefPane/Resources/dock.png"],
                   "a pane's icon is the file its Info.plist names in Resources");
        PASS([Named(panes, @"Dock") iconFile] == nil, "read as an image, not through the workspace");
        PASS([Named(panes, @"Mouse") iconPath] == nil, "a named file that is missing gives none");
        PASS([Named(panes, @"Plain") iconPath] == nil, "a pane that names none has none");
        PASS_EQUAL([Named(panes, @"Std") iconPath],
                   [lib stringByAppendingPathComponent:@"Bundles/Std.prefPane/Contents/Resources/p.png"],
                   "the standard bundle layout is read as well");
    END_SET("applications and panes name their icons")

    START_SET("the pictures come when a submenu opens")
        NSArray *panes = MBSystemMenuPreferencePaneItems(@[ lib ]);
        MBMenuNode *root = [MBMenuNode submenuWithTitle:@"System Preferences"
                                                   role:MBMenuRoleSubmenu children:panes token:nil];
        NSMenu *bar = MBBarMenuFromNodes(@"x", @[ root ], nil, NULL);
        NSMenu *submenu = [[bar itemAtIndex:0] submenu];
        PASS([submenu numberOfItems] == 0, "no item, so no picture, before it opens");
        [submenu update];
        PASS([submenu numberOfItems] == 4, "the items are there when it opens");
        NSMenuItem *dock = [submenu itemAtIndex:0];
        PASS(dock.image == nil, "an empty image file is no picture (nothing to decode)");
    END_SET("the pictures come when a submenu opens")

    START_SET("the Menu Items folder")
        /* The home of its own: Library exists, Menu Items does not. */
        NSString *home = [Root stringByAppendingPathComponent:@"Home"];
        Make(@"Home/Library", YES);
        NSString *folder = [home stringByAppendingPathComponent:@"Library/Menu Items"];
        MBMenuNode *menu = MBSystemMenuCurrentWithFolder(folder);
        BOOL isDirectory = NO;
        PASS([fm fileExistsAtPath:folder isDirectory:&isDirectory] && isDirectory,
             "the folder is made when Library is there");
        PASS(Named(menu.children, @"Calculator") == nil, "and nothing is listed from it yet");
        PASS(Named(menu.children, @"Force Quit...") != nil, "Force Quit is in the system menu");

        Make(@"Home/Library/Menu Items/Calculator.app/Contents/x", NO);
        Make(@"Home/Library/Menu Items/Notes/todo.txt", NO);
        Make(@"Home/Library/Menu Items/.hidden", NO);
        /* The folder's date moves on a coarse clock; say it. */
        [fm setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSinceNow:60]}
             ofItemAtPath:folder error:NULL];
        MBMenuNode *changed = MBSystemMenuCurrentWithFolder(folder);
        PASS(changed != menu, "an entry that came is shown when the menu is asked for again");
        NSArray *children = changed.children;
        NSArray *titles = [children valueForKey:@"title"];
        NSUInteger index = [titles indexOfObject:@"Notes"];
        PASS(index != NSNotFound && [titles indexOfObject:@"Calculator"] == index - 1
             && [children[index + 1] isSeparator]
             && [children[index + 2] isEqual:Named(children, @"Force Quit...")],
             "the section lies above Force Quit, in a block of its own");
        MBMenuNode *calculator = Named(children, @"Calculator");
        MBMenuNode *notes = Named(children, @"Notes");
        PASS(calculator != nil && notes != nil && Named(children, @".hidden") == nil,
             "an application without its extension, a folder, no hidden file");
        PASS_EQUAL(calculator.iconFile,
                   [folder stringByAppendingPathComponent:@"Calculator.app"],
                   "an entry's icon is the workspace's icon for it");
        PASS_EQUAL(((NSDictionary *)calculator.token)[@"open"],
                   [folder stringByAppendingPathComponent:@"Calculator.app"],
                   "and it opens the file");
        PASS(notes.children != nil && ((NSDictionary *)notes.token)[@"folder"] != nil,
             "a folder is a submenu still to be read");
        PASS(MBSystemMenuCurrentWithFolder(folder) == changed, "unchanged, the menu is not made again");

        /* The submenu reads its folder when it opens. */
        MBBarSetChildrenReader(^NSArray *(MBMenuNode *node) {
            NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
            return token[@"folder"] != nil ? MBSystemMenuFolderItems(token[@"folder"]) : nil;
        });
        NSObject *target = [[[NSObject alloc] init] autorelease];
        NSMenu *bar = MBBarMenuFromNodes(@"x", @[ changed ], target, @selector(description));
        NSMenu *system = [[bar itemAtIndex:0] submenu];
        [system update];
        NSMenuItem *notesItem = (NSMenuItem *)[system itemWithTitle:@"Notes"];
        NSMenu *notesMenu = [notesItem submenu];
        PASS([notesItem target] == target && [notesItem action] == @selector(description),
             "a folder's item keeps the action that opens the folder next to its submenu");
        PASS(notesMenu != nil && [notesMenu numberOfItems] == 0,
             "the folder's submenu is empty until it opens");
        OpenAndClose(system, notesItem);
        PASS([notesMenu numberOfItems] == 1 && [[notesMenu itemAtIndex:0] isEnabled]
             && [[notesMenu itemAtIndex:0] image] != nil
             && [[[notesMenu itemAtIndex:0] title] isEqualToString:@"todo.txt"],
             "it lists the folder with a picture for each entry");
        NSMenuItem *first = [notesMenu itemAtIndex:0];
        OpenAndClose(system, notesItem);
        PASS([notesMenu itemAtIndex:0] == first, "opened again unchanged, the items stay");
        Make(@"Home/Library/Menu Items/Notes/more.txt", NO);
        OpenAndClose(system, notesItem);
        PASS([notesMenu numberOfItems] == 2, "a file added since shows when it opens again");
        [fm removeItemAtPath:[folder stringByAppendingPathComponent:@"Notes/more.txt"] error:NULL];
        [fm removeItemAtPath:[folder stringByAppendingPathComponent:@"Notes/todo.txt"] error:NULL];
        OpenAndClose(system, notesItem);
        PASS([notesMenu numberOfItems] == 1 && ![[notesMenu itemAtIndex:0] isEnabled],
             "an empty folder says so in a disabled line");
        MBBarSetChildrenReader(nil);

    END_SET("the Menu Items folder")

    START_SET("a folder's item is chosen by click and by Return")
        NSString *folder = [Root stringByAppendingPathComponent:@"Home/Library/Menu Items"];
        Make(@"Home/Library/Menu Items/Docs/readme.txt", NO);
        Make(@"Home/Library/Menu Items/plain.txt", NO);
        [fm setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSinceNow:120]}
             ofItemAtPath:folder error:NULL];
        Recorder *recorder = [[[Recorder alloc] init] autorelease];
        NSMenu *bar = MBBarMenuFromNodes(@"x", @[ MBSystemMenuCurrentWithFolder(folder) ],
                                         recorder, @selector(open:));
        NSMenuView *barView = [bar menuRepresentation];
        [barView attachSubmenuForItemAtIndex:0];
        NSMenu *system = [[bar itemAtIndex:0] submenu];
        NSMenuView *systemView = [system menuRepresentation];
        NSInteger docs = [system indexOfItemWithTitle:@"Docs"];
        NSInteger plain = [system indexOfItemWithTitle:@"plain.txt"];
        NSMenuItem *docsItem = (NSMenuItem *)[system itemAtIndex:docs];
        PASS([docsItem hasSubmenu] && [docsItem action] == @selector(open:)
             && [docsItem target] == recorder,
             "an item with a submenu keeps the action that opens its folder (a click)");
        PASS([[system itemWithTitle:@"Applications"] action] != @selector(open:),
             "a submenu without a token has none");

        MBMenuKeyboard *keyboard = [[[MBMenuKeyboard alloc] initWithGrab:^(BOOL take) {
            (void)take;
        }] autorelease];
        keyboard.barMenu = ^NSMenu *(void) {
            return bar;
        };
        [keyboard beginTracking];
        [systemView setHighlightedItemIndex:docs];
        [barView attachSubmenuForItemAtIndex:0];
        [systemView attachSubmenuForItemAtIndex:docs];
        [keyboard deliverCharacter:'\r' keycode:36];
        PASS_EQUAL(recorder->opened, @[ @"Docs" ],
                   "Return on the folder's item opens the folder, the submenu being open");
        [keyboard beginTracking];
        [systemView setHighlightedItemIndex:plain];
        [keyboard deliverCharacter:'\r' keycode:36];
        PASS([recorder->opened count] == 1,
             "Return on an item without a submenu is left to the theme");
        [keyboard endTracking];
        [systemView detachSubmenu];
        [barView detachSubmenu];
    END_SET("a folder's item is chosen by click and by Return")

    START_SET("which paths open as a folder")
        Make(@"Kinds/Audio/song.txt", NO);
        Make(@"Kinds/file.txt", NO);
        Plist(@"Kinds/Player.app/Contents/Info.plist", @{});
        Plist(@"Kinds/Sound.prefPane/Contents/Info.plist", @{});
        NSString *kinds = [Root stringByAppendingPathComponent:@"Kinds"];
        NSString *audio = [kinds stringByAppendingPathComponent:@"Audio"];
        NSString *link = [kinds stringByAppendingPathComponent:@"Linked"];
        [fm createSymbolicLinkAtPath:link withDestinationPath:audio error:NULL];
        PASS(MBSystemMenuIsPlainFolder(audio), "a plain folder opens as a folder");
        PASS(MBSystemMenuIsPlainFolder(link), "and so does a link to one");
        PASS(!MBSystemMenuIsPlainFolder([kinds stringByAppendingPathComponent:@"Player.app"]),
             "an application opens as a program");
        PASS(!MBSystemMenuIsPlainFolder([kinds stringByAppendingPathComponent:@"Sound.prefPane"]),
             "a pane opens as a pane");
        PASS(!MBSystemMenuIsPlainFolder([kinds stringByAppendingPathComponent:@"file.txt"]),
             "a file is no folder");
        PASS(!MBSystemMenuIsPlainFolder([kinds stringByAppendingPathComponent:@"gone"]),
             "nor is a path that does not exist");
    END_SET("which paths open as a folder")

    [fm removeItemAtPath:Root error:NULL];
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
