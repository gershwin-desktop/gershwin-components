/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLOrganizer.m - where files belong in the music folder, which ones
 * move or are copied there, and the file work itself in a scratch
 * folder.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLOrganizer.h"
#import "SLLibrary.h"
#import "SLTrack.h"

static SLTrack *song(NSString *artist, NSString *album, NSString *name, NSInteger number, NSString *path)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.artist = artist;
  t.album = album;
  t.name = name;
  t.trackNumber = number;
  if (path != nil) {
    [t setPath: path];
  }
  return t;
}

static void touch(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [@"x" writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("where a file belongs")
    SLTrack *t = song(@"Mara Quinn", @"Blue Hour", @"Late Set", 2, nil);
    PASS_EQUAL(SLOrganizedPath(t, @"/m", @"MP3"), @"/m/Mara Quinn/Blue Hour/02 Late Set.mp3",
               "artist, album, number and name, the extension in lower case");
    t.albumArtist = @"Various";
    PASS_EQUAL(SLOrganizedPath(t, @"/m", @"mp3"), @"/m/Various/Blue Hour/02 Late Set.mp3",
               "the album artist names the folder");
    t.compilation = YES;
    PASS_EQUAL(SLOrganizedPath(t, @"/m", @"mp3"), @"/m/Compilations/Blue Hour/02 Late Set.mp3",
               "compilations share one folder");
    t = song(nil, nil, @"AC/DC Live", 0, nil);
    PASS_EQUAL(SLOrganizedPath(t, @"/m", @"ogg"), @"/m/Unknown Artist/Unknown Album/AC_DC Live.ogg",
               "missing tags are named, a slash cannot split the name, no number without one");
    t = song(@".hidden", @"Two", @"Side", 3, nil);
    t.discNumber = 2;
    t.discCount = 2;
    PASS_EQUAL(SLOrganizedPath(t, @"/m", @"flac"), @"/m/_hidden/Two/2-03 Side.flac",
               "no hidden folders, the disc before the number of a set");
    PASS_EQUAL(SLSafeFileName(@"  ", @"Fallback"), @"Fallback", "blank names fall back");
    PASS([SLSafeFileName([@"" stringByPaddingToLength: 300 withString: @"a" startingAtIndex: 0], @"x") length] <= 80,
         "long names are shortened");
  END_SET("where a file belongs")

  START_SET("inside the folder and free names")
    PASS(SLPathIsInFolder(@"/m/a/b.mp3", @"/m"), "a file deep inside");
    PASS(SLPathIsInFolder(@"/m/a/b.mp3", @"/m/"), "a folder given with a slash");
    PASS(!SLPathIsInFolder(@"/music/b.mp3", @"/m"), "a folder whose name starts the same is outside");
    PASS(!SLPathIsInFolder(@"/m", @"/m"), "the folder itself is not inside");
    NSSet *taken = [NSSet setWithObjects: @"/m/a.mp3", @"/m/a 1.mp3", nil];
    PASS_EQUAL(SLUniquePath(@"/m/a.mp3", ^BOOL(NSString *p) { return [taken containsObject: p]; }),
               @"/m/a 2.mp3", "a number is added until the name is free");
    PASS_EQUAL(SLUniquePath(@"/m/b.mp3", ^BOOL(NSString *p) { return [taken containsObject: p]; }),
               @"/m/b.mp3", "a free name is kept");
  END_SET("inside the folder and free names")

  START_SET("planning")
    NSMutableSet *files = [NSMutableSet set];
    BOOL (^exists)(NSString *) = ^BOOL(NSString *p) { return [files containsObject: p]; };
    SLTrack *placed = song(@"A", @"B", @"Song", 1, @"/m/A/B/01 Song.wav");
    SLTrack *renamed = song(@"A", @"B", @"New Name", 2, @"/m/A/B/02 Old Name.wav");
    SLTrack *outside = song(@"C", @"D", @"Far", 1, @"/elsewhere/far.wav");
    SLTrack *gone = song(@"E", @"F", @"Gone", 1, @"/m/x/gone.wav");
    SLTrack *twinA = song(@"T", @"U", @"Twin", 1, @"/m/in/twin-a.wav");
    SLTrack *twinB = song(@"T", @"U", @"Twin", 1, @"/m/in/twin-b.wav");
    [files addObjectsFromArray: [NSArray arrayWithObjects: @"/m/A/B/01 Song.wav", @"/m/A/B/02 Old Name.wav",
      @"/elsewhere/far.wav", @"/m/in/twin-a.wav", @"/m/in/twin-b.wav", nil]];
    NSArray *all = [NSArray arrayWithObjects: placed, renamed, outside, gone, twinA, twinB, nil];

    NSArray *plan = SLPlanFileMoves(all, @"/m", YES, NO, exists);
    PASS([plan count] == 3, "the renamed song and both twins move, nothing else");
    SLFileMove *m = [plan objectAtIndex: 0];
    PASS(m.track == renamed && [m.to isEqual: @"/m/A/B/02 New Name.wav"] && !m.copies,
         "a renamed song's file is moved to its new name");
    PASS_EQUAL([[plan objectAtIndex: 1] to], @"/m/T/U/01 Twin.wav", "the first twin gets the name");
    PASS_EQUAL([[plan objectAtIndex: 2] to], @"/m/T/U/01 Twin 1.wav", "the second gets a numbered one");

    plan = SLPlanFileMoves(all, @"/m", NO, YES, exists);
    PASS([plan count] == 1 && [[plan lastObject] track] == outside && [[plan lastObject] copies]
         && [[[plan lastObject] to] isEqual: @"/m/C/D/01 Far.wav"],
         "consolidating copies only the songs outside the folder");

    [files addObject: @"/m/T/U/01 Twin.wav"];
    SLTrack *numbered = song(@"T", @"U", @"Twin", 1, @"/m/T/U/01 Twin 1.wav");
    [files addObject: @"/m/T/U/01 Twin 1.wav"];
    plan = SLPlanFileMoves([NSArray arrayWithObject: numbered], @"/m", YES, NO, exists);
    PASS([plan count] == 0, "a numbered twin already in place stays put");

    outside.missing = YES;
    plan = SLPlanFileMoves(all, @"/m", NO, YES, exists);
    PASS([plan count] == 0, "songs marked missing are left alone");
  END_SET("planning")

  START_SET("moving and copying the files")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"t_SLOrganizer-%d", (int)getpid()]];
    [fm removeItemAtPath: root error: NULL];
    NSString *folder = [root stringByAppendingPathComponent: @"Music"];
    NSString *oldPath = [folder stringByAppendingPathComponent: @"Old Artist/Album/01 Song.wav"];
    NSString *outsidePath = [root stringByAppendingPathComponent: @"Downloads/far.wav"];
    touch(oldPath);
    touch([folder stringByAppendingPathComponent: @"Old Artist/Album/cover.jpg"]);
    touch(outsidePath);

    SLLibrary *library = [[SLLibrary new] autorelease];
    SLTrack *a = song(@"New Artist", @"Album", @"Song", 1, oldPath);
    SLTrack *b = song(@"C", @"D", @"Far", 1, outsidePath);
    [library addTrack: a];
    [library addTrack: b];
    NSArray *plan = SLPlanFileMoves([library tracks], folder, YES, YES,
                                    ^BOOL(NSString *p) { return [fm fileExistsAtPath: p]; });
    NSArray *done = SLPerformFileMoves(plan, folder);
    PASS([done count] == 2, "both files were handled");
    NSString *newPath = [folder stringByAppendingPathComponent: @"New Artist/Album/01 Song.wav"];
    PASS([fm fileExistsAtPath: newPath] && ![fm fileExistsAtPath: oldPath], "the file moved");
    PASS([fm fileExistsAtPath: [folder stringByAppendingPathComponent: @"New Artist/Album/cover.jpg"]],
         "the album's picture went along");
    PASS(![fm fileExistsAtPath: [folder stringByAppendingPathComponent: @"Old Artist"]],
         "the emptied folders are gone");
    PASS([fm fileExistsAtPath: outsidePath]
         && [fm fileExistsAtPath: [folder stringByAppendingPathComponent: @"C/D/01 Far.wav"]],
         "a song from outside was copied, its original kept");
    PASS(SLApplyFileMoves(library, done) == 2, "both songs point at their new files");
    PASS_EQUAL([a path], newPath, "the moved song");
    PASS([library trackWithLocation: [[NSURL fileURLWithPath: newPath] absoluteString]] == a,
         "the library finds the song by its new place");
    plan = SLPlanFileMoves([library tracks], folder, YES, YES,
                           ^BOOL(NSString *p) { return [fm fileExistsAtPath: p]; });
    PASS([plan count] == 0, "nothing more to do afterwards");

    // A file of the planned name that turned up meanwhile is not replaced
    a.name = @"Renamed";
    plan = SLPlanFileMoves([library tracks], folder, YES, NO,
                           ^BOOL(NSString *p) { return [fm fileExistsAtPath: p]; });
    touch([[plan lastObject] to]);
    PASS([SLPerformFileMoves(plan, folder) count] == 0, "a file that appeared is not overwritten");
    [fm removeItemAtPath: root error: NULL];
  END_SET("moving and copying the files")

  [arp release];
  return 0;
}
