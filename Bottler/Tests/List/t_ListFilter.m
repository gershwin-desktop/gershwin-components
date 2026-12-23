/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ObjectTesting.h"
#import "BTListFilter.h"
#import "BTTestEntry.h"

static NSString *Names(BTListFilter *filter, NSString *text)
{
    return [[[filter entriesMatchingText:text] valueForKey:@"name"] componentsJoinedByString:@"|"];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("matching")
        BTListFilter *filter = [[[BTListFilter alloc] initWithEntries:[NSArray arrayWithObjects:
            Entry(@"VideoLAN.VLC", @"VLC media player", @"vlc", @"audio video"),
            Entry(@"Notepad++.Notepad++", @"Notepad++", @"notepad++", @"editor text"),
            Entry(@"Yworks.yEd", @"yEd Graph Editor", nil, @""),
            Entry(@"Someone.Hex", @"HxD Hexeditor", nil, @"binary"),
            Entry(@"Cafe.Player", @"Caf\u00e9 \u00c9clair", nil, @"\u6570\u636e\u5e93"),
            Entry(@"Zeta.Zoo", @"zoo 9", nil, @"EDITOR"),
            Entry(@"Zeta.Zoo.10", @"Zoo 10", nil, nil),
            Entry(@"Edit.Edit", @"Editor Classic", nil, nil), nil]] autorelease];

        PASS_EQUAL(Names(filter, @""),
                   @"Caf\u00e9 \u00c9clair|Editor Classic|HxD Hexeditor|Notepad++|VLC media player|yEd Graph Editor|zoo 9|Zoo 10",
                   "without a text everything is there, in the order of the alphabet, numbers as numbers");
        PASS([[filter entriesMatchingText:@"  \n"] count] == 8, "spaces are no text");
        PASS_EQUAL(Names(filter, @"edit"),
                   @"Editor Classic|yEd Graph Editor|HxD Hexeditor|Notepad++|zoo 9",
                   "begin of the name, begin of a word, inside of the name, tags");
        PASS_EQUAL(Names(filter, @"EDITOR graph"), @"yEd Graph Editor", "every word has to match, in any order");
        PASS_EQUAL(Names(filter, @"media  PLAYER "), @"VLC media player", "spaces and case do not matter");
        PASS_EQUAL(Names(filter, @"cafe eclair"), @"Caf\u00e9 \u00c9clair", "accents need not be typed");
        PASS_EQUAL(Names(filter, @"caf\u00c9"), @"Caf\u00e9 \u00c9clair", "and may be typed");
        PASS_EQUAL(Names(filter, @"\u6570\u636e"), @"Caf\u00e9 \u00c9clair", "tags in other scripts");
        PASS_EQUAL(Names(filter, @"videolan"), @"VLC media player", "the identifier");
        PASS_EQUAL(Names(filter, @"notepad++"), @"Notepad++", "signs are text");
        PASS_EQUAL(Names(filter, @"zeta zoo 1"), @"Zoo 10", "words may be in different places");
        PASS_EQUAL(Names(filter, @"nothing"), @"", "a text that nothing has");
        PASS_EQUAL(Names(filter, @"audio editor"), @"", "words of different programs");
    END_SET("matching")

    START_SET("size")
        NSArray *words = [@"media editor viewer player studio code manager portable backup photo" componentsSeparatedByString:@" "];
        NSMutableArray *many = [NSMutableArray array];
        for (NSUInteger i = 0; i < 17500; i++) {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            NSString *name = [NSString stringWithFormat:@"%@ %@ %lu", [words objectAtIndex:i % 10],
                [words objectAtIndex:i / 10 % 10], (unsigned long)i];
            [many addObject:Entry([NSString stringWithFormat:@"Maker%lu.Program%lu", (unsigned long)i % 900,
                (unsigned long)i], name, nil, @"utility windows cross-platform open-source productivity files")];
            [inner release];
        }
        NSDate *start = [NSDate date];
        BTListFilter *filter = [[[BTListFilter alloc] initWithEntries:many] autorelease];
        printf("preparing 17500 programs: %.0f ms\n", -1000 * [start timeIntervalSinceNow]);
        NSTimeInterval slowest = 0;
        for (NSString *text in [NSArray arrayWithObjects:@"e", @"ed", @"edi", @"editor", @"open source",
                 @"windows open files code", @"zzz", nil]) {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            start = [NSDate date];
            NSUInteger count = [[filter entriesMatchingText:text] count];
            NSTimeInterval time = -[start timeIntervalSinceNow];
            printf("\"%s\": %lu in %.1f ms\n", [text UTF8String], (unsigned long)count, time * 1000);
            slowest = MAX(slowest, time);
            [inner release];
        }
        PASS(slowest < 0.05, "a key in a list of 17,500 programs is answered within 50 ms");
    END_SET("size")

    [pool release];
    return 0;
}
