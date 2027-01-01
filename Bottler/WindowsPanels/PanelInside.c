/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Takes the place of comdlg32.dll in a Windows program: its classic open and
   save dialogs, and in PanelItemDialog.c the newer ones, become the panels of
   the desktop, which BottlerPanel asks for (BTPanelExchange.h describes what the two say to each other).  Wine's own
   library stays beside it as winecomdlg32.dll for everything else, also for
   dialogs the program adds its own parts to, which a panel could not show. */

#include "PanelInside.h"
#include <commdlg.h>
#include <cderr.h>

enum { pathsSize = 1 << 20 };

/* What makes a dialog the program's own, or asks for a list this cannot
   write: several files without OFN_EXPLORER are short names with spaces. */
static const DWORD customFlags = OFN_ENABLEHOOK | OFN_ENABLETEMPLATE | OFN_ENABLETEMPLATEHANDLE | OFN_SHOWHELP;

typedef BOOL(WINAPI *FileDialogW)(OPENFILENAMEW *);
typedef BOOL(WINAPI *FileDialogA)(OPENFILENAMEA *);
typedef DWORD(WINAPI *ExtendedError)(void);

/* One more than the error of this thread's last dialog, 0 when that was Wine's. */
static DWORD errorSlot;

static BOOL failWith(DWORD error)
{
    TlsSetValue(errorSlot, (void *)(UINT_PTR)(error + 1));
    return FALSE;
}

/* The program may propose a name, a whole path or a pattern. */
static void addPlace(struct Question *question, const OPENFILENAMEW *dialog)
{
    const WCHAR *file = dialog->lpstrFile;
    int start = 0;
    for (int i = 0; file[i] != 0; i++) {
        if (file[i] == '\\' || file[i] == '/' || file[i] == ':') {
            start = i + 1;
        }
    }
    BOOL placed = FALSE;
    if (start > 0 && start < MAX_PATH) {
        WCHAR folder[MAX_PATH];
        lstrcpynW(folder, file, start + 1);
        placed = addFolder(question, folder);
    }
    if (!placed && dialog->lpstrInitialDir != NULL && dialog->lpstrInitialDir[0] != 0) {
        addFolder(question, dialog->lpstrInitialDir);
    }
    add(question, "File", file + start);
}

static void addDialog(struct Question *question, const OPENFILENAMEW *dialog, BOOL saving)
{
    addText(question, "Mode");
    addText(question, saving ? "Save" : "Open");
    if (dialog->lpstrTitle != NULL) {
        add(question, "Title", dialog->lpstrTitle);
    }
    addPlace(question, dialog);
    const WCHAR *filter = dialog->lpstrFilter;
    while (filter != NULL && filter[0] != 0 && !question->full) {
        add(question, "FilterName", filter);
        filter += lstrlenW(filter) + 1;
        add(question, "FilterPatterns", filter);
        filter += lstrlenW(filter) + 1;
    }
    addNumber(question, "FilterIndex", dialog->nFilterIndex);
    if (dialog->lpstrDefExt != NULL) {
        add(question, "DefaultExtension", dialog->lpstrDefExt);
    }
    addNumber(question, "Multiple", (dialog->Flags & OFN_ALLOWMULTISELECT) != 0);
    addNumber(question, "Overwrite", (dialog->Flags & OFN_OVERWRITEPROMPT) != 0);
}

#pragma mark - The answer

static DWORD nameOffset(const WCHAR *path)
{
    DWORD offset = 0;
    for (DWORD i = 0; path[i] != 0; i++) {
        if (path[i] == '\\') {
            offset = i + 1;
        }
    }
    return offset;
}

