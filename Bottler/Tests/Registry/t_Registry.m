/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Registries of layers put together and taken apart, on small examples. */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#include <string.h>
#include "registry.h"

#define HEAD "WINE REGISTRY Version 2\n;; All keys relative to REGISTRY\\\\Machine\n\n#arch=win64\n"

static lr_registry_t *Parse(const char *body)
{
    const char *error = NULL;
    NSString *text = [NSString stringWithFormat:@"%s%s", HEAD, body];
    const char *bytes = [text UTF8String];

    return lr_parse(bytes, strlen(bytes), &error);
}

static BOOL IsRefused(const char *text)
{
    const char *error = NULL;
    lr_registry_t *r = lr_parse(text, strlen(text), &error);

    if (r != NULL) {
        lr_free(r);
        return NO;
    }
    return error != NULL;
}

static NSString *Text(const lr_registry_t *r)
{
    char *bytes = NULL;
    size_t length = 0;
    FILE *f = open_memstream(&bytes, &length);
    NSString *text;

    lr_print(r, f);
    fclose(f);
    text = [[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] autorelease];
    free(bytes);
    return text;
}

/* full is lower with the difference, also after that was written and read */
static BOOL RoundTrips(const char *lowerBody, const char *fullBody)
{
    const char *error = NULL;
    lr_registry_t *lower = Parse(lowerBody), *full = Parse(fullBody);
    lr_registry_t *d = lr_difference(lower, full, &error);
    const char *bytes = [Text(d) UTF8String];
    lr_registry_t *read = lr_parse(bytes, strlen(bytes), &error);
    lr_registry_t *again = read ? lr_apply(lower, read, &error) : NULL;
    lr_registry_t *rest = again ? lr_difference(full, again, &error) : NULL;
    BOOL same = rest != NULL && lr_count(rest) == 0;

    if (!same) {
        NSLog(@"difference:\n%@\nresult:\n%@", Text(d), again ? Text(again) : @"none");
    }
    lr_free(lower);
    lr_free(full);
    lr_free(d);
    lr_free(read);
    lr_free(again);
    lr_free(rest);
    return same;
}

static void TestReading(void)
{
    lr_registry_t *r = Parse("\n[Software\\\\A] 100\n#time=1\n@=\"x\"\n\"Long\"=hex:01,02,\\\n  03,04\n"
                             "\"With \\\"quotes\\\" = and \\\\\"=dword:00000001\n\n[Software\\\\Empty] 5\n#time=2\n");

    PASS(r != NULL && lr_count(r) == 2 && lr_count_values(r) == 3, "keys and values are read");
    PASS(r && strcmp(lr_value(r, "software\\\\a", "@"), "\"x\"") == 0, "a key is found in any case");
    PASS(r && strcmp(lr_value(r, "Software\\\\A", "\"long\""), "hex:01,02,\\\n  03,04") == 0,
         "a value over two lines stays as it is");
    PASS(r && lr_value(r, "Software\\\\A", "\"With \\\"quotes\\\" = and \\\\\"") != NULL,
         "a name with quotes, an equals sign and a backslash is read");
    PASS(r && lr_value(r, "Software\\\\A", "\"none\"") == NULL, "a value that is not there is not found");
    lr_free(r);
    PASS(IsRefused("WINE REGISTRY Version 3\n"), "another version of the format is refused");
    PASS(IsRefused(""), "an empty file is refused");
    PASS(IsRefused(HEAD "\n[Software\\\\A 100\n"), "a damaged key is refused");
    PASS(IsRefused(HEAD "\n[A] 1\n\"name=dword:1\n"), "a damaged value is refused");
    PASS(IsRefused(HEAD "\n\"name\"=dword:1\n"), "a value without a key is refused");
    PASS(IsRefused(HEAD "\n[A] 1\n\"x\"=hex:01,\\\n"), "a value that ends in the middle is refused");
    PASS(IsRefused(HEAD "\n[A] 1\n#future=1\n"), "a mark we do not know is refused");
}

