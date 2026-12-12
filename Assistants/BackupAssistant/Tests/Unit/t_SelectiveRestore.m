/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BAZFSUtility.h"

static NSString *
readFile(NSString *path)
{
	return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

static void
writeFile(NSString *path, NSString *text)
{
	[[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
	                          withIntermediateDirectories: YES attributes: nil error: NULL];
	[text writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: NULL];
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
	    [NSString stringWithFormat: @"t_SelectiveRestore-%d", (int)getpid()]];
	NSString *backup = [base stringByAppendingPathComponent: @"backup"];
	NSString *home = [base stringByAppendingPathComponent: @"home"];

	[fm removeItemAtPath: base error: NULL];
	writeFile([backup stringByAppendingPathComponent: @"Documents/Letter.txt"], @"backed up");
	writeFile([backup stringByAppendingPathComponent: @"Documents/Notes/Old.txt"], @"old note");
	writeFile([backup stringByAppendingPathComponent: @"Library/Preferences/Mail.plist"], @"prefs");
	writeFile([backup stringByAppendingPathComponent: @".bashrc"], @"alias ll='ls -l'");
	writeFile([home stringByAppendingPathComponent: @"Documents/Letter.txt"], @"changed since");
	writeFile([home stringByAppendingPathComponent: @"Documents/Draft.txt"], @"made after the backup");
	writeFile([home stringByAppendingPathComponent: @"Music/Song.txt"], @"not chosen");

	PASS([BAZFSUtility isSafeRestoreItem: @"Documents"], "a folder in the home folder can be restored");
	PASS([BAZFSUtility isSafeRestoreItem: @"Library/Preferences"], "and one further down");
	PASS(![BAZFSUtility isSafeRestoreItem: @"../etc"], "an item leading out of the home folder is refused");
	PASS(![BAZFSUtility isSafeRestoreItem: @"/etc/passwd"], "an absolute path is refused");
	PASS(![BAZFSUtility isSafeRestoreItem: @""], "an empty name is refused");

	PASS_EQUAL([BAZFSUtility snapshotDirectoryForSnapshot: @"pool/backup@2026-12-12" mountedAt: backup], backup,
	    "without a .zfs folder the mounted backup is read");
	NSString *snapDir = [backup stringByAppendingPathComponent: @".zfs/snapshot/2026-12-12"];
	[fm createDirectoryAtPath: snapDir withIntermediateDirectories: YES attributes: nil error: NULL];
	PASS_EQUAL([BAZFSUtility snapshotDirectoryForSnapshot: @"pool/backup@2026-12-12" mountedAt: backup], snapDir,
	    "with one, the chosen snapshot's own files are read");
	[fm removeItemAtPath: [backup stringByAppendingPathComponent: @".zfs"] error: NULL];

	BOOL ok = [BAZFSUtility performSelectiveZFSRestore: @"pool/backup@2026-12-12"
	                                          fromPath: backup
	                                            toPath: home
	                                         withItems: @[@"Documents", @"Library/Preferences", @".bashrc", @".zshrc"]
	                                      withProgress: nil];
	PASS(ok, "the restore succeeds, also when the backup has no .zshrc");
	PASS_EQUAL(readFile([home stringByAppendingPathComponent: @"Documents/Letter.txt"]), @"backed up",
	    "a changed file is back as it was backed up");
	PASS_EQUAL(readFile([home stringByAppendingPathComponent: @"Documents/Notes/Old.txt"]), @"old note",
	    "a deleted file is back");
	PASS(![fm fileExistsAtPath: [home stringByAppendingPathComponent: @"Documents/Draft.txt"]],
	    "a restored folder is the backed-up folder, without files made later");
	PASS_EQUAL(readFile([home stringByAppendingPathComponent: @"Library/Preferences/Mail.plist"]), @"prefs",
	    "an item whose parent folder is missing is restored into a new one");
	PASS_EQUAL(readFile([home stringByAppendingPathComponent: @".bashrc"]), @"alias ll='ls -l'",
	    "a single file is restored");
	PASS(![fm fileExistsAtPath: [home stringByAppendingPathComponent: @".zshrc"]],
	    "an item the backup lacks is not made up");
	PASS_EQUAL(readFile([home stringByAppendingPathComponent: @"Music/Song.txt"]), @"not chosen",
	    "an item not chosen stays as it is");
	NSArray *left = [fm contentsOfDirectoryAtPath: home error: NULL];
	PASS([[left filteredArrayUsingPredicate: [NSPredicate predicateWithFormat: @"SELF CONTAINS 'restor'"]] count] == 0,
	    "no copy in progress or set-aside item is left behind");

	ok = [BAZFSUtility performSelectiveZFSRestore: @"pool/backup@2026-12-12"
	                                     fromPath: backup
	                                       toPath: home
	                                    withItems: @[@"../outside"]
	                                 withProgress: nil];
	PASS(!ok, "a restore asked to leave the home folder fails");

	[fm removeItemAtPath: base error: NULL];
	[pool release];
	return 0;
}
