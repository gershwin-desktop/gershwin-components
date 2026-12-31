/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUAppImage.h"

/* Type 1 AppImages are ISO images with the update information in a fixed
   place of the ISO's application use area. The ISO image of an operating
   system can carry it there too. */
static const unsigned long long AUISOInformationOffset = 33651;
static const NSUInteger AUISOInformationLength = 512;

/* The first volume descriptor: its type, 1 for the primary one, and the
   identifier of ISO 9660. */
static const unsigned long long AUISODescriptorOffset = 32768;
static const char AUISODescriptor[] = "\x01" "CD001";

static const NSUInteger AUMaximumSections = 4096;

@implementation AUAppImage
{
    NSString *_updateInformation;
    NSData *_signature;
    NSData *_signingKey;
    NSMutableArray *_zeroedRanges;
}

@synthesize updateInformation = _updateInformation;
@synthesize signature = _signature;
@synthesize signingKey = _signingKey;
@synthesize zeroedRanges = _zeroedRanges;

static NSData *readAt(NSFileHandle *file, unsigned long long offset, NSUInteger length)
{
    [file seekToFileOffset:offset];
    NSData *data = [file readDataOfLength:length];
    return [data length] == length ? data : nil;
}

static unsigned long long number(const unsigned char *bytes, int size, BOOL bigEndian)
{
    unsigned long long value = 0;
    for (int i = 0; i < size; i++) {
        value = (value << 8) | bytes[bigEndian ? i : size - 1 - i];
    }
    return value;
}

/* The bytes up to the first NUL; empty sections count as absent. */
static NSData *upToNul(NSData *data)
{
    const char *bytes = [data bytes];
    NSUInteger length = strnlen(bytes, [data length]);
    return length > 0 ? [data subdataWithRange:NSMakeRange(0, length)] : nil;
}

/* The update information of an ISO image, nil when that place is empty or
   used for something else, such as a checksum: every form of update
   information has a "|" behind its first word. */
static NSString *informationInISO(NSFileHandle *file)
{
    NSData *data = readAt(file, AUISOInformationOffset, AUISOInformationLength);
    NSData *text = data != nil ? upToNul(data) : nil;
    if (text == nil) {
        return nil;
    }
    NSString *information = [[[NSString alloc] initWithData:text encoding:NSUTF8StringEncoding]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [information rangeOfString:@"|"].length > 0 ? information : nil;
}

+ (instancetype)appImageAtPath:(NSString *)path
{
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *head = file != nil ? readAt(file, 0, 16) : nil;
    const unsigned char *h = [head bytes];
    if (head == nil || memcmp(h + 8, "AI", 2) != 0 || (h[10] != 1 && h[10] != 2)) {
        AUAppImage *image = head != nil ? [self plainISOInFile:file] : nil;
        [file closeFile];
        return image;
    }

    AUAppImage *image = [[self alloc] init];
    image->_zeroedRanges = [NSMutableArray array];
    if (h[10] == 1) {
        image->_updateInformation = informationInISO(file);
    } else if (memcmp(h, "\x7f" "ELF", 4) == 0) {
        [image readSectionsOf:file is64Bit:h[4] == 2 bigEndian:h[5] == 2];
    }
    [file closeFile];
    if ([image->_updateInformation length] == 0) {
        image->_updateInformation = nil;
    }
    return image;
}

/* An ISO image without the mark of an AppImage, which begins with boot code. */
+ (instancetype)plainISOInFile:(NSFileHandle *)file
{
    NSUInteger length = sizeof(AUISODescriptor) - 1;
    NSData *descriptor = readAt(file, AUISODescriptorOffset, length);
    if (descriptor == nil || memcmp([descriptor bytes], AUISODescriptor, length) != 0) {
        return nil;
    }
    NSString *information = informationInISO(file);
    if (information == nil) {
        return nil;
    }
    AUAppImage *image = [[self alloc] init];
    image->_zeroedRanges = [NSMutableArray array];
    image->_updateInformation = information;
    return image;
}

- (void)readSectionsOf:(NSFileHandle *)file is64Bit:(BOOL)wide bigEndian:(BOOL)big
{
    NSData *header = readAt(file, 0, wide ? 64 : 52);
    if (header == nil) {
        return;
    }
    const unsigned char *e = [header bytes];
    unsigned long long tableOffset = number(e + (wide ? 0x28 : 0x20), wide ? 8 : 4, big);
    NSUInteger entrySize = number(e + (wide ? 0x3a : 0x2e), 2, big);
    NSUInteger count = number(e + (wide ? 0x3c : 0x30), 2, big);
    NSUInteger namesIndex = number(e + (wide ? 0x3e : 0x32), 2, big);
    if (entrySize < (wide ? 64 : 40) || count == 0 || count > AUMaximumSections
        || namesIndex >= count) {
        return;
    }
    NSData *table = readAt(file, tableOffset, entrySize * count);
    if (table == nil) {
        return;
    }
    const unsigned char *t = [table bytes];
    const unsigned char *names = t + namesIndex * entrySize;
    unsigned long long namesOffset = number(names + (wide ? 0x18 : 0x10), wide ? 8 : 4, big);
    unsigned long long namesSize = number(names + (wide ? 0x20 : 0x14), wide ? 8 : 4, big);
    if (namesSize > 1 << 20) {
        return;
    }
    NSData *nameData = readAt(file, namesOffset, (NSUInteger)namesSize);
    if (nameData == nil) {
        return;
    }

    for (NSUInteger i = 0; i < count; i++) {
        const unsigned char *s = t + i * entrySize;
        NSUInteger nameAt = number(s, 4, big);
        if (nameAt >= [nameData length]) {
            continue;
        }
        const char *name = (const char *)[nameData bytes] + nameAt;
        size_t nameLength = strnlen(name, [nameData length] - nameAt);
        NSString *section = [[NSString alloc] initWithBytes:name
                                                     length:nameLength
                                                   encoding:NSUTF8StringEncoding];
        BOOL isInformation = [section isEqualToString:@".upd_info"];
        BOOL isSignature = [section isEqualToString:@".sha256_sig"];
        BOOL isKey = [section isEqualToString:@".sig_key"];
        if (!isInformation && !isSignature && !isKey) {
            continue;
        }
        unsigned long long offset = number(s + (wide ? 0x18 : 0x10), wide ? 8 : 4, big);
        unsigned long long size = number(s + (wide ? 0x20 : 0x14), wide ? 8 : 4, big);
        if (size == 0 || size > 1 << 20) {
            continue;
        }
        NSData *data = readAt(file, offset, (NSUInteger)size);
        NSData *text = data != nil ? upToNul(data) : nil;
        if (isSignature || isKey) {
            [_zeroedRanges addObject:[NSValue valueWithRange:NSMakeRange((NSUInteger)offset,
                                                                        (NSUInteger)size)]];
        }
        if (text == nil) {
            continue;
        }
        if (isInformation) {
            _updateInformation = [[[NSString alloc] initWithData:text encoding:NSUTF8StringEncoding]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        } else if (isSignature) {
            _signature = text;
        } else {
            _signingKey = text;
        }
    }
}

@end
