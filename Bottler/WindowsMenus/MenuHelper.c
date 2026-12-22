/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Runs beside a Windows program and passes its menus on.  It writes lines to
   its standard output and reads lines from its standard input:

     menu SERIAL WINDOW XWINDOW ENABLED COUNT, then COUNT lines of items,
         each "DEPTH FLAGS MARK TITLE"
     gone WINDOW           it has no menu any more or is not on screen
     enabled WINDOW 0|1    a dialog holds its input, or no longer
     active WINDOW         the program's window in front, 0 for none
     other                 there are menus only the other helper can read
     done SERIAL WINDOW RESULT   an answer without a menu

     read SERIAL WINDOW
     choose SERIAL WINDOW MARK POSITION...
     hide WINDOW, show WINDOW    the menu bar inside the window

   SERIAL is 0 when nobody asked.  The end of the input ends the helper, and
   every window gets its menu bar back.  One helper reads the menus of 32-bit
   programs and one those of 64-bit programs. */

#include "MenuShared.h"
#include <winternl.h>

#define MAX_WINDOWS 64
#define ANSWER_MILLISECONDS 300
#define COMPLETE_MILLISECONDS 700
#define SCAN_MILLISECONDS 1000
#define FIRST_RETRY_MILLISECONDS 250
#define LAST_RETRY_MILLISECONDS 8000
#define MISSING_MILLISECONDS 150
#define LINE_BYTES 256
#define WM_LINE (WM_APP + 1)

/* Not in the public headers: makes Wine not wait for this process, and gives
   the event that tells when the last program of the person has ended. */
#define PROCESS_MAKE_SYSTEM ((PROCESSINFOCLASS)1000)

struct Window {
    HWND window;
    HMENU menu;
    UINT_PTR xWindow;
    BOOL seen;
    BOOL attached;
    BOOL told;
    BOOL enabled;
    BOOL wantHidden;
    BOOL hidden;
    ULONGLONG nextTry;
    DWORD retry;
    /* Since when it has no menu, or 0. */
    ULONGLONG missingSince;
};

static struct Window windows[MAX_WINDOWS];
static int windowCount;
static HMODULE library;
static HOOKPROC hook;
static UINT requestMessage;
static HANDLE output;
static BOOL scanDue;
static BOOL otherTold;
static BOOL otherSeen;
static HWND activeWindow;

/* The compiler calls them for structures, and there is no C runtime. */
void *memset(void *memory, int value, size_t count)
{
    volatile BYTE *byte = memory;
    while (count-- > 0) {
        *byte++ = (BYTE)value;
    }
    return memory;
}

void *memcpy(void *target, const void *source, size_t count)
{
    volatile BYTE *to = target;
    const BYTE *from = source;
    while (count-- > 0) {
        *to++ = *from++;
    }
    return target;
}

#pragma mark - Lines

static void writeBytes(const char *bytes, DWORD count)
{
    while (count > 0) {
        DWORD written = 0;
        if (!WriteFile(output, bytes, count, &written, NULL) || written == 0) {
            PostQuitMessage(0);
            return;
        }
        bytes += written;
        count -= written;
    }
}

static void writeLine(const char *format, ...)
{
    char line[LINE_BYTES];
    va_list arguments;
    va_start(arguments, format);
    int length = wvsprintfA(line, format, arguments);
    va_end(arguments);
    line[length++] = '\n';
    writeBytes(line, (DWORD)length);
}

/* The next number of a line; anything else ends it. */
static BOOL readNumber(const char **text, DWORD *number)
{
    const char *from = *text;
    ULONGLONG value = 0;
    while (*from == ' ') {
        from++;
    }
    if (*from < '0' || *from > '9') {
        return FALSE;
    }
    while (*from >= '0' && *from <= '9') {
        value = value * 10 + (ULONGLONG)(*from++ - '0');
        if (value > 0xFFFFFFFFu) {
            return FALSE;
        }
    }
    *text = from;
    *number = (DWORD)value;
    return TRUE;
}

/* Moves text past word and tells whether it was there. */
static BOOL readWord(const char **text, const char *word)
{
    const char *from = *text;
    while (*word != 0) {
        if (*from++ != *word++) {
            return FALSE;
        }
    }
    if (*from != ' ') {
        return FALSE;
    }
    *text = from;
    return TRUE;
}

