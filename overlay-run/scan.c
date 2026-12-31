/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "scan.h"

/* "mov %rcx,%r10": the kernel's fourth argument comes from the C ABI's 4th */
static const unsigned char MOV_R10[3] = { 0x49, 0x89, 0xca };
/* "mov $imm32,%rax" */
static const unsigned char MOVQ_RAX[3] = { 0x48, 0xc7, 0xc0 };

static uint32_t imm32(const unsigned char *p);

/*
 * A sequence of register-only operations between a number load and its
 * syscall: LLVM's own syscall loaders emit for example
 *
 *   b8 imm32         mov $N,%eax
 *   4c 89 fe         mov %rsi,%rdi       (an argument moved for the kernel)
 *   45 31 d2         xor %r10d,%r10d
 *   0f 05            syscall
 *
 * Only mov/xor with both operands encoded directly (mod=11) are accepted,
 * and none may write %rsp, because those survive a copy verbatim: the
 * trampoline runs them first and saves the argument frame afterwards, which
 * is the very register state the original syscall would have read. mov/xor
 * write the r/m side, so the r/m register is what must not be %rsp (- unless
 * REX.B widens it to r12, which a copy handles exactly as the original did).
 */
static int reg_ops_valid(const unsigned char *ops, size_t len)
{
	size_t t = 0;

	while (t < len) {
		int rex = (ops[t] & 0xf0) == 0x40;
		unsigned char op, modrm;
		size_t il;

		if (rex) {
			if (len - t < 2)
				return 0;
			op = ops[t + 1];
			il = 3;
		} else {
			op = ops[t];
			il = 2;
		}
		if (op == 0x89 || op == 0x31) {
			/* mov / xor between registers */
			if (len - t < il)
				return 0;
			modrm = ops[t + il - 1];
			if ((modrm & 0xc0) != 0xc0)
				return 0;
			if (!rex && (modrm & 0x07) == 0x04)
				return 0;   /* the copy would write %rsp */
			t += il;
		} else if (op >= 0xb8 && op <= 0xbf) {
			/* mov r32, imm32 - a constant argument load: the opcode
			 * byte (two with a REX prefix) plus four immediate bytes */
			if (len - t < il + 3)
				return 0;
			t += il + 3;
		} else if (op == 0xc7) {
			/* mov r/m32, imm32, register form only */
			if (len - t < il + 3)
				return 0;
			modrm = ops[t + il - 1];
			if ((modrm & 0xc0) != 0xc0 || (modrm & 0x38) != 0)
				return 0;
			if (!rex && (modrm & 0x07) == 0x04)
				return 0;
			t += il + 3;
		} else if (op == 0x85) {
			/* test between registers; the flags are dead at the
			 * syscall anyway, so replaying it is harmless */
			if (len - t < il)
				return 0;
			modrm = ops[t + il - 1];
			if ((modrm & 0xc0) != 0xc0)
				return 0;
			t += il;
		} else {
			return 0;
		}
	}
	return t == len;
}

#ifndef OV_NO_DYN
/*
 * Length of one instruction at p that is safe to copy to the far end of a
 * trampoline and issue there after the result is in: register only - no
 * memory that the length rules would guess, no rip-relative, no branches,
 * never writing %rsp. Returns the length, 0 to refuse.
 */
