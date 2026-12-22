/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Audiobook.h"
#import "PlayerMediaInfo.h"

// Pressing Previous Chapter this soon after a chapter began goes to the
// one before, as Previous Track does with tracks
static const NSTimeInterval kChapterRestartWindow = 3.0;

NSComparisonResult AudiobookNaturalCompare(NSString *a, NSString *b)
{
    return [a compare:b options:NSCaseInsensitiveSearch | NSNumericSearch | NSDiacriticInsensitiveSearch];
}

NSString *AudiobookLengthText(NSTimeInterval length)
{
    long minutes = (long)floor(length / 60.0);
    if (minutes >= 60) {
        return [NSString stringWithFormat:NSLocalizedString(@"%ld h %ld min", @"hours and minutes"),
                minutes / 60, minutes % 60];
    }
    if (minutes >= 1) {
        return [NSString stringWithFormat:NSLocalizedString(@"%ld min", @"minutes"), minutes];
    }
    return NSLocalizedString(@"Less than a minute", @"");
}

NSString *AudiobookRemainingText(NSTimeInterval remaining)
{
    if (!(remaining >= 1.0)) {
        return NSLocalizedString(@"Finished", @"an audiobook heard to its end");
    }
    long minutes = (long)floor(remaining / 60.0);
    if (minutes >= 60) {
        return [NSString stringWithFormat:NSLocalizedString(@"%ld h %ld min left", @""),
                minutes / 60, minutes % 60];
    }
    if (minutes >= 1) {
        return [NSString stringWithFormat:NSLocalizedString(@"%ld min left", @""), minutes];
    }
    return NSLocalizedString(@"Less than a minute left", @"");
}

static NSString *stringOrNil(id value)
{
    return [value isKindOfClass:[NSString class]] && [value length] > 0 ? value : nil;
}

// "3/12" and "3" both mean track 3
static NSInteger leadingNumber(NSString *value)
{
    if (![value isKindOfClass:[NSString class]]) {
        return 0;
    }
    return [value integerValue];
}

@implementation AudiobookChapter

@synthesize title = _title;
@synthesize path = _path;
@synthesize fileStart = _fileStart;
@synthesize duration = _duration;
@synthesize bookStart = _bookStart;

- (instancetype)initWithTitle:(NSString *)title path:(NSString *)path
                    fileStart:(NSTimeInterval)fileStart duration:(NSTimeInterval)duration
{
    self = [super init];
    if (self) {
        _title = [title copy] ?: @"";
        _path = [path copy];
        _fileStart = fileStart > 0 ? fileStart : 0;
        _duration = duration > 0 ? duration : 0;
    }
    return self;
}

- (void)dealloc
{
    [_title release];
    [_path release];
    [super dealloc];
}

- (void)setBookStart:(NSTimeInterval)start
{
    _bookStart = start;
}

- (NSDictionary *)propertyList
{
    return @{@"title": _title, @"path": _path ?: @"",
             @"start": @(_fileStart), @"duration": @(_duration)};
}

+ (instancetype)chapterWithPropertyList:(id)plist
{
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSString *path = stringOrNil([plist objectForKey:@"path"]);
    id start = [plist objectForKey:@"start"];
    id duration = [plist objectForKey:@"duration"];
    if (!path || ![start isKindOfClass:[NSNumber class]] || ![duration isKindOfClass:[NSNumber class]]) {
        return nil;
    }
    id title = [plist objectForKey:@"title"];
    return [[[self alloc] initWithTitle:[title isKindOfClass:[NSString class]] ? title : @""
                                   path:path fileStart:[start doubleValue]
                               duration:[duration doubleValue]] autorelease];
}

@end

@implementation Audiobook

@synthesize identifier = _identifier;
@synthesize title = _title;
@synthesize author = _author;
@synthesize coverPath = _coverPath;
@synthesize coverMediaPath = _coverMediaPath;
@synthesize chapters = _chapters;
@synthesize added = _added;

+ (NSArray *)audioExtensions
{
    return @[@"mp3", @"m4a", @"m4b", @"aac", @"ogg", @"oga", @"opus", @"flac", @"wav",
             @"aiff", @"aif", @"wma", @"mka", @"mp2"];
}

+ (BOOL)isAudioFile:(NSString *)path
{
    return [[self audioExtensions] containsObject:[[path pathExtension] lowercaseString]];
}

