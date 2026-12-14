/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* t_SessionAgent.m - the LaunchAgent that runs a supervised app on NextBSD:
 * its label, and the copy of its plist in which "~/" paths name the user's
 * home.  Headless, needs no launchd. */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "SessionAgent.h"

static int isText(const char *got, const char *want)
{
  return got != NULL && strcmp(got, want) == 0;
}

static int labelIs(const char *name, const char *want)
{
  char buf[128];

  return GSSessionAgentLabel(name, buf, sizeof(buf)) == 0 && strcmp(buf, want) == 0;
}

static int expandsTo(const char *plist, const char *home, const char *want)
{
  char *got = GSSessionAgentExpandHome(plist, home);
  int same = isText(got, want);

  free(got);
  return same;
}

static char *readAll(const char *path)
{
  FILE *fp = fopen(path, "r");
  char *buf = calloc(1, 4096);

  if (fp == NULL)
    {
      free(buf);
      return NULL;
    }
  fread(buf, 1, 4095, fp);
  fclose(fp);
  return buf;
}

int main(void)
{
  START_SET("labels")
    PASS(labelIs("Menu", "io.github.gershwin-desktop.Menu"), "bare name");
    PASS(labelIs("/System/Library/CoreServices/Applications/Menu.app/Menu",
      "io.github.gershwin-desktop.Menu"), "a path gives its last component");
    PASS(labelIs("networkmidid", "io.github.gershwin-desktop.networkmidid"),
      "a tool");
    /* The label as a string object, as launchd tools are given it. This
     * also keeps a string object longer than eight characters in the file
     * (shorter ones live in the pointer itself): in a file without one,
     * clang's runtime setup refers to a constant string section that the
     * GNU linker cannot resolve, and the tool does not link. */
    @autoreleasepool
    {
      char buf[128];

      GSSessionAgentLabel("Menu", buf, sizeof(buf));
      PASS_EQUAL([NSString stringWithUTF8String:buf],
        @"io.github.gershwin-desktop.Menu", "the label reads as text");
    }
    {
      char tiny[8];

      PASS(GSSessionAgentLabel("Menu", tiny, sizeof(tiny)) == -1,
        "a buffer too small is refused");
    }
  END_SET("labels")

  START_SET("home expansion")
    PASS(expandsTo("<string>~/Library/Logs/Menu.log</string>", "/home/a",
      "<string>/home/a/Library/Logs/Menu.log</string>"),
      "a string value starting with ~/ names the home");
    PASS(expandsTo("<a><string>~/x</string><string>~/y</string></a>", "/h",
      "<a><string>/h/x</string><string>/h/y</string></a>"),
      "every such value");
    PASS(expandsTo("<string>/var/log/x ~/y</string>", "/h",
      "<string>/var/log/x ~/y</string>"),
      "a ~/ inside a value is left alone");
    PASS(expandsTo("<string>~bob/x</string>", "/h", "<string>~bob/x</string>"),
      "another user's home is not guessed");
    PASS(expandsTo("<string>~/x</string>", "/home/a&b<c",
      "<string>/home/a&amp;b&lt;c/x</string>"),
      "the home is escaped for XML");
    PASS(expandsTo("", "/h", ""), "empty text");
  END_SET("home expansion")

  START_SET("expanded copy")
    {
      char dir[] = "/tmp/t_SessionAgent.XXXXXX";
      char src[256], dst[256];
      FILE *fp;
      char *got;

      PASS(mkdtemp(dir) != NULL, "temporary directory");
      snprintf(src, sizeof(src), "%s/in.plist", dir);
      snprintf(dst, sizeof(dst), "%s/out.plist", dir);
      fp = fopen(src, "w");
      fputs("<key>StandardErrorPath</key><string>~/L/M.log</string>\n", fp);
      fclose(fp);
      PASS(GSSessionAgentWriteExpandedCopy(src, dst, "/u") == 0, "copy written");
      got = readAll(dst);
      PASS(isText(got, "<key>StandardErrorPath</key><string>/u/L/M.log</string>\n"),
        "the copy names the home");
      free(got);
      unlink(dst);
      PASS(GSSessionAgentWriteExpandedCopy("/nonexistent/x.plist", dst, "/u") == -1,
        "a missing agent is an error");
      PASS(access(dst, F_OK) != 0, "and leaves no copy behind");
      unlink(src);
      rmdir(dir);
    }
  END_SET("expanded copy")

  return 0;
}