/* The input is waited for on a thread of its own, since a pipe cannot be
   waited for together with messages. */
static DWORD WINAPI readInput(LPVOID parameter)
{
    DWORD mainThread = (DWORD)(ULONG_PTR)parameter;
    HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
    char *line = NULL;
    int length = 0;
    char byte;
    DWORD count;
    while (ReadFile(input, &byte, 1, &count, NULL) && count == 1) {
        if (line == NULL) {
            line = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, LINE_BYTES);
            length = 0;
            if (line == NULL) {
                break;
            }
        }
        if (byte == '\n') {
            PostThreadMessageW(mainThread, WM_LINE, 0, (LPARAM)line);
            line = NULL;
        } else if (length < LINE_BYTES - 1) {
            line[length++] = byte;
        } else {
            break;
        }
    }
    PostThreadMessageW(mainThread, WM_QUIT, 0, 0);
    return 0;
}

#pragma mark - Asking a window

/* A copy of a handle for the program that owns the window. */
static HANDLE giveHandle(HANDLE process, HANDLE handle, DWORD access, DWORD options)
{
    HANDLE copy = NULL;
    if (!DuplicateHandle(GetCurrentProcess(), handle, process, &copy, access, FALSE, options)) {
        return NULL;
    }
    return copy;
}

/* The memory for one question, to be given back with endRequest(). */
static struct MenuRequest *newRequest(LONG operation, HANDLE *memory)
{
    *memory = CreateFileMappingW(INVALID_HANDLE_VALUE, NULL, PAGE_READWRITE, 0, sizeof(struct MenuRequest), NULL);
    if (*memory == NULL) {
        return NULL;
    }
    struct MenuRequest *request = MapViewOfFile(*memory, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(*request));
    if (request == NULL) {
        CloseHandle(*memory);
        return NULL;
    }
    request->operation = operation;
    return request;
}

static void endRequest(struct MenuRequest *request, HANDLE memory)
{
    UnmapViewOfFile(request);
    CloseHandle(memory);
}

/* FALSE when the window did not answer in time.  A question that was not
   begun by then is withdrawn. */
static BOOL ask(HWND window, struct MenuRequest *request, HANDLE memory)
{
    DWORD processId = 0;
    DWORD_PTR ignored;
    DWORD thread = GetWindowThreadProcessId(window, &processId);
    HANDLE process = OpenProcess(PROCESS_DUP_HANDLE, FALSE, processId);
    if (thread == 0 || process == NULL) {
        return FALSE;
    }
    HANDLE given = giveHandle(process, memory, 0, DUPLICATE_SAME_ACCESS);
    HHOOK installed = NULL;
    BOOL ready = given != NULL;
    if (ready && request->operation == MENU_ATTACH) {
        request->helper = (UINT_PTR)giveHandle(process, GetCurrentProcess(), SYNCHRONIZE, 0);
        installed = SetWindowsHookExW(WH_CALLWNDPROC, hook, library, thread);
        ready = request->helper != 0 && installed != NULL;
    }
    CloseHandle(process);
    ULONGLONG end = GetTickCount64() + COMPLETE_MILLISECONDS;
    if (ready) {
        SendMessageTimeoutW(window, requestMessage, (WPARAM)request->operation, (LPARAM)given,
                            SMTO_ABORTIFHUNG, ANSWER_MILLISECONDS, &ignored);
    }
    if (installed != NULL) {
        UnhookWindowsHookEx(installed);
    }
    if (InterlockedCompareExchange(&request->state, REQUEST_CANCELLED, REQUEST_WAITING) == REQUEST_WAITING) {
        return FALSE;
    }
    while (request->state != REQUEST_DONE && GetTickCount64() < end) {
        Sleep(5);
    }
    return request->state == REQUEST_DONE;
}

static BOOL askSimple(HWND window, LONG operation)
{
    HANDLE memory;
    struct MenuRequest *request = newRequest(operation, &memory);
    if (request == NULL) {
        return FALSE;
    }
    BOOL done = ask(window, request, memory) && request->result == RESULT_OK;
    endRequest(request, memory);
    return done;
}

static UINT number(HWND window)
{
    /* Windows' handles fit into 32 bits in every kind of program. */
    return (UINT)(ULONG_PTR)window;
}

