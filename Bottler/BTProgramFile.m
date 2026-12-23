/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProgramFile.h"
#include <errno.h>
#include <fcntl.h>
#include <ctype.h>
#include <stdint.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>

NSString * const BTProgramFileErrorDomain = @"BTProgramFileErrorDomain";

enum {
    kDirectoryImport = 1,
    kDirectoryResource = 2,
    kDirectoryDelayImport = 13,
    kDirectoryCLR = 14
};

enum {
    kResourceIcon = 3,
    kResourceIconGroup = 14,
    kResourceVersion = 16,
    kResourceManifest = 24
};

/* Far above what real programs have, so that a damaged table ends soon. */
static const uint32_t kMaxLibraries = 4096;
static const uint32_t kMaxLibraryNameLength = 260;
static const uint32_t kMaxVersionStrings = 512;
static const uint32_t kMaxIconSide = 1024;
static const uint32_t kMaxIconImages = 64;
static const uint32_t kMaxManifestSize = 1024 * 1024;

typedef struct {
    const uint8_t *bytes;
    uint64_t length;
    uint64_t sections;
    uint32_t sectionCount;
    uint32_t headerSize;
    uint64_t imageBase;
    uint64_t directories;
    uint32_t directoryCount;
    BOOL is64;
    BOOL isFlat;
} BTImage;

typedef struct {
    uint64_t offset;
    uint32_t size;
} BTRange;

static BOOL InFile(const BTImage *image, uint64_t offset, uint64_t size)
{
    return offset <= image->length && size <= image->length - offset;
}

/* Callers check the range first; the check here keeps a mistake harmless. */
static uint16_t Read16(const BTImage *image, uint64_t offset)
{
    if (!InFile(image, offset, 2))
    {
        return 0;
    }
    const uint8_t *p = image->bytes + offset;
    return (uint16_t)(p[0] | (p[1] << 8));
}

