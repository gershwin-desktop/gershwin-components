/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Folders stacked on each other, and libraries from one tree only.
 *
 * The file that describes them has one entry per line:
 *
 *   root DIR      the tree with the libraries
 *   own PATH      this path, and all below it, is looked up in the tree only
 *   programs DIR  programs below it run with these layers, others without
 *   sites FILE     where the libraries in the folder of FILE call the kernel
 *                 (see sites.h), so that they are not searched for it
 *   starter PATH  a program that only runs the one its first argument names;
 *                 that one is run in its place
 *   folder PATH   where a stack of layers is seen
 *   layer DIR     its layers: first the one that takes all changes, then the
 *                 others from top to bottom, which are never changed
 *
 * Programs that run without the layers get the variable NAME from
 * LAYERED_FOLDERS_OUTSIDE_NAME when that is set, such as the name of the user.
 *
 * A layer is an ordinary folder. What was removed from a lower layer is noted
 * in the first one as an empty file ".wh.NAME"; ".wh..wh..opq" in a folder says
 * that nothing below it counts. Every descriptor the program holds is a real
 * one of the kernel, so it can be mapped, locked, and handed to other
 * programs; which layer it belongs to is read back from its path.
 */

#include "names.h"
#include "system.h"

#define MAX_FOLDERS 4
#define MAX_LAYERS 16
#define MAX_OWN 32
#define MAX_PROGRAMS 4
#define MAX_LINKS 40

#define O_WRONLY 01
#define O_ACCMODE 03
#define O_CREAT 0100
#define O_EXCL 0200
#define O_TRUNC 01000
#define O_CLOEXEC 02000000
#define O_TMPFILE_BIT 020000000

#define S_IFMT 0170000
#define S_IFDIR 0040000
#define S_IFREG 0100000
#define S_IFLNK 0120000

#define AT_SYMLINK_NOFOLLOW 0x100
#define AT_REMOVEDIR 0x200
#define AT_SYMLINK_FOLLOW 0x400
#define AT_EMPTY_PATH 0x1000

#define DT_DIR 4

#define HIDDEN ".wh."
#define OPAQUE ".wh..wh..opq"

typedef struct {
	const char *shown;
	size_t length;          /* of shown */
	int count;
	const char *layer[MAX_LAYERS];
} folder_t;

static char g_text[16384];
static const char *g_root = "";
static const char *g_own[MAX_OWN];
static const char *g_programs[MAX_PROGRAMS];
static const char *g_starter = "";
static int g_owns, g_program_dirs, g_folders;
static folder_t g_folder[MAX_FOLDERS];
static char g_program[LF_PATH];
/* What the system puts in front of the names of the layers, see names.h. */
static char g_prefix[LF_PATH];
static size_t g_prefix_length;

/* Where a name leads. */
typedef struct {
	folder_t *folder;       /* NULL: no layers here, use path as it is */
	int layer;              /* the layer that has it, -1 when none has */
	int visible;            /* how many layers count in the folder it is in */
	uint32_t having;        /* the layers that have it, when it is a folder */
	int inside;             /* a folder: how many layers count in it */
	int parent;             /* the folder it is in exists */
	unsigned mode;
	char rel[LF_PATH];      /* "/name/name" below the stack */
	char path[LF_PATH];     /* what the kernel is given */
} place_t;

/* ---- names ---- */

static int join(char *out, const char *a, const char *b, const char *c)
{
	size_t la = lf_length(a), lb = lf_length(b), lc = lf_length(c);

	if (la + lb + lc + 1 > LF_PATH) {
		return -LF_ENAMETOOLONG;
	}
	memmove(out, a, la);
	memmove(out + la, b, lb);
	memmove(out + la + lb, c, lc + 1);
	return 0;
}

/* what follows dir in path, or NULL when path is not in dir */
static const char *below(const char *path, const char *dir)
{
	while (*dir) {
		if (*path++ != *dir++) {
			return 0;
		}
	}
	return *path == '/' || *path == 0 ? path : 0;
}

/* removes doubled slashes, "." and ".." by their text alone */
static void tidy(char *path)
{
	char *out = path;
	const char *in = path;

	while (*in) {
		size_t n = 0;

		while (*in == '/') {
			in++;
		}
		while (in[n] && in[n] != '/') {
			n++;
		}
		if (n == 0 || (n == 1 && in[0] == '.')) {
			in += n;
			continue;
		}
		if (n == 2 && in[0] == '.' && in[1] == '.') {
			while (out > path && *--out != '/') {
			}
			in += n;
			continue;
		}
		*out++ = '/';
		memmove(out, in, n);
		out += n;
		in += n;
	}
	if (out == path) {
		*out++ = '/';
	}
	*out = 0;
}

/* The name the program knows for a path of the kernel. */
static int shown_name(const char *path, char *out)
{
	int i, k;

	for (i = 0; i < g_folders; i++) {
		for (k = 0; k < g_folder[i].count; k++) {
			const char *rest = below(path, g_folder[i].layer[k]);

			if (rest) {
				return join(out, g_folder[i].shown, rest, "") < 0 ? 0 : 1;
			}
		}
	}
	return 0;
}

/* whether a file belongs to the layers or to the libraries that come with them */
int lf_layers_have(const char *path)
{
	char shown[LF_PATH];

	return g_root[1] == 0 || below(path, g_root) || shown_name(path, shown);
}

long lf_fd_path(long fd, char *out)
{
	char link[40] = "/proc/self/fd/";
	char digits[12];
	size_t n = 14;
	int k = 0;
	unsigned v = (unsigned)fd;
	long r;

	do {
		digits[k++] = (char)('0' + v % 10);
		v /= 10;
	} while (v);
	while (k) {
		link[n++] = digits[--k];
	}
	link[n] = 0;
	r = sys4(SYS_readlinkat, LF_AT_FDCWD, (long)link, (long)out, LF_PATH - 1);
	if (r >= 0) {
		out[r] = 0;
		lf_strip_prefix(out, g_prefix, g_prefix_length, g_root);
		r = (long)lf_length(out);
	}
	return r;
}

/* like the system call: the length with the end of the name, or an error */
static long current_folder(char *out)
{
	long r = sys2(SYS_getcwd, (long)out, LF_PATH);

	if (r > 0) {
		lf_strip_prefix(out, g_prefix, g_prefix_length, g_root);
		r = (long)lf_length(out) + 1;
	}
	return r;
}

/* ---- finding a name in the layers ---- */

static long mode_of(const char *path, unsigned *mode)
{
	unsigned char st[256];
	long r = sys4(SYS_newfstatat, LF_AT_FDCWD, (long)path, (long)st, AT_SYMLINK_NOFOLLOW);

	if (r == 0) {
		*mode = *(uint32_t *)(st + LF_STAT_MODE);
	}
	return r;
}

static int exists(const char *path)
{
	unsigned mode;

	return mode_of(path, &mode) == 0;
}

/* the path of dir/HIDDEN name; name is the last part of rel */
static int hidden_path(char *out, const char *layer, const char *rel)
{
	size_t n = lf_length(rel), base = n, start = lf_length(layer);

	while (base > 0 && rel[base - 1] != '/') {
		base--;
	}
	if (start + n + sizeof(HIDDEN) > LF_PATH) {
		return -LF_ENAMETOOLONG;
	}
	memmove(out, layer, start);
	memmove(out + start, rel, base);
	memmove(out + start + base, HIDDEN, 4);
	memmove(out + start + base + 4, rel + base, n - base + 1);
	return 0;
}

static int opaque(const char *layer, const char *rel)
{
	char path[LF_PATH];

	return join(path, layer, rel, "/" OPAQUE) == 0 && exists(path);
}

/* whether a layer below this one is asked too, so that marks mean something */
static int goes_on(const place_t *p, uint32_t asked, int layer)
{
	return (asked & (((uint32_t)1 << p->visible) - 1)) >> (layer + 1) != 0;
}

/* What the layers below the first one say about a name. */
typedef struct {
	int layer;              /* the uppermost that has it, -1 when none has */
	unsigned mode;
	uint32_t having;        /* those that belong to a folder of this name */
	int end;                /* the first one that does not count in it */
} lower_t;

/*
 * Answers of the layers below the first one. They never change, so an answer
 * stays right as long as the process lives; without this every name costs
 * several calls for each folder on the way to it. An entry is only used when
 * its turn is even and the same before and after reading it. One that is being
 * written, or was when the process forked, is passed over, so nothing waits.
 */
#define KEPT 1024
#define KEPT_NAME 208

typedef struct {
	unsigned turn;
	uint32_t asked;
	const folder_t *folder;
	int visible;
	lower_t answer;
	char rel[KEPT_NAME];
} kept_t;

static kept_t g_kept[KEPT];

static unsigned long hash_of(const char *s)
{
	unsigned long h = 5381;

	while (*s) {
		h = h * 33 + (unsigned char)*s++;
	}
	return h;
}

static int recall(kept_t *e, const place_t *p, uint32_t asked, lower_t *l)
{
	unsigned turn = e->turn;

	__sync_synchronize();
	if ((turn & 1) || e->folder != p->folder || e->asked != asked || e->visible != p->visible ||
	    !lf_equal(e->rel, p->rel)) {
		return 0;
	}
	*l = e->answer;
	__sync_synchronize();
	return e->turn == turn;
}

/* Not made part of its caller: Tests/barriers.py looks at it by its name. */
static __attribute__((noinline)) void keep(kept_t *e, const place_t *p, uint32_t asked, const lower_t *l)
{
	unsigned turn = e->turn;
	size_t n = lf_length(p->rel);

	if (n >= KEPT_NAME || (turn & 1) || !__sync_bool_compare_and_swap(&e->turn, turn, turn + 1)) {
		return;
	}
	/* Without it the new contents could be seen before the odd turn that
	 * says they are being written. */
	__sync_synchronize();
	e->folder = p->folder;
	e->asked = asked;
	e->visible = p->visible;
	e->answer = *l;
	memmove(e->rel, p->rel, n + 1);
	__sync_synchronize();
	e->turn = turn + 2;
}

