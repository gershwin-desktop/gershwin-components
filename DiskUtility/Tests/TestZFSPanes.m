/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Volumes, Snapshots and RAID tabs against the pools of the mock backend:
 * what each shows for a pool, a volume and a disk, that a rescan keeps what
 * the user chose, when the buttons work, how the pool map divides its bar and
 * that no two controls overlap in a small or a large pane. */

#import <AppKit/AppKit.h>
#import "Testing.h"

#import "DUMockStorageBackend.h"
#import "DUOperationLogView.h"
#import "DUOperationManager.h"
#import "DUPoolMapView.h"
#import "DURAIDViewController.h"
#import "DUSnapshotsViewController.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUVolumesViewController.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"
#import "GSTestPlainTheme.h"

// Private controls of the tabs, read the way the user sees them.
@interface DUVolumesViewController (TestAccess)
@property (nonatomic, strong) NSTableView *table;
@property (nonatomic, strong) DUPoolMapView *mapView;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *optionsButton;
@property (nonatomic, strong) NSButton *lockButton;
@property (nonatomic, copy) NSString *selectedIdentifier;
- (NSString *)deletionWarningForVolume:(DUZFSVolume *)volume;
@end

@interface DUSnapshotsViewController (TestAccess)
@property (nonatomic, strong) NSTableView *table;
@property (nonatomic, copy) NSArray *snapshots;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *restoreButton;
@property (nonatomic, strong) NSButton *browseButton;
- (NSString *)reasonAgainstDeleting:(NSArray *)snapshots;
- (NSString *)restoreWarningForSnapshot:(id)snapshot;
@end

@interface DURAIDViewController (TestAccess)
@property (nonatomic, strong) NSTextField *nameField;
@property (nonatomic, strong) NSPopUpButton *typePopup;
@property (nonatomic, strong) NSTextField *summaryField;
@property (nonatomic, strong) NSButton *createButton;
@property (nonatomic, strong) NSTableView *deviceTable;
@property (nonatomic, strong) NSTableView *diskTable;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *rebuildButton;
@property (nonatomic, strong) NSButton *turnButton;
@property (nonatomic, strong) NSButton *deleteButton;
@property (nonatomic, copy) NSArray *devices;
@property (nonatomic, strong) NSMutableSet *ticked;
- (void)tickDevice:(DUStorageObject *)device on:(BOOL)on;
- (void)typeChanged:(id)sender;
@end

static DUStorageObject *Find(NSArray *objects, NSString *name)
{
    for (DUStorageObject *object in objects) {
        if ([object.displayName isEqualToString:name] ||
            [object.identifier isEqualToString:name]) {
            return object;
        }
        DUStorageObject *found = Find(object.children, name);
        if (found != nil) {
            return found;
        }
    }
    return nil;
}

static void Wait(BOOL (^done)(void))
{
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done() && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop]
            runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
}

static void SelectRow(NSTableView *table, NSUInteger row)
{
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:row]
       byExtendingSelection:NO];
}

// Row whose first text column reads name, NSNotFound when none does.
static NSUInteger RowNamed(NSTableView *table, NSString *name)
{
    NSTableColumn *column = [table tableColumnWithIdentifier:@"name"];
    id source = table.dataSource;
    for (NSInteger row = 0; row < table.numberOfRows; row++) {
        NSString *value = [source tableView:table
                  objectValueForTableColumn:column row:row];
        if ([[value stringByTrimmingCharactersInSet:
                 [NSCharacterSet whitespaceCharacterSet]] hasPrefix:name]) {
            return (NSUInteger)row;
        }
    }
    return NSNotFound;
}

// "" when every visible control lies inside the pane and none covers another.
static NSString *LayoutProblem(NSView *pane, NSSize size)
{
    [pane setFrame:NSMakeRect(0, 0, size.width, size.height)];
    NSArray *views = [pane subviews];
    for (NSUInteger i = 0; i < [views count]; i++) {
        NSView *one = [views objectAtIndex:i];
        if ([one isHidden] || NSIsEmptyRect([one frame])) {
            continue;
        }
        if (!NSContainsRect([pane bounds], [one frame])) {
            return [NSString stringWithFormat:@"%@ %@ leaves the pane",
                             [one class], NSStringFromRect([one frame])];
        }
        for (NSUInteger j = i + 1; j < [views count]; j++) {
            NSView *two = [views objectAtIndex:j];
            if (![two isHidden] &&
                !NSIsEmptyRect(NSIntersectionRect([one frame], [two frame]))) {
                return [NSString stringWithFormat:@"%@ %@ covers %@ %@",
                    [one class], NSStringFromRect([one frame]),
                    [two class], NSStringFromRect([two frame])];
            }
        }
    }
    return @"";
}

