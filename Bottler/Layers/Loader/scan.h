/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LF_SCAN_H
#define LF_SCAN_H

#include <stdint.h>
#include <stddef.h>

/*
 * x86_64 syscall sites come in these shapes:
 *
 *  - STATIC: "mov $N,%eax" (B8 imm32) immediately followed by "syscall" (0F 05).
 *    Seven bytes, the number known at scan time, enough room to overwrite with
 *    a 5-byte relative call plus padding. glibc and most compilers emit this.
 *    Patchable in place.
 *
 *  - MOV_R10: the same, but with the kernel's fourth-argument move in between:
 *    "mov $N,%eax; mov %rcx,%r10; syscall". FreeBSD's amd64 syscall stubs are
 *    all of this shape, because the BSD kernel takes the fourth argument in
 *    %r10 while the C ABI leaves it in %rcx. Ten bytes: the whole sequence,
 *    including the move, is replaced and the move is re-done by the
 *    trampoline. Patchable in place.
 *
 *  - MOVQ_RAX: "mov $N,%rax" (48 C7 C0 imm32) followed by that move and the
 *    syscall. One FreeBSD stub does this. Also patchable in place.
 *
 *  - MOV_ALT: "mov $N,%eax" (B8 imm32), a few pure register operations
 *    (mov/xor/immediate loads reg,reg, no memory, never writing %rsp), then
 *    "syscall": the number is known but the argument registers are set up in
 *    between, so the trampoline executes the copied operations first and then
 *    saves the argument frame which is exactly the state the syscall would
 *    have seen. Patchable in place; the copied operations ride in front of
 *    the body.
 *
 *  - DYN:    a "syscall" (0F 05) whose number sits in %rax when it runs (the
 *    kernel always leaves it there), set by code the scan cannot decode: a
 *    runtime number (mov/eax from a register), or a plain "xor %eax,%eax"
 *    for number 0. Then at least three whole following instructions - the
 *    errno check, between register-only forms - are stolen with it, and the
 *    trampoline re-issues them after dispatch so the flags the next
 *    instruction branches on hold exactly what the stolen compare computed.
 *    Every syscall number passes through the dispatcher, serviced or re-issued
 *    as the real call. Patchable in place, e8 rel32 plus padding.
 *
 *  - DYN_RET: a DYN site whose short tail closes with "ret" (0xc3), as in the
 *    cancellation slow path "mov rax,[rsp+0x10]; syscall; pop rbx; ret".
 *    The ret hands control back itself, so the trampoline drops the redirect's
 *    own call frame and lets the stolen ret return to the caller. Only the
 *    pair "pop reg; ret" or a lone ret is accepted: pops see the original
 *    stack through the drop, but a pop ahead of other stolen work would
 *    swallow the redirect's frame. Patchable in place, e8 rel32; when the
 *    stolen bytes fall short of the five the call needs, the byte behind the
 *    site must be pure alignment padding, which the patcher then overwrites
 *    with one-byte nops.
 *
 *  - BARE:   a "syscall" (0F 05) whose tail cannot be followed: data, a
 *    branch right behind it, or anything the stolen instructions cannot be
 *    decoded from. Only two bytes, too small for a redirect, so a range that
 *    contains one is refused by the strict patcher and, where seccomp is
 *    available, left to the filter.
 */
#define SCAN_SITE_STATIC 1
#define SCAN_SITE_BARE 2
#define SCAN_SITE_MOV_R10 3
#define SCAN_SITE_MOVQ_RAX 4
#define SCAN_SITE_MOV_ALT 5
#define SCAN_SITE_DYN 6
#define SCAN_SITE_DYN_RET 7

/* length of an Intel multi-byte NOP at p (optionally 0x66-prefixed), the
 * canonical alignment padding put between functions: 0 when what follows is
 * not one of the pure no-op forms. Shared by the scanner, which only hands
 * out a ret-tailed site when the byte behind it is such padding, and by the
 * patcher, which fills that padding with one-byte nops. */
size_t lf_x86_pad_nop_len(const unsigned char *p, size_t room);

