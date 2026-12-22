/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What Bottler writes into the Info.plist of an application it makes, beside
   the usual entries, and the launcher inside reads. */

/** The program, as a Windows path. */
#define BTProgramKey @"BottlerProgram"
/** What it is started with, before the documents. */
#define BTArgumentsKey @"BottlerArguments"
/** The folder it is started in, as a Windows path. */
#define BTWorkingFolderKey @"BottlerWorkingFolder"
/** Version of the shared Wine it was made with and keeps. */
#define BTWineVersionKey @"BottlerWineVersion"
/** The winget id it was installed by. */
#define BTCatalogIdentifierKey @"BottlerCatalogIdentifier"

/** The program's own Windows folder, below Resources. */
#define BTWindowsFolderName @"Windows"
