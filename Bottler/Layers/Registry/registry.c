/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#define _GNU_SOURCE
#include "registry.h"

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define FIRST_LINE "WINE REGISTRY Version 2\n"

typedef struct {
	const char *order;      /* the name in small letters */
	const char *name;       /* as in the file, with its quotes */
	const char *data;       /* as in the file; NULL marks a removed one */
} value_t;

typedef struct {
	const char *order;      /* small letters, parts separated by SEPARATOR */
	const char *name;       /* as in the file */
	const char *stamp;      /* what follows the name in its line */
	const char *time, *class_name;  /* whole lines, or NULL */
	value_t *value;
	size_t count, room;
	int link;
	int removed;            /* it goes with all below, before the rest counts */
	int defined;            /* it is more than a mark for its removal */
} reg_key_t;

/* Below every character of a name, so that a key stands before all below it
 * and these before the next one. */
#define SEPARATOR '\001'

/* Texts are taken from here and freed all at once. */
typedef struct block {
	struct block *next;
	size_t used, size;
	char text[];
} block_t;

struct lr_registry {
	block_t *block;
	const char *head;       /* the lines before the first key */
	reg_key_t *key;
	size_t count, room;
};

/* ---- memory ---- */

static void *more(void *old, size_t *room, size_t each)
{
	size_t n = *room ? *room * 2 : 8;
	void *p = realloc(old, n * each);

	if (p) {
		*room = n;
	}
	return p;
}

static char *space(lr_registry_t *r, size_t n)
{
	block_t *b = r->block;

	if (!b || b->size - b->used < n) {
		size_t size = n > (1 << 18) ? n : 1 << 18;

		b = malloc(sizeof(*b) + size);
		if (!b) {
			return NULL;
		}
		b->next = r->block;
		b->used = 0;
		b->size = size;
		r->block = b;
	}
	b->used += n;
	return b->text + b->used - n;
}

static const char *keep(lr_registry_t *r, const char *s, size_t n)
{
	char *copy = space(r, n + 1);

	if (copy) {
		memcpy(copy, s, n);
		copy[n] = 0;
	}
	return copy;
}

static char small(char c)
{
	return c >= 'A' && c <= 'Z' ? (char)(c + 32) : c;
}

static const char *order_of(lr_registry_t *r, const char *s, size_t n, int is_key)
{
	char *out = space(r, n + 1);
	size_t i, k = 0;

	for (i = 0; out && i < n; i++) {
		if (s[i] == '\\' && i + 1 < n) {
			if (is_key && s[i + 1] == '\\') {
				out[k++] = SEPARATOR;
				i++;
				continue;
			}
			out[k++] = s[i++];
		}
		out[k++] = small(s[i]);
	}
	if (out) {
		out[k] = 0;
	}
	return out;
}

static lr_registry_t *new_registry(const char *head)
{
	lr_registry_t *r = calloc(1, sizeof(*r));

	if (r && head) {
		r->head = keep(r, head, strlen(head));
		if (!r->head) {
			lr_free(r);
			return NULL;
		}
	}
	return r;
}

void lr_free(lr_registry_t *r)
{
	size_t i;

	if (!r) {
		return;
	}
	for (i = 0; i < r->count; i++) {
		free(r->key[i].value);
	}
	free(r->key);
	while (r->block) {
		block_t *next = r->block->next;

		free(r->block);
		r->block = next;
	}
	free(r);
}

static reg_key_t *add_key(lr_registry_t *r)
{
	if (r->count == r->room) {
		reg_key_t *p = more(r->key, &r->room, sizeof(*p));

		if (!p) {
			return NULL;
		}
		r->key = p;
	}
	return memset(&r->key[r->count++], 0, sizeof(reg_key_t));
}

static value_t *add_value(reg_key_t *k)
{
	if (k->count == k->room) {
		value_t *p = more(k->value, &k->room, sizeof(*p));

		if (!p) {
			return NULL;
		}
		k->value = p;
	}
	return &k->value[k->count++];
}

