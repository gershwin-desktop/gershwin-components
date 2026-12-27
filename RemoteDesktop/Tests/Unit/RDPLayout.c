/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Plain C, since the real headers have a BOOL of their own. */

#include "Layout.h"
#include "RDPLibraryTypes.h"

#if __has_include(<freerdp/freerdp.h>)
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/version.h>
#include <winpr/wlog.h>

#if FREERDP_VERSION_MAJOR == 2
typedef RDPLibBitmap2 OurBitmap;
#else
typedef RDPLibBitmap3 OurBitmap;
#endif

#define FIELD(ours, mine, real, field) \
  { #real "." #field, offsetof(ours, mine), offsetof(real, field) }
#define VALUE(mine, real) { #real, mine, real }

static const LayoutField fields[] = {
  FIELD(RDPLibContext, instance, rdpContext, instance),
  FIELD(RDPLibContext, graphics, rdpContext, gdi),
  FIELD(RDPLibContext, input, rdpContext, input),
  FIELD(RDPLibContext, update, rdpContext, update),
  FIELD(RDPLibContext, settings, rdpContext, settings),
  { "size of rdpContext", sizeof(RDPLibContext), sizeof(rdpContext) },
  FIELD(RDPLibInstance, context, freerdp, context),
  FIELD(RDPLibInstance, contextSize, freerdp, ContextSize),
  FIELD(RDPLibInstance, preConnect, freerdp, PreConnect),
  FIELD(RDPLibInstance, postConnect, freerdp, PostConnect),
  FIELD(RDPLibInstance, authenticate, freerdp, Authenticate),
  FIELD(RDPLibInstance, postDisconnect, freerdp, PostDisconnect),
  FIELD(RDPLibUpdate, beginPaint, rdpUpdate, BeginPaint),
  FIELD(RDPLibUpdate, endPaint, rdpUpdate, EndPaint),
  FIELD(RDPLibGraphics, width, rdpGdi, width),
  FIELD(RDPLibGraphics, height, rdpGdi, height),
  FIELD(RDPLibGraphics, stride, rdpGdi, stride),
  FIELD(RDPLibGraphics, primary, rdpGdi, primary),
  FIELD(RDPLibGraphics, primaryBuffer, rdpGdi, primary_buffer),
  FIELD(OurBitmap, drawingContext, gdiBitmap, hdc),
  FIELD(RDPLibDrawingContext, window, GDI_DC, hwnd),
  FIELD(RDPLibWindow, invalid, GDI_WND, invalid),
  FIELD(RDPLibRegion, x, GDI_RGN, x),
  FIELD(RDPLibRegion, y, GDI_RGN, y),
  FIELD(RDPLibRegion, w, GDI_RGN, w),
  FIELD(RDPLibRegion, h, GDI_RGN, h),
  FIELD(RDPLibRegion, null, GDI_RGN, null),
  { "size of BOOL", sizeof(RDPLibBool), sizeof(BOOL) },
  VALUE(RDPLibLogLevelTrace, WLOG_TRACE),
  VALUE(RDPLibPixelFormatBGRA32, PIXEL_FORMAT_BGRA32),
  VALUE(RDPLibKeyExtended, KBD_FLAGS_EXTENDED),
  VALUE(RDPLibKeyDown, KBD_FLAGS_DOWN),
  VALUE(RDPLibKeyRelease, KBD_FLAGS_RELEASE),
  VALUE(RDPLibPointerMove, PTR_FLAGS_MOVE),
  VALUE(RDPLibPointerButton1, PTR_FLAGS_BUTTON1),
  VALUE(RDPLibPointerButton2, PTR_FLAGS_BUTTON2),
  VALUE(RDPLibPointerButton3, PTR_FLAGS_BUTTON3),
  VALUE(RDPLibPointerDown, PTR_FLAGS_DOWN),
  VALUE(RDPLibErrorAuthenticationFailed, FREERDP_ERROR_AUTHENTICATION_FAILED),
  VALUE(RDPLibErrorLogonFailure, FREERDP_ERROR_CONNECT_LOGON_FAILURE),
  VALUE(RDPLibErrorWrongPassword, FREERDP_ERROR_CONNECT_WRONG_PASSWORD)
};

const LayoutField *RDPLayoutFields(size_t *count)
{
  *count = sizeof(fields) / sizeof(fields[0]);
  return fields;
}
#else
const LayoutField *RDPLayoutFields(size_t *count)
{
  *count = 0;
  return NULL;
}
#endif
