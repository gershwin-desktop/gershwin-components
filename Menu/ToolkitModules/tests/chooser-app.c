/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A GTK 2 or GTK 3 program that uses the toolkit's own file dialogs the way
 * programs do, for tests/filepanel.sh.  It prints what the program learns
 * from the dialog and whether the dialog ever came on screen.
 *
 *   chooser-app open|save|folder|multiple|selection|native|signal|closes [folder]
 */

#include <gtk/gtk.h>
#include <stdio.h>
#include <string.h>

static GMainLoop *gLoop;
static const char *gFolder = "/tmp";

static void mapped(GtkWidget *w, gpointer data)
{
  (void)w;
  (void)data;
  printf("DIALOG MAPPED\n");
  fflush(stdout);
}

static void print_result(GtkWidget *dialog, int response)
{
  printf("RESPONSE %d\n", response);
  if (GTK_IS_FILE_CHOOSER(dialog))
    {
      GSList *names = gtk_file_chooser_get_filenames(GTK_FILE_CHOOSER(dialog));
      GtkFileFilter *filter = gtk_file_chooser_get_filter(GTK_FILE_CHOOSER(dialog));
      for (GSList *l = names; l; l = l->next)
        {
          printf("FILE %s\n", (char *)l->data);
        }
      g_slist_free_full(names, g_free);
      if (filter)
        {
          printf("FILTER %s\n", gtk_file_filter_get_name(filter));
        }
    }
#if !GTK_CHECK_VERSION(3, 0, 0)
  else
    {
      printf("FILE %s\n", gtk_file_selection_get_filename(GTK_FILE_SELECTION(dialog)));
    }
#endif
  fflush(stdout);
}

static void add_filters(GtkFileChooser *chooser)
{
  GtkFileFilter *text = gtk_file_filter_new();
  GtkFileFilter *images = gtk_file_filter_new();
  gtk_file_filter_set_name(text, "Text");
  gtk_file_filter_add_pattern(text, "*.txt");
  gtk_file_filter_add_mime_type(text, "text/plain");
  gtk_file_filter_set_name(images, "Images");
  gtk_file_filter_add_pattern(images, "*.png");
  gtk_file_chooser_add_filter(chooser, text);
  gtk_file_chooser_add_filter(chooser, images);
  gtk_file_chooser_set_filter(chooser, images);
}

static GtkWidget *chooser(GtkWidget *parent, const char *title, GtkFileChooserAction action,
                          const char *accept)
{
  GtkWidget *dialog = gtk_file_chooser_dialog_new(title, GTK_WINDOW(parent), action, "_Cancel",
                                                  GTK_RESPONSE_CANCEL, accept,
                                                  GTK_RESPONSE_ACCEPT, NULL);
  gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(dialog), gFolder);
  g_signal_connect(dialog, "map", G_CALLBACK(mapped), NULL);
  return dialog;
}

static void accept_clicked(GtkWidget *button, gpointer data)
{
  (void)button;
  (void)data;
  printf("BUTTON CLICKED\n");
}

static void on_response(GtkDialog *dialog, int response, gpointer data)
{
  (void)data;
  print_result(GTK_WIDGET(dialog), response);
  gtk_widget_destroy(GTK_WIDGET(dialog));
  g_main_loop_quit(gLoop);
}

static gboolean close_it(gpointer dialog)
{
  printf("PROGRAM CLOSES\n");
  fflush(stdout);
  gtk_widget_destroy(dialog);
  g_main_loop_quit(gLoop);
  return FALSE;
}