/*
 * Asks the layers below the first one. Only those that have the folder the name
 * is in are asked, and the lowest of them is not asked for marks, as there is
 * nothing below it to hide.
 */
static void look_below(const place_t *p, uint32_t asked, lower_t *l)
{
	folder_t *f = p->folder;
	kept_t *e = &g_kept[hash_of(p->rel) % KEPT];
	char path[LF_PATH];
	unsigned mode;
	int k;

	if (recall(e, p, asked, l)) {
		return;
	}
	l->layer = -1;
	l->mode = 0;
	l->having = 0;
	for (k = 1; k < p->visible; k++) {
		if (!(asked & (uint32_t)1 << k)) {
			continue;
		}
		if (join(path, f->layer[k], p->rel, "") == 0 && mode_of(path, &mode) == 0) {
			if (l->layer < 0) {
				l->layer = k;
				l->mode = mode;
			}
			if ((mode & S_IFMT) != S_IFDIR) {
				break;
			}
			l->having |= (uint32_t)1 << k;
			if (goes_on(p, asked, k) && opaque(f->layer[k], p->rel)) {
				k++;
				break;
			}
		}
		if (goes_on(p, asked, k) && hidden_path(path, f->layer[k], p->rel) == 0 && exists(path)) {
			k++;
			break;
		}
	}
	l->end = k;
	keep(e, p, asked, l);
}

/* Looks rel up in the first p->visible layers. */
static void look(place_t *p)
{
	folder_t *f = p->folder;
	char path[LF_PATH];
	uint32_t asked = p->having;
	int first = p->visible > 0 && (asked & 1), marks = first && goes_on(p, asked, 0);
	lower_t l;

	p->layer = -1;
	p->inside = 0;
	p->having = 0;
	if (join(p->path, f->layer[0], p->rel, "") < 0) {
		return;
	}
	if (first && mode_of(p->path, &p->mode) == 0) {
		p->layer = 0;
		if ((p->mode & S_IFMT) != S_IFDIR) {
			return;
		}
		p->having = 1;
		p->inside = 1;
	}
	if (marks && ((p->layer == 0 && opaque(f->layer[0], p->rel)) ||
	    hidden_path(path, f->layer[0], p->rel) < 0 || exists(path))) {
		return;
	}
	look_below(p, asked & ~(uint32_t)1, &l);
	if (p->layer == 0) {
		p->having |= l.having;
		p->inside = l.end;
	} else if (l.layer > 0 && join(p->path, f->layer[l.layer], p->rel, "") == 0) {
		p->layer = l.layer;
		p->mode = l.mode;
		p->having = l.having;
		p->inside = (l.mode & S_IFMT) == S_IFDIR ? l.end : 0;
	}
}

static int is_last(const char *rest)
{
	while (*rest == '/') {
		rest++;
	}
	return *rest == 0;
}

/*
 * Goes along name (absolute) to the first stack it comes to. Returns what
 * follows the stack's name there, with the stack in p->folder, or NULL with
 * the whole name tidied in p->path. Up to the stack the text alone is
 * followed; from there on every step has to be looked up, so the remainder is
 * given back as it was written. Of stacks whose names begin alike the one
 * listed first counts, as long as plain names lead on to it.
 */
static const char *reach(const char *name, place_t *p)
{
	char *head = p->path;
	const char *in = name, *rest = 0;
	size_t length = 0;
	int best = g_folders, i;

	p->folder = 0;
	for (;;) {
		size_t n = 0;
		int further = best == g_folders;

		for (i = 0; i < best; i++) {
			const folder_t *f = &g_folder[i];

			if (f->length == length && memcmp(head, f->shown, length) == 0) {
				best = i;
				rest = in;
			} else if (!further && f->length > length && f->shown[length] == '/' &&
			    memcmp(head, f->shown, length) == 0) {
				further = 1;
			}
		}
		while (*in == '/') {
			in++;
		}
		if (!further || *in == 0) {
			break;
		}
		while (in[n] && in[n] != '/') {
			n++;
		}
		if (n == 2 && in[0] == '.' && in[1] == '.') {
			if (best < g_folders) {
				break;  /* only the stack knows what is above a name in it */
			}
			while (length > 0 && head[--length] != '/') {
			}
		} else if (n != 1 || in[0] != '.') {
			head[length++] = '/';
			memmove(head + length, in, n);
			length += n;
		}
		in += n;
	}
	if (best < g_folders) {
		p->folder = &g_folder[best];
		return rest;
	}
	if (length == 0) {
		head[length++] = '/';
	}
	head[length] = 0;
	return 0;
}

/*
 * Finds where name (absolute) leads. follow says whether a link at the end is
 * followed. Links inside a stack are followed here, as the kernel would leave
 * the stack at the first one.
 */
static long find(const char *name, int follow, place_t *p)
{
	char todo[LF_PATH], part[LF_PATH];
	const char *rest;
	int i, links = 0;

	if (join(todo, name, "", "") < 0) {
		return -LF_ENAMETOOLONG;
	}
again:
	p->layer = 0;
	p->parent = 1;
	rest = reach(todo, p);
	if (!p->folder && shown_name(p->path, part)) {
		/* the place where a layer is really kept: only by its shown name
		 * is it known what may be written */
		memmove(todo, part, lf_length(part) + 1);
		goto again;
	}
	if (!p->folder) {
		for (i = 0; i < g_owns; i++) {
			if (below(p->path, g_own[i])) {
				memmove(todo, p->path, lf_length(p->path) + 1);
				return join(p->path, g_root, todo, "");
			}
		}
		return join(p->path, todo, "", "");
	}
	memmove(todo, rest, lf_length(rest) + 1);
	/* all layers have the top folder and count in it, see lf_layers_read */
	p->rel[0] = 0;
	p->layer = 0;
	p->mode = S_IFDIR;
	p->visible = p->inside = p->folder->count;
	p->having = ~(uint32_t)0;
	join(p->path, p->folder->layer[0], "", "");
	while (!is_last(todo)) {
		char *s = todo;
		size_t n = 0, at = lf_length(p->rel);

		while (*s == '/') {
			s++;
		}
		while (s[n] && s[n] != '/') {
			n++;
		}
		memmove(part, s, n);
		part[n] = 0;
		memmove(todo, s + n, lf_length(s + n) + 1);
		if (p->layer < 0) {
			return -LF_ENOENT;
		}
		if ((p->mode & S_IFMT) != S_IFDIR) {
			return -LF_ENOTDIR;
		}
		if (lf_equal(part, ".")) {
			continue;
		}
		if (lf_equal(part, "..")) {
			if (at == 0) {
				/* out of the stack: what remains is a name beside it */
				size_t up = lf_length(p->folder->shown);

				while (p->folder->shown[--up] != '/') {
				}
				memmove(part, p->folder->shown, up + 1);
				part[up + 1] = 0;
				if (join(p->path, part, todo, "") < 0) {
					return -LF_ENAMETOOLONG;
				}
				memmove(todo, p->path, lf_length(p->path) + 1);
				goto again;
			}
			/* Look the folder above up again, from the top; the one
			 * above that at once when it is meant. */
			while (p->rel[--at] != '/') {
			}
			while (at > 0 && lf_begins(todo, "/..") && (todo[3] == '/' || todo[3] == 0)) {
				memmove(todo, todo + 3, lf_length(todo + 3) + 1);
				while (p->rel[--at] != '/') {
				}
			}
			p->rel[at] = 0;
			if (join(part, p->rel, todo, "") < 0 || join(todo, p->folder->shown, part, "") < 0) {
				return -LF_ENAMETOOLONG;
			}
			if (++links > MAX_LINKS) {
				return -LF_ELOOP;
			}
			goto again;
		}
		if (lf_begins(part, HIDDEN)) {
			return -LF_EINVAL;      /* it would be taken for a mark */
		}
		if (at + n + 2 > LF_PATH) {
			return -LF_ENAMETOOLONG;
		}
		p->visible = p->inside;
		p->rel[at] = '/';
		memmove(p->rel + at + 1, part, n + 1);
		look(p);
		if (p->layer >= 0 && (p->mode & S_IFMT) == S_IFLNK && (!is_last(todo) || follow)) {
			long r = sys4(SYS_readlinkat, LF_AT_FDCWD, (long)p->path, (long)part, LF_PATH - 1);

			if (r < 0) {
				return r;
			}
			part[r] = 0;
			if (++links > MAX_LINKS) {
				return -LF_ELOOP;
			}
			if (part[0] == '/') {
				if (join(p->path, part, "/", todo) < 0) {
					return -LF_ENAMETOOLONG;
				}
			} else {
				p->rel[at] = 0;
				if (join(p->path, part, "/", todo) < 0 || join(todo, p->rel, "/", p->path) < 0 ||
				    join(p->path, p->folder->shown, todo, "") < 0) {
					return -LF_ENAMETOOLONG;
				}
			}
			/* join added a slash, which would ask for a folder */
			r = (long)lf_length(p->path);
			while (r > 1 && p->path[r - 1] == '/') {
				p->path[--r] = 0;
			}
			memmove(todo, p->path, (size_t)r + 1);
			goto again;
		}
	}
	if (p->layer < 0) {
		return join(p->path, p->folder->layer[0], p->rel, "");
	}
	return 0;
}

/* the program file of this process, by any of its names */
static int is_own_program(const char *name)
{
	long pid = 0;

	if (lf_equal(name, "/proc/self/exe")) {
		return 1;
	}
	if (!lf_begins(name, "/proc/")) {
		return 0;
	}
	for (name += 6; *name >= '0' && *name <= '9'; name++) {
		pid = pid * 10 + (*name - '0');
	}
	return lf_equal(name, "/exe") && pid == sys1(SYS_getpid, 0);
}

