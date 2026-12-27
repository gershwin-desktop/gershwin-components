/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Plain C, since the real header is not meant for Objective-C. */

#include "Layout.h"
#include "VNCLibraryTypes.h"

#if __has_include(<rfb/rfbclient.h>)
#include <rfb/rfbclient.h>

#define FIELD(mine, real) \
  { #real, offsetof(VNCLibClient, mine), offsetof(rfbClient, real) }

static const LayoutField fields[] = {
  FIELD(frameBuffer, frameBuffer),
  FIELD(width, width),
  FIELD(height, height),
  FIELD(endianTest, endianTest),
  FIELD(serverHost, serverHost),
  FIELD(serverPort, serverPort),
  FIELD(socket, sock),
  FIELD(format, format),
  FIELD(format.bitsPerPixel, format.bitsPerPixel),
  FIELD(format.depth, format.depth),
  FIELD(format.trueColor, format.trueColour),
  FIELD(format.redMax, format.redMax),
  FIELD(format.greenMax, format.greenMax),
  FIELD(format.blueMax, format.blueMax),
  FIELD(format.redShift, format.redShift),
  FIELD(format.greenShift, format.greenShift),
  FIELD(format.blueShift, format.blueShift),
  FIELD(canHandleNewFBSize, canHandleNewFBSize),
  FIELD(handleKeyboardLedState, HandleKeyboardLedState),
  FIELD(handleCursorPosition, HandleCursorPos),
  FIELD(softCursorLockArea, SoftCursorLockArea),
  FIELD(softCursorUnlockScreen, SoftCursorUnlockScreen),
  FIELD(gotFrameBufferUpdate, GotFrameBufferUpdate),
  FIELD(getPassword, GetPassword),
  FIELD(mallocFrameBuffer, MallocFrameBuffer),
  FIELD(bell, Bell),
  FIELD(getCredential, GetCredential),
  { "rfbCredential.username", offsetof(VNCLibCredential, user.username),
    offsetof(rfbCredential, userCredential.username) },
  { "rfbCredential.password", offsetof(VNCLibCredential, user.password),
    offsetof(rfbCredential, userCredential.password) },
  /* We allocate it, and it has grown between versions */
  { "rfbCredential is large enough", sizeof(VNCLibCredential) >= sizeof(rfbCredential), 1 },
  { "size of rfbBool", sizeof(VNCLibBool), sizeof(rfbBool) },
  { "rfbCredentialTypeUser", VNCLibCredentialTypeUser, rfbCredentialTypeUser }
};

const LayoutField *VNCLayoutFields(size_t *count)
{
  *count = sizeof(fields) / sizeof(fields[0]);
  return fields;
}
#else
const LayoutField *VNCLayoutFields(size_t *count)
{
  *count = 0;
  return NULL;
}
#endif