/* ---- order ---- */

static int by_key_order(const void *a, const void *b)
{
	return strcmp(((const reg_key_t *)a)->order, ((const reg_key_t *)b)->order);
}

static int by_value_order(const void *a, const void *b)
{
	return strcmp(((const value_t *)a)->order, ((const value_t *)b)->order);
}

static int is_below(const char *order, const char *above)
{
	size_t n = strlen(above);

	return strncmp(order, above, n) == 0 && order[n] == SEPARATOR;
}

static int says_nothing(const reg_key_t *k)
{
	return !k->removed && k->count == 0 && !k->class_name && !k->link;
}

/*
 * Sorts, and leaves out the keys that are only on the way to others, as Wine
 * does. Two keys of one name are an error: nobody could say which one counts.
 */
static int arrange(lr_registry_t *r, const char **error)
{
	size_t i, k, n = 0;

	qsort(r->key, r->count, sizeof(*r->key), by_key_order);
	for (i = 0; i < r->count; i++) {
		reg_key_t *key = &r->key[i];

		if (i + 1 < r->count && strcmp(key->order, r->key[i + 1].order) == 0) {
			*error = "a key is there twice";
			return -1;
		}
		qsort(key->value, key->count, sizeof(*key->value), by_value_order);
		for (k = 1; k < key->count; k++) {
			if (strcmp(key->value[k - 1].order, key->value[k].order) == 0) {
				*error = "a value is there twice";
				return -1;
			}
		}
	}
	for (i = 0; i < r->count; i++) {
		if (says_nothing(&r->key[i]) && i + 1 < r->count && is_below(r->key[i + 1].order, r->key[i].order) &&
		    !r->key[i + 1].removed) {
			free(r->key[i].value);
			continue;
		}
		r->key[n++] = r->key[i];
	}
	r->count = n;
	return 0;
}

/* the first key that is not before order */
static size_t place_of(const lr_registry_t *r, const char *order)
{
	size_t from = 0, to = r->count;

	while (from < to) {
		size_t middle = from + (to - from) / 2;

		if (strcmp(r->key[middle].order, order) < 0) {
			from = middle + 1;
		} else {
			to = middle;
		}
	}
	return from;
}

/* it is there itself, or because of one below it */
static int has_key(const lr_registry_t *r, const char *order)
{
	size_t at = place_of(r, order);

	return at < r->count && (strcmp(r->key[at].order, order) == 0 || is_below(r->key[at].order, order));
}

/* ---- reading ---- */

/* the end of a quoted name, behind its quote */
static const char *name_end(const char *s, const char *end)
{
	for (s++; s < end && *s != '"' && *s != '\n'; s++) {
		if (*s == '\\') {
			s++;
		}
	}
	return s < end && *s == '"' ? s + 1 : NULL;
}

static const char *key_end(const char *s, const char *end)
{
	for (; s < end && *s != ']' && *s != '\n'; s++) {
		if (*s == '\\') {
			s++;
		}
	}
	return s < end && *s == ']' ? s : NULL;
}

/* the end of a value, which goes on where a line ends with a backslash */
static const char *data_end(const char *s, const char *end)
{
	while (s < end) {
		const char *line = memchr(s, '\n', (size_t)(end - s));

		if (!line) {
			return NULL;
		}
		/* in a text a backslash is never alone, so it ends no line */
		if (line == s || line[-1] != '\\') {
			return line;
		}
		s = line + 1;
	}
	return NULL;
}