/*
 * Names below /proc and /dev/fd that lead through a descriptor or the working
 * folder of a process. Returns 1 with the name the program knows in out when
 * that is in a stack, or 0: then the kernel knows best. It is so too for a file
 * that is open in the first layer, which may have no name any more.
 */
static int through_process(const char *name, char *out)
{
	char link[LF_PATH], target[LF_PATH], shown[LF_PATH];
	const char *s = name, *start;
	int i;
	long r;

	if (lf_begins(s, "/dev/fd/")) {
		s += 8;
	} else {
		for (s += 6; *s && *s != '/'; s++) {
		}
		if (lf_begins(s, "/task/")) {
			for (s += 6; *s && *s != '/'; s++) {
			}
		}
		if (lf_begins(s, "/fd/")) {
			s += 4;
		} else if (!lf_begins(s, "/cwd")) {
			return 0;
		} else {
			s++;
		}
	}
	for (start = s; *s && *s != '/'; s++) {
	}
	if (s == start || (size_t)(s - name) >= sizeof(link)) {
		return 0;
	}
	memmove(link, name, (size_t)(s - name));
	link[s - name] = 0;
	r = sys4(SYS_readlinkat, LF_AT_FDCWD, (long)link, (long)target, LF_PATH - 1);
	if (r <= 0) {
		return 0;
	}
	target[r] = 0;
	lf_strip_prefix(target, g_prefix, g_prefix_length, g_root);
	if (!shown_name(target, shown)) {
		return 0;
	}
	for (i = 0; *s == 0 && i < g_folders; i++) {
		if (below(target, g_folder[i].layer[0])) {
			return 0;
		}
	}
	return join(out, shown, s, "") == 0;
}

/*
 * The absolute name the program means: 1 with the name in out, 0 when the
 * layers have no part in it, or an error.
 */
static long meant(long dirfd, const char *name, char *out)
{
	long r;

	if (name[0] == '/') {
		if (is_own_program(name)) {
			memmove(out, g_program, lf_length(g_program) + 1);
			return 1;
		}
		if (lf_begins(name, "/proc/") || lf_begins(name, "/dev/fd/")) {
			return through_process(name, out);
		}
		return join(out, name, "", "") < 0 ? -LF_ENAMETOOLONG : 1;
	}
	{
		char dir[LF_PATH];

		if ((int)dirfd == LF_AT_FDCWD) {
			r = current_folder(dir);
		} else {
			r = lf_fd_path(dirfd, dir);
		}
		if (r <= 0 || dir[0] != '/') {
			return 0;       /* the kernel says what is wrong with it */
		}
		if (!shown_name(dir, out)) {
			memmove(out, dir, lf_length(dir) + 1);
		}
		memmove(dir, out, lf_length(out) + 1);
		return join(out, dir, "/", name) < 0 ? -LF_ENAMETOOLONG : 1;
	}
}

long lf_layers_find(const char *name, char *out)
{
	char full[LF_PATH];
	place_t p;
	long r = meant(LF_AT_FDCWD, name, full);

	if (r == 0) {
		return join(out, name, "", "");
	}
	if (r > 0) {
		r = find(full, 1, &p);
	}
	if (r < 0) {
		return r;
	}
	if (p.layer < 0 || !exists(p.path)) {
		return -LF_ENOENT;
	}
	return join(out, p.path, "", "");
}

/* ---- changing the first layer ---- */

static long make_empty(const char *path)
{
	long fd = sys4(SYS_openat, LF_AT_FDCWD, (long)path, O_CREAT | O_WRONLY | O_CLOEXEC, 0600);

	if (fd >= 0) {
		sys1(SYS_close, fd);
		return 0;
	}
	return fd;
}

static long unlink_at(const char *path, long flags)
{
	return sys3(SYS_unlinkat, LF_AT_FDCWD, (long)path, flags);
}

static long hide(folder_t *f, const char *rel)
{
	char path[LF_PATH];

	return hidden_path(path, f->layer[0], rel) < 0 ? -LF_ENAMETOOLONG : make_empty(path);
}

static void unhide(folder_t *f, const char *rel)
{
	char path[LF_PATH];

	if (hidden_path(path, f->layer[0], rel) == 0) {
		unlink_at(path, 0);
	}
}

/* do lower layers have the name, so that removing it needs a note? */
static int is_below(const place_t *p)
{
	char path[LF_PATH];
	int i;

	for (i = 1; i < p->visible; i++) {
		if (join(path, p->folder->layer[i], p->rel, "") == 0 && exists(path)) {
			return 1;
		}
	}
	return 0;
}

/* Wine keeps there what Windows calls hidden and system. */
static long copy_attributes(long from, long to)
{
	size_t bytes = 1 << 17;
	char *names, *value;
	long size, at, n, r = 0;

	if (sys3(SYS_flistxattr, from, 0, 0) <= 0) {
		return 0;
	}
	names = lf_memory(bytes);
	if (!names) {
		return -LF_ENOMEM;
	}
	value = names + (bytes >> 1);
	size = sys3(SYS_flistxattr, from, (long)names, (long)(bytes >> 1));
	for (at = 0; r >= 0 && at < size; at += (long)lf_length(names + at) + 1) {
		if (!lf_begins(names + at, "user.")) {
			continue;       /* the others belong to the system */
		}
		n = sys4(SYS_fgetxattr, from, (long)(names + at), (long)value, (long)(bytes >> 1));
		r = n < 0 ? n : sys5(SYS_fsetxattr, to, (long)(names + at), (long)value, n, 0);
	}
	lf_os_munmap(names, bytes);
	return r;
}

/* makes one folder of the first layer like the one of a lower layer */
static long make_like_below(folder_t *f, const char *path, const char *rel)
{
	char lower[LF_PATH];
	unsigned mode;
	int i;
	long r = sys3(SYS_mkdirat, LF_AT_FDCWD, (long)path, 0700);

	if (r < 0) {
		return r == -LF_EEXIST ? 0 : r;
	}
	for (i = 1; i < f->count; i++) {
		if (join(lower, f->layer[i], rel, "") == 0 && mode_of(lower, &mode) == 0) {
			long from = sys4(SYS_openat, LF_AT_FDCWD, (long)lower, LF_O_DIRECTORY | O_CLOEXEC, 0);
			long to = sys4(SYS_openat, LF_AT_FDCWD, (long)path, LF_O_DIRECTORY | O_CLOEXEC, 0);

			r = from < 0 ? from : to < 0 ? to : copy_attributes(from, to);
			if (r >= 0) {
				r = sys2(SYS_fchmod, to, (long)((mode & 07777) | 0700));
			}
			if (from >= 0) {
				sys1(SYS_close, from);
			}
			if (to >= 0) {
				sys1(SYS_close, to);
			}
			return r;
		}
	}
	return 0;
}

/* makes the folders that lead to rel in the first layer */
static long make_parents(folder_t *f, const char *rel)
{
	char path[LF_PATH];
	size_t start = lf_length(f->layer[0]), i;
	long r;

	if (join(path, f->layer[0], rel, "") < 0) {
		return -LF_ENAMETOOLONG;
	}
	for (i = lf_length(path); i > start && path[i] != '/'; i--) {
	}
	path[i] = 0;
	if (exists(path)) {
		return 0;
	}
	for (i = start + 1; ; i++) {
		char c = path[i];

		if (c == '/' || c == 0) {
			path[i] = 0;
			r = make_like_below(f, path, path + start);
			if (r < 0) {
				return r;
			}
			path[i] = c;
			if (c == 0) {
				return 0;
			}
		}
	}
}

static long copy_bytes(long from, long to)
{
	size_t size = 1 << 18;
	char *buffer = lf_memory(size);
	long n, done, r = 0;

	if (!buffer) {
		return -LF_ENOMEM;
	}
	while ((n = sys3(SYS_read, from, (long)buffer, (long)size)) > 0) {
		for (done = 0; done < n; done += r) {
			r = sys3(SYS_write, to, (long)(buffer + done), n - done);
			if (r < 0) {
				n = r;
				goto out;
			}
		}
	}
out:
	lf_os_munmap(buffer, size);
	return n;
}

/*
 * Brings a file or link of a lower layer into the first. It appears under its
 * name only when it is complete, and never replaces one another program has
 * just brought up, which may be written to already.
 */
static long copy_up_one(folder_t *f, int layer, const char *rel, unsigned mode)
{
	static long g_number;
	char from[LF_PATH], to[LF_PATH], part[LF_PATH];
	long r = make_parents(f, rel), in, out;

	if (r < 0) {
		return r;
	}
	if (join(from, f->layer[layer], rel, "") < 0 || join(to, f->layer[0], rel, "") < 0) {
		return -LF_ENAMETOOLONG;
	}
	if ((mode & S_IFMT) == S_IFLNK) {
		char target[LF_PATH];

		r = sys4(SYS_readlinkat, LF_AT_FDCWD, (long)from, (long)target, LF_PATH - 1);
		if (r < 0) {
			return r;
		}
		target[r] = 0;
		r = sys3(SYS_symlinkat, (long)target, LF_AT_FDCWD, (long)to);
		return r == -LF_EEXIST ? 0 : r;
	}
	in = sys4(SYS_openat, LF_AT_FDCWD, (long)from, O_CLOEXEC, 0);
	if (in < 0) {
		return in;
	}
	do {
		/* A program that was killed may have left one of the same name. */
		char number[24] = "/" HIDDEN ".";
		size_t at = 6;
		unsigned long id = ((unsigned long)sys0(SYS_getpid) << 16) ^
			(unsigned long)__sync_add_and_fetch(&g_number, 1);

		while (id && at < sizeof(number) - 1) {
			number[at++] = (char)('a' + (id & 15));
			id >>= 4;
		}
		number[at] = 0;
		out = join(part, f->layer[0], number, "") < 0 ? -LF_ENAMETOOLONG
			: sys4(SYS_openat, LF_AT_FDCWD, (long)part, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0600);
	} while (out == -LF_EEXIST);
	r = out;
	if (out >= 0) {
		unsigned char st[256];

		r = copy_bytes(in, out);
		if (r >= 0) {
			r = copy_attributes(in, out);
		}
		if (r >= 0) {
			r = sys2(SYS_fchmod, out, (long)(mode & 07777));
		}
		if (r >= 0 && sys2(SYS_fstat, in, (long)st) == 0) {
			long times[4];

			times[0] = times[2] = *(long *)(st + LF_STAT_MTIME);
			times[1] = times[3] = *(long *)(st + LF_STAT_MTIME + 8);
			r = sys4(SYS_utimensat, out, 0, (long)times, 0);
		}
		sys1(SYS_close, out);
		if (r >= 0) {
			r = sys5(SYS_linkat, LF_AT_FDCWD, (long)part, LF_AT_FDCWD, (long)to, 0);
			if (r == -LF_EEXIST) {
				r = 0;
			}
		}
		unlink_at(part, 0);
	}
	sys1(SYS_close, in);
	return r;
}