static uint32_t Read32(const BTImage *image, uint64_t offset)
{
    if (!InFile(image, offset, 4))
    {
        return 0;
    }
    const uint8_t *p = image->bytes + offset;
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static uint64_t Read64(const BTImage *image, uint64_t offset)
{
    return (uint64_t)Read32(image, offset) | ((uint64_t)Read32(image, offset + 4) << 32);
}

static BOOL OffsetForAddress(const BTImage *image, uint32_t address, uint64_t *offset)
{
    for (uint32_t i = 0; i < image->sectionCount; i++)
    {
        uint64_t header = image->sections + (uint64_t)i * 40;
        uint32_t virtualSize = Read32(image, header + 8);
        uint32_t start = Read32(image, header + 12);
        uint32_t rawSize = Read32(image, header + 16);
        uint32_t raw = Read32(image, header + 20);
        if (!image->isFlat)
        {
            /* The loader reads sections from whole disk sectors, and some
               packers rely on it. */
            raw &= ~(uint32_t)0x1ff;
        }
        uint32_t size = virtualSize > rawSize ? virtualSize : rawSize;
        if (address >= start && address - start < size)
        {
            uint64_t found = (uint64_t)raw + (address - start);
            if (address - start >= rawSize || found >= image->length)
            {
                return NO;
            }
            *offset = found;
            return YES;
        }
    }
    if (address < image->headerSize && address < image->length)
    {
        *offset = address;
        return YES;
    }
    return NO;
}

static BOOL DirectoryAt(const BTImage *image, uint32_t index, uint32_t *address, uint32_t *size)
{
    if (index >= image->directoryCount)
    {
        return NO;
    }
    *address = Read32(image, image->directories + (uint64_t)index * 8);
    *size = Read32(image, image->directories + (uint64_t)index * 8 + 4);
    return *address != 0;
}

static NSString *LibraryNameAt(const BTImage *image, uint32_t address)
{
    uint64_t offset;
    if (!OffsetForAddress(image, address, &offset))
    {
        return nil;
    }
    uint32_t length = 0;
    while (length <= kMaxLibraryNameLength && InFile(image, offset + length, 1)
           && image->bytes[offset + length] != 0)
    {
        uint8_t c = image->bytes[offset + length];
        if (c < 0x20 || c == 0x7f)
        {
            return nil;
        }
        length++;
    }
    if (length == 0 || length > kMaxLibraryNameLength || !InFile(image, offset + length, 1))
    {
        return nil;
    }
    NSString *name = [[[NSString alloc] initWithBytes:image->bytes + offset
                                               length:length
                                             encoding:NSWindowsCP1252StringEncoding] autorelease];
    name = [name lowercaseString];
    if ([name rangeOfString:@"."].location == NSNotFound)
    {
        /* The loader adds the extension the same way. */
        name = [name stringByAppendingString:@".dll"];
    }
    return name;
}

static void AddOnce(NSMutableArray *list, NSMutableSet *seen, NSString *name)
{
    if (![seen containsObject:name])
    {
        [seen addObject:name];
        [list addObject:name];
    }
}

static BOOL ReadImports(const BTImage *image, NSMutableArray *names)
{
    uint32_t address;
    uint32_t size;
    if (!DirectoryAt(image, kDirectoryImport, &address, &size))
    {
        return YES;
    }
    uint64_t offset;
    if (!OffsetForAddress(image, address, &offset))
    {
        return NO;
    }
    NSMutableSet *seen = [NSMutableSet set];
    for (uint32_t i = 0; i < kMaxLibraries; i++, offset += 20)
    {
        if (!InFile(image, offset, 20))
        {
            return NO;
        }
        uint32_t lookup = Read32(image, offset);
        uint32_t nameAddress = Read32(image, offset + 12);
        uint32_t thunks = Read32(image, offset + 16);
        if (nameAddress == 0 || thunks == 0)
        {
            return YES;
        }
        NSString *name = LibraryNameAt(image, nameAddress);
        if (name == nil)
        {
            return NO;
        }
        /* An entry without any function is left out by the loader, so the
           library may be missing without harm. */
        uint64_t first;
        if (OffsetForAddress(image, lookup != 0 ? lookup : thunks, &first)
            && InFile(image, first, image->is64 ? 8 : 4)
            && (image->is64 ? Read64(image, first) : Read32(image, first)) == 0)
        {
            continue;
        }
        AddOnce(names, seen, name);
    }
    return NO;
}

/* Visual Basic keeps their file names as plain text in tables of its own. */
static void AddControls(const BTImage *image, NSMutableArray *names)
{
    NSMutableSet *seen = [NSMutableSet setWithArray:names];
    for (uint64_t end = 4; end <= image->length && [names count] < kMaxLibraries; end++)
    {
        const char *extension = (const char *)image->bytes + end - 4;
        if (extension[0] != '.' || strncasecmp(extension, ".ocx", 4) != 0
            || (end < image->length && isalnum(image->bytes[end])))
        {
            continue;
        }
        uint64_t start = end - 4;
        while (start > 0 && end - start < kMaxLibraryNameLength
               && (isalnum(image->bytes[start - 1]) || image->bytes[start - 1] == '_'))
        {
            start--;
        }
        if (start < end - 4)
        {
            NSString *name = [[[NSString alloc] initWithBytes:image->bytes + start length:(NSUInteger)(end - start)
                                                     encoding:NSASCIIStringEncoding] autorelease];
            AddOnce(names, seen, [name lowercaseString]);
        }
    }
}

static BOOL ReadDelayedImports(const BTImage *image, NSMutableArray *names)
{
    uint32_t address;
    uint32_t size;
    if (!DirectoryAt(image, kDirectoryDelayImport, &address, &size))
    {
        return YES;
    }
    uint64_t offset;
    if (!OffsetForAddress(image, address, &offset))
    {
        return NO;
    }
    NSMutableSet *seen = [NSMutableSet set];
    for (uint32_t i = 0; i < kMaxLibraries; i++, offset += 32)
    {
        if (!InFile(image, offset, 32))
        {
            return NO;
        }
        uint32_t attributes = Read32(image, offset);
        uint64_t nameAddress = Read32(image, offset + 4);
        if (nameAddress == 0)
        {
            return YES;
        }
        if ((attributes & 1) == 0)
        {
            /* Visual C++ 6 wrote full addresses instead of relative ones. */
            if (nameAddress < image->imageBase)
            {
                return NO;
            }
            nameAddress -= image->imageBase;
        }
        NSString *name = LibraryNameAt(image, (uint32_t)nameAddress);
        if (name == nil)
        {
            return NO;
        }
        AddOnce(names, seen, name);
    }
    return NO;
}

#pragma mark Resources

/* A resource sits exactly three folders deep: type, name, language.  Going
   down by level and never by recursion means a folder that contains itself
   cannot keep the reader busy. */

static BOOL ResourceRoot(const BTImage *image, uint64_t *root)
{
    uint32_t address;
    uint32_t size;
    return DirectoryAt(image, kDirectoryResource, &address, &size)
        && OffsetForAddress(image, address, root);
}

static BOOL ResourceFolder(const BTImage *image, uint64_t folder, uint32_t *named, uint32_t *total)
{
    if (!InFile(image, folder, 16))
    {
        return NO;
    }
    *named = Read16(image, folder + 12);
    *total = *named + Read16(image, folder + 14);
    return YES;
}

/* identifier < 0 takes an entry by its place, whatever its name: -1 is the
   first, -2 the second. */
static BOOL ResourceEntry(const BTImage *image, uint64_t folder, int64_t identifier, uint32_t *value)
{
    uint32_t named;
    uint32_t total;
    if (!ResourceFolder(image, folder, &named, &total))
    {
        return NO;
    }
    uint64_t place = identifier < 0 ? (uint64_t)-(identifier + 1) : named;
    if (place >= total)
    {
        return NO;
    }
    for (uint32_t i = (uint32_t)place; i < total; i++)
    {
        uint64_t entry = folder + 16 + (uint64_t)i * 8;
        if (!InFile(image, entry, 8))
        {
            return NO;
        }
        if (identifier < 0 || Read32(image, entry) == (uint32_t)identifier)
        {
            *value = Read32(image, entry + 4);
            return YES;
        }
    }
    return NO;
}

static BOOL FindResource(const BTImage *image, uint32_t type, int64_t name, BTRange *range)
{
    uint64_t root;
    uint32_t value;
    if (!ResourceRoot(image, &root))
    {
        return NO;
    }
    if (!ResourceEntry(image, root, type, &value) || (value & 0x80000000u) == 0)
    {
        return NO;
    }
    if (!ResourceEntry(image, root + (value & 0x7fffffffu), name, &value) || (value & 0x80000000u) == 0)
    {
        return NO;
    }
    uint64_t languages = root + (value & 0x7fffffffu);
    if (!ResourceEntry(image, languages, 0x409, &value)
        && !ResourceEntry(image, languages, 0, &value)
        && !ResourceEntry(image, languages, -1, &value))
    {
        return NO;
    }
    if ((value & 0x80000000u) != 0 || !InFile(image, root + value, 16))
    {
        return NO;
    }
    uint32_t size = Read32(image, root + value + 4);
    uint64_t offset;
    if (!OffsetForAddress(image, Read32(image, root + value), &offset) || !InFile(image, offset, size))
    {
        return NO;
    }
    range->offset = offset;
    range->size = size;
    return YES;
}

#pragma mark Version

typedef struct {
    uint64_t start;
    uint64_t end;
    uint64_t value;
    uint64_t valueSize;
    uint64_t children;
    NSString *key;
} BTVersionNode;

static uint64_t Aligned(uint64_t offset, uint64_t base)
{
    return base + ((offset - base + 3) & ~(uint64_t)3);
}

static NSString *WideString(const BTImage *image, uint64_t offset, uint64_t end, uint64_t *after)
{
    uint64_t at = offset;
    while (at + 2 <= end && Read16(image, at) != 0)
    {
        at += 2;
    }
    if (after != NULL)
    {
        *after = at + 2;
    }
    NSString *text = [[[NSString alloc] initWithBytes:image->bytes + offset
                                               length:(NSUInteger)(at - offset)
                                             encoding:NSUTF16LittleEndianStringEncoding] autorelease];
    return text;
}

static BOOL ReadVersionNode(const BTImage *image, uint64_t base, uint64_t offset, uint64_t limit,
                            BTVersionNode *node)
{
    if (offset + 6 > limit)
    {
        return NO;
    }
    uint32_t length = Read16(image, offset);
    if (length < 6 || offset + length > limit)
    {
        return NO;
    }
    uint32_t valueLength = Read16(image, offset + 2);
    node->start = offset;
    node->end = offset + length;
    uint64_t after;
    node->key = WideString(image, offset + 6, node->end, &after);
    if (node->key == nil)
    {
        return NO;
    }
    node->value = Aligned(after, base);
    /* Text counts in characters. */
    node->valueSize = Read16(image, offset + 4) == 1 ? (uint64_t)valueLength * 2 : valueLength;
    if (node->value > node->end)
    {
        node->value = node->end;
    }
    if (node->valueSize > node->end - node->value)
    {
        node->valueSize = node->end - node->value;
    }
    node->children = Aligned(node->value + node->valueSize, base);
    return YES;
}

static NSDictionary *ReadStringTable(const BTImage *image, uint64_t base, BTVersionNode *table)
{
    NSMutableDictionary *strings = [NSMutableDictionary dictionary];
    uint64_t at = table->children;
    BTVersionNode entry;
    for (uint32_t i = 0; i < kMaxVersionStrings
         && ReadVersionNode(image, base, at, table->end, &entry); i++)
    {
        /* Some tools store the length in bytes, so the end of the entry and
           the closing zero decide, not the length. */
        NSString *text = WideString(image, entry.value, entry.end, NULL);
        text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([text length] > 0 && [entry.key length] > 0 && [strings objectForKey:entry.key] == nil)
        {
            [strings setObject:text forKey:entry.key];
        }
        at = Aligned(entry.end, base);
    }
    return strings;
}

static NSDictionary *ReadVersion(const BTImage *image, NSString **numeric)
{
    BTRange range;
    BTVersionNode root;
    if (!FindResource(image, kResourceVersion, -1, &range)
        || !ReadVersionNode(image, range.offset, range.offset, range.offset + range.size, &root))
    {
        return [NSDictionary dictionary];
    }
    if (root.valueSize >= 52 && Read32(image, root.value) == 0xfeef04bdu)
    {
        uint32_t high = Read32(image, root.value + 8);
        uint32_t low = Read32(image, root.value + 12);
        *numeric = [NSString stringWithFormat:@"%u.%u.%u.%u",
                             high >> 16, high & 0xffff, low >> 16, low & 0xffff];
    }
    NSDictionary *chosen = nil;
    uint64_t at = root.children;
    BTVersionNode info;
    for (int i = 0; i < 8 && ReadVersionNode(image, range.offset, at, root.end, &info); i++)
    {
        if ([info.key isEqualToString:@"StringFileInfo"])
        {
            uint64_t tableAt = info.children;
            BTVersionNode table;
            for (int j = 0; j < 64 && ReadVersionNode(image, range.offset, tableAt, info.end, &table); j++)
            {
                BOOL english = [[table.key lowercaseString] hasPrefix:@"0409"];
                if (chosen == nil || english)
                {
                    NSDictionary *strings = ReadStringTable(image, range.offset, &table);
                    if ([strings count] > 0)
                    {
                        chosen = strings;
                    }
                }
                if (english && chosen != nil)
                {
                    break;
                }
                tableAt = Aligned(table.end, range.offset);
            }
        }
        at = Aligned(info.end, range.offset);
    }
    return chosen != nil ? chosen : [NSDictionary dictionary];
}

static NSString *ReadExecutionLevel(const BTImage *image)
{
    BTRange range;
    if (!FindResource(image, kResourceManifest, -1, &range) || range.size > kMaxManifestSize || range.size < 4)
    {
        return nil;
    }
    const uint8_t *p = image->bytes + range.offset;
    NSStringEncoding encoding = NSISOLatin1StringEncoding;
    if (p[0] == 0xff && p[1] == 0xfe)
    {
        encoding = NSUTF16LittleEndianStringEncoding;
    }
    NSString *text = [[[NSString alloc] initWithBytes:p length:range.size encoding:encoding] autorelease];
    NSRange element = [text rangeOfString:@"requestedExecutionLevel"];
    if (element.location == NSNotFound)
    {
        return nil;
    }
    NSRange rest = NSMakeRange(NSMaxRange(element), [text length] - NSMaxRange(element));
    NSRange close = [text rangeOfString:@">" options:0 range:rest];
    if (close.location == NSNotFound)
    {
        return nil;
    }
    NSString *attributes = [text substringWithRange:NSMakeRange(rest.location, close.location - rest.location)];
    for (NSString *level in [NSArray arrayWithObjects:@"asInvoker", @"highestAvailable",
                                     @"requireAdministrator", nil])
    {
        if ([attributes rangeOfString:level options:NSCaseInsensitiveSearch].location != NSNotFound)
        {
            return level;
        }
    }
    return nil;
}

#pragma mark Icon

static void Store32BE(uint8_t *p, uint32_t value)
{
    p[0] = (uint8_t)(value >> 24);
    p[1] = (uint8_t)(value >> 16);
    p[2] = (uint8_t)(value >> 8);
    p[3] = (uint8_t)value;
}

static uint32_t Load32BE(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static const uint8_t kPNGSignature[8] = { 0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a };

static void AppendChunk(NSMutableData *png, const char *type, const uint8_t *bytes, uint32_t length)
{
    uint8_t word[4];
    Store32BE(word, length);
    [png appendBytes:word length:4];
    [png appendBytes:type length:4];
    uLong crc = crc32(0, (const Bytef *)type, 4);
    if (length > 0)
    {
        [png appendBytes:bytes length:length];
        crc = crc32(crc, bytes, length);
    }
    Store32BE(word, (uint32_t)crc);
    [png appendBytes:word length:4];
}

/* rows holds a filter byte before each line of RGBA. */
static NSData *PNGWithRows(NSData *rows, uint32_t width, uint32_t height)
{
    uLongf packedLength = compressBound((uLong)[rows length]);
    NSMutableData *packed = [NSMutableData dataWithLength:packedLength];
    if (compress2([packed mutableBytes], &packedLength, [rows bytes], (uLong)[rows length],
                  Z_BEST_COMPRESSION) != Z_OK)
    {
        return nil;
    }
    NSMutableData *png = [NSMutableData dataWithBytes:kPNGSignature length:8];
    uint8_t header[13] = { 0 };
    Store32BE(header, width);
    Store32BE(header + 4, height);
    header[8] = 8;
    header[9] = 6;
    AppendChunk(png, "IHDR", header, 13);
    AppendChunk(png, "IDAT", [packed bytes], (uint32_t)packedLength);
    AppendChunk(png, "IEND", NULL, 0);
    return png;
}

/* Checked chunk by chunk, so that a damaged picture gives way to the next
   smaller one instead of ending up as an unreadable icon. */
static NSData *CheckedPNG(const uint8_t *p, uint32_t length)
{
    uint64_t at = 8;
    BOOL first = YES;
    while (at + 12 <= length)
    {
        uint32_t size = Load32BE(p + at);
        if (size > length - at - 12)
        {
            return nil;
        }
        uLong crc = crc32(0, p + at + 4, 4 + size);
        if ((uint32_t)crc != Load32BE(p + at + 8 + size))
        {
            return nil;
        }
        if (first)
        {
            if (memcmp(p + at + 4, "IHDR", 4) != 0 || size != 13
                || Load32BE(p + at + 8) == 0 || Load32BE(p + at + 8) > kMaxIconSide
                || Load32BE(p + at + 12) == 0 || Load32BE(p + at + 12) > kMaxIconSide)
            {
                return nil;
            }
            first = NO;
        }
        at += 12 + (uint64_t)size;
        if (memcmp(p + at - 8 - size, "IEND", 4) == 0)
        {
            return [NSData dataWithBytes:p length:(NSUInteger)at];
        }
    }
    return nil;
}

static NSData *PNGWithBitmap(const uint8_t *p, uint32_t length)
{
    BTImage bitmap;
    memset(&bitmap, 0, sizeof(bitmap));
    bitmap.bytes = p;
    bitmap.length = length;

    uint32_t headerSize = Read32(&bitmap, 0);
    if (length < 40 || headerSize < 40 || headerSize > length)
    {
        return nil;
    }
    uint32_t width = Read32(&bitmap, 4);
    /* The height counts the picture and its mask. */
    uint32_t height = Read32(&bitmap, 8) / 2;
    uint32_t bits = Read16(&bitmap, 14);
    uint32_t compression = Read32(&bitmap, 16);
    uint32_t colors = Read32(&bitmap, 32);
    if (width == 0 || height == 0 || width > kMaxIconSide || height > kMaxIconSide || compression != 0)
    {
        return nil;
    }
    if (bits != 1 && bits != 4 && bits != 8 && bits != 24 && bits != 32)
    {
        return nil;
    }
    if (bits <= 8)
    {
        if (colors == 0 || colors > (1u << bits))
        {
            colors = 1u << bits;
        }
    }
    else if (colors > 256)
    {
        return nil;
    }
    uint64_t palette = headerSize;
    uint64_t pixels = palette + (uint64_t)colors * 4;
    uint64_t stride = (((uint64_t)width * bits + 31) / 32) * 4;
    uint64_t mask = pixels + stride * height;
    uint64_t maskStride = (((uint64_t)width + 31) / 32) * 4;
    if (!InFile(&bitmap, 0, mask))
    {
        return nil;
    }
    BOOL hasMask = InFile(&bitmap, mask, maskStride * height);

    BOOL hasAlpha = NO;
    if (bits == 32)
    {
        for (uint64_t i = 0; i < (uint64_t)width * height && !hasAlpha; i++)
        {
            hasAlpha = p[pixels + i * 4 + 3] != 0;
        }
    }

    NSMutableData *rows = [NSMutableData dataWithLength:(NSUInteger)((uint64_t)width * 4 + 1) * height];
    uint8_t *out = [rows mutableBytes];
    for (uint32_t y = 0; y < height; y++)
    {
        const uint8_t *line = p + pixels + stride * (height - 1 - y);
        const uint8_t *maskLine = hasMask ? p + mask + maskStride * (height - 1 - y) : NULL;
        *out++ = 0;
        for (uint32_t x = 0; x < width; x++)
        {
            const uint8_t *color;
            uint8_t alpha = 255;
            static const uint8_t black[4] = { 0, 0, 0, 0 };
            if (bits <= 8)
            {
                uint32_t perByte = 8 / bits;
                uint32_t shift = 8 - bits * (x % perByte + 1);
                uint32_t index = (line[x / perByte] >> shift) & ((1u << bits) - 1);
                color = index < colors ? p + palette + index * 4 : black;
            }
            else
            {
                color = line + (uint64_t)x * (bits / 8);
            }
            if (hasAlpha)
            {
                alpha = color[3];
            }
            else if (maskLine != NULL && ((maskLine[x / 8] >> (7 - x % 8)) & 1) != 0)
            {
                alpha = 0;
            }
            *out++ = color[2];
            *out++ = color[1];
            *out++ = color[0];
            *out++ = alpha;
        }
    }
    return PNGWithRows(rows, width, height);
}

typedef struct {
    uint32_t side;
    uint32_t bits;
    uint64_t entry;
} BTIconImage;

static int CompareIconImages(const void *a, const void *b)
{
    const BTIconImage *left = a;
    const BTIconImage *right = b;
    if (left->side != right->side)
    {
        return left->side > right->side ? -1 : 1;
    }
    if (left->bits != right->bits)
    {
        return left->bits > right->bits ? -1 : 1;
    }
    return 0;
}

NSData *BTLargestIconPNG(const uint8_t *directory, uint64_t length, uint32_t entrySize, BTIconPictureFinder find)
{
    BTImage list;
    memset(&list, 0, sizeof(list));
    list.bytes = directory;
    list.length = length;
    if (length < 6)
    {
        return nil;
    }
    uint32_t count = Read16(&list, 4);
    if (count > (length - 6) / entrySize)
    {
        count = (uint32_t)((length - 6) / entrySize);
    }
    if (count > kMaxIconImages)
    {
        count = kMaxIconImages;
    }
    BTIconImage images[64];
    for (uint32_t i = 0; i < count; i++)
    {
        uint64_t entry = 6 + (uint64_t)i * entrySize;
        uint32_t side = directory[entry];
        uint32_t colors = directory[entry + 2];
        images[i].side = side == 0 ? 256 : side;
        images[i].bits = Read16(&list, entry + 6);
        if (images[i].bits == 0)
        {
            /* Old icons give the number of colors instead. */
            images[i].bits = colors == 2 ? 1 : (colors == 16 ? 4 : 8);
        }
        images[i].entry = entry;
    }
    qsort(images, count, sizeof(images[0]), CompareIconImages);
    for (uint32_t i = 0; i < count; i++)
    {
        const uint8_t *p = NULL;
        uint32_t size = 0;
        if (!find(directory + images[i].entry, &p, &size) || size < 8)
        {
            continue;
        }
        NSData *png = memcmp(p, kPNGSignature, 8) == 0 ? CheckedPNG(p, size) : PNGWithBitmap(p, size);
        if (png != nil)
        {
            return png;
        }
    }
    return nil;
}

static NSData *ReadIcon(const BTImage *image, int index)
{
    BTRange group;
    int64_t name = index < 0 ? -(int64_t)index : -(int64_t)index - 1;
    if (!FindResource(image, kResourceIconGroup, name, &group))
    {
        return nil;
    }
    return BTLargestIconPNG(image->bytes + group.offset, group.size, 14,
                            ^BOOL(const uint8_t *entry, const uint8_t **bytes, uint32_t *size) {
        BTRange range;
        if (!FindResource(image, kResourceIcon, entry[12] | (entry[13] << 8), &range))
        {
            return NO;
        }
        *bytes = image->bytes + range.offset;
        *size = range.size;
        return YES;
    });
}

#pragma mark Headers

static NSError *ProgramError(NSInteger code, NSString *text)
{
    return [NSError errorWithDomain:BTProgramFileErrorDomain
                               code:code
                           userInfo:[NSDictionary dictionaryWithObject:text
                                                                forKey:NSLocalizedDescriptionKey]];
}

static BOOL Fail(NSError **error, NSInteger code, NSString *text)
{
    if (error != NULL)
    {
        *error = ProgramError(code, text);
    }
    return NO;
}

static BOOL FailNotAProgram(NSError **error)
{
    return Fail(error, BTProgramFileErrorNotAProgram, NSLocalizedString(@"This is not a Windows program.", @"Error"));
}

static BOOL FailForDOS(NSError **error)
{
    return Fail(error, BTProgramFileErrorSixteenBit,
                NSLocalizedString(@"This program is for DOS, not for Windows.", @"Error"));
}

static BOOL FailDamaged(NSError **error)
{
    return Fail(error, BTProgramFileErrorDamaged,
                NSLocalizedString(@"The program file is damaged or incomplete.", @"Error"));
}

static BOOL FailReading(NSError **error, int code)
{
    return Fail(error, BTProgramFileErrorCannotRead, [NSString stringWithFormat:
        NSLocalizedString(@"The program file cannot be read: %s.", @"Error with the reason"), strerror(code)]);
}

static BOOL OpenImage(BTImage *image, const uint8_t *bytes, uint64_t length, uint64_t *fileHeader,
                      NSError **error)
{
    memset(image, 0, sizeof(*image));
    image->bytes = bytes;
    image->length = length;
    if (length < 2 || bytes[0] != 'M' || bytes[1] != 'Z')
    {
        return FailNotAProgram(error);
    }
    uint64_t header = Read32(image, 0x3c);
    if (length < 0x40 || !InFile(image, header, 4))
    {
        return FailForDOS(error);
    }
    const uint8_t *signature = bytes + header;
    if (memcmp(signature, "PE\0\0", 4) != 0)
    {
        if (signature[0] == 'N' && signature[1] == 'E')
        {
            return Fail(error, BTProgramFileErrorSixteenBit,
                        NSLocalizedString(@"This program is for 16-bit Windows, which cannot be used here.", @"Error"));
        }
        return FailForDOS(error);
    }
    uint64_t optional = header + 24;
    uint32_t optionalSize = Read16(image, header + 20);
    if (!InFile(image, header, 24) || !InFile(image, optional, optionalSize) || optionalSize < 2)
    {
        return FailDamaged(error);
    }
    uint32_t magic = Read16(image, optional);
    if (magic != 0x10b && magic != 0x20b)
    {
        return FailDamaged(error);
    }
    image->is64 = magic == 0x20b;
    uint32_t fixedSize = image->is64 ? 112 : 96;
    if (optionalSize < fixedSize)
    {
        return FailDamaged(error);
    }
    image->imageBase = image->is64 ? Read64(image, optional + 24) : Read32(image, optional + 28);
    /* Below one page the file is mapped as it is. */
    image->isFlat = Read32(image, optional + 32) < 0x1000;
    image->headerSize = Read32(image, optional + 60);
    image->directories = optional + fixedSize;
    image->directoryCount = Read32(image, optional + fixedSize - 4);
    if (image->directoryCount > (optionalSize - fixedSize) / 8)
    {
        image->directoryCount = (optionalSize - fixedSize) / 8;
    }
    image->sections = optional + optionalSize;
    image->sectionCount = Read16(image, header + 6);
    if (image->sectionCount > 96 || !InFile(image, image->sections, (uint64_t)image->sectionCount * 40))
    {
        /* 96 is the most the Windows loader accepts. */
        return FailDamaged(error);
    }
    *fileHeader = header;
    return YES;
}

NSString *BTArchitectureName(BTArchitecture architecture)
{
    switch (architecture)
    {
        case BTArchitectureX86:
            return @"x86";
        case BTArchitectureX86_64:
            return @"x86_64";
        case BTArchitectureARM64:
            return @"arm64";
        case BTArchitectureUnknown:
            break;
    }
    return @"unknown";
}

@implementation BTProgramFile

@synthesize path = _path;
@synthesize architecture = _architecture;
@synthesize kind = _kind;
@synthesize importedNames = _importedNames;
@synthesize delayedNames = _delayedNames;
@synthesize isDotNet = _isDotNet;
@synthesize isILOnly = _isILOnly;
@synthesize requires32Bit = _requires32Bit;
@synthesize prefers32Bit = _prefers32Bit;
@synthesize runtimeVersion = _runtimeVersion;
@synthesize versionStrings = _versionStrings;
@synthesize numericFileVersion = _numericFileVersion;
@synthesize executionLevel = _executionLevel;
@synthesize isDamaged = _isDamaged;

- (void)readRuntime:(const BTImage *)image
{
    uint32_t address;
    uint32_t size;
    if (!DirectoryAt(image, kDirectoryCLR, &address, &size))
    {
        return;
    }
    _isDotNet = YES;
    uint64_t offset;
    if (!OffsetForAddress(image, address, &offset) || !InFile(image, offset, 72))
    {
        _isDamaged = YES;
        return;
    }
    uint32_t flags = Read32(image, offset + 16);
    _isILOnly = (flags & 0x1) != 0;
    _requires32Bit = (flags & 0x2) != 0;
    _prefers32Bit = (flags & 0x20000) != 0;

    uint64_t metadata;
    if (!OffsetForAddress(image, Read32(image, offset + 8), &metadata) || !InFile(image, metadata, 16)
        || memcmp(image->bytes + metadata, "BSJB", 4) != 0)
    {
        _isDamaged = YES;
        return;
    }
    uint32_t length = Read32(image, metadata + 12);
    if (length > 255 || !InFile(image, metadata + 16, length))
    {
        _isDamaged = YES;
        return;
    }
    const char *text = (const char *)image->bytes + metadata + 16;
    _runtimeVersion = [[NSString alloc] initWithBytes:text
                                               length:strnlen(text, length)
                                             encoding:NSISOLatin1StringEncoding];
}

- (BOOL)readBytes:(const uint8_t *)bytes length:(uint64_t)length error:(NSError **)error
{
    BTImage image;
    uint64_t header;
    if (!OpenImage(&image, bytes, length, &header, error))
    {
        return NO;
    }
    switch (Read16(&image, header + 4))
    {
        case 0x14c:
            _architecture = BTArchitectureX86;
            break;
        case 0x8664:
            _architecture = BTArchitectureX86_64;
            break;
        case 0xaa64:
            _architecture = BTArchitectureARM64;
            break;
        default:
            _architecture = BTArchitectureUnknown;
            break;
    }
    uint32_t characteristics = Read16(&image, header + 22);
    uint32_t subsystem = Read16(&image, header + 24 + 68);
    if (subsystem == 1)
    {
        _kind = BTProgramKindDriver;
    }
    else if ((characteristics & 0x2000) != 0)
    {
        _kind = BTProgramKindLibrary;
    }
    else if (subsystem == 2)
    {
        _kind = BTProgramKindWindowed;
    }
    else if (subsystem == 3)
    {
        _kind = BTProgramKindConsole;
    }

    NSMutableArray *names = [NSMutableArray array];
    if (!ReadImports(&image, names))
    {
        _isDamaged = YES;
    }
    if ([names containsObject:@"msvbvm60.dll"] || [names containsObject:@"msvbvm50.dll"])
    {
        AddControls(&image, names);
    }
    _importedNames = [names copy];
    names = [NSMutableArray array];
    if (!ReadDelayedImports(&image, names))
    {
        _isDamaged = YES;
    }
    _delayedNames = [names copy];

    [self readRuntime:&image];
    NSString *numeric = nil;
    _versionStrings = [ReadVersion(&image, &numeric) copy];
    _numericFileVersion = [numeric copy];
    _executionLevel = [ReadExecutionLevel(&image) copy];
    return YES;
}

/* Runs the block with the bytes of the file, mapped for that time only, so
   that a folder of large programs never has more than one open. */
static BOOL WithMappedFile(NSString *path, NSError **error, BOOL (^body)(const uint8_t *, uint64_t))
{
    int fd = open([path fileSystemRepresentation], O_RDONLY | O_CLOEXEC | O_NONBLOCK);
    struct stat info;
    if (fd < 0 || fstat(fd, &info) != 0)
    {
        int openError = errno;
        if (fd >= 0)
        {
            close(fd);
        }
        return FailReading(error, openError);
    }
    if (!S_ISREG(info.st_mode) || info.st_size == 0)
    {
        close(fd);
        return FailNotAProgram(error);
    }
    size_t length = (size_t)info.st_size;
    void *bytes = mmap(NULL, length, PROT_READ, MAP_PRIVATE, fd, 0);
    int mapError = errno;
    close(fd);
    if (bytes == MAP_FAILED)
    {
        return FailReading(error, mapError);
    }
    BOOL result = body(bytes, length);
    munmap(bytes, length);
    return result;
}

+ (instancetype)programFileWithPath:(NSString *)path error:(NSError **)error
{
    BTProgramFile *file = [[[self alloc] init] autorelease];
    file->_path = [path copy];
    BOOL ok = WithMappedFile(path, error, ^BOOL(const uint8_t *bytes, uint64_t length) {
        return [file readBytes:bytes length:length error:error];
    });
    return ok ? file : nil;
}

+ (instancetype)programFileWithData:(NSData *)data error:(NSError **)error
{
    BTProgramFile *file = [[[self alloc] init] autorelease];
    file->_data = [data copy];
    return [file readBytes:[data bytes] length:[data length] error:error] ? file : nil;
}

- (void)dealloc
{
    [_path release];
    [_data release];
    [_importedNames release];
    [_delayedNames release];
    [_versionStrings release];
    [_numericFileVersion release];
    [_executionLevel release];
    [_runtimeVersion release];
    [super dealloc];
}

- (NSString *)productName
{
    return [_versionStrings objectForKey:@"ProductName"];
}

- (NSString *)fileDescription
{
    return [_versionStrings objectForKey:@"FileDescription"];
}

- (NSString *)companyName
{
    return [_versionStrings objectForKey:@"CompanyName"];
}

- (NSString *)productVersion
{
    return [_versionStrings objectForKey:@"ProductVersion"];
}

- (NSString *)fileVersion
{
    return [_versionStrings objectForKey:@"FileVersion"];
}

- (NSData *)iconPNGData
{
    return [self iconPNGDataAtIndex:0];
}

- (NSData *)iconPNGDataAtIndex:(int)index
{
    __block NSData *png = nil;
    BOOL (^read)(const uint8_t *, uint64_t) = ^BOOL(const uint8_t *bytes, uint64_t length) {
        BTImage image;
        uint64_t header;
        if (OpenImage(&image, bytes, length, &header, NULL))
        {
            png = ReadIcon(&image, index);
        }
        return png != nil;
    };
    if (_data != nil)
    {
        read([_data bytes], [_data length]);
    }
    else
    {
        WithMappedFile(_path, NULL, read);
    }
    return png;
}

@end
