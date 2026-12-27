/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RDLibrary.h"
#include <dlfcn.h>

NSString * const RDLibraryErrorDomain = @"RDLibraryErrorDomain";

static NSError *RDLibraryError(NSInteger code, NSString *message)
{
    return [NSError errorWithDomain:RDLibraryErrorDomain
                               code:code
                           userInfo:[NSDictionary dictionaryWithObject:message
                                                                forKey:NSLocalizedDescriptionKey]];
}

NSError *RDLibraryUnusable(NSString *title, NSString *detail)
{
    return RDLibraryError(RDLibraryUnusableError,
        [NSString stringWithFormat:@"The installed %@ cannot be used: %@", title, detail]);
}

void *RDLibraryOpen(const char * const *names, NSString *title, NSError **error)
{
    const char * const *name;

    for (name = names; *name != NULL; name++) {
        void *library = dlopen(*name, RTLD_NOW | RTLD_LOCAL);
        if (library != NULL) {
            return library;
        }
        NSDebugLLog(@"gwcomp", @"RemoteDesktop: %s", dlerror());
    }
    if (error != NULL) {
        *error = RDLibraryError(RDLibraryNotInstalledError,
            [NSString stringWithFormat:@"%@ is not installed.", title]);
    }
    return NULL;
}

BOOL RDLibraryBind(void *library, NSString *title, const char *symbol,
                   void **slot, NSError **error)
{
    *slot = dlsym(library, symbol);
    if (*slot != NULL) {
        return YES;
    }
    if (error != NULL) {
        *error = RDLibraryUnusable(title,
            [NSString stringWithFormat:@"it lacks %s.", symbol]);
    }
    return NO;
}