/* Makes p a file, link or folder of the first layer. */
static long copy_up(place_t *p)
{
	long r;

	if (p->layer > 0) {
		if ((p->mode & S_IFMT) == S_IFDIR) {
			r = make_parents(p->folder, p->rel);
			if (r >= 0) {
				if (join(p->path, p->folder->layer[0], p->rel, "") < 0) {
					return -LF_ENAMETOOLONG;
				}
				r = make_like_below(p->folder, p->path, p->rel);
			}
		} else {
			r = copy_up_one(p->folder, p->layer, p->rel, p->mode);
		}
		if (r < 0) {
			return r;
		}
		p->layer = 0;
	}
	return join(p->path, p->folder->layer[0], p->rel, "");
}

/* ---- the contents of a folder ---- */

typedef struct {
	uint64_t ino;
	int64_t next;
	uint16_t length;
	unsigned char type;
	char name[];
} entry_t;

#define LIST_BYTES (64UL << 20)
#define NAME_SLOTS (1UL << 18)

typedef struct {
	int fd;
	long process;                   /* 0, or a child that shares our memory */
	uint64_t device, number;        /* the folder that is open there */
	size_t size, position;
	char *entries;
} listing_t;

/*
 * Writes the entries of all layers that count in a folder to out, each name
 * once, "." and ".." first. Returns their size, or an error.
 */
static long list(folder_t *f, const char *rel, int layers, char *out)
{
	/* one word per name: its place in out, or in notes with the top bit set,
	 * and the layer that had it first */
	uint64_t *names = lf_memory(NAME_SLOTS * sizeof(uint64_t));
	char *notes = lf_memory(LIST_BYTES), *buffer = lf_memory(1 << 16);
	size_t used = 0, noted = 0, count = 0;
	char path[LF_PATH];
	long r = 0, fd, n, at;
	int i;

	if (!names || !notes || !buffer) {
		r = -LF_ENOMEM;
		goto out;
	}
	for (i = 0; i < layers; i++) {
		if (join(path, f->layer[i], rel, "") < 0) {
			r = -LF_ENAMETOOLONG;
			goto out;
		}
		fd = sys4(SYS_openat, LF_AT_FDCWD, (long)path, LF_O_DIRECTORY | O_CLOEXEC, 0);
		if (fd < 0) {
			continue;
		}
		while ((n = sys3(SYS_getdents64, fd, (long)buffer, 1 << 16)) > 0) {
			for (at = 0; at < n; at += ((entry_t *)(buffer + at))->length) {
				entry_t *e = (entry_t *)(buffer + at);
				int note = lf_begins(e->name, HIDDEN);
				const char *name = note ? e->name + 4 : e->name;
				unsigned long slot = hash_of(name) & (NAME_SLOTS - 1);
				size_t length = lf_length(name) + 1;

				while (names[slot]) {
					uint64_t v = names[slot];
					const char *other = v >> 63 ? notes + (v & 0xffffffffffUL)
						: ((entry_t *)(out + (v & 0xffffffffffUL) - 1))->name;

					if (lf_equal(other, name)) {
						break;
					}
					slot = (slot + 1) & (NAME_SLOTS - 1);
				}
				if (names[slot] && (note || (int)((names[slot] >> 56) & 127) < i)) {
					continue;
				}
				if (++count > NAME_SLOTS / 2 || used + e->length > LIST_BYTES ||
				    noted + length > LIST_BYTES) {
					sys1(SYS_close, fd);
					r = -LF_ENOMEM;
					goto out;
				}
				if (note) {
					memmove(notes + noted, name, length);
					names[slot] = 1UL << 63 | (uint64_t)i << 56 | noted;
					noted += length;
				} else {
					memmove(out + used, e, e->length);
					names[slot] = (uint64_t)i << 56 | (used + 1);
					used += e->length;
					((entry_t *)(out + used - e->length))->next = (int64_t)used;
				}
			}
		}
		sys1(SYS_close, fd);
		if (n < 0) {
			r = n;
			goto out;
		}
	}
	r = (long)used;
out:
	if (names) {
		lf_os_munmap(names, NAME_SLOTS * sizeof(uint64_t));
	}
	if (notes) {
		lf_os_munmap(notes, LIST_BYTES);
	}
	if (buffer) {
		lf_os_munmap(buffer, 1 << 16);
	}
	return r;
}

static int is_dots(const char *name)
{
	return lf_equal(name, ".") || lf_equal(name, "..");
}

/* has a folder no entries the program can see? */
static long is_empty(const place_t *p)
{
	char *entries = lf_memory(LIST_BYTES);
	long size, at, empty = 1;

	if (!entries) {
		return -LF_ENOMEM;
	}
	size = list(p->folder, p->rel, p->inside, entries);
	for (at = 0; at < size; at += ((entry_t *)(entries + at))->length) {
		if (!is_dots(((entry_t *)(entries + at))->name)) {
			empty = 0;
		}
	}
	lf_os_munmap(entries, LIST_BYTES);
	return size < 0 ? size : empty;
}

/* removes a folder of the first layer in which only notes are left */
static long remove_folder(const char *path)
{
	char *buffer = lf_memory(1 << 16);
	char name[LF_PATH];
	long fd, n, at;

	if (!buffer) {
		return -LF_ENOMEM;
	}
	fd = sys4(SYS_openat, LF_AT_FDCWD, (long)path, LF_O_DIRECTORY | O_CLOEXEC, 0);
	while (fd >= 0 && (n = sys3(SYS_getdents64, fd, (long)buffer, 1 << 16)) > 0) {
		for (at = 0; at < n; at += ((entry_t *)(buffer + at))->length) {
			entry_t *e = (entry_t *)(buffer + at);

			if (lf_begins(e->name, HIDDEN) && join(name, path, "/", e->name) == 0) {
				unlink_at(name, 0);
			}
		}
	}
	if (fd >= 0) {
		sys1(SYS_close, fd);
	}
	lf_os_munmap(buffer, 1 << 16);
	return unlink_at(path, AT_REMOVEDIR);
}

/* one folder on the way down in copy_up_all */
typedef struct level {
	struct level *up;
	place_t place;
	char *entries;
	long size, at;
} level_t;

static long enter(level_t **now, const place_t *p)
{
	level_t *l = lf_memory(sizeof(*l));
	long r;

	if (!l) {
		return -LF_ENOMEM;
	}
	memmove(&l->place, p, sizeof(*p));
	l->up = *now;
	*now = l;
	l->entries = lf_memory(LIST_BYTES);
	if (!l->entries) {
		return -LF_ENOMEM;
	}
	l->size = list(p->folder, p->rel, p->inside, l->entries);
	r = l->size < 0 ? l->size : copy_up(&l->place);
	return r;
}

static void leave(level_t **now)
{
	level_t *l = *now;

	*now = l->up;
	if (l->entries) {
		lf_os_munmap(l->entries, LIST_BYTES);
	}
	lf_os_munmap(l, sizeof(*l));
}

/*
 * Brings a folder with all it contains into the first layer, so that it can be
 * renamed there. Folders can be nested deeper than a stack could hold.
 */
static long copy_up_all(place_t *p)
{
	level_t *now = 0;
	place_t *child = lf_memory(sizeof(place_t));
	long r = child ? enter(&now, p) : -LF_ENOMEM;

	while (r >= 0 && now) {
		const char *name;

		if (now->at >= now->size) {
			if (now->place.inside > 1) {
				r = join(child->path, now->place.path, "/", OPAQUE);
				if (r >= 0) {
					r = make_empty(child->path);
				}
			}
			leave(&now);
			continue;
		}
		name = ((entry_t *)(now->entries + now->at))->name;
		now->at += ((entry_t *)(now->entries + now->at))->length;
		if (is_dots(name)) {
			continue;
		}
		child->folder = p->folder;
		child->visible = now->place.inside;
		child->having = now->place.having | 1;  /* it was just copied to the first */
		r = join(child->rel, now->place.rel, "/", name);
		if (r < 0) {
			break;
		}
		look(child);
		if (child->layer < 0) {
			continue;
		}
		r = (child->mode & S_IFMT) == S_IFDIR ? enter(&now, child) : copy_up(child);
	}
	while (now) {
		leave(&now);
	}
	if (child) {
		lf_os_munmap(child, sizeof(place_t));
	}
	return r >= 0 ? copy_up(p) : r;
}

/* ---- the calls ---- */

enum { READS, OPENS, MAKES, REMOVES, CHANGES };

