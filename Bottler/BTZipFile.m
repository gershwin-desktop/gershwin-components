/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTZipFile.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>

NSString * const BTZipFileErrorDomain = @"io.github.gershwin-desktop.Bottler.ZipFile";

static const uint64_t maximumDirectory = 64 * 1024 * 1024;
/* More than any program, less than what a few packed zeros can claim. */
static const uint64_t maximumSize = 32LL * 1024 * 1024 * 1024;

static BOOL fail(NSError **error, BTZipFileError code, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTZipFileErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

static BOOL failDamaged(NSError **error)
{
    return fail(error, BTZipFileErrorFormat,
        NSLocalizedString(@"The zip file is damaged or has an unknown form.", @"Error"));
}

static BOOL failWriting(NSError **error, NSString *path)
{
    return fail(error, BTZipFileErrorCannotWrite, [NSString stringWithFormat:
        NSLocalizedString(@"\"%@\" cannot be written: %s.", @"Error with a path and the reason"), path, strerror(errno)]);
}

static uint32_t little16(const unsigned char *bytes)
{
    return (uint32_t)bytes[0] | (uint32_t)bytes[1] << 8;
}

static uint32_t little32(const unsigned char *bytes)
{
    return little16(bytes) | little16(bytes + 2) << 16;
}

static uint64_t little64(const unsigned char *bytes)
{
    return little32(bytes) | (uint64_t)little32(bytes + 4) << 32;
}

static BOOL readAt(int file, void *buffer, size_t length, uint64_t offset)
{
    size_t done = 0;
    while (done < length) {
        ssize_t count = pread(file, (char *)buffer + done, length - done, (off_t)(offset + done));
        if (count <= 0) {
            return NO;
        }
        done += (size_t)count;
    }
    return YES;
}

@interface BTZipEntry : NSObject
{
    @public
    NSString *_name;
    uint32_t _method;
    uint32_t _checksum;
    uint64_t _packed;
    uint64_t _size;
    uint64_t _header;
}
@end

@implementation BTZipEntry

- (void)dealloc
{
    [_name release];
    [super dealloc];
}

@end

/* Some Windows programs write their own separator. */
static NSString *nameOfEntry(const unsigned char *bytes, size_t length)
{
    NSData *data = [NSData dataWithBytes:bytes length:length];
    NSString *name = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (name == nil) {
        name = [[[NSString alloc] initWithData:data encoding:NSWindowsCP1252StringEncoding] autorelease];
    }
    return [name stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
}

/* A place below the folder, by names that Windows allows. */
static BOOL isSafe(NSString *name)
{
    if ([name length] == 0 || [name rangeOfString:@":"].length > 0
        || [name rangeOfCharacterFromSet:[NSCharacterSet controlCharacterSet]].length > 0) {
        return NO;
    }
    for (NSString *part in [name componentsSeparatedByString:@"/"]) {
        if ([part length] == 0 || [part isEqual:@"."] || [part isEqual:@".."]) {
            return NO;
        }
    }
    return YES;
}

@implementation BTZipFile

+ (BOOL)isZipFileAtPath:(NSString *)path
{
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    return [[file readDataOfLength:4] isEqual:[NSData dataWithBytes:"PK\003\004" length:4]];
}

+ (instancetype)zipFileWithPath:(NSString *)path error:(NSError **)error
{
    BTZipFile *zip = [[[self alloc] init] autorelease];
    struct stat info;
    zip->_file = open([path fileSystemRepresentation], O_RDONLY | O_CLOEXEC);
    if (zip->_file < 0 || fstat(zip->_file, &info) != 0) {
        fail(error, BTZipFileErrorCannotRead, [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" cannot be read: %s.", @"Error with a path and the reason"), path, strerror(errno)]);
        return nil;
    }
    zip->_fileSize = info.st_size;
    return [zip readDirectoryWithError:error] ? zip : nil;
}

- (id)init
{
    self = [super init];
    if (self != nil) {
        _file = -1;
    }
    return self;
}

- (void)dealloc
{
    if (_file >= 0) {
        close(_file);
    }
    [_entries release];
    [super dealloc];
}

- (BOOL)findDirectory:(uint64_t *)start length:(uint64_t *)length count:(uint64_t *)count
{
    unsigned char tail[22 + 65535];
    uint64_t fileSize = (uint64_t)_fileSize;
    size_t tailSize = fileSize < sizeof(tail) ? (size_t)fileSize : sizeof(tail);
    if (tailSize < 22 || !readAt(_file, tail, tailSize, fileSize - tailSize)) {
        return NO;
    }
    size_t end = tailSize - 22;
    while (little32(tail + end) != 0x06054b50) {
        if (end == 0) {
            return NO;
        }
        end--;
    }
    *count = little16(tail + end + 10);
    *length = little32(tail + end + 12);
    *start = little32(tail + end + 16);
    if (*start == 0xffffffff || *length == 0xffffffff || *count == 0xffff) {
        /* The form for large files, which Windows packaging tools always write. */
        unsigned char record[56];
        if (end < 20 || little32(tail + end - 20) != 0x07064b50) {
            return NO;
        }
        uint64_t at = little64(tail + end - 20 + 8);
        if (at > fileSize || !readAt(_file, record, sizeof(record), at) || little32(record) != 0x06064b50) {
            return NO;
        }
        *count = little64(record + 32);
        *length = little64(record + 40);
        *start = little64(record + 48);
    }
    return *length <= maximumDirectory && *length <= fileSize && *start <= fileSize - *length;
}

/* Sizes and place that do not fit in 32 bits are in an extra field. */
static void readLargeNumbers(BTZipEntry *entry, const unsigned char *extra, size_t length)
{
    uint64_t *values[3] = { &entry->_size, &entry->_packed, &entry->_header };
    size_t at = 0;
    while (length - at >= 4) {
        size_t field = little16(extra + at + 2);
        if (field > length - at - 4) {
            return;
        }
        size_t used = 0;
        for (int i = 0; i < 3 && little16(extra + at) == 1; i++) {
            if (*values[i] == 0xffffffff && used + 8 <= field) {
                *values[i] = little64(extra + at + 4 + used);
                used += 8;
            }
        }
        at += 4 + field;
    }
}

- (BOOL)readDirectoryWithError:(NSError **)error
{
    uint64_t start = 0;
    uint64_t length = 0;
    uint64_t count = 0;
    if (![self findDirectory:&start length:&length count:&count]) {
        return failDamaged(error);
    }
    NSMutableData *directory = [NSMutableData dataWithLength:(NSUInteger)length];
    if (!readAt(_file, [directory mutableBytes], (size_t)length, start)) {
        return failDamaged(error);
    }
    NSMutableArray *entries = [NSMutableArray array];
    const unsigned char *bytes = [directory bytes];
    uint64_t at = 0;
    uint64_t whole = 0;
    for (uint64_t i = 0; i < count; i++) {
        const unsigned char *record = bytes + at;
        if (length - at < 46 || little32(record) != 0x02014b50) {
            return failDamaged(error);
        }
        size_t nameLength = little16(record + 28);
        size_t extraLength = little16(record + 30);
        size_t recordLength = 46 + nameLength + extraLength + little16(record + 32);
        if (recordLength > length - at) {
            return failDamaged(error);
        }
        at += recordLength;
        NSString *name = nameOfEntry(record + 46, nameLength);
        if ([name hasSuffix:@"/"]) {
            continue;
        }
        BTZipEntry *entry = [[[BTZipEntry alloc] init] autorelease];
        entry->_name = [name copy];
        entry->_method = (little16(record + 8) & 1) != 0 ? UINT32_MAX : little16(record + 10);
        entry->_checksum = little32(record + 16);
        entry->_packed = little32(record + 20);
        entry->_size = little32(record + 24);
        entry->_header = little32(record + 42);
        readLargeNumbers(entry, record + 46 + nameLength, extraLength);
        if (!isSafe(name) || entry->_size > maximumSize || entry->_packed > (uint64_t)_fileSize
            || entry->_header > (uint64_t)_fileSize || (whole += entry->_size) > maximumSize) {
            return failDamaged(error);
        }
        [entries addObject:entry];
    }
    _entries = [entries copy];
    return YES;
}

- (NSArray *)names
{
    NSMutableArray *names = [NSMutableArray array];
    for (BTZipEntry *entry in _entries) {
        [names addObject:entry->_name];
    }
    return names;
}

- (long long)unpackedSize
{
    uint64_t size = 0;
    for (BTZipEntry *entry in _entries) {
        size += entry->_size;
    }
    return (long long)size;
}

static BOOL writeAll(int target, const unsigned char *bytes, size_t length)
{
    while (length > 0) {
        ssize_t count = write(target, bytes, length);
        if (count <= 0) {
            return NO;
        }
        bytes += count;
        length -= (size_t)count;
    }
    return YES;
}

/* NO when the data is damaged; *written tells whether writing failed instead. */
- (BOOL)unpackEntry:(BTZipEntry *)entry into:(int)target written:(BOOL *)written
{
    unsigned char local[30];
    *written = YES;
    if ((entry->_method != 0 && entry->_method != 8) || !readAt(_file, local, sizeof(local), entry->_header)
        || little32(local) != 0x04034b50) {
        return NO;
    }
    uint64_t start = entry->_header + 30 + little16(local + 26) + little16(local + 28);
    unsigned char in[65536];
    unsigned char out[65536];
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) {
        return NO;
    }
    uLong sum = crc32(0, NULL, 0);
    uint64_t size = 0;
    uint64_t done = 0;
    int status = entry->_method == 0 ? Z_STREAM_END : Z_OK;
    BOOL ok = YES;
    while (ok && done < entry->_packed && (entry->_method == 0 || status != Z_STREAM_END)) {
        size_t part = (size_t)MIN((uint64_t)sizeof(in), entry->_packed - done);
        ok = readAt(_file, in, part, start + done);
        done += part;
        stream.next_in = in;
        stream.avail_in = (uInt)part;
        do {
            const unsigned char *result = in;
            size_t count = part;
            if (ok && entry->_method == 8) {
                stream.next_out = out;
                stream.avail_out = sizeof(out);
                status = inflate(&stream, Z_NO_FLUSH);
                ok = status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR;
                result = out;
                count = sizeof(out) - stream.avail_out;
            }
            size += count;
            ok = ok && size <= entry->_size;
            if (ok && !writeAll(target, result, count)) {
                *written = NO;
                ok = NO;
            }
            sum = crc32(sum, result, (uInt)count);
        } while (ok && entry->_method == 8 && status != Z_STREAM_END && stream.avail_out == 0);
    }
    inflateEnd(&stream);
    return ok && size == entry->_size && sum == entry->_checksum && status == Z_STREAM_END;
}

