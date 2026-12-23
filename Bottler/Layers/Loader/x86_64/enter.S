/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

	.text

#include "numbers.h"

/* kernel entry: %rsp points at argc; hand that to stub_main(unsigned long *) */
	.globl _start
	.type _start, @function
_start:
	xorq	%rbp, %rbp
	movq	%rsp, %rdi
	andq	$-16, %rsp
	call	stub_main
	/* only reached if the stub fails to transfer control; exit(rax) */
	movq	%rax, %rdi
	movq	$SYS_exit, %rax
	syscall
	hlt

/* void lf_enter(void *sp, void *entry): install sp and jump with a clean
 * register file and %rdx = 0 (no shared-object terminator to register) */
	.globl lf_enter
	.type lf_enter, @function
lf_enter:
	movq	%rsi, %r11
	movq	%rdi, %rsp
	xorq	%rdx, %rdx
	xorq	%rbp, %rbp
	xorq	%rax, %rax
	xorq	%rbx, %rbx
	xorq	%rcx, %rcx
	xorq	%rsi, %rsi
	xorq	%rdi, %rdi
	xorq	%r8, %r8
	xorq	%r9, %r9
	xorq	%r10, %r10
	xorq	%r12, %r12
	xorq	%r13, %r13
	xorq	%r14, %r14
	xorq	%r15, %r15
	jmp	*%r11


/* signal restorer: its IP is inside the stub .text, so the seccomp filter
 * permits the rt_sigreturn it issues when a SIGSYS handler returns */
	.text
	.globl lf_restorer
	.type lf_restorer, @function
lf_restorer:
	movq	$SYS_rt_sigreturn, %rax
	syscall


	.section .note.GNU-stack,"",@progbits
