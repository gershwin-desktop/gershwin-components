/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "../scan.h"
#include "../ehranges.h"
/* one translation unit with the scanner, which every build that has the one has */
#include "ehranges.c"

/* "mov %rcx,%r10": the kernel's fourth argument comes from the C ABI's 4th */
static const unsigned char MOV_R10[3] = { 0x49, 0x89, 0xca };
/* "mov $imm32,%rax" */
static const unsigned char MOVQ_RAX[3] = { 0x48, 0xc7, 0xc0 };

static uint32_t imm32(const unsigned char *p);

/*
 * A sequence of register operations between a number load and its syscall:
 * LLVM's own syscall stubs emit for example
 *
 *   b8 imm32         mov $N,%eax
 *   4c 89 fe         mov %rsi,%rdi       (an argument moved for the kernel)
 *   45 31 d2         xor %r10d,%r10d
 *   0f 05            syscall
 *
 * and glibc's loader reads its own name with
 *
 *   b8 0b 01 00 00   mov $267,%eax       (readlinkat)
 *   48 8d 35 rel32   lea str(%rip),%rsi  ("/proc/self/exe")
 *   48 8d 9d d32     lea -0x1020(%rbp),%rbx
 *   48 89 da         mov %rbx,%rdx
 *   0f 05            syscall
 *
 * The patcher overwrites the number load with its call and runs these
 * operations first in the trampoline, then saves the argument frame, which is
 * then the very register state the original syscall would have read. So only
 * operations that survive a copy are accepted: mov/xor between registers, a
 * constant into a register, test, and lea, whose address is only computed,
 * never read. None may touch %rax, which in the copy does not hold the number
 * yet, or %rsp, which in the copy sits one return address lower (so no lea off
 * %rsp either). A rip-relative lea is relative to where it runs: *rip gets the
 * offset of its displacement in the instruction, for the patcher to re-aim from
 * the copy, and 0 for every other operation.
 *
 * Returns the length of the operation at p, 0 to refuse it.
 */