+ (NSArray *)chapterFilesInFolder:(NSString *)folder
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *relative = [NSMutableArray array];
    for (NSString *sub in [fm enumeratorAtPath:folder]) {
        BOOL isDir = NO;
        NSString *full = [folder stringByAppendingPathComponent:sub];
        if ([self isAudioFile:sub] && [fm fileExistsAtPath:full isDirectory:&isDir] && !isDir
            && ![[sub lastPathComponent] hasPrefix:@"."]) {
            [relative addObject:sub];
        }
    }
    [relative sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return AudiobookNaturalCompare(a, b);
    }];

    // Track numbers only decide when every file has one: a folder half
    // tagged is more likely named in order than numbered in order
    NSMutableArray *numbered = [NSMutableArray arrayWithCapacity:[relative count]];
    BOOL allNumbered = [relative count] > 1;
    for (NSString *sub in relative) {
        NSDictionary *tags = [[PlayerMediaInfo infoForItem:[folder stringByAppendingPathComponent:sub]] tags];
        NSInteger track = leadingNumber([tags objectForKey:@"track"]);
        if (track <= 0) {
            allNumbered = NO;
            break;
        }
        NSInteger disc = leadingNumber([tags objectForKey:@"disc"]);
        [numbered addObject:@[@(disc), @(track), sub]];
    }
    if (allNumbered) {
        [numbered sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
            NSComparisonResult r = [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
            if (r == NSOrderedSame) {
                r = [[a objectAtIndex:1] compare:[b objectAtIndex:1]];
            }
            if (r == NSOrderedSame) {
                r = AudiobookNaturalCompare([a objectAtIndex:2], [b objectAtIndex:2]);
            }
            return r;
        }];
        [relative removeAllObjects];
        for (NSArray *entry in numbered) {
            [relative addObject:[entry objectAtIndex:2]];
        }
    }

    NSMutableArray *files = [NSMutableArray arrayWithCapacity:[relative count]];
    for (NSString *sub in relative) {
        [files addObject:[folder stringByAppendingPathComponent:sub]];
    }
    return files;
}

+ (NSString *)coverFileInFolder:(NSString *)folder
{
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL];
    NSArray *pictures = @[@"jpg", @"jpeg", @"png"];
    NSArray *preferred = @[@"cover", @"folder", @"front", @"albumart", @"album", @"book"];
    NSMutableArray *images = [NSMutableArray array];
    for (NSString *name in names) {
        if ([pictures containsObject:[[name pathExtension] lowercaseString]] && ![name hasPrefix:@"."]) {
            [images addObject:name];
        }
    }
    [images sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return AudiobookNaturalCompare(a, b);
    }];
    for (NSString *wanted in preferred) {
        for (NSString *name in images) {
            if ([[[name stringByDeletingPathExtension] lowercaseString] isEqualToString:wanted]) {
                return [folder stringByAppendingPathComponent:name];
            }
        }
    }
    // A single picture of another name is the cover too; of several, none
    // can be told to be it
    return [images count] == 1 ? [folder stringByAppendingPathComponent:[images lastObject]] : nil;
}

- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title
                            author:(NSString *)author coverPath:(NSString *)coverPath
                    coverMediaPath:(NSString *)coverMediaPath chapters:(NSArray *)chapters
                             added:(NSDate *)added
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _title = [title copy] ?: @"";
        _author = [author copy] ?: @"";
        _coverPath = [coverPath copy];
        _coverMediaPath = [coverMediaPath copy];
        _chapters = [chapters copy];
        _added = [added retain] ?: [[NSDate alloc] init];
        NSTimeInterval start = 0;
        for (AudiobookChapter *chapter in _chapters) {
            [chapter setBookStart:start];
            start += [chapter duration];
        }
    }
    return self;
}

- (void)dealloc
{
    [_identifier release];
    [_title release];
    [_author release];
    [_coverPath release];
    [_coverMediaPath release];
    [_chapters release];
    [_added release];
    [super dealloc];
}