typedef struct {
	short number;
	signed char dirfd, name;        /* which arguments they are, -1 for none */
	char kind;
	char follow;                    /* 1 yes, 0 no, or the argument with flags */
	signed char flags;              /* which argument holds AT_ flags, -1 none */
} call_t;

static const call_t g_calls[] = {
	{ SYS_openat, 0, 1, OPENS, 1, -1 },
	{ SYS_newfstatat, 0, 1, READS, 1, 3 },
	{ SYS_statx, 0, 1, READS, 1, 2 },
	{ SYS_faccessat, 0, 1, READS, 1, -1 },
	{ SYS_faccessat2, 0, 1, READS, 1, 3 },
	{ SYS_readlinkat, 0, 1, READS, 0, -1 },
	{ SYS_chdir, -1, 0, READS, 1, -1 },
	{ SYS_statfs, -1, 0, READS, 1, -1 },
	{ SYS_getxattr, -1, 0, READS, 1, -1 },
	{ SYS_lgetxattr, -1, 0, READS, 0, -1 },
	{ SYS_listxattr, -1, 0, READS, 1, -1 },
	{ SYS_llistxattr, -1, 0, READS, 0, -1 },
	{ SYS_mkdirat, 0, 1, MAKES, 0, -1 },
	{ SYS_mknodat, 0, 1, MAKES, 0, -1 },
	{ SYS_symlinkat, 1, 2, MAKES, 0, -1 },
	{ SYS_unlinkat, 0, 1, REMOVES, 0, -1 },
	{ SYS_truncate, -1, 0, CHANGES, 1, -1 },
	{ SYS_fchmodat, 0, 1, CHANGES, 1, -1 },
	{ SYS_fchmodat2, 0, 1, CHANGES, 1, 3 },
	{ SYS_fchownat, 0, 1, CHANGES, 1, 4 },
	{ SYS_utimensat, 0, 1, CHANGES, 1, 3 },
	{ SYS_setxattr, -1, 0, CHANGES, 1, -1 },
	{ SYS_lsetxattr, -1, 0, CHANGES, 0, -1 },
	{ SYS_removexattr, -1, 0, CHANGES, 1, -1 },
	{ SYS_lremovexattr, -1, 0, CHANGES, 0, -1 },
#if defined(__x86_64__)
	{ SYS_open, -1, 0, OPENS, 1, -1 },
	{ SYS_stat, -1, 0, READS, 1, -1 },
	{ SYS_lstat, -1, 0, READS, 0, -1 },
	{ SYS_access, -1, 0, READS, 1, -1 },
	{ SYS_readlink, -1, 0, READS, 0, -1 },
	{ SYS_mkdir, -1, 0, MAKES, 0, -1 },
	{ SYS_mknod, -1, 0, MAKES, 0, -1 },
	{ SYS_symlink, -1, 1, MAKES, 0, -1 },
	{ SYS_unlink, -1, 0, REMOVES, 0, -1 },
	{ SYS_rmdir, -1, 0, REMOVES, 0, -1 },
	{ SYS_chmod, -1, 0, CHANGES, 1, -1 },
	{ SYS_chown, -1, 0, CHANGES, 1, -1 },
	{ SYS_lchown, -1, 0, CHANGES, 0, -1 },
	{ SYS_utime, -1, 0, CHANGES, 1, -1 },
	{ SYS_utimes, -1, 0, CHANGES, 1, -1 },
	{ SYS_futimesat, 0, 1, CHANGES, 1, -1 },
#endif
};

/* where each number is in g_calls, plus one; set by lf_layers_install */
static unsigned char g_call_at[LF_NR_MAX];

static const call_t *call_of(long number)
{
	return &g_calls[g_call_at[number] - 1];
}

/* the call again, with the path that was found */
static long call_with(const syscall_frame_t *f, const call_t *c, const char *path)
{
	long a[6];
	int i;

	for (i = 0; i < 6; i++) {
		a[i] = f->a[i];
	}
	a[(int)c->name] = (long)path;
	if (c->dirfd >= 0) {
		a[(int)c->dirfd] = LF_AT_FDCWD;
	}
	return sys6(f->nr, a[0], a[1], a[2], a[3], a[4], a[5]);
}

/* a new name in the first layer; a note that hid the old one goes last, so
 * that what was removed never comes back in between */
static long make(const syscall_frame_t *f, const call_t *c, place_t *p)
{
	int is_folder = f->nr == SYS_mkdirat;
	char path[LF_PATH];
	long r;

#if defined(__x86_64__)
	is_folder |= f->nr == SYS_mkdir;
#endif
	if (p->layer >= 0) {
		return -LF_EEXIST;
	}
	r = make_parents(p->folder, p->rel);
	if (r >= 0) {
		r = call_with(f, c, p->path);
	}
	if (r >= 0) {
		if (is_folder && is_below(p)) {
			long mark = join(path, p->path, "/", OPAQUE);

			if (mark >= 0) {
				mark = make_empty(path);
			}
			if (mark < 0) {
				/* What was removed would show in it again. */
				unlink_at(p->path, AT_REMOVEDIR);
				return mark;
			}
		}
		unhide(p->folder, p->rel);
	}
	return r;
}

static long open_in(const syscall_frame_t *f, const call_t *c, place_t *p)
{
	long flags = f->a[c->name + 1], r;
	int writes = (flags & O_ACCMODE) != 0 || (flags & O_TRUNC) != 0;

	if (p->layer < 0) {
		if (!(flags & O_CREAT)) {
			return -LF_ENOENT;
		}
		return make(f, c, p);
	}
	if ((flags & O_CREAT) && (flags & O_EXCL)) {
		return -LF_EEXIST;
	}
	if (p->layer > 0 && writes &&
	    ((p->mode & S_IFMT) == S_IFREG || (flags & O_TMPFILE_BIT))) {
		/* Decided by the file's own mark, not by who owns the layer: the
		 * layer may belong to another user of the computer. */
		if (!(p->mode & 0200)) {
			return -LF_EACCES;
		}
		r = copy_up(p);
		if (r < 0) {
			return r;
		}
	}
	return call_with(f, c, p->path);
}

static long remove_from(const syscall_frame_t *f, const call_t *c, place_t *p)
{
	int folder = f->nr == SYS_unlinkat && (f->a[2] & AT_REMOVEDIR);
	long r;

#if defined(__x86_64__)
	folder |= f->nr == SYS_rmdir;
#endif
	(void)c;
	if (p->layer < 0) {
		return -LF_ENOENT;
	}
	if (p->rel[0] == 0) {
		return -LF_EBUSY;       /* the stack itself */
	}
	if (folder != ((p->mode & S_IFMT) == S_IFDIR)) {
		return folder ? -LF_ENOTDIR : -LF_EISDIR;
	}
	if (folder) {
		r = is_empty(p);
		if (r <= 0) {
			return r < 0 ? r : -LF_ENOTEMPTY;
		}
	}
	if (is_below(p)) {
		r = make_parents(p->folder, p->rel);
		if (r >= 0) {
			r = hide(p->folder, p->rel);
		}
		if (r < 0) {
			return r;
		}
	}
	if (p->layer > 0) {
		return 0;
	}
	return folder ? remove_folder(p->path) : unlink_at(p->path, 0);
}

static int bad_address(long address)
{
	/* the kernel tells whether it can read there */
	return address == 0 ||
		sys4(SYS_faccessat, LF_AT_FDCWD, address, 0, 0) == -LF_EFAULT;
}

/*
 * Mode, owner, times and attributes can be set through a descriptor that is
 * open for reading only, which would change a lower layer. Returns 1 when fd
 * is open in one, with the file as the stack shows it now in p, -1 when that
 * file was removed meanwhile, and 0 when the layers have no part in it.
 */
static int open_below(long fd, place_t *p)
{
	char full[LF_PATH];
	long r = (int)fd == LF_AT_FDCWD ? current_folder(p->path) : lf_fd_path(fd, p->path);
	int i;

	if (r <= 0 || !shown_name(p->path, full)) {
		return 0;
	}
	for (i = 0; i < g_folders; i++) {
		if (below(p->path, g_folder[i].layer[0])) {
			return 0;
		}
	}
	return find(full, 0, p) < 0 || !p->folder || p->layer < 0 ? -1 : 1;
}

/* a change with an empty name, which means the descriptor itself */
static int change_open(const syscall_frame_t *f, const call_t *c, long *res)
{
	syscall_frame_t named = *f;
	place_t p;
	int is_open;
	long r;

	if (c->flags < 0 || !(f->a[(int)c->flags] & AT_EMPTY_PATH)) {
		return LF_PROCEED;
	}
	is_open = open_below(f->a[(int)c->dirfd], &p);
	if (is_open == 0) {
		return LF_PROCEED;
	}
	if (is_open < 0) {
		*res = 0;       /* nobody will see the change */
		return LF_HANDLED;
	}
	named.a[(int)c->flags] &= ~(long)AT_EMPTY_PATH;
	r = copy_up(&p);
	*res = r < 0 ? r : call_with(&named, c, p.path);
	return LF_HANDLED;
}

