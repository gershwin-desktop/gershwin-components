/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VNCKeys.h"
#import <AppKit/NSEvent.h>
#import <AppKit/NSText.h>

/* The keysyms are spelled out rather than taken from X11/keysym.h, so the
 * file builds on systems without the X development headers. */
uint32_t VNCKeysymForCharacter(unichar character, BOOL shift)
{
    if (character >= NSF1FunctionKey && character <= NSF35FunctionKey) {
        return 0xFFBE + (character - NSF1FunctionKey);
    }
    switch (character) {
        case NSCarriageReturnCharacter: return 0xFF0D; // Return
        case NSNewlineCharacter:        return 0xFF0D;
        case NSEnterCharacter:          return 0xFF8D; // KP_Enter
        case NSTabCharacter:            return 0xFF09; // Tab
        case NSBackTabCharacter:        return 0xFE20; // ISO_Left_Tab
        case 0x1B:                      return 0xFF1B; // Escape
        /* The X backend reports BackSpace as the DEL character. */
        case NSDeleteCharacter:         return 0xFF08; // BackSpace
        case NSBackspaceCharacter:      return 0xFF08;
        case NSUpArrowFunctionKey:      return 0xFF52;
        case NSDownArrowFunctionKey:    return 0xFF54;
        case NSLeftArrowFunctionKey:    return 0xFF51;
        case NSRightArrowFunctionKey:   return 0xFF53;
        case NSInsertFunctionKey:       return 0xFF63;
        case NSDeleteFunctionKey:       return 0xFFFF; // Delete
        case NSHomeFunctionKey:         return 0xFF50;
        case NSBeginFunctionKey:        return 0xFF58;
        case NSEndFunctionKey:          return 0xFF57;
        case NSPageUpFunctionKey:       return 0xFF55;
        case NSPageDownFunctionKey:     return 0xFF56;
        case NSPrintScreenFunctionKey:  return 0xFF61;
        case NSPrintFunctionKey:        return 0xFF61;
        case NSScrollLockFunctionKey:   return 0xFF14;
        case NSPauseFunctionKey:        return 0xFF13;
        case NSSysReqFunctionKey:       return 0xFF15;
        case NSBreakFunctionKey:        return 0xFF6B;
        case NSClearDisplayFunctionKey: return 0xFF0B; // Clear
        case NSSelectFunctionKey:       return 0xFF60;
        case NSExecuteFunctionKey:      return 0xFF62;
        case NSUndoFunctionKey:         return 0xFF65;
        case NSRedoFunctionKey:         return 0xFF66;
        case NSMenuFunctionKey:         return 0xFF67;
        case NSFindFunctionKey:         return 0xFF68;
        case NSHelpFunctionKey:         return 0xFF6A;
        case NSModeSwitchFunctionKey:   return 0xFF7E;
        default: break;
    }
    /* The rest of the range AppKit keeps for function keys, other control
     * characters and lone surrogate halves have no keysym of their own. */
    if ((character >= 0xF700 && character <= 0xF8FF) || character < 0x20
        || (character >= 0xD800 && character <= 0xDFFF)) {
        return 0;
    }
    if (shift && character >= 'a' && character <= 'z') {
        return character - 'a' + 'A';
    }
    if (character <= 0xFF) {
        return character;
    }
    return 0x01000000 | character;
}
