/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLImageInfo.h"
#include <math.h>
#include <string.h>

// The headers and the EXIF block of a JPEG come first; a frame header
// later than this is not looked for, and the size is found by decoding
static const NSUInteger kHeadLength = 512 * 1024;

// EXIF tags read
enum {
    kTagImageWidth = 0x0100,
    kTagImageLength = 0x0101,
    kTagMake = 0x010F,
    kTagModel = 0x0110,
    kTagOrientation = 0x0112,
    kTagDateTime = 0x0132,
    kTagExposureTime = 0x829A,
    kTagFNumber = 0x829D,
    kTagExifIFD = 0x8769,
    kTagISO = 0x8827,
    kTagDateTimeOriginal = 0x9003,
    kTagFocalLength = 0x920A,
    kTagPixelXDimension = 0xA002,
    kTagPixelYDimension = 0xA003
};

/// A TIFF structure: EXIF blocks and TIFF files share it.
typedef struct {
    const uint8_t *bytes;
    NSUInteger length;
    BOOL bigEndian;
} PLTiff;

static BOOL tiffRead(const PLTiff *t, NSUInteger at, NSUInteger size, uint32_t *value)
{
    if (at + size > t->length || at + size < at) {
        return NO;
    }
    uint32_t v = 0;
    NSUInteger i;
    for (i = 0; i < size; i++) {
        uint32_t byte = t->bytes[at + i];
        v |= t->bigEndian ? byte << (8 * (size - 1 - i)) : byte << (8 * i);
    }
    *value = v;
    return YES;
}

static uint32_t tiffInt(const PLTiff *t, NSUInteger at, NSUInteger size)
{
    uint32_t v = 0;
    return tiffRead(t, at, size, &v) ? v : 0;
}

/// The size of one value of a TIFF type, 0 for types not read.
static NSUInteger typeSize(uint32_t type)
{
    switch (type) {
    case 1: case 2: case 6: case 7:
        return 1;
    case 3: case 8:
        return 2;
    case 4: case 9:
        return 4;
    case 5: case 10:
        return 8;
    default:
        return 0;
    }
}

/// Where the value of the entry at ENTRY lies: inside it when it fits
/// in four bytes, else at the offset it holds.
static NSUInteger valueOffset(const PLTiff *t, NSUInteger entry, uint32_t type, uint32_t count)
{
    NSUInteger size = typeSize(type) * count;
    return size <= 4 ? entry + 8 : tiffInt(t, entry + 8, 4);
}

static NSString *tiffString(const PLTiff *t, NSUInteger entry, uint32_t count)
{
    NSUInteger at = valueOffset(t, entry, 2, count);
    if (count == 0 || at + count > t->length || at + count < at) {
        return nil;
    }
    NSUInteger n = count;
    while (n > 0 && (t->bytes[at + n - 1] == 0 || t->bytes[at + n - 1] == ' ')) {
        n--;
    }
    NSString *s = [[NSString alloc] initWithBytes:t->bytes + at length:n encoding:NSUTF8StringEncoding];
    if (s == nil) {
        s = [[NSString alloc] initWithBytes:t->bytes + at length:n encoding:NSISOLatin1StringEncoding];
    }
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [s length] > 0 ? s : nil;
}

static double tiffNumber(const PLTiff *t, NSUInteger entry, uint32_t type, uint32_t count)
{
    NSUInteger at = valueOffset(t, entry, type, count);
    switch (type) {
    case 3:
        return tiffInt(t, at, 2);
    case 4:
        return tiffInt(t, at, 4);
    case 5: {
        uint32_t num = tiffInt(t, at, 4);
        uint32_t den = tiffInt(t, at + 4, 4);
        return den == 0 ? 0 : (double)num / den;
    }
    case 10: {
        int32_t num = (int32_t)tiffInt(t, at, 4);
        int32_t den = (int32_t)tiffInt(t, at + 4, 4);
        return den == 0 ? 0 : (double)num / den;
    }
    default:
        return 0;
    }
}

NSDate *PLDateFromEXIFString(NSString *string)
{
    int year, month, day, hour, minute, second;
    if (string == nil || sscanf([string UTF8String], "%d:%d:%d %d:%d:%d",
                                &year, &month, &day, &hour, &minute, &second) != 6) {
        return nil;
    }
    // Cameras that never had their clock set write zeros
    if (year < 1800 || month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59
        || second > 60) {
        return nil;
    }
    NSDateComponents *c = [[NSDateComponents alloc] init];
    [c setYear:year];
    [c setMonth:month];
    [c setDay:day];
    [c setHour:hour];
    [c setMinute:minute];
    [c setSecond:second];
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
    [calendar setTimeZone:[NSTimeZone defaultTimeZone]];
    return [calendar dateFromComponents:c];
}

