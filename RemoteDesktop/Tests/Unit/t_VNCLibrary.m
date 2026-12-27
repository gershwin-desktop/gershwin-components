/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loading libvncclient at run time: a library that is missing or unusable is
   refused, and the one of this computer has its fields where we expect them. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VNCLibrary.h"
#include "Layout.h"
#include <dlfcn.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("a missing library")
  static const char * const names[] = { "libremotedesktop-no-such.so", NULL };
  NSError *error = nil;
  PASS(RDLibraryOpen(names, @"Test library", &error) == NULL, "is not opened");
  PASS([error code] == RDLibraryNotInstalledError, "is reported as not installed");
  PASS([[error localizedDescription] hasPrefix: @"Test library"], "is named in the message");
  END_SET("a missing library")

  START_SET("a library without a needed function")
  void *slot = &slot;
  NSError *error = nil;
  PASS(!RDLibraryBind(dlopen(NULL, RTLD_NOW), @"Test library", "remotedesktop_no_such_function",
                      &slot, &error), "is refused");
  PASS([error code] == RDLibraryUnusableError, "is reported as unusable");
  END_SET("a library without a needed function")

  START_SET("layout against the real header")
  size_t count = 0;
  size_t i;
  const LayoutField *fields = VNCLayoutFields(&count);
  if (fields == NULL)
    {
      SKIP("rfb/rfbclient.h is not installed")
    }
  for (i = 0; i < count; i++)
    {
      PASS(fields[i].ours == fields[i].theirs, "%s", fields[i].name);
    }
  END_SET("layout against the real header")

  START_SET("the library of this computer")
  NSError *error = nil;
  const VNCLibFunctions *library = VNCLibraryLoad(&error);
  if (library == NULL && [error code] == RDLibraryNotInstalledError)
    {
      SKIP("libvncclient is not installed")
    }
  PASS(library != NULL, "loads");
  PASS(library == VNCLibraryLoad(NULL), "is loaded once");

  VNCLibClient *client = library->getClient(8, 3, 4);
  PASS(VNCLibraryClientIsUnderstood(client), "makes a client we understand");
  library->setClientData(client, NULL, pool);
  PASS(library->getClientData(client, NULL) == pool, "keeps our data with the client");

  VNCLibCallback bell = client->bell;
  client->bell = NULL;
  PASS(!VNCLibraryClientIsUnderstood(client), "a client with fields elsewhere is refused");
  client->bell = bell;
  library->cleanup(client);
  END_SET("the library of this computer")

  [pool drain];
  return 0;
}
