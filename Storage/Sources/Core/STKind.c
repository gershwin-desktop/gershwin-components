/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "STKind.h"

#include <string.h>

typedef struct {
    const char *ext;
    st_kind kind;
} st_ext_kind;

/* Sorted by extension for the binary search below; lower case. */
static const st_ext_kind kExtensions[] = {
    { "3gp", ST_KIND_MOVIES },   { "7z", ST_KIND_ARCHIVES },   { "aac", ST_KIND_MUSIC },
    { "aiff", ST_KIND_MUSIC },   { "ape", ST_KIND_MUSIC },     { "appimage", ST_KIND_APPS },
    { "arw", ST_KIND_PICTURES }, { "avi", ST_KIND_MOVIES },    { "avif", ST_KIND_PICTURES },
    { "bmp", ST_KIND_PICTURES }, { "bz2", ST_KIND_ARCHIVES },  { "cbr", ST_KIND_DOCUMENTS },
    { "cbz", ST_KIND_DOCUMENTS }, { "cr2", ST_KIND_PICTURES }, { "csv", ST_KIND_DOCUMENTS },
    { "deb", ST_KIND_ARCHIVES }, { "djvu", ST_KIND_DOCUMENTS }, { "dmg", ST_KIND_ARCHIVES },
    { "dng", ST_KIND_PICTURES }, { "doc", ST_KIND_DOCUMENTS }, { "docx", ST_KIND_DOCUMENTS },
    { "epub", ST_KIND_DOCUMENTS }, { "flac", ST_KIND_MUSIC },  { "flatpak", ST_KIND_APPS },
    { "flv", ST_KIND_MOVIES },   { "gif", ST_KIND_PICTURES },  { "gz", ST_KIND_ARCHIVES },
    { "heic", ST_KIND_PICTURES }, { "htm", ST_KIND_DOCUMENTS }, { "html", ST_KIND_DOCUMENTS },
    { "img", ST_KIND_ARCHIVES }, { "iso", ST_KIND_ARCHIVES },  { "jpeg", ST_KIND_PICTURES },
    { "jpg", ST_KIND_PICTURES }, { "key", ST_KIND_DOCUMENTS }, { "m4a", ST_KIND_MUSIC },
    { "m4v", ST_KIND_MOVIES },   { "md", ST_KIND_DOCUMENTS },  { "mid", ST_KIND_MUSIC },
    { "mkv", ST_KIND_MOVIES },   { "mov", ST_KIND_MOVIES },    { "mp3", ST_KIND_MUSIC },
    { "mp4", ST_KIND_MOVIES },   { "mpeg", ST_KIND_MOVIES },   { "mpg", ST_KIND_MOVIES },
    { "nef", ST_KIND_PICTURES }, { "numbers", ST_KIND_DOCUMENTS }, { "odp", ST_KIND_DOCUMENTS },
    { "ods", ST_KIND_DOCUMENTS }, { "odt", ST_KIND_DOCUMENTS }, { "oga", ST_KIND_MUSIC },
    { "ogg", ST_KIND_MUSIC },    { "ogv", ST_KIND_MOVIES },    { "opus", ST_KIND_MUSIC },
    { "ova", ST_KIND_ARCHIVES }, { "pages", ST_KIND_DOCUMENTS }, { "pdf", ST_KIND_DOCUMENTS },
    { "pkg", ST_KIND_ARCHIVES }, { "png", ST_KIND_PICTURES },  { "ppt", ST_KIND_DOCUMENTS },
    { "pptx", ST_KIND_DOCUMENTS }, { "psd", ST_KIND_PICTURES }, { "qcow2", ST_KIND_ARCHIVES },
    { "rar", ST_KIND_ARCHIVES }, { "raw", ST_KIND_PICTURES },  { "rpm", ST_KIND_ARCHIVES },
    { "rtf", ST_KIND_DOCUMENTS }, { "snap", ST_KIND_APPS },    { "svg", ST_KIND_PICTURES },
    { "tar", ST_KIND_ARCHIVES }, { "tbz2", ST_KIND_ARCHIVES }, { "tex", ST_KIND_DOCUMENTS },
    { "tgz", ST_KIND_ARCHIVES }, { "tif", ST_KIND_PICTURES },  { "tiff", ST_KIND_PICTURES },
    { "ts", ST_KIND_MOVIES },    { "txt", ST_KIND_DOCUMENTS }, { "txz", ST_KIND_ARCHIVES },
    { "vdi", ST_KIND_ARCHIVES }, { "vmdk", ST_KIND_ARCHIVES }, { "wav", ST_KIND_MUSIC },
    { "webm", ST_KIND_MOVIES },  { "webp", ST_KIND_PICTURES }, { "wma", ST_KIND_MUSIC },
    { "wmv", ST_KIND_MOVIES },   { "xcf", ST_KIND_PICTURES },  { "xls", ST_KIND_DOCUMENTS },
    { "xlsx", ST_KIND_DOCUMENTS }, { "xz", ST_KIND_ARCHIVES }, { "zip", ST_KIND_ARCHIVES },
    { "zst", ST_KIND_ARCHIVES },
};

st_kind st_kind_for_name(const char *name, size_t len, int is_folder, int executable)
{
    /* the extension: after the last dot, not counting a leading dot */
    size_t dot = len;
    size_t i;
    for (i = len; i > 1; i--) {
        if (name[i - 1] == '.') {
            dot = i - 1;
            break;
        }
    }
    char ext[12];
    size_t elen = dot < len ? len - dot - 1 : 0;
    if (elen > 0 && elen < sizeof ext) {
        for (i = 0; i < elen; i++) {
            char c = name[dot + 1 + i];
            ext[i] = (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c;
        }
        ext[elen] = '\0';
    } else {
        elen = 0;
    }

    if (is_folder) {
        return (elen == 3 && strcmp(ext, "app") == 0) ? ST_KIND_APPS : ST_KIND_OTHER;
    }
    if (elen > 0) {
        size_t lo = 0, hi = sizeof kExtensions / sizeof kExtensions[0];
        while (lo < hi) {
            size_t mid = (lo + hi) / 2;
            int c = strcmp(ext, kExtensions[mid].ext);
            if (c == 0) {
                return kExtensions[mid].kind;
            }
            if (c < 0) {
                hi = mid;
            } else {
                lo = mid + 1;
            }
        }
    }
    if (executable && elen == 0) {
        return ST_KIND_APPS;
    }
    return ST_KIND_OTHER;
}
