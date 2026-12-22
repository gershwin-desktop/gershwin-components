/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_Audiobook.m - audiobooks: the natural order of a folder's files, track
 * numbers from the tags, the cover picture of a folder, chapters of one
 * file read with FFmpeg (an M4B and an MP3 made here with the ffmpeg
 * command, skipped without it), book time against the files and times
 * played, previous and next chapter, the time left, and the library
 * with its memory kept and read back.  Headless; everything is written
 * below a fresh temporary directory. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "Audiobook.h"
#import "AudiobookLibrary.h"
#import "PlayerResumeStore.h"
#import "PlayerMediaInfo.h"
#import "TestMedia.h"
#include <math.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *scratch;

static NSString *moveInto(NSString *folder, NSString *file, NSString *name)
{
  NSString *target = [folder stringByAppendingPathComponent: name];
  [[NSFileManager defaultManager] moveItemAtPath: file toPath: target error: NULL];
  return target;
}

static BOOL near(NSTimeInterval a, NSTimeInterval b)
{
  return fabs(a - b) < 0.1;
}

static BOOL haveFFmpeg(void)
{
  return system("command -v ffmpeg >/dev/null 2>&1") == 0;
}

/* Two minutes of tone, three chapters: 0-30 s, 30-90 s, 90-120 s */
static NSString *makeChapteredFile(NSString *name, NSString *codecArgs)
{
  NSString *meta = [scratch stringByAppendingPathComponent: @"chapters.txt"];
  NSString *text = @";FFMETADATA1\ntitle=Chaptered Novel\nartist=Ada Writer\n"
    @"[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=30000\ntitle=Opening\n"
    @"[CHAPTER]\nTIMEBASE=1/1000\nSTART=30000\nEND=90000\ntitle=Middle Part\n"
    @"[CHAPTER]\nTIMEBASE=1/1000\nSTART=90000\nEND=120000\ntitle=Ending\n";
  [text writeToFile: meta atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  NSString *out = [scratch stringByAppendingPathComponent: name];
  NSString *command = [NSString stringWithFormat:
    @"ffmpeg -nostdin -loglevel error -y -f lavfi -i sine=frequency=330:duration=120:sample_rate=22050 "
    @"-i '%@' -map 0 -map_metadata 1 -map_chapters 1 %@ '%@'", meta, codecArgs, out];
  if (system([command UTF8String]) != 0)
    {
      return nil;
    }
  return out;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  scratch = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"player-audiobook-%d", (int)getpid()]] retain];
  [fm removeItemAtPath: scratch error: NULL];
  [fm createDirectoryAtPath: scratch withIntermediateDirectories: YES attributes: nil error: NULL];

  START_SET("Natural order")
    PASS(AudiobookNaturalCompare(@"2.mp3", @"10.mp3") == NSOrderedAscending,
         "2 comes before 10");
    PASS(AudiobookNaturalCompare(@"Chapter 9.mp3", @"chapter 10.mp3") == NSOrderedAscending,
         "case does not matter, numbers in names count as numbers");
    PASS(AudiobookNaturalCompare(@"b.mp3", @"a.mp3") == NSOrderedDescending,
         "names without numbers sort by letters");
  END_SET("Natural order")

  START_SET("Time left")
    PASS_EQUAL(AudiobookRemainingText(2 * 3600 + 10 * 60 + 20), @"2 h 10 min left",
               "hours and minutes are left");
    PASS_EQUAL(AudiobookRemainingText(10 * 60 + 5), @"10 min left", "only minutes");
    PASS_EQUAL(AudiobookRemainingText(25), @"Less than a minute left", "the last seconds");
    PASS_EQUAL(AudiobookRemainingText(0), @"Finished", "nothing left");
    PASS_EQUAL(AudiobookLengthText(5 * 3600 + 3 * 60), @"5 h 3 min", "a length");
  END_SET("Time left")

  /* A folder: files named 1, 2 and 10 without tags, a cover and a text */
  NSString *plainFolder = [scratch stringByAppendingPathComponent: @"Plain Book"];
  [fm createDirectoryAtPath: plainFolder withIntermediateDirectories: YES attributes: nil error: NULL];
  moveInto(plainFolder, TestMediaWriteSilentWAV(@"ab10", 3.0), @"10.wav");
  moveInto(plainFolder, TestMediaWriteSilentWAV(@"ab2", 2.0), @"2.wav");
  moveInto(plainFolder, TestMediaWriteSilentWAV(@"ab1", 1.0), @"1.wav");
  [@"liner notes" writeToFile: [plainFolder stringByAppendingPathComponent: @"notes.txt"]
                   atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  [[NSData dataWithBytes: "\xff\xd8\xff" length: 3]
    writeToFile: [plainFolder stringByAppendingPathComponent: @"Folder.JPG"] atomically: YES];

  START_SET("A folder of files")
    NSArray *files = [Audiobook chapterFilesInFolder: plainFolder];
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *f in files)
      {
        [names addObject: [f lastPathComponent]];
      }
    PASS_EQUAL(names, (@[@"1.wav", @"2.wav", @"10.wav"]),
               "files without track numbers come in natural order");
    PASS_EQUAL([[Audiobook coverFileInFolder: plainFolder] lastPathComponent], @"Folder.JPG",
               "the folder's picture is its cover");

    Audiobook *book = [Audiobook audiobookWithContentsOfPath: plainFolder];
    PASS(book != nil, "a folder of audio files is a book");
    PASS_EQUAL([book title], @"Plain Book", "without tags the folder names the book");
    PASS_EQUAL([book author], @"", "and nobody is its author");
    PASS([[book chapters] count] == 3, "each file is a chapter");
    PASS_EQUAL([[[book chapters] objectAtIndex: 2] title], @"10", "named after its file");
    PASS(near([book duration], 6.0), "the book lasts as long as its files (%f)", [book duration]);
    PASS(near([[[book chapters] objectAtIndex: 2] bookStart], 3.0),
         "a chapter starts where the files before it end");

    NSTimeInterval offset = -1;
    NSUInteger file = [book fileIndexAtTime: 4.5 offset: &offset];
    PASS(file == 2 && near(offset, 1.5), "a book time is a file and a time in it");
    PASS(near([book bookTimeForFileIndex: 1 offset: 0.5], 1.5), "and back");
    PASS([book chapterIndexAtTime: 0] == 0 && [book chapterIndexAtTime: 2.9] == 1
         && [book chapterIndexAtTime: 99] == 2, "the chapter at a time");
    Audiobook *long3 = [Audiobook audiobookWithPropertyList: @{@"identifier": @"/books/Three",
      @"chapters": @[@{@"path": @"/books/Three/1.mp3", @"start": @0, @"duration": @600},
                     @{@"path": @"/books/Three/2.mp3", @"start": @0, @"duration": @600},
                     @{@"path": @"/books/Three/3.mp3", @"start": @0, @"duration": @600}]}];
    PASS(near([long3 previousChapterStartFromTime: 700], 600),
         "Previous Chapter goes back to the start of the chapter");
    PASS(near([long3 previousChapterStartFromTime: 601], 0),
         "or to the one before when it has just begun");
    PASS(near([long3 previousChapterStartFromTime: 1], 0), "the first chapter has none before");
    PASS(near([long3 nextChapterStartFromTime: 10], 600), "Next Chapter goes to the next one");
    PASS([long3 nextChapterStartFromTime: 1300] < 0, "but not past the last");

    Audiobook *kept = [Audiobook audiobookWithPropertyList: [book propertyList]];
    PASS_EQUAL([kept identifier], [book identifier], "a book is kept as a property list");
    PASS([[kept chapters] count] == 3 && near([kept duration], 6.0)
         && [[kept coverPath] isEqual: [book coverPath]], "with its chapters and cover");
    PASS([Audiobook audiobookWithPropertyList: @{@"title": @"x"}] == nil,
         "a property list without chapters is no book");

    NSString *empty = [scratch stringByAppendingPathComponent: @"No Audio"];
    [fm createDirectoryAtPath: empty withIntermediateDirectories: YES attributes: nil error: NULL];
    PASS([Audiobook audiobookWithContentsOfPath: empty] == nil, "a folder without audio is no book");
  END_SET("A folder of files")

  START_SET("Tags of a folder")
    NSString *tagged = [scratch stringByAppendingPathComponent: @"tagged"];
    [fm createDirectoryAtPath: tagged withIntermediateDirectories: YES attributes: nil error: NULL];
    /* The names say the opposite order of the track numbers */
    moveInto(tagged, TestMediaWriteTaggedWAV(@"tagA", 1.0, @{@"IPRT": @"2", @"INAM": @"The Return",
      @"IPRD": @"Long Journey", @"IART": @"Bea Author"}), @"a.wav");
    moveInto(tagged, TestMediaWriteTaggedWAV(@"tagB", 1.0, @{@"IPRT": @"1", @"INAM": @"Departure",
      @"IPRD": @"Long Journey", @"IART": @"Bea Author"}), @"b.wav");
    Audiobook *book = [Audiobook audiobookWithContentsOfPath: tagged];
    PASS_EQUAL([[[book chapters] objectAtIndex: 0] title], @"Departure",
               "track numbers in the tags decide the order");
    PASS_EQUAL([book title], @"Long Journey", "the album tag names the book");
    PASS_EQUAL([book author], @"Bea Author", "the artist tag its author");
  END_SET("Tags of a folder")

  START_SET("Files that cannot be played")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = [scratch stringByAppendingPathComponent: @"Damaged Book"];
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    moveInto(folder, TestMediaWriteSilentWAV(@"dm1", 1.0), @"01.wav");
    moveInto(folder, TestMediaWriteSilentWAV(@"dm3", 2.0), @"03.wav");
    /* Noise, which FFmpeg's MP3 reader opens but finds no sound in */
    NSMutableData *junk = [NSMutableData dataWithLength: 200000];
    unsigned char *bytes = [junk mutableBytes];
    NSUInteger i;
    srandom(20261222);
    for (i = 0; i < [junk length]; i++)
      {
        bytes[i] = (unsigned char)(random() & 0xff);
      }
    NSString *broken = [folder stringByAppendingPathComponent: @"02.mp3"];
    [junk writeToFile: broken atomically: YES];
    Audiobook *book = [Audiobook audiobookWithContentsOfPath: folder];
    PASS(book != nil && [[book chapters] count] == 2, "a damaged file of a folder is no chapter");
    PASS(![[book files] containsObject: broken], "and is not played");
    NSString *single = [scratch stringByAppendingPathComponent: @"Damaged.mp3"];
    [junk writeToFile: single atomically: YES];
    PASS([Audiobook audiobookWithContentsOfPath: single] == nil, "a damaged file alone is no book");
    NSString *empty = [scratch stringByAppendingPathComponent: @"Only Damage"];
    [fm createDirectoryAtPath: empty withIntermediateDirectories: YES attributes: nil error: NULL];
    [junk writeToFile: [empty stringByAppendingPathComponent: @"a.mp3"] atomically: YES];
    [junk writeToFile: [empty stringByAppendingPathComponent: @"b.ogg"] atomically: YES];
    PASS([Audiobook audiobookWithContentsOfPath: empty] == nil,
         "nor is a folder of nothing but damaged files");
  END_SET("Files that cannot be played")

  START_SET("One file with chapters")
    if (!haveFFmpeg())
      {
        SKIP("no ffmpeg command to make files with chapters")
      }
    NSString *m4b = makeChapteredFile(@"novel.m4b", @"-c:a aac -b:a 32k -f ipod");
    PASS(m4b != nil, "ffmpeg made an M4B with chapters");
    NSArray *marks = [[PlayerMediaInfo infoForItem: m4b] chapters];
    PASS([marks count] == 3, "FFmpeg reads the chapter marks");
    Audiobook *book = [Audiobook audiobookWithContentsOfPath: m4b];
    PASS_EQUAL([book title], @"Chaptered Novel", "the title tag names the book");
    PASS_EQUAL([book author], @"Ada Writer", "the artist tag its author");
    PASS([[book chapters] count] == 3, "each mark is a chapter");
    AudiobookChapter *middle = [[book chapters] objectAtIndex: 1];
    PASS_EQUAL([middle title], @"Middle Part", "with its title");
    PASS(near([middle bookStart], 30) && near([middle duration], 60),
         "its start and length");
    PASS([[book files] count] == 1, "all in one file");
    NSTimeInterval offset = 0;
    PASS([book fileIndexAtTime: 100 offset: &offset] == 0 && near(offset, 100),
         "whose times are the book's");
    PASS([book chapterIndexAtTime: 95] == 2, "the chapter at a time");

    NSString *mp3 = makeChapteredFile(@"novel.mp3", @"-c:a libmp3lame -b:a 32k -id3v2_version 3");
    if (mp3 != nil)
      {
        Audiobook *mp3Book = [Audiobook audiobookWithContentsOfPath: mp3];
        PASS([[mp3Book chapters] count] == 3
             && [[[[mp3Book chapters] lastObject] title] isEqual: @"Ending"],
             "an MP3 with chapter frames is read the same way");
      }

    NSString *single = [scratch stringByAppendingPathComponent: @"Single File Folder"];
    [fm createDirectoryAtPath: single withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm copyItemAtPath: m4b toPath: [single stringByAppendingPathComponent: @"book.m4b"] error: NULL];
    Audiobook *inFolder = [Audiobook audiobookWithContentsOfPath: single];
    PASS([[inFolder chapters] count] == 3, "a folder with one chaptered file has its chapters");

    /* Books side by side in one folder, with a cover.png there too */
    NSString *shelf = [scratch stringByAppendingPathComponent: @"Shelf"];
    [fm createDirectoryAtPath: shelf withIntermediateDirectories: YES attributes: nil error: NULL];
    NSString *art = [scratch stringByAppendingPathComponent: @"art.png"];
    NSString *withArt = [shelf stringByAppendingPathComponent: @"With Art.m4b"];
    NSString *command = [NSString stringWithFormat:
      @"ffmpeg -nostdin -loglevel error -y -f lavfi -i color=c=red:s=32x32 -frames:v 1 '%@' && "
      @"ffmpeg -nostdin -loglevel error -y -i '%@' -i '%@' -map 0:a -map 1 -c:a copy -c:v png "
      @"-disposition:v attached_pic -f ipod '%@'", art, m4b, art, withArt];
    PASS(system([command UTF8String]) == 0, "ffmpeg made an M4B with a picture");
    [fm copyItemAtPath: m4b toPath: [shelf stringByAppendingPathComponent: @"Plain.m4b"] error: NULL];
    [fm copyItemAtPath: art toPath: [shelf stringByAppendingPathComponent: @"cover.png"] error: NULL];
    Audiobook *pictured = [Audiobook audiobookWithContentsOfPath: withArt];
    PASS([pictured coverPath] == nil && [[pictured coverMediaPath] isEqual: withArt],
         "a file's own picture is its cover, not the cover.png beside it");
    Audiobook *plain = [Audiobook audiobookWithContentsOfPath:
      [shelf stringByAppendingPathComponent: @"Plain.m4b"]];
    PASS([[[plain coverPath] lastPathComponent] isEqual: @"cover.png"],
         "a file without one has the cover.png beside it");
  END_SET("One file with chapters")

  START_SET("Library")
    NSString *libraryPath = [scratch stringByAppendingPathComponent: @"Support/Audiobooks.plist"];
    NSString *storePath = [scratch stringByAppendingPathComponent: @"Support/Playback Memory.plist"];
    PlayerResumeStore *store = [[[PlayerResumeStore alloc] initWithPath: storePath] autorelease];
    AudiobookLibrary *library = [[[AudiobookLibrary alloc] initWithPath: libraryPath store: store] autorelease];
    Audiobook *book = [Audiobook audiobookWithContentsOfPath: plainFolder];
    PASS([library addBook: book], "a book is added");
    PASS(![library addBook: [Audiobook audiobookWithContentsOfPath: plainFolder]]
         && [[library books] count] == 1, "the same folder again replaces it");
    PASS_EQUAL([library progressTextOfBook: book], @"Less than a minute", "a new book shows its length");
    [library setPosition: 3.0 ofBook: book];
    [library setSpeed: 2.0f ofBook: book];
    PASS(near([library progressOfBook: book], 0.5), "progress is the part heard");
    PASS(near([library remainingTimeOfBook: book], 1.5), "the time left counts the speed");
    PASS(near([library resumePositionOfBook: book], 3.0), "resuming at once goes on there");
    PASS([library save], "the library is written");
    [fm removeItemAtPath: libraryPath error: NULL];
    [library setPosition: 4.0 ofBook: book];
    PASS([library save] && ![fm fileExistsAtPath: libraryPath],
         "the list is not written again when only a place changed");
    [library addBook: [Audiobook audiobookWithContentsOfPath: plainFolder]];
    PASS([library save] && [fm fileExistsAtPath: libraryPath], "but when a book was added");
    [library setPosition: 3.0 ofBook: book];
    PASS([library save], "the place is written");

    PlayerResumeStore *store2 = [[[PlayerResumeStore alloc] initWithPath: storePath] autorelease];
    AudiobookLibrary *again = [[[AudiobookLibrary alloc] initWithPath: libraryPath store: store2] autorelease];
    Audiobook *read = [again bookWithIdentifier: [book identifier]];
    PASS(read != nil && [[read chapters] count] == 3, "and read back with its chapters");
    PASS(near([again positionOfBook: read], 3.0) && [again speedOfBook: read] == 2.0f,
         "with its position and speed");
    [again removeBook: read];
    PASS([[again books] count] == 0 && ![store2 hasPositionForKey: [book identifier]],
         "a removed book is forgotten with its memory");
  END_SET("Library")

  [fm removeItemAtPath: scratch error: NULL];
  [arp release];
  return 0;
}