@implementation PLImageInfo

- (instancetype)init
{
    self = [super init];
    if (self) {
        _orientation = 1;
    }
    return self;
}

- (void)readIFD:(const PLTiff *)t at:(NSUInteger)ifd depth:(int)depth dates:(NSMutableDictionary *)dates
{
    // A loop of IFDs pointing at each other ends here
    if (depth > 3 || ifd == 0 || ifd + 2 > t->length) {
        return;
    }
    uint32_t n = tiffInt(t, ifd, 2);
    uint32_t i;
    for (i = 0; i < n; i++) {
        NSUInteger e = ifd + 2 + 12 * i;
        if (e + 12 > t->length) {
            return;
        }
        uint32_t tag = tiffInt(t, e, 2);
        uint32_t type = tiffInt(t, e + 2, 2);
        uint32_t count = tiffInt(t, e + 4, 4);
        switch (tag) {
        case kTagImageWidth:
        case kTagPixelXDimension:
            if (_pixelWidth == 0 || tag == kTagImageWidth) {
                _pixelWidth = (NSUInteger)tiffNumber(t, e, type, 1);
            }
            break;
        case kTagImageLength:
        case kTagPixelYDimension:
            if (_pixelHeight == 0 || tag == kTagImageLength) {
                _pixelHeight = (NSUInteger)tiffNumber(t, e, type, 1);
            }
            break;
        case kTagMake:
            _cameraMake = tiffString(t, e, count);
            break;
        case kTagModel:
            _cameraModel = tiffString(t, e, count);
            break;
        case kTagOrientation: {
            NSInteger o = (NSInteger)tiffNumber(t, e, type, 1);
            _orientation = (o >= 1 && o <= 8) ? o : 1;
            break;
        }
        case kTagDateTime:
        case kTagDateTimeOriginal: {
            NSString *s = tiffString(t, e, count);
            if (s) {
                dates[@(tag)] = s;
            }
            break;
        }
        case kTagExposureTime:
            _exposureTime = tiffNumber(t, e, type, 1);
            break;
        case kTagFNumber:
            _fNumber = tiffNumber(t, e, type, 1);
            break;
        case kTagISO:
            _iso = (NSInteger)tiffNumber(t, e, type, 1);
            break;
        case kTagFocalLength:
            _focalLength = tiffNumber(t, e, type, 1);
            break;
        case kTagExifIFD:
            [self readIFD:t at:tiffInt(t, e + 8, 4) depth:depth + 1 dates:dates];
            break;
        default:
            break;
        }
    }
}

- (void)readTIFF:(const uint8_t *)bytes length:(NSUInteger)length
{
    if (length < 8) {
        return;
    }
    PLTiff t = {bytes, length, bytes[0] == 'M'};
    if (!((bytes[0] == 'I' && bytes[1] == 'I') || (bytes[0] == 'M' && bytes[1] == 'M'))
        || tiffInt(&t, 2, 2) != 42) {
        return;
    }
    NSMutableDictionary *dates = [NSMutableDictionary dictionary];
    [self readIFD:&t at:tiffInt(&t, 4, 4) depth:0 dates:dates];
    // When it was taken, rather than when it was last changed
    NSString *date = dates[@(kTagDateTimeOriginal)] ?: dates[@(kTagDateTime)];
    _dateTaken = PLDateFromEXIFString(date) ?: PLDateFromEXIFString(dates[@(kTagDateTime)]);
}

