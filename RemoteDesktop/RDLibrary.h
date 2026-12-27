/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/*
 * The VNC and RDP libraries are loaded when a connection is made rather than
 * linked: neither is part of a default system, and Remote Desktop has to
 * start without them so it can offer to install the one that is needed.
 */

extern NSString * const RDLibraryErrorDomain;

enum
{
    // No library of that name is on this computer
    RDLibraryNotInstalledError = 1,
    // There is one, but not one this application knows how to call
    RDLibraryUnusableError = 2
};

// The first of the NULL-terminated names that loads, or NULL with *error set.
// title names the library in the message.
void *RDLibraryOpen(const char * const *names, NSString *title, NSError **error);

// Puts the address of symbol into *slot; NO with *error set when it is missing.
BOOL RDLibraryBind(void *library, NSString *title, const char *symbol,
                   void **slot, NSError **error);

NSError *RDLibraryUnusable(NSString *title, NSString *detail);
