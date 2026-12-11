/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLViewState.h"
#import "PLFormat.h"

@implementation PLViewInputs
@end

@implementation PLViewState

+ (instancetype)stateWithInputs:(PLViewInputs *)in
{
    PLViewState *s = [[self alloc] init];
    [s workOut:in];
    return s;
}

- (void)workOut:(PLViewInputs *)in
{
    BOOL trash = in.source == PLSourceTrash;
    BOOL searching = [[in.searchText stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceCharacterSet]] length] > 0;
    _showsEvents = in.source == PLSourceEvents && in.openEventName == nil && !in.viewing;
    _showsEventHeader = in.source == PLSourceEvents && in.openEventName != nil && !in.viewing;
    _eventHeaderTitle = _showsEventHeader ? [in.openEventName copy] : nil;

    // The status line: what is shown, else what an import is doing
    if (in.importing) {
        _statusLine = in.importTotal > 0
            ? [NSString stringWithFormat:@"Importing %@ of %@...", PLGroupedNumber(MIN(in.importDone + 1,
                                                                                         in.importTotal)),
                                         PLGroupedNumber(in.importTotal)]
            : @"Importing...";
    } else if (in.viewing) {
        _statusLine = in.photoCount > 0 ? [NSString stringWithFormat:@"%@ of %@",
                                                                     PLGroupedNumber(in.viewerIndex + 1),
                                                                     PLGroupedNumber(in.photoCount)] : @"";
    } else if (in.selectionCount > 0 && in.itemCount > 0) {
        NSString *of = _showsEvents ? PLEventCount(in.itemCount) : PLPhotoCount(in.itemCount);
        _statusLine = [NSString stringWithFormat:@"%@ of %@ selected", PLGroupedNumber(in.selectionCount), of];
    } else if (_showsEvents) {
        _statusLine = in.itemCount == 0 ? @"" : [NSString stringWithFormat:@"%@, %@", PLEventCount(in.itemCount),
                                                                            PLPhotoCount(in.photoCount)];
    } else if (in.photoCount > 0) {
        _statusLine = [NSString stringWithFormat:@"%@, %@", PLPhotoCount(in.photoCount),
                                                            PLByteSize(in.photoBytes)];
    } else {
        _statusLine = @"";
    }

    if (in.itemCount > 0) {
        _emptyMessage = nil;
    } else if (searching && in.sourceCount > 0) {
        _emptyMessage = @"No photos match the search.";
    } else {
        switch (in.source) {
        case PLSourceTrash:
            _emptyMessage = @"The Trash is empty.";
            break;
        case PLSourceAlbum:
            _emptyMessage = @"Drag photos here to add them to the album.";
            break;
        case PLSourceSmartAlbum:
            _emptyMessage = @"No photos match the album's rules.";
            break;
        case PLSourceFolder:
            _emptyMessage = @"Choose an album in the folder.";
            break;
        case PLSourceLastImport:
            _emptyMessage = @"Photos you import show here.";
            break;
        case PLSourceLastMonths:
            _emptyMessage = @"No photos were taken in the last 12 months.";
            break;
        default:
            _emptyMessage = @"Drag photos or folders here, or choose File > Import, to add them to your library.";
            break;
        }
    }
    _searchPlaceholder = _showsEvents ? @"Search Events" : @"Search Photos";
    _searchEnabled = !in.viewing && in.source != PLSourceFolder;
    _sizeSliderEnabled = !in.viewing && in.itemCount > 0;

    BOOL photosChosen = !_showsEvents && in.selectionCount > 0;
    _hasPhotoTarget = in.viewing || photosChosen;
    _infoEnabled = _hasPhotoTarget;
    _rotateEnabled = _hasPhotoTarget && !trash && !in.cropping;
    _editEnabled = !trash && (in.viewing || (photosChosen && in.selectionCount == 1));
    _exportEnabled = _hasPhotoTarget || (_showsEvents && in.selectionCount > 0);
    _ratingEnabled = _hasPhotoTarget;
    _slideshowEnabled = in.itemCount > 0 && !in.cropping;
    _newAlbumFromSelectionEnabled = _hasPhotoTarget || (_showsEvents && in.selectionCount > 0);

    switch (in.source) {
    case PLSourceAlbum:
        _deleteTitle = @"Remove from Album";
        break;
    case PLSourceTrash:
        _deleteTitle = @"Delete Permanently";
        break;
    default:
        _deleteTitle = @"Move to Trash";
        break;
    }
    _deleteEnabled = (_hasPhotoTarget || (_showsEvents && in.selectionCount > 0)) && !in.cropping
        && in.source != PLSourceFolder;
    _putBackEnabled = trash && _hasPhotoTarget;
    _showsEmptyTrash = trash;
    _emptyTrashEnabled = trash && in.sourceCount > 0;
    _revertEnabled = !trash && in.photoEdited && (in.viewing || (photosChosen && in.selectionCount == 1));

    if (in.viewing) {
        _viewerTitle = [NSString stringWithFormat:@"%@ of %@", PLGroupedNumber(in.viewerIndex + 1),
                                                  PLGroupedNumber(in.photoCount)];
        _previousEnabled = in.viewerIndex > 0 && !in.cropping;
        _nextEnabled = in.viewerIndex + 1 < in.photoCount && !in.cropping;
    }
    _editToolsEnabled = in.viewing && !in.cropping && !trash;
}

@end
