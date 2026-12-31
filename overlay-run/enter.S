/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

	.text

#include "nums.h"

/* kernel entry: %rsp points at argc; hand that to loader_main(unsigned long *) */
	.globl _start
	.type _start, @function
_start:
	/*
	 * FreeBSD hands a program its thread's DTV in %rdi at exec entry,
	 * because the loader's own entry point is a TLS trampoline: it takes
	 * the DTV, finds the block for its own TLS variables and jumps there.
	 * Keep it for the guest - we run the loader on this very thread, so its
	 * DTV is the one it wants. The stack pointer goes with it: the guest is
	 * handed the kernel's own vector, and the loader reads its arguments
	 * and its auxiliary vector off that stack itself.
	 */
	movq	%rdi, ov_init_dtv(%rip)
	movq	%rsp, ov_entry_sp(%rip)
	xorq	%rbp, %rbp
	movq	%rsp, %rdi
	andq	$-16, %rsp
	call	loader_main
	/* only reached if the loader fails to transfer control; exit(rax) */
	movq	%rax, %rdi
	movq	$SYS_exit, %rax
	syscall
	hlt

/* void ov_enter(void *sp, void *entry): install sp and jump with a clean
 * register file and %rdx = 0 (no shared-object terminator to register) */
	.globl ov_enter
	.type ov_enter, @function
ov_enter:
	movq	%rsi, %r11
	/* the guest gets the kernel's own vector, not one we laid out */
	movq	ov_entry_sp(%rip), %rsp
	xorq	%rdx, %rdx
	xorq	%rbp, %rbp
	xorq	%rax, %rax
	xorq	%rbx, %rbx
	xorq	%rcx, %rcx
	xorq	%rsi, %rsi
	/* the loader's entry point wants this thread's DTV, not a zero */
	movq	ov_init_dtv(%rip), %rdi
	xorq	%r8, %r8
	xorq	%r9, %r9
	xorq	%r10, %r10
	xorq	%r12, %r12
	xorq	%r13, %r13
	xorq	%r14, %r14
	xorq	%r15, %r15
	jmp	*%r11



	.bss
	.align 8
	.globl ov_init_dtv
	.type ov_init_dtv, @object
	.size ov_init_dtv, 8
ov_init_dtv:
	.quad 0
	.globl ov_entry_sp
	.type ov_entry_sp, @object
	.size ov_entry_sp, 8
ov_entry_sp:
	.quad 0

	.section .note.GNU-stack,"",@progbits