size_t lf_x86_mid_op_len(const unsigned char *p, size_t room, size_t *rip)
{
	int rex, r, x, b;
	unsigned char op, modrm;
	size_t il;

	*rip = 0;
	if (room < 1)
		return 0;
	rex = (p[0] & 0xf0) == 0x40;
	if (rex && room < 2)
		return 0;
	r = rex && (p[0] & 4);
	x = rex && (p[0] & 2);
	b = rex && (p[0] & 1);
	op = rex ? p[1] : p[0];
	il = rex ? 3 : 2;   /* through the modrm byte, where there is one */

	if (op == 0x89 || op == 0x31) {
		/* mov / xor between registers: reads reg, writes r/m */
		if (room < il)
			return 0;
		modrm = p[il - 1];
		if ((modrm & 0xc0) != 0xc0)
			return 0;
		if (!b && ((modrm & 0x07) == 0x04 || (modrm & 0x07) == 0))
			return 0;   /* writes %rsp or %rax */
		if (!r && (modrm & 0x38) == 0)
			return 0;   /* reads %rax */
		return il;
	}
	if (op >= 0xb8 && op <= 0xbf) {
		/* mov r32, imm32: a constant argument (REX.W makes it imm64) */
		if (rex && (p[0] & 8))
			return 0;
		if (!b && (op == 0xb8 || op == 0xbc))
			return 0;
		return room < il + 3 ? 0 : il + 3;
	}
	if (op == 0xc7) {
		/* mov r/m32, imm32, register form only */
		if (room < il + 4)
			return 0;
		modrm = p[il - 1];
		if ((modrm & 0xc0) != 0xc0 || (modrm & 0x38) != 0)
			return 0;
		if (!b && ((modrm & 0x07) == 0x04 || (modrm & 0x07) == 0))
			return 0;
		return il + 4;
	}
	if (op == 0x85) {
		/* test between registers; the flags are dead at the syscall
		 * anyway, so replaying it is harmless */
		if (room < il)
			return 0;
		modrm = p[il - 1];
		return (modrm & 0xc0) == 0xc0 ? il : 0;
	}
	if (op == 0x8d) {
		unsigned char mod, rm, reg;
		size_t n = il, disp = 0;

		if (room < il)
			return 0;
		modrm = p[il - 1];
		mod = modrm >> 6;
		rm = modrm & 0x07;
		reg = (unsigned char)(((modrm >> 3) & 0x07) | (r ? 8 : 0));
		if (mod == 3 || reg == 0 || reg == 4)
			return 0;
		if (rm == 4) {
			unsigned char sib, base, index;

			if (room < il + 1)
				return 0;
			sib = p[il];
			n++;
			base = (unsigned char)((sib & 0x07) | (b ? 8 : 0));
			index = (unsigned char)(((sib >> 3) & 0x07) | (x ? 8 : 0));
			if (index == 0)
				return 0;
			if (base == 4 && index == 4 && mod != 0 && mod != 3) {
				/* disp(%rsp): the copy runs one return address lower, so
				 * the patcher adds 8 to the displacement, which the
				 * scanner has to know fits */
				if (mod == 1 && (room < il + 2 || (signed char)p[il + 1] > 119))
					return 0;
				*rip = n | (mod == 1 ? LF_MID_RSP8 : LF_MID_RSP32);
			} else if ((sib & 0x07) == 5 && mod == 0)
				disp = 4;   /* no base, a 32-bit displacement */
			else if (base == 0 || base == 4)
				return 0;
		} else if (mod == 0 && rm == 5) {
			disp = 4;
			*rip = n;
		} else if (rm == 0 && !b) {
			return 0;
		}
		if (mod == 1)
			disp = 1;
		else if (mod == 2)
			disp = 4;
		if (room < n + disp)
			return 0;
		return n + disp;
	}
	return 0;
}

static int reg_ops_valid(const unsigned char *ops, size_t len)
{
	size_t t = 0, n, rip;

	while (t < len) {
		n = lf_x86_mid_op_len(ops + t, len - t, &rip);
		if (!n)
			return 0;
		t += n;
	}
	return 1;
}

#ifndef LF_NO_DYN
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
	if (p[0] == 0xc9)
		return 1;   /* leave */
	/* the REX form has a second byte, which has to be inside the code */
	if (room >= 2 && p[0] >= 0x40 && p[0] <= 0x41 && p[1] >= 0x58 && p[1] <= 0x5f)
		return 2;
	return 0;
}

/* length of an Intel multi-byte NOP at p (optionally 0x66-prefixed), the
 * canonical alignment padding put between functions: 0 when what follows is
 * not one of the pure no-op forms */
size_t lf_x86_pad_nop_len(const unsigned char *p, size_t room)
{
	size_t pre = 0, sib = 0, disp = 0;
	unsigned char modrm, mod, rm;

	/* the caller can be at the very end of the code, with nothing left to read */
	if (room < 1)
		return 0;
	/* the plain one- and two-byte nops (nop, xchg %ax,%ax) that musl and
	 * others pad with */
	if (p[0] == 0x90)
		return 1;
	if (room >= 2 && p[0] == 0x66 && p[1] == 0x90)
		return 2;
	if (p[0] == 0x66) {
		pre = 1;
		p++;
		room--;
	}
	/* 0f 1f and its ModRM byte */
	if (room < 3 || p[0] != 0x0f || p[1] != 0x1f)
		return 0;
	modrm = p[2];
	mod = modrm >> 6;
	rm = modrm & 0x07;
	if (mod == 3)
		return pre + 3;   /* nopl reg */
	if (mod == 0 && rm == 5)
		return 0;       /* rip-relative is never padding */
	if (rm == 4) {
		unsigned char s;

		if (room < 4)
			return 0;
		s = p[3];
		sib = 1;
		if ((s & 0x07) == 4 || (mod == 0 && (s & 0x07) == 5))
			return 0;   /* rsp-based base or an index=rip sib */
	}
	if (mod == 1)
		disp = 1;
	else if (mod == 2)
		disp = 4;
	if (room < 3 + sib + disp)
		return 0;
	return pre + 3 + sib + disp;
}

