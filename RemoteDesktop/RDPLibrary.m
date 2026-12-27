/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RDPLibrary.h"
#include <dlfcn.h>

static RDPLibFunctions functions;
static BOOL loaded;

static BOOL RDPLibraryBindAll(void *library, NSString *title,
                              RDPLibFunctions *found, NSError **error)
{
    struct { const char *symbol; void **slot; } symbols[] = {
        { "freerdp_get_version", (void **)&found->getVersion },
        { "freerdp_new", (void **)&found->newInstance },
        { "freerdp_free", (void **)&found->freeInstance },
        { "freerdp_context_new", (void **)&found->newContext },
        { "freerdp_context_free", (void **)&found->freeContext },
        { "freerdp_connect", (void **)&found->connect },
        { "freerdp_disconnect", (void **)&found->disconnect },
        { "freerdp_get_last_error", (void **)&found->getLastError },
        { "freerdp_check_fds", (void **)&found->checkDescriptors },
        { "freerdp_shall_disconnect_context", (void **)&found->shallDisconnect },
        { "freerdp_input_send_keyboard_event", (void **)&found->sendKeyboardEvent },
        { "freerdp_input_send_mouse_event", (void **)&found->sendMouseEvent },
        { "gdi_init", (void **)&found->initGraphics },
        { "gdi_free", (void **)&found->freeGraphics },
        { "freerdp_settings_get_key_for_name", (void **)&found->getSettingKey },
        { "freerdp_settings_set_string", (void **)&found->setString },
        { "freerdp_settings_set_uint32", (void **)&found->setUInt32 },
        { "freerdp_settings_set_bool", (void **)&found->setBool },
        // In libwinpr, which libfreerdp brings along
        { "WLog_GetRoot", (void **)&found->getRootLog },
        { "WLog_SetLogLevel", (void **)&found->setLogLevel }
    };
    struct { const char *name; size_t *key; } settings[] = {
        { "FreeRDP_ServerHostname", &found->keys.serverHostname },
        { "FreeRDP_ServerPort", &found->keys.serverPort },
        { "FreeRDP_Username", &found->keys.username },
        { "FreeRDP_Password", &found->keys.password },
        { "FreeRDP_Domain", &found->keys.domain },
        { "FreeRDP_DesktopWidth", &found->keys.desktopWidth },
        { "FreeRDP_DesktopHeight", &found->keys.desktopHeight },
        { "FreeRDP_ColorDepth", &found->keys.colorDepth },
        { "FreeRDP_SoftwareGdi", &found->keys.softwareGraphics },
        { "FreeRDP_IgnoreCertificate", &found->keys.ignoreCertificate }
    };
    int minor = 0;
    int revision = 0;
    size_t i;

    for (i = 0; i < sizeof(symbols) / sizeof(symbols[0]); i++) {
        if (!RDLibraryBind(library, title, symbols[i].symbol, symbols[i].slot, error)) {
            return NO;
        }
    }

    found->getVersion(&found->majorVersion, &minor, &revision);
    if (found->majorVersion != 2 && found->majorVersion != 3) {
        if (error != NULL) {
            *error = RDLibraryUnusable(title,
                [NSString stringWithFormat:@"version %d.%d.%d is neither 2 nor 3.",
                    found->majorVersion, minor, revision]);
        }
        return NO;
    }

    // FreeRDP 3 may be built without the function FreeRDP 2 has
    found->abortInstance = NULL;
    found->abortContext = NULL;
    if (found->majorVersion == 2) {
        if (!RDLibraryBind(library, title, "freerdp_abort_connect",
                           (void **)&found->abortInstance, error)) {
            return NO;
        }
    } else if (!RDLibraryBind(library, title, "freerdp_abort_connect_context",
                              (void **)&found->abortContext, error)) {
        return NO;
    }

    for (i = 0; i < sizeof(settings) / sizeof(settings[0]); i++) {
        ssize_t key = found->getSettingKey(settings[i].name);
        if (key < 0) {
            if (error != NULL) {
                *error = RDLibraryUnusable(title,
                    [NSString stringWithFormat:@"it does not know the setting %s.",
                        settings[i].name]);
            }
            return NO;
        }
        *settings[i].key = (size_t)key;
    }
    return YES;
}

const RDPLibFunctions *RDPLibraryLoad(NSError **error)
{
    // The names without a number are for OpenBSD, which numbers its libraries
    // differently and finds the right one from them
    static const char * const names[] = {
        "libfreerdp3.so.3", "libfreerdp3.so",
        "libfreerdp2.so.2", "libfreerdp2.so", NULL
    };
    NSString *title = @"RDP library (FreeRDP)";
    RDPLibFunctions found;
    void *library;

    if (loaded) {
        return &functions;
    }
    library = RDLibraryOpen(names, title, error);
    if (library == NULL) {
        return NULL;
    }
    if (!RDPLibraryBindAll(library, title, &found, error)) {
        dlclose(library);
        return NULL;
    }
    functions = found;
    loaded = YES;
    return &functions;
}

RDPLibRegion *RDPLibraryInvalidRegion(const RDPLibFunctions *library,
                                      const RDPLibGraphics *graphics)
{
    RDPLibDrawingContext *drawingContext;

    if (graphics == NULL || graphics->primary == NULL) {
        return NULL;
    }
    drawingContext = library->majorVersion == 2
        ? ((RDPLibBitmap2 *)graphics->primary)->drawingContext
        : ((RDPLibBitmap3 *)graphics->primary)->drawingContext;
    if (drawingContext == NULL || drawingContext->window == NULL) {
        return NULL;
    }
    return drawingContext->window->invalid;
}

void RDPLibraryAbortConnection(const RDPLibFunctions *library,
                               RDPLibContext *context)
{
    if (library->majorVersion == 2) {
        library->abortInstance(context->instance);
    } else {
        library->abortContext(context);
    }
}
