/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the helper and the library it puts into a Windows program agree on.
   A menu can only be read inside the program that owns it, so the helper
   asks and the library answers in a piece of memory made for that one
   question.  The memory has no name: only the program asked gets a handle
   to it, and an answer that comes too late lands where nobody looks. */

#include <windows.h>
#include "MenuLimits.h"

#define MENU_MESSAGE_NAME L"BottlerMenuRequest"

/* How long the library may collect, in milliseconds. */
#define MENU_READ_MILLISECONDS 600

enum MenuOperation {
    MENU_ATTACH = 1,
    MENU_READ,
    MENU_CHOOSE,
    MENU_HIDE_BAR,
    MENU_SHOW_BAR,
    MENU_DETACH,
    /* Posted by the library to itself; never carries a request. */
    MENU_HELPER_ENDED
};

/* Who has the request: whoever moves it on from WAITING decides alone
   whether it is carried out, so a command given up on is never run late. */
enum MenuRequestState {
    REQUEST_WAITING = 0,
    REQUEST_RUNNING,
    REQUEST_DONE,
    REQUEST_CANCELLED
};

enum MenuResult {
    RESULT_FAILED = 0,
    RESULT_OK,
    /* The window takes no input now: a dialog or an open menu has it. */
    RESULT_BUSY,
    /* The item is dimmed. */
    RESULT_DISABLED,
    /* The item is gone. */
    RESULT_CHANGED,
    RESULT_TOO_LARGE
};

struct MenuRequest {
    volatile LONG state;
    LONG operation;
    LONG result;
    /* MENU_ATTACH: the helper's process, as a handle of the program. */
    UINT_PTR helper;
    /* MENU_CHOOSE: positions from the bar down, and the mark of the item. */
    LONG pathLength;
    LONG path[MENU_MAX_DEPTH + 1];
    DWORD mark;
    /* MENU_READ: one line an item, "depth flags mark title". */
    LONG itemCount;
    LONG textLength;
    char text[MENU_ANSWER_BYTES];
};
