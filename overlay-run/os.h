/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What differs between the kernels: os_bsd.c or os_linux.c is linked. */
#ifndef OV_OS_H
#define OV_OS_H

/* which arguments of which calls name a file */
struct ov_path_call {
	short nr;
	unsigned char first, second; /* argument number + 1, 0 for none */
};

extern const struct ov_path_call ov_os_paths[];
extern const int ov_os_npaths;

/* Is this a call of ov_os_hook's, beyond the paths and execve? */
int ov_os_handles(long nr);
/*
 * 1 when the call is answered with *result. 0 lets the common code go on,
 * with the arguments as the hook left them.
 */
int ov_os_hook(long nr, long *a, const char *program, long *result);
/* The absolute path of the running loader. */
void ov_os_self(char *out, const unsigned long *aux, char **envp);
/* The path with links followed, 0 or a negative error. */
long ov_os_realpath(const char *path, char *out);
/* the auxiliary vector entry naming the program */
unsigned long ov_os_execname_tag(void);
/*
 * 1 when a program from outside the mapped folders is to be run by the loader
 * as well, so that it sees what its parent sees.
 */
int ov_os_overlays(const char *path);
/* The last step before the program runs. */
void ov_os_start(const char *program);

#endif
