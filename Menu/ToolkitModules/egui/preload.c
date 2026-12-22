/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loaded with LD_PRELOAD into every program the desktop starts, so it exports
 * nothing, depends on nothing and returns at once unless the program is one of
 * kPrograms.  Those draw their menu bar themselves (egui) but have a control
 * server that lists the menus and runs their items.  It is off by default and
 * is configured only through the environment or the command line, which is why
 * this has to run before main(). */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* The environment prefix is the name in capitals (PHOTOCRAFT_CONTROL_PORT). */
static const struct
{
  const char *name;
  int picks_port; /* takes port 0 and listens on a free one */
  int ribbon;     /* has no menus, the ribbon's commands stand in for them */
} kPrograms[] = { { "photocraft", 1, 0 }, { "vectorcraft", 1, 0 }, { "wordcraft", 0, 1 } };

#define OWNER_VARIABLE "GAD_EGUI_OWNER"
#define TOKEN_BYTES 32
#define POLL_MS 100
#define WAIT_MS 60000
#define MAX_FD 256

static char gDir[256];
static char gTokenPath[280];
static char gToken[2 * TOKEN_BYTES + 1];
static pid_t gPid;
static int gRibbon;

static const char *program_name(void)
{
#if defined(__linux__)
  return program_invocation_short_name;
#else
  return getprogname();
#endif
}

static void variable(char *out, size_t size, const char *program, const char *suffix)
{
  size_t i;
  snprintf(out, size, "%s%s", program, suffix);
  for (i = 0; program[i] != '\0'; i++)
    {
      out[i] = (char)(out[i] - 'a' + 'A');
    }
}

/* The variables a previous run of preload() set are not the user's.  A program
   started by one of kPrograms inherits them, and they name a server that is not
   its own; a program that executes itself again (PhotoCraft does when it starts)
   keeps them and its process id, and gets new ones. */
static void drop_own_variables(void)
{
  const char *owner = getenv(OWNER_VARIABLE);
  char name[64];
  if (owner == NULL)
    {
      return;
    }
  for (size_t i = 0; i < sizeof kPrograms / sizeof kPrograms[0]; i++)
    {
      const char *token;
      variable(name, sizeof name, kPrograms[i].name, "_CONTROL_PORT");
      unsetenv(name);
      variable(name, sizeof name, kPrograms[i].name, "_CONTROL_TOKEN_FILE");
      token = getenv(name);
      if (token != NULL && strrchr(token, '/') != NULL && atol(owner) == (long)getpid()
          && snprintf(gTokenPath, sizeof gTokenPath, "%s", token) < (int)sizeof gTokenPath)
        {
          unlink(gTokenPath);
          *strrchr(gTokenPath, '/') = '\0';
          rmdir(gTokenPath);
        }
      unsetenv(name);
    }
  unsetenv(OWNER_VARIABLE);
}

static void remove_token(void)
{
  if (gDir[0] != '\0' && getpid() == gPid)
    {
      unlink(gTokenPath);
      rmdir(gDir);
      gDir[0] = '\0';
    }
}

/* The program reads the token from a file only its user can read, so it is on
   no command line and in no environment. */
