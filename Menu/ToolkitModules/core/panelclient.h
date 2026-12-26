/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_PANELCLIENT_H
#define GAD_PANELCLIENT_H

/* Plain-C side of the file panel service (core/filepanel.h).  A toolkit module
 * fills a GadPanelRequest on the toolkit's main thread and gets the answer back
 * on that thread; the Distributed Objects calls run on a thread of their own,
 * one per panel, because a panel can stay open for as long as the user likes. */

enum { GAD_PANEL_OPEN, GAD_PANEL_SAVE, GAD_PANEL_FOLDER };

typedef struct GadPanelFilter
{
  char *name;      /* "Text files" */
  char **patterns; /* "*.txt", ... */
  int npatterns;
  char **mime_types; /* "text/plain", ...; GTK filters often have only these */
  int nmime_types;
} GadPanelFilter;

typedef struct GadPanelRequest
{
  int mode;
  const char *title;  /* NULL: the panel's own */
  const char *prompt; /* label of the accept button, NULL: the panel's own */
  int allows_multiple;
  int can_choose_folders;
  int confirm_overwrite;
  const GadPanelFilter *filters;
  int nfilters;
  int current_filter; /* index into filters, -1 for none */
  const char *folder; /* absolute path, or NULL */
  const char *name;   /* proposed name when saving, or NULL */
  const char *file;   /* absolute path to preselect, or NULL */
  unsigned long parent_window; /* X11 window id, 0 for none */
} GadPanelRequest;

typedef struct GadPanelReply
{
  int ok; /* the user chose; 0: cancelled, or the panel went away */
  char **paths;
  int npaths;
  int current_filter; /* -1 when the panel did not say */
} GadPanelReply;

/* g_idle_add of the toolkit's GLib, which the module resolved itself. */
void gad_panel_init(unsigned (*idle_add)(int (*)(void *), void *));

/* Asks the server for a panel.  Waits at most wait_ms for the server to
   answer at all and returns 0 if it does not, so the toolkit can show its own
   dialog instead.  Otherwise returns 1 and copies the request id to request_id (at
   least 32 bytes); done(reply, ctx) runs later on the toolkit's main loop and
   owns reply. */
int gad_panel_run(const GadPanelRequest *request, int wait_ms, char *request_id,
                  void (*done)(GadPanelReply *reply, void *ctx), void *ctx);

/* 1 when the server answers within wait_ms, for a toolkit that has to decide
   before it asks for a panel.  Any thread. */
int gad_panel_reachable(int wait_ms);

/* The program closed its dialog itself: the panel closes, done still runs. */
void gad_panel_cancel(const char *request_id);

void gad_panel_reply_free(GadPanelReply *reply);

#endif
