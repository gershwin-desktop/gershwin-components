/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The part that runs inside a Windows program, in the thread of the window
   whose menu it reads.  It is a guest there: it uses no C runtime, keeps no
   state but one record for each window, limits everything it does in amount
   and time, and leaves by itself when the helper has ended in any way. */

#include "MenuShared.h"

struct MenuWindow {
    struct MenuWindow *next;
    HWND window;
    WNDPROC original;
    BOOL unicode;
    BOOL hidden;
    BOOL busy;
    HANDLE helper;
    HANDLE wait;
};

struct Reader {
    struct MenuRequest *request;
    HWND window;
    ULONGLONG deadline;
    BOOL overflow;
};

struct Drawing {
    WCHAR *text;
    int length;
    int size;
};

static UINT requestMessage;
static struct MenuWindow *windows;
static SRWLOCK windowsLock = SRWLOCK_INIT;

static LRESULT CALLBACK windowProcedure(HWND window, UINT message, WPARAM wParam, LPARAM lParam);

/* The compiler calls it for zeroed structures, and there is no C runtime. */
void *memset(void *memory, int value, size_t count)
{
    volatile BYTE *byte = memory;
    while (count-- > 0) {
        *byte++ = (BYTE)value;
    }
    return memory;
}

#pragma mark - Records of windows

static struct MenuWindow *recordOfWindow(HWND window)
{
    AcquireSRWLockShared(&windowsLock);
    struct MenuWindow *record = windows;
    while (record != NULL && record->window != window) {
        record = record->next;
    }
    ReleaseSRWLockShared(&windowsLock);
    return record;
}

static void forgetHelper(struct MenuWindow *record)
{
    if (record->wait != NULL) {
        UnregisterWait(record->wait);
        record->wait = NULL;
    }
    if (record->helper != NULL) {
        CloseHandle(record->helper);
        record->helper = NULL;
    }
}

static void removeRecord(struct MenuWindow *record)
{
    AcquireSRWLockExclusive(&windowsLock);
    struct MenuWindow **link = &windows;
    while (*link != NULL && *link != record) {
        link = &(*link)->next;
    }
    if (*link != NULL) {
        *link = record->next;
    }
    ReleaseSRWLockExclusive(&windowsLock);
    forgetHelper(record);
    HeapFree(GetProcessHeap(), 0, record);
}

static WNDPROC currentProcedure(const struct MenuWindow *record)
{
    return (WNDPROC)(record->unicode ? GetWindowLongPtrW(record->window, GWLP_WNDPROC)
                                     : GetWindowLongPtrA(record->window, GWLP_WNDPROC));
}

static WNDPROC setProcedure(const struct MenuWindow *record, WNDPROC procedure)
{
    return (WNDPROC)(record->unicode
        ? SetWindowLongPtrW(record->window, GWLP_WNDPROC, (LONG_PTR)procedure)
        : SetWindowLongPtrA(record->window, GWLP_WNDPROC, (LONG_PTR)procedure));
}

/* Runs on a thread of the system, so it only tells the window's own. */
static VOID CALLBACK helperEnded(PVOID context, BOOLEAN timedOut)
{
    (void)timedOut;
    PostMessageW((HWND)context, requestMessage, MENU_HELPER_ENDED, 0);
}

static BOOL attach(HWND window, HANDLE helper)
{
    struct MenuWindow *record = recordOfWindow(window);
    if (record == NULL) {
        /* The window procedure lives in this library, which therefore has to
           stay for as long as the program runs. */
        HMODULE module;
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                                (LPCWSTR)(void *)windowProcedure, &module)) {
            return FALSE;
        }
        record = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(*record));
        if (record == NULL) {
            return FALSE;
        }
        record->window = window;
        record->unicode = IsWindowUnicode(window);
        record->original = currentProcedure(record);
        AcquireSRWLockExclusive(&windowsLock);
        record->next = windows;
        windows = record;
        ReleaseSRWLockExclusive(&windowsLock);
        if (setProcedure(record, windowProcedure) == NULL) {
            removeRecord(record);
            return FALSE;
        }
    }
    forgetHelper(record);
    record->helper = helper;
    if (!RegisterWaitForSingleObject(&record->wait, helper, helperEnded, window, INFINITE, WT_EXECUTEONLYONCE)) {
        record->wait = NULL;
        return FALSE;
    }
    return TRUE;
}

