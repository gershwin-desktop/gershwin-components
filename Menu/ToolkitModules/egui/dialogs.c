/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The file dialogs of the egui programs, which use rfd.  rfd asks a desktop
 * portal over D-Bus: it opens libdbus with dlopen() when the program first
 * shows a dialog and calls it by the symbols it finds there.  In these
 * programs, and only in their own code, dlopen() of libdbus gives the egui
 * core instead, and dlsym() on it finds the functions of egui/portal.c, which
 * answer the same calls with the desktop's panels over Distributed Objects;
 * no D-Bus and no portal are involved.  Their names start with gad_, or
 * libdbus, which the core may load for other reasons, would call them in the
 * place of its own.  When
 * the desktop shows no panels, the real libdbus is opened and the program
 * behaves as it always did.
 *
 * The program's own calls of dlopen() go through a table of addresses that
 * the dynamic linker fills in (the global offset table); the entry of the
 * program itself, not of any library, are pointed to open_library() and
 * find() below.
 * Rust programs call the C library like this, and rfd is linked into them. */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <elf.h>
#include <link.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include "preload.h"

#ifndef ElfW
#if UINTPTR_MAX == 0xffffffffffffffffu
#define ElfW(type) Elf64_##type
#else
#define ElfW(type) Elf32_##type
#endif
#endif

#if UINTPTR_MAX == 0xffffffffffffffffu
typedef Elf64_Rela Rela;
typedef Elf64_Sym Sym;
#define RELA_SYMBOL ELF64_R_SYM
#define RELA_TYPE ELF64_R_TYPE
#else
typedef Elf32_Rela Rela;
typedef Elf32_Sym Sym;
#define RELA_SYMBOL ELF32_R_SYM
#define RELA_TYPE ELF32_R_TYPE
#endif

/* The relocations that put the address of a function into the table, by the
   numbers of the processor's ELF supplement: the systems name them apart. */
static int fills_table(unsigned long type)
{
#if defined(__x86_64__)
  return type == 6 || type == 7; /* GLOB_DAT, JUMP_SLOT */
#elif defined(__aarch64__)
  return type == 1025 || type == 1026; /* GLOB_DAT, JUMP_SLOT */
#else
  (void)type;
  return 0;
#endif
}

static void *(*gDlopen)(const char *, int);
static void *(*gDlsym)(void *, const char *);
static void *gCore;

static void *open_library(const char *name, int flags)
{
  const char *base = name ? strrchr(name, '/') : NULL;
  base = base ? base + 1 : name;
  if (base != NULL && (strcmp(base, "libdbus-1.so.3") == 0 || strcmp(base, "libdbus-1.so") == 0))
    {
      int (*usable)(void);
      *(void **)&usable = gad_preload_core("libgad-egui-core.so", "gad_egui_portal_usable");
      if (usable != NULL && usable())
        {
          Dl_info where;
          if (dladdr((void *)usable, &where) && (gCore = gDlopen(where.dli_fname, RTLD_NOW | RTLD_LOCAL)) != NULL)
            {
              return gCore;
            }
        }
    }
  return gDlopen(name, flags);
}

static void *find(void *library, const char *name)
{
  char own[64];
  if (library != NULL && library == gCore && strncmp(name, "dbus_", 5) == 0
      && snprintf(own, sizeof own, "gad_%s", name) < (int)sizeof own)
    {
      return gDlsym(library, own);
    }
  return gDlsym(library, name);
}

/* The functions of the program that are replaced, and by what. */
static const struct
{
  const char *name;
  void *replacement;
} kReplaced[] = { { "dlopen", (void *)open_library }, { "dlsym", (void *)find } };

typedef struct
{
  int done;
} Search;

/* glibc makes the addresses of the dynamic section absolute, the BSDs leave
   them relative to where the program was loaded. */
static uintptr_t absolute(const struct dl_phdr_info *info, uintptr_t address)
{
  return address < info->dlpi_addr ? info->dlpi_addr + address : address;
}

/* The first object is the program itself. */
static int patch_program(struct dl_phdr_info *info, size_t size, void *data)
{
  Search *search = data;
  const ElfW(Dyn) *dynamic = NULL;
  const Rela *tables[2] = { NULL, NULL };
  size_t sizes[2] = { 0, 0 };
  const Sym *symbols = NULL;
  const char *names = NULL;
  uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE), relro_start = 0, relro_end = 0;
  (void)size;

  if (search->done++)
    {
      return 1;
    }
  for (int i = 0; i < info->dlpi_phnum; i++)
    {
      if (info->dlpi_phdr[i].p_type == PT_DYNAMIC)
        {
          dynamic = (const ElfW(Dyn) *)(info->dlpi_addr + info->dlpi_phdr[i].p_vaddr);
        }
      if (info->dlpi_phdr[i].p_type == PT_GNU_RELRO)
        {
          relro_start = info->dlpi_addr + info->dlpi_phdr[i].p_vaddr;
          relro_end = relro_start + info->dlpi_phdr[i].p_memsz;
        }
    }
  for (const ElfW(Dyn) *d = dynamic; d != NULL && d->d_tag != DT_NULL; d++)
    {
      switch (d->d_tag)
        {
        case DT_JMPREL:
          tables[0] = (const Rela *)absolute(info, d->d_un.d_ptr);
          break;
        case DT_PLTRELSZ:
          sizes[0] = d->d_un.d_val;
          break;
        case DT_RELA:
          tables[1] = (const Rela *)absolute(info, d->d_un.d_ptr);
          break;
        case DT_RELASZ:
          sizes[1] = d->d_un.d_val;
          break;
        case DT_SYMTAB:
          symbols = (const Sym *)absolute(info, d->d_un.d_ptr);
          break;
        case DT_STRTAB:
          names = (const char *)absolute(info, d->d_un.d_ptr);
          break;
        default:
          break;
        }
    }
  if (symbols == NULL || names == NULL)
    {
      return 1;
    }
  for (int t = 0; t < 2; t++)
    {
      for (size_t i = 0; tables[t] != NULL && i < sizes[t] / sizeof(Rela); i++)
        {
          const Rela *r = &tables[t][i];
          void **slot, *replacement = NULL;
          uintptr_t start;
          for (size_t k = 0; fills_table(RELA_TYPE(r->r_info)) && k < sizeof kReplaced / sizeof kReplaced[0]; k++)
            {
              if (strcmp(names + symbols[RELA_SYMBOL(r->r_info)].st_name, kReplaced[k].name) == 0)
                {
                  replacement = kReplaced[k].replacement;
                }
            }
          if (replacement == NULL)
            {
              continue;
            }
          slot = (void **)(info->dlpi_addr + r->r_offset);
          start = (uintptr_t)slot & ~(page - 1);
          /* The table is read-only after start-up where it is in the part
             the linker protects (RELRO), and stays so. */
          if (mprotect((void *)start, page, PROT_READ | PROT_WRITE) != 0)
            {
              continue;
            }
          *slot = replacement;
          if ((uintptr_t)slot >= relro_start && (uintptr_t)slot < relro_end)
            {
              mprotect((void *)start, page, PROT_READ);
            }
        }
    }
  return 1;
}

void gad_egui_take_file_dialogs(void)
{
  if (getenv("GAD_NO_FILE_PANELS") != NULL)
    {
      return;
    }
  Search search = { 0 };
  *(void **)&gDlopen = dlsym(RTLD_NEXT, "dlopen");
  *(void **)&gDlsym = dlsym(RTLD_NEXT, "dlsym");
  if (gDlopen == NULL || gDlsym == NULL)
    {
      return;
    }
  dl_iterate_phdr(patch_program, &search);
}