static int h_name(syscall_frame_t *f, long *res)
{
	const call_t *c = call_of(f->nr);
	const char *name = (const char *)f->a[(int)c->name];
	long dirfd = c->dirfd >= 0 ? f->a[(int)c->dirfd] : LF_AT_FDCWD, r;
	int follow = c->follow, reads_link = f->nr == SYS_readlinkat;
	char full[LF_PATH];
	place_t p;

#if defined(__x86_64__)
	reads_link |= f->nr == SYS_readlink;
#endif
	if (bad_address((long)name)) {
		return LF_PROCEED;
	}
	if (name[0] == 0) {
		return c->kind == CHANGES && c->dirfd >= 0 ? change_open(f, c, res) : LF_PROCEED;
	}
	if (c->flags >= 0 && (f->a[(int)c->flags] & AT_SYMLINK_NOFOLLOW)) {
		follow = 0;
	}
	if (c->kind == OPENS && ((f->a[c->name + 1] & LF_O_NOFOLLOW) ||
	    (f->a[c->name + 1] & (O_CREAT | O_EXCL)) == (O_CREAT | O_EXCL))) {
		follow = 0;
	}
	if (reads_link && lf_begins(name, "/proc/")) {
		char *out = (char *)f->a[c->name + 1];
		size_t n;

		if (is_own_program(name)) {
			memmove(full, g_program, lf_length(g_program) + 1);
		} else {
			r = sys4(SYS_readlinkat, LF_AT_FDCWD, (long)name, (long)p.path, LF_PATH - 1);
			if (r < 0) {
				*res = r;
				return LF_HANDLED;
			}
			p.path[r] = 0;
			if (!shown_name(p.path, full)) {
				return LF_PROCEED;
			}
		}
		n = lf_length(full);
		if ((long)n > f->a[c->name + 2]) {
			n = (size_t)f->a[c->name + 2];
		}
		memmove(out, full, n);
		*res = (long)n;
		return LF_HANDLED;
	}
	r = meant(dirfd, name, full);
	if (r > 0) {
		r = find(full, follow, &p);
	} else if (r == 0) {
		return LF_PROCEED;
	}
	if (r < 0) {
		*res = r;
		return LF_HANDLED;
	}
	if (!p.folder) {
		/* only a name of our own, or one a link led to, differs */
		if (lf_equal(p.path, full)) {
			return LF_PROCEED;
		}
		*res = call_with(f, c, p.path);
		return LF_HANDLED;
	}
	switch (c->kind) {
	case OPENS:
		*res = open_in(f, c, &p);
		break;
	case MAKES:
		*res = make(f, c, &p);
		break;
	case REMOVES:
		*res = remove_from(f, c, &p);
		break;
	default:
		if (p.layer < 0) {
			*res = -LF_ENOENT;
			break;
		}
		/* that it is a folder is said before the rights are looked at */
		r = c->kind != CHANGES ? 0
			: f->nr == SYS_truncate && (p.mode & S_IFMT) == S_IFDIR ? -LF_EISDIR
			: f->nr == SYS_truncate && !(p.mode & 0200) ? -LF_EACCES : copy_up(&p);
		*res = r < 0 ? r : call_with(f, c, p.path);
	}
	return LF_HANDLED;
}

static long rename_in(place_t *from, place_t *to, long flags)
{
	int folder, replaces = 0;
	char mark[LF_PATH] = "";
	long r;

	if (flags & ~1L /* RENAME_NOREPLACE */) {
		return -LF_EINVAL;
	}
	if (from->folder && from->layer < 0) {
		return -LF_ENOENT;
	}
	if ((from->folder && from->rel[0] == 0) || (to->folder && to->rel[0] == 0)) {
		return -LF_EBUSY;       /* a stack itself */
	}
	if (from->folder && from->folder == to->folder && lf_equal(from->rel, to->rel)) {
		return 0;
	}
	if (from->folder && from->folder == to->folder) {
		if (below(to->rel, from->rel)) {
			return -LF_EINVAL;
		}
		if (below(from->rel, to->rel)) {
			return -LF_ENOTEMPTY;
		}
	}
	if (!from->folder) {
		r = mode_of(from->path, &from->mode);
		if (r < 0) {
			return r;
		}
	}
	folder = (from->mode & S_IFMT) == S_IFDIR;
	if (to->folder && to->layer >= 0) {
		int onto = (to->mode & S_IFMT) == S_IFDIR;

		if (flags) {
			return -LF_EEXIST;
		}
		if (onto != folder) {
			return onto ? -LF_EISDIR : -LF_ENOTDIR;
		}
		if (onto) {
			r = is_empty(to);
			if (r <= 0) {
				return r < 0 ? r : -LF_ENOTEMPTY;
			}
			replaces = to->layer == 0;
		}
	}
	if (from->folder) {
		r = folder && from->inside > 1 ? copy_up_all(from) : copy_up(from);
		if (r < 0) {
			return r;
		}
	}
	if (to->folder) {
		r = make_parents(to->folder, to->rel);
		if (r >= 0 && folder && is_below(to)) {
			r = join(mark, from->path, "/", OPAQUE);
			if (r >= 0) {
				r = make_empty(mark);
			}
		}
		if (r < 0) {
			return r;
		}
		if (join(to->path, to->folder->layer[0], to->rel, "") < 0) {
			return -LF_ENAMETOOLONG;
		}
	}
	if (from->folder && is_below(from)) {
		r = hide(from->folder, from->rel);
		if (r < 0) {
			return r;
		}
	}
	if (replaces) {
		/* It only looks empty: the marks in it would keep it from being
		 * replaced. */
		r = remove_folder(to->path);
		if (r < 0) {
			return r;
		}
	}
	r = flags ? sys5(SYS_renameat2, LF_AT_FDCWD, (long)from->path, LF_AT_FDCWD, (long)to->path, flags)
		: sys4(SYS_renameat, LF_AT_FDCWD, (long)from->path, LF_AT_FDCWD, (long)to->path);
	if (r >= 0 && to->folder) {
		unhide(to->folder, to->rel);
	} else if (r < 0 && mark[0] && !from->folder) {
		unlink_at(mark, 0);     /* no mark is left outside the stacks */
	}
	return r;
}

/* 0 when the folder exists that path is in, or the error */
static long has_parent(const char *path)
{
	char folder[LF_PATH];
	size_t end = lf_length(path);
	unsigned mode;

	memmove(folder, path, end + 1);
	while (end > 1 && folder[end - 1] != '/') {
		end--;
	}
	folder[end] = 0;
	return mode_of(folder, &mode);
}

/* rename and link, which take two names */
static int h_two(syscall_frame_t *f, long *res)
{
	long d1 = f->a[0], n1 = f->a[1], d2 = f->a[2], n2 = f->a[3], flags = 0, r;
	int links = f->nr == SYS_linkat, follow = 0, direct = 0;
	char full[LF_PATH];
	place_t *p;

#if defined(__x86_64__)
	if (f->nr == SYS_rename || f->nr == SYS_link) {
		links = f->nr == SYS_link;
		d1 = d2 = LF_AT_FDCWD;
		n1 = f->a[0];
		n2 = f->a[1];
	}
#endif
	if (f->nr == SYS_renameat2) {
		flags = f->a[4];
	}
	if (f->nr == SYS_linkat) {
		follow = (f->a[4] & AT_SYMLINK_FOLLOW) != 0;
	}
	if (bad_address(n1) || bad_address(n2) ||
	    (!*(const char *)n1 && !(links && (f->a[4] & AT_EMPTY_PATH)))) {
		return LF_PROCEED;
	}
	p = lf_memory(2 * sizeof(place_t));
	if (!p) {
		*res = -LF_ENOMEM;
		return LF_HANDLED;
	}
	if (*(const char *)n1) {
		r = meant(d1, (const char *)n1, full);
		if (r > 0) {
			r = find(full, follow, &p[0]);
		} else if (r == 0) {
			direct = links && *(const char *)n1 == '/';
			r = direct ? 0 : -LF_EBADF;
		}
	} else {
		/* the file that is open there gets another name */
		int is_open = open_below(d1, &p[0]);

		direct = is_open == 0;
		r = is_open < 0 ? -LF_ENOENT : 0;
	}
	if (direct) {
		p[0].folder = 0;
	}
	/* What is wrong with the first name is told before the second is looked
	 * at: for a link all of it, for a new name whether its folder exists. */
	if (r >= 0 && p[0].folder && p[0].layer < 0 && links) {
		r = -LF_ENOENT;
	} else if (r >= 0 && !p[0].folder && !direct) {
		r = links ? mode_of(p[0].path, &p[0].mode) : has_parent(p[0].path);
	}
	if (r >= 0) {
		r = meant(d2, (const char *)n2, full);
		if (r > 0) {
			r = find(full, 0, &p[1]);
			if (r >= 0 && !p[1].folder) {
				r = has_parent(p[1].path);
			}
		} else if (r == 0) {
			r = -LF_EBADF;
		}
	}
	if (r < 0) {
		*res = r;
	} else if (!links) {
		*res = p[0].folder || p[1].folder ? rename_in(&p[0], &p[1], flags)
			: sys5(SYS_renameat2, LF_AT_FDCWD, (long)p[0].path, LF_AT_FDCWD, (long)p[1].path, flags);
	} else {
		if (p[0].folder) {
			r = p[1].folder && p[1].layer >= 0 ? -LF_EEXIST : copy_up(&p[0]);
		}
		if (r >= 0 && p[1].folder) {
			r = p[1].layer >= 0 ? -LF_EEXIST : make_parents(p[1].folder, p[1].rel);
		}
		if (r >= 0) {
			r = direct ? sys5(SYS_linkat, d1, n1, LF_AT_FDCWD, (long)p[1].path, f->a[4])
				: sys5(SYS_linkat, LF_AT_FDCWD, (long)p[0].path, LF_AT_FDCWD, (long)p[1].path, 0);
		}
		if (r >= 0 && p[1].folder) {
			unhide(p[1].folder, p[1].rel);
		}
		*res = r;
	}
	lf_os_munmap(p, 2 * sizeof(place_t));
	return LF_HANDLED;
}

