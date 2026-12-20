/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Menu Items folder MenuNext lists (Q444, Q446): the reading is the
   old Menu's MenuItemsFolder, compiled from there, so its sets run here
   too.  Reading the Menu Items folder: what is listed, in which order, under
   which names, which entries become submenus, and making the folder.
   Works in a folder of its own under the temporary directory, so the
   user's own folder is never touched. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuItemsFolder.h"

static NSString *Root;

static NSString *Make(NSString *relative, BOOL directory)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *path = [Root stringByAppendingPathComponent: relative];
  if (directory)
    {
      [fm createDirectoryAtPath: path withIntermediateDirectories: YES
                     attributes: nil error: NULL];
    }
  else
    {
      [fm createFileAtPath: path contents: [NSData data] attributes: nil];
    }
  return path;
}

static NSArray *Titles(NSArray *entries)
{
  NSMutableArray *titles = [NSMutableArray array];
  for (NSDictionary *entry in entries)
    {
      [titles addObject: entry[MenuItemsTitleKey]];
    }
  return titles;
}

static NSDictionary *Entry(NSArray *entries, NSString *title)
{
  for (NSDictionary *entry in entries)
    {
      if ([entry[MenuItemsTitleKey] isEqualToString: title])
        {
          return entry;
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  Root = [NSTemporaryDirectory() stringByAppendingPathComponent:
          [NSString stringWithFormat: @"t_MenuItemsFolder-%d", getpid()]];
  [fm removeItemAtPath: Root error: NULL];
  NSString *folder = Make(@"Menu Items", YES);

  START_SET("the folder")
    PASS(MenuItemsFolderScan([Root stringByAppendingPathComponent: @"none"], 3) == nil,
         "a folder that does not exist reads as nil");
    PASS_EQUAL(MenuItemsFolderScan(folder, 3), @[],
               "an empty folder has no entries");
    PASS([MenuItemsFolderPath() hasSuffix: @"/Library/Menu Items"],
         "the folder is Menu Items in the home Library");
    NSString *noLibrary = [Root stringByAppendingPathComponent: @"Home/Library/Menu Items"];
    PASS(!MenuItemsFolderCreateIfPossible(noLibrary)
         && ![fm fileExistsAtPath: [Root stringByAppendingPathComponent: @"Home/Library"]],
         "without a Library folder nothing is created");
    Make(@"Home/Library", YES);
    PASS(MenuItemsFolderCreateIfPossible(noLibrary)
         && [fm fileExistsAtPath: noLibrary],
         "in an existing Library the folder is created");
    PASS(MenuItemsFolderCreateIfPossible(noLibrary),
         "and is there the next time");
    Make(@"Home/File", NO);
    PASS(!MenuItemsFolderCreateIfPossible([Root stringByAppendingPathComponent: @"Home/File/Menu Items"]),
         "a file in the place of Library is no Library");
  END_SET("the folder")

  Make(@"Menu Items/notes.txt", NO);
  Make(@"Menu Items/Projects", YES);
  Make(@"Menu Items/Projects/plan.txt", NO);
  Make(@"Menu Items/Projects/Old", YES);
  Make(@"Menu Items/Projects/Old/Older", YES);
  Make(@"Menu Items/Projects/Old/Older/deep.txt", NO);
  Make(@"Menu Items/Calculator.app", YES);
  Make(@"Menu Items/Calculator.app/Contents", YES);
  Make(@"Menu Items/.hidden", NO);
  Make(@"Menu Items/Track 10", NO);
  Make(@"Menu Items/Track 9", NO);
  Make(@"Menu Items/almond pie", NO);
  Make(@"Target", YES);
  Make(@"Target/inside.txt", NO);
  [fm createSymbolicLinkAtPath: [folder stringByAppendingPathComponent: @"Disk"]
           withDestinationPath: [Root stringByAppendingPathComponent: @"Target"]
                         error: NULL];
  [fm createSymbolicLinkAtPath: [folder stringByAppendingPathComponent: @"Gone"]
           withDestinationPath: [Root stringByAppendingPathComponent: @"nowhere"]
                         error: NULL];

  NSArray *entries = MenuItemsFolderScan(folder, 2);

  START_SET("entries")
    PASS_EQUAL(Titles(entries),
               (@[@"almond pie", @"Calculator", @"Disk", @"notes.txt",
                  @"Projects", @"Track 9", @"Track 10"]),
               "sorted without regard to case and with numbers counted, "
               "hidden files and a broken link left out");
    PASS_EQUAL(Entry(entries, @"notes.txt")[MenuItemsPathKey],
               [folder stringByAppendingPathComponent: @"notes.txt"],
               "a document opens from where it is");
    PASS(Entry(entries, @"notes.txt")[MenuItemsChildrenKey] == nil,
         "a document has no submenu");
    PASS(Entry(entries, @"Calculator")[MenuItemsChildrenKey] == nil,
         "an application is one item, named without its extension");
    PASS_EQUAL(Entry(entries, @"Calculator")[MenuItemsPathKey],
               [folder stringByAppendingPathComponent: @"Calculator.app"],
               "and opens the bundle");
    PASS_EQUAL(Titles(Entry(entries, @"Disk")[MenuItemsChildrenKey]),
               @[@"inside.txt"],
               "a link to a folder shows that folder's contents");
  END_SET("entries")

  START_SET("depth")
    NSArray *projects = Entry(entries, @"Projects")[MenuItemsChildrenKey];
    PASS_EQUAL(Titles(projects), (@[@"Old", @"plan.txt"]),
               "a folder is a submenu of its contents");
    NSArray *old = Entry(projects, @"Old")[MenuItemsChildrenKey];
    PASS_EQUAL(Titles(old), @[@"Older"], "down to the deepest level asked for");
    PASS(Entry(old, @"Older")[MenuItemsChildrenKey] == nil
         && [Entry(old, @"Older")[MenuItemsFolderKey] boolValue],
         "below it a folder is not read, but known as a folder");
    NSArray *top = MenuItemsFolderScan(folder, 0);
    PASS([Entry(top, @"Projects")[MenuItemsFolderKey] boolValue]
         && Entry(top, @"Projects")[MenuItemsChildrenKey] == nil,
         "read one level only, a folder is a submenu still to be read");
    PASS(Entry(top, @"Calculator")[MenuItemsFolderKey] == nil
         && Entry(top, @"notes.txt")[MenuItemsFolderKey] == nil,
         "an application or a document is no folder");
  END_SET("depth")

  START_SET("many items")
    NSString *many = Make(@"Many", YES);
    for (int i = 0; i < 150; i++)
      {
        Make([NSString stringWithFormat: @"Many/f%03d", i], NO);
      }
    NSArray *listed = MenuItemsFolderScan(many, 1);
    PASS([listed count] == 100, "a folder lists at most 100 items");
    PASS_EQUAL([listed lastObject][MenuItemsTitleKey], @"f099",
               "the first ones in order");
  END_SET("many items")

  [fm removeItemAtPath: Root error: NULL];
  [pool release];
  return 0;
}
