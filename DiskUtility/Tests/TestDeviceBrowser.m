/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Every rescan of the disks hands the sidebar a fresh tree with the same
 * identifiers. A volume sits two levels deep (disk > partition > volume),
 * so it is only on screen while its partition is expanded. The reload used
 * to restore expansion for the disks only: the selected volume then had no
 * row, -rowForItem: answered -1, and NSIndexSet raised an NSRangeException
 * out of the topology notification on every rescan, leaving the sidebar
 * showing a selection the app no longer tracked. */

#import <AppKit/AppKit.h>
#import "Testing.h"

#import "DUDeviceBrowserController.h"
#import "DUMockStorageBackend.h"
#import "DUOperationManager.h"
#import "DUPartition.h"
#import "DUParsing.h"
#import "DUStorageDevice.h"
#import "DUStorageManager.h"
#import "DUStorageVolume.h"
#import "DUDeviceCell.h"
#import "DUDeviceOutlineView.h"
#import "DUNotifications.h"
#import "DUVerifyOperation.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"
#import "DUZFSAction.h"
#import "DUEraseViewController.h"
#import "DUFirstAidViewController.h"
#import "DUInformationController.h"
#import "DUOperationController.h"
#import "DUOperationLogView.h"
#import "DURestoreViewController.h"
#import "GSTestPlainTheme.h"

@interface DUDeviceBrowserController (TestAccess)
@property (nonatomic, strong) NSOutlineView *outlineView;
@end

@interface DUEraseViewController (TestAccess)
@property (nonatomic, strong) NSTextField *nameField;
@property (nonatomic, strong) NSPopUpButton *formatPopup;
- (NSString *)labelOfObject:(DUStorageObject *)object;
@end

@interface DUFirstAidViewController (TestAccess)
@property (nonatomic, strong) NSScrollView *adviceScroll;
@property (nonatomic, strong) NSTextView *adviceText;
@property (nonatomic, strong) NSTextField *instructions;
@property (nonatomic, strong) NSButton *verifyDiskButton;
@property (nonatomic, strong) NSButton *repairPermissionsButton;
@end

@interface DUInformationController (TestAccess)
- (void)setObject:(DUStorageObject *)object;
@property (nonatomic, strong, readonly) NSView *view;
@end

@interface DURestoreViewController (TestAccess)
@property (nonatomic, strong) DUStorageObject *resolvedSource;
@property (nonatomic, strong) DUStorageObject *resolvedDestination;
@property (nonatomic, strong) NSButton *restoreButton;
- (BOOL)canOffer:(DUStorageObject *)object asDestination:(BOOL)forDestination;
- (NSString *)problemWithSource:(DUStorageObject *)source
                    destination:(DUStorageObject *)destination;
@end

static NSString *TabNames(DUOperationController *controller)
{
    return [[[controller.tabView tabViewItems] valueForKey:@"identifier"]
        componentsJoinedByString:@","];
}

static NSArray *LabelTexts(NSView *view)
{
    NSMutableArray *texts = [NSMutableArray array];
    for (NSView *sub in [view subviews]) {
        if ([sub isKindOfClass:[NSTextField class]]) {
            [texts addObject:[(NSTextField *)sub stringValue]];
        }
    }
    return texts;
}

// Serves a tree the test swaps out, the way discovery replaces the snapshot.
@interface TestTreeManager : DUStorageManager
@property (nonatomic, copy) NSArray *tree;
@end

@implementation TestTreeManager
- (NSArray *)currentObjects
{
    return self.tree;
}
@end

@interface FilerStandIn : NSObject
@property (nonatomic, copy) NSString *path;
@end

@implementation FilerStandIn
- (BOOL)openFile:(NSString *)path
    withApplication:(NSString *)application
      andDeactivate:(BOOL)deactivate
{
    self.path = path;
    return YES;
}
@end