static gboolean run(gpointer data)
{
  const char *mode = data;
  GtkWidget *parent = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  GtkWidget *dialog = NULL;
  int response;
  gtk_window_set_title(GTK_WINDOW(parent), "Chooser Test");
  gtk_widget_show(parent);

  if (strcmp(mode, "open") == 0)
    {
      dialog = chooser(parent, "Open Test", GTK_FILE_CHOOSER_ACTION_OPEN, "_Open");
      add_filters(GTK_FILE_CHOOSER(dialog));
    }
  else if (strcmp(mode, "multiple") == 0)
    {
      dialog = chooser(parent, "Open Many", GTK_FILE_CHOOSER_ACTION_OPEN, "_Open");
      gtk_file_chooser_set_select_multiple(GTK_FILE_CHOOSER(dialog), TRUE);
    }
  else if (strcmp(mode, "save") == 0)
    {
      dialog = chooser(parent, "Save Test", GTK_FILE_CHOOSER_ACTION_SAVE, "_Save");
      gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog), TRUE);
      gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog), "Untitled.txt");
      add_filters(GTK_FILE_CHOOSER(dialog));
    }
  else if (strcmp(mode, "folder") == 0)
    {
      dialog = chooser(parent, "Pick Folder", GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER, "_Select");
    }
#if !GTK_CHECK_VERSION(3, 0, 0)
  else if (strcmp(mode, "selection") == 0)
    {
      char *name = g_build_filename(gFolder, "draft.txt", NULL);
      dialog = gtk_file_selection_new("Save Selection");
      gtk_file_selection_set_filename(GTK_FILE_SELECTION(dialog), name);
      g_free(name);
      g_signal_connect(GTK_FILE_SELECTION(dialog)->ok_button, "clicked",
                       G_CALLBACK(accept_clicked), NULL);
      g_signal_connect(dialog, "map", G_CALLBACK(mapped), NULL);
    }
#endif
#if GTK_CHECK_VERSION(3, 20, 0)
  else if (strcmp(mode, "native") == 0)
    {
      GtkFileChooserNative *native = gtk_file_chooser_native_new(
        "Native Open", GTK_WINDOW(parent), GTK_FILE_CHOOSER_ACTION_OPEN, "_Open", "_Cancel");
      gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(native), gFolder);
      response = gtk_native_dialog_run(GTK_NATIVE_DIALOG(native));
      printf("RESPONSE %d\n", response);
      char *name = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
      printf("FILE %s\n", name ? name : "(none)");
      fflush(stdout);
      g_free(name);
      g_main_loop_quit(gLoop);
      return FALSE;
    }
#endif
  else if (strcmp(mode, "signal") == 0 || strcmp(mode, "closes") == 0)
    {
      /* Not modal: the program waits for the response signal. */
      dialog = chooser(parent, "Open Later", GTK_FILE_CHOOSER_ACTION_OPEN, "_Open");
      g_signal_connect(dialog, "response", G_CALLBACK(on_response), NULL);
      if (strcmp(mode, "closes") == 0)
        {
          g_timeout_add(1000, close_it, dialog);
        }
      gtk_widget_show_all(dialog);
      return FALSE;
    }
  if (dialog == NULL)
    {
      printf("UNKNOWN MODE %s\n", mode);
      g_main_loop_quit(gLoop);
      return FALSE;
    }
  if (GTK_IS_FILE_CHOOSER(dialog))
    {
      GtkWidget *accept = gtk_dialog_get_widget_for_response(GTK_DIALOG(dialog),
                                                             GTK_RESPONSE_ACCEPT);
      g_signal_connect(accept, "clicked", G_CALLBACK(accept_clicked), NULL);
    }
  response = gtk_dialog_run(GTK_DIALOG(dialog));
  print_result(dialog, response);
  gtk_widget_destroy(dialog);
  g_main_loop_quit(gLoop);
  return FALSE;
}

int main(int argc, char **argv)
{
  setvbuf(stdout, NULL, _IOLBF, 0);
  gtk_init(&argc, &argv);
  if (argc < 2)
    {
      fprintf(stderr, "usage: %s mode [folder]\n", argv[0]);
      return 2;
    }
  if (argc > 2)
    {
      gFolder = argv[2];
    }
  gLoop = g_main_loop_new(NULL, FALSE);
  g_idle_add(run, argv[1]);
  g_main_loop_run(gLoop);
  printf("DONE\n");
  return 0;
}