static size_t replays_ok(const unsigned char *p, size_t room)
{
	int rex;
	unsigned char op;
	unsigned char modrm;
	size_t n;

	/* a REX prefix is followed by the opcode, and the opcode has to be inside
	 * the bytes we were given: the scan ends where the code does */
	if (room < 1)
		return 0;
	rex = (p[0] & 0xf0) == 0x40;
	if (rex && room < 2)
		return 0;
	op = rex ? p[1] : p[0];

	switch (op) {
	case 0x85: case 0x39: case 0x3b:    /* test / cmp between registers */
		n = rex ? 3 : 2;
		if (room < n)
			return 0;
		modrm = p[n - 1];
		return (modrm & 0xc0) == 0xc0 ? n : 0;
	case 0x89: case 0x31:               /* mov / xor between registers */
		n = rex ? 3 : 2;
		if (room < n)
			return 0;
		modrm = p[n - 1];
		if ((modrm & 0xc0) != 0xc0)
			return 0;
		if ((p[0] & 0x01) == 0 && (modrm & 0x07) == 0x04)
			return 0;   /* the copy would write %rsp */
		return n;
	case 0x83: case 0xc1:               /* register groups with an imm8 */
		n = rex ? 4 : 3;
		if (room < n)
			return 0;
		modrm = p[n - 2];
		if ((modrm & 0xc0) != 0xc0)
			return 0;
		/* 83 with the cmp subcode only reads; every other subcode and
		 * every c1 shift writes the r/m side */
		if ((p[0] & 0x01) == 0 && (modrm & 0x07) == 0x04 &&
		    (op != 0x83 || (modrm & 0x38) != 0x38))
			return 0;
		return n;
	case 0xd1: case 0xd3:               /* shifts by one or by %cl */
		n = rex ? 3 : 2;
		if (room < n)
			return 0;
		modrm = p[n - 1];
		if ((modrm & 0xc0) != 0xc0)
			return 0;
		if ((p[0] & 0x01) == 0 && (modrm & 0x07) == 0x04)
			return 0;
		return n;
	case 0x3d:                          /* cmp (e)ax, imm32 */
		n = rex ? 6 : 5;
		if (room < n)
			return 0;
		if (rex && p[0] != 0x48)
			return 0;
		return n;
	case 0x90:
		return 1;
	default:
		return 0;
	}
}

/* length of a pop (0x58-0x5f, or the REX.B forms r8-r15), 0 to refuse */
static size_t pop_len(const unsigned char *p, size_t room)
{
	if (room < 1)
		return 0;
	if (p[0] >= 0x58 && p[0] <= 0x5f)
		return 1;
	/* the REX form has a second byte, which has to be inside the code */
	if (room >= 2 && p[0] >= 0x40 && p[0] <= 0x41 && p[1] >= 0x58 && p[1] <= 0x5f)
		return 2;
	return 0;
}

/* length of an Intel multi-byte NOP at p (optionally 0x66-prefixed), the
 * canonical alignment padding put between functions: 0 when what follows is
 * not one of the pure no-op forms */
size_t ov_x86_pad_nop_len(const unsigned char *p, size_t room)
{
	size_t n = 2;
	unsigned char modrm, mod, rm;
	size_t sib = 0, disp = 0;

	/* the caller can be at the very end of the code, with nothing left to read */
	if (room < 1)
		return 0;
	if (p[0] == 0x66) {
		p++;
		room--;
	}
	if (room < n + 1 || p[0] != 0x0f || p[1] != 0x1f)
		return 0;
	modrm = p[n];
	mod = modrm >> 6;
	rm = modrm & 0x07;
	if (mod == 3)
		return n + 1;   /* nopl reg */
	if (mod == 0 && rm == 5)
		return 0;       /* rip-relative is never padding */
	if (rm == 4) {
		unsigned char s;

		if (room < n + 2)
			return 0;
		s = p[n + 1];
		sib = 1;
		if ((s & 0x07) == 4 || (mod == 0 && (s & 0x07) == 5))
			return 0;   /* rsp-based base or an index=rip sib */
	}
	if (mod == 1)
		disp = 1;
	else if (mod == 2)
		disp = 4;
	if (room < n + sib + disp)
		return 0;
	return n + sib + disp;
}

/* At i (the syscall), how many following bytes the closure needs to steal so
 * the redirect has room (at least three whole instructions' worth of tail
 * after the two syscall bytes) and everything stolen is whole and safe.
 * A tail that closes with a ret is stolen with it instead: the ret makes
 * the trampoline's return, so the >= 3-byte room rule may fall short, which
 * the alignment padding behind the site must then cover.
 * Returns the stolen length, 0 to leave the site alone. */
static int try_dyn(const unsigned char *code, size_t i, size_t len,
	scan_site_t *s)
{
	size_t stolen = 0;
	int ret_tail = 0;

	while (stolen < 3) {
		size_t one;

		if (i + 2 + stolen >= len)
			return 0;
		if (code[i + 2 + stolen] == 0xc3) {
			ret_tail = 1;
			stolen += 1;
			break;
		}
		one = replays_ok(code + i + 2 + stolen, len - i - 2 - stolen);
		if (one == 0) {
			/* a pop is only safe right before the ret that closes
			 * the site: the pair is the epilogue and runs behind
			 * the trampoline's frame drop */
			one = pop_len(code + i + 2 + stolen, len - i - 2 - stolen);
			if (one == 0 || i + 2 + stolen + one >= len ||
			    code[i + 2 + stolen + one] != 0xc3)
				return 0;
			stolen += one + 1;
			ret_tail = 1;
			break;
		}
		stolen += one;
		if (stolen > 16)
			return 0;
	}
	if (ret_tail && stolen + 2 < 5 && !ov_x86_pad_nop_len(
			code + i + 2 + stolen, len - i - 2 - stolen))
		return 0;
	s->offset = i;
	s->nr = 0;
	s->kind = ret_tail ? SCAN_SITE_DYN_RET : SCAN_SITE_DYN;
	s->len = (unsigned char)(stolen + 2);
	return 1;
}
#endif   /* OV_NO_DYN */