static int write_token(void)
{
  static const char hex[] = "0123456789abcdef";
  unsigned char bytes[TOKEN_BYTES];
  const char *tmp = getenv("TMPDIR");
  ssize_t written;
  int fd;

  if (getentropy(bytes, sizeof bytes) != 0)
    {
      return 0;
    }
  for (int i = 0; i < TOKEN_BYTES; i++)
    {
      gToken[2 * i] = hex[bytes[i] >> 4];
      gToken[2 * i + 1] = hex[bytes[i] & 15];
    }
  if (snprintf(gDir, sizeof gDir, "%s/gad-egui.XXXXXX", tmp && tmp[0] == '/' ? tmp : "/tmp")
      >= (int)sizeof gDir || mkdtemp(gDir) == NULL)
    {
      gDir[0] = '\0';
      return 0;
    }
  gPid = getpid();
  snprintf(gTokenPath, sizeof gTokenPath, "%s/token", gDir);
  fd = open(gTokenPath, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
  if (fd < 0)
    {
      remove_token();
      return 0;
    }
  written = write(fd, gToken, 2 * TOKEN_BYTES);
  close(fd);
  if (written != 2 * TOKEN_BYTES)
    {
      remove_token();
      return 0;
    }
  return 1;
}

/* Another process can take the port before the program listens on it.  Then
   there is no menu, but the token goes nowhere either: listening_port() finds
   only a socket of this process. */
static int free_port(void)
{
  struct sockaddr_in address;
  socklen_t length = sizeof address;
  int port = 0;
  int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (fd < 0)
    {
      return 0;
    }
  memset(&address, 0, sizeof address);
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (bind(fd, (struct sockaddr *)&address, sizeof address) == 0
      && getsockname(fd, (struct sockaddr *)&address, &length) == 0)
    {
      port = ntohs(address.sin_port);
    }
  close(fd);
  return port;
}

/* The port the program listens on, 0 while it does not. */
static int listening_port(void)
{
  for (int fd = 3; fd < MAX_FD; fd++)
    {
      struct sockaddr_in address;
      socklen_t length = sizeof address;
      int listening = 0;
      socklen_t optlen = sizeof listening;
      if (getsockopt(fd, SOL_SOCKET, SO_ACCEPTCONN, &listening, &optlen) == 0 && listening
          && getsockname(fd, (struct sockaddr *)&address, &length) == 0
          && address.sin_family == AF_INET
          && address.sin_addr.s_addr == htonl(INADDR_LOOPBACK))
        {
          return ntohs(address.sin_port);
        }
    }
  return 0;
}

static void *wait_for_server(void *unused)
{
  static const struct timespec pause = { 0, POLL_MS * 1000000L };
  Dl_info where;
  char path[1024];
  char *slash;
  void *core;
  void (*start)(int, int, const char *, void (*)(void));
  int port;
  (void)unused;

  for (int waited = 0; (port = listening_port()) == 0; waited += POLL_MS)
    {
      /* The user can forbid the server in the program's settings. */
      if (waited >= WAIT_MS)
        {
          remove_token();
          return NULL;
        }
      nanosleep(&pause, NULL);
    }
  if (!dladdr((void *)wait_for_server, &where) || strlen(where.dli_fname) >= sizeof path - 40)
    {
      return NULL;
    }
  strcpy(path, where.dli_fname);
  slash = strrchr(path, '/');
  if (slash == NULL)
    {
      return NULL;
    }
  strcpy(slash, "/libgad-egui-core.so");
  core = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (core == NULL)
    {
      fprintf(stderr, "egui-appmenu-do: %s\n", dlerror());
      return NULL;
    }
  *(void **)&start = dlsym(core, "gad_egui_start");
  if (start != NULL)
    {
      start(port, gRibbon, gToken, remove_token);
    }
  return NULL;
}

/* A server the user asked for keeps the port and token it was given. */
static int user_wants_server(int argc, char **argv, const char *port_variable)
{
  if (getenv(port_variable) != NULL)
    {
      return 1;
    }
  for (int i = 1; i < argc; i++)
    {
      if (strncmp(argv[i], "--control", 9) == 0)
        {
          return 1;
        }
    }
  return 0;
}

__attribute__((constructor)) static void preload(int argc, char **argv)
{
  const char *program = NULL;
  int picks_port = 0, port = 0;
  char port_variable[64], token_variable[64], owner[24], port_text[8];
  pthread_t thread;
  sigset_t all, before;

  drop_own_variables();
  for (size_t i = 0; i < sizeof kPrograms / sizeof kPrograms[0]; i++)
    {
      if (strcmp(program_name(), kPrograms[i].name) == 0)
        {
          program = kPrograms[i].name;
          gRibbon = kPrograms[i].ribbon;
          picks_port = kPrograms[i].picks_port;
        }
    }
  if (program == NULL || getenv("DISPLAY") == NULL)
    {
      return;
    }
  variable(port_variable, sizeof port_variable, program, "_CONTROL_PORT");
  variable(token_variable, sizeof token_variable, program, "_CONTROL_TOKEN_FILE");
  if (user_wants_server(argc, argv, port_variable))
    {
      return;
    }
  if (!picks_port && (port = free_port()) == 0)
    {
      fprintf(stderr, "egui-appmenu-do: no free port: %s\n", strerror(errno));
      return;
    }
  if (!write_token())
    {
      fprintf(stderr, "egui-appmenu-do: cannot write the control token: %s\n", strerror(errno));
      return;
    }
  snprintf(owner, sizeof owner, "%ld", (long)getpid());
  setenv(OWNER_VARIABLE, owner, 1);
  snprintf(port_text, sizeof port_text, "%d", port);
  setenv(port_variable, port_text, 1);
  setenv(token_variable, gTokenPath, 1);

  /* The program's signal handlers must keep running on its own threads. */
  sigfillset(&all);
  pthread_sigmask(SIG_SETMASK, &all, &before);
  if (pthread_create(&thread, NULL, wait_for_server, NULL) == 0)
    {
      pthread_detach(thread);
    }
  pthread_sigmask(SIG_SETMASK, &before, NULL);
}

/* The program ended before the server was up: another instance took over, or
   it only printed its help. */
__attribute__((destructor)) static void unload(void)
{
  remove_token();
}
