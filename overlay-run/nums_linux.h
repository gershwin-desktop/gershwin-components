/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Linux x86_64 syscall numbers and mmap flag values, usable from .S too. */
#ifndef OV_NUMS_LINUX_H
#define OV_NUMS_LINUX_H

#define SYS_read 0
#define SYS_pread 17
#define SYS_write 1
#define SYS_open 2
#define SYS_close 3
#define SYS_stat 4
#define SYS_fstat 5
#define SYS_fgetxattr 193
#define SYS_lstat 6
#define SYS_lseek 8
#define SYS_mmap 9
#define SYS_mprotect 10
#define SYS_munmap 11
#define SYS_access 21
#define SYS_getpid 39
#define SYS_execve 59
#define SYS_exit 60
#define SYS_truncate 76
#define SYS_chdir 80
#define SYS_rename 82
#define SYS_mkdir 83
#define SYS_rmdir 84
#define SYS_creat 85
#define SYS_link 86
#define SYS_unlink 87
#define SYS_symlink 88
#define SYS_readlink 89
#define SYS_chmod 90
#define SYS_chown 92
#define SYS_lchown 94
#define SYS_utime 132
#define SYS_mknod 133
#define SYS_statfs 137
#define SYS_prctl 157
#define SYS_setxattr 188
#define SYS_lsetxattr 189
#define SYS_getxattr 191
#define SYS_lgetxattr 192
#define SYS_listxattr 194
#define SYS_llistxattr 195
#define SYS_removexattr 197
#define SYS_lremovexattr 198
#define SYS_utimes 235
#define SYS_inotify_add_watch 254
#define SYS_openat 257
#define SYS_mkdirat 258
#define SYS_mknodat 259
#define SYS_fchownat 260
#define SYS_futimesat 261
#define SYS_newfstatat 262
#define SYS_unlinkat 263
#define SYS_renameat 264
#define SYS_linkat 265
#define SYS_symlinkat 266
#define SYS_readlinkat 267
#define SYS_fchmodat 268
#define SYS_faccessat 269
#define SYS_utimensat 280
#define SYS_renameat2 316
#define SYS_execveat 322
#define SYS_statx 332
#define SYS_openat2 437
#define SYS_faccessat2 439
#define SYS_fchmodat2 452

#define MAP_SHARED 0x01
#define MAP_PRIVATE 0x02
#define MAP_FIXED 0x10
#define MAP_ANONYMOUS 0x20

#endif