static const char *read_key(lr_registry_t *r, const char *s, const char *end, const char **error)
{
	const char *line = memchr(s, '\n', (size_t)(end - s)), *name = s + 1, *name_stop;
	int removed = name < end && *name == '-';
	reg_key_t *k;

	name += removed;
	name_stop = key_end(name, end);
	if (!line || !name_stop || name_stop == name || name_stop > line) {
		*error = "a line with a key is damaged";
		return NULL;
	}
	k = add_key(r);
	if (!k || !(k->name = keep(r, name, (size_t)(name_stop - name))) ||
	    !(k->order = order_of(r, name, (size_t)(name_stop - name), 1)) ||
	    !(k->stamp = keep(r, name_stop + 1, (size_t)(line - name_stop - 1)))) {
		*error = strerror(ENOMEM);
		return NULL;
	}
	k->removed = removed;
	k->defined = !removed;
	return line + 1;
}

static const char *read_value(lr_registry_t *r, const char *s, const char *end, const char **error)
{
	const char *equals = *s == '@' ? s + 1 : name_end(s, end), *stop;
	reg_key_t *k = r->count ? &r->key[r->count - 1] : NULL;
	value_t *v;

	if (!k || !k->defined) {
		*error = "a value belongs to no key";
		return NULL;
	}
	if (!equals || equals >= end || *equals != '=' || !(stop = data_end(equals + 1, end)) || stop == equals + 1) {
		*error = "a line with a value is damaged";
		return NULL;
	}
	v = add_value(k);
	if (v) {
		int removed = stop == equals + 2 && equals[1] == '-';

		v->name = keep(r, s, (size_t)(equals - s));
		v->order = order_of(r, s, (size_t)(equals - s), 0);
		v->data = removed ? NULL : keep(r, equals + 1, (size_t)(stop - equals - 1));
		if (v->name && v->order && (removed || v->data)) {
			return stop + 1;
		}
	}
	*error = strerror(ENOMEM);
	return NULL;
}

static const char *read_mark(lr_registry_t *r, const char *s, const char *end, const char **error)
{
	const char *line = memchr(s, '\n', (size_t)(end - s));
	size_t n = line ? (size_t)(line - s) : 0;
	reg_key_t *k = &r->key[r->count - 1];

	if (n > 6 && strncmp(s, "#time=", 6) == 0) {
		k->time = keep(r, s, n);
	} else if (n > 7 && strncmp(s, "#class=", 7) == 0) {
		k->class_name = keep(r, s, n);
	} else if (n == 5 && strncmp(s, "#link", 5) == 0) {
		k->link = 1;
	} else {
		*error = "a mark is damaged or unknown";
		return NULL;
	}
	return line + 1;
}

lr_registry_t *lr_parse(const char *text, size_t length, const char **error)
{
	const char *s = text, *end = text + length;
	lr_registry_t *r;

	if (length < sizeof(FIRST_LINE) - 1 || memcmp(text, FIRST_LINE, sizeof(FIRST_LINE) - 1) != 0) {
		*error = "this is no registry of the version we know";
		return NULL;
	}
	if (memchr(text, 0, length)) {
		*error = "the file is damaged";
		return NULL;
	}
	r = new_registry(NULL);
	if (!r) {
		*error = strerror(ENOMEM);
		return NULL;
	}
	while (s && s < end) {
		if (!r->head && (*s == '[' || *s == '"' || *s == '@')) {
			r->head = keep(r, text, (size_t)(s - text));
		}
		if (*s == '[') {
			s = read_key(r, s, end, error);
		} else if (*s == '"' || *s == '@') {
			s = read_value(r, s, end, error);
		} else if (*s == '#' && r->count) {
			s = read_mark(r, s, end, error);
		} else if (*s == '\n' || (!r->count && (*s == ';' || *s == '#' || s == text))) {
			s = memchr(s, '\n', (size_t)(end - s));
			if (!s) {
				*error = "the last line is not complete";
			} else {
				s++;
			}
		} else {
			*error = "a line is damaged";
			s = NULL;
		}
	}
	if (s && !r->head) {
		r->head = keep(r, text, length);
	}
	if (!s || arrange(r, error) < 0) {
		lr_free(r);
		return NULL;
	}
	return r;
}

