/* t_Format.m - sizes in friendly units, names from any bytes, and the
 * kind of a file by its name.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "STFormat.h"
#include "STKind.h"

static NSString * const kToolDescription = @"Friendly sizes, names and kinds";

static NSString *en(uint64_t bytes)
{
    return STFormatSizeWith(bytes, @"bytes", @"byte", @".");
}

static st_kind kind(const char *name, int folder, int exec)
{
    return st_kind_for_name(name, strlen(name), folder, exec);
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    PASS_EQUAL(en(0), @"0 bytes", "nothing");
    PASS_EQUAL(en(1), @"1 byte", "one byte");
    PASS_EQUAL(en(999), @"999 bytes", "just under a kilobyte");
    PASS_EQUAL(en(1000), @"1 KB", "a kilobyte is a thousand bytes");
    PASS_EQUAL(en(1234), @"1.2 KB", "one decimal below ten");
    PASS_EQUAL(en(9950), @"10 KB", "rounding up to ten drops the decimal");
    PASS_EQUAL(en(12345), @"12 KB", "no decimal from ten up");
    PASS_EQUAL(en(999499), @"999 KB", "just under a megabyte");
    PASS_EQUAL(en(999500), @"1 MB", "rounding into the next unit");
    PASS_EQUAL(en(120ull * 1000 * 1000 * 1000), @"120 GB", "a disk's size");
    PASS_EQUAL(en(1500ull * 1000 * 1000 * 1000), @"1.5 TB", "terabytes");
    PASS_EQUAL(en(2000ull * 1000 * 1000 * 1000 * 1000), @"2 PB", "petabytes");
    PASS_EQUAL(STFormatSizeWith(1234, @"Byte", @"Byte", @","), @"1,2 KB", "the German decimal comma");
    PASS_EQUAL(STFormatSizeWith(5, @"Byte", @"Byte", @","), @"5 Byte", "German bytes");
    PASS([STFormatSize(5000000) length] > 0, "the user's language gives a size too");

    PASS_EQUAL(STNameFromBytes("Caf\xc3\xa9", 5), @"Caf\u00e9", "UTF-8 names are read as such");
    NSString *latin = STNameFromBytes("caf\xe9", 4);
    PASS(latin != nil && [latin length] == 4 && [latin characterAtIndex: 3] == 0xe9,
         "other names show one character per byte");
    PASS(STNameFromBytes("\xff\xfe", 2) != nil, "no name is lost");
    PASS_EQUAL(STPathFromBytes("/tmp/a b", 8), @"/tmp/a b", "a plain path is given as it is");

    PASS(kind("Holiday.JPG", 0, 0) == ST_KIND_PICTURES, "pictures, whatever the case");
    PASS(kind("scan.png", 0, 0) == ST_KIND_PICTURES, "PNG pictures");
    PASS(kind("song.mp3", 0, 0) == ST_KIND_MUSIC, "music");
    PASS(kind("track.flac", 0, 0) == ST_KIND_MUSIC, "lossless music");
    PASS(kind("film.mkv", 0, 0) == ST_KIND_MOVIES, "movies");
    PASS(kind("clip.MP4", 0, 0) == ST_KIND_MOVIES, "MP4 movies");
    PASS(kind("letter.pdf", 0, 0) == ST_KIND_DOCUMENTS, "PDF documents");
    PASS(kind("budget.ods", 0, 0) == ST_KIND_DOCUMENTS, "spreadsheets");
    PASS(kind("notes.txt", 0, 0) == ST_KIND_DOCUMENTS, "text");
    PASS(kind("backup.tar.gz", 0, 0) == ST_KIND_ARCHIVES, "compressed archives");
    PASS(kind("installer.iso", 0, 0) == ST_KIND_ARCHIVES, "disk images");
    PASS(kind("photos.zip", 0, 0) == ST_KIND_ARCHIVES, "zip archives");
    PASS(kind("Editor.AppImage", 0, 0) == ST_KIND_APPS, "AppImages are applications");
    PASS(kind("Mail.app", 1, 0) == ST_KIND_APPS, "application bundles are applications");
    PASS(kind("bash", 0, 1) == ST_KIND_APPS, "programs are applications");
    PASS(kind("Documents", 1, 0) == ST_KIND_OTHER, "folders are of no kind themselves");
    PASS(kind(".bashrc", 0, 0) == ST_KIND_OTHER, "hidden settings files are other");
    PASS(kind("libc.so.6", 0, 0) == ST_KIND_OTHER, "libraries are other");
    PASS(kind("weird.", 0, 0) == ST_KIND_OTHER, "a name ending in a dot");
    PASS(kind("", 0, 0) == ST_KIND_OTHER, "an empty name");

    /* folders named on the command line */
    PASS_EQUAL(STAbsolutePath(@".", @"/home/ann/Music"), @"/home/ann/Music", "\".\" is the folder it is run in");
    PASS_EQUAL(STAbsolutePath(@"Pictures/", @"/home/ann"), @"/home/ann/Pictures", "a relative name is below it");
    PASS_EQUAL(STAbsolutePath(@"a/../b", @"/x"), @"/x/b", "\"..\" goes up");
    PASS_EQUAL(STAbsolutePath(@"/srv/data/", @"/x"), @"/srv/data", "a full path is taken as it is");
    PASS_EQUAL(STTitleForFolder(@"/home/ann/Music"), @"Music", "a folder is titled by its name");
    PASS_EQUAL(STTitleForFolder(@"/"), @"System Disk", "the top folder by its disk");
    PASS_EQUAL(STTitleForFolder(@"/home"), @"Home Disk", "as is /home");

    /* names on one line, shortened in the middle */
    PASS_EQUAL(STSingleLine(@"new\nline.txt"), @"new line.txt", "a line break in a name shows as a space");
    PASS_EQUAL(STSingleLine(@"a\r\n\tb"), @"a   b", "so do returns and tabs");
    PASS_EQUAL(STSingleLine(@"plain.txt"), @"plain.txt", "a plain name stays");
    CGFloat (^chars)(NSString *) = ^CGFloat(NSString *t) {
        return (CGFloat)[t length];
    };
    PASS_EQUAL(STTruncateMiddle(@"short.txt", 20, chars), @"short.txt", "a name that fits is whole");
    NSString *cut = STTruncateMiddle(@"holiday-pictures-of-2026.jpg", 15, chars);
    PASS([cut length] <= 15 && [cut hasPrefix: @"holi"] && [cut hasSuffix: @".jpg"]
         && [cut rangeOfString: @"..."].location != NSNotFound,
         "a long one keeps its start and end (%s)", [cut UTF8String]);
    PASS([STTruncateMiddle(@"abcdef", 2, chars) length] <= 3, "even a very narrow place gets something short");

    /* dates in the language the application speaks */
    NSDate *day = [NSDate dateWithTimeIntervalSince1970: 1797940800]; /* 22 Dec 2026, 12:00 UTC */
    NSLocale *german = [[[NSLocale alloc] initWithLocaleIdentifier: @"de_DE"] autorelease];
    NSLocale *english = [[[NSLocale alloc] initWithLocaleIdentifier: @"en_US"] autorelease];
    NSString *de = STFormatDateIn(day, german);
    NSString *en = STFormatDateIn(day, english);
    PASS([de isEqual: @"22.12.2026"], "a German date reads 22.12.2026 (%s)", [de UTF8String]);
    PASS([en isEqual: @"Dec 22, 2026"], "an English one Dec 22, 2026 (%s)", [en UTF8String]);
    PASS([[STDisplayLocale(@"de", german) localeIdentifier] hasPrefix: @"de"],
         "a German user of the German application keeps the region");
    PASS([[STDisplayLocale(@"de", english) localeIdentifier] hasPrefix: @"de"],
         "an English region does not turn the German application's dates English");
    PASS([[STDisplayLocale(@"en", english) localeIdentifier] isEqual: @"en_US"], "and English stays English");

    [arp release];
    return 0;
}
