/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Sizes and names as a person reads them.  Sizes use the decimal units
 * disks are sold in (1 GB = 1000 MB), so a "500 GB" disk shows as 500 GB.
 */

#import <Foundation/Foundation.h>
#include <stdint.h>

/// A size with the given word for bytes and decimal separator:
/// "0 bytes", "999 bytes", "1.2 KB", "12 MB", "120 GB".
NSString *STFormatSizeWith(uint64_t bytes, NSString *bytesWord, NSString *oneByte,
                           NSString *separator);

/// A size in the user's language.
NSString *STFormatSize(uint64_t bytes);

/// A file name from the raw bytes the disk keeps: UTF-8 when it is, and
/// otherwise one character per byte (Latin-1), so that no name is lost
/// or shown as empty.
NSString *STNameFromBytes(const char *bytes, size_t length);

/// A path for the file manager from raw bytes, or nil when the bytes
/// cannot be given as a string the system turns back into the same bytes.
NSString *STPathFromBytes(const char *bytes, size_t length);

/// The locale to show dates in: the user's, when it speaks the language
/// the application speaks ("language", e.g. "de"), and otherwise that
/// language's own, so that a German window never shows English dates.
NSLocale *STDisplayLocale(NSString *language, NSLocale *user);

/// A day as dates read in lists: "Dec 22, 2026", "22.12.2026".
NSString *STFormatDateIn(NSDate *date, NSLocale *locale);

/// A name on one line: line breaks and tabs, which file names may hold,
/// show as spaces, so a name never draws over its neighbors.
NSString *STSingleLine(NSString *name);

/// The text shortened in the middle with "..." until "measure" says it is
/// no wider than "width", keeping its start and its end (the extension).
NSString *STTruncateMiddle(NSString *text, CGFloat width, CGFloat (^measure)(NSString *text));

/// A folder named on the command line as a full path without "." or
/// "..", relative names taken from "current".
NSString *STAbsolutePath(NSString *path, NSString *current);

/// What a folder is called in titles: its name, and for the top folders
/// of disks the disk ("System Disk", "Home Disk").
NSString *STTitleForFolder(NSString *path);
