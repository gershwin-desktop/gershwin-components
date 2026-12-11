/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLLibrary.m - the library in memory: IDs, the Trash, albums and
 * folders, keywords, key photos, edits that count their revisions, what
 * is remembered as changed, and the library folder's file names.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLLibrary.h"
#import "PLLibraryFolder.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLFormat.h"

static PLPhoto *photo(NSString *name, NSTimeInterval taken)
{
  PLPhoto *p = [[PLPhoto new] autorelease];
  p.originalName = name;
  p.path = name;
  p.dateTaken = [NSDate dateWithTimeIntervalSinceReferenceDate: taken];
  p.fileSize = 1000;
  return p;
}

static NSArray *names(NSArray *photos)
{
  return [photos valueForKey: @"originalName"];
}

@interface Counter : NSObject
{
@public
  int count;
}
@end
@implementation Counter
- (void) changed: (NSNotification *)n { count++; }
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("photos")
    PLLibrary *lib = [[PLLibrary new] autorelease];
    Counter *counter = [[Counter new] autorelease];
    [[NSNotificationCenter defaultCenter] addObserver: counter selector: @selector(changed:)
                                                 name: PLLibraryDidChangeNotification object: lib];
    PLPhoto *b = photo(@"b", 200);
    PLPhoto *a = photo(@"a", 100);
    PLPhoto *c = photo(@"c", 300);
    [lib importPhotos: @[b, a, c] date: [NSDate date] split: PLEventSplitImport];
    PASS(a.photoID > 0 && b.photoID > 0 && a.photoID != b.photoID, "each photo gets its own ID");
    PASS_EQUAL(names([lib photos]), (@[@"a", @"b", @"c"]), "photos are by date taken");
    PASS(counter->count == 1, "and the change is told");
    PASS([lib photoWithID: b.photoID] == b, "found by ID");
    PASS_EQUAL([a displayTitle], @"a", "without a title, the name shows");

    [lib moveToTrash: @[b]];
    PASS_EQUAL(names([lib photos]), (@[@"a", @"c"]), "the Trash is not in the library");
    PASS_EQUAL(names([lib trashedPhotos]), @[@"b"], "but in the Trash");
    PASS(b.trashedDate != nil, "since when is known");
    [lib putBackFromTrash: @[b]];
    PASS([[lib photos] count] == 3 && [[lib trashedPhotos] count] == 0, "and can be put back");

    [lib addKeyword: @"Sea" toPhotos: @[a, b]];
    [lib addKeyword: @"sea" toPhotos: @[a]];
    PASS_EQUAL(a.keywords, @[@"Sea"], "a keyword is added once, in any case");
    [lib setKeywords: @[@"sky", @"Boat", @" ", @"sky"] ofPhoto: c];
    PASS_EQUAL(c.keywords, (@[@"Boat", @"sky"]), "keywords are trimmed, sorted and kept once");
    PASS_EQUAL([lib allKeywords], (@[@"Boat", @"Sea", @"sky"]), "every keyword in use");
    [lib removeKeyword: @"SEA" fromPhotos: @[a, b]];
    PASS([a.keywords count] == 0 && [b.keywords count] == 0, "and taken away again");

    [lib setRating: 9 ofPhotos: @[a]];
    PASS(a.rating == 5, "five stars at most");

    PLEdits *e = [[PLEdits edits] editsByRotatingClockwise: YES];
    [lib setEdits: e ofPhoto: a];
    PASS(a.editRevision == 1, "an edit counts");
    [lib setEdits: e ofPhoto: a];
    PASS(a.editRevision == 1, "the same edit again does not");
    [lib setEdits: [PLEdits edits] ofPhoto: a];
    PASS(a.editRevision == 2 && [a.edits isOriginal], "reverting is an edit too");
    [[NSNotificationCenter defaultCenter] removeObserver: counter];
  END_SET("photos")

  START_SET("events")
    PLLibrary *lib = [[PLLibrary new] autorelease];
    PLPhoto *a = photo(@"a", 100);
    PLPhoto *b = photo(@"b", 200);
    NSArray *events = [lib importPhotos: @[a, b] date: [NSDate date] split: PLEventSplitImport];
    PLEvent *e = events[0];
    PASS([lib keyPhotoOfEvent: e] == a, "an event shows its first photo");
    [lib setKeyPhoto: b ofEvent: e];
    PASS([lib keyPhotoOfEvent: e] == b, "or the one chosen");
    [lib moveToTrash: @[b]];
    PASS([lib keyPhotoOfEvent: e] == a, "but not from the Trash");
    [lib renameEvent: e to: @"Picnic"];
    PASS_EQUAL([lib eventNameOfPhoto: a], @"Picnic", "events can be renamed");
    [lib renameEvent: e to: @""];
    PASS_EQUAL(e.name, @"Picnic", "but not to nothing");
    PASS([[lib startOfEvent: e] timeIntervalSinceReferenceDate] == 100, "an event starts with its first photo");
  END_SET("events")

  START_SET("albums")
    PLLibrary *lib = [[PLLibrary new] autorelease];
    PLPhoto *a = photo(@"a", 100);
    PLPhoto *b = photo(@"b", 200);
    PLPhoto *c = photo(@"c", 300);
    [lib importPhotos: @[a, b, c] date: [NSDate date] split: PLEventSplitDay];
    PLAlbum *folder = [lib addAlbumNamed: @"Trips" kind: PLAlbumKindFolder inFolder: 0];
    PLAlbum *one = [lib addAlbumNamed: @"Coast" kind: PLAlbumKindAlbum inFolder: folder.albumID];
    PLAlbum *two = [lib addAlbumNamed: @"Hills" kind: PLAlbumKindAlbum inFolder: folder.albumID];
    PLAlbum *top = [lib addAlbumNamed: @"Family" kind: PLAlbumKindAlbum inFolder: 0];
    PASS_EQUAL([[lib albumsInFolder: 0] valueForKey: @"name"], (@[@"Trips", @"Family"]),
               "albums at the top, in the order made");
    PASS_EQUAL([[lib albumsInFolder: folder.albumID] valueForKey: @"name"], (@[@"Coast", @"Hills"]),
               "and in a folder");
    [lib addPhotos: @[c, a] toAlbum: one];
    [lib addPhotos: @[a, b] toAlbum: one];
    PASS_EQUAL(names([lib photosInAlbum: one now: nil]), (@[@"c", @"a", @"b"]),
               "an album keeps its order and each photo once");
    [lib addPhotos: @[a] toAlbum: folder];
    PASS([folder.photoIDs count] == 0, "a folder holds no photos");
    [lib moveToTrash: @[a]];
    PASS_EQUAL(names([lib photosInAlbum: one now: nil]), (@[@"c", @"b"]), "the Trash is left out");
    [lib removePhotos: @[c] fromAlbum: one];
    PASS_EQUAL(names([lib photosInAlbum: one now: nil]), @[@"b"], "photos can be taken out of an album");
    PASS([lib photoWithID: c.photoID] != nil, "and stay in the library");
    [lib addPhotos: @[b] toAlbum: top];
    [lib removePhotos: @[b]];
    PASS([[lib photosInAlbum: top now: nil] count] == 0 && [top.photoIDs count] == 0,
         "a photo deleted for good leaves its albums");
    [lib renameAlbum: top to: @"Kin"];
    PASS_EQUAL(top.name, @"Kin", "albums can be renamed");
    [lib deleteAlbum: folder];
    PASS([lib albumWithID: one.albumID] == nil && [lib albumWithID: two.albumID] == nil
         && [[lib albumsInFolder: 0] count] == 1, "a folder goes with what is in it");
  END_SET("albums")

  START_SET("changes")
    PLLibrary *lib = [[PLLibrary new] autorelease];
    PLPhoto *a = photo(@"a", 100);
    [lib importPhotos: @[a] date: [NSDate date] split: PLEventSplitDay];
    PLLibraryChanges *c = [lib takeChanges];
    PASS([c.insertedPhotos count] == 1 && [c.events count] == 1 && [c.values count] == 1,
         "an import is a new photo, a new event and the import's number");
    PASS([lib takeChanges] == nil, "taken once");
    [lib setRating: 2 ofPhotos: @[a]];
    a.title = @"changed behind its back";
    c = [lib takeChanges];
    PASS([c.updatedPhotos count] == 1 && [c.insertedPhotos count] == 0 && [c.keywordPhotoIDs count] == 0,
         "a rating changes the photo only");
    PLPhoto *copy = c.updatedPhotos[0];
    PASS(copy != a && copy.rating == 2, "as a copy");
    a.rating = 1;
    PASS(copy.rating == 2, "that later changes leave alone");
    PLAlbum *album = [lib addAlbumNamed: @"A" kind: PLAlbumKindAlbum inFolder: 0];
    [lib addPhotos: @[a] toAlbum: album];
    c = [lib takeChanges];
    PASS([c.albums count] == 1 && [c.albumMemberIDs containsObject: @(album.albumID)], "albums and their photos");
    PLPhoto *b = photo(@"b", 100);
    [lib importPhotos: @[b] date: [NSDate date] split: PLEventSplitDay];
    [lib removePhotos: @[b]];
    c = [lib takeChanges];
    PASS([c.insertedPhotos count] == 0 && [c.deletedPhotoIDs count] == 0,
         "a photo removed before it was written needs no writing");
  END_SET("changes")

  START_SET("folder")
    PLLibraryFolder *folder = [[[PLLibraryFolder alloc] initWithPath: @"/tmp/lib"] autorelease];
    PLPhoto *p = photo(@"x.jpg", 0);
    p.photoID = 1234;
    p.path = @"Originals/2024/01/02/x.jpg";
    PASS_EQUAL([folder fileOfPhoto: p], @"/tmp/lib/Originals/2024/01/02/x.jpg", "a copied photo is in the folder");
    p.path = @"/home/me/x.jpg";
    p.referenced = YES;
    PASS_EQUAL([folder fileOfPhoto: p], @"/home/me/x.jpg", "a referenced one where it was");
    p.editRevision = 3;
    PASS_EQUAL([folder thumbnailOfPhoto: p], @"/tmp/lib/Thumbnails/34/1234-3.jpg",
               "thumbnails by ID and edit");
    PASS([PLLibraryFolder isPictureFile: @"a.JPG"] && [PLLibraryFolder isPictureFile: @"b.tiff"]
         && ![PLLibraryFolder isPictureFile: @"c.txt"], "pictures by their extension");
    PASS([[folder relativePathForImportOf: @"y.png" date: [NSDate date]] hasPrefix: @"Originals/"],
         "imports go by day");
  END_SET("folder")

  START_SET("format")
    PASS_EQUAL(PLPhotoCount(1), @"1 photo", "one photo");
    PASS_EQUAL(PLPhotoCount(1234), @"1,234 photos", "many photos");
    PASS_EQUAL(PLGroupedNumber(1234567), @"1,234,567", "thousands separated");
    PASS_EQUAL(PLByteSize(2 * 1024 * 1024 + 300000), @"2.3 MB", "megabytes");
    PASS_EQUAL(PLByteSize(500), @"500 bytes", "bytes");
    PASS_EQUAL(PLPixelSize(4000, 3000), @"4000 x 3000", "pixels");
  END_SET("format")

  [arp release];
  return 0;
}