static const char *resultName(LONG result)
{
    switch (result) {
    case RESULT_OK:
        return "ok";
    case RESULT_BUSY:
        return "busy";
    case RESULT_DISABLED:
        return "disabled";
    case RESULT_CHANGED:
        return "changed";
    case RESULT_TOO_LARGE:
        return "large";
    default:
        return "failed";
    }
}

/* Reads the menu and writes it down, or why there is none when somebody
   asked.  TRUE when there was one. */
static BOOL tellMenu(struct Window *entry, DWORD serial)
{
    HANDLE memory;
    const char *result = "silent";
    BOOL told = FALSE;
    struct MenuRequest *request = newRequest(MENU_READ, &memory);
    if (request == NULL) {
        return FALSE;
    }
    if (ask(entry->window, request, memory)) {
        result = resultName(request->result);
        told = request->result == RESULT_OK && request->itemCount > 0
            && request->textLength >= 0 && request->textLength <= MENU_ANSWER_BYTES;
    }
    if (told) {
        writeLine("menu %u %u %u %u %u", serial, number(entry->window), (UINT)entry->xWindow,
                  (UINT)entry->enabled, (UINT)request->itemCount);
        writeBytes(request->text, (DWORD)request->textLength);
        entry->told = TRUE;
    } else if (serial != 0) {
        writeLine("done %u %u %s", serial, number(entry->window), result);
    }
    endRequest(request, memory);
    return told;
}

#pragma mark - Finding windows

static struct Window *entryOfWindow(HWND window)
{
    for (int i = 0; i < windowCount; i++) {
        if (windows[i].window == window) {
            return &windows[i];
        }
    }
    return NULL;
}

/* A program can be read only by the helper built as it is. */
static BOOL isOwnKind(DWORD processId)
{
    BOOL own = FALSE;
    BOOL program = FALSE;
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, processId);
    if (process == NULL) {
        return FALSE;
    }
    BOOL known = IsWow64Process(process, &program) && IsWow64Process(GetCurrentProcess(), &own);
    CloseHandle(process);
    return known && own == program;
}

/* The library takes the menu away for the moments in which the frame of the
   window is drawn, and a program may exchange it.  Only a menu that stays
   away is gone. */
static BOOL isMissingForLong(struct Window *entry)
{
    ULONGLONG now = GetTickCount64();
    if (entry->missingSince == 0) {
        entry->missingSince = now;
    }
    return now - entry->missingSince >= MISSING_MILLISECONDS;
}

static BOOL CALLBACK noteWindow(HWND window, LPARAM parameter)
{
    (void)parameter;
    DWORD processId = 0;
    HMENU menu = GetMenu(window);
    struct Window *entry = entryOfWindow(window);
    if (!IsWindowVisible(window)) {
        return TRUE;
    }
    if (menu == NULL) {
        if (entry != NULL) {
            entry->seen = !isMissingForLong(entry);
        }
        return TRUE;
    }
    /* The window as the desktop knows it, which Wine notes there. */
    UINT_PTR xWindow = (UINT_PTR)GetPropW(window, L"__wine_x11_whole_window");
    if (xWindow == 0) {
        return TRUE;
    }
    if (entry == NULL) {
        GetWindowThreadProcessId(window, &processId);
        if (!isOwnKind(processId)) {
            otherSeen = TRUE;
            return TRUE;
        }
        if (windowCount == MAX_WINDOWS) {
            return FALSE;
        }
        entry = &windows[windowCount++];
        memset(entry, 0, sizeof(*entry));
        entry->window = window;
        entry->retry = FIRST_RETRY_MILLISECONDS;
    }
    if (entry->menu != menu || entry->xWindow != xWindow) {
        entry->menu = menu;
        entry->xWindow = xWindow;
        entry->told = FALSE;
        entry->nextTry = 0;
    }
    entry->missingSince = 0;
    entry->seen = TRUE;
    return TRUE;
}

static void removeEntry(int index)
{
    struct Window entry = windows[index];
    windows[index] = windows[--windowCount];
    if (entry.attached && IsWindow(entry.window)) {
        askSimple(entry.window, MENU_DETACH);
    }
    writeLine("gone %u", number(entry.window));
}

