/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loading FreeRDP at run time: its structures are where we expect them, and
   an instance can be made and set up through the loaded functions. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "RDPLibrary.h"
#include "Layout.h"

static RDPLibBool refuseToConnect(RDPLibInstance *instance)
{
  *(int *)(instance->context + 1) += 1;
  return 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("layout against the real headers")
  size_t count = 0;
  size_t i;
  const LayoutField *fields = RDPLayoutFields(&count);
  if (fields == NULL)
    {
      SKIP("freerdp/freerdp.h is not installed")
    }
  for (i = 0; i < count; i++)
    {
      PASS(fields[i].ours == fields[i].theirs, "%s", fields[i].name);
    }
  END_SET("layout against the real headers")

  START_SET("the changed part of the screen")
  RDPLibFunctions library = { .majorVersion = 3 };
  RDPLibRegion region = { .w = 7 };
  RDPLibWindow window = { .invalid = &region };
  RDPLibDrawingContext drawingContext = { .window = &window };
  RDPLibBitmap3 bitmap3 = { .drawingContext = &drawingContext };
  RDPLibBitmap2 bitmap2 = { .drawingContext = &drawingContext };
  RDPLibGraphics graphics = { .primary = &bitmap3 };
  PASS(RDPLibraryInvalidRegion(&library, &graphics) == &region, "in version 3");
  library.majorVersion = 2;
  graphics.primary = &bitmap2;
  PASS(RDPLibraryInvalidRegion(&library, &graphics) == &region, "in version 2");
  graphics.primary = NULL;
  PASS(RDPLibraryInvalidRegion(&library, &graphics) == NULL, "without a picture");
  PASS(RDPLibraryInvalidRegion(&library, NULL) == NULL, "before there is a screen");
  END_SET("the changed part of the screen")

  START_SET("the library of this computer")
  NSError *error = nil;
  const RDPLibFunctions *library = RDPLibraryLoad(&error);
  if (library == NULL && [error code] == RDLibraryNotInstalledError)
    {
      SKIP("FreeRDP is not installed")
    }
  PASS(library != NULL, "loads");
  PASS(library == RDPLibraryLoad(NULL), "is loaded once");

  RDPLibInstance *instance = library->newInstance();
  PASS(instance->contextSize == sizeof(RDPLibContext), "has a context of the size we know");
  instance->contextSize = sizeof(RDPLibContext) + sizeof(int);
  PASS(library->newContext(instance), "makes a context");

  RDPLibContext *context = instance->context;
  PASS(context->instance == instance, "the context knows its instance");
  PASS(context->update->context == context, "the updates know their context");
  PASS(context->input != NULL && context->graphics == NULL, "input is there, graphics not yet");
  PASS(library->setString(context->settings, library->keys.serverHostname, "127.0.0.1")
       && library->setUInt32(context->settings, library->keys.serverPort, 1)
       && library->setUInt32(context->settings, library->keys.colorDepth, 32)
       && library->setBool(context->settings, library->keys.ignoreCertificate, 1),
       "takes the settings");
  instance->preConnect = refuseToConnect;
  PASS(!library->connect(instance) && *(int *)(context + 1) == 1,
       "calls back before connecting, with our data behind its context");
  library->freeContext(instance);
  library->freeInstance(instance);
  END_SET("the library of this computer")

  [pool drain];
  return 0;
}