// The user's stick as discovery builds it; every call returns new objects.
static NSArray *FreshTree(void)
{
    DUStorageDevice *disk =
        [[[DUStorageDevice alloc] initWithIdentifier:@"linux-disk-sdb"]
            autorelease];
    disk.displayName = @"DataTraveler 3.0 (14.4 GB)";
    DUPartition *partition =
        [[[DUPartition alloc] initWithIdentifier:@"linux-part-sdb1"]
            autorelease];
    partition.displayName = @"DATATRAVELE (14.4 GB)";
    DUStorageVolume *volume =
        [[[DUStorageVolume alloc] initWithIdentifier:@"linux-vol-sdb1"]
            autorelease];
    volume.displayName = @"DATATRAVELE (14.4 GB)";
    partition.volume = volume;
    [partition addChild:volume];
    [disk addChild:partition];

    DUStorageDevice *other =
        [[[DUStorageDevice alloc] initWithIdentifier:@"linux-disk-sda"]
            autorelease];
    other.displayName = @"TOSHIBA (465.8 GB)";
    return @[ other, disk ];
}

// The cell as the list draws the row: content first, then the delegate's say.
static DUDeviceCell *CellAtRow(NSOutlineView *outline, NSInteger row)
{
    NSTableColumn *column = [[outline tableColumns] objectAtIndex:0];
    id item = [outline itemAtRow:row];
    DUDeviceCell *cell = (DUDeviceCell *)
        [outline preparedCellAtColumn:0 row:row];
    [cell setObjectValue:[[outline dataSource] outlineView:outline
                                 objectValueForTableColumn:column
                                                    byItem:item]];
    [(id<NSOutlineViewDelegate>)[outline delegate] outlineView:outline
                                               willDisplayCell:cell
                                                forTableColumn:column
                                                          item:item];
    return cell;
}

static NSString *RowTitles(NSOutlineView *outline)
{
    NSMutableArray *titles = [NSMutableArray array];
    for (NSInteger row = 0; row < [outline numberOfRows]; row++) {
        [titles addObject:[CellAtRow(outline, row) stringValue]];
    }
    return [titles componentsJoinedByString:@","];
}

static DUDeviceCell *CellFor(NSOutlineView *outline, DUStorageObject *item)
{
    return CellAtRow(outline, [outline rowForItem:item]);
}

// A healthy pool with a mounted and a locked volume, and a broken pool.
static NSArray *PoolTree(void)
{
    DUZFSPool *tank =
        [[[DUZFSPool alloc] initWithIdentifier:@"zfs-pool-tank"] autorelease];
    tank.displayName = @"tank";
    tank.poolName = @"tank";
    tank.imported = YES;
    tank.health = DUZFSHealthOnline;
    DUZFSVolume *photos =
        [[[DUZFSVolume alloc] initWithIdentifier:@"zfs-tank/Photos"]
            autorelease];
    photos.displayName = @"Photos";
    photos.mounted = YES;
    DUZFSVolume *secret =
        [[[DUZFSVolume alloc] initWithIdentifier:@"zfs-tank/Secret"]
            autorelease];
    secret.displayName = @"Secret";
    secret.encrypted = YES;
    secret.locked = YES;
    secret.usesPassword = YES;
    [tank addChild:photos];
    [tank addChild:secret];

    DUZFSPool *bad =
        [[[DUZFSPool alloc] initWithIdentifier:@"zfs-pool-bad"] autorelease];
    bad.displayName = @"bad";
    bad.imported = YES;
    bad.health = DUZFSHealthDegraded;
    return @[ tank, bad ];
}