- (void)readJPEG:(const uint8_t *)b length:(NSUInteger)len
{
    NSUInteger at = 2;
    NSUInteger exifWidth = 0, exifHeight = 0;
    BOOL frame = NO;
    while (at + 4 <= len) {
        if (b[at] != 0xFF) {
            return;
        }
        uint8_t marker = b[at + 1];
        // Fill bytes before a marker
        if (marker == 0xFF) {
            at++;
            continue;
        }
        // Markers without a length
        if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
            at += 2;
            continue;
        }
        // The picture data starts: no more headers
        if (marker == 0xDA || marker == 0xD9) {
            break;
        }
        NSUInteger segment = ((NSUInteger)b[at + 2] << 8) | b[at + 3];
        if (segment < 2) {
            return;
        }
        const uint8_t *body = b + at + 4;
        NSUInteger bodyLength = MIN(segment - 2, len - (at + 4));
        if (marker == 0xE1 && bodyLength >= 14 && memcmp(body, "Exif\0\0", 6) == 0) {
            NSUInteger w = _pixelWidth, h = _pixelHeight;
            [self readTIFF:body + 6 length:bodyLength - 6];
            exifWidth = _pixelWidth;
            exifHeight = _pixelHeight;
            _pixelWidth = w;
            _pixelHeight = h;
        }
        // Start of frame: every SOFn but DHT, JPG and DAC
        if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC
            && bodyLength >= 5) {
            _pixelHeight = ((NSUInteger)body[1] << 8) | body[2];
            _pixelWidth = ((NSUInteger)body[3] << 8) | body[4];
            frame = YES;
        }
        at += 2 + segment;
    }
    // The frame says what is stored; EXIF only when the frame was not read
    if (!frame) {
        _pixelWidth = exifWidth;
        _pixelHeight = exifHeight;
    }
}

+ (instancetype)infoWithData:(NSData *)data
{
    PLImageInfo *info = [[self alloc] init];
    const uint8_t *b = [data bytes];
    NSUInteger len = [data length];
    if (len >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
        info.format = @"JPEG";
        [info readJPEG:b length:len];
    } else if (len >= 24 && memcmp(b, "\x89PNG\r\n\x1a\n", 8) == 0) {
        info.format = @"PNG";
        if (memcmp(b + 12, "IHDR", 4) == 0) {
            info.pixelWidth = ((NSUInteger)b[16] << 24) | ((NSUInteger)b[17] << 16) | ((NSUInteger)b[18] << 8) | b[19];
            info.pixelHeight = ((NSUInteger)b[20] << 24) | ((NSUInteger)b[21] << 16) | ((NSUInteger)b[22] << 8) | b[23];
        }
    } else if (len >= 10 && (memcmp(b, "GIF87a", 6) == 0 || memcmp(b, "GIF89a", 6) == 0)) {
        info.format = @"GIF";
        info.pixelWidth = b[6] | ((NSUInteger)b[7] << 8);
        info.pixelHeight = b[8] | ((NSUInteger)b[9] << 8);
    } else if (len >= 8 && ((b[0] == 'I' && b[1] == 'I' && b[2] == 42 && b[3] == 0)
                            || (b[0] == 'M' && b[1] == 'M' && b[2] == 0 && b[3] == 42))) {
        info.format = @"TIFF";
        [info readTIFF:b length:len];
    }
    return info;
}

+ (instancetype)infoWithContentsOfFile:(NSString *)path
{
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    if (file == nil) {
        return nil;
    }
    NSData *head = [file readDataOfLength:kHeadLength];
    [file closeFile];
    return [self infoWithData:head];
}

- (NSUInteger)uprightWidth
{
    return _orientation >= 5 ? _pixelHeight : _pixelWidth;
}

- (NSUInteger)uprightHeight
{
    return _orientation >= 5 ? _pixelWidth : _pixelHeight;
}

- (NSString *)cameraName
{
    if ([_cameraModel length] == 0) {
        return _cameraMake;
    }
    if ([_cameraMake length] == 0) {
        return _cameraModel;
    }
    // Many cameras repeat the maker in the model's name
    NSString *firstWord = [[_cameraMake componentsSeparatedByString:@" "] firstObject];
    if ([[_cameraModel lowercaseString] hasPrefix:[firstWord lowercaseString]]) {
        return _cameraModel;
    }
    return [NSString stringWithFormat:@"%@ %@", _cameraMake, _cameraModel];
}

- (NSString *)exposureSummary
{
    NSMutableArray *parts = [NSMutableArray array];
    if (_exposureTime > 0) {
        if (_exposureTime < 0.5) {
            [parts addObject:[NSString stringWithFormat:@"1/%.0f s", 1.0 / _exposureTime]];
        } else {
            [parts addObject:[NSString stringWithFormat:@"%g s", round(_exposureTime * 10) / 10]];
        }
    }
    if (_fNumber > 0) {
        [parts addObject:[NSString stringWithFormat:@"f/%g", round(_fNumber * 10) / 10]];
    }
    if (_iso > 0) {
        [parts addObject:[NSString stringWithFormat:@"ISO %ld", (long)_iso]];
    }
    if (_focalLength > 0) {
        [parts addObject:[NSString stringWithFormat:@"%g mm", round(_focalLength * 10) / 10]];
    }
    return [parts count] > 0 ? [parts componentsJoinedByString:@", "] : nil;
}

@end
