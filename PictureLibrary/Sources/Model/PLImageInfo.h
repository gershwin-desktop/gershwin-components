/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLImageInfo_h
#define PLImageInfo_h

#import <Foundation/Foundation.h>

/**
 * What a picture file says about itself without being decoded: its
 * size in pixels from the JPEG frame header, the PNG header, the GIF
 * screen or the TIFF tags, and from the EXIF block of a JPEG or TIFF
 * when the camera had the date, the camera, which way is up and the
 * exposure.  Read from the first part of the file only.
 */
@interface PLImageInfo : NSObject
/// "JPEG", "PNG", "GIF" or "TIFF"; nil when the data is none of these.
@property (nonatomic, copy) NSString *format;
/// As stored, before the orientation turns it; 0 when unknown.
@property (nonatomic, assign) NSUInteger pixelWidth;
@property (nonatomic, assign) NSUInteger pixelHeight;
/// EXIF orientation 1 to 8; 1 when there is none.
@property (nonatomic, assign) NSInteger orientation;
/// When the picture was taken (DateTimeOriginal, else DateTime), read
/// as local time as cameras keep it; nil when not given.
@property (nonatomic, strong) NSDate *dateTaken;
@property (nonatomic, copy) NSString *cameraMake;
@property (nonatomic, copy) NSString *cameraModel;
/// Seconds; 0 when not given.
@property (nonatomic, assign) double exposureTime;
@property (nonatomic, assign) double fNumber;
@property (nonatomic, assign) NSInteger iso;
/// Millimeters.
@property (nonatomic, assign) double focalLength;

/// Parses DATA, the whole file or its start.
+ (instancetype)infoWithData:(NSData *)data;
/// Reads the start of the file at PATH; nil when it cannot be read.
+ (instancetype)infoWithContentsOfFile:(NSString *)path;

/// The size upright: width and height swapped for orientations 5 to 8.
- (NSUInteger)uprightWidth;
- (NSUInteger)uprightHeight;
/// "Make Model", without the make when the model starts with it.
- (NSString *)cameraName;
/// "1/125 s, f/2.8, ISO 200, 35 mm", what is known of it; nil if nothing.
- (NSString *)exposureSummary;

@end

/// An EXIF date ("2024:06:01 14:30:05") as local time; nil if malformed.
NSDate *PLDateFromEXIFString(NSString *string);

#endif /* PLImageInfo_h */