// The chapters of one file: its marks, or the whole file as one
+ (NSArray *)chaptersOfFile:(NSString *)path info:(PlayerMediaInfo *)info
                defaultTitle:(NSString *)defaultTitle
{
    NSTimeInterval length = [info duration];
    NSMutableArray *chapters = [NSMutableArray array];
    NSArray *marks = [info chapters];
    NSUInteger i;
    for (i = 0; i < [marks count]; i++) {
        NSDictionary *mark = [marks objectAtIndex:i];
        NSTimeInterval start = [[mark objectForKey:@"start"] doubleValue];
        // A mark runs until the next one, whatever its own end says, so
        // the chapters cover the file without gaps
        NSTimeInterval end = i + 1 < [marks count]
            ? [[[marks objectAtIndex:i + 1] objectForKey:@"start"] doubleValue]
            : (length > 0 ? length : [[mark objectForKey:@"end"] doubleValue]);
        if (i == 0) {
            start = 0;
        }
        NSString *title = stringOrNil([mark objectForKey:@"title"])
            ?: [NSString stringWithFormat:NSLocalizedString(@"Chapter %lu", @""), (unsigned long)i + 1];
        AudiobookChapter *chapter = [[[AudiobookChapter alloc] initWithTitle:title path:path
            fileStart:start duration:end - start] autorelease];
        [chapters addObject:chapter];
    }
    if ([chapters count] == 0) {
        AudiobookChapter *whole = [[[AudiobookChapter alloc] initWithTitle:defaultTitle path:path
            fileStart:0 duration:length] autorelease];
        [chapters addObject:whole];
    }
    return chapters;
}

+ (instancetype)audiobookWithContentsOfPath:(NSString *)path
{
    BOOL isDir = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir]) {
        return nil;
    }
    NSArray *files = isDir ? [self chapterFilesInFolder:path]
                           : ([self isAudioFile:path] ? @[path] : @[]);
    if ([files count] == 0) {
        return nil;
    }
    NSString *defaultTitle = isDir ? [path lastPathComponent]
                                   : [[path lastPathComponent] stringByDeletingPathExtension];
    // FFmpeg opens a damaged file by its extension, but finds no sound of
    // any length in it: it would only fail to play, so it is left out
    NSMutableArray *playable = [NSMutableArray arrayWithCapacity:[files count]];
    NSMutableArray *infos = [NSMutableArray arrayWithCapacity:[files count]];
    for (NSString *file in files) {
        PlayerMediaInfo *info = [PlayerMediaInfo detailedInfoForItem:file];
        if (info && [info duration] > 0 && [info sampleRate] > 0) {
            [playable addObject:file];
            [infos addObject:info];
        }
    }
    NSMutableArray *chapters = [NSMutableArray array];
    NSString *title = nil;
    NSString *author = nil;
    NSString *coverMedia = nil;
    NSUInteger i;
    for (i = 0; i < [playable count]; i++) {
        NSString *file = [playable objectAtIndex:i];
        PlayerMediaInfo *info = [infos objectAtIndex:i];
        NSDictionary *tags = [info tags];
        if ([playable count] == 1) {
            // One file is the book: its title is the book's, its chapters
            // come from its marks
            title = title ?: stringOrNil([tags objectForKey:@"album"]) ?: stringOrNil([info title]);
            [chapters addObjectsFromArray:[self chaptersOfFile:file info:info
                                                   defaultTitle:stringOrNil([info title]) ?: defaultTitle]];
        } else {
            title = title ?: stringOrNil([tags objectForKey:@"album"]);
            NSString *name = stringOrNil([info title])
                ?: [[file lastPathComponent] stringByDeletingPathExtension];
            [chapters addObject:[[[AudiobookChapter alloc] initWithTitle:name path:file fileStart:0
                                                                duration:[info duration]] autorelease]];
        }
        author = author ?: stringOrNil([info albumArtist]) ?: stringOrNil([info artist])
            ?: stringOrNil([info composer]);
        if (!coverMedia && [info artwork]) {
            coverMedia = file;
        }
    }
    if ([chapters count] == 0) {
        return nil;
    }
    NSString *cover = nil;
    if (isDir) {
        cover = [self coverFileInFolder:path];
    } else if (!coverMedia) {
        // A file's own picture is surely its cover; beside it, a picture is
        // only taken when it names itself so, since the folder may hold
        // other books with covers of their own
        cover = [self coverFileInFolder:[path stringByDeletingLastPathComponent]];
        NSString *name = [[[cover lastPathComponent] stringByDeletingPathExtension] lowercaseString];
        if (![@[@"cover", @"folder", @"front"] containsObject:name ?: @""]) {
            cover = nil;
        }
    }
    return [[[self alloc] initWithIdentifier:path title:title ?: defaultTitle author:author
                                   coverPath:cover coverMediaPath:coverMedia chapters:chapters
                                       added:nil] autorelease];
}