static int h_change_open(syscall_frame_t *f, long *res)
{
	place_t p;
	int is_open;
	long r;

	if (f->nr == SYS_utimensat && f->a[1] != 0) {
		return h_name(f, res);
	}
	is_open = open_below(f->a[0], &p);
	if (is_open == 0) {
		return LF_PROCEED;
	}
	if (is_open < 0) {
		*res = 0;       /* nobody will see the change */
		return LF_HANDLED;
	}
	/* It is open in a lower layer, even when the file has been brought up
	 * since; only the one in the first layer may change. */
	r = copy_up(&p);
	if (r >= 0) {
		if (f->nr == SYS_fchmod) {
			r = sys3(SYS_fchmodat, LF_AT_FDCWD, (long)p.path, f->a[1]);
		} else if (f->nr == SYS_fchown) {
			r = sys5(SYS_fchownat, LF_AT_FDCWD, (long)p.path, f->a[1], f->a[2], 0);
		} else if (f->nr == SYS_utimensat) {
			r = sys4(SYS_utimensat, LF_AT_FDCWD, (long)p.path, f->a[2], 0);
		} else if (f->nr == SYS_fsetxattr) {
			r = sys5(SYS_setxattr, (long)p.path, f->a[1], f->a[2], f->a[3], f->a[4]);
		} else {
			r = sys2(SYS_removexattr, (long)p.path, f->a[1]);
		}
	}
	*res = r;
	return LF_HANDLED;
}

/* The flags of a file (never to be changed, for one) are set by a descriptor
 * that is open for reading. */
static int h_ioctl(syscall_frame_t *f, long *res)
{
	unsigned request = (unsigned)f->a[1];
	place_t p;

	if ((request != 0x40086602 /* FS_IOC_SETFLAGS */ && request != 0x401c5820 /* FS_IOC_FSSETXATTR */) ||
	    open_below(f->a[0], &p) == 0) {
		return LF_PROCEED;
	}
	*res = -LF_EROFS;
	return LF_HANDLED;
}

#if defined(__x86_64__)
static int h_creat(syscall_frame_t *f, long *res)
{
	syscall_frame_t open = *f;

	open.nr = SYS_open;
	open.a[1] = O_CREAT | O_WRONLY | O_TRUNC;
	open.a[2] = f->a[1];
	if (h_name(&open, res) != LF_HANDLED) {
		*res = sys3(SYS_open, open.a[0], open.a[1], open.a[2]);
	}
	return LF_HANDLED;
}
#endif

static int h_getcwd(syscall_frame_t *f, long *res)
{
	char dir[LF_PATH], shown[LF_PATH];
	size_t n;

	*res = current_folder(dir);
	if (*res <= 0) {
		return LF_PROCEED;
	}
	if (!shown_name(dir, shown)) {
		if (!g_prefix_length) {
			return LF_PROCEED;
		}
		memmove(shown, dir, (size_t)*res);
	}
	n = lf_length(shown) + 1;
	if ((long)n > f->a[1]) {
		*res = -34;     /* ERANGE */
		return LF_HANDLED;
	}
	memmove((char *)f->a[0], shown, n);
	*res = (long)n;
	return LF_HANDLED;
}

/* ---- reading folders ---- */

#define MAX_LISTINGS 512

static listing_t g_listing[MAX_LISTINGS];
static int g_listings;

/*
 * In memory of its own that is empty again in a forked process: the thread that
 * holds the lock does not exist there and would never give it back. A process
 * made by vfork shares it, as it must.
 */
typedef struct {
	int taken;
	long process;   /* whose memory this is */
} lock_t;

#define MADV_WIPEONFORK 18
static lock_t *g_lock;

static void make_lock(void)
{
	g_lock = lf_memory(LF_PAGE);
	if (!g_lock || sys3(SYS_madvise, (long)g_lock, LF_PAGE, MADV_WIPEONFORK) < 0) {
		lf_die("the kernel cannot keep a lock out of new processes", 0);
	}
	g_lock->process = sys0(SYS_getpid);
}

/* Signals wait until unlock: their handlers may use files too, and would then
 * wait for the thread they interrupted. */
static long lock(uint64_t *signals)
{
	uint64_t all = ~(uint64_t)0;
	long pause[2] = { 0, 20000 }, process = sys0(SYS_getpid);

	sys4(SYS_rt_sigprocmask, 0 /* SIG_BLOCK */, (long)&all, (long)signals, 8);
	while (__sync_lock_test_and_set(&g_lock->taken, 1)) {
		sys2(SYS_nanosleep, (long)pause, 0);
	}
	if (!g_lock->process) {
		g_lock->process = process;
	}
	return process == g_lock->process ? 0 : process;
}

static void unlock(const uint64_t *signals)
{
	__sync_lock_release(&g_lock->taken);
	sys4(SYS_rt_sigprocmask, 2 /* SIG_SETMASK */, (long)signals, 0, 8);
}

/* the memory goes last: a process forked in between must not find it named */
static void drop(listing_t *l)
{
	char *entries = l->entries;

	l->entries = 0;
	__sync_synchronize();
	lf_os_munmap(entries, LIST_BYTES);
}

static listing_t *listing_of(int fd, long process)
{
	int i;

	for (i = 0; i < g_listings; i++) {
		if (g_listing[i].entries && g_listing[i].fd == fd && g_listing[i].process == process) {
			return &g_listing[i];
		}
	}
	return 0;
}

/* which file a descriptor stands for */
static void identity(int fd, uint64_t *device, uint64_t *number)
{
	uint64_t st[32];

	*device = *number = 0;
	if (sys2(SYS_fstat, fd, (long)st) == 0) {
		*device = st[0];
		*number = st[1];
	}
}

static int is_between(const listing_t *l, unsigned first, unsigned last)
{
	return l->entries && (unsigned)l->fd >= first && (unsigned)l->fd <= last;
}

static void forget(unsigned first, unsigned last)
{
	uint64_t signals;
	long process;
	int i;

	/* Nearly every descriptor is none of a listing, and the one who closes it
	 * is the only one to use it: that is seen without the lock. */
	for (i = 0; i < g_listings && !is_between(&g_listing[i], first, last); i++) {
	}
	if (i >= g_listings) {
		return;
	}
	process = lock(&signals);
	for (i = 0; i < g_listings; i++) {
		if (is_between(&g_listing[i], first, last) && g_listing[i].process == process) {
			drop(&g_listing[i]);
		}
	}
	unlock(&signals);
}

static long new_listing(int fd, long process, listing_t **out)
{
	char full[LF_PATH];
	place_t p;
	char *entries;
	long r = lf_fd_path(fd, p.path);
	int i;

	if (r <= 0 || !shown_name(p.path, full)) {
		return 0;
	}
	r = find(full, 0, &p);
	if (r < 0 || !p.folder || p.layer < 0 || (p.mode & S_IFMT) != S_IFDIR) {
		return 0;
	}
	entries = lf_memory(LIST_BYTES);
	if (!entries) {
		return -LF_ENOMEM;
	}
	r = list(p.folder, p.rel, p.inside, entries);
	for (i = 0; r >= 0 && i < MAX_LISTINGS; i++) {
		if (!g_listing[i].entries) {
			g_listing[i].fd = fd;
			g_listing[i].process = process;
			identity(fd, &g_listing[i].device, &g_listing[i].number);
			g_listing[i].size = (size_t)r;
			g_listing[i].position = 0;
			__sync_synchronize();
			g_listing[i].entries = entries;
			if (i >= g_listings) {
				g_listings = i + 1;
			}
			*out = &g_listing[i];
			return 1;
		}
	}
	lf_os_munmap(entries, LIST_BYTES);
	return r < 0 ? r : -LF_ENOMEM;
}

static int h_getdents(syscall_frame_t *f, long *res)
{
	listing_t *l;
	long r = 1;
	size_t used = 0;
	uint64_t signals;
	long process;

	if (bad_address(f->a[1])) {
		return LF_PROCEED;
	}
	process = lock(&signals);
	l = listing_of((int)f->a[0], process);
	if (l) {
		uint64_t device, number;

		/* A few calls in the C library cannot be seen, a close among them:
		 * the descriptor may have been given to another folder. */
		identity(l->fd, &device, &number);
		if (device != l->device || number != l->number) {
			drop(l);
			l = 0;
		}
	}
	if (!l) {
		r = new_listing((int)f->a[0], process, &l);
	}
	if (r <= 0) {
		unlock(&signals);
		*res = r;
		return r < 0 ? LF_HANDLED : LF_PROCEED;
	}
	while (l->position < l->size) {
		entry_t *e = (entry_t *)(l->entries + l->position);

		if (used + e->length > (size_t)(unsigned)f->a[2]) {
			break;
		}
		memmove((char *)f->a[1] + used, e, e->length);
		used += e->length;
		l->position += e->length;
	}
	*res = used == 0 && l->position < l->size ? -LF_EINVAL : (long)used;
	unlock(&signals);
	return LF_HANDLED;
}

static int h_lseek(syscall_frame_t *f, long *res)
{
	listing_t *l;
	uint64_t signals;

	if (!g_listings || f->a[2] != 0) {
		return LF_PROCEED;
	}
	if (f->a[1] == 0) {
		forget((unsigned)f->a[0], (unsigned)f->a[0]);   /* read it afresh */
		return LF_PROCEED;
	}
	l = listing_of((int)f->a[0], lock(&signals));
	if (l) {
		l->position = (size_t)f->a[1] < l->size ? (size_t)f->a[1] : l->size;
		*res = f->a[1];
	}
	unlock(&signals);
	return l ? LF_HANDLED : LF_PROCEED;
}

static int h_close(syscall_frame_t *f, long *res)
{
	(void)res;
	if (f->nr == SYS_close) {
		forget((unsigned)f->a[0], (unsigned)f->a[0]);
	} else if (f->nr == SYS_close_range) {
		forget((unsigned)f->a[0], (unsigned)f->a[1]);
	} else {
		forget((unsigned)f->a[1], (unsigned)f->a[1]);   /* dup2, dup3 */
	}
	return LF_PROCEED;
}

/* ---- starting programs ---- */