static void CheckLayout(NSView *pane, const char *what)
{
    PASS_EQUAL(LayoutProblem(pane, NSMakeSize(440, 250)), @"",
               "%s fits 440 x 250", what);
    PASS_EQUAL(LayoutProblem(pane, NSMakeSize(900, 600)), @"",
               "%s fits 900 x 600", what);
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    GSTestUsePlainTheme();
    [NSApplication sharedApplication];

    DUMockStorageBackend *backend = [[DUMockStorageBackend alloc] init];
    backend.offersPools = YES;
    DUStorageManager *manager = [[DUStorageManager alloc]
        initWithBackend:backend
       operationManager:[[[DUOperationManager alloc] init] autorelease]];
    DUOperationLogView *log = [[DUOperationLogView alloc] init];
    NSError *error = nil;
    [manager refreshWithError:&error];
    NSArray *roots = manager.currentObjects;

    START_SET("Volumes tab")
    DUVolumesViewController *volumes = [[DUVolumesViewController alloc]
        initWithStorageManager:manager logView:log];
    DUStorageObject *archive = Find(roots, @"Archive");
    NEED(PASS([archive isKindOfClass:[DUZFSPool class]], "there is a pool"));
    [volumes refreshForObject:archive capabilities:archive.capabilities];
    PASS([volumes.table numberOfRows] == 5, "all volumes, nested ones too");
    NSUInteger nested = RowNamed(volumes.table, @"2024");
    PASS(nested == RowNamed(volumes.table, @"Photos") + 1,
         "a nested volume follows the one holding it");
    PASS(!volumes.removeButton.isEnabled && !volumes.optionsButton.isEnabled &&
         volumes.addButton.isEnabled, "a pool alone offers only adding");

    SelectRow(volumes.table, RowNamed(volumes.table, @"Secrets"));
    PASS(!volumes.lockButton.isHidden &&
         [volumes.lockButton.title isEqualToString:@"Unlock..."],
         "a locked volume can be unlocked");
    SelectRow(volumes.table, RowNamed(volumes.table, @"Photos"));
    PASS(volumes.lockButton.isHidden && volumes.removeButton.isEnabled &&
         volumes.optionsButton.isEnabled, "an ordinary volume has no lock");
    PASS_EQUAL(volumes.mapView.selectedIdentifier, volumes.selectedIdentifier,
               "the map shows the selected volume");
    DUZFSVolume *photos = (DUZFSVolume *)Find(roots, @"Photos");
    PASS([[volumes deletionWarningForVolume:photos]
             rangeOfString:@"(1)"].location != NSNotFound,
         "deleting names the number of nested volumes");
    NSString *chosen = [[volumes.selectedIdentifier copy] autorelease];
    [manager refreshWithError:&error];
    archive = Find(manager.currentObjects, @"Archive");
    [volumes refreshForObject:archive capabilities:archive.capabilities];
    PASS_EQUAL(volumes.selectedIdentifier, chosen,
               "a rescan keeps the selected volume");
    [volumes setControlsEnabled:NO];
    PASS(!volumes.addButton.isEnabled && !volumes.removeButton.isEnabled,
         "nothing can be changed while busy");
    [volumes setControlsEnabled:YES];

    DUStorageObject *music = Find(manager.currentObjects, @"Music");
    [volumes refreshForObject:music capabilities:music.capabilities];
    PASS_EQUAL(volumes.selectedIdentifier, music.identifier,
               "a volume in the sidebar is preselected");

    DUPoolMapView *map = volumes.mapView;
    [volumes.view setFrame:NSMakeRect(0, 0, 440, 250)];
    NSArray *segments = [map segments];
    CGFloat sum = 0;
    CGFloat least = 1000;
    for (DUPoolMapSegment *segment in segments) {
        sum += NSWidth(segment.rect);
        if (segment.identifier != nil) {
            least = MIN(least, NSWidth(segment.rect));
        }
    }
    PASS([segments count] == 6, "a block per volume and one for the free space");
    PASS(sum == NSWidth([map barRect]), "the blocks fill the bar exactly");
    PASS(least >= 6, "no volume is too narrow to click");
    CheckLayout(volumes.view, "the Volumes tab");
    END_SET("Volumes tab")

    START_SET("Snapshots tab")
    DUSnapshotsViewController *snapshots = [[DUSnapshotsViewController alloc]
        initWithStorageManager:manager logView:log];
    DUStorageObject *photos = Find(manager.currentObjects, @"Photos");
    [snapshots refreshForObject:photos capabilities:photos.capabilities];
    Wait(^{ return (BOOL)([snapshots.table numberOfRows] == 5); });
    PASS([snapshots.table numberOfRows] == 5, "the snapshots are listed");
    PASS(RowNamed(snapshots.table, @"2027-01-01") == 0, "newest first");
    PASS(!snapshots.removeButton.isEnabled && !snapshots.restoreButton.isEnabled,
         "nothing selected, nothing to delete or restore");
    SelectRow(snapshots.table, 1);
    PASS(snapshots.removeButton.isEnabled && snapshots.restoreButton.isEnabled &&
         snapshots.browseButton.isEnabled, "one snapshot can be used");
    PASS([[snapshots restoreWarningForSnapshot:[snapshots.snapshots
             objectAtIndex:1]] rangeOfString:@"(1)"].location != NSNotFound,
         "restoring says how many newer snapshots go");
    PASS([snapshots reasonAgainstDeleting:snapshots.snapshots] != nil,
         "a held snapshot says why it stays");
    [manager refreshWithError:&error];
    photos = Find(manager.currentObjects, @"Photos");
    [snapshots refreshForObject:photos capabilities:photos.capabilities];
    PASS(snapshots.table.selectedRow == 1, "a rescan keeps the selection");
    CheckLayout(snapshots.view, "the Snapshots tab");
    END_SET("Snapshots tab")

    DURAIDViewController *raid = [[DURAIDViewController alloc]
        initWithStorageManager:manager logView:log];

    START_SET("RAID tab, disks")
    [raid refreshForObject:nil capabilities:nil];
    PASS(raid.createButton.isHidden && raid.deleteButton.isHidden,
         "with nothing selected there is nothing to make or delete");
    DUStorageObject *disk = Find(manager.currentObjects, @"mock-disk-free1");
    NEED(PASS(disk != nil, "there is a free disk"));
    [raid refreshForObject:disk capabilities:disk.capabilities];
    PASS([raid.ticked containsObject:disk.identifier],
         "the selected disk is ticked");
    PASS(!raid.createButton.isEnabled, "a mirror needs a second disk");
    PASS([raid.summaryField.stringValue hasPrefix:@"1 more disk"],
         "and the pane says so");
    DUStorageObject *other = Find(manager.currentObjects, @"mock-disk-free3");
    [raid tickDevice:other on:YES];
    [raid.typePopup selectItemAtIndex:0];
    [raid typeChanged:nil];
    PASS(raid.createButton.isEnabled, "two disks make a mirror");
    PASS([raid.summaryField.stringValue rangeOfString:@"smallest"].location !=
         NSNotFound, "different sizes are mentioned");
    [raid.typePopup selectItemAtIndex:3];
    [raid typeChanged:nil];
    raid.nameField.stringValue = @"Vault";
    [manager refreshWithError:&error];
    disk = Find(manager.currentObjects, @"mock-disk-free1");
    [raid refreshForObject:disk capabilities:disk.capabilities];
    PASS_EQUAL(raid.nameField.stringValue, @"Vault", "a rescan keeps the name");
    PASS(raid.typePopup.indexOfSelectedItem == 3, "and the type");
    PASS([raid.ticked count] == 2, "and the ticks");

    DUStorageObject *internal = Find(manager.currentObjects,
                                     @"mock-disk-internal");
    DUStorageObject *data = Find(manager.currentObjects, @"mock-part-data");
    DUStorageObject *external = Find(manager.currentObjects,
                                     @"mock-disk-external");
    DUStorageObject *backup = Find(manager.currentObjects, @"mock-part-backup");
    [raid refreshForObject:external capabilities:external.capabilities];
    PASS(![raid.devices containsObject:internal] &&
         [raid.devices containsObject:data], "the system disk is not offered");
    PASS([raid.nameField.stringValue isEqualToString:@"Pool"] &&
         [raid.ticked count] == 1, "another disk starts anew");
    [raid tickDevice:backup on:YES];
    PASS(![raid.ticked containsObject:external.identifier] &&
         [raid.ticked containsObject:backup.identifier],
         "a disk and its partition exclude each other");
    CheckLayout(raid.view, "the RAID tab of a disk");
    END_SET("RAID tab, disks")

    START_SET("RAID tab, pools")
    DUStorageObject *media = Find(manager.currentObjects, @"Media");
    [raid refreshForObject:media capabilities:media.capabilities];
    PASS([raid.diskTable numberOfRows] == 4, "the set and its three disks");
    PASS(!raid.removeButton.isEnabled && !raid.rebuildButton.isEnabled &&
         !raid.turnButton.isEnabled && raid.deleteButton.isEnabled,
         "nothing selected: only the pool can be deleted");
    SelectRow(raid.diskTable, 3);
    PASS(raid.rebuildButton.isEnabled && !raid.turnButton.isEnabled &&
         !raid.removeButton.isEnabled, "a missing disk can only be rebuilt");
    SelectRow(raid.diskTable, 1);
    PASS(!raid.turnButton.isEnabled,
         "a working disk of a damaged parity set stays on");
    [manager refreshWithError:&error];
    media = Find(manager.currentObjects, @"Media");
    [raid refreshForObject:media capabilities:media.capabilities];
    PASS(raid.diskTable.selectedRow == 1, "a rescan keeps the selected disk");
    DUStorageObject *pool = Find(manager.currentObjects, @"Archive");
    [raid refreshForObject:pool capabilities:pool.capabilities];
    SelectRow(raid.diskTable, 1);
    PASS(raid.removeButton.isEnabled && raid.turnButton.isEnabled,
         "a disk of a mirror can be removed and turned off");
    CheckLayout(raid.view, "the RAID tab of a pool");
    DUStorageObject *ejected = Find(manager.currentObjects, @"Backup");
    [raid refreshForObject:ejected capabilities:ejected.capabilities];
    PASS(!raid.deleteButton.isEnabled, "an ejected pool is left alone");
    END_SET("RAID tab, pools")

    [arp release];
    return 0;
}
