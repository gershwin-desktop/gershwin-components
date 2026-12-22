/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLViewState.m - what the window shows for a state: the events or
 * the photos, the status line, the message of an empty grid, what the
 * menus and buttons can do in each source, and the large view.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLViewState.h"

static PLViewInputs *inputs(PLSourceKind source)
{
  PLViewInputs *in = [[PLViewInputs new] autorelease];
  in.source = source;
  return in;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("empty library")
    PLViewState *s = [PLViewState stateWithInputs: inputs(PLSourceEvents)];
    PASS(s.showsEvents, "the events show as events");
    PASS([s.emptyMessage rangeOfString: @"Import"].location != NSNotFound, "an empty library says how to fill it");
    PASS([s.statusLine isEqual: @""], "and has nothing to count");
    PASS(!s.slideshowEnabled && !s.deleteEnabled && !s.infoEnabled && !s.sizeSliderEnabled,
         "nothing can be done yet");
    PASS_EQUAL(s.searchPlaceholder, @"Search Events", "the search looks for events");
  END_SET("empty library")

  START_SET("events")
    PLViewInputs *in = inputs(PLSourceEvents);
    in.itemCount = 12;
    in.sourceCount = 12;
    in.photoCount = 340;
    PLViewState *s = [PLViewState stateWithInputs: in];
    PASS_EQUAL(s.statusLine, @"12 events, 340 photos", "events and their photos are counted");
    PASS(s.emptyMessage == nil && s.slideshowEnabled && s.sizeSliderEnabled, "they can be shown");
    PASS(!s.infoEnabled && !s.editEnabled, "an event has no photo info");
    in.selectionCount = 2;
    s = [PLViewState stateWithInputs: in];
    PASS_EQUAL(s.statusLine, @"2 of 12 events selected", "chosen events are counted");
    PASS(s.deleteEnabled && s.exportEnabled && !s.rotateEnabled, "they can go to the Trash and be exported");
    in.openEventName = @"Jun 7, 2024";
    in.itemCount = 30;
    in.photoCount = 30;
    in.selectionCount = 0;
    in.photoBytes = 30 * 1024 * 1024;
    s = [PLViewState stateWithInputs: in];
    PASS(!s.showsEvents && s.showsEventHeader, "an open event shows its photos with a way back");
    PASS_EQUAL(s.eventHeaderTitle, @"Jun 7, 2024", "under its name");
    PASS_EQUAL(s.statusLine, @"30 photos, 30.0 MB", "photos are counted with their size");
    PASS_EQUAL(s.searchPlaceholder, @"Search Photos", "the search looks for photos");
  END_SET("events")

  START_SET("photos")
    PLViewInputs *in = inputs(PLSourcePhotos);
    in.itemCount = 3;
    in.sourceCount = 3;
    in.photoCount = 3;
    in.selectionCount = 1;
    PLViewState *s = [PLViewState stateWithInputs: in];
    PASS(s.infoEnabled && s.rotateEnabled && s.editEnabled && s.ratingEnabled && s.exportEnabled,
         "one photo chosen can be edited, rated, turned and exported");
    PASS_EQUAL(s.deleteTitle, @"Move to Trash", "deleting puts it in the Trash");
    PASS(!s.putBackEnabled && !s.showsEmptyTrash, "nothing to put back");
    in.selectionCount = 2;
    s = [PLViewState stateWithInputs: in];
    PASS(!s.editEnabled && s.rotateEnabled, "two are turned together but edited one at a time");
    PASS(!s.revertEnabled, "nothing to revert");
    in.selectionCount = 1;
    in.photoEdited = YES;
    PASS([PLViewState stateWithInputs: in].revertEnabled, "an edited photo can go back to its original");
  END_SET("photos")

  START_SET("search")
    PLViewInputs *in = inputs(PLSourcePhotos);
    in.sourceCount = 40;
    in.searchText = @"zebra";
    PLViewState *s = [PLViewState stateWithInputs: in];
    PASS_EQUAL(s.emptyMessage, @"No photos match the search.", "a search that finds nothing says so");
  END_SET("search")

  START_SET("albums and trash")
    PLViewInputs *in = inputs(PLSourceAlbum);
    PASS([[PLViewState stateWithInputs: in].emptyMessage hasPrefix: @"Drag photos here"],
         "an empty album says how to fill it");
    in.itemCount = 2;
    in.sourceCount = 2;
    in.photoCount = 2;
    in.selectionCount = 1;
    PASS_EQUAL([PLViewState stateWithInputs: in].deleteTitle, @"Remove from Album", "deleting takes out of the album");
    in = inputs(PLSourceSmartAlbum);
    PASS_EQUAL([PLViewState stateWithInputs: in].emptyMessage, @"No photos match the album's rules.",
               "an empty smart album says why");
    in = inputs(PLSourceTrash);
    PLViewState *s = [PLViewState stateWithInputs: in];
    PASS_EQUAL(s.emptyMessage, @"The Trash is empty.", "an empty Trash");
    PASS(s.showsEmptyTrash && !s.emptyTrashEnabled, "cannot be emptied");
    in.itemCount = 4;
    in.sourceCount = 4;
    in.photoCount = 4;
    in.selectionCount = 1;
    s = [PLViewState stateWithInputs: in];
    PASS(s.emptyTrashEnabled && s.putBackEnabled, "a full one can, and photos can be put back");
    PASS_EQUAL(s.deleteTitle, @"Delete Permanently", "deleting there is for good");
    PASS(!s.editEnabled && !s.rotateEnabled, "photos in the Trash are not edited");
    in = inputs(PLSourceFolder);
    s = [PLViewState stateWithInputs: in];
    PASS(!s.searchEnabled && [s.emptyMessage length] > 0, "a folder only leads to its albums");
  END_SET("albums and trash")

  START_SET("large view")
    PLViewInputs *in = inputs(PLSourcePhotos);
    in.itemCount = 5;
    in.sourceCount = 5;
    in.photoCount = 5;
    in.viewing = YES;
    in.viewerIndex = 0;
    PLViewState *s = [PLViewState stateWithInputs: in];
    PASS_EQUAL(s.viewerTitle, @"1 of 5", "which photo of how many");
    PASS(!s.previousEnabled && s.nextEnabled, "the first has no previous");
    PASS(s.editEnabled && s.editToolsEnabled && s.infoEnabled, "it can be edited");
    PASS(!s.sizeSliderEnabled && !s.searchEnabled, "the grid's size and search wait");
    in.viewerIndex = 4;
    s = [PLViewState stateWithInputs: in];
    PASS(s.previousEnabled && !s.nextEnabled, "the last has no next");
    in.cropping = YES;
    s = [PLViewState stateWithInputs: in];
    PASS(!s.previousEnabled && !s.editToolsEnabled && !s.rotateEnabled && !s.deleteEnabled,
         "while cropping, the crop comes first");
  END_SET("large view")

  START_SET("importing")
    PLViewInputs *in = inputs(PLSourceEvents);
    in.importing = YES;
    in.importDone = 4;
    in.importTotal = 1200;
    PASS_EQUAL([PLViewState stateWithInputs: in].statusLine, @"Importing 5 of 1,200...", "an import shows how far it is");
  END_SET("importing")

  START_SET("a card")
    PLViewInputs *in = inputs(PLSourceDevice);
    in.sourceName = @"EOS DIGITAL";
    PLViewState *s = [PLViewState stateWithInputs: in];
    PASS_EQUAL(s.emptyMessage, @"There are no photos on this card.", "an empty card says so");
    in.itemCount = 20;
    in.sourceCount = 20;
    in.selectionCount = 5;
    s = [PLViewState stateWithInputs: in];
    PASS(!s.searchEnabled && !s.slideshowEnabled && !s.deleteEnabled && !s.exportEnabled
         && !s.rotateEnabled && !s.infoEnabled && !s.newAlbumFromSelectionEnabled,
         "what is on a card is imported, not shown, edited or deleted");
    PASS(s.sizeSliderEnabled, "its pictures can be made larger");
    PASS(s.emptyMessage == nil, "a card with photos shows them");
  END_SET("a card")

  [arp release];
  return 0;
}
