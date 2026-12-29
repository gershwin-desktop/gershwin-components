/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A Windows program with a notification area icon, run with Wine, which
   docks it in the X system tray (XEmbed): check-wine-tray.sh builds it with
   winegcc.  A left click on the icon prints "left click"; a right click
   opens a menu (Hello, Quit) and prints "menu N" for the item chosen;
   Quit ends the program, and its icon with it. */

#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

#define WM_TRAY (WM_APP + 1)

static NOTIFYICONDATAW icon;

static void say(const char *text, int number)
{
    if (number >= 0) {
        printf("%s %d\n", text, number);
    } else {
        printf("%s\n", text);
    }
    fflush(stdout);
}

static LRESULT CALLBACK window_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam)
{
    if (message == WM_TRAY) {
        if (lparam == WM_LBUTTONUP) {
            say("left click", -1);
        } else if (lparam == WM_RBUTTONUP) {
            POINT point;
            HMENU menu = CreatePopupMenu();
            AppendMenuW(menu, MF_STRING, 1, L"Hello");
            AppendMenuW(menu, MF_STRING, 2, L"Quit");
            GetCursorPos(&point);
            SetForegroundWindow(window);
            int chosen = TrackPopupMenu(menu, TPM_RETURNCMD, point.x, point.y, 0, window, NULL);
            DestroyMenu(menu);
            say("menu", chosen);
            if (chosen == 2) {
                PostQuitMessage(0);
            }
        }
        return 0;
    }
    if (message == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window, message, wparam, lparam);
}

int main(void)
{
    WNDCLASSW type = {0};
    type.lpfnWndProc = window_proc;
    type.lpszClassName = L"WineTray";
    RegisterClassW(&type);
    HWND window = CreateWindowW(L"WineTray", L"Wine Tray", 0, 0, 0, 0, 0, NULL, NULL, NULL, NULL);
    icon.cbSize = sizeof(icon);
    icon.hWnd = window;
    icon.uID = 1;
    icon.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
    icon.uCallbackMessage = WM_TRAY;
    icon.hIcon = LoadIconW(NULL, (LPCWSTR)IDI_INFORMATION);
    lstrcpyW(icon.szTip, L"Wine Tray");
    Shell_NotifyIconW(NIM_ADD, &icon);
    say("added", -1);
    MSG message;
    while (GetMessageW(&message, NULL, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    Shell_NotifyIconW(NIM_DELETE, &icon);
    say("quit", -1);
    return 0;
}
