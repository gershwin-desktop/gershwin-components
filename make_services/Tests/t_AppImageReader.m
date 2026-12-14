/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* make_services opens every AppImage in the Applications and Downloads
 * folders each time an application is installed, so reading one must
 * cost a few kilobytes, never a copy of the whole (often 200 MB) image:
 * a new application then shows up in Open With within seconds. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AppImageReader.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Bytes this process has written so far, or -1 where the system does not
 * say (only Linux has /proc/self/io). */
static long long bytesWritten(void)
{
  FILE *f = fopen("/proc/self/io", "r");
  char line[128];
  long long value = -1;

  if (f == NULL) {
    return -1;
  }
  while (fgets(line, sizeof(line), f) != NULL) {
    if (sscanf(line, "wchar: %lld", &value) == 1) {
      break;
    }
  }
  fclose(f);
  return value;
}

static BOOL run(NSString *command)
{
  return system([command UTF8String]) == 0;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"t_AppImageReader-%d", getpid()]];
  NSString *root = [dir stringByAppendingPathComponent:@"root"];
  NSString *image = [dir stringByAppendingPathComponent:@"Sample.AppImage"];
  NSString *desktop = @"[Desktop Entry]\nName=Sample\nExec=sample\nMimeType=text/x-sample;\n";
  NSDictionary *files;
  long long before;
  long long written;

#ifndef HAVE_LIBSQUASHFS
  NSLog(@"SKIP: make_services is built without libsquashfs");
  [arp release];
  return 0;
#endif

  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [desktop writeToFile:[root stringByAppendingPathComponent:@"sample.desktop"]
            atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  /* Stored uncompressed, so the image really is as big as an
   * application's. */
  PASS(run([NSString stringWithFormat:
    @"head -c 33554432 /dev/urandom > '%@/payload' && "
    @"mksquashfs '%@' '%@.sqfs' -noappend -noD -noI -noF -quiet >/dev/null && "
    /* An AppImage is an ELF runtime with "AI" 2 at offset 8 and the
     * image appended. */
    @"cp /bin/true '%@' && printf 'AI\\002' | dd of='%@' bs=1 seek=8 conv=notrunc 2>/dev/null && "
    @"cat '%@.sqfs' >> '%@'",
    root, root, image, image, image, image, image]),
       "a sample AppImage of 32 MB is made");

  PASS([AppImageReader looksLikeAppImage:image], "it is taken for an AppImage");

  before = bytesWritten();
  files = [AppImageReader topLevelFilesInAppImage:image maxSize:1 << 20];
  written = bytesWritten() - before;

  PASS_EQUAL([[[NSString alloc] initWithData:[files objectForKey:@"sample.desktop"]
                                    encoding:NSUTF8StringEncoding] autorelease],
             desktop,
             "its desktop entry is read");
  PASS([files objectForKey:@"payload"] == nil,
       "a file larger than asked for is left out");
  if (before >= 0) {
    PASS(written < 1024 * 1024,
         "reading it writes nothing like a copy of the image (%lld bytes)", written);
  }

  run([NSString stringWithFormat:@"rm -rf '%@'", dir]);
  [arp release];
  return 0;
}
