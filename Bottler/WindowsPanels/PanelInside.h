/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Shared by the parts of the library in the place of comdlg32.dll. */

#ifndef PANEL_INSIDE_H
#define PANEL_INSIDE_H

/* Otherwise the headers declare as imported what is defined here. */
#define _COMDLG32_
#include <windows.h>

struct Question {
    char *bytes;
    DWORD length;
    BOOL full;
};

enum Outcome { outcomeOK, outcomeCancel, outcomeUnavailable };

/* Zeroed. */
void *allocate(SIZE_T size);
void release(void *memory);
void *memset(void *memory, int value, size_t count);
void *memcpy(void *target, const void *source, size_t count);
int memcmp(const void *first, const void *second, size_t count);

/* A function of Wine's own library. */
FARPROC original(const char *name);

/* The names are those of BTPanelExchange.h. */
BOOL beginQuestion(struct Question *question);
void addText(struct Question *question, const char *text);
void add(struct Question *question, const char *name, const WCHAR *value);
void addNumber(struct Question *question, const char *name, UINT_PTR value);
/* FALSE for a folder that is not there. */
BOOL addFolder(struct Question *question, const WCHAR *folder);

/* Shows the panel for a window of the program and waits, while the program's
   windows go on drawing.  Ends the question.  The caller releases the answer,
   which may be NULL. */
enum Outcome askOwner(struct Question *question, HWND window, const WCHAR *title, char **answer);

/* The value after the last one given, NULL when there is no other. */
const char *nextValue(const char *answer, const char *name, const char *last);
/* For a path of this system; the caller releases it. */
WCHAR *windowsPath(const char *path);

#endif
