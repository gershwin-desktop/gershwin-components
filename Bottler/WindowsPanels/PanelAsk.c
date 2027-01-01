/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What both kinds of dialogs need to have the desktop show a panel. */

#include "PanelInside.h"

enum {
    questionSize = 65536,
    answerSize = 1 << 20,
    commandLength = 1024,
    pollMilliseconds = 50,
    startMilliseconds = 10000
};

typedef char *(CDECL *UnixName)(const WCHAR *);
typedef WCHAR *(CDECL *WindowsName)(const char *);

enum Waiting { waitingAnswered, waitingQuit, waitingNotStarted };

/* The compiler calls them, and there is no C runtime. */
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

int memcmp(const void *first, const void *second, size_t count)
{
    const volatile BYTE *one = first;
    const volatile BYTE *other = second;
    for (; count > 0; count--, one++, other++) {
        if (*one != *other) {
            return *one < *other ? -1 : 1;
        }
    }
    return 0;
}

void *allocate(SIZE_T size)
{
    return HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, size);
}

void release(void *memory)
{
    if (memory != NULL) {
        HeapFree(GetProcessHeap(), 0, memory);
    }
}

FARPROC original(const char *name)
{
    return GetProcAddress(LoadLibraryW(L"winecomdlg32.dll"), name);
}

#pragma mark - The question

void addText(struct Question *question, const char *text)
{
    DWORD size = (DWORD)lstrlenA(text) + 1;
    if (size > questionSize - question->length) {
        question->full = TRUE;
        return;
    }
    memcpy(question->bytes + question->length, text, size);
    question->length += size;
}

void add(struct Question *question, const char *name, const WCHAR *value)
{
    addText(question, name);
    int size = WideCharToMultiByte(CP_UTF8, 0, value, -1, question->bytes + question->length,
                                   (int)(questionSize - question->length), NULL, NULL);
    if (size <= 0) {
        question->full = TRUE;
        return;
    }
    question->length += (DWORD)size;
}

void addNumber(struct Question *question, const char *name, UINT_PTR value)
{
    char digits[24];
    int place = sizeof(digits) - 1;
    digits[place] = 0;
    do {
        digits[--place] = (char)('0' + value % 10);
        value /= 10;
    } while (value != 0);
    addText(question, name);
    addText(question, digits + place);
}

static char *unixPath(const WCHAR *path)
{
    UnixName unixName = (UnixName)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "wine_get_unix_file_name");
    return unixName != NULL ? unixName(path) : NULL;
}

BOOL addFolder(struct Question *question, const WCHAR *folder)
{
    WCHAR full[MAX_PATH];
    DWORD length = GetFullPathNameW(folder, MAX_PATH, full, NULL);
    DWORD attributes = length > 0 && length < MAX_PATH ? GetFileAttributesW(full) : INVALID_FILE_ATTRIBUTES;
    char *name = attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0
        ? unixPath(full) : NULL;
    if (name == NULL) {
        return FALSE;
    }
    addText(question, "Folder");
    addText(question, name);
    release(name);
    return TRUE;
}

WCHAR *windowsPath(const char *path)
{
    WindowsName windowsName = (WindowsName)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),
                                                                  "wine_get_dos_file_name");
    return windowsName != NULL ? windowsName(path) : NULL;
}

#pragma mark - Asking

static HANDLE exchangeFile(WCHAR *path)
{
    WCHAR folder[MAX_PATH];
    if (GetTempPathW(MAX_PATH, folder) == 0 || GetTempFileNameW(folder, L"pan", 0, path) == 0) {
        return INVALID_HANDLE_VALUE;
    }
    return CreateFileW(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                       NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, NULL);
}

static BOOL appendArgument(WCHAR *command, const WCHAR *file)
{
    char *name = unixPath(file);
    int length = lstrlenW(command);
    int size = name != NULL ? MultiByteToWideChar(CP_UTF8, 0, name, -1, command + length + 2,
                                                  commandLength - length - 3) : 0;
    release(name);
    if (size == 0) {
        return FALSE;
    }
    command[length] = ' ';
    command[length + 1] = '"';
    lstrcatW(command, L"\"");
    return TRUE;
}

/* The files go by name, because Wine gives handles on to a program of this
   system only when it was itself started in a terminal. */
static BOOL startPanel(const WCHAR *questionPath, const WCHAR *answerPath)
{
    /* A path of this system, which Wine runs when it is named this way. */
    static const WCHAR prefix[] = L"\\\\?\\unix";
    enum { prefixLength = sizeof(prefix) / sizeof(WCHAR) - 1 };
    WCHAR path[prefixLength + MAX_PATH];
    memcpy(path, prefix, sizeof(prefix));
    DWORD length = GetEnvironmentVariableW(L"BOTTLER_PANEL_PROGRAM", path + prefixLength, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) {
        return FALSE;
    }
    for (WCHAR *place = path + prefixLength; *place != 0; place++) {
        if (*place == '/') {
            *place = '\\';
        }
    }
    /* Wine reports a missing program as started. */
    if (GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES) {
        return FALSE;
    }
    WCHAR *command = allocate(commandLength * sizeof(WCHAR));
    if (command == NULL) {
        return FALSE;
    }
    lstrcpyW(command, L"BottlerPanel");
    STARTUPINFOW start;
    PROCESS_INFORMATION process;
    memset(&start, 0, sizeof(start));
    memset(&process, 0, sizeof(process));
    start.cb = sizeof(start);
    BOOL started = appendArgument(command, questionPath) && appendArgument(command, answerPath)
        && CreateProcessW(path, command, NULL, NULL, FALSE, 0, NULL, NULL, &start, &process);
    release(command);
    if (process.hProcess != NULL) {
        CloseHandle(process.hProcess);
        CloseHandle(process.hThread);
    }
    return started;
}