static BOOL storePaths(OPENFILENAMEW *dialog, const char *answer)
{
    /* One file is its path; several are the folder, then each name. */
    const char *first = nextValue(answer, "Path", NULL);
    BOOL several = first != NULL && nextValue(answer, "Path", first) != NULL;
    DWORD capacity = dialog->nMaxFile;
    DWORD length = 0;
    DWORD offset = 0;
    WCHAR *buffer = allocate((pathsSize + 2) * sizeof(WCHAR));
    if (first == NULL || buffer == NULL) {
        release(buffer);
        return failWith(CDERR_MEMALLOCFAILURE);
    }
    for (const char *path = first; path != NULL; path = nextValue(answer, "Path", path)) {
        WCHAR *converted = windowsPath(path);
        if (converted == NULL) {
            release(buffer);
            return failWith(FNERR_INVALIDFILENAME);
        }
        DWORD name = nameOffset(converted);
        if (path == first) {
            offset = name;
        }
        const WCHAR *part = several ? converted + name : converted;
        if (several && path == first) {
            /* The root of a drive keeps its backslash. */
            DWORD folder = name > 3 ? name - 1 : name;
            memcpy(buffer, converted, folder * sizeof(WCHAR));
            length = folder + 1;
            offset = length;
        }
        DWORD size = (DWORD)lstrlenW(part) + 1;
        if (length + size <= pathsSize) {
            memcpy(buffer + length, part, size * sizeof(WCHAR));
        }
        length += size;
        release(converted);
    }
    if (several) {
        length++;
    }
    if (length > capacity || length > pathsSize) {
        /* The program learns how much room it must make. */
        if (capacity > 0) {
            dialog->lpstrFile[0] = (WCHAR)(length > 0xffff ? 0xffff : length);
        }
        release(buffer);
        return failWith(FNERR_BUFFERTOOSMALL);
    }
    memcpy(dialog->lpstrFile, buffer, length * sizeof(WCHAR));
    dialog->nFileOffset = (WORD)offset;
    dialog->nFileExtension = 0;
    const WCHAR *name = buffer + offset;
    if (!several) {
        for (DWORD i = 0; name[i] != 0; i++) {
            if (name[i] == '.') {
                dialog->nFileExtension = (WORD)(offset + i + 1);
            }
        }
        if (dialog->lpstrFileTitle != NULL && dialog->nMaxFileTitle > 0) {
            lstrcpynW(dialog->lpstrFileTitle, name, (int)dialog->nMaxFileTitle);
        }
    }
    if ((dialog->Flags & OFN_NOCHANGEDIR) == 0) {
        WCHAR *folder = buffer;
        if (!several) {
            folder[offset] = 0;
        }
        SetCurrentDirectoryW(folder);
    }
    release(buffer);
    return TRUE;
}

static void storeChoices(OPENFILENAMEW *dialog, const char *answer)
{
    const char *index = nextValue(answer, "FilterIndex", NULL);
    if (index != NULL) {
        DWORD number = 0;
        for (; *index >= '0' && *index <= '9'; index++) {
            number = number * 10 + (DWORD)(*index - '0');
        }
        dialog->nFilterIndex = number;
    }
    dialog->Flags &= ~(DWORD)(OFN_READONLY | OFN_EXTENSIONDIFFERENT);
    if (dialog->lpstrDefExt != NULL && dialog->nFileExtension > 0
        && lstrcmpiW(dialog->lpstrFile + dialog->nFileExtension, dialog->lpstrDefExt) != 0) {
        dialog->Flags |= OFN_EXTENSIONDIFFERENT;
    }
}

#pragma mark - The dialogs

static BOOL isOurs(DWORD flags)
{
    return (flags & customFlags) == 0 && ((flags & OFN_ALLOWMULTISELECT) == 0 || (flags & OFN_EXPLORER) != 0);
}

static BOOL runPanel(OPENFILENAMEW *dialog, BOOL saving, BOOL *unavailable)
{
    struct Question question;
    char *answer = NULL;
    BOOL result = FALSE;
    *unavailable = TRUE;
    if (beginQuestion(&question)) {
        addDialog(&question, dialog, saving);
        enum Outcome outcome = askOwner(&question, dialog->hwndOwner, dialog->lpstrTitle, &answer);
        *unavailable = outcome == outcomeUnavailable;
        failWith(0);
        if (outcome == outcomeOK && storePaths(dialog, answer)) {
            storeChoices(dialog, answer);
            result = TRUE;
        }
    }
    release(answer);
    return result;
}

static BOOL dialogW(OPENFILENAMEW *dialog, BOOL saving)
{
    if (dialog != NULL && dialog->lpstrFile != NULL && isOurs(dialog->Flags)) {
        BOOL unavailable;
        BOOL result = runPanel(dialog, saving, &unavailable);
        if (!unavailable) {
            return result;
        }
    }
    TlsSetValue(errorSlot, NULL);
    return ((FileDialogW)(void *)original(saving ? "GetSaveFileNameW" : "GetOpenFileNameW"))(dialog);
}

static WCHAR *wide(const char *text, int length)
{
    int size = text != NULL ? MultiByteToWideChar(CP_ACP, 0, text, length, NULL, 0) : 0;
    WCHAR *result = size > 0 ? allocate(((SIZE_T)size + 1) * sizeof(WCHAR)) : NULL;
    if (result != NULL) {
        MultiByteToWideChar(CP_ACP, 0, text, length, result, size);
    }
    return result;
}

static int listLength(const char *list)
{
    int length = 0;
    if (list != NULL) {
        while (list[length] != 0) {
            length += lstrlenA(list + length) + 1;
        }
        length++;
    }
    return length;
}

