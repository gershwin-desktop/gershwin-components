/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The pure rules of the XEmbed system tray (freedesktop System Tray
 * protocol and XEmbed): what a client's messages and properties say,
 * where an icon's socket lies in the bar's X window, what its status item
 * is called, and how the bar's pixels become the socket's background.
 * No X and no AppKit: tested headless (t_XEmbedTray). */

#import <Foundation/Foundation.h>
#include <stdint.h>

/* The opcodes of _NET_SYSTEM_TRAY_OPCODE messages (data.l[1]). */
enum {
    MBXEmbedTrayRequestDock = 0,
    MBXEmbedTrayBeginMessage = 1,
    MBXEmbedTrayCancelMessage = 2
};

/* The XEmbed message that tells a client it is embedded, and the protocol
   version the embedder speaks. */
enum {
    MBXEmbedEmbeddedNotify = 0,
    MBXEmbedProtocolVersion = 0
};

/* The window a tray message asks to dock: data is the message's five
   longs; 0 when it asks for something else (a balloon message). */
unsigned long MBXEmbedDockedWindow(const long *data);

/* Whether the client wants its icon shown, from its _XEMBED_INFO
   (version, flags): bit 0 of the flags (XEMBED_MAPPED).  A client without
   the property, or with a short one, is shown: the tray protocol is older
   than XEmbed's info, and clients of that time never set it. */
BOOL MBXEmbedInfoShown(const unsigned long *info, unsigned long count);

/* The icon's square in an item view of these bounds: side points,
   centered, on whole points. */
NSRect MBXEmbedIconSquare(NSRect bounds, CGFloat side);

/* The socket's rectangle in the bar's X window, in device pixels with y
   from the top: rect is the icon's square in the window's base
   coordinates (y from the bottom), windowHeight the window's height in
   them, scale the device pixels per base unit.  The edges are rounded,
   so neighbours neither overlap nor leave a gap; never empty. */
NSRect MBXEmbedSocketRect(NSRect rect, CGFloat windowHeight, CGFloat scale);

/* The status item's saved name: "Tray " and the program's class
   (WM_CLASS instance name, else class name, else the window's title, else
   "icon"), with a number when that name is taken already ("Tray
   explorer.exe 2"), so each icon keeps its place among the items. */
NSString *MBXEmbedItemName(NSString *instance, NSString *className, NSString *title,
                           NSArray *taken);

/* One pixel of a TrueColor visual with these channel masks from 8-bit
   red, green and blue; alphaMask is the bits a 32-bit visual leaves for
   alpha (0 for none), set to opaque. */
uint32_t MBXEmbedPixel(unsigned red, unsigned green, unsigned blue, unsigned long redMask,
                       unsigned long greenMask, unsigned long blueMask, unsigned long alphaMask);

/* The socket's background in pixels of that visual, width by height, rows
   top first: rgba is what the bar shows under the socket (8-bit RGBA,
   rows top first, sourceWidth by sourceHeight); a socket a pixel larger
   than the bar's rounding gave repeats the last row or column.  Returns
   width * height pixels, or nil when either side is empty. */
NSData *MBXEmbedBackgroundPixels(NSData *rgba, NSUInteger sourceWidth, NSUInteger sourceHeight,
                                 NSUInteger width, NSUInteger height, unsigned long redMask,
                                 unsigned long greenMask, unsigned long blueMask,
                                 unsigned long alphaMask);
