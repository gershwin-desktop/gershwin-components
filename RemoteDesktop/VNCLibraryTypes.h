/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef VNC_LIBRARY_TYPES_H
#define VNC_LIBRARY_TYPES_H

#include <stddef.h>
#include <stdint.h>
#include <zlib.h>

/*
 * What Remote Desktop uses of libvncclient's binary interface (ABI version 1),
 * declared here so that building does not need the library or its headers.
 * Plain C: Tests/Unit/VNCLayout.c compares it with the real header.
 */

typedef int8_t VNCLibBool;

typedef struct VNCLibClient VNCLibClient;

typedef struct
{
    uint8_t bitsPerPixel;
    uint8_t depth;
    uint8_t bigEndian;
    uint8_t trueColor;
    uint16_t redMax;
    uint16_t greenMax;
    uint16_t blueMax;
    uint8_t redShift;
    uint8_t greenShift;
    uint8_t blueShift;
    uint8_t padding1;
    uint16_t padding2;
} VNCLibPixelFormat;

enum { VNCLibCredentialTypeUser = 2 };

// The library frees the structure and both strings
typedef union
{
    struct
    {
        char *files[4];
        uint8_t verifyMode;
        uint8_t *expectedFingerprint;
    } certificate;
    struct
    {
        char *username;
        char *password;
    } user;
} VNCLibCredential;

typedef void (*VNCLibCallback)(void);

struct VNCLibClient
{
    uint8_t *frameBuffer;
    int width;
    int height;
    int endianTest;

    struct
    {
        VNCLibBool shareDesktop;
        VNCLibBool viewOnly;
        const char *encodings;
        VNCLibBool useBGR233;
        int colors;
        VNCLibBool forceOwnColormap;
        VNCLibBool forceTrueColor;
        int requestedDepth;
        int compressLevel;
        int qualityLevel;
        VNCLibBool enableJPEG;
        VNCLibBool useRemoteCursor;
        VNCLibBool palmVNC;
        int scaleSetting;
    } options;

    const char *programName;
    char *serverHost;
    int serverPort;
    VNCLibBool listenSpecified;
    int listenPort;
    int flashPort;
    int updateRect[4];
    char decodeBuffer[640 * 480];

    int socket;
    VNCLibBool canUseCoRRE;
    VNCLibBool canUseHextile;
    char *desktopName;
    VNCLibPixelFormat format;

    struct
    {
        uint16_t width;
        uint16_t height;
        VNCLibPixelFormat format;
        uint32_t nameLength;
    } serverInit;

    char readBuffer[8192];
    char *readPosition;
    unsigned int buffered;
    int ultraBufferSize;
    char *ultraBuffer;
    int rawBufferSize;
    char *rawBuffer;

    // Present because every system builds the library with zlib and JPEG;
    // VNCLibraryLoad refuses a library where the callbacks are elsewhere
    z_stream decompressStream;
    VNCLibBool decompressStreamInitialized;
    char zlibBuffer[30000];
    z_stream tightStreams[4];
    VNCLibBool tightStreamActive[4];
    VNCLibBool cutZeros;
    int rectWidth;
    int rectColors;
    char tightPalette[256 * 4];
    uint8_t tightPreviousRow[2048 * 3 * sizeof(uint16_t)];
    VNCLibBool jpegError;
    void *jpegSourceManager;
    void *jpegBuffer;
    size_t jpegBufferLength;

    uint8_t *cursorSource;
    uint8_t *cursorMask;
    void *clientData;
    void *recording;
    int keyboardLedStateEnabled;
    int currentKeyboardLedState;
    int canHandleNewFBSize;

    VNCLibCallback handleTextChat;
    VNCLibCallback handleKeyboardLedState;
    VNCLibCallback handleCursorPosition;
    VNCLibCallback softCursorLockArea;
    VNCLibCallback softCursorUnlockScreen;
    void (*gotFrameBufferUpdate)(VNCLibClient *client, int x, int y, int w, int h);
    char *(*getPassword)(VNCLibClient *client);
    VNCLibBool (*mallocFrameBuffer)(VNCLibClient *client);
    VNCLibCallback gotCutText;
    VNCLibCallback bell;
    VNCLibCallback gotCursorShape;
    VNCLibCallback gotCopyRect;
    uint8_t supportedMessages[64];
    int majorVersion;
    int minorVersion;
    uint32_t authScheme;
    uint32_t subAuthScheme;
    void *tlsSession;
    VNCLibCredential *(*getCredential)(VNCLibClient *client, int credentialType);

    // The library has more after this; it allocates the structure itself
};

#endif