static int is_elf(const char *path)
{
	char magic[4] = "";
	long fd = sys4(SYS_openat, LF_AT_FDCWD, (long)path, O_CLOEXEC, 0);

	if (fd >= 0) {
		sys3(SYS_read, fd, (long)magic, 4);
		sys1(SYS_close, fd);
	}
	return memcmp(magic, "\177ELF", 4) == 0;
}

typedef struct {
	char variable[LF_PATH + 32];    /* that names the program to the loader */
	char **argv;
	int ours;
} start_t;

#define PROGRAM_VARIABLE "LAYERED_FOLDERS_PROGRAM="

/* Finds what a program starts; a[3] is the start_t to fill. */
static int h_prepare(syscall_frame_t *f, long *res)
{
	start_t *s = (start_t *)f->a[3];
	const char *name = (const char *)f->a[0];
	char full[LF_PATH];
	place_t p;
	int i;
	long r;

	s->argv = (char **)f->a[1];
again:
	r = meant(LF_AT_FDCWD, name, full);
	if (r > 0) {
		r = find(full, 1, &p);
	} else {
		r = join(p.path, name, "", "");
		p.layer = 0;
	}
	if (r >= 0) {
		tidy(p.path);
		if (lf_equal(p.path, g_starter) && s->argv && s->argv[0] && s->argv[1]) {
			name = *++s->argv;
			goto again;
		}
	}
	if (r >= 0) {
		r = p.layer < 0 ? -LF_ENOENT : sys4(SYS_faccessat, LF_AT_FDCWD, (long)p.path, 1 /* X_OK */, 0);
	}
	s->ours = 0;
	for (i = 0; r >= 0 && i < g_program_dirs; i++) {
		s->ours |= below(p.path, g_programs[i]) != 0 && is_elf(p.path);
	}
	if (r >= 0) {
		r = join(s->variable, PROGRAM_VARIABLE, p.path, "");
	}
	*res = r;
	return LF_HANDLED;
}

#define OUTSIDE "LAYERED_FOLDERS_OUTSIDE_"

/* Whether an entry NAME=value of the environment is given another value for
 * programs of the computer, by OUTSIDE NAME=value. */
static int is_other_outside(char **envp, const char *entry)
{
	size_t n = 0;

	while (entry[n] && entry[n] != '=') {
		n++;
	}
	for (; *envp; envp++) {
		if (lf_begins(*envp, OUTSIDE)) {
			const char *name = *envp + sizeof(OUTSIDE) - 1;
			size_t i = 0;

			while (i <= n && name[i] == entry[i]) {
				i++;
			}
			if (i > n) {
				return 1;
			}
		}
	}
	return 0;
}

static int h_execve(syscall_frame_t *f, long *res)
{
	char **envp = (char **)f->a[2];
	start_t s;
	long prepare[6] = { f->a[0], f->a[1], f->a[2], (long)&s, 0, 0 };
	size_t n = 0, k = 0;

	if (bad_address(f->a[0])) {
		return LF_PROCEED;
	}
	*res = lf_dispatch_side(LF_PREPARE_EXECVE, prepare);
	if (*res < 0) {
		return LF_HANDLED;
	}
	while (envp && envp[n]) {
		n++;
	}
	{
		/* On this stack, as nobody could give other memory back: a child
		 * made by vfork leaves it to its parent. */
		char *changed[n + 2];

		for (n = 0; envp && envp[n]; n++) {
			/* a program of the computer knows nothing of the layers */
			if (lf_begins(envp[n], OUTSIDE)) {
				changed[k++] = envp[n] + (s.ours ? 0 : sizeof(OUTSIDE) - 1);
			} else if (lf_begins(envp[n], "LAYERED_FOLDERS") ? s.ours && lf_begins(envp[n], "LAYERED_FOLDERS=")
			    : s.ours || !is_other_outside(envp, envp[n])) {
				changed[k++] = envp[n];
			}
		}
		if (s.ours) {
			changed[k++] = s.variable;
		}
		changed[k] = 0;
		*res = sys3(SYS_execve, (long)(s.ours ? "/proc/self/exe" : s.variable + sizeof(PROGRAM_VARIABLE) - 1),
			(long)s.argv, (long)changed);
	}
	return LF_HANDLED;
}

/* What the hooks do not know could pass the layers by; the C library then uses
 * the calls they do know. */
static int h_unknown(syscall_frame_t *f, long *res)
{
	(void)f;
	*res = -LF_ENOSYS;
	return LF_HANDLED;
}

/* ---- setting up ---- */

void lf_layers_set_program(const char *path)
{
	char full[LF_PATH];

	if (meant(LF_AT_FDCWD, path, full) > 0) {
		tidy(full);
		memmove(g_program, full, lf_length(full) + 1);
	}
}

const char *lf_layers_root(void)
{
	return g_root;
}

void lf_layers_read(const char *file)
{
	long fd = sys4(SYS_openat, LF_AT_FDCWD, (long)file, O_CLOEXEC, 0), n;
	char *line, *next;
	unsigned mode;
	int i, k, other;

	n = fd < 0 ? fd : sys3(SYS_read, fd, (long)g_text, sizeof(g_text) - 1);
	if (n <= 0 || n == (long)sizeof(g_text) - 1) {
		lf_die("cannot read the description of the layers", file);
	}
	sys1(SYS_close, fd);
	for (line = g_text; *line; line = next) {
		char *value;

		for (next = line; *next && *next != '\n'; next++) {
		}
		if (*next) {
			*next++ = 0;
		}
		for (value = line; *value && *value != ' '; value++) {
		}
		if (*line == 0) {
			continue;
		}
		if (value[0] != ' ' || value[1] != '/') {
			lf_die("not an entry with an absolute path", line);
		}
		*value++ = 0;
		tidy(value);
		if (lf_equal(line, "root")) {
			g_root = value;
		} else if (lf_equal(line, "own") && g_owns < MAX_OWN) {
			g_own[g_owns++] = value;
		} else if (lf_equal(line, "programs") && g_program_dirs < MAX_PROGRAMS) {
			g_programs[g_program_dirs++] = value;
		} else if (lf_equal(line, "sites")) {
			lf_mapping_add_table(value);
		} else if (lf_equal(line, "starter")) {
			g_starter = value;
		} else if (lf_equal(line, "folder") && g_folders < MAX_FOLDERS) {
			g_folder[g_folders++].shown = value;
		} else if (lf_equal(line, "layer") && g_folders && g_folder[g_folders - 1].count < MAX_LAYERS) {
			folder_t *f = &g_folder[g_folders - 1];

			if (mode_of(value, &mode) < 0 || (mode & S_IFMT) != S_IFDIR) {
				lf_die("there is no layer", value);
			}
			if (opaque(value, "")) {
				lf_die("a layer cannot hide all layers below it", value);
			}
			f->layer[f->count++] = value;
		} else {
			lf_die("an unknown entry, or too many of this kind", line);
		}
	}
	for (i = 0; i < g_folders; i++) {
		folder_t *f = &g_folder[i];

		f->length = lf_length(f->shown);
		/* What the layers below the first one said is kept for as long
		 * as the process lives, so no folder may change what another
		 * only reads. */
		for (other = 0; f->count && other < g_folders; other++) {
			for (k = 1; k < g_folder[other].count; k++) {
				if (below(f->layer[0], g_folder[other].layer[k]) ||
				    below(g_folder[other].layer[k], f->layer[0])) {
					lf_die("the first layer of a folder is in a layer that must not change, or the other way",
						f->layer[0]);
				}
			}
		}
	}
}

void lf_layers_install(void)
{
	size_t i;
	char path[LF_PATH];
	long fd = sys4(SYS_openat, LF_AT_FDCWD, (long)g_root, LF_O_DIRECTORY | O_CLOEXEC, 0);

	/* Without this no descriptor could be told from one of a lower layer. */
	if (fd < 0 || lf_fd_path(fd, path) <= 0 || path[0] != '/') {
		lf_die("the system does not tell which file is open (/proc is needed)", 0);
	}
	sys1(SYS_close, fd);
	g_prefix_length = lf_prefix_of(path, g_root);
	memmove(g_prefix, path, g_prefix_length);
	make_lock();
	for (i = 0; i < sizeof(g_calls) / sizeof(g_calls[0]); i++) {
		handlers_set(g_calls[i].number, h_name, 0);
		g_call_at[g_calls[i].number] = (unsigned char)(i + 1);
	}
	handlers_set(SYS_renameat, h_two, 0);
	handlers_set(SYS_renameat2, h_two, 0);
	handlers_set(SYS_linkat, h_two, 0);
	handlers_set(SYS_utimensat, h_change_open, 0);
	handlers_set(SYS_fchmod, h_change_open, 0);
	handlers_set(SYS_fchown, h_change_open, 0);
	handlers_set(SYS_fsetxattr, h_change_open, 0);
	handlers_set(SYS_fremovexattr, h_change_open, 0);
	handlers_set(SYS_getcwd, h_getcwd, 0);
	handlers_set(SYS_getdents64, h_getdents, 0);
	handlers_set(SYS_lseek, h_lseek, 0);
	handlers_set(SYS_close, h_close, 0);
	handlers_set(SYS_close_range, h_close, 0);
	handlers_set(SYS_dup3, h_close, 0);
	handlers_set(SYS_execve, h_execve, 0);
	handlers_set(LF_PREPARE_EXECVE, h_prepare, 0);
	handlers_set(SYS_ioctl, h_ioctl, 0);
	handlers_set(SYS_execveat, h_unknown, 0);
	handlers_set(SYS_openat2, h_unknown, 0);
	handlers_set(SYS_io_uring_setup, h_unknown, 0);
#if defined(__x86_64__)
	handlers_set(SYS_creat, h_creat, 0);
	handlers_set(SYS_rename, h_two, 0);
	handlers_set(SYS_link, h_two, 0);
	handlers_set(SYS_dup2, h_close, 0);
#endif
}