/* length of one register operation the patcher may copy from between a
 * number load and its syscall into a trampoline, 0 to refuse; *rip gets the
 * offset of a rip-relative displacement in it, 0 when it has none */
/* in *rip: an rsp-based lea, the displacement at the low bits' offset, to be
 * raised by 8 in the copy (the call to the trampoline pushed a return address) */
#define LF_MID_RSP8 0x1000
#define LF_MID_RSP32 0x2000
size_t lf_x86_mid_op_len(const unsigned char *p, size_t room, size_t *rip);

/* one operation a trampoline may run in place of the setup of a dynamic site
 * (see scan.c); *fix is the offset of an %rsp displacement to raise by 8 */
size_t lf_x86_pre_op_len(const unsigned char *p, size_t room, size_t *fix);

typedef struct {
	uint64_t offset;   /* byte offset of the site within the scanned region */
	uint32_t nr;       /* syscall number for a numbered site; 0 for BARE/DYN */
	uint8_t kind;
	uint8_t len;       /* 7 STATIC, 10 MOV_R10, 11 MOVQ_RAX, pre+2+stolen DYN, 2 BARE */
	uint8_t pre;       /* DYN: bytes of "mov %reg,%rax" in front of the syscall that
	                    * are part of the site (offset points at them), else 0 */
} scan_site_t;

/* Fill sites[0..max) with syscall sites found in code[0..len). Returns the
 * number found (which may exceed max; only max are stored). */
int scan_x86_64(const unsigned char *code, size_t len, scan_site_t *sites, int max);

/* the same with the function ranges of the object (ehranges.h),
 * which say what is code and what is a table kept in it; hint may be 0 */
struct scan_hint;
int scan_x86_64_h(const unsigned char *code, size_t len, scan_site_t *sites, int max,
	const struct scan_hint *hint);

/*
 * i386 syscall sites are only ever searched for the tests today: there is no
 * i386 patcher (interception there is seccomp's job). The shapes match the
 * x86_64 vocabulary:
 *
 *  - STATIC: "mov $N,%eax" (B8 imm32) immediately followed by "int $0x80"
 *    (CD 80). Seven bytes, the number known at scan time. glibc's i386
 *    syscall stubs are mostly of this shape.
 *
 *  - BARE:   an "int $0x80" whose number is loaded some other way, or one
 *    reached with another instruction in between. Two bytes. Interrupt-entry
 *    sites may also simply be data, which the scan cannot tell apart, so
 *    everything that is not the adjacent form is treated as bare.
 */
/*
 * aarch64 syscall sites, again searched for the tests today (there is no
 * aarch64 patcher; interception there is seccomp's job exactly as on i386):
 *
 *  - STATIC: "mov w8, #N" (movz, imm16; D2.. or 52.. with rd==8) immediately
 *    followed by "svc #0" (D4 00 00 01). Eight-byte words: the pair is the
 *    4 instructions glibc emits, the number known at scan time, and - as on
 *    i386 - what patching would rewrite if a patcher existed. LLVM's own
 *    syscall template emits the same pair.
 *
 *  - BARE:   an "svc #0" without such a move next to it: the number computed
 *    at run time, a different register, or data that merely looks like a
 *    syscall. Four bytes.
 */
int scan_i386(const unsigned char *code, size_t len, scan_site_t *sites, int max);

/*
 * aarch64 syscall sites, again searched for the tests today (there is no
 * aarch64 patcher; interception there is seccomp's job exactly as on i386):
 *
 *  - STATIC: "mov w8, #N" (movz, imm16; D2.. or 52.. with rd==8) immediately
 *    followed by "svc #0" (D4 00 00 01). Eight-byte words: the pair is the
 *    4 instructions glibc emits, the number known at scan time, and - as on
 *    i386 - what patching would rewrite if a patcher existed. LLVM's own
 *    syscall template emits the same pair.
 *
 *  - BARE:   an "svc #0" without such a move next to it: the number computed
 *    at run time, a different register, or data that merely looks like a
 *    syscall. Four bytes.
 */
int scan_aarch64(const unsigned char *code, size_t len, scan_site_t *sites, int max);

#endif
