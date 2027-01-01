/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

	.text

#include "numbers.h"

/* kernel entry: sp points at argc; hand that to stub_main(unsigned long *) */
	.globl _start
	.type _start, @function
_start:
	mov	x0, sp
	bl	stub_main
	/* only reached if the stub fails to transfer control; exit(x0) */
	mov	w8, #SYS_exit
	svc	#0
	/* nothing past a real exit */

/* void lf_enter(void *sp, void *entry): install sp and jump with a clean
 * register file, the state Linux gives a program at exec: every register is
 * zero but the stack pointer */
	.globl lf_enter
	.type lf_enter, @function
lf_enter:
	mov	sp, x0
	mov	x16, x1		/* the entry must survive the zeroing below */
	mov	x0, xzr
	mov	x1, xzr
	mov	x2, xzr
	mov	x3, xzr
	mov	x4, xzr
	mov	x5, xzr
	mov	x6, xzr
	mov	x7, xzr
	mov	x8, xzr
	mov	x9, xzr
	mov	x10, xzr
	mov	x11, xzr
	mov	x12, xzr
	mov	x13, xzr
	mov	x14, xzr
	mov	x15, xzr
	mov	x17, xzr
	mov	x18, xzr
	mov	x19, xzr
	mov	x20, xzr
	mov	x21, xzr
	mov	x22, xzr
	mov	x23, xzr
	mov	x24, xzr
	mov	x25, xzr
	mov	x26, xzr
	mov	x27, xzr
	mov	x28, xzr
	mov	x29, xzr		/* frame pointer */
	mov	x30, xzr		/* link register */
	br	x16

	.section .note.GNU-stack,"",@progbits