lr_registry_t *lr_read(const char *path, const char **error)
{
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	lr_registry_t *r = NULL;
	struct stat st;
	char *text = NULL;
	size_t done = 0;

	if (fd < 0 || fstat(fd, &st) < 0) {
		goto failed;
	}
	text = malloc((size_t)st.st_size + 1);
	if (!text) {
		goto failed;
	}
	while (done < (size_t)st.st_size) {
		ssize_t n = read(fd, text + done, (size_t)st.st_size - done);

		if (n < 0) {
			goto failed;
		}
		if (n == 0) {
			break;
		}
		done += (size_t)n;
	}
	close(fd);
	r = lr_parse(text, done, error);
	free(text);
	return r;
failed:
	*error = strerror(errno);
	if (fd >= 0) {
		close(fd);
	}
	free(text);
	return NULL;
}

/* ---- together and apart ---- */

/* k in r, with all its values when values is set */
static reg_key_t *copy_key(lr_registry_t *r, const reg_key_t *k, int values)
{
	reg_key_t *c = add_key(r);
	size_t i;

	if (!c || !(c->name = keep(r, k->name, strlen(k->name))) || !(c->order = keep(r, k->order, strlen(k->order))) ||
	    !(c->stamp = keep(r, k->stamp, strlen(k->stamp))) ||
	    (k->time && !(c->time = keep(r, k->time, strlen(k->time)))) ||
	    (k->class_name && !(c->class_name = keep(r, k->class_name, strlen(k->class_name))))) {
		return NULL;
	}
	c->link = k->link;
	c->removed = k->removed;
	c->defined = k->defined;
	for (i = 0; values && i < k->count; i++) {
		value_t *v = add_value(c);

		if (!v || !(v->name = keep(r, k->value[i].name, strlen(k->value[i].name))) ||
		    !(v->order = keep(r, k->value[i].order, strlen(k->value[i].order)))) {
			return NULL;
		}
		v->data = NULL;
		if (k->value[i].data && !(v->data = keep(r, k->value[i].data, strlen(k->value[i].data)))) {
			return NULL;
		}
	}
	return c;
}

static int copy_value(lr_registry_t *r, reg_key_t *to, const value_t *v, int removed)
{
	value_t *c = add_value(to);

	if (!c) {
		return -1;
	}
	c->name = keep(r, v->name, strlen(v->name));
	c->order = keep(r, v->order, strlen(v->order));
	c->data = removed ? NULL : keep(r, v->data, strlen(v->data));
	return c->name && c->order && (removed || c->data) ? 0 : -1;
}

/* the values of base with those of d over them */
static int merge_values(lr_registry_t *r, reg_key_t *to, const reg_key_t *base, const reg_key_t *d)
{
	size_t i = 0, k = 0;
	int failed = 0;

	while (!failed && ((base && i < base->count) || k < d->count)) {
		int order = !base || i >= base->count ? 1 : k >= d->count ? -1
			: strcmp(base->value[i].order, d->value[k].order);

		if (order < 0) {
			failed = copy_value(r, to, &base->value[i++], 0);
			continue;
		}
		i += order == 0;
		if (d->value[k].data) {
			failed = copy_value(r, to, &d->value[k], 0);
		}
		k++;
	}
	return failed;
}