static void TestDifferences(void)
{
    const char *error = NULL;
    lr_registry_t *lower = Parse("\n[A] 1\n#time=1\n\"x\"=\"1\"\n\"y\"=\"2\"\n\n[B\\\\C] 1\n#time=1\n\"z\"=\"3\"\n");
    lr_registry_t *later = Parse("\n[A] 9\n#time=9\n\"X\"=\"1\"\n\"y\"=\"2\"\n\n[B\\\\C] 9\n#time=9\n\"z\"=\"3\"\n");
    lr_registry_t *full = Parse("\n[A] 2\n#time=2\n\"x\"=\"changed\"\n\"new\"=\"4\"\n");
    lr_registry_t *d = lr_difference(lower, later, &error);

    PASS(d != NULL && lr_count(d) == 0, "times and the case of names make no difference");
    lr_free(d);
    d = lr_difference(lower, full, &error);
    PASS_EQUAL(Text(d), @"WINE REGISTRY Version 2\n;; All keys relative to REGISTRY\\\\Machine\n\n#arch=win64\n"
               "\n[A] 2\n#time=2\n\"new\"=\"4\"\n\"x\"=\"changed\"\n\"y\"=-\n\n[-B]\n",
               "a difference has only what changed, and a removed key once");
    lr_free(d);
    lr_free(lower);
    lr_free(later);
    lr_free(full);

    PASS(RoundTrips("\n[A] 1\n\"x\"=\"1\"\n", "\n[A] 1\n\"x\"=\"1\"\n"), "no change");
    PASS(RoundTrips("\n[A] 1\n\"x\"=\"1\"\n", "\n[A] 1\n"), "the last value of a key is removed");
    PASS(RoundTrips("\n[A\\\\B] 1\n\"x\"=\"1\"\n", "\n[A] 1\n"), "a key stays when the only one below is removed");
    PASS(RoundTrips("\n[A] 1\n", "\n[A\\\\B] 1\n\"x\"=\"1\"\n"), "an empty key gets one below");
    PASS(RoundTrips("\n[A] 1\n\"x\"=\"1\"\n\n[A\\\\B] 1\n\"y\"=\"1\"\n", "\n[A\\\\B] 1\n\"y\"=\"1\"\n"),
         "a key loses its values and keeps the one below");
    PASS(RoundTrips("\n[A\\\\B] 1\n\"x\"=\"1\"\n\n[A-B] 1\n\n[A\\\\Bc] 1\n\"q\"=\"1\"\n", "\n[A-B] 1\n\n[A\\\\Bc] 1\n\"q\"=\"1\"\n"),
         "only the removed key goes, not those with a similar name");
    PASS(RoundTrips("\n[A\\\\B\\\\C] 1\n\n[A\\\\B\\\\D] 1\n\n[E] 1\n", "\n[E] 1\n"), "a whole tree is removed");
    PASS(RoundTrips("\n[A] 1\n", "\n[A] 1\n#class=\"c\"\n\n[L] 1\n#link\n\"SymbolicLinkValue\"=hex(6):01\n"),
         "classes and links are kept");
    PASS(RoundTrips("\n[A] 1\n\"-\"=\"1\"\n", "\n[A] 1\n\"-\"=\"-\"\n"), "a dash as name and text is no mark");
}

static void TestLayers(void)
{
    const char *error = NULL;
    lr_registry_t *base = Parse("\n[A] 1\n\"kept\"=\"old\"\n\"mine\"=\"old\"\n\n[R] 1\n\"r\"=\"1\"\n");
    lr_registry_t *newBase = Parse("\n[A] 1\n\"kept\"=\"new\"\n\"mine\"=\"new\"\n\n[R] 1\n\"r\"=\"1\"\n\n[N] 1\n\"n\"=\"1\"\n");
    lr_registry_t *full = Parse("\n[A] 1\n\"kept\"=\"old\"\n\"mine\"=\"changed\"\n");
    lr_registry_t *d = lr_difference(base, full, &error), *result = lr_apply(newBase, d, &error);

    PASS(strcmp(lr_value(result, "A", "\"kept\""), "\"new\"") == 0, "a value nobody changed follows the new version");
    PASS(strcmp(lr_value(result, "A", "\"mine\""), "\"changed\"") == 0, "a value of the person wins");
    PASS(lr_value(result, "N", "\"n\"") != NULL && lr_value(result, "R", "\"r\"") == NULL,
         "new keys appear, and removed ones stay removed");
    lr_free(base);
    lr_free(newBase);
    lr_free(full);
    lr_free(d);
    lr_free(result);
}

static void TestFiles(void)
{
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *path = [folder stringByAppendingPathComponent:@"user.reg"];
    NSFileManager *fm = [NSFileManager defaultManager];
    lr_registry_t *r = Parse("\n[A] 1\n#time=1\n\"x\"=\"1\"\n"), *back;
    const char *error = NULL;

    PASS(lr_write(r, [path fileSystemRepresentation], &error) < 0 && error != NULL, "a folder that is missing is an error");
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    PASS(lr_write(r, [path fileSystemRepresentation], &error) == 0, "a registry is written");
    back = lr_read([path fileSystemRepresentation], &error);
    PASS(back != NULL && [Text(back) isEqualToString:Text(r)], "and read back the same");
    PASS([[fm contentsOfDirectoryAtPath:folder error:NULL] count] == 1, "nothing else is left in the folder");
    lr_free(back);
    lr_free(r);
    PASS(lr_read("/nonexistent/user.reg", &error) == NULL && error != NULL, "a missing file is an error");
    [fm removeItemAtPath:folder error:NULL];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("registries of layers")
    TestReading();
    TestDifferences();
    TestLayers();
    TestFiles();
    END_SET("registries of layers")
    [pool release];
    return 0;
}
