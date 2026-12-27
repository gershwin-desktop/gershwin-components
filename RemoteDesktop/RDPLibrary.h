/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RDLibrary.h"
#include <sys/types.h>
#include "RDPLibraryTypes.h"

typedef struct
{
    int majorVersion;

    void (*getVersion)(int *major, int *minor, int *revision);
    RDPLibInstance *(*newInstance)(void);
    void (*freeInstance)(RDPLibInstance *instance);
    RDPLibBool (*newContext)(RDPLibInstance *instance);
    void (*freeContext)(RDPLibInstance *instance);
    RDPLibBool (*connect)(RDPLibInstance *instance);
    RDPLibBool (*disconnect)(RDPLibInstance *instance);
    // Use RDPLibraryAbortConnection, which knows which of the two there is
    RDPLibBool (*abortInstance)(RDPLibInstance *instance);
    RDPLibBool (*abortContext)(RDPLibContext *context);
    uint32_t (*getLastError)(RDPLibContext *context);
    RDPLibBool (*checkDescriptors)(RDPLibInstance *instance);
    RDPLibBool (*shallDisconnect)(const RDPLibContext *context);
    RDPLibBool (*sendKeyboardEvent)(void *input, uint16_t flags, uint16_t code);
    RDPLibBool (*sendMouseEvent)(void *input, uint16_t flags, uint16_t x, uint16_t y);
    RDPLibBool (*initGraphics)(RDPLibInstance *instance, uint32_t format);
    void (*freeGraphics)(RDPLibInstance *instance);
    ssize_t (*getSettingKey)(const char *name);
    RDPLibBool (*setString)(void *settings, size_t key, const char *value);
    RDPLibBool (*setUInt32)(void *settings, size_t key, uint32_t value);
    RDPLibBool (*setBool)(void *settings, size_t key, RDPLibBool value);
    void *(*getRootLog)(void);
    RDPLibBool (*setLogLevel)(void *log, uint32_t level);

    // Looked up by name, since the numbers belong to the library
    struct
    {
        size_t serverHostname;
        size_t serverPort;
        size_t username;
        size_t password;
        size_t domain;
        size_t desktopWidth;
        size_t desktopHeight;
        size_t colorDepth;
        size_t softwareGraphics;
        size_t ignoreCertificate;
    } keys;
} RDPLibFunctions;

// The functions of FreeRDP 3 or 2, or NULL with *error (RDLibraryErrorDomain)
// set. Call it on the main thread before a connection uses them.
const RDPLibFunctions *RDPLibraryLoad(NSError **error);

// The part of the screen that changed, or NULL before there is a screen.
RDPLibRegion *RDPLibraryInvalidRegion(const RDPLibFunctions *library,
                                      const RDPLibGraphics *graphics);

// Ends connecting or a running connection. Allowed on any thread, while the
// others belong to the thread of the connection.
void RDPLibraryAbortConnection(const RDPLibFunctions *library,
                               RDPLibContext *context);
