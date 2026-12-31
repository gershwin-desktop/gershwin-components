/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "ehranges.h"

#define PT_LOAD 1
#define PT_GNU_EH_FRAME 0x6474e550u

static uint32_t rd32(const unsigned char *p)
{
	return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static uint64_t rd64(const unsigned char *p)
{
	return (uint64_t)rd32(p) | (uint64_t)rd32(p + 4) << 32;
}

/* a LEB128 number, advancing *p; 0 past the end */
static uint64_t uleb(const unsigned char **p, const unsigned char *end)
{
	uint64_t v = 0;
	int sh = 0;

	while (*p < end) {
		unsigned char b = *(*p)++;

		if (sh < 64)
			v |= (uint64_t)(b & 0x7f) << sh;
		sh += 7;
		if (!(b & 0x80))
			break;
	}
	return v;
}

/* the size of a pointer in encoding enc (low nibble), 0 for one not handled */
static int enc_size(int enc)
{
	switch (enc & 0x0f) {
	case 0x02: case 0x0a: return 2;
	case 0x03: case 0x0b: return 4;
	case 0x04: case 0x0c: return 8;
	default: return 0;
	}
}

static int64_t enc_val(const unsigned char *p, int enc)
{
	switch (enc & 0x0f) {
	case 0x02: return (uint16_t)(p[0] | p[1] << 8);
	case 0x0a: return (int16_t)(p[0] | p[1] << 8);
	case 0x03: return rd32(p);
	case 0x0b: return (int32_t)rd32(p);
	default: return (int64_t)rd64(p);
	}
}

/* the encoding of the FDE pointers ('R') of the CIE at c, or -1 */
static int cie_enc(const unsigned char *c, const unsigned char *end)
{
	const unsigned char *p = c + 8, *aug;
	uint32_t id;
	int ver, enc = 0x00;

	if (c + 12 > end)
		return -1;
	id = rd32(c + 4);
	if (id != 0)
		return -1;
	ver = *p++;
	aug = p;
	while (p < end && *p)
		p++;
	if (p >= end)
		return -1;
	p++;
	uleb(&p, end);                       /* code alignment */
	uleb(&p, end);                       /* data alignment (signed, skipped) */
	if (ver == 1)
		p++;                         /* return register */
	else
		uleb(&p, end);
	if (aug[0] != 'z')
		return 0;                    /* no augmentation data: absolute pointers */
	{
		uint64_t alen = uleb(&p, end);
		const unsigned char *q = p, *ae = p + alen;
		const unsigned char *a;

		if (ae > end)
			return -1;
		for (a = aug + 1; *a; a++) {
			if (*a == 'R')
				enc = *q++;
			else if (*a == 'L')
				q++;
			else if (*a == 'P') {
				int pe = *q++;

				q += enc_size(pe);
			} else if (*a != 'S' && *a != 'B')
				return -1;
		}
	}
	return enc;
}

/* one FDE's range at vaddr fv (at buffer f); 0 when it cannot be read */
static int fde_range(const unsigned char *f, const unsigned char *ehf, const unsigned char *end,
	uint64_t fv, eh_rng_t *r, const unsigned char **ccie, int *cenc)
{
	uint32_t len = rd32(f), cp;
	const unsigned char *cie;
	int enc, sz;
	int64_t pb, range;

	if (len == 0 || len == 0xffffffffu || f + 4 + len > end)
		return 0;
	cp = rd32(f + 4);
	if (cp == 0 || cp > (uint32_t)(f + 4 - ehf))
		return 0;
	cie = f + 4 - cp;
	if (cie != *ccie) {
		*cenc = cie_enc(cie, end);
		*ccie = cie;
	}
	enc = *cenc;
	if (enc < 0)
		return 0;
	sz = enc_size(enc);
	if (!sz || f + 8 + 2 * sz > end)
		return 0;
	pb = enc_val(f + 8, enc);
	range = enc_val(f + 8 + sz, enc & 0x0f);
	if ((enc & 0x70) == 0x10)
		pb += (int64_t)(fv + 8);       /* pc-relative to the field */
	else if (enc & 0x70)
		return 0;
	r->start = (uint64_t)pb;
	r->end = (uint64_t)pb + (uint64_t)range;
	return range > 0;
}

static int build(const unsigned char *hdr, uint64_t hv, size_t hlen,
	const unsigned char *ehf, uint64_t ev, size_t elen, eh_hint_t *h, size_t cap)
{
	size_t n = 0, count, i;
	const unsigned char *ccie = 0, *end = ehf + elen;
	int cenc = -1;

	if (hlen < 12 || hdr[0] != 1 || hdr[2] != 0x03 || hdr[3] != 0x3b)
		return -1;
	count = rd32(hdr + 8);
	if (12 + count * 8 > hlen || count > cap)
		return -1;
	for (i = 0; i < count; i++) {
		int64_t fa = (int32_t)rd32(hdr + 12 + i * 8 + 4);
		uint64_t fv = hv + (uint64_t)fa;
		eh_rng_t r;

		if (fv < ev || fv - ev + 12 > elen)
			continue;
		if (fde_range(ehf + (fv - ev), ehf, end, fv, &r, &ccie, &cenc)) {
			if (n && r.start < h->rng[n - 1].start)
				return -1;   /* the table is not sorted: not understood */
			h->rng[n++] = r;
		}
	}
	h->n = n;
	return n ? 0 : -1;
}

uint64_t eh_vaddr_of(const eh_hint_t *h, uint64_t off)
{
	int i;

	for (i = 0; i < h->nseg; i++)
		if (off >= h->seg_off[i] && off < h->seg_off[i] + h->seg_filesz[i])
			return off - h->seg_off[i] + h->seg_vaddr[i];
	return ~(uint64_t)0;
}

void eh_hint_free(eh_hint_t *h, size_t cap, eh_free_fn fr)
{
	if (h->rng)
		fr(h->rng, cap * sizeof(eh_rng_t));
	h->rng = 0;
	h->n = 0;
}

/* the program headers: loads and the eh_frame_hdr entry */
static int headers(const unsigned char *ph, size_t phnum, size_t phes, eh_hint_t *h,
	uint64_t *hoff, uint64_t *hv, uint64_t *hsz)
{
	size_t i;
	int found = 0;

	h->nseg = 0;
	if (phes < 56)
		return -1;
	for (i = 0; i < phnum; i++) {
		const unsigned char *e = ph + i * phes;
		uint32_t type = rd32(e);

		if (type == PT_LOAD && h->nseg < 8) {
			h->seg_off[h->nseg] = rd64(e + 8);
			h->seg_vaddr[h->nseg] = rd64(e + 16);
			h->seg_filesz[h->nseg] = rd64(e + 32);
			h->nseg++;
		} else if (type == PT_GNU_EH_FRAME) {
			*hoff = rd64(e + 8);
			*hv = rd64(e + 16);
			*hsz = rd64(e + 32);
			found = 1;
		}
	}
	return found ? 0 : -1;
}

int eh_hint_load(eh_read_fn rd, void *ctx, eh_alloc_fn al, eh_free_fn fr,
	eh_hint_t *h, size_t *cap)
{
	unsigned char eh[64], ph[56 * 16];
	uint64_t hoff, hv, hsz, ev, eoff = 0, elen = 0, ptr;
	unsigned char *hb = 0, *eb = 0;
	size_t phnum, i;
	int rc = -1;

	h->rng = 0;
	h->n = 0;
	if (rd(ctx, eh, 64, 0) != 64 || eh[0] != 0x7f || eh[1] != 'E' || eh[4] != 2 ||
	    eh[18] != 62 || eh[19] != 0)
		return -1;
	phnum = eh[56] | eh[57] << 8;
	if (rd64(eh + 32) != 64 || (eh[54] | eh[55] << 8) != 56 || phnum == 0 || phnum > 16 ||
	    rd(ctx, ph, phnum * 56, 64) != (long)(phnum * 56))
		return -1;
	if (headers(ph, phnum, 56, h, &hoff, &hv, &hsz) < 0 || hsz < 12 || hsz > (256u << 20))
		return -1;
	hb = al(hsz);
	if (!hb)
		return -1;
	if (rd(ctx, hb, hsz, hoff) != (long)hsz || hb[0] != 1 || hb[1] != 0x1b)
		goto out;
	ptr = hv + 4 + (uint64_t)(int64_t)(int32_t)rd32(hb + 4);
	ev = ptr;
	for (i = 0; i < (size_t)h->nseg; i++)
		if (ev >= h->seg_vaddr[i] && ev < h->seg_vaddr[i] + h->seg_filesz[i]) {
			eoff = h->seg_off[i] + (ev - h->seg_vaddr[i]);
			elen = h->seg_off[i] + h->seg_filesz[i] - eoff;
		}
	if (!elen || elen > (1024u << 20))
		goto out;
	eb = al(elen);
	if (!eb || rd(ctx, eb, elen, eoff) != (long)elen)
		goto out;
	*cap = rd32(hb + 8);
	if (*cap == 0 || *cap > (64u << 20) / sizeof(eh_rng_t))
		goto out;
	h->rng = al(*cap * sizeof(eh_rng_t));
	if (!h->rng)
		goto out;
	if (build(hb, hv, hsz, eb, ev, elen, h, *cap) == 0)
		rc = 0;
	else
		eh_hint_free(h, *cap, fr);
out:
	if (hb)
		fr(hb, hsz);
	if (eb)
		fr(eb, elen);
	return rc;
}

int eh_hint_mem(const unsigned char *phdr, size_t phnum, size_t phentsize,
	uint64_t bias, eh_alloc_fn al, eh_free_fn fr, eh_hint_t *h, size_t *cap)
{
	uint64_t hoff, hv, hsz, ev;
	const unsigned char *hb, *eb;
	size_t i, elen = 0;

	h->rng = 0;
	h->n = 0;
	if (headers(phdr, phnum, phentsize, h, &hoff, &hv, &hsz) < 0 || hsz < 12)
		return -1;
	hb = (const unsigned char *)(uintptr_t)(hv + bias);
	if (hb[0] != 1 || hb[1] != 0x1b)
		return -1;
	ev = hv + 4 + (uint64_t)(int64_t)(int32_t)rd32(hb + 4);
	for (i = 0; i < (size_t)h->nseg; i++)
		if (ev >= h->seg_vaddr[i] && ev < h->seg_vaddr[i] + h->seg_filesz[i])
			elen = h->seg_vaddr[i] + h->seg_filesz[i] - ev;
	if (!elen)
		return -1;
	eb = (const unsigned char *)(uintptr_t)(ev + bias);
	*cap = rd32(hb + 8);
	if (*cap == 0 || *cap > (64u << 20) / sizeof(eh_rng_t))
		return -1;
	h->rng = al(*cap * sizeof(eh_rng_t));
	if (!h->rng)
		return -1;
	if (build(hb, hv, hsz, eb, ev, elen, h, *cap) == 0)
		return 0;
	eh_hint_free(h, *cap, fr);
	return -1;
}

int eh_hint_describes(const eh_hint_t *h, uint64_t vbase, size_t len)
{
	uint64_t covered = 0, end = vbase + len;
	size_t i;

	for (i = 0; i < h->n; i++) {
		uint64_t a = h->rng[i].start > vbase ? h->rng[i].start : vbase;
		uint64_t b = h->rng[i].end < end ? h->rng[i].end : end;

		if (a < b)
			covered += b - a;
	}
	/*
	 * A C library built without unwind tables, as musl is, lists a handful
	 * of assembly functions only. Taking all the rest for data would leave
	 * most of its calls to the kernel.
	 */
	return covered > len / 2;
}
