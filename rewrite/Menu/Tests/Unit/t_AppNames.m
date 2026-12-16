/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The names of programs: the name the bar reports for a window (the class
   table and the title rules, Q062b, which no old test caught) and the name
   of the added menu, from an installed bundle, a desktop entry or the
   window record (Q276 to Q279).  Files in a private directory; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBAppNames.h"

static NSString *Scratch;

static NSString *Write(NSString *relative, NSString *text)
{
    NSString *path = [Scratch stringByAppendingPathComponent:relative];
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    return path;
}

int main(void)
{
    @autoreleasepool {
        Scratch = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"t_AppNames-%d", (int)getpid()]];
        [[NSFileManager defaultManager] removeItemAtPath:Scratch error:NULL];

        START_SET("the name the bar reports (Q062b)");
        PASS_EQUAL(MBAppNameForWindow(@"gimp", nil), @"GIMP", "gimp is GIMP");
        PASS_EQUAL(MBAppNameForWindow(@"Gimp-2.10", nil), @"GIMP", "a versioned GIMP class too");
        PASS_EQUAL(MBAppNameForWindow(@"inkscape", nil), @"Inkscape", "inkscape is Inkscape");
        PASS_EQUAL(MBAppNameForWindow(@"libreoffice", nil), @"LibreOffice", "LibreOffice");
        PASS_EQUAL(MBAppNameForWindow(@"SystemPreferences", nil), @"System Preferences",
                   "the table ignores letter case");
        PASS_EQUAL(MBAppNameForWindow(@"textedit", @"Notes - Other"), @"TextEdit",
                   "a class wins over the title");
        PASS_EQUAL(MBAppNameForWindow(@"Firefox", nil), @"Firefox",
                   "other classes are the name as they are");
        PASS_EQUAL(MBAppNameForWindow(nil, @"Letter.txt - Scribble"), @"Scribble",
                   "without a class the title's part after the last dash");
        PASS_EQUAL(MBAppNameForWindow(@"", @"a - b - Scribble"), @"Scribble",
                   "the last dash counts");
        PASS_EQUAL(MBAppNameForWindow(nil, @"Untitled - GNU Image Manipulation Program"), @"GIMP",
                   "GIMP by its long title");
        PASS_EQUAL(MBAppNameForWindow(nil, @"Display - System Preferences"), @"System Preferences",
                   "System Preferences by its title");
        PASS_EQUAL(MBAppNameForWindow(nil, @"Scribble"), @"Scribble",
                   "a title without a dash is the name");
        PASS_EQUAL(MBAppNameForWindow(nil, @"Trailing - "), @"Trailing - ",
                   "a dash at the end names nothing after it, the whole title counts");
        PASS(MBAppNameForWindow(nil, nil) == nil && MBAppNameForWindow(@"", @"") == nil,
             "a window that says nothing has no name");
        END_SET("the name the bar reports (Q062b)");

        START_SET("the name of the added menu");
        {
            NSString *entries = [Scratch stringByAppendingPathComponent:@"applications"];
            NSString *bundle = [Scratch stringByAppendingPathComponent:@"Apps/Writer.app"];
            Write(@"Apps/Writer.app/Resources/Info-gnustep.plist",
                  @"{ GSX11WindowClass = \"org.example.WriterWindow\"; }");
            NSString *list = [Scratch stringByAppendingPathComponent:@"AppList"];
            NSData *listData = [NSSerializer serializePropertyList:@{@"Writer.app": bundle}];
            [listData writeToFile:list atomically:YES];
            Write(@"applications/scribble.desktop",
                  @"[Desktop Entry]\nType=Application\nName=Scribble Pad\nExec=scribble\n");

            MBAppNames *names = [[MBAppNames alloc] initWithAppListPath:list
                                                desktopEntryDirectories:@[ entries ]];
            PASS_EQUAL([names nameForRecord:@{@"class": @"org.example.WriterWindow"}], @"Writer",
                       "a bundle's window class names it by the bundle");
            PASS_EQUAL([names nameForRecord:@{@"class": @"writer"}], @"Writer",
                       "and so does the bundle's own name in any case");
            NSString *fromEntry = [names nameForRecord:@{@"class": @"scribble"}];
            PASS([fromEntry hasPrefix:@"Scribble"], "a desktop entry names its program (%s)",
                 [fromEntry UTF8String]);

            [[NSFileManager defaultManager]
                removeItemAtPath:[entries stringByAppendingPathComponent:@"scribble.desktop"]
                           error:NULL];
            PASS_EQUAL([names nameForRecord:@{@"class": @"scribble"}], @"Scribble",
                       "a removed entry is not used again: the class is the name (Q278)");

            PASS_EQUAL([names nameForRecord:@{@"class": @"org.example.Painter"}], @"Painter",
                       "a reverse domain class names the program in its last part (Q276)");
            PASS_EQUAL([names nameForRecord:@{@"class": @"notepad.exe"}], @"Notepad",
                       "a program for another system loses its .exe (Q277)");
            PASS_EQUAL(([names nameForRecord:@{@"class": @"java", @"instance": @"java",
                                                @"executable": @"/opt/tools/bin/modeler"}]),
                       @"Modeler", "a generic class gives way to the executable (Q279)");
            PASS_EQUAL(([names nameForRecord:@{@"class": @"java",
                                                @"title": @"Model - Modeler"}]),
                       @"Modeler", "and to the title's program part without one");

            MBAppNames *empty = [[MBAppNames alloc] initWithAppListPath:nil
                                                desktopEntryDirectories:nil];
            PASS_EQUAL([empty nameForRecord:@{@"class": @"Firefox"}], @"Firefox",
                       "without lists the class is the name");
            [empty release];
            [names release];
        }
        END_SET("the name of the added menu");

        [[NSFileManager defaultManager] removeItemAtPath:Scratch error:NULL];
    }
    return 0;
}