static BOOL storeNarrow(OPENFILENAMEA *dialog, const OPENFILENAMEW *from)
{
    int length = 0;
    /* More than one file when the folder ends before the first name. */
    if (from->nFileOffset > 0 && from->lpstrFile[from->nFileOffset - 1] == 0) {
        while (from->lpstrFile[length] != 0) {
            length += lstrlenW(from->lpstrFile + length) + 1;
        }
        length++;
    } else {
        length = lstrlenW(from->lpstrFile) + 1;
    }
    int size = WideCharToMultiByte(CP_ACP, 0, from->lpstrFile, length, NULL, 0, NULL, NULL);
    if (size <= 0 || (DWORD)size > dialog->nMaxFile) {
        if (dialog->nMaxFile >= 2) {
            dialog->lpstrFile[0] = (char)(size & 0xff);
            dialog->lpstrFile[1] = (char)(size >> 8);
        }
        return failWith(FNERR_BUFFERTOOSMALL);
    }
    WideCharToMultiByte(CP_ACP, 0, from->lpstrFile, length, dialog->lpstrFile, size, NULL, NULL);
    dialog->nFileOffset = (WORD)WideCharToMultiByte(CP_ACP, 0, from->lpstrFile, from->nFileOffset, NULL, 0, NULL, NULL);
    dialog->nFileExtension = (WORD)(from->nFileExtension > 0
        ? WideCharToMultiByte(CP_ACP, 0, from->lpstrFile, from->nFileExtension, NULL, 0, NULL, NULL) : 0);
    if (dialog->lpstrFileTitle != NULL && dialog->nMaxFileTitle > 0 && from->lpstrFile[from->nFileOffset - 1] != 0) {
        lstrcpynA(dialog->lpstrFileTitle, dialog->lpstrFile + dialog->nFileOffset, (int)dialog->nMaxFileTitle);
    }
    dialog->nFilterIndex = from->nFilterIndex;
    dialog->Flags = from->Flags;
    return TRUE;
}

static BOOL dialogA(OPENFILENAMEA *dialog, BOOL saving)
{
    if (dialog != NULL && dialog->lpstrFile != NULL && isOurs(dialog->Flags)) {
        OPENFILENAMEW converted;
        memset(&converted, 0, sizeof(converted));
        WCHAR *file = wide(dialog->lpstrFile, -1);
        WCHAR *filter = wide(dialog->lpstrFilter, listLength(dialog->lpstrFilter));
        WCHAR *folder = wide(dialog->lpstrInitialDir, -1);
        WCHAR *title = wide(dialog->lpstrTitle, -1);
        WCHAR *extension = wide(dialog->lpstrDefExt, -1);
        converted.lStructSize = sizeof(converted);
        converted.hwndOwner = dialog->hwndOwner;
        converted.lpstrFilter = filter;
        converted.nFilterIndex = dialog->nFilterIndex;
        converted.nMaxFile = dialog->nMaxFile > MAX_PATH ? dialog->nMaxFile : MAX_PATH;
        converted.lpstrFile = allocate((SIZE_T)converted.nMaxFile * sizeof(WCHAR));
        converted.lpstrInitialDir = folder;
        converted.lpstrTitle = title;
        converted.lpstrDefExt = extension;
        converted.Flags = dialog->Flags;
        BOOL unavailable = TRUE;
        BOOL result = FALSE;
        if (converted.lpstrFile != NULL) {
            if (file != NULL) {
                lstrcpynW(converted.lpstrFile, file, (int)converted.nMaxFile);
            }
            result = runPanel(&converted, saving, &unavailable) && storeNarrow(dialog, &converted);
        }
        release(converted.lpstrFile);
        release(file);
        release(filter);
        release(folder);
        release(title);
        release(extension);
        if (!unavailable) {
            return result;
        }
    }
    TlsSetValue(errorSlot, NULL);
    return ((FileDialogA)(void *)original(saving ? "GetSaveFileNameA" : "GetOpenFileNameA"))(dialog);
}

BOOL WINAPI GetOpenFileNameW(OPENFILENAMEW *dialog)
{
    return dialogW(dialog, FALSE);
}

BOOL WINAPI GetSaveFileNameW(OPENFILENAMEW *dialog)
{
    return dialogW(dialog, TRUE);
}

BOOL WINAPI GetOpenFileNameA(OPENFILENAMEA *dialog)
{
    return dialogA(dialog, FALSE);
}

BOOL WINAPI GetSaveFileNameA(OPENFILENAMEA *dialog)
{
    return dialogA(dialog, TRUE);
}

DWORD WINAPI CommDlgExtendedError(void)
{
    UINT_PTR error = (UINT_PTR)TlsGetValue(errorSlot);
    return error > 0 ? (DWORD)(error - 1) : ((ExtendedError)(void *)original("CommDlgExtendedError"))();
}

BOOL WINAPI LibraryMain(HINSTANCE library, DWORD reason, void *reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(library);
        errorSlot = TlsAlloc();
        return errorSlot != TLS_OUT_OF_INDEXES;
    }
    return TRUE;
}
