/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTMenuStream.h"
#import "WindowsMenus/MenuLimits.h"

#include <string.h>

/* The longest title with its numbers. */
static const NSUInteger longestLine = MENU_MAX_TITLE * 3 + 64;

@implementation BTMenuEvent

@synthesize kind = _kind;
@synthesize serial = _serial;
@synthesize window = _window;
@synthesize xWindow = _xWindow;
@synthesize enabled = _enabled;
@synthesize result = _result;
@synthesize answer = _answer;

- (void)dealloc
{
    [_result release];
    [_answer release];
    [super dealloc];
}

@end

@implementation BTMenuStream

- (id)init
{
    self = [super init];
    if (self != nil) {
        _rest = [[NSMutableData alloc] init];
        _lines = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_rest release];
    [_menu release];
    [_lines release];
    [super dealloc];
}

static BOOL numbers(NSArray *words, NSUInteger count, unsigned int *values)
{
    if ([words count] < count + 1) {
        return NO;
    }
    for (NSUInteger i = 0; i < count; i++) {
        NSScanner *scanner = [NSScanner scannerWithString:[words objectAtIndex:i + 1]];
        long long value = 0;
        if (![scanner scanLongLong:&value] || ![scanner isAtEnd] || value < 0 || value > 0xFFFFFFFFLL) {
            return NO;
        }
        values[i] = (unsigned int)value;
    }
    return YES;
}

/* Nil when it is not one. */
- (BTMenuEvent *)eventFromLine:(NSString *)line
{
    NSArray *words = [line componentsSeparatedByString:@" "];
    NSString *name = [words objectAtIndex:0];
    BTMenuEvent *event = [[[BTMenuEvent alloc] init] autorelease];
    unsigned int values[5] = { 0 };
    if ([name isEqual:@"menu"] && [words count] == 6 && numbers(words, 5, values)
        && values[4] > 0 && values[4] <= MENU_MAX_ITEMS && values[2] != 0) {
        [event setKind:BTMenuEventMenu];
        [event setSerial:values[0]];
        [event setWindow:values[1]];
        [event setXWindow:values[2]];
        [event setEnabled:values[3] != 0];
        _missing = values[4];
        return event;
    }
    if ([name isEqual:@"done"] && [words count] == 4 && numbers(words, 2, values)) {
        [event setKind:BTMenuEventDone];
        [event setSerial:values[0]];
        [event setWindow:values[1]];
        [event setResult:[words objectAtIndex:3]];
        return event;
    }
    if ([name isEqual:@"enabled"] && [words count] == 3 && numbers(words, 2, values)) {
        [event setKind:BTMenuEventEnabled];
        [event setWindow:values[0]];
        [event setEnabled:values[1] != 0];
        return event;
    }
    if (([name isEqual:@"gone"] || [name isEqual:@"active"]) && [words count] == 2 && numbers(words, 1, values)) {
        [event setKind:[name isEqual:@"gone"] ? BTMenuEventGone : BTMenuEventActive];
        [event setWindow:values[0]];
        return event;
    }
    if ([line isEqual:@"other"]) {
        [event setKind:BTMenuEventOther];
        return event;
    }
    return nil;
}

/* NO when the line may not be there. */
- (BOOL)takeLine:(const char *)bytes length:(NSUInteger)length into:(NSMutableArray *)events
{
    NSString *line = [[[NSString alloc] initWithBytes:bytes length:length
                                             encoding:NSUTF8StringEncoding] autorelease];
    if (line == nil) {
        return NO;
    }
    if (_missing > 0) {
        _menuBytes += length + 1;
        [_lines addObject:line];
        _missing--;
    } else {
        [_menu release];
        _menu = [[self eventFromLine:line] retain];
        _menuBytes = 0;
        if (_menu == nil) {
            return NO;
        }
    }
    if (_missing == 0) {
        if ([_menu kind] == BTMenuEventMenu) {
            [_menu setAnswer:[BTMenuAnswer answerWithLines:_lines]];
            [_lines removeAllObjects];
        }
        [events addObject:_menu];
        [_menu release];
        _menu = nil;
    }
    return _menuBytes <= MENU_ANSWER_BYTES;
}

- (NSArray *)eventsFromBytes:(const void *)bytes length:(NSUInteger)length
{
    NSMutableArray *events = [NSMutableArray array];
    if (_damaged) {
        return nil;
    }
    [_rest appendBytes:bytes length:length];
    const char *start = [_rest bytes];
    const char *end = start + [_rest length];
    const char *line = start;
    const char *newline;
    while ((newline = memchr(line, '\n', (size_t)(end - line))) != NULL) {
        if ((NSUInteger)(newline - line) > longestLine
            || ![self takeLine:line length:(NSUInteger)(newline - line) into:events]) {
            _damaged = YES;
            return nil;
        }
        line = newline + 1;
    }
    if ((NSUInteger)(end - line) > longestLine) {
        _damaged = YES;
        return nil;
    }
    [_rest replaceBytesInRange:NSMakeRange(0, (NSUInteger)(line - start)) withBytes:NULL length:0];
    return events;
}

@end
