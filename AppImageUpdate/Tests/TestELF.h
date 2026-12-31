/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A minimal 64 bit ELF AppImage with the sections given as name and data. */
__attribute__((unused))
static NSData *TestAppImage(NSArray *sections, NSData *payload)
{
    NSMutableData *names = [NSMutableData dataWithBytes:"\0" length:1];
    NSMutableData *body = [NSMutableData data];
    NSMutableArray *places = [NSMutableArray array];
    for (NSArray *section in sections) {
        NSString *name = [section objectAtIndex:0];
        NSData *data = [section objectAtIndex:1];
        [places addObject:@[ @([names length]), @(64 + [body length]), @([data length]) ]];
        [names appendData:[name dataUsingEncoding:NSASCIIStringEncoding]];
        [names appendBytes:"\0" length:1];
        [body appendData:data];
    }
    NSUInteger tableNameAt = [names length];
    [names appendBytes:".shstrtab\0" length:10];
    NSUInteger namesAt = 64 + [body length];
    NSUInteger tableAt = namesAt + [names length];
    NSUInteger count = [sections count] + 2;

    unsigned char header[64] = { 0x7f, 'E', 'L', 'F', 2, 1, 1, 0, 'A', 'I', 2 };
    uint64_t table = tableAt;
    memcpy(header + 0x28, &table, 8);
    uint16_t entry = 64, number = (uint16_t)count, index = (uint16_t)(count - 1);
    memcpy(header + 0x3a, &entry, 2);
    memcpy(header + 0x3c, &number, 2);
    memcpy(header + 0x3e, &index, 2);

    NSMutableData *file = [NSMutableData dataWithBytes:header length:64];
    [file appendData:body];
    [file appendData:names];
    [file increaseLengthBy:64];
    for (NSArray *place in [places arrayByAddingObject:@[ @(tableNameAt), @(namesAt), @([names length]) ]]) {
        unsigned char s[64] = { 0 };
        uint32_t name = [[place objectAtIndex:0] unsignedIntValue];
        uint64_t offset = [[place objectAtIndex:1] unsignedLongLongValue];
        uint64_t size = [[place objectAtIndex:2] unsignedLongLongValue];
        memcpy(s, &name, 4);
        memcpy(s + 0x18, &offset, 8);
        memcpy(s + 0x20, &size, 8);
        [file appendBytes:s length:64];
    }
    [file appendData:payload];
    return file;
}

__attribute__((unused))
static NSData *TestText(NSString *text, NSUInteger size)
{
    NSMutableData *data = [NSMutableData dataWithData:[text dataUsingEncoding:NSUTF8StringEncoding]];
    [data increaseLengthBy:size - [data length]];
    return data;
}

static NSString *TestFolder(void)
{
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [@"au-test-" stringByAppendingString:[[NSProcessInfo processInfo] globallyUniqueString]]];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    return folder;
}
