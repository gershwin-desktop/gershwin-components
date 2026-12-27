/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VNCLibrary.h"
#include <dlfcn.h>

static VNCLibFunctions functions;
static BOOL loaded;

BOOL VNCLibraryClientIsUnderstood(const VNCLibClient *client)
{
    // The library fills in the same do-nothing function for callbacks of the
    // same shape, so the pairs only match when the callbacks are where we
    // expect them. Writing ours elsewhere would overwrite its other data.
    return client->serverPort == 5900
        && client->endianTest == 1
        && client->socket == -1
        && client->format.bitsPerPixel == 32
        && client->format.depth == 24
        && client->bell != NULL
        && client->bell == client->softCursorUnlockScreen
        && client->softCursorLockArea != NULL
        && client->softCursorLockArea == (VNCLibCallback)client->gotFrameBufferUpdate
        && client->softCursorLockArea != client->bell
        && client->handleCursorPosition != NULL
        && client->handleCursorPosition == client->handleKeyboardLedState
        && client->getPassword != NULL
        && client->mallocFrameBuffer != NULL
        && client->getCredential == NULL;
}

const VNCLibFunctions *VNCLibraryLoad(NSError **error)
{
    // The plain name is for OpenBSD, which numbers its libraries differently
    // and finds the right one from it
    static const char * const names[] = { "libvncclient.so.1", "libvncclient.so", NULL };
    NSString *title = @"VNC library (libvncclient)";
    VNCLibFunctions found;
    struct { const char *symbol; void **slot; } symbols[] = {
        { "rfbGetClient", (void **)&found.getClient },
        { "rfbInitClient", (void **)&found.initClient },
        { "rfbClientCleanup", (void **)&found.cleanup },
        { "rfbClientSetClientData", (void **)&found.setClientData },
        { "rfbClientGetClientData", (void **)&found.getClientData },
        { "HandleRFBServerMessage", (void **)&found.handleServerMessage },
        { "SendKeyEvent", (void **)&found.sendKeyEvent },
        { "SendPointerEvent", (void **)&found.sendPointerEvent },
        { "SendFramebufferUpdateRequest", (void **)&found.sendFramebufferUpdateRequest },
        { "rfbClientLog", (void **)&found.log },
        { "rfbClientErr", (void **)&found.errorLog },
        { "rfbEnableClientLogging", (void **)&found.loggingEnabled }
    };
    void *library;
    VNCLibClient *client;
    BOOL understood;
    size_t i;

    if (loaded) {
        return &functions;
    }
    library = RDLibraryOpen(names, title, error);
    if (library == NULL) {
        return NULL;
    }
    for (i = 0; i < sizeof(symbols) / sizeof(symbols[0]); i++) {
        if (!RDLibraryBind(library, title, symbols[i].symbol, symbols[i].slot, error)) {
            dlclose(library);
            return NULL;
        }
    }

    client = found.getClient(8, 3, 4);
    understood = client != NULL && VNCLibraryClientIsUnderstood(client);
    if (client != NULL) {
        found.cleanup(client);
    }
    if (!understood) {
        if (error != NULL) {
            *error = RDLibraryUnusable(title, @"it was built in a way Remote Desktop does not know.");
        }
        dlclose(library);
        return NULL;
    }

    functions = found;
    loaded = YES;
    return &functions;
}