+ (instancetype)audiobookWithPropertyList:(NSDictionary *)plist
{
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSString *identifier = stringOrNil([plist objectForKey:@"identifier"]);
    NSArray *plists = [plist objectForKey:@"chapters"];
    if (!identifier || ![plists isKindOfClass:[NSArray class]]) {
        return nil;
    }
    NSMutableArray *chapters = [NSMutableArray array];
    for (id entry in plists) {
        AudiobookChapter *chapter = [AudiobookChapter chapterWithPropertyList:entry];
        if (chapter) {
            [chapters addObject:chapter];
        }
    }
    if ([chapters count] == 0) {
        return nil;
    }
    id added = [plist objectForKey:@"added"];
    return [[[self alloc] initWithIdentifier:identifier
                                       title:stringOrNil([plist objectForKey:@"title"])
                                      author:stringOrNil([plist objectForKey:@"author"])
                                   coverPath:stringOrNil([plist objectForKey:@"coverPath"])
                              coverMediaPath:stringOrNil([plist objectForKey:@"coverMediaPath"])
                                    chapters:chapters
                                       added:[added isKindOfClass:[NSDate class]] ? added : nil]
        autorelease];
}

- (NSDictionary *)propertyList
{
    NSMutableArray *chapters = [NSMutableArray arrayWithCapacity:[_chapters count]];
    for (AudiobookChapter *chapter in _chapters) {
        [chapters addObject:[chapter propertyList]];
    }
    NSMutableDictionary *plist = [NSMutableDictionary dictionary];
    [plist setObject:_identifier forKey:@"identifier"];
    [plist setObject:_title forKey:@"title"];
    [plist setObject:_author forKey:@"author"];
    [plist setObject:_added forKey:@"added"];
    [plist setObject:chapters forKey:@"chapters"];
    if (_coverPath) {
        [plist setObject:_coverPath forKey:@"coverPath"];
    }
    if (_coverMediaPath) {
        [plist setObject:_coverMediaPath forKey:@"coverMediaPath"];
    }
    return plist;
}

#pragma mark - Time

- (NSTimeInterval)duration
{
    AudiobookChapter *last = [_chapters lastObject];
    return [last bookStart] + [last duration];
}

- (NSArray *)files
{
    NSMutableArray *files = [NSMutableArray array];
    for (AudiobookChapter *chapter in _chapters) {
        if (![[files lastObject] isEqualToString:[chapter path]]) {
            [files addObject:[chapter path]];
        }
    }
    return files;
}

- (NSUInteger)chapterIndexAtTime:(NSTimeInterval)time
{
    NSUInteger index = 0;
    NSUInteger i;
    for (i = 1; i < [_chapters count]; i++) {
        // A hair before a start counts as there: a seek lands just short
        if ([[_chapters objectAtIndex:i] bookStart] <= time + 0.001) {
            index = i;
        }
    }
    return index;
}

- (NSUInteger)fileIndexAtTime:(NSTimeInterval)time offset:(NSTimeInterval *)offset
{
    if ([_chapters count] == 0) {
        return NSNotFound;
    }
    AudiobookChapter *chapter = [_chapters objectAtIndex:[self chapterIndexAtTime:time]];
    NSTimeInterval into = MAX(0, time - [chapter bookStart]);
    if (offset) {
        *offset = [chapter fileStart] + into;
    }
    return [[self files] indexOfObject:[chapter path]];
}

- (NSTimeInterval)bookTimeForFileIndex:(NSUInteger)index offset:(NSTimeInterval)offset
{
    NSArray *files = [self files];
    if (index >= [files count]) {
        return [self duration];
    }
    NSString *path = [files objectAtIndex:index];
    AudiobookChapter *found = nil;
    for (AudiobookChapter *chapter in _chapters) {
        if ([[chapter path] isEqualToString:path] && (found == nil || [chapter fileStart] <= offset)) {
            found = chapter;
        }
    }
    return [found bookStart] + MAX(0, offset - [found fileStart]);
}

- (NSTimeInterval)startOfChapterAtIndex:(NSUInteger)index
{
    if (index >= [_chapters count]) {
        return [self duration];
    }
    return [[_chapters objectAtIndex:index] bookStart];
}

- (NSTimeInterval)previousChapterStartFromTime:(NSTimeInterval)time
{
    NSUInteger index = [self chapterIndexAtTime:time];
    NSTimeInterval start = [self startOfChapterAtIndex:index];
    if (time - start < kChapterRestartWindow && index > 0) {
        return [self startOfChapterAtIndex:index - 1];
    }
    return start;
}

- (NSTimeInterval)nextChapterStartFromTime:(NSTimeInterval)time
{
    NSUInteger index = [self chapterIndexAtTime:time];
    if (index + 1 >= [_chapters count]) {
        return -1;
    }
    return [self startOfChapterAtIndex:index + 1];
}

@end
