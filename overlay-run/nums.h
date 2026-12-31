/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * FreeBSD syscall numbers and mmap flag values, as the loader needs them. Pure
 * preprocessor definitions so the kernel entry loader in .S can include it too.
 * The numbers are the amd64 ones from FreeBSD's sys/syscall.h; NextBSD and
 * DragonFly share this ABI.
 */
#ifdef __linux__
#include "nums_linux.h"
#else
#ifndef OV_NUMS_BSD_H
#define OV_NUMS_BSD_H

#define SYS_exit 1
#define SYS_fork 2
#define SYS_read 3
#define SYS_write 4
#define SYS_open 5
#define SYS_close 6
#define SYS_getpid 20
#define SYS___sysctl 202
#define SYS___getcwd 326
#define SYS_readlink 58
#define SYS_execve 59
#define SYS_stat 188
#define SYS_lstat 190
#define SYS_getdirentries_11 196   /* the pre-64-bit-offset spelling */
#define SYS_sysarch 165
#define SYS_munmap 73
#define SYS_mprotect 74
#define SYS_dup 41
#define SYS_access 33
#define SYS_dup2 90
#define SYS_fcntl 92
#define SYS_readv 120
#define SYS_preadv 289
#define SYS_sigaltstack 53
#define SYS_pread 475
#define SYS_mmap 477
#define SYS_lseek 478
#define SYS_ftruncate 480
#define SYS_faccessat 489
#define SYS_openat 499
#define SYS_readlinkat 500
#define SYS_fstat 551
#define SYS_fstatat 552
#define SYS_getdirentries 554

#define SYS_link 9
#define SYS_unlink 10
#define SYS_chdir 12
#define SYS_chmod 15
#define SYS_chown 16
#define SYS_chflags 34
#define SYS_symlink 57
#define SYS_rename 128
#define SYS_mkfifo 132
#define SYS_mkdir 136
#define SYS_rmdir 137
#define SYS_utimes 138
#define SYS_pathconf 191
#define SYS_lchown 254
#define SYS_lchmod 274
#define SYS_lutimes 276
#define SYS_eaccess 376
#define SYS_lchflags 391
#define SYS_truncate 479
#define SYS_fchmodat 490
#define SYS_fchownat 491
#define SYS_futimesat 494
#define SYS_linkat 495
#define SYS_mkdirat 496
#define SYS_mkfifoat 497
#define SYS_renameat 501
#define SYS_symlinkat 502
#define SYS_unlinkat 503
#define SYS_lpathconf 513
#define SYS_utimensat 547
#define SYS_statfs 555
#define SYS_mknodat 559
#define SYS___realpathat 574

/* x86/sysarch.h: set the %fs base on a CPU without FSGSBASE */
#define AMD64_SET_FSBASE 129

/* sys/elf_common.h: the auxiliary vector entry naming the top of the stack */
#define AT_USRSTACKBASE 35

/* The loader has no system headers to read these from; a hosted build of the
 * same code gets them from <sys/mman.h>, where they have the same values.
 */
#ifndef MAP_SHARED
#define MAP_SHARED 0x01
#endif
#ifndef MAP_PRIVATE
#define MAP_PRIVATE 0x02
#endif
#ifndef MAP_FIXED
#define MAP_FIXED 0x10
#endif
#ifndef MAP_ANONYMOUS
#define MAP_ANONYMOUS 0x1000
#endif

/* FreeBSD has no memfd_create; compressed members are served from memory */
#define OV_HAS_MEMFD 0

#endif
#endif
