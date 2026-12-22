/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLCameraCard.m - finding memory cards: the mount table read with
 * its escapes, the folders desktops mount volumes in, a volume counted
 * as a card only with a DCIM folder, mounts of other kinds left alone,
 * and how a card is ejected.  Builds its volumes in a temporary
 * folder.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLCameraCard.h"

static void makeFolder(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: path withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
}

static PLMount *mount(NSString *device, NSString *point, NSString *type)
{
  PLMount *m = [[PLMount new] autorelease];
  m.device = device;
  m.mountPoint = point;
  m.type = type;
  return m;
}

static NSArray *names(NSArray *cards)
{
  NSMutableArray *n = [NSMutableArray array];
  for (PLCameraCard *c in cards)
    {
      [n addObject: c.name];
    }
  return n;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_PLCameraCard-%d", (int)getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath: dir error: NULL];

  START_SET("mount table")
    NSString *table = @"sysfs /sys sysfs rw,nosuid 0 0\n"
      @"/dev/sda1 / ext4 rw,relatime 0 0\n"
      @"\n"
      @"/dev/sdb1 /media/kim/EOS\\040DIGITAL vfat rw,nosuid,nodev 0 0\n"
      @"server:/export /mnt/nfs nfs4 rw 0 0\n";
    NSArray *mounts = [PLCardDetector mountsFromMountTable: table];
    PASS([mounts count] == 4, "every line with a mount point is read, empty lines left out");
    PLMount *card = [mounts count] > 2 ? mounts[2] : nil;
    PASS_EQUAL(card.mountPoint, @"/media/kim/EOS DIGITAL", "an escaped space is a space again");
    PASS_EQUAL(card.device, @"/dev/sdb1", "the device is kept");
    PASS_EQUAL(card.type, @"vfat", "and the type");
    PASS([[PLCardDetector mountsFromMountTable: @"garbage\n"] count] == 0, "a line too short is no mount");
  END_SET("mount table")

  START_SET("roots")
    NSArray *roots = [PLCardDetector mountRootsForUser: @"kim"];
    PASS([roots containsObject: @"/media/kim"] && [roots containsObject: @"/run/media/kim"]
         && [roots containsObject: @"/media"] && [roots containsObject: @"/mnt"],
         "the folders desktops mount volumes in are looked through");
  END_SET("roots")

  START_SET("cards")
    NSString *media = [dir stringByAppendingPathComponent: @"media/kim"];
    NSString *mnt = [dir stringByAppendingPathComponent: @"mnt"];
    NSString *other = [dir stringByAppendingPathComponent: @"elsewhere"];
    makeFolder([media stringByAppendingPathComponent: @"EOS DIGITAL/DCIM/100CANON"]);
    makeFolder([media stringByAppendingPathComponent: @"USB STICK/Documents"]);
    makeFolder([media stringByAppendingPathComponent: @".hidden/DCIM"]);
    makeFolder([mnt stringByAppendingPathComponent: @"dcim"]);
    makeFolder([other stringByAppendingPathComponent: @"NIKON D50/DCIM"]);
    makeFolder([other stringByAppendingPathComponent: @"Server share/DCIM"]);
    NSArray *roots = @[media, mnt];
    NSArray *found = [PLCardDetector cardsFromMounts: @[] roots: roots];
    PASS_EQUAL(names(found), (@[@"EOS DIGITAL", @"mnt"]),
               "folders in the roots with DCIM are cards, also a root mounted itself");
    PLCameraCard *eos = [found count] > 0 ? found[0] : nil;
    PASS_EQUAL(eos.dcimPath, [media stringByAppendingPathComponent: @"EOS DIGITAL/DCIM"], "its DCIM folder");
    PASS_EQUAL([[found lastObject] dcimPath], [mnt stringByAppendingPathComponent: @"dcim"],
               "DCIM is found in any case");

    NSArray *mounts = @[
      mount(@"/dev/sdb1", [media stringByAppendingPathComponent: @"EOS DIGITAL"], @"vfat"),
      mount(@"/dev/sdc1", [other stringByAppendingPathComponent: @"NIKON D50"], @"exfat"),
      mount(@"server:/x", [other stringByAppendingPathComponent: @"Server share"], @"nfs4"),
      mount(@"/dev/sda1", @"/", @"vfat")
    ];
    found = [PLCardDetector cardsFromMounts: mounts roots: roots];
    PASS_EQUAL(names(found), (@[@"EOS DIGITAL", @"mnt", @"NIKON D50"]),
               "a card's file system mounted anywhere counts, a network share does not");
    PASS_EQUAL([found[0] device], @"/dev/sdb1", "the device comes from the mount table");
    PASS([found[1] device] == nil, "a folder not in the table has none");

    /* Another card in the same reader, mounted at the same place, before
     * the window looked again */
    PLCameraCard *before = found[0];
    [fm removeItemAtPath: [media stringByAppendingPathComponent: @"EOS DIGITAL"] error: NULL];
    makeFolder([media stringByAppendingPathComponent: @"EOS DIGITAL/DCIM/100CANON"]);
    found = [PLCardDetector cardsFromMounts: mounts roots: roots];
    PASS([found count] == 3 && ![found[0] isEqual: before],
         "a card put in where another was is another card, not the one shown before");
    PASS([[PLCardDetector cardsFromMounts: mounts roots: roots][0] isEqual: found[0]],
         "the same card looked at again is the same");

    [fm removeItemAtPath: [media stringByAppendingPathComponent: @"EOS DIGITAL"] error: NULL];
    found = [PLCardDetector cardsFromMounts: mounts roots: roots];
    PASS_EQUAL(names(found), (@[@"mnt", @"NIKON D50"]), "a card taken out is gone");
  END_SET("cards")

  START_SET("cards of the same name")
    PLCameraCard *a = [[[PLCameraCard alloc] initWithMountPoint: @"/media/kim/NO NAME" device: @"/dev/sdb1"
                                                           dcim: @"/media/kim/NO NAME/DCIM"] autorelease];
    PLCameraCard *b = [[[PLCameraCard alloc] initWithMountPoint: @"/run/media/kim/NO NAME" device: @"/dev/sdc1"
                                                           dcim: @"/run/media/kim/NO NAME/DCIM"] autorelease];
    PLCameraCard *c = [[[PLCameraCard alloc] initWithMountPoint: @"/media/kim/EOS" device: @"/dev/sdd1"
                                                           dcim: @"/media/kim/EOS/DCIM"] autorelease];
    PLCameraCard *d = [[[PLCameraCard alloc] initWithMountPoint: @"/mnt/one/CARD" device: nil
                                                           dcim: @"/mnt/one/CARD/DCIM"] autorelease];
    PLCameraCard *e = [[[PLCameraCard alloc] initWithMountPoint: @"/mnt/two/CARD" device: nil
                                                           dcim: @"/mnt/two/CARD/DCIM"] autorelease];
    PASS_EQUAL([PLCardDetector titlesForCards: (@[c])], (@[@"EOS"]), "a card alone is called by its name");
    PASS_EQUAL([PLCardDetector titlesForCards: (@[a, b, c])], (@[@"NO NAME (sdb1)", @"NO NAME (sdc1)", @"EOS"]),
               "two of the same name are told apart by their devices");
    PASS_EQUAL([PLCardDetector titlesForCards: (@[d, e])], (@[@"CARD", @"CARD 2"]),
               "without devices they are numbered");
  END_SET("cards of the same name")

  START_SET("eject")
    NSString *bin = [dir stringByAppendingPathComponent: @"bin"];
    makeFolder(bin);
    PASS([PLCardDetector ejectToolInSearchPath: bin] == nil, "without udisksctl there is no Eject");
    NSString *tool = [bin stringByAppendingPathComponent: @"udisksctl"];
    [@"#!/bin/sh\n" writeToFile: tool atomically: YES];
    [fm setAttributes: @{NSFilePosixPermissions: @0755} ofItemAtPath: tool error: NULL];
    NSString *searchPath = [NSString stringWithFormat: @"/nonexistent:%@", bin];
    PASS_EQUAL([PLCardDetector ejectToolInSearchPath: searchPath], tool, "udisksctl is found in the path");
    PLCameraCard *card = [[[PLCameraCard alloc] initWithMountPoint: @"/media/kim/CARD" device: @"/dev/sdb1"
                                                              dcim: @"/media/kim/CARD/DCIM"] autorelease];
    NSArray *commands = [PLCardDetector ejectArgumentsForCard: card];
    PASS_EQUAL(commands, (@[@[@"unmount", @"-b", @"/dev/sdb1"], @[@"power-off", @"-b", @"/dev/sdb1"]]),
               "a card is unmounted, then powered off");
    card = [[[PLCameraCard alloc] initWithMountPoint: @"/mnt" device: nil dcim: @"/mnt/DCIM"] autorelease];
    PASS([PLCardDetector ejectArgumentsForCard: card] == nil, "without a device it cannot be ejected");
    card = [[[PLCameraCard alloc] initWithMountPoint: @"/mnt/cam" device: @"gphotofs" dcim: @"/mnt/cam/DCIM"]
             autorelease];
    PASS([PLCardDetector ejectArgumentsForCard: card] == nil, "nor when it is no block device");
    NSArray *unmount = @[@"unmount", @"-b", @"/dev/sdb1"];
    NSString *busy = [PLCardDetector ejectFailureMessageForTool: @"/usr/bin/udisksctl" arguments: unmount status: 1
      output: @"Error unmounting /dev/sdb1: GDBus.Error:org.freedesktop.UDisks2.Error.DeviceBusy: Error unmounting /dev/sdb1: target is busy\n"];
    PASS_EQUAL(busy, @"A program may still be using the card. Close it and try again.",
               "a busy card is one a program still uses");
    NSString *bus = [PLCardDetector ejectFailureMessageForTool: @"/usr/bin/udisksctl" arguments: unmount status: 1
      output: @"\nError connecting to the udisks daemon: Could not connect: No such file or directory\n"];
    PASS_EQUAL(bus, @"udisksctl unmount failed: Error connecting to the udisks daemon: Could not connect: No such file or directory",
               "any other failure is said as the tool said it");
    PASS_EQUAL([PLCardDetector ejectFailureMessageForTool: @"/usr/bin/udisksctl" arguments: unmount status: 3 output: @""],
               @"udisksctl unmount failed with status 3.", "a failure without words gives its status");
    PASS_EQUAL([PLCardDetector ejectFailureMessageForTool: @"/usr/bin/udisksctl" arguments: unmount status: -1 output: nil],
               @"udisksctl could not be started.", "and a tool that does not start says so");
  END_SET("eject")

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