static void setBarHidden(struct MenuWindow *record, BOOL hidden)
{
    if (record->hidden == hidden) {
        return;
    }
    record->hidden = hidden;
    SetWindowPos(record->window, NULL, 0, 0, 0, 0,
                 SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

static void detach(HWND window)
{
    struct MenuWindow *record = recordOfWindow(window);
    if (record == NULL) {
        return;
    }
    setBarHidden(record, FALSE);
    record = recordOfWindow(window);
    if (record == NULL) {
        return;
    }
    /* When something else was put in front meanwhile, it calls this one and
       taking it out would break the chain; without a helper it does nothing. */
    if (currentProcedure(record) == windowProcedure) {
        setProcedure(record, record->original);
        removeRecord(record);
    } else {
        forgetHelper(record);
    }
}

#pragma mark - Reading

static void putByte(struct Reader *reader, char byte)
{
    struct MenuRequest *request = reader->request;
    if (request->textLength >= MENU_ANSWER_BYTES) {
        reader->overflow = TRUE;
        return;
    }
    request->text[request->textLength++] = byte;
}

static void putNumber(struct Reader *reader, DWORD number)
{
    char digits[10];
    int count = 0;
    do {
        digits[count++] = (char)('0' + number % 10);
        number /= 10;
    } while (number > 0);
    while (count > 0) {
        putByte(reader, digits[--count]);
    }
    putByte(reader, ' ');
}

static void putTitle(struct Reader *reader, const WCHAR *title)
{
    char bytes[MENU_MAX_TITLE * 3 + 1];
    int length = WideCharToMultiByte(CP_UTF8, 0, title, -1, bytes, sizeof(bytes), NULL, NULL);
    for (int i = 0; i < length - 1; i++) {
        char byte = bytes[i];
        /* Both start the part at the right edge of a menu. */
        if (byte == '\a') {
            byte = '\t';
        }
        /* A line is an item. */
        if ((unsigned char)byte < ' ' && byte != '\t') {
            byte = ' ';
        }
        putByte(reader, byte);
    }
    putByte(reader, '\n');
}

static int CALLBACK collectDrawnText(HDC context, HANDLETABLE *table, const ENHMETARECORD *record,
                                     int objects, LPARAM parameter)
{
    (void)context;
    (void)table;
    (void)objects;
    struct Drawing *drawing = (struct Drawing *)parameter;
    if (record->iType != EMR_EXTTEXTOUTW || record->nSize < sizeof(EMREXTTEXTOUTW)) {
        return 1;
    }
    const EMRTEXT *text = &((const EMREXTTEXTOUTW *)record)->emrtext;
    if ((text->fOptions & ETO_GLYPH_INDEX) || text->nChars == 0 || text->nChars > MENU_MAX_TITLE
        || text->offString > record->nSize || record->nSize - text->offString < text->nChars * sizeof(WCHAR)) {
        return 1;
    }
    if (drawing->length + (int)text->nChars + 2 > drawing->size) {
        return 0;
    }
    if (drawing->length > 0) {
        drawing->text[drawing->length++] = '\t';
    }
    const WCHAR *characters = (const WCHAR *)((const BYTE *)record + text->offString);
    for (DWORD i = 0; i < text->nChars; i++) {
        drawing->text[drawing->length++] = characters[i];
    }
    drawing->text[drawing->length] = 0;
    return 1;
}

/* Some programs draw their items and give them no title.  The words are
   taken from what such a program draws into a metafile. */
static void readDrawnTitle(HWND window, HMENU menu, const MENUITEMINFOW *item, WCHAR *title)
{
    HDC context = CreateEnhMetaFileW(NULL, NULL, NULL, NULL);
    if (context == NULL) {
        return;
    }
    DRAWITEMSTRUCT draw = { 0 };
    draw.CtlType = ODT_MENU;
    draw.itemID = item->wID;
    draw.itemAction = ODA_DRAWENTIRE;
    draw.hwndItem = (HWND)menu;
    draw.hDC = context;
    draw.rcItem.right = 400;
    draw.rcItem.bottom = 24;
    draw.itemData = item->dwItemData;
    SelectObject(context, GetStockObject(DEFAULT_GUI_FONT));
    SendMessageW(window, WM_DRAWITEM, 0, (LPARAM)&draw);
    HENHMETAFILE file = CloseEnhMetaFile(context);
    if (file != NULL) {
        struct Drawing drawing = { title, 0, MENU_MAX_TITLE };
        EnumEnhMetaFile(NULL, file, collectDrawnText, &drawing, &draw.rcItem);
        DeleteEnhMetaFile(file);
    }
}

static BOOL getItem(HMENU menu, int position, MENUITEMINFOW *item, WCHAR *title)
{
    title[0] = 0;
    item->cbSize = sizeof(*item);
    item->fMask = MIIM_FTYPE | MIIM_STATE | MIIM_ID | MIIM_SUBMENU | MIIM_STRING | MIIM_DATA;
    item->dwTypeData = title;
    item->cch = MENU_MAX_TITLE - 1;
    if (!GetMenuItemInfoW(menu, position, TRUE, item)) {
        return FALSE;
    }
    title[MENU_MAX_TITLE - 1] = 0;
    return TRUE;
}

/* Tells an item from another one that took its place before it was chosen. */
static DWORD markOfItem(const MENUITEMINFOW *item, const WCHAR *title)
{
    DWORD mark = 2166136261u;
    mark = (mark ^ item->wID) * 16777619u;
    mark = (mark ^ (item->hSubMenu != NULL)) * 16777619u;
    for (const WCHAR *character = title; *character != 0; character++) {
        mark = (mark ^ *character) * 16777619u;
    }
    return mark;
}

static void openMenu(HWND window, HMENU menu, int position)
{
    SendMessageW(window, WM_INITMENUPOPUP, (WPARAM)menu, MAKELPARAM(position, 0));
}

static void closeMenu(HWND window, HMENU menu)
{
    SendMessageW(window, WM_UNINITMENUPOPUP, (WPARAM)menu, 0);
}

static void readMenu(struct Reader *reader, HMENU menu, int depth)
{
    MENUITEMINFOW item = { 0 };
    WCHAR title[MENU_MAX_TITLE];
    /* The program may change the menu whenever it is told of a submenu, so
       the count is asked for each time and no item is taken for granted. */
    for (int i = 0; !reader->overflow && i < GetMenuItemCount(menu); i++) {
        if (reader->request->itemCount >= MENU_MAX_ITEMS || depth > MENU_MAX_DEPTH
            || GetTickCount64() > reader->deadline) {
            reader->overflow = TRUE;
            return;
        }
        if (!getItem(menu, i, &item, title)) {
            return;
        }
        DWORD mark = markOfItem(&item, title);
        DWORD flags = 0;
        if (item.fType & MFT_SEPARATOR) {
            flags |= ITEM_SEPARATOR;
            title[0] = 0;
        } else if ((item.fType & MFT_OWNERDRAW) && title[0] == 0) {
            readDrawnTitle(reader->window, menu, &item, title);
            flags |= ITEM_DRAWN;
        }
        if (item.fState & MFS_DISABLED) {
            flags |= ITEM_DISABLED;
        }
        if (item.fState & MFS_CHECKED) {
            flags |= ITEM_CHECKED;
        }
        if (item.fType & MFT_RADIOCHECK) {
            flags |= ITEM_RADIO;
        }
        if (item.hSubMenu != NULL) {
            flags |= ITEM_SUBMENU;
        }
        reader->request->itemCount++;
        putNumber(reader, (DWORD)depth);
        putNumber(reader, flags);
        putNumber(reader, mark);
        putTitle(reader, title);
        if (item.hSubMenu != NULL) {
            openMenu(reader->window, item.hSubMenu, i);
            readMenu(reader, item.hSubMenu, depth + 1);
            closeMenu(reader->window, item.hSubMenu);
        }
    }
}

/* A dialog of the program or a menu open in it has the input. */
static BOOL takesInput(HWND window)
{
    GUITHREADINFO info = { 0 };
    info.cbSize = sizeof(info);
    if (!IsWindowEnabled(window)) {
        return FALSE;
    }
    return !GetGUIThreadInfo(GetCurrentThreadId(), &info)
        || (info.flags & (GUI_INMENUMODE | GUI_POPUPMENUMODE | GUI_INMOVESIZE)) == 0;
}

static LONG readBar(HWND window, struct MenuRequest *request)
{
    HMENU menu = GetMenu(window);
    if (menu == NULL) {
        return RESULT_FAILED;
    }
    struct Reader reader = { request, window, GetTickCount64() + MENU_READ_MILLISECONDS, FALSE };
    SendMessageW(window, WM_INITMENU, (WPARAM)menu, 0);
    readMenu(&reader, menu, 0);
    return reader.overflow ? RESULT_TOO_LARGE : RESULT_OK;
}

#pragma mark - Choosing

/* The place of the item with this mark, or -1.  It is known as another one
   when the program put items in front of it since the menus were read. */
static int findItem(HMENU menu, int expected, DWORD mark, MENUITEMINFOW *item)
{
    WCHAR title[MENU_MAX_TITLE];
    if (getItem(menu, expected, item, title) && markOfItem(item, title) == mark) {
        return expected;
    }
    int count = GetMenuItemCount(menu);
    for (int i = 0; i < count && i < MENU_MAX_ITEMS; i++) {
        if (getItem(menu, i, item, title) && markOfItem(item, title) == mark) {
            return i;
        }
    }
    return -1;
}

static LONG chooseItem(HWND window, const struct MenuRequest *request)
{
    HMENU bar = GetMenu(window);
    HMENU opened[MENU_MAX_DEPTH + 1];
    int openedCount = 0;
    LONG result = RESULT_CHANGED;
    LONG length = request->pathLength;
    if (bar == NULL || length < 1 || length > MENU_MAX_DEPTH + 1) {
        return RESULT_FAILED;
    }
    /* The same steps as when a person opens the menus: a program sets the
       states of the items, and some fill the menu, only then. */
    SendMessageW(window, WM_INITMENU, (WPARAM)bar, 0);
    HMENU menu = bar;
    for (LONG i = 0; i < length - 1 && menu != NULL; i++) {
        menu = GetSubMenu(menu, request->path[i]);
        if (menu != NULL) {
            openMenu(window, menu, request->path[i]);
            opened[openedCount++] = menu;
        }
    }
    MENUITEMINFOW item = { 0 };
    int position = menu == NULL ? -1 : findItem(menu, request->path[length - 1], request->mark, &item);
    if (position >= 0 && item.hSubMenu == NULL && !(item.fType & MFT_SEPARATOR)) {
        if (item.fState & MFS_DISABLED) {
            result = RESULT_DISABLED;
        } else {
            MENUINFO own = { 0 };
            MENUINFO top = { 0 };
            own.cbSize = sizeof(own);
            own.fMask = MIM_STYLE;
            top.cbSize = sizeof(top);
            top.fMask = MIM_STYLE;
            GetMenuInfo(menu, &own);
            GetMenuInfo(bar, &top);
            BOOL posted = ((own.dwStyle | top.dwStyle) & MNS_NOTIFYBYPOS)
                ? PostMessageW(window, WM_MENUCOMMAND, (WPARAM)position, (LPARAM)menu)
                : PostMessageW(window, WM_COMMAND, MAKEWPARAM(item.wID, 0), 0);
            result = posted ? RESULT_OK : RESULT_FAILED;
        }
    }
    while (openedCount > 0) {
        closeMenu(window, opened[--openedCount]);
    }
    return result;
}

#pragma mark - Requests

static LONG carryOut(HWND window, struct MenuRequest *request)
{
    struct MenuWindow *record = recordOfWindow(window);
    if (request->operation == MENU_ATTACH) {
        return attach(window, (HANDLE)request->helper) ? RESULT_OK : RESULT_FAILED;
    }
    if (record == NULL) {
        return RESULT_FAILED;
    }
    switch (request->operation) {
    case MENU_READ:
    case MENU_CHOOSE: {
        /* The program answers while its own code runs in between, which may
           wait for messages and so come here a second time. */
        if (record->busy || !takesInput(window)) {
            return RESULT_BUSY;
        }
        record->busy = TRUE;
        LONG result = request->operation == MENU_READ ? readBar(window, request) : chooseItem(window, request);
        record = recordOfWindow(window);
        if (record != NULL) {
            record->busy = FALSE;
        }
        return result;
    }
    case MENU_HIDE_BAR:
        setBarHidden(record, TRUE);
        return RESULT_OK;
    case MENU_SHOW_BAR:
        setBarHidden(record, FALSE);
        return RESULT_OK;
    case MENU_DETACH:
        detach(window);
        return RESULT_OK;
    default:
        return RESULT_FAILED;
    }
}

static void answer(HWND window, HANDLE memory)
{
    struct MenuRequest *request = MapViewOfFile(memory, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(*request));
    if (request == NULL) {
        return;
    }
    if (InterlockedCompareExchange(&request->state, REQUEST_RUNNING, REQUEST_WAITING) == REQUEST_WAITING) {
        request->result = carryOut(window, request);
        InterlockedExchange(&request->state, REQUEST_DONE);
    }
    UnmapViewOfFile(request);
    CloseHandle(memory);
}

static LRESULT callOriginal(const struct MenuWindow *record, UINT message, WPARAM wParam, LPARAM lParam)
{
    return record->unicode ? CallWindowProcW(record->original, record->window, message, wParam, lParam)
                           : CallWindowProcA(record->original, record->window, message, wParam, lParam);
}

static LRESULT CALLBACK windowProcedure(HWND window, UINT message, WPARAM wParam, LPARAM lParam)
{
    struct MenuWindow *record = recordOfWindow(window);
    if (record == NULL) {
        return DefWindowProcW(window, message, wParam, lParam);
    }
    if (message == requestMessage) {
        if (wParam != MENU_HELPER_ENDED) {
            answer(window, (HANDLE)lParam);
        } else if (record->helper != NULL && WaitForSingleObject(record->helper, 0) == WAIT_OBJECT_0) {
            detach(window);
        }
        return 0;
    }
    if (message == WM_NCDESTROY) {
        /* The program may free the window's data in its last message, so
           the record goes first. */
        struct MenuWindow last = *record;
        removeRecord(record);
        return callOriginal(&last, message, wParam, lParam);
    }
    if (record->hidden) {
        /* Alt, F10 or a letter with Alt would open the menu where nobody sees
           it.  Alt+Space still opens the window's own menu. */
        if (message == WM_SYSCOMMAND && (wParam & 0xFFF0) == SC_KEYMENU && lParam != ' ') {
            return 0;
        }
        if (message == WM_NCCALCSIZE || message == WM_NCPAINT || message == WM_NCACTIVATE
            || message == WM_NCHITTEST) {
            /* The program keeps its menu, for its shortcuts and its own
               questions; only the code for the window's frame sees none. */
            LONG_PTR menu = GetWindowLongPtrW(window, GWLP_ID);
            SetWindowLongPtrW(window, GWLP_ID, 0);
            LRESULT result = callOriginal(record, message, wParam, lParam);
            if (GetWindowLongPtrW(window, GWLP_ID) == 0) {
                SetWindowLongPtrW(window, GWLP_ID, menu);
            }
            return result;
        }
    }
    return callOriginal(record, message, wParam, lParam);
}

/* In place only while the helper attaches a window: Wine keeps the hook of a
   helper that was killed, and this one then waits for a message nobody
   sends any more. */
__declspec(dllexport) LRESULT CALLBACK MenuHook(int code, WPARAM wParam, LPARAM lParam)
{
    if (code >= 0) {
        const CWPSTRUCT *sent = (const CWPSTRUCT *)lParam;
        if (sent->message == requestMessage && sent->wParam == MENU_ATTACH
            && recordOfWindow(sent->hwnd) == NULL) {
            answer(sent->hwnd, (HANDLE)sent->lParam);
        }
    }
    return CallNextHookEx(NULL, code, wParam, lParam);
}

BOOL WINAPI LibraryMain(HINSTANCE module, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(module);
        requestMessage = RegisterWindowMessageW(MENU_MESSAGE_NAME);
    }
    return requestMessage != 0;
}