lr_registry_t *lr_apply(const lr_registry_t *base, const lr_registry_t *d, const char **error)
{
	lr_registry_t *r = new_registry(base->head);
	const char *gone = NULL;        /* what is below it was removed */
	size_t i = 0, k = 0;
	int failed = !r;

	*error = NULL;
	while (!failed && (i < base->count || k < d->count)) {
		const reg_key_t *b = i < base->count ? &base->key[i] : NULL;
		const reg_key_t *n = k < d->count ? &d->key[k] : NULL;
		int order = !b ? 1 : !n ? -1 : strcmp(b->order, n->order);

		if (order < 0) {
			if (!gone || !is_below(b->order, gone)) {
				failed = !copy_key(r, b, 1);
			}
			i++;
			continue;
		}
		k++;
		i += order == 0;
		if (order > 0 || (gone && is_below(b->order, gone)) || n->removed) {
			b = NULL;
		}
		if (n->removed) {
			gone = n->order;
		}
		if (n->defined) {
			reg_key_t *c = copy_key(r, n, 0);

			if (c) {
				c->removed = 0;
			}
			failed = !c || merge_values(r, c, b, n) < 0;
		}
	}
	if (failed || arrange(r, error) < 0) {
		if (!*error) {
			*error = strerror(ENOMEM);
		}
		lr_free(r);
		return NULL;
	}
	return r;
}

static int same_text(const char *a, const char *b)
{
	return a == b || (a && b && strcmp(a, b) == 0);
}

/* Adds what makes full out of lower; nothing when they are the same. */
static int add_changes(lr_registry_t *r, const reg_key_t *lower, const reg_key_t *full)
{
	size_t i = 0, k = 0;
	reg_key_t *c = NULL;

	if (!lower || lower->link != full->link || !same_text(lower->class_name, full->class_name)) {
		c = copy_key(r, full, 0);
		if (!c) {
			return -1;
		}
	}
	while ((lower && i < lower->count) || k < full->count) {
		int order = !lower || i >= lower->count ? 1 : k >= full->count ? -1
			: strcmp(lower->value[i].order, full->value[k].order);
		const value_t *v = order < 0 ? &lower->value[i] : &full->value[k];
		int differs = order != 0 || strcmp(lower->value[i].data, full->value[k].data) != 0;

		i += order <= 0;
		k += order >= 0;
		if (!differs) {
			continue;
		}
		if (!c) {
			c = copy_key(r, full, 0);
		}
		if (!c || copy_value(r, c, v, order < 0) < 0) {
			return -1;
		}
	}
	return 0;
}

/* the highest key on the way to k that full does not have any more */
static int add_removal(lr_registry_t *r, const lr_registry_t *full, const reg_key_t *k)
{
	size_t n = strlen(k->order), at, parts = 1;
	char *order = strdup(k->order);
	reg_key_t *c;

	if (!order) {
		return -1;
	}
	for (at = 0; at <= n; at++) {
		if (k->order[at] == SEPARATOR || at == n) {
			order[at] = 0;
			if (!has_key(full, order)) {
				break;
			}
			order[at] = k->order[at];
			parts++;
		}
	}
	c = r->count ? &r->key[r->count - 1] : NULL;
	if (c && c->removed && strcmp(c->order, order) == 0) {
		free(order);
		return 0;       /* another one below it was here before */
	}
	c = add_key(r);
	if (c) {
		/* as many parts of the name as of its order */
		for (at = 0; k->name[at]; at++) {
			if (k->name[at] == '\\') {
				if (k->name[at + 1] == '\\' && --parts == 0) {
					break;
				}
				at++;
			}
		}
		c->order = keep(r, order, strlen(order));
		c->name = keep(r, k->name, at);
		c->stamp = "";
		c->removed = 1;
	}
	free(order);
	return c && c->order && c->name ? 0 : -1;
}

