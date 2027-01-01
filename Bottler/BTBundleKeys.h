/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What Bottler writes into the Info.plist of an application it makes, beside
   the usual entries, and the launcher inside reads. */

/** Where the applications are, below the person's home folder. */
#define BTApplicationsFolderName @"Applications"
/** The program, as a Windows path. */
#define BTProgramKey @"BottlerProgram"
/** What it is started with, before the documents. */
#define BTArgumentsKey @"BottlerArguments"
/** The folder it is started in, as a Windows path. */
#define BTWorkingFolderKey @"BottlerWorkingFolder"
/**
 * How documents are opened, by extension without the dot: a list with "%1"
 * where the document goes.  Without an entry the program gets it alone.
 */
#define BTOpenArgumentsKey @"BottlerOpenArguments"
/** YES for a program without windows, which needs one to be shown in. */
#define BTConsoleKey @"BottlerConsole"
/** The program that shows it, and the one its window belongs to. */
#define BTConsoleProgram @"wineconsole.exe"
#define BTConsoleWindowProgram @"conhost.exe"
/** Variables it is started with, by name; the person's own win. */
#define BTEnvironmentKey @"BottlerEnvironment"
/** Libraries of Wine it must not find, a list of names without ".dll". */
#define BTHiddenLibrariesKey @"BottlerHiddenLibraries"
/**
 * Version of the shared Wine it was made with and keeps.  This and the next
 * may be changed by hand: they name the layers used at the next start.
 */
#define BTWineVersionKey @"BottlerWineVersion"
/**
 * In layers only: the version of the libraries that are used with Wine, and
 * what the person's changes are kept under.
 */
#define BTLibrariesVersionKey @"BottlerLibrariesVersion"
#define BTLayerIdentifierKey @"BottlerLayerIdentifier"
/** The winget id it was installed by. */
#define BTCatalogIdentifierKey @"BottlerCatalogIdentifier"

/**
 * Below Resources: the lists that say where the shared software of these
 * versions comes from, so that another computer can get it again.
 */
#define BTSourcesFolderName @"Layers"

/** The program's own Windows folder, below Resources. */
#define BTWindowsFolderName @"Windows"