- (BOOL)extractEntry:(BTZipEntry *)entry toPath:(NSString *)path error:(NSError **)error
{
    const char *name = [path fileSystemRepresentation];
    /* Two names that differ only in case or separator would be one file. */
    int target = open(name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0644);
    if (target < 0) {
        return failWriting(error, path);
    }
    BOOL written = YES;
    BOOL ok = [self unpackEntry:entry into:target written:&written];
    if ((ok && close(target) != 0) || !written) {
        failWriting(error, path);
        unlink(name);
        return NO;
    }
    if (!ok) {
        close(target);
        unlink(name);
        return failDamaged(error);
    }
    return YES;
}

- (BOOL)extractName:(NSString *)name toPath:(NSString *)path error:(NSError **)error
{
    for (BTZipEntry *entry in _entries) {
        if ([entry->_name isEqual:name]) {
            /* Whoever reads path meanwhile keeps the old file. */
            NSString *temporary = [path stringByAppendingString:@".new"];
            unlink([temporary fileSystemRepresentation]);
            if (![self extractEntry:entry toPath:temporary error:error]) {
                return NO;
            }
            if (rename([temporary fileSystemRepresentation], [path fileSystemRepresentation]) != 0) {
                failWriting(error, path);
                unlink([temporary fileSystemRepresentation]);
                return NO;
            }
            return YES;
        }
    }
    return failDamaged(error);
}

- (BOOL)extractToFolder:(NSString *)folder error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    if (mkdir([folder fileSystemRepresentation], 0755) != 0) {
        return failWriting(error, folder);
    }
    for (BTZipEntry *entry in _entries) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSError *problem = nil;
        NSString *path = [folder stringByAppendingPathComponent:entry->_name];
        BOOL ok = [fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                withIntermediateDirectories:YES attributes:nil error:&problem]
            && [self extractEntry:entry toPath:path error:&problem];
        [problem retain];
        [pool release];
        [problem autorelease];
        if (!ok) {
            if (error != NULL) {
                *error = problem;
            }
            return NO;
        }
    }
    return YES;
}

@end