static void updateEntry(struct Window *entry)
{
    BOOL enabled = IsWindowEnabled(entry->window) != 0;
    if (entry->enabled != enabled) {
        entry->enabled = enabled;
        /* It did not answer behind the dialog, and may do so now. */
        entry->nextTry = 0;
        entry->retry = FIRST_RETRY_MILLISECONDS;
        if (entry->told) {
            writeLine("enabled %u %u", number(entry->window), (UINT)enabled);
        }
    }
    if (GetTickCount64() < entry->nextTry) {
        return;
    }
    BOOL complete = TRUE;
    if (!entry->attached) {
        entry->attached = askSimple(entry->window, MENU_ATTACH);
    }
    if (entry->attached && !entry->told) {
        complete = tellMenu(entry, 0);
    }
    if (entry->attached && entry->hidden != entry->wantHidden) {
        if (askSimple(entry->window, entry->wantHidden ? MENU_HIDE_BAR : MENU_SHOW_BAR)) {
            entry->hidden = entry->wantHidden;
        } else {
            complete = FALSE;
        }
    }
    if (entry->attached && complete) {
        entry->retry = FIRST_RETRY_MILLISECONDS;
        entry->nextTry = 0;
        return;
    }
    /* It is starting, busy, or not one that answers: asked ever more
       seldom, so it costs nothing. */
    entry->nextTry = GetTickCount64() + entry->retry;
    if (entry->retry < LAST_RETRY_MILLISECONDS) {
        entry->retry *= 2;
    }
}

/* The window with a menu that is in front, or that the dialog in front
   belongs to. */
static HWND windowInFront(void)
{
    HWND window = GetForegroundWindow();
    for (int i = 0; window != NULL && i < MENU_MAX_DEPTH; i++) {
        if (entryOfWindow(window) != NULL) {
            return window;
        }
        window = GetWindow(window, GW_OWNER);
    }
    return NULL;
}

static void scan(void)
{
    scanDue = FALSE;
    otherSeen = FALSE;
    for (int i = 0; i < windowCount; i++) {
        windows[i].seen = FALSE;
    }
    EnumWindows(noteWindow, 0);
    for (int i = windowCount - 1; i >= 0; i--) {
        if (!windows[i].seen) {
            removeEntry(i);
        }
    }
    if (otherSeen && !otherTold) {
        otherTold = TRUE;
        writeLine("other");
    }
    for (int i = 0; i < windowCount; i++) {
        updateEntry(&windows[i]);
    }
    HWND front = windowInFront();
    if (front != activeWindow) {
        activeWindow = front;
        writeLine("active %u", number(front));
    }
}

static DWORD timeToNextScan(void)
{
    ULONGLONG now = GetTickCount64();
    ULONGLONG wait = scanDue ? 0 : SCAN_MILLISECONDS;
    for (int i = 0; i < windowCount; i++) {
        if (windows[i].missingSince != 0 && wait > MISSING_MILLISECONDS) {
            wait = MISSING_MILLISECONDS;
        }
        if (windows[i].nextTry != 0) {
            ULONGLONG rest = windows[i].nextTry > now ? windows[i].nextTry - now : 0;
            wait = rest < wait ? rest : wait;
        }
    }
    return (DWORD)wait;
}

/* Only notes that something changed: many come at once. */
static VOID CALLBACK windowEvent(HWINEVENTHOOK source, DWORD event, HWND window, LONG object, LONG child,
                                 DWORD thread, DWORD time)
{
    (void)source;
    (void)event;
    (void)child;
    (void)thread;
    (void)time;
    if (object == OBJID_WINDOW && window != NULL) {
        scanDue = TRUE;
    }
}

#pragma mark - Orders

static void carryOut(const char *line)
{
    DWORD serial = 0;
    DWORD window = 0;
    BOOL read = readWord(&line, "read");
    BOOL choose = !read && readWord(&line, "choose");
    BOOL hide = !read && !choose && readWord(&line, "hide");
    BOOL show = !read && !choose && !hide && readWord(&line, "show");
    if ((read || choose) && !readNumber(&line, &serial)) {
        return;
    }
    if (!(read || choose || hide || show) || !readNumber(&line, &window)) {
        return;
    }
    struct Window *entry = entryOfWindow((HWND)(ULONG_PTR)window);
    if (hide || show) {
        if (entry != NULL) {
            entry->wantHidden = hide;
            entry->nextTry = 0;
            scanDue = TRUE;
        }
        return;
    }
    if (entry == NULL || !entry->attached) {
        writeLine("done %u %u failed", serial, window);
        return;
    }
    if (read) {
        tellMenu(entry, serial);
        return;
    }
    HANDLE memory;
    struct MenuRequest *request = newRequest(MENU_CHOOSE, &memory);
    if (request == NULL) {
        writeLine("done %u %u failed", serial, window);
        return;
    }
    const char *result = "failed";
    DWORD position;
    if (readNumber(&line, &request->mark)) {
        while (request->pathLength <= MENU_MAX_DEPTH && readNumber(&line, &position)) {
            request->path[request->pathLength++] = (LONG)position;
        }
        result = ask(entry->window, request, memory) ? resultName(request->result) : "silent";
    }
    writeLine("done %u %u %s", serial, window, result);
    endRequest(request, memory);
}