/* The answer ends with the name End and an empty value. */
static BOOL isComplete(const char *bytes, DWORD length)
{
    return length >= 6 && bytes[length - 1] == 0 && bytes[length - 2] == 0 && bytes[length - 3] == 'd'
        && bytes[length - 4] == 'n' && bytes[length - 5] == 'E' && bytes[length - 6] == 0;
}

/* The program's windows go on drawing meanwhile, as below a dialog. */
static enum Waiting waitForAnswer(HANDLE output, char *answer)
{
    ULONGLONG began = GetTickCount64();
    for (;;) {
        MSG message;
        while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) {
                PostQuitMessage((int)message.wParam);
                return waitingQuit;
            }
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        OVERLAPPED start;
        DWORD length = 0;
        memset(&start, 0, sizeof(start));
        if (ReadFile(output, answer, answerSize, &length, &start) && isComplete(answer, length)) {
            return waitingAnswered;
        }
        if (length == 0 && GetTickCount64() - began > startMilliseconds) {
            return waitingNotStarted;
        }
        MsgWaitForMultipleObjects(0, NULL, FALSE, pollMilliseconds, QS_ALLINPUT);
    }
}

/* Gives the value after the last one given, NULL when there is no other. */
const char *nextValue(const char *answer, const char *name, const char *last)
{
    const char *place = last != NULL ? last + lstrlenA(last) + 1 : answer;
    while (lstrcmpA(place, "End") != 0) {
        const char *value = place + lstrlenA(place) + 1;
        if (lstrcmpA(place, name) == 0) {
            return value;
        }
        place = value + lstrlenA(value) + 1;
    }
    return NULL;
}

static enum Outcome ask(const struct Question *question, char *answer)
{
    enum Outcome outcome = outcomeUnavailable;
    WCHAR inputPath[MAX_PATH];
    WCHAR outputPath[MAX_PATH];
    HANDLE input = exchangeFile(inputPath);
    HANDLE output = exchangeFile(outputPath);
    DWORD written = 0;
    if (input != INVALID_HANDLE_VALUE && output != INVALID_HANDLE_VALUE
        && WriteFile(input, question->bytes, question->length, &written, NULL) && written == question->length
        && startPanel(inputPath, outputPath)) {
        enum Waiting waiting = waitForAnswer(output, answer);
        if (waiting == waitingQuit) {
            outcome = outcomeCancel;
        } else if (waiting == waitingAnswered) {
            const char *result = nextValue(answer, "Result", NULL);
            if (result != NULL && lstrcmpA(result, "OK") == 0) {
                outcome = outcomeOK;
            } else if (result != NULL && lstrcmpA(result, "Cancel") == 0) {
                outcome = outcomeCancel;
            }
        }
    }
    if (input != INVALID_HANDLE_VALUE) {
        CloseHandle(input);
    }
    if (output != INVALID_HANDLE_VALUE) {
        CloseHandle(output);
    }
    return outcome;
}

/* Wine's own text for it, in the person's language. */
static BOOL mayReplace(HWND owner, const WCHAR *title)
{
    enum { overwriteText = 119 };
    WCHAR text[300];
    if (LoadStringW(LoadLibraryW(L"winecomdlg32.dll"), overwriteText, text, 300) == 0) {
        return FALSE;
    }
    return MessageBoxW(owner, text, title, MB_YESNO | MB_ICONEXCLAMATION) == IDYES;
}

BOOL beginQuestion(struct Question *question)
{
    question->bytes = allocate(questionSize);
    question->length = 0;
    question->full = question->bytes == NULL;
    return !question->full;
}

enum Outcome askOwner(struct Question *question, HWND window, const WCHAR *title, char **answer)
{
    enum Outcome outcome = outcomeUnavailable;
    HWND owner = window != NULL ? GetAncestor(window, GA_ROOT) : NULL;
    if (owner != NULL) {
        addNumber(question, "Window", (UINT_PTR)GetPropW(owner, L"__wine_x11_whole_window"));
    }
    *answer = question->full ? NULL : allocate(answerSize);
    if (*answer != NULL) {
        BOOL enabled = owner != NULL && IsWindowEnabled(owner);
        do {
            if (enabled) {
                EnableWindow(owner, FALSE);
            }
            memset(*answer, 0, answerSize);
            outcome = ask(question, *answer);
            if (enabled) {
                EnableWindow(owner, TRUE);
                SetForegroundWindow(owner);
            }
        } while (outcome == outcomeOK && nextValue(*answer, "Exists", NULL) != NULL && !mayReplace(window, title));
    }
    release(question->bytes);
    question->bytes = NULL;
    return outcome;
}
