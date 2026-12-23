/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Linux syscall numbers and mmap flag values, as the stub needs them. Pure
 * preprocessor definitions so the kernel entry stub in .S can include it too.
 */
#ifndef LF_NUMS_LINUX_H
#define LF_NUMS_LINUX_H

#define SYS_read 0
#define SYS_write 1
#define SYS_open 2
#define SYS_close 3
#define SYS_stat 4
#define SYS_fstat 5
#define SYS_lstat 6
#define SYS_lseek 8
#define SYS_mmap 9
#define SYS_mprotect 10
#define SYS_munmap 11
#define SYS_prlimit64 302
#define SYS_rt_sigreturn 15
#define SYS_rt_sigaction 13
#define SYS_rt_sigprocmask 14
#define SYS_gettid 186
#define SYS_kill 62
#define SYS_pread 17
#define SYS_pread64 17
#define SYS_ftruncate 77
#define SYS_dup 32
#define SYS_getpid 39
#define SYS_nanosleep 35
#define SYS_madvise 28
#define SYS_geteuid 107
#define SYS_sendmsg 46
#define SYS_recvmsg 47
#define SYS_getegid 108
#define SYS_io_uring_setup 425
#define SYS_close_range 436
#define SYS_sendfile 40
#define SYS_splice 275
#define SYS_vmsplice 278
#define SYS_copy_file_range 326
#define SYS_uname 63
#define SYS_readlink 89
#define SYS_execve 59
#define SYS_exit 60
#define SYS_exit_group 231
#define SYS_arch_prctl 158
#define SYS_openat 257
#define SYS_fstatat 262   /* newfstatat */
#define SYS_newfstatat 262
#define SYS_readlinkat 267
#define SYS_getdents64 217
#define SYS_memfd_create 319
#define SYS_readv 19
#define SYS_access 21
#define SYS_dup2 33
#define SYS_fcntl 72
#define SYS_faccessat 269
#define SYS_dup3 292
#define SYS_preadv 295
#define SYS_preadv2 327
#define SYS_statx 332
#define SYS_openat2 437
#define SYS_faccessat2 439

#define ARCH_SET_FS 0x1002


/* the calls that would change a layer, extended attributes and file-system queries */
#define SYS_chdir 80
#define SYS_fchdir 81
#define SYS_getcwd 79
#define SYS_mkdir 83
#define SYS_mkdirat 258
#define SYS_rmdir 84
#define SYS_unlink 87
#define SYS_unlinkat 263
#define SYS_rename 82
#define SYS_renameat 264
#define SYS_renameat2 316
#define SYS_link 86
#define SYS_linkat 265
#define SYS_symlink 88
#define SYS_symlinkat 266
#define SYS_chmod 90
#define SYS_fchmod 91
#define SYS_fchmodat 268
#define SYS_fchmodat2 452
#define SYS_ioctl 16
#define SYS_chown 92
#define SYS_fchown 93
#define SYS_fchownat 260
#define SYS_lchown 94
#define SYS_truncate 76
#define SYS_utime 132
#define SYS_utimes 235
#define SYS_utimensat 280
#define SYS_futimesat 261
#define SYS_creat 85
#define SYS_mknod 133
#define SYS_mknodat 259
#define SYS_setxattr 188
#define SYS_lsetxattr 189
#define SYS_fsetxattr 190
#define SYS_getxattr 191
#define SYS_lgetxattr 192
#define SYS_fgetxattr 193
#define SYS_listxattr 194
#define SYS_llistxattr 195
#define SYS_flistxattr 196
#define SYS_removexattr 197
#define SYS_lremovexattr 198
#define SYS_fremovexattr 199
#define SYS_statfs 137
#define SYS_fstatfs 138
#define SYS_execveat 322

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
#define MAP_ANONYMOUS 0x20
#endif

#define LF_HAS_MEMFD 1

/* the stub is linked here, low enough that a guest never maps over it */
#define LF_BASE 0x70000000ULL

#endif