/*
 * One operation the patcher may run itself in a trampoline, in place of the
 * ones that set up a syscall in front of it: a register copy (64 or 32 bit,
 * neither end %rsp), "mov $imm32,%reg", and a load or a store at a byte displacement off
 * %rsp ("mov 0x20(%rsp),%r9", the seventh argument of musl's wrappers). Returns
 * its length, 0 for anything else; *fix gets the offset of the %rsp
 * displacement, which the copy raises by 8 (the call pushed a return address),
 * else 0.
 */
size_t lf_x86_pre_op_len(const unsigned char *p, size_t room, size_t *fix)
{
	size_t k = 0;
	unsigned char rex = 0, op, m;
	int reg, rm;

	*fix = 0;
	if (room >= 1 && (p[0] & 0xf0) == 0x40)
		rex = p[k++];
	if (k + 1 > room)
		return 0;
	op = p[k];
	if (op >= 0xb8 && op <= 0xbf && !(rex & 8))
		return (k + 5 <= room && ((op & 7) | ((rex & 1) ? 8 : 0)) != 4) ? k + 5 : 0;
	if (k + 2 > room || (op != 0x89 && op != 0x8b))
		return 0;
	m = p[k + 1];
	reg = ((m >> 3) & 7) | ((rex & 4) ? 8 : 0);
	rm = (m & 7) | ((rex & 1) ? 8 : 0);
	if ((m & 0xc0) == 0xc0)
		return (reg == 4 || rm == 4) ? 0 : k + 2;
	/* load: mov disp8(%rsp),%reg = 8b modrm(mod 1, rm 4) 24 disp8 */
	/* store: mov %reg,disp8(%rsp), the same bytes with opcode 89 (musl's
	 * __syscall_cp_asm keeps the cancellation word there) */
	/* the same off %rbp (mod 1, rm 5), which the call leaves alone */
	if (((m & 0xc7) == 0x45) && !(rex & 1) && k + 3 <= room && reg != 4)
		return k + 3;
	if ((m & 0xc7) == 0x44 && !(rex & 1) && k + 4 <= room && p[k + 2] == 0x24 && reg != 4) {
		*fix = k + 3;
		return k + 4;
	}
	return 0;
}

/* the operations that end at i, n of them: their total length, 0 when the bytes
 * in front of the syscall are not n such operations. Each is 2 to 6 bytes, so
 * every length is tried at each step and the first chain that fits is kept. */
static size_t pre_chain(const unsigned char *code, size_t i, int n)
{
	size_t l, fix;

	if (n == 0)
		return 0;
	for (l = 6; l >= 2; l--) {   /* the longest reading first: 48 89 d6, not 89 d6 */
		size_t rest;

		if (l > i || lf_x86_pre_op_len(code + i - l, l, &fix) != l)
			continue;
		if (n == 1)
			return l;
		rest = pre_chain(code, i - l, n - 1);
		if (rest)
			return rest + l;
	}
	return 0;
}

/* At i (the syscall), how many following bytes the closure needs to steal so
 * the redirect has room (at least three whole instructions' worth of tail
 * after the two syscall bytes) and everything stolen is whole and safe.
 * A tail that closes with a ret is stolen with it instead: the ret makes
 * the trampoline's return, so the >= 3-byte room rule may fall short, which
 * the alignment padding behind the site must then cover.
 * Returns the stolen length, 0 to leave the site alone. */
