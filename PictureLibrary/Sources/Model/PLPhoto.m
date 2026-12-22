/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLImageInfo.h"
#import "PLSmartRules.h"

@implementation PLPhoto

- (instancetype)init
{
    self = [super init];
    if (self) {
        _keywords = @[];
        _edits = [PLEdits edits];
        _orientation = 1;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    // A snapshot for writing on another thread: every value is immutable
    PLPhoto *p = [[PLPhoto alloc] init];
    p->_photoID = _photoID;
    p->_path = _path;
    p->_referenced = _referenced;
    p->_originalName = _originalName;
    p->_title = _title;
    p->_photoDescription = _photoDescription;
    p->_keywords = _keywords;
    p->_rating = _rating;
    p->_dateTaken = _dateTaken;
    p->_dateImported = _dateImported;
    p->_importID = _importID;
    p->_eventID = _eventID;
    p->_width = _width;
    p->_height = _height;
    p->_fileSize = _fileSize;
    p->_format = _format;
    p->_orientation = _orientation;
    p->_cameraMake = _cameraMake;
    p->_cameraModel = _cameraModel;
    p->_exposure = _exposure;
    p->_edits = _edits;
    p->_editRevision = _editRevision;
    p->_trashed = _trashed;
    p->_trashedDate = _trashedDate;
    return p;
}

- (void)setKeywords:(NSArray *)keywords
{
    // Each keyword once, trimmed, in a stable order, so comparing two
    // lists tells whether anything changed
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *clean = [NSMutableArray array];
    for (NSString *k in keywords) {
        NSString *t = [k stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([t length] > 0 && ![seen containsObject:[t lowercaseString]]) {
            [seen addObject:[t lowercaseString]];
            [clean addObject:t];
        }
    }
    _keywords = [clean sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
}

- (void)setEdits:(PLEdits *)edits
{
    _edits = edits ?: [PLEdits edits];
}

- (NSString *)displayTitle
{
    if ([_title length] > 0) {
        return _title;
    }
    NSString *name = _originalName ?: [_path lastPathComponent];
    return [name stringByDeletingPathExtension] ?: @"";
}

- (NSString *)cameraName
{
    PLImageInfo *info = [[PLImageInfo alloc] init];
    info.cameraMake = _cameraMake;
    info.cameraModel = _cameraModel;
    return [info cameraName];
}

- (NSSize)editedSize
{
    return [_edits outputSizeForSourceSize:NSMakeSize(_width, _height)];
}

- (void)takeInfo:(PLImageInfo *)info
{
    if (info == nil) {
        return;
    }
    _format = [info.format copy];
    _width = (NSInteger)[info uprightWidth];
    _height = (NSInteger)[info uprightHeight];
    _orientation = info.orientation;
    _cameraMake = [info.cameraMake copy];
    _cameraModel = [info.cameraModel copy];
    _exposure = [[info exposureSummary] copy];
    if (info.dateTaken) {
        _dateTaken = info.dateTaken;
    }
}

- (NSString *)duplicateKey
{
    long long taken = _dateTaken ? (long long)[_dateTaken timeIntervalSinceReferenceDate] : 0;
    return [NSString stringWithFormat:@"%@|%lld|%lld", [_originalName lowercaseString] ?: @"", _fileSize, taken];
}

@end

@implementation PLEvent

- (id)copyWithZone:(NSZone *)zone
{
    PLEvent *e = [[PLEvent alloc] init];
    e.eventID = _eventID;
    e.name = _name;
    e.importID = _importID;
    e.keyPhotoID = _keyPhotoID;
    return e;
}

@end

@implementation PLAlbum

- (instancetype)init
{
    self = [super init];
    if (self) {
        _photoIDs = [NSMutableArray array];
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    PLAlbum *a = [[PLAlbum alloc] init];
    a.albumID = _albumID;
    a.name = _name;
    a.kind = _kind;
    a.parentID = _parentID;
    a.position = _position;
    a.photoIDs = [_photoIDs mutableCopy];
    a.rules = [_rules copy];
    return a;
}

@end
