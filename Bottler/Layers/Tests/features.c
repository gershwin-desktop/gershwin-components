/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A Windows program that uses what makes Wine open Linux libraries: sound,
 * media, encrypted connections, name lookup, printing, OpenGL and Direct3D.
 * features.exe SOUND-FILE HOST PORT writes one line per feature, "ok" or "FAILED".
 */

#define COBJMACROS
#define INITGUID
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <mmsystem.h>
#include <winspool.h>
#include <winhttp.h>
#include <GL/gl.h>
#include <d3d11.h>
#include <dshow.h>
#include <stdio.h>

static int failures;

static void report(const char *feature, int worked, unsigned long detail)
{
    printf("%s %s (%lx)\n", worked ? "ok    " : "FAILED", feature, detail);
    fflush(stdout);
    failures += !worked;
}

static void testSound(void)
{
    WAVEFORMATEX format = { WAVE_FORMAT_PCM, 2, 44100, 176400, 4, 16, 0 };
    static char samples[176400 / 2];
    WAVEHDR header = { samples, sizeof(samples) };
    HWAVEOUT output = NULL;
    MMTIME position = { TIME_BYTES };
    MMRESULT result = waveOutOpen(&output, WAVE_MAPPER, &format, 0, 0, CALLBACK_NULL);

    if (result == MMSYSERR_NOERROR) {
        waveOutPrepareHeader(output, &header, sizeof(header));
        waveOutWrite(output, &header, sizeof(header));
        Sleep(1200);
        waveOutGetPosition(output, &position, sizeof(position));
        waveOutReset(output);
        waveOutClose(output);
    }
    report("sound", result == MMSYSERR_NOERROR && position.u.cb > 0, result);
}

static void testMedia(const char *path)
{
    IGraphBuilder *graph = NULL;
    IMediaSeeking *seeking = NULL;
    LONGLONG duration = 0;
    WCHAR wide[MAX_PATH];
    HRESULT result = CoCreateInstance(&CLSID_FilterGraph, NULL, CLSCTX_INPROC_SERVER, &IID_IGraphBuilder,
        (void **)&graph);

    MultiByteToWideChar(CP_UTF8, 0, path, -1, wide, MAX_PATH);
    if (SUCCEEDED(result)) {
        result = IGraphBuilder_RenderFile(graph, wide, NULL);
    }
    if (SUCCEEDED(result)) {
        IGraphBuilder_QueryInterface(graph, &IID_IMediaSeeking, (void **)&seeking);
        IMediaSeeking_GetDuration(seeking, &duration);
    }
    report("media", SUCCEEDED(result) && duration > 0, result);
}

static void testNetwork(const char *host, const char *port)
{
    WCHAR wide[256];
    WSADATA data;
    struct addrinfo *addresses = NULL;
    DWORD status = 0, size = sizeof(status);
    /* The test server signs its own certificate. */
    DWORD accepted = SECURITY_FLAG_IGNORE_UNKNOWN_CA | SECURITY_FLAG_IGNORE_CERT_CN_INVALID;
    HINTERNET session, connection, request;
    int found;

    WSAStartup(MAKEWORD(2, 2), &data);
    found = getaddrinfo(host, port, NULL, &addresses);
    report("name lookup", found == 0, found);
    MultiByteToWideChar(CP_UTF8, 0, host, -1, wide, 256);
    session = WinHttpOpen(L"features", WINHTTP_ACCESS_TYPE_NO_PROXY, NULL, NULL, 0);
    connection = WinHttpConnect(session, wide, atoi(port), 0);
    request = WinHttpOpenRequest(connection, L"GET", L"/", NULL, NULL, NULL, WINHTTP_FLAG_SECURE);
    WinHttpSetOption(request, WINHTTP_OPTION_SECURITY_FLAGS, &accepted, sizeof(accepted));
    if (WinHttpSendRequest(request, NULL, 0, NULL, 0, 0, 0) && WinHttpReceiveResponse(request, NULL)) {
        WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &size, NULL);
    }
    report("encrypted connection", status != 0, status ? status : GetLastError());
}

static void testPrinting(void)
{
    static char page[] = "A page printed by a Windows program\n";
    char name[256] = "";
    DWORD size = sizeof(name), written = 0;
    HANDLE printer = NULL;
    DOC_INFO_1A document = { "features", NULL, "RAW" };
    int found = GetDefaultPrinterA(name, &size) && OpenPrinterA(name, &printer, NULL);

    if (found && StartDocPrinterA(printer, 1, (BYTE *)&document)) {
        WritePrinter(printer, page, sizeof(page) - 1, &written);
        EndDocPrinter(printer);
        ClosePrinter(printer);
    }
    report("printing", written == sizeof(page) - 1, GetLastError());
}

static void testGraphics(void)
{
    PIXELFORMATDESCRIPTOR format = { sizeof(format), 1,
        PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER, PFD_TYPE_RGBA, 24 };
    HWND window = CreateWindowA("STATIC", "features", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 200, 200,
        NULL, NULL, NULL, NULL);
    HDC context = GetDC(window);
    HGLRC gl;
    ID3D11Device *device = NULL;
    HRESULT result;

    SetPixelFormat(context, ChoosePixelFormat(context, &format), &format);
    gl = wglCreateContext(context);
    wglMakeCurrent(context, gl);
    report("OpenGL", gl != NULL && glGetString(GL_RENDERER) != NULL, GetLastError());
    if (gl != NULL) {
        printf("       %s\n", glGetString(GL_RENDERER));
    }
    result = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, 0, NULL, 0, D3D11_SDK_VERSION, &device,
        NULL, NULL);
    report("Direct3D 11", SUCCEEDED(result), result);
}

int main(int count, char **arguments)
{
    if (count != 4) {
        fprintf(stderr, "features.exe SOUND-FILE HOST PORT\n");
        return 2;
    }
    CoInitialize(NULL);
    testSound();
    testMedia(arguments[1]);
    testNetwork(arguments[2], arguments[3]);
    testPrinting();
    testGraphics();
    return failures;
}
