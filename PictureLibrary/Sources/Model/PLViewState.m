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
    // A card's pictures are only looked at to choose what to import
    BOOL device = in.source == PLSourceDevice;
    BOOL searching = [[in.searchText stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceCharacterSet]] length] > 0;
    _showsEvents = in.source == PLSourceEvents && in.openEventName == nil && !in.viewing;
    _showsEventHeader = in.source == PLSourceEvents && in.openEventName != nil && !in.viewing;
    _eventHeaderTitle = _showsEventHeader ? [in.openEventName copy] : nil;

    // The status line: what is shown, else what an import is doing
    if (in.importing) {
        _statusLine = in.importTotal > 0
            ? [NSString stringWithFormat:NSLocalizedString(@"Importing %@ of %@...", nil), PLGroupedNumber(MIN(in.importDone + 1,
                                                                                         in.importTotal)),
                                         PLGroupedNumber(in.importTotal)]
            : NSLocalizedString(@"Importing...", nil);
    } else if (in.viewing) {
        _statusLine = in.photoCount > 0 ? [NSString stringWithFormat:NSLocalizedString(@"%@ of %@", nil),
                                                                     PLGroupedNumber(in.viewerIndex + 1),
                                                                     PLGroupedNumber(in.photoCount)] : @"";
    } else if (in.selectionCount > 0 && in.itemCount > 0) {
        NSString *of = _showsEvents ? PLEventCount(in.itemCount) : PLPhotoCount(in.itemCount);
        _statusLine = [NSString stringWithFormat:NSLocalizedString(@"%@ of %@ selected", nil), PLGroupedNumber(in.selectionCount), of];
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
        _emptyMessage = NSLocalizedString(@"No photos match the search.", nil);
    } else {
        switch (in.source) {
        case PLSourceTrash:
            _emptyMessage = NSLocalizedString(@"The Trash is empty.", nil);
            break;
        case PLSourceAlbum:
            _emptyMessage = NSLocalizedString(@"Drag photos here to add them to the album.", nil);
            break;
        case PLSourceSmartAlbum:
            _emptyMessage = NSLocalizedString(@"No photos match the album's rules.", nil);
            break;
        case PLSourceFolder:
            _emptyMessage = NSLocalizedString(@"Choose an album in the folder.", nil);
            break;
        case PLSourceLastImport:
            _emptyMessage = NSLocalizedString(@"Photos you import show here.", nil);
            break;
        case PLSourceLastMonths:
            _emptyMessage = NSLocalizedString(@"No photos were taken in the last 12 months.", nil);
            break;
        case PLSourceDevice:
            _emptyMessage = NSLocalizedString(@"There are no photos on this card.", nil);
            break;
        default:
            _emptyMessage = NSLocalizedString(@"Drag photos or folders here, or choose File > Import, to add them to your library.", nil);
            break;
        }
    }
    _searchPlaceholder = _showsEvents ? NSLocalizedString(@"Search Events", nil) : NSLocalizedString(@"Search Photos", nil);
    _searchEnabled = !in.viewing && in.source != PLSourceFolder && !device;
    _sizeSliderEnabled = !in.viewing && in.itemCount > 0;

    BOOL photosChosen = !_showsEvents && !device && in.selectionCount > 0;
    _hasPhotoTarget = in.viewing || photosChosen;
    _infoEnabled = _hasPhotoTarget;
    _rotateEnabled = _hasPhotoTarget && !trash && !in.cropping;
    _editEnabled = !trash && (in.viewing || (photosChosen && in.selectionCount == 1));
    _exportEnabled = _hasPhotoTarget || (_showsEvents && in.selectionCount > 0);
    _ratingEnabled = _hasPhotoTarget;
    _slideshowEnabled = in.itemCount > 0 && !in.cropping && !device;
    _newAlbumFromSelectionEnabled = _hasPhotoTarget || (_showsEvents && in.selectionCount > 0);

    switch (in.source) {
    case PLSourceAlbum:
        _deleteTitle = NSLocalizedString(@"Remove from Album", nil);
        break;
    case PLSourceTrash:
        _deleteTitle = NSLocalizedString(@"Delete Permanently", nil);
        break;
    default:
        _deleteTitle = NSLocalizedString(@"Move to Trash", nil);
        break;
    }
    _deleteEnabled = (_hasPhotoTarget || (_showsEvents && in.selectionCount > 0)) && !in.cropping
        && in.source != PLSourceFolder && !device;
    _putBackEnabled = trash && _hasPhotoTarget;
    _showsEmptyTrash = trash;
    _emptyTrashEnabled = trash && in.sourceCount > 0;
    _revertEnabled = !trash && in.photoEdited && (in.viewing || (photosChosen && in.selectionCount == 1));

    if (in.viewing) {
        _viewerTitle = [NSString stringWithFormat:NSLocalizedString(@"%@ of %@", nil), PLGroupedNumber(in.viewerIndex + 1),
                                                  PLGroupedNumber(in.photoCount)];
        _previousEnabled = in.viewerIndex > 0 && !in.cropping;
        _nextEnabled = in.viewerIndex + 1 < in.photoCount && !in.cropping;
    }
    _editToolsEnabled = in.viewing && !in.cropping && !trash;
}

@end
