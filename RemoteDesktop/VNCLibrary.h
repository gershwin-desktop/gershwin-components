/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RDLibrary.h"
#include "VNCLibraryTypes.h"

typedef void (*VNCLibLogFunction)(const char *format, ...);

typedef struct
{
    VNCLibClient *(*getClient)(int bitsPerSample, int samplesPerPixel, int bytesPerPixel);
    // Frees the client when it fails
    VNCLibBool (*initClient)(VNCLibClient *client, int *argc, char **argv);
    void (*cleanup)(VNCLibClient *client);
    void (*setClientData)(VNCLibClient *client, void *tag, void *data);
    void *(*getClientData)(VNCLibClient *client, void *tag);
    VNCLibBool (*handleServerMessage)(VNCLibClient *client);
    VNCLibBool (*sendKeyEvent)(VNCLibClient *client, uint32_t key, VNCLibBool down);
    VNCLibBool (*sendPointerEvent)(VNCLibClient *client, int x, int y, int buttonMask);
    VNCLibBool (*sendFramebufferUpdateRequest)(VNCLibClient *client, int x, int y,
                                               int w, int h, VNCLibBool incremental);
    VNCLibLogFunction *log;
    VNCLibLogFunction *errorLog;
    VNCLibBool *loggingEnabled;
} VNCLibFunctions;

// The functions of libvncclient, or NULL with *error (RDLibraryErrorDomain)
// set. Call it on the main thread before a connection uses them.
const VNCLibFunctions *VNCLibraryLoad(NSError **error);

// YES when a client the library just made with 8, 3, 4 has its fields where
// VNCLibraryTypes.h says.
BOOL VNCLibraryClientIsUnderstood(const VNCLibClient *client);
