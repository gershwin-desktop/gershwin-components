/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_BTLoaderNames.m - the loader of the layers knows its files by the names
   it was given, also where the system names them below the folder of the
   Linux programs. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <string.h>
#include "Layers/Loader/names.h"

static NSString *stripped(const char *name, const char *kernelRoot, const char *root)
{
    char buffer[256];

    strcpy(buffer, name);
    lf_strip_prefix(buffer, kernelRoot, lf_prefix_of(kernelRoot, root), root);
    return [NSString stringWithUTF8String:buffer];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("names below the folder of the Linux programs")
        const char *root = "/Local/Library/tree";
        const char *seen = "/compat/linux/Local/Library/tree";

        PASS(lf_prefix_of(seen, root) == strlen("/compat/linux"), "the prefix is found");
        PASS(lf_prefix_of(root, root) == 0, "there is none where the names agree");
        PASS(lf_prefix_of("/elsewhere", root) == 0, "nor where the names have nothing in common");
        PASS_EQUAL(stripped("/compat/linux/Local/Library/tree/usr/lib/libc.so.6", seen, root),
            @"/Local/Library/tree/usr/lib/libc.so.6", "a library of the layers");
        PASS_EQUAL(stripped("/compat/linux/Local/Users/me/Applications", seen, root),
            @"/Local/Users/me/Applications", "a folder beside the layers in the same tree");
        PASS_EQUAL(stripped("/compat/linux/usr/lib/libc.so.6", seen, root),
            @"/compat/linux/usr/lib/libc.so.6", "a library of the Linux folder stays one");
        PASS_EQUAL(stripped("/compat/linux/Localized", seen, root),
            @"/compat/linux/Localized", "a folder that only begins alike");
        PASS_EQUAL(stripped("/usr/lib/libc.so.6", root, root),
            @"/usr/lib/libc.so.6", "nothing changes without a prefix");
    END_SET("names below the folder of the Linux programs")

    [pool release];
    return 0;
}