/* At i (the syscall instruction), try to match "b8 imm32" up to 20 bytes of
 * pure register operations in front of it; the longest match wins. From the
 * b8 pattern in front (5 bytes with its immediate) the distance to the
 * syscall is 5 + m, and the whole thing is len = 7 + m bytes. Returns 1
 * with s filled on success. */
static int try_mov_alt(const unsigned char *code, size_t i, scan_site_t *s)
{
	int m;

	for (m = 20; m >= 1; m--) {
		size_t total = (size_t)m + 5;
		size_t st;

		if (i < total)
			continue;
		st = i - total;
		if (code[st] != 0xb8)
			continue;
		if (!reg_ops_valid(code + st + 5, (size_t)m))
			continue;
		s->offset = st;
		s->nr = imm32(code + st + 1);
		s->kind = SCAN_SITE_MOV_ALT;
		s->len = (size_t)(total + 2) & 0xff;
		return 1;
	}
	return 0;
}

static uint32_t imm32(const unsigned char *p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8)
		| ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static int is(const unsigned char *p, const unsigned char *what, size_t n)
{
	while (n--)
		if (*p++ != *what++)
			return 0;
	return 1;
}

/*
 * The syscall instruction sits at i. Working backwards, the numbered forms are
 *
 *   b8 imm32                          7 bytes, nothing between
 *   48 c7 c0 imm32                    9 bytes
 *   b8 imm32 49 89 ca                10 bytes, the 4th argument moved first
 *   48 c7 c0 imm32 49 89 ca          12 bytes, both
 *
 * so in every case the number is the four bytes ending just before the move or
 * the syscall, and the longest form is tried first so that the move is not
 * mistaken for a bare syscall.
 */
int scan_x86_64(const unsigned char *code, size_t len, scan_site_t *sites, int max)
{
	int found = 0;
	size_t i;

	for (i = 0; i + 1 < len; i++) {
		scan_site_t s;

		if (code[i] != 0x0f || code[i + 1] != 0x05)
			continue;
		if (i >= 10 && is(code + i - 10, MOVQ_RAX, 3) && is(code + i - 3, MOV_R10, 3)) {
			s.offset = i - 10;
			s.nr = imm32(code + i - 7);
			s.kind = SCAN_SITE_MOVQ_RAX;
			s.len = 12;
		} else if (i >= 8 && code[i - 8] == 0xb8 && is(code + i - 3, MOV_R10, 3)) {
			s.offset = i - 8;
			s.nr = imm32(code + i - 7);
			s.kind = SCAN_SITE_MOV_R10;
			s.len = 10;
		} else if (i >= 7 && is(code + i - 7, MOVQ_RAX, 3)) {
			s.offset = i - 7;
			s.nr = imm32(code + i - 4);
			s.kind = SCAN_SITE_MOVQ_RAX;
			s.len = 9;
		} else if (i >= 5 && code[i - 5] == 0xb8) {
			s.offset = i - 5;
			s.nr = imm32(code + i - 4);
			s.kind = SCAN_SITE_STATIC;
			s.len = 7;
		} else if (try_mov_alt(code, i, &s)) {
			/* the number sits a few register operations back; keep it */
#ifndef OV_NO_DYN
		} else if (try_dyn(code, i, len, &s)) {
#endif
			/* dyn: the number sits in %rax and stays there; the tail's
			 * compare is stolen with it and replayed in the tramp */
		} else {
			s.offset = i;
			s.nr = 0;
			s.kind = SCAN_SITE_BARE;
			s.len = 2;
		}
		if (found < max)
			sites[found] = s;
		found++;
		i++; /* skip the second syscall byte */
	}
	return found;
}