// A disk with a pool on its second partition. The volume has the name the
// pool has, unless it gets another one.
static NSArray *NestedTree(BOOL imported, NSString *volumeName)
{
    DUStorageDevice *disk =
        [[[DUStorageDevice alloc] initWithIdentifier:@"disk"] autorelease];
    disk.displayName = @"KINGSTON";
    DUPartition *boot =
        [[[DUPartition alloc] initWithIdentifier:@"part1"] autorelease];
    boot.displayName = @"EFISYS";
    DUPartition *part =
        [[[DUPartition alloc] initWithIdentifier:@"part2"] autorelease];
    part.displayName = @"Pool \"isos\" (2.0 GB)";
    part.sizeBytes = 2ULL << 30;
    [disk addChild:boot];
    [disk addChild:part];

    DUZFSPool *pool =
        [[[DUZFSPool alloc] initWithIdentifier:@"zfs-pool-isos"] autorelease];
    pool.displayName = @"isos";
    pool.poolName = @"isos";
    pool.imported = imported;
    pool.health = DUZFSHealthOnline;
    pool.capacityBytes = (2ULL << 30) - (200ULL << 20);
    DUZFSDisk *leaf = [[[DUZFSDisk alloc] init] autorelease];
    leaf.devicePath = @"/dev/sdb2";
    leaf.kind = @"disk";
    pool.disks = @[ leaf ];
    part.pool = pool;
    if (imported) {
        DUZFSVolume *volume =
            [[[DUZFSVolume alloc] initWithIdentifier:@"vol"] autorelease];
        volume.displayName = volumeName;
        volume.mounted = YES;
        [pool addChild:volume];
    }
    return @[ disk, pool ];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    GSTestUsePlainTheme();
    [NSApplication sharedApplication];

    TestTreeManager *manager = [[TestTreeManager alloc]
        initWithBackend:[[[DUMockStorageBackend alloc] init] autorelease]
       operationManager:[[[DUOperationManager alloc] init] autorelease]];
    manager.tree = FreshTree();
    DUDeviceBrowserController *browser =
        [[DUDeviceBrowserController alloc] initWithStorageManager:manager];
    [browser reloadWithPreferredSelection:nil];

    START_SET("Volume selection survives a rescan")
        NSOutlineView *outline = browser.outlineView;
        DUStorageObject *disk = manager.tree[1];
        DUStorageObject *partition = disk.children[0];
        DUStorageObject *volume = partition.children[0];
        [outline expandItem:disk];
        [outline expandItem:partition];
        [outline selectRowIndexes:
                     [NSIndexSet indexSetWithIndex:[outline rowForItem:volume]]
             byExtendingSelection:NO];
        PASS_EQUAL(browser.selectedObject.identifier, @"linux-vol-sdb1",
                   "the volume is selected before the rescan");

        manager.tree = FreshTree();
        BOOL raised = NO;
        NS_DURING
            [browser reloadWithPreferredSelection:@"linux-vol-sdb1"];
        NS_HANDLER
            raised = YES;
        NS_ENDHANDLER
        PASS(!raised, "reloading a fresh tree raises no exception");
        PASS_EQUAL(browser.selectedObject.identifier, @"linux-vol-sdb1",
                   "the volume is still selected after the rescan");
        DUStorageObject *freshVolume =
            [[manager.tree[1] children][0] children][0];
        PASS(browser.selectedObject == freshVolume,
             "the selection is the fresh volume, not the stale one");
        PASS([outline isItemExpanded:manager.tree[1]],
             "the disk stays expanded");
    END_SET("Volume selection survives a rescan")

    START_SET("A partition and its volume have one row")
        NSOutlineView *outline = browser.outlineView;
        NSArray *tree = FreshTree();
        DUPartition *partition = [tree[1] children][0];
        manager.tree = tree;
        [browser reloadWithPreferredSelection:@"linux-part-sdb1"];
        PASS([outline rowForItem:partition] < 0 &&
             [outline parentForItem:partition.volume] == tree[1],
             "the volume stands in the disk, in the place of its partition");
        PASS(browser.selectedObject == partition.volume,
             "asking for the partition selects it");

        // As during an erase: the file system is gone for a while.
        tree = FreshTree();
        partition = [tree[1] children][0];
        [partition removeChild:partition.volume];
        partition.volume = nil;
        manager.tree = tree;
        [browser reloadWithPreferredSelection:@"linux-vol-sdb1"];
        PASS(browser.selectedObject == partition,
             "without a volume the partition is the row, and is selected");

        tree = FreshTree();
        partition = [tree[1] children][0];
        manager.tree = tree;
        [browser reloadWithPreferredSelection:@"linux-part-sdb1"];
        PASS(browser.selectedObject == partition.volume,
             "and the new volume afterwards");
    END_SET("A partition and its volume have one row")

    START_SET("A deep selection is revealed even when collapsed")
        NSOutlineView *outline = browser.outlineView;
        [outline collapseItem:manager.tree[1] collapseChildren:YES];
        manager.tree = FreshTree();
        BOOL raised = NO;
        NS_DURING
            [browser reloadWithPreferredSelection:@"linux-vol-sdb1"];
        NS_HANDLER
            raised = YES;
        NS_ENDHANDLER
        PASS(!raised, "selecting a hidden volume raises no exception");
        PASS_EQUAL(browser.selectedObject.identifier, @"linux-vol-sdb1",
                   "the hidden volume is revealed and selected");
    END_SET("A deep selection is revealed even when collapsed")

    START_SET("Rows of a pool")
        // Uninstalled, the icons are found from the project's directory.
        NSString *project = [[NSBundle mainBundle] executablePath];
        for (int up = 0; up < 4; up++) {
            project = [project stringByDeletingLastPathComponent];
        }
        [[NSFileManager defaultManager] changeCurrentDirectoryPath:project];
        manager.tree = PoolTree();
        [browser reloadWithPreferredSelection:@"zfs-pool-tank"];
        NSOutlineView *outline = browser.outlineView;
        PASS_EQUAL(RowTitles(outline), @"tank,Photos,Secret (Locked),bad",
                   "a pool is open when first shown, in discovery order");
        DUStorageObject *tank = manager.tree[0];
        DUStorageObject *photos = tank.children[0];
        DUStorageObject *secret = tank.children[1];
        PASS([[CellFor(outline, photos) textColor]
                 isEqual:[NSColor controlTextColor]],
             "a mounted volume is drawn normally");
        PASS([[CellFor(outline, secret) textColor]
                 isEqual:[NSColor disabledControlTextColor]],
             "a volume that is not mounted is gray");
        PASS([[CellFor(outline, manager.tree[1]) textColor]
                 isEqual:[NSColor redColor]],
             "a pool that needs attention is red");

        PASS([CellFor(outline, tank) icon] != nil &&
                 [CellFor(outline, photos) icon] != nil &&
                 [CellFor(outline, tank) icon] !=
                     [CellFor(outline, photos) icon],
             "pools and volumes have an icon each");

        [outline collapseItem:tank];
        manager.tree = PoolTree();
        [browser reloadWithPreferredSelection:@"zfs-pool-tank"];
        PASS_EQUAL(RowTitles(outline), @"tank,bad",
                   "a pool the user closed stays closed");

        browser.showOnlyVolumes = YES;
        [browser reloadWithPreferredSelection:nil];
        PASS_EQUAL(RowTitles(outline), @"Photos,Secret (Locked)",
                   "Show Only Volumes lists the volumes alone");
        browser.showOnlyVolumes = NO;
        [browser reloadWithPreferredSelection:nil];
        PASS_EQUAL(RowTitles(outline), @"tank,Photos,Secret (Locked),bad",
                   "and all devices come back");
    END_SET("Rows of a pool")

    START_SET("A pool on one disk has one row")
        NSOutlineView *outline = browser.outlineView;
        manager.tree = NestedTree(YES, @"isos");
        [browser reloadWithPreferredSelection:@"zfs-pool-isos"];
        PASS_EQUAL(RowTitles(outline), @"KINGSTON,EFISYS,Pool (2.0 GB),isos",
                   "inside its disk, and the name is there once");
        PASS_EQUAL(browser.selectedObject.identifier, @"zfs-pool-isos",
                   "the pool can be selected there");

        manager.tree = NestedTree(NO, nil);
        [browser reloadWithPreferredSelection:@"zfs-pool-isos"];
        PASS_EQUAL(RowTitles(outline),
                   @"KINGSTON,EFISYS,Pool \"isos\" (2.0 GB)",
                   "after Eject its partition is the row");
        PASS_EQUAL(browser.selectedObject.identifier, @"part2",
                   "which stays selected");

        manager.tree = NestedTree(YES, @"Movies");
        [browser reloadWithPreferredSelection:@"part2"];
        PASS_EQUAL(RowTitles(outline), @"KINGSTON,EFISYS,isos,Movies",
                   "a pool with volumes of other names keeps its name");
        PASS_EQUAL(browser.selectedObject.identifier, @"zfs-pool-isos",
                   "and is selected after Mount");

        [outline collapseItem:manager.tree[0]];
        manager.tree = NestedTree(YES, @"Movies");
        [browser reloadWithPreferredSelection:@"vol"];
        PASS_EQUAL(browser.selectedObject.identifier, @"vol",
                   "a volume in a closed disk is revealed");

        NSArray *two = NestedTree(YES, @"isos");
        [(DUStorageObject *)[two[0] children][0] setPool:two[1]];
        DUZFSDisk *second = [[[DUZFSDisk alloc] init] autorelease];
        second.devicePath = @"/dev/sdb1";
        second.kind = @"disk";
        [(DUZFSPool *)two[1] setDisks:
            [[two[1] disks] arrayByAddingObject:second]];
        manager.tree = two;
        [browser reloadWithPreferredSelection:nil];
        PASS([outline levelForItem:two[1]] == 0,
             "a pool on several disks stands beside them");

        NSArray *whole = NestedTree(YES, @"isos");
        [(DUStorageObject *)whole[0] setPool:whole[1]];
        manager.tree = whole;
        [browser reloadWithPreferredSelection:nil];
        PASS([outline levelForItem:whole[1]] == 1 &&
             [outline rowForItem:[whole[0] children][1]] < 0 &&
             [outline parentForItem:whole[1]] == whole[0],
             "one that was given a whole disk is in there once");
        [(DUStorageObject *)[whole[0] children][1] setPool:nil];
        [browser reloadWithPreferredSelection:nil];
        PASS([outline parentForItem:whole[1]] == whole[0],
             "also where the disk has no partition for it");
    END_SET("A pool on one disk has one row")

    START_SET("Context menu")
        manager.tree = PoolTree();
        browser.showOnlyVolumes = YES;
        [browser reloadWithPreferredSelection:nil];
        DUDeviceOutlineView *outline = (DUDeviceOutlineView *)browser.outlineView;
        DUZFSVolume *secret = [outline itemAtRow:1];
        secret.capabilities.canMount = NO;
        NSRect rowRect = [outline rectOfRow:1];
        NSPoint point = [outline convertPoint:NSMakePoint(NSMidX(rowRect),
                                                          NSMidY(rowRect))
                                       toView:nil];
        NSEvent *event = [NSEvent mouseEventWithType:NSRightMouseDown
                                            location:point
                                       modifierFlags:0
                                           timestamp:0
                                        windowNumber:0
                                             context:nil
                                         eventNumber:0
                                          clickCount:1
                                            pressure:0];
        NSMenu *menu = [outline menuForEvent:event];
        NSArray *titles = [[menu itemArray] valueForKey:@"title"];
        PASS([titles containsObject:@"Unlock..."],
             "a locked volume offers to be unlocked");
        PASS(![titles containsObject:@"Lock"], "and not to be locked");
        PASS([titles containsObject:@"Take Snapshot..."],
             "a ZFS volume offers a snapshot");
        PASS([titles containsObject:@"Get Information"],
             "and information");
        browser.showOnlyVolumes = NO;
    END_SET("Context menu")

    DUMockStorageBackend *zfsBackend =
        [[[DUMockStorageBackend alloc] init] autorelease];
    zfsBackend.offersPools = YES;
    DUStorageManager *zfsManager = [[[DUStorageManager alloc]
        initWithBackend:zfsBackend
       operationManager:[[[DUOperationManager alloc] init] autorelease]]
        autorelease];
    NSArray *pools = PoolTree();
    DUZFSPool *tank = pools[0];
    DUZFSVolume *photos = (DUZFSVolume *)tank.children[0];
    DUZFSVolume *secret = (DUZFSVolume *)tank.children[1];
    DUStorageDevice *plain =
        [[[DUStorageDevice alloc] initWithIdentifier:@"disk-plain"]
            autorelease];
    plain.capabilities = [DUStorageCapabilities capabilitiesWithAll:YES];
    tank.capabilities = [DUStorageCapabilities capabilitiesWithAll:NO];
    tank.capabilities.canVerify = YES;
    tank.capabilities.canRepair = YES;
    photos.capabilities = [DUStorageCapabilities capabilitiesWithAll:YES];

    START_SET("Tabs follow the selection")
        DUOperationController *ops = [[[DUOperationController alloc]
            initWithStorageManager:zfsManager] autorelease];
        [ops refreshForObject:plain capabilities:plain.capabilities];
        PASS_EQUAL(TabNames(ops),
                   @"firstaid,erase,partition,raid,restore", "a disk");
        [ops selectTabWithIdentifier:DUTabRestore];
        [ops refreshForObject:photos capabilities:photos.capabilities];
        PASS_EQUAL(TabNames(ops),
                   @"firstaid,erase,volumes,snapshots,restore",
                   "a volume of a pool");
        PASS_EQUAL([[ops.tabView selectedTabViewItem] identifier],
                   DUTabRestore, "the shown tab stays when it still exists");
        [ops selectTabWithIdentifier:DUTabSnapshots];
        [ops refreshForObject:tank capabilities:tank.capabilities];
        PASS_EQUAL(TabNames(ops), @"firstaid,volumes,raid,restore", "a pool");
        PASS_EQUAL([[ops.tabView selectedTabViewItem] identifier],
                   DUTabFirstAid, "else the first usable one is shown");
        [ops selectTabWithIdentifier:DUTabRAID];
        NSView *shown = [[ops.tabView selectedTabViewItem] view];
        PASS([shown superview] == ops.tabView && [[shown subviews] count] == 1,
             "the RAID tab shows its pane");
        [ops refreshForObject:nil capabilities:nil];
        PASS_EQUAL(TabNames(ops),
                   @"firstaid,erase,partition,raid,restore",
                   "no selection has the disk tabs");
    END_SET("Tabs follow the selection")

    START_SET("Without ZFS the tabs stay as they were")
        DUStorageManager *bare = [[[DUStorageManager alloc]
            initWithBackend:[[[DUMockStorageBackend alloc] init] autorelease]
           operationManager:[[[DUOperationManager alloc] init] autorelease]]
            autorelease];
        DUOperationController *ops = [[[DUOperationController alloc]
            initWithStorageManager:bare] autorelease];
        [ops refreshForObject:plain capabilities:plain.capabilities];
        PASS_EQUAL(TabNames(ops),
                   @"firstaid,erase,partition,raid,restore", "same tabs");
        [ops selectTabWithIdentifier:DUTabRAID];
        PASS(![[[ops.tabView selectedTabViewItem] identifier]
                  isEqual:DUTabRAID],
             "and RAID cannot be chosen");
    END_SET("Without ZFS the tabs stay as they were")

    START_SET("First Aid for a pool")
        DUOperationLogView *log = [[[DUOperationLogView alloc] init]
            autorelease];
        DUFirstAidViewController *aid = [[[DUFirstAidViewController alloc]
            initWithStorageManager:zfsManager logView:log] autorelease];
        DUZFSScan *scan = [[[DUZFSScan alloc] init] autorelease];
        scan.running = YES;
        scan.fraction = 0.45;
        scan.timeLeft = @"1 hour to go";
        tank.scan = scan;
        [aid refreshForObject:tank capabilities:tank.capabilities];
        PASS(![aid.adviceScroll isHidden] && [aid.instructions isHidden],
             "the pool's own text takes the place of the instructions");
        PASS([aid.adviceText.string hasPrefix:
                 @"Being checked now: 45 %, 1 hour to go"],
             "a running check is reported");
        PASS([aid.adviceText.string rangeOfString:@"This pool is healthy."]
                 .location != NSNotFound, "a pool without advice is healthy");
        PASS([aid.verifyDiskButton isEnabled],
             "Verify Disk joins a running check");
        PASS(![aid.repairPermissionsButton isEnabled],
             "permissions are no part of a pool");

        scan.running = NO;
        scan.finished = @"today";
        scan.finishedDate = [NSDate date];
        scan.errors = 2;
        [aid refreshForObject:photos capabilities:photos.capabilities];
        PASS([aid.adviceText.string rangeOfString:@", 2 errors"].location
                 != NSNotFound, "a volume shows what its pool's check found");
        [aid refreshForObject:plain capabilities:plain.capabilities];
        PASS([aid.adviceScroll isHidden] && ![aid.instructions isHidden],
             "a disk has the instructions again");
    END_SET("First Aid for a pool")

    START_SET("Information of pools and volumes")
        DUInformationController *info =
            [[[DUInformationController alloc] init] autorelease];
        [info setObject:tank];
        NSArray *texts = LabelTexts(info.view);
        PASS([texts containsObject:@"Health Status:"] &&
             [texts containsObject:@"Last Verified:"] &&
             [texts containsObject:@"tank"], "a pool has its rows");
        secret.origin = @"tank/Photos@before";
        secret.quotaBytes = 1000000;
        [info setObject:secret];
        texts = LabelTexts(info.view);
        PASS([texts count] == 20, "a volume never has more than ten rows");
        PASS([texts containsObject:@"ZFS (Encrypted), Locked"] &&
             [texts containsObject:@"Copied from:"],
             "the lock state shares the format's row then");
        secret.origin = nil;

        photos.mountPoint = @"/media/Photos";
        [info setObject:photos];
        FilerStandIn *filer = [[[FilerStandIn alloc] init] autorelease];
        NSConnection *service = [[[NSConnection alloc] init] autorelease];
        [service setRootObject:filer];
        // Alone on its name server host there is no Filer; where one runs,
        // the test must not open windows in it.
        if ([service registerName:@"Workspace"]) {
            NSTextField *link = nil;
            for (NSView *view in [info.view subviews]) {
                if ([view isKindOfClass:[NSTextField class]] &&
                    [[(NSTextField *)view stringValue]
                        isEqualToString:@"/media/Photos"]) {
                    link = (NSTextField *)view;
                }
            }
            [link sendAction:[link action] to:[link target]];
            PASS_EQUAL(filer.path, @"/media/Photos",
                       "a click on the mount point opens it in Filer");
            [service registerName:nil];
        }
        [service invalidate];
    END_SET("Information of pools and volumes")

    START_SET("Names the Erase pane offers")
        DUOperationLogView *log = [[[DUOperationLogView alloc] init]
            autorelease];
        DUEraseViewController *erase = [[[DUEraseViewController alloc]
            initWithStorageManager:zfsManager logView:log] autorelease];
        DUPartition *part = [[[DUPartition alloc]
            initWithIdentifier:@"part-x"] autorelease];
        part.sizeBytes = 20000000000ull;
        part.displayName = [NSString stringWithFormat:@"Data (%@)",
            [DUParsing humanReadableSizeFromBytes:part.sizeBytes]];
        PASS_EQUAL([erase labelOfObject:part], @"Data",
                   "the size is no part of a partition's name");
        part.displayName = [NSString stringWithFormat:@"Partition (%@)",
            [DUParsing humanReadableSizeFromBytes:part.sizeBytes]];
        PASS_EQUAL([erase labelOfObject:part], @"Untitled",
                   "an unlabeled partition is Untitled");
        PASS_EQUAL([erase labelOfObject:photos], @"Photos",
                   "a ZFS volume keeps its name");
        secret.encrypted = YES;
        secret.capabilities = [DUStorageCapabilities capabilitiesWithAll:YES];
        [erase refreshForObject:secret capabilities:secret.capabilities];
        PASS_EQUAL([[erase.formatPopup selectedItem] representedObject],
                   kDUZFSEncryptedFormat,
             "an encrypted volume is erased as encrypted by default");
        DUVerifyOperation *check = [[[DUVerifyOperation alloc]
            initWithBackend:zfsBackend object:secret] autorelease];
        [[NSNotificationCenter defaultCenter]
            postNotificationName:DUOperationDidFinishNotification
                          object:nil
                        userInfo:@{ kDUUserInfoOperationKey : check,
                                    kDUUserInfoObjectKey : secret }];
        PASS_EQUAL([[log.scrollView documentView] string], @"",
                   "a finished check is not reported as an erase");
    END_SET("Names the Erase pane offers")

    START_SET("Restore and pools")
        DUOperationLogView *log = [[[DUOperationLogView alloc] init]
            autorelease];
        DURestoreViewController *restore = [[[DURestoreViewController alloc]
            initWithStorageManager:zfsManager logView:log] autorelease];
        PASS(![restore canOffer:tank asDestination:YES],
             "a pool is no destination without a ZFS source");
        restore.resolvedSource = photos;
        PASS([restore canOffer:tank asDestination:YES],
             "a ZFS volume can go into a pool");
        PASS(![restore canOffer:secret asDestination:YES],
             "a locked volume is not offered");
        PASS([restore problemWithSource:photos destination:plain] != nil &&
             [restore problemWithSource:plain destination:tank] != nil &&
             [restore problemWithSource:photos destination:tank] == nil,
             "mixed pairs are refused");
        [restore refreshForObject:tank capabilities:tank.capabilities];
        PASS_EQUAL([restore.restoreButton title], @"Restore as New Volume",
                   "the button says a new volume is made");
        [restore refreshForObject:secret capabilities:secret.capabilities];
        PASS(restore.resolvedDestination == nil,
             "an earlier selection does not stay the destination");
    END_SET("Restore and pools")

    [browser release];
    [manager release];
    [arp release];
    return 0;
}
