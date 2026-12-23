/* t_MenuAnswer.m - what the helper wrote down, as the dictionaries for Menu. */

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "BTMenuAnswer.h"
#import "WindowsMenus/MenuLimits.h"

static BTMenuAnswer *answer(NSString *text)
{
    return [BTMenuAnswer answerWithLines:[text componentsSeparatedByString:@"\n"]];
}

static NSArray *items(NSDictionary *menu)
{
    return [menu objectForKey:@"items"];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    BTMenuAnswer *menus = answer(@"0 16 1 &File\n"
                                 @"1 0 2 &New\tCtrl+N\n"
                                 @"1 1 3 \n"
                                 @"1 2 4 &Save\tCtrl+S\n"
                                 @"1 16 5 &Recent\n"
                                 @"2 0 6 A && B.txt\n"
                                 @"0 16 7 &View\n"
                                 @"1 4 8 &Toolbar\n"
                                 @"1 12 9 Large\tF7");
    NSDictionary *data = [menus menuDataEnabled:YES];
    NSArray *bar = items(data);
    NSArray *file = items([[bar objectAtIndex:0] objectForKey:@"submenu"]);
    NSArray *view = items([[bar objectAtIndex:1] objectForKey:@"submenu"]);
    PASS([menus isUsable] && [bar count] == 2 && [file count] == 4 && [view count] == 2, "the menus have their items");
    PASS_EQUAL([[bar objectAtIndex:0] objectForKey:@"title"], @"File", "their titles");
    PASS([[data objectForKey:@"authoritative"] boolValue], "Menu is told that they are the program's own");
    PASS_EQUAL([[file objectAtIndex:0] objectForKey:@"keyEquivalent"], @"n", "their keys");
    PASS([[[file objectAtIndex:1] objectForKey:@"isSeparator"] boolValue], "separators");
    PASS([[[file objectAtIndex:0] objectForKey:@"enabled"] boolValue]
         && ![[[file objectAtIndex:2] objectForKey:@"enabled"] boolValue], "what is dimmed");
    PASS([[[view objectAtIndex:0] objectForKey:@"state"] intValue] == 1
         && [[[view objectAtIndex:1] objectForKey:@"state"] intValue] == 1
         && [[[file objectAtIndex:0] objectForKey:@"state"] intValue] == 0, "check marks and radio items");
    PASS_EQUAL([[items([[file objectAtIndex:3] objectForKey:@"submenu"]) lastObject] objectForKey:@"title"],
               @"A & B.txt", "a menu in a menu");

    PASS_EQUAL([menus commandForPath:(@[@0, @0])], @"2 0 0", "an item is found again by its place");
    PASS_EQUAL([menus commandForPath:(@[@0, @3, @0])], @"6 0 3 0", "also in a menu in a menu");
    PASS([menus commandForPath:@[]] == nil && [menus commandForPath:@[@0]] == nil
         && [menus commandForPath:(@[@0, @1])] == nil, "nothing, a menu and a separator are no commands");
    PASS([menus commandForPath:(@[@0, @4])] == nil && [menus commandForPath:(@[@0, @0, @0])] == nil
         && [menus commandForPath:(@[@0, @(-1)])] == nil && [menus commandForPath:(@[@"File", @0])] == nil,
         "a path that leads nowhere");

    NSDictionary *dimmed = [menus menuDataEnabled:NO];
    PASS(![[[bar objectAtIndex:0] objectForKey:@"submenu"] isEqual:
           [[items(dimmed) objectAtIndex:0] objectForKey:@"submenu"]]
         && ![[[items([[items(dimmed) objectAtIndex:0] objectForKey:@"submenu"]) objectAtIndex:0]
               objectForKey:@"enabled"] boolValue], "everything is dimmed while a dialog is open");
    PASS_EQUAL([menus menuDataEnabled:YES], data, "the same menus give the same dictionaries");

    PASS([menus hasSameItemsAs:answer(@"0 18 1 &File\n1 0 2 &New\tCtrl+N\n1 1 3 \n1 0 4 &Save\tCtrl+S\n1 16 5 &Recent\n"
                                      @"2 4 6 A && B.txt\n0 16 7 &View\n1 0 8 &Toolbar\n1 0 9 Large\tF7")],
         "other states are the same items");
    PASS(![menus hasSameItemsAs:answer(@"0 16 1 &File\n1 0 2 &New\tCtrl+N")] && ![menus hasSameItemsAs:nil]
         && ![answer(@"0 16 1 A\n1 0 1 B") hasSameItemsAs:answer(@"0 16 1 A\n1 0 1 C")], "other items are not");

    BTMenuAnswer *twice = answer(@"0 16 1 A\n1 0 1 Copy\n1 1 2 \n1 2 3 Clear\n0 16 4 B\n1 4 5 Clear\n1 2 6 Paste\n1 2 7 Paste");
    NSSet *states = [NSSet setWithArray:[twice statesEnabled:YES]];
    PASS_EQUAL(states, ([NSSet setWithArray:@[@[@"A", @YES, @0], @[@"Copy", @YES, @0], @[@"B", @YES, @0],
                                              @[@"Paste", @NO, @0]]]),
               "states by title, without the titles that have more than one");
    PASS([[twice statesEnabled:NO] containsObject:(@[@"Copy", @NO, @0])], "all dimmed behind a dialog");

    BTMenuAnswer *drawn = answer(@"0 16 1 A\n1 0 1 B\n1 40 2 -\n1 0 3 C");
    NSDictionary *drawnMenu = [[items([drawn menuDataEnabled:YES]) objectAtIndex:0] objectForKey:@"submenu"];
    PASS([[[items(drawnMenu) objectAtIndex:1] objectForKey:@"isSeparator"] boolValue] && [items(drawnMenu) count] == 3,
         "a dash that a program draws as a line is a separator");

    /* The icon of a document window, an item without words, separators that
       meet then. */
    menus = answer(@"0 16 1 \n1 0 2 Restore\n0 16 3 &File\n1 1 4 \n1 0 5 Open\n1 1 6 \n1 32 7 \n1 1 8 \n"
                   @"1 32 9 Cut & Paste\tCtrl+X");
    file = items([[items([menus menuDataEnabled:YES]) objectAtIndex:0] objectForKey:@"submenu"]);
    PASS([items([menus menuDataEnabled:YES]) count] == 1 && [file count] == 3, "items without words are left out");
    PASS_EQUAL([menus commandForPath:(@[@0, @2])], @"9 1 5", "the places of the others stay right");
    PASS_EQUAL([[file lastObject] objectForKey:@"title"], @"Cut & Paste", "words of a drawing are left as they are");
    PASS_EQUAL([[file lastObject] objectForKey:@"keyEquivalent"], @"x", "with their keys");

    menus = answer(@"0 16 1 A\n1 0 2 One\tCtrl+D\n1 0 3 Two\tCtrl+D");
    file = items([[items([menus menuDataEnabled:YES]) objectAtIndex:0] objectForKey:@"submenu"]);
    PASS([[file objectAtIndex:0] objectForKey:@"shortcutViaMenu"] != nil
         && [[file objectAtIndex:1] objectForKey:@"shortcutViaMenu"] == nil, "keys given twice act once");

    PASS(answer(@"") == nil && answer(@"0 0 1") == nil && answer(@"x 0 1 A") == nil
         && answer(@"0 -1 1 A") == nil && answer(@"0 0 99999999999 A") == nil
         && answer(@"99999999999999999999999 0 1 A") == nil, "damaged lines");
    PASS(answer(@"1 0 1 A") == nil && answer(@"0 0 1 A\n1 0 2 B") == nil && answer(@"0 16 1 A\n2 0 2 B") == nil,
         "an item in a menu that is not there");
    NSMutableArray *lines = [NSMutableArray array];
    for (int i = 0; i <= MENU_MAX_DEPTH; i++) {
        [lines addObject:[NSString stringWithFormat:@"%d 16 1 Deeper", i]];
    }
    PASS([BTMenuAnswer answerWithLines:lines] != nil, "as deep as allowed");
    [lines addObject:[NSString stringWithFormat:@"%d 0 1 Too deep", MENU_MAX_DEPTH + 1]];
    PASS([BTMenuAnswer answerWithLines:lines] == nil, "too deep");
    [lines removeAllObjects];
    for (int i = 0; i <= MENU_MAX_ITEMS; i++) {
        [lines addObject:@"0 0 1 Item"];
    }
    PASS([BTMenuAnswer answerWithLines:lines] == nil, "too many items");
    PASS(answer([@"0 0 1 " stringByPaddingToLength:MENU_MAX_TITLE + 7 withString:@"x" startingAtIndex:0]) == nil,
         "too long a title");
    PASS([BTMenuAnswer answerWithLines:@[]] != nil && ![[BTMenuAnswer answerWithLines:@[]] isUsable]
         && ![answer(@"0 16 1 Empty\n0 0 1 Button") isUsable], "a bar without anything to open is of no use");
    [pool release];
    return 0;
}