#pragma mark - The process

static BOOL loadLibraryBesideProgram(void)
{
#ifdef _WIN64
    static const WCHAR name[] = L"MenuInside64.dll";
#else
    static const WCHAR name[] = L"MenuInside32.dll";
#endif
    WCHAR path[MAX_PATH];
    DWORD length = GetModuleFileNameW(NULL, path, MAX_PATH);
    while (length > 0 && path[length - 1] != '\\') {
        length--;
    }
    if (length == 0 || length + sizeof(name) / sizeof(WCHAR) > MAX_PATH) {
        return FALSE;
    }
    lstrcpyW(path + length, name);
    library = LoadLibraryW(path);
    hook = library == NULL ? NULL : (HOOKPROC)(void *)GetProcAddress(library, "MenuHook");
    return hook != NULL;
}

/* Until the input ends or the last program has. */
static void serve(HANDLE programsEnded)
{
    for (;;) {
        MSG message;
        DWORD woken = MsgWaitForMultipleObjects(1, &programsEnded, FALSE, timeToNextScan(), QS_ALLINPUT);
        if (woken == WAIT_OBJECT_0 || woken == WAIT_FAILED) {
            return;
        }
        while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) {
                return;
            }
            if (message.message == WM_LINE) {
                carryOut((const char *)message.lParam);
                HeapFree(GetProcessHeap(), 0, (LPVOID)message.lParam);
            } else {
                DispatchMessageW(&message);
            }
        }
        if (timeToNextScan() == 0 || woken == WAIT_TIMEOUT) {
            scan();
        }
    }
}

void start(void)
{
    static const DWORD events[] = { EVENT_OBJECT_SHOW, EVENT_OBJECT_HIDE, EVENT_SYSTEM_FOREGROUND,
                                    EVENT_OBJECT_STATECHANGE };
    HWINEVENTHOOK hooks[sizeof(events) / sizeof(events[0])];
    HANDLE programsEnded = NULL;
    MSG message;
    output = GetStdHandle(STD_OUTPUT_HANDLE);
    requestMessage = RegisterWindowMessageW(MENU_MESSAGE_NAME);
    /* The thread needs its message queue before it is sent lines. */
    PeekMessageW(&message, NULL, 0, 0, PM_NOREMOVE);
    if (requestMessage == 0 || !loadLibraryBesideProgram()
        || NtSetInformationProcess(GetCurrentProcess(), PROCESS_MAKE_SYSTEM, &programsEnded,
                                   sizeof(HANDLE *)) != 0) {
        ExitProcess(1);
    }
    HANDLE thread = CreateThread(NULL, 0, readInput, (LPVOID)(ULONG_PTR)GetCurrentThreadId(), 0, NULL);
    if (thread == NULL) {
        ExitProcess(1);
    }
    for (int i = 0; i < (int)(sizeof(events) / sizeof(events[0])); i++) {
        hooks[i] = SetWinEventHook(events[i], events[i], NULL, windowEvent, 0, 0,
                                   WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
    }
    scanDue = TRUE;
    serve(programsEnded);
    for (int i = 0; i < (int)(sizeof(events) / sizeof(events[0])); i++) {
        UnhookWinEvent(hooks[i]);
    }
    /* A window that does not answer now gets its bar back from the library,
       which waits for the end of this process. */
    for (int i = 0; i < windowCount; i++) {
        if (windows[i].attached && IsWindow(windows[i].window)) {
            askSimple(windows[i].window, MENU_DETACH);
        }
    }
    ExitProcess(0);
}