lr_registry_t *lr_difference(const lr_registry_t *lower, const lr_registry_t *full, const char **error)
{
	lr_registry_t *r = new_registry(full->head);
	size_t i = 0, k = 0;
	int failed = !r;

	*error = NULL;
	while (!failed && (i < lower->count || k < full->count)) {
		const reg_key_t *l = i < lower->count ? &lower->key[i] : NULL;
		const reg_key_t *f = k < full->count ? &full->key[k] : NULL;
		int order = !l ? 1 : !f ? -1 : strcmp(l->order, f->order);

		i += order <= 0;
		k += order >= 0;
		if (order >= 0) {
			failed = add_changes(r, order == 0 ? l : NULL, f) < 0;
		} else if (!has_key(full, l->order)) {
			failed = add_removal(r, full, l) < 0;
		} else {
			/* It is only on the way to others now, without anything of
			 * its own. */
			reg_key_t empty = *l;

			empty.count = 0;
			empty.class_name = NULL;
			empty.link = 0;
			failed = add_changes(r, l, &empty) < 0;
		}
	}
	/* Not arranged: a key is removed after what is said about the ones before
	 * it, and each is in order already. */
	if (failed) {
		*error = strerror(ENOMEM);
		lr_free(r);
		return NULL;
	}
	qsort(r->key, r->count, sizeof(*r->key), by_key_order);
	return r;
}

/* ---- asking and writing ---- */

size_t lr_count(const lr_registry_t *r)
{
	return r->count;
}

size_t lr_count_values(const lr_registry_t *r)
{
	size_t i, n = 0;

	for (i = 0; i < r->count; i++) {
		n += r->key[i].count;
	}
	return n;
}

const char *lr_value(const lr_registry_t *r, const char *key, const char *name)
{
	lr_registry_t *names = new_registry(NULL);
	const char *order = names ? order_of(names, key, strlen(key), 1) : NULL;
	const char *value_order = names ? order_of(names, name, strlen(name), 0) : NULL;
	const char *found = NULL;
	size_t i, at = order ? place_of(r, order) : r->count;

	if (value_order && at < r->count && strcmp(r->key[at].order, order) == 0) {
		for (i = 0; i < r->key[at].count; i++) {
			if (strcmp(r->key[at].value[i].order, value_order) == 0) {
				found = r->key[at].value[i].data;
			}
		}
	}
	lr_free(names);
	return found;
}

int lr_print(const lr_registry_t *r, FILE *to)
{
	size_t i, k, n = strlen(r->head);

	/* the empty line before each key belongs to the key */
	while (n > 1 && r->head[n - 1] == '\n' && r->head[n - 2] == '\n') {
		n--;
	}
	fwrite(r->head, 1, n, to);
	for (i = 0; i < r->count; i++) {
		const reg_key_t *key = &r->key[i];

		if (key->removed) {
			fprintf(to, "\n[-%s]\n", key->name);
		}
		if (!key->defined) {
			continue;
		}
		fprintf(to, "\n[%s]%s\n", key->name, key->stamp);
		if (key->time) {
			fprintf(to, "%s\n", key->time);
		}
		if (key->class_name) {
			fprintf(to, "%s\n", key->class_name);
		}
		if (key->link) {
			fputs("#link\n", to);
		}
		for (k = 0; k < key->count; k++) {
			fprintf(to, "%s=%s\n", key->value[k].name, key->value[k].data ? key->value[k].data : "-");
		}
	}
	return ferror(to) ? -1 : 0;
}

int lr_write(const lr_registry_t *r, const char *path, const char **error)
{
	char *part = NULL;
	FILE *f = NULL;
	int fd = -1;

	*error = NULL;
	if (asprintf(&part, "%s.XXXXXX", path) < 0) {
		*error = strerror(ENOMEM);
		return -1;
	}
	fd = mkostemp(part, O_CLOEXEC);
	if (fd < 0) {
		*error = strerror(errno);
		free(part);
		return -1;
	}
	f = fdopen(fd, "w");
	if (!f || lr_print(r, f) < 0 || fflush(f) != 0 || fsync(fd) < 0 || fchmod(fd, 0644) < 0) {
		*error = strerror(errno);
	}
	if (f ? fclose(f) != 0 && !*error : close(fd) != 0) {
		*error = strerror(errno);
	}
	if (!*error && rename(part, path) < 0) {
		*error = strerror(errno);
	}
	if (*error) {
		unlink(part);
	}
	free(part);
	return *error ? -1 : 0;
}
