/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTInstalledPrograms.h"
#import "BTShortcut.h"
#import "BTTestShortcut.h"

static BTShortcut *shortcut(NSString *target, NSString *arguments)
{
    return [BTShortcut shortcutWithData:makeShortcut(target, nil, arguments, nil, 0, YES)];
}

static BTInstalledPrograms *look(NSDictionary *shortcuts, NSDictionary *programs, NSArray *entries)
{
    return [[[BTInstalledPrograms alloc] initWithShortcuts:shortcuts programs:programs
                                          uninstallEntries:entries] autorelease];
}

static NSString *first(BTInstalledPrograms *found)
{
    return [[found choices] count] == 0 ? nil : [[[found choices] objectAtIndex:0] program];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *menu = @"drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs/";
    NSString *(^inMenu)(NSString *) = ^NSString *(NSString *name) {
        return [menu stringByAppendingString:name];
    };

    BTInstalledPrograms *found = look(
        @{ inMenu(@"Editor.lnk"): shortcut(@"c:\\program files\\Editor\\EDITOR.exe", nil),
           inMenu(@"Editor Help.lnk"): shortcut(@"C:\\Program Files\\Editor\\help.chm", nil),
           inMenu(@"Notepad.lnk"): shortcut(@"C:\\windows\\notepad.exe", nil),
           inMenu(@"Uninstall Editor.lnk"): shortcut(@"C:\\Program Files\\Editor\\remove.exe", nil) },
        @{ @"C:\\Program Files\\Editor\\editor.exe": @YES, @"C:\\Program Files\\Editor\\remove.exe": @YES },
        @[@{ @"displayname": @"Editor (64-bit x64)", @"displayversion": @"8.9",
             @"uninstallstring": @"\"C:\\Program Files\\Editor\\remove.exe\"" }]);
    PASS_EQUAL(first(found), @"C:\\Program Files\\Editor\\editor.exe",
               "the program, not help, uninstaller or what Wine has itself");
    PASS([[found choices] count] == 1 && ![found needsAnswer], "without a question");
    PASS([[found displayName] isEqual:@"Editor (64-bit x64)"] && [[found version] isEqual:@"8.9"], "name and version");

    found = look(@{ inMenu(@"Player/Player.lnk"): shortcut(@"C:\\P\\player.exe", nil),
                    inMenu(@"Player/Player - reset settings.lnk"): shortcut(@"C:\\P\\player.exe", @"--reset"),
                    @"drive_c/users/Public/Desktop/Player.lnk": shortcut(@"C:\\P\\player.exe", nil) },
                 @{ @"C:\\P\\player.exe": @YES }, @[@{ @"displayname": @"Player 3.0.24" }]);
    PASS([[found choices] count] == 2 && [[[[found choices] objectAtIndex:0] arguments] count] == 0
         && ![found needsAnswer], "one program with and without arguments");
    PASS_EQUAL([[[found choices] objectAtIndex:1] arguments], @[@"--reset"], "the other one keeps its arguments");

    NSDictionary *tools = @{ inMenu(@"Term.lnk"): shortcut(@"C:\\T\\term.exe", nil),
                             inMenu(@"TermKeys.lnk"): shortcut(@"C:\\T\\keys.exe", nil),
                             inMenu(@"Term Copy.lnk"): shortcut(@"C:\\T\\copy.exe", nil) };
    NSDictionary *toolFiles = @{ @"C:\\T\\term.exe": @YES, @"C:\\T\\keys.exe": @YES, @"C:\\T\\copy.exe": @NO };
    found = look(tools, toolFiles, @[@{ @"displayname": @"Term release 0.85 (64-bit)", @"windowsinstaller": @1 }]);
    PASS([first(found) isEqual:@"C:\\T\\term.exe"] && [found needsAnswer], "several programs: ask, the likely one first");
    PASS_EQUAL([[[found choices] lastObject] program], @"C:\\T\\copy.exe", "command line programs come last");
    PASS([found isFirstChoiceTheProduct], "no question when the product was asked for");
    found = look(tools, toolFiles, @[@{ @"displayname": @"Suite", @"displayicon": @"\"C:\\T\\keys.exe\",0" }]);
    PASS_EQUAL(first(found), @"C:\\T\\keys.exe", "the product's own icon tells more than names");
    PASS(![found isFirstChoiceTheProduct], "but its name does not say so");
    found = look(@{ inMenu(@"Fox.lnk"): shortcut(@"C:\\F\\fox.exe", nil),
                    inMenu(@"Fox Private.lnk"): shortcut(@"C:\\F\\private.exe", nil) },
                 @{ @"C:\\F\\fox.exe": @YES, @"C:\\F\\private.exe": @YES }, @[@{ @"displayname": @"Maker Fox (x64 en-US)" }]);
    PASS([first(found) isEqual:@"C:\\F\\fox.exe"] && [found needsAnswer] && [found isFirstChoiceTheProduct],
         "the name without its maker");
    PASS([[BTInstalledPrograms plainNameOfProduct:@"Maker Fox (en-US)"] isEqual:@"Maker Fox"]
         && [[BTInstalledPrograms plainNameOfProduct:@"(x64)"] isEqual:@"(x64)"], "the name of the application");

    NSArray *parts = @[@{ @"displayname": @"Suite Core", @"windowsinstaller": @1, @"a": @1, @"b": @1, @"c": @1 },
                       @{ @"displayname": @"Hidden", @"systemcomponent": @1, @"a": @1, @"b": @1, @"c": @1, @"d": @1 },
                       @{ @"displayname": @"Update", @"parentkeyname": @"x", @"a": @1, @"b": @1, @"c": @1, @"d": @1 },
                       @{ @"displayname": @"Suite 3.1" }, @{ @"a": @1 }];
    PASS_EQUAL([look(@{}, @{}, parts) displayName], @"Suite 3.1", "the product, not its parts");

    found = look(@{}, @{ @"C:\\Users\\p\\Hub\\HubDesktop.exe": @YES, @"C:\\Users\\p\\Hub\\update.exe": @YES },
                 @[@{ @"displayname": @"Hub Desktop", @"installlocation": @"C:\\users\\p\\Hub\\",
                      @"displayicon": @"C:\\Users\\p\\Hub\\app.ico" }]);
    PASS([first(found) isEqual:@"C:\\Users\\p\\Hub\\HubDesktop.exe"]
         && [[[[found choices] lastObject] iconPath] hasSuffix:@"app.ico"], "without shortcuts, by folder and name");
    found = look(@{}, @{ @"C:\\S\\s.exe": @YES }, @[@{ @"displayname": @"S", @"displayicon": @"C:\\S\\s.exe,0" }]);
    PASS_EQUAL(first(found), @"C:\\S\\s.exe", "or by its icon");
    found = look(@{}, @{ @"C:\\ProgramData\\Package Cache\\{1}\\setup.exe": @YES },
                 @[@{ @"displayname": @"Py", @"displayicon": @"C:\\ProgramData\\Package Cache\\{1}\\setup.exe,0" }]);
    PASS([[found choices] count] == 0 && ![found needsAnswer], "never the installer that keeps itself");
    NSDictionary *files = @{ @"C:\\Program Files\\X Y\\A B+Editor.exe": @YES, @"C:\\Program Files\\X Y\\ABHost.exe": @YES,
                             @"C:\\Program Files\\X Y\\ABHorn.exe": @YES, @"C:\\Program Files\\X Y\\A B+Edit.scr": @YES };
    NSArray *shortNames = @[@[@"C:\\Program Files\\X Y\\A_B_~QZ3.EXE", @"C:\\Program Files\\X Y\\A B+Editor.exe"],
        @[@"C:\\PROG~FBU\\X_Y~~VHK\\A_B_~QZ3.EXE", @"C:\\Program Files\\X Y\\A B+Editor.exe"],
        @[@"C:\\PROG~FBU\\X_Y~~VHK\\ABHO~123.EXE", @""], @[@"C:\\PROG~FBU\\A_B_~QZ3.EXE", @""],
        @[@"C:\\Program Files\\X Y\\~1.EXE", @""]];
    for (NSArray *name in shortNames) {
        found = look(@{ inMenu(@"X.lnk"): shortcut([name objectAtIndex:0], nil) }, files, @[@{ @"displayname": @"X" }]);
        PASS_EQUAL(first(found) ?: @"", [name objectAtIndex:1], "short names, when only one program fits");
    }
    NSArray *names = @[@[@"Player 3.0.24", @"Player 3.0.24", @"Player"], @[@"7-Pack 26.06 (x64)", @"7-Pack File Manager", @"7-Pack"],
        @[@"Note++ (64-bit x64)", @"Note++", @"Note++"], @[@"Python 3.13.17 (64-bit)", @"IDLE (Python 3.13 64-bit)", @"IDLE"],
        @[@"View 4.76 (64-bit)", @"View 64 4.76", @"View"], @[@"Sync version 1.1.29.0", @"Sync", @"Sync"],
        @[@"Area 51", @"Area 51", @"Area 51"], @[@"Term release 0.85 (64-bit)", @"Term", @"Term"]];
    for (NSArray *name in names) {
        found = look(@{ inMenu([[name objectAtIndex:1] stringByAppendingString:@".lnk"]): shortcut(@"C:\\a.exe", nil) },
                     @{ @"C:\\a.exe": @YES }, @[@{ @"displayname": [name objectAtIndex:0] }]);
        PASS_EQUAL([found nameForChoice:[[found choices] lastObject]], [name objectAtIndex:2], "a name without version");
    }
    NSArray *folders = @[@[@"Tool-1.2.3-x64", @[@"help.exe", @"tool.exe", @"bin/tool.exe"], @"tool.exe", @NO],
                         @[@"cpu-z 2.1", @[@"cpuz_x32.exe", @"cpuz_x64.exe"], @"cpuz_x32.exe", @YES],
                         @[@"Pack", @[@"unins000.exe", @"bin/run.exe"], @"bin/run.exe", @NO],
                         @[@"Pack", @[@"a.exe", @"b.exe", @"x/pack.exe"], @"a.exe", @YES]];
    for (NSArray *folder in folders) {
        NSMutableDictionary *files = [NSMutableDictionary dictionary];
        for (NSString *path in [folder objectAtIndex:1]) {
            [files setObject:@YES forKey:path];
        }
        found = [[[BTInstalledPrograms alloc] initWithFolderNamed:[folder objectAtIndex:0] programs:files] autorelease];
        PASS_EQUAL(first(found), [folder objectAtIndex:2], "the program of a folder");
        PASS([found needsAnswer] == [[folder objectAtIndex:3] boolValue], "asked only when several are at the top");
    }
    found = look(@{}, @{}, @[]);
    PASS([[found choices] count] == 0 && [found displayName] == nil, "nothing installed");
    [pool release];
    return 0;
}
