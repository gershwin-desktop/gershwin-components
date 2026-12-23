/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ObjectTesting.h"
#import "BTListNames.h"
#import "BTTestEntry.h"

/* The names shown for programs that all have the same one. */
static NSString *Shown(NSString *name, NSArray *identifiers)
{
    NSMutableArray *entries = [NSMutableArray arrayWithObject:Entry(@"Other.Program", @"Another Program", nil, nil)];
    for (NSString *identifier in identifiers) {
        [entries addObject:Entry(identifier, name, nil, nil)];
    }
    BTListNames *names = [[[BTListNames alloc] initWithEntries:entries] autorelease];
    NSMutableArray *shown = [NSMutableArray array];
    for (BTCatalogEntry *entry in entries) {
        [shown addObject:[names nameForEntry:entry]];
    }
    return [shown componentsJoinedByString:@"|"];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("names in the list")
        PASS_EQUAL(Shown(@"Quill", (@[@"Automattic.Quill"])), @"Another Program|Quill", "a name that is there once");
        PASS_EQUAL(Shown(@"Quill", (@[@"Automattic.Quill", @"Sigma.Quill"])),
                   @"Another Program|Quill (Automattic)|Quill (Sigma)", "two makers");
        PASS_EQUAL(Shown(@"FreeCAD", (@[@"FreeCAD.FreeCAD", @"FreeCAD.FreeCAD.Weekly"])),
                   @"Another Program|FreeCAD|FreeCAD (Weekly)", "an edition of the same maker");
        PASS_EQUAL(Shown(@"Elsword", (@[@"KOG.Elsword.en", @"KOG.Elsword.es"])),
                   @"Another Program|Elsword (en)|Elsword (es)", "languages");
        PASS_EQUAL(Shown(@"ImageMagick Q8", (@[@"ImageMagick.ImageMagick.Q8", @"ImageMagick.Q8"])),
                   @"Another Program|ImageMagick Q8 (ImageMagick Q8)|ImageMagick Q8 (Q8)",
                   "parts that are no repetition of the name");
        PASS_EQUAL(Shown(@"Tool", (@[@"Me.Tool.X", @"Me.X", @"Me.Y"])),
                   @"Another Program|Tool (Tool X)|Tool (X)|Tool (Y)", "leaving out the name would make two equal");
        PASS_EQUAL(Shown(@"Tool", (@[@"Me.Tool", @"You.Tool.A", @"You.Tool.B"])),
                   @"Another Program|Tool (Me Tool)|Tool (You Tool A)|Tool (You Tool B)",
                   "two makers, one with two editions");
    END_SET("names in the list")

    START_SET("until the description is there")
        PASS_EQUAL([BTListNames hintForEntry:Entry(@"Audacity.Audacity", @"Audacity", nil, @"audio mp3")],
                   @"Audacity - audio, mp3", "maker and tags");
        PASS_EQUAL([BTListNames hintForEntry:Entry(@"Audacity.Audacity", @"Audacity", nil, nil)],
                   @"Audacity", "no tags");
        PASS_EQUAL([BTListNames hintForEntry:Entry(@"A.B", @"B", nil, @"1 2 3 4 5 6 7 8")],
                   @"A - 1, 2, 3, 4, 5, 6", "not too many tags");
        PASS_EQUAL([BTListNames hintForEntry:Entry(@"A.B", @"B", nil, @"game \u6e38\u620f")],
                   @"A - game", "tags in one script");
    END_SET("until the description is there")

    [pool release];
    return 0;
}