static int try_dyn(const unsigned char *code, size_t i, size_t len,
	scan_site_t *s, size_t pre)
{
	size_t stolen = 0;
	int ret_tail = 0;

	while (pre + 2 + stolen < 5) {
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
	if (ret_tail && pre + stolen + 2 < 5 && lf_x86_pad_nop_len(
			code + i + 2 + stolen, len - i - 2 - stolen) < 5 - (pre + stolen + 2))
		return 0;
	s->offset = i - pre;
	s->nr = 0;
	s->kind = ret_tail ? SCAN_SITE_DYN_RET : SCAN_SITE_DYN;
	s->len = (unsigned char)(pre + stolen + 2);
	s->pre = (unsigned char)pre;
	return 1;
}
#endif   /* LF_NO_DYN */

/* At i (the syscall instruction), try to match "b8 imm32" up to 20 bytes of
 * register operations (see lf_x86_mid_op_len) in front of it; the longest match wins. From the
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
 * A length decoder for x86_64 instructions, enough to tell whether the two
 * bytes 0f 05 start an instruction or sit inside one: "movzbl 5(%rdi,%rcx),%edx"
 * is 0f b6 54 0f 05, and a "syscall" patched into its displacement turns the
 * program into garbage (headless Chromium crashed on exactly that). Returns the
 * length of the instruction at p, 0 for bytes that are no instruction.
 */
static size_t x86_len(const unsigned char *p, size_t room)
{
	size_t n = 0;
	int opsz = 0, adsz = 0, rexw = 0, imm = 0, modrm = 1, map = 0;
	unsigned char op, mr;
	int vex = 0;

#define NEED(k) do { if (n + (k) > room) return 0; } while (0)
	for (;;) {
		NEED(1);
		op = p[n];
		if (op == 0x66) opsz = 1;
		else if (op == 0x67) adsz = 1;
		else if (op == 0xf0 || op == 0xf2 || op == 0xf3 || op == 0x2e || op == 0x36 ||
			 op == 0x3e || op == 0x26 || op == 0x64 || op == 0x65)
			;
		else
			break;
		if (++n > 14)
			return 0;
	}
	if ((op & 0xf0) == 0x40) {
		rexw = op & 8;
		n++;
		NEED(1);
		op = p[n];
	}
	if (op == 0xc5 || op == 0xc4 || op == 0x62) {
		/* VEX / EVEX (in 64-bit mode these opcodes are always the prefix) */
		size_t pl = op == 0xc5 ? 2 : op == 0xc4 ? 3 : 4;

		NEED(pl + 2);
		map = op == 0xc5 ? 1 : op == 0x62 ? (p[n + 1] & 7) : (p[n + 1] & 0x1f);
		n += pl;
		op = p[n];
		vex = 1;
		if (map == 3)
			imm = 1;
		else if (map == 1 && ((op >= 0x70 && op <= 0x73) || op == 0xc2 ||
		    op == 0xc4 || op == 0xc5 || op == 0xc6))
			imm = 1;
		else if (map < 1 || map > 6)
			return 0;
	} else if (op == 0x0f) {
		NEED(2);
		op = p[n + 1];
		n += 2;
		map = 1;
		if (op == 0x38) {
			NEED(1);
			op = p[n++];
			map = 2;
		} else if (op == 0x3a) {
			NEED(1);
			op = p[n++];
			map = 3;
			imm = 1;
		} else {
			if (op == 0x05 || op == 0x06 || op == 0x07 || op == 0x08 || op == 0x09 ||
			    op == 0x0b || op == 0x0e || (op >= 0x30 && op <= 0x37) || op == 0x77 ||
			    op == 0xa0 || op == 0xa1 || op == 0xa2 || op == 0xa8 || op == 0xa9 ||
			    op == 0xaa || (op >= 0xc8 && op <= 0xcf))
				modrm = 0;
			if (op >= 0x80 && op <= 0x8f) {
				modrm = 0;
				imm = opsz ? 2 : 4;
			}
			if ((op >= 0x70 && op <= 0x73) || op == 0xa4 || op == 0xac || op == 0xba ||
			    op == 0xc2 || (op >= 0xc4 && op <= 0xc6) || op == 0x0f)
				imm = 1;
		}
	} else {
		int z = opsz ? 2 : 4;

		n++;
		modrm = 0;
		if (op < 0x40) {
			if ((op & 7) < 4)
				modrm = 1;
			else if ((op & 7) == 4)
				imm = 1;
			else if ((op & 7) == 5)
				imm = z;
			else
				return 0;   /* push/pop seg, daa...: invalid in 64-bit mode */
		} else if (op >= 0x50 && op <= 0x5f) {
		} else if (op == 0x63) modrm = 1;
		else if (op == 0x68) imm = z;
		else if (op == 0x69) { modrm = 1; imm = z; }
		else if (op == 0x6a) imm = 1;
		else if (op == 0x6b) { modrm = 1; imm = 1; }
		else if (op >= 0x6c && op <= 0x6f) {}
		else if (op >= 0x70 && op <= 0x7f) imm = 1;
		else if (op == 0x80 || op == 0x82) { modrm = 1; imm = 1; if (op == 0x82) return 0; }
		else if (op == 0x81) { modrm = 1; imm = z; }
		else if (op == 0x83) { modrm = 1; imm = 1; }
		else if (op >= 0x84 && op <= 0x8f) modrm = 1;
		else if (op >= 0x90 && op <= 0x99) {}
		else if (op == 0x9a) return 0;
		else if (op >= 0x9b && op <= 0x9f) {}
		else if (op >= 0xa0 && op <= 0xa3) imm = adsz ? 4 : 8;
		else if (op >= 0xa4 && op <= 0xa7) {}
		else if (op == 0xa8) imm = 1;
		else if (op == 0xa9) imm = z;
		else if (op >= 0xaa && op <= 0xaf) {}
		else if (op >= 0xb0 && op <= 0xb7) imm = 1;
		else if (op >= 0xb8 && op <= 0xbf) imm = rexw ? 8 : z;
		else if (op == 0xc0 || op == 0xc1) { modrm = 1; imm = 1; }
		else if (op == 0xc2) imm = 2;
		else if (op == 0xc3) {}
		else if (op == 0xc6) { modrm = 1; imm = 1; }
		else if (op == 0xc7) { modrm = 1; imm = z; }
		else if (op == 0xc8) imm = 3;
		else if (op == 0xc9 || op == 0xcb || op == 0xcc || op == 0xcf) {}
		else if (op == 0xca) imm = 2;
		else if (op == 0xcd) imm = 1;
		else if (op == 0xce) return 0;
		else if (op >= 0xd0 && op <= 0xd3) modrm = 1;
		else if (op == 0xd4 || op == 0xd5 || op == 0xd6) return 0;
		else if (op == 0xd7) {}
		else if (op >= 0xd8 && op <= 0xdf) modrm = 1;
		else if (op >= 0xe0 && op <= 0xe7) imm = 1;
		else if (op == 0xe8 || op == 0xe9) imm = 4;
		else if (op == 0xea) return 0;
		else if (op == 0xeb) imm = 1;
		else if (op >= 0xec && op <= 0xef) {}
		else if (op == 0xf1 || op == 0xf4 || op == 0xf5 || (op >= 0xf8 && op <= 0xfd)) {}
		else if (op == 0xf6 || op == 0xf7) {
			modrm = 1;
			NEED(1);
			if (((p[n] >> 3) & 7) < 2)
				imm = op == 0xf6 ? 1 : z;
		} else if (op == 0xfe || op == 0xff) modrm = 1;
		else return 0;
	}
	if (vex)
		n++, modrm = 1;
	if (modrm) {
		int mod, rm;

		NEED(1);
		mr = p[n++];
		mod = mr >> 6;
		rm = mr & 7;
		if (mod != 3) {
			if (rm == 4) {
				NEED(1);
				if (mod == 0 && (p[n] & 7) == 5)
					n += 4;
				n++;
			} else if (mod == 0 && rm == 5)
				n += 4;
			if (mod == 1)
				n += 1;
			else if (mod == 2)
				n += 4;
		}
	}
	n += imm;
	NEED(0);
	return n <= room && n <= 15 ? n : 0;
#undef NEED
}

/* is the 16-aligned offset p a place where an instruction certainly starts?
 * That is so behind padding a compiler or assembler wrote to align a function
 * or a loop: a run of int3 (cc cc) or a multi-byte nop that ends exactly at p. */
static int anchor_at(const unsigned char *code, size_t p)
{
	size_t q;

	if (p < 2)
		return 0;
	if (code[p - 1] == 0xcc && code[p - 2] == 0xcc)
		return 1;
	for (q = p > 11 ? p - 11 : 0; q < p; q++) {
		unsigned char a = code[q] == 0x66 ? code[q + 1] : code[q];

		if ((code[q] == 0x90 || (code[q] == 0x66 && code[q + 1] == 0x90) ||
		     (a == 0x0f && q + 1 < p && code[q + (code[q] == 0x66 ? 2 : 1)] == 0x1f) ||
		     (code[q] == 0x66 && code[q + 1] == 0x2e) || code[q] == 0x0f) &&
		    q + x86_len(code + q, p - q) == p && x86_len(code + q, p - q) > 0 &&
		    (code[q] != 0x0f || code[q + 1] == 0x1f))
			return 1;
	}
	return 0;
}

/* is the 0f 05 at i the start of an instruction? First ask the nearest
 * aligned anchors (padding in front of a function or a loop, where an
 * instruction certainly starts): decode forward from one and see whether the
 * walk lands on i. A walk that cannot decode what it meets says nothing and
 * the next anchor is asked. Without a verdict, decode forward from many
 * earlier offsets: x86 code falls back into step within a few instructions, and
 * a site is left out only when (nearly) none of those reach i, so a real
 * syscall is never skipped on a close vote. A site with too little in front
 * to tell is taken as it is. */
static int anchor_at(const unsigned char *code, size_t p);

/* decode from offset from up to offset to: 1 when it lands on to, 0 when it
 * steps over it, -1 when it meets bytes that are no instruction */
static int walk_to(const unsigned char *code, size_t len, size_t from, size_t to)
{
	size_t pos = from;

	while (pos < to) {
		size_t l = x86_len(code + pos, len - pos);

		if (!l)
			return -1;
		pos += l;
	}
	return pos == to;
}

static int hint_verdict(const unsigned char *code, size_t len, size_t i, const scan_hint_t *h)
{
	uint64_t a = h->vbase + i;
	size_t lo = 0, hi = h->n;

	while (lo < hi) {
		size_t mid = (lo + hi) / 2;

		if (h->rng[mid].start <= a)
			lo = mid + 1;
		else
			hi = mid;
	}
	if (lo > 0 && a < h->rng[lo - 1].end) {
		/* inside a function: decode from its first byte */
		uint64_t st = h->rng[lo - 1].start;
		size_t pos;

		if (st < h->vbase)
			return -1;
		pos = (size_t)(st - h->vbase);
		while (pos < i) {
			size_t l = x86_len(code + pos, len - pos);

			if (!l)
				return -1;
			pos += l;
		}
		return pos == i;
	}
	{
		/* between functions: padding, hand-written assembly without unwind
		 * information, or data kept in the code. Code decodes cleanly from
		 * where the gap starts (or from padding in it) up to the site; a
		 * table does not stay valid for more than a few instructions */
		uint64_t pe = lo > 0 ? h->rng[lo - 1].end : 0;
		uint64_t ns = lo < h->n ? h->rng[lo].start : ~(uint64_t)0;
		size_t from, p;
		int tries = 0;

		if (pe < h->vbase)
			return -1;
		from = (size_t)(pe - h->vbase);
		if (from > i)
			return -1;
		if (i - from <= 8192 && walk_to(code, len, from, i) == 1)
			return 1;
		for (p = i & ~(size_t)15; p > from && i - p <= 8192 && tries < 8; p -= 16) {
			if (p >= i || !anchor_at(code, p))
				continue;
			tries++;
			if (walk_to(code, len, p, i) == 1)
				return 1;
		}
		if (ns - pe < 32)
			return -1;
		if (i >= 5 && code[i - 5] == 0xb8 && (code[i - 4] | code[i - 3] << 8) < 1024 &&
		    !code[i - 2] && !code[i - 1])
			return 1;
		return 0;
	}
}

static int at_boundary(const unsigned char *code, size_t len, size_t i, const scan_hint_t *hint)
{
	int hit = 0, miss = 0, asked = 0;
	size_t s, p;

	if (hint && hint->n) {
		int v = hint_verdict(code, len, i, hint);

		if (v >= 0)
			return v;
	}

	for (p = (i & ~(size_t)15); p >= 16 && asked < 4 && p + 16 > i - (i > 65536 ? 65536 : i); p -= 16) {
		size_t pos = p;
		int ok = 1;

		if (p >= i || !anchor_at(code, p))
			continue;
		asked++;
		while (pos < i) {
			size_t l = x86_len(code + pos, len - pos);

			if (!l) {
				ok = 0;
				break;
			}
			pos += l;
		}
		if (!ok)
			continue;
		if (pos == i)
			return 1;
		return 0;
	}
	for (s = i > 40 ? i - 40 : 0; s + 6 <= i; s++) {
		size_t pos = s;

		while (pos < i) {
			size_t l = x86_len(code + pos, len - pos);

			if (!l)
				break;
			pos += l;
		}
		if (pos == i)
			hit++;
		else if (pos > i)
			miss++;
	}
	return hit + miss < 4 || hit * 5 >= miss;
}

#ifndef LF_NO_DYN
/* a site whose number is set by the operations in front of the syscall and
 * whose tail is too short to steal alone: take up to four of those operations
 * into the site, the fewest that make it long enough */
static int try_dyn_pre(const unsigned char *code, size_t len, size_t i, scan_site_t *s,
	const scan_hint_t *hint)
{
	int n;

	for (n = 1; n <= 4; n++) {
		size_t pre = pre_chain(code, i, n);

		if (pre && at_boundary(code, len, i - pre, hint) && try_dyn(code, i, len, s, pre))
			return 1;
	}
	return 0;
}
#endif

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
int scan_x86_64_h(const unsigned char *code, size_t len, scan_site_t *sites, int max,
	const scan_hint_t *hint)
{
	int found = 0;
	size_t i;

	for (i = 0; i + 1 < len; i++) {
		scan_site_t s;

		s.pre = 0;
		if (code[i] != 0x0f || code[i + 1] != 0x05)
			continue;
		if (!at_boundary(code, len, i, hint))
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
#ifndef LF_NO_DYN
		} else if (try_dyn(code, i, len, &s, 0) || try_dyn_pre(code, len, i, &s, hint)) {
#endif
			/* dyn: the number sits in %rax and stays there; the tail's
			 * compare is stolen with it and replayed in the tramp */
		} else {
			s.offset = i;
			s.nr = 0;
			s.kind = SCAN_SITE_BARE;
			s.len = 2;
			s.pre = 0;
		}
		if (found < max)
			sites[found] = s;
		found++;
		i++; /* skip the second syscall byte */
	}
	return found;
}

int scan_x86_64(const unsigned char *code, size_t len, scan_site_t *sites, int max)
{
	return scan_x86_64_h(code, len, sites, max, 0);
}
