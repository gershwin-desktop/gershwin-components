/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef RDP_LIBRARY_TYPES_H
#define RDP_LIBRARY_TYPES_H

#include <stddef.h>
#include <stdint.h>

/*
 * What Remote Desktop uses of FreeRDP's binary interface, declared here so
 * that building does not need the library or its headers. FreeRDP numbers the
 * 8-byte slots of its public structures and keeps them within a major
 * version; versions 2 and 3 differ only where a type below says so.
 * Plain C: Tests/Unit/RDPLayout.c compares it with the real headers.
 */

// FreeRDP's own BOOL, which is wider than the one of Objective-C
typedef int32_t RDPLibBool;

#define RDP_LIB_SLOT __attribute__((aligned(8)))

typedef struct RDPLibInstance RDPLibInstance;
typedef struct RDPLibContext RDPLibContext;

typedef struct
{
    uint8_t objectType;
    int32_t x;
    int32_t y;
    int32_t w;
    int32_t h;
    RDPLibBool null;
} RDPLibRegion;

typedef struct
{
    uint32_t count;
    int32_t invalidCount;
    RDPLibRegion *invalid;
    RDPLibRegion *invalidRegions;
} RDPLibWindow;

typedef struct
{
    void *selectedObject;
    uint32_t format;
    uint32_t backgroundColor;
    uint32_t textColor;
    void *brush;
    RDPLibRegion *clip;
    void *pen;
    RDPLibWindow *window;
} RDPLibDrawingContext;

#define RDP_LIB_BITMAP_START \
    size_t size; \
    void *functions[5]; \
    uint32_t paddingA[16 - 6]; \
    uint32_t values[9]; \
    uint8_t *data;

#define RDP_LIB_BITMAP_END \
    RDPLibBool compressed; \
    RDPLibBool ephemeral; \
    uint32_t paddingC[64 - 34]; \
    RDPLibDrawingContext *drawingContext;

typedef struct
{
    RDP_LIB_BITMAP_START
    uint32_t paddingB[32 - 26];
    RDP_LIB_BITMAP_END
} RDPLibBitmap2;

typedef struct
{
    RDP_LIB_BITMAP_START
    uint64_t key;
    uint32_t paddingB[32 - 27];
    RDP_LIB_BITMAP_END
} RDPLibBitmap3;

typedef struct
{
    RDPLibContext *context;
    int32_t width;
    int32_t height;
    uint32_t stride;
    uint32_t format;
    uint32_t cursorX;
    uint32_t cursorY;
    RDPLibDrawingContext *drawingContext;
    void *primary;
    void *drawing;
    uint32_t bitmapSize;
    uint32_t bitmapStride;
    uint8_t *primaryBuffer;
} RDPLibGraphics;

typedef struct
{
    RDPLibContext *context;
    uint32_t paddingA[16 - 1];
    RDPLibBool (*beginPaint)(RDPLibContext *context);
    RDPLibBool (*endPaint)(RDPLibContext *context);
} RDPLibUpdate;

struct RDPLibContext
{
    RDP_LIB_SLOT RDPLibInstance *instance;
    uint64_t slots1[33 - 1];
    RDP_LIB_SLOT RDPLibGraphics *graphics;
    uint64_t slots34[38 - 34];
    RDP_LIB_SLOT void *input;
    RDP_LIB_SLOT RDPLibUpdate *update;
    RDP_LIB_SLOT void *settings;
    uint64_t slots41[128 - 41];
};

struct RDPLibInstance
{
    RDP_LIB_SLOT RDPLibContext *context;
    uint64_t slots1[32 - 1];
    RDP_LIB_SLOT size_t contextSize;
    uint64_t slots33[48 - 33];
    RDP_LIB_SLOT RDPLibBool (*preConnect)(RDPLibInstance *instance);
    RDP_LIB_SLOT RDPLibBool (*postConnect)(RDPLibInstance *instance);
    RDP_LIB_SLOT RDPLibBool (*authenticate)(RDPLibInstance *instance, char **username,
                                            char **password, char **domain);
    uint64_t slots51[55 - 51];
    RDP_LIB_SLOT void (*postDisconnect)(RDPLibInstance *instance);
};

enum
{
    RDPLibLogLevelTrace = 0,

    RDPLibPixelFormatBGRA32 = 0x20048888,

    RDPLibKeyExtended = 0x0100,
    RDPLibKeyDown = 0x4000,
    RDPLibKeyRelease = 0x8000,

    RDPLibPointerMove = 0x0800,
    RDPLibPointerButton1 = 0x1000,
    RDPLibPointerButton2 = 0x2000,
    RDPLibPointerButton3 = 0x4000,
    RDPLibPointerDown = 0x8000,

    RDPLibErrorAuthenticationFailed = 0x00020009,
    RDPLibErrorLogonFailure = 0x00020014,
    RDPLibErrorWrongPassword = 0x00020015
};

#endif
