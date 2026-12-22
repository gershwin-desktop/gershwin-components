/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTYAMLReader.h"

NSString * const BTYAMLErrorDomain = @"BTYAMLErrorDomain";
NSString * const BTYAMLErrorLineKey = @"BTYAMLErrorLine";

static const NSUInteger kMaxDepth = 32;
static const NSUInteger kMaxSize = 16 * 1024 * 1024;

NSError *BTYAMLError(NSUInteger line, NSString *text)
{
    NSString *full = [NSString stringWithFormat:@"Line %lu: %@", (unsigned long)line, text];
    return [NSError errorWithDomain:BTYAMLErrorDomain
                               code:1
                           userInfo:[NSDictionary dictionaryWithObjectsAndKeys:
                               full, NSLocalizedDescriptionKey,
                               [NSNumber numberWithUnsignedInteger:line], BTYAMLErrorLineKey, nil]];
}

@implementation BTYAMLMap

- (id)init
{
    self = [super init];
    if (self != nil)
    {
        _values = [[NSMutableDictionary alloc] init];
        _lines = [[NSMutableDictionary alloc] init];
        _keys = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_values release];
    [_lines release];
    [_keys release];
    [super dealloc];
}

- (NSArray *)keys
{
    return _keys;
}

- (id)objectForKey:(NSString *)key
{
    return [_values objectForKey:key];
}

- (NSUInteger)lineForKey:(NSString *)key
{
    return [[_lines objectForKey:key] unsignedIntegerValue];
}

- (void)setObject:(id)value forKey:(NSString *)key line:(NSUInteger)line
{
    [_keys addObject:key];
    [_lines setObject:[NSNumber numberWithUnsignedInteger:line] forKey:key];
    if (value != nil)
    {
        [_values setObject:value forKey:key];
    }
}

@end

@implementation BTYAMLReader

static BOOL IsBlank(unichar c)
{
    return c == ' ' || c == '\t';
}

static NSString *Trimmed(NSString *text)
{
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \t"]];
}

static NSUInteger IndentOf(NSString *line)
{
    NSUInteger i = 0;
    while (i < [line length] && [line characterAtIndex:i] == ' ')
    {
        i++;
    }
    return i;
}

static BOOL IsEmptyOrComment(NSString *text)
{
    NSString *trimmed = Trimmed(text);
    return [trimmed length] == 0 || [trimmed hasPrefix:@"#"];
}

static BOOL StartsItem(NSString *text)
{
    return [text isEqualToString:@"-"] || [text hasPrefix:@"- "];
}

/* The length of a key when text is "key: ..." or "key:", else 0. */
static NSUInteger KeyLength(NSString *text)
{
    NSUInteger length = [text length];
    NSUInteger i = 0;
    while (i < length)
    {
        unichar c = [text characterAtIndex:i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.'))
        {
            break;
        }
        i++;
    }
    if (i == 0 || i == length || [text characterAtIndex:i] != ':')
    {
        return 0;
    }
    return i + 1 == length || IsBlank([text characterAtIndex:i + 1]) ? i : 0;
}

- (void)dealloc
{
    [_lines release];
    [_error release];
    [super dealloc];
}

/* Keeps the first error, which is the one at the cause. */
- (id)failAtLine:(NSUInteger)index because:(NSString *)text
{
    if (_error == nil)
    {
        _error = [BTYAMLError(index + 1, text) retain];
    }
    return nil;
}

- (void)skipEmptyLines
{
    while (_next < [_lines count] && IsEmptyOrComment([_lines objectAtIndex:_next]))
    {
        _next++;
    }
}

/* Joins the lines of plain or quoted text: one line end is a space, each
   empty line after it a line end. */
static void Fold(NSMutableString *text, NSUInteger emptyLines)
{
    if (emptyLines == 0)
    {
        [text appendString:@" "];
    }
    for (NSUInteger i = 0; i < emptyLines; i++)
    {
        [text appendString:@"\n"];
    }
}

/* Text without the comment at its end. */
- (NSString *)plainPart:(NSString *)text line:(NSUInteger)index
{
    NSRange comment = [text rangeOfString:@" #"];
    NSRange tabbed = [text rangeOfString:@"\t#"];
    if (tabbed.location != NSNotFound && (comment.location == NSNotFound || tabbed.location < comment.location))
    {
        comment = tabbed;
    }
    NSString *part = Trimmed(comment.location == NSNotFound ? text : [text substringToIndex:comment.location]);
    if ([part rangeOfString:@": "].location != NSNotFound || [part hasSuffix:@":"])
    {
        return [self failAtLine:index because:@"Text with a colon in it needs quotes."];
    }
    return part;
}

- (NSString *)readPlain:(NSString *)first indent:(NSInteger)parent
{
    NSString *part = [self plainPart:first line:_next];
    if (part == nil)
    {
        return nil;
    }
    NSMutableString *text = [NSMutableString stringWithString:part];
    BOOL commented = [part length] < [Trimmed(first) length];
    _next++;
    NSUInteger empty = 0;
    NSUInteger at = _next;
    while (at < [_lines count])
    {
        NSString *line = [_lines objectAtIndex:at];
        NSString *trimmed = Trimmed(line);
        if ([trimmed length] == 0)
        {
            empty++;
            at++;
            continue;
        }
        if ((NSInteger)IndentOf(line) <= parent || [trimmed hasPrefix:@"#"])
        {
            break;
        }
        if (commented)
        {
            return [self failAtLine:at because:@"Text cannot go on after a comment."];
        }
        part = [self plainPart:trimmed line:at];
        if (part == nil)
        {
            return nil;
        }
        commented = [part length] < [trimmed length];
        Fold(text, empty);
        [text appendString:part];
        empty = 0;
        at++;
        _next = at;
    }
    return text;
}

- (BOOL)appendEscapeIn:(NSString *)line at:(NSUInteger *)position to:(NSMutableString *)text
{
    unichar c = [line characterAtIndex:*position];
    static const struct { unichar name; unichar value; } simple[] = {
        { '0', 0 }, { 'a', 7 }, { 'b', 8 }, { 't', 9 }, { '\t', 9 }, { 'n', 10 }, { 'v', 11 }, { 'f', 12 },
        { 'r', 13 }, { 'e', 27 }, { ' ', ' ' }, { '"', '"' }, { '/', '/' }, { '\\', '\\' },
        { 'N', 0x85 }, { '_', 0xa0 }, { 'L', 0x2028 }, { 'P', 0x2029 }
    };
    for (size_t i = 0; i < sizeof(simple) / sizeof(simple[0]); i++)
    {
        if (c == simple[i].name)
        {
            [text appendFormat:@"%C", simple[i].value];
            *position += 1;
            return YES;
        }
    }
    NSUInteger digits = c == 'x' ? 2 : (c == 'u' ? 4 : (c == 'U' ? 8 : 0));
    if (digits == 0 || *position + digits >= [line length])
    {
        return NO;
    }
    uint32_t value = 0;
    for (NSUInteger i = 1; i <= digits; i++)
    {
        unichar h = [line characterAtIndex:*position + i];
        uint32_t digit;
        if (h >= '0' && h <= '9')
        {
            digit = h - '0';
        }
        else if ((h | 32) >= 'a' && (h | 32) <= 'f')
        {
            digit = (h | 32) - 'a' + 10;
        }
        else
        {
            return NO;
        }
        value = value * 16 + digit;
    }
    if (value > 0x10ffff)
    {
        return NO;
    }
    if (value >= 0x10000)
    {
        value -= 0x10000;
        [text appendFormat:@"%C%C", (unichar)(0xd800 + (value >> 10)), (unichar)(0xdc00 + (value & 0x3ff))];
    }
    else
    {
        [text appendFormat:@"%C", (unichar)value];
    }
    *position += digits + 1;
    return YES;
}

- (NSString *)readQuoted:(NSString *)first indent:(NSInteger)parent
{
    unichar quote = [first characterAtIndex:0];
    NSUInteger start = _next;
    NSMutableString *text = [NSMutableString string];
    NSString *line = [first substringFromIndex:1];
    for (;;)
    {
        NSUInteger length = [line length];
        NSUInteger i = 0;
        /* Blanks at the end of a line belong to the line end, except those
           that are written as escapes. */
        NSUInteger solid = [text length];
        BOOL joined = NO;
        while (i < length)
        {
            unichar c = [line characterAtIndex:i];
            if (c == quote && quote == '\'' && i + 1 < length && [line characterAtIndex:i + 1] == '\'')
            {
                [text appendString:@"'"];
                i += 2;
                solid = [text length];
            }
            else if (c == quote)
            {
                if (!IsEmptyOrComment([line substringFromIndex:i + 1]))
                {
                    return [self failAtLine:_next because:@"There is text after the closing quote."];
                }
                _next++;
                return text;
            }
            else if (c == '\\' && quote == '"')
            {
                i++;
                if (i == length)
                {
                    joined = YES;
                    solid = [text length];
                }
                else if (![self appendEscapeIn:line at:&i to:text])
                {
                    return [self failAtLine:_next because:@"The character after the backslash has no meaning."];
                }
                else
                {
                    solid = [text length];
                }
            }
            else
            {
                [text appendFormat:@"%C", c];
                i++;
                if (!IsBlank(c))
                {
                    solid = [text length];
                }
            }
        }
        [text deleteCharactersInRange:NSMakeRange(solid, [text length] - solid)];
        NSUInteger empty = 0;
        _next++;
        while (_next < [_lines count] && [Trimmed([_lines objectAtIndex:_next]) length] == 0)
        {
            empty++;
            _next++;
        }
        if (_next == [_lines count] || (NSInteger)IndentOf([_lines objectAtIndex:_next]) <= parent)
        {
            return [self failAtLine:start because:@"The closing quote is missing."];
        }
        if (!joined || empty > 0)
        {
            Fold(text, empty);
        }
        line = [_lines objectAtIndex:_next];
        NSUInteger skip = 0;
        while (IsBlank([line characterAtIndex:skip]))
        {
            skip++;
        }
        line = [line substringFromIndex:skip];
    }
}

- (NSString *)readBlockText:(NSString *)header indent:(NSInteger)parent
{
    BOOL folded = [header characterAtIndex:0] == '>';
    unichar chomp = 0;
    NSInteger given = 0;
    NSUInteger i = 1;
    for (; i < [header length] && !IsBlank([header characterAtIndex:i]); i++)
    {
        unichar c = [header characterAtIndex:i];
        if ((c == '-' || c == '+') && chomp == 0)
        {
            chomp = c;
        }
        else if (c >= '1' && c <= '9' && given == 0)
        {
            given = c - '0';
        }
        else
        {
            return [self failAtLine:_next because:@"The start of the text block cannot be read."];
        }
    }
    if (!IsEmptyOrComment([header substringFromIndex:i]))
    {
        return [self failAtLine:_next because:@"The start of the text block cannot be read."];
    }
    _next++;

    NSInteger indent = given > 0 ? (parent < 0 ? 0 : parent) + given : -1;
    NSMutableArray *content = [NSMutableArray array];
    NSUInteger lastSolid = 0;
    while (_next < [_lines count])
    {
        NSString *line = [_lines objectAtIndex:_next];
        BOOL blank = [Trimmed(line) length] == 0;
        if (!blank && indent < 0)
        {
            indent = (NSInteger)IndentOf(line);
            if (indent <= parent)
            {
                break;
            }
        }
        if (!blank && (NSInteger)IndentOf(line) < indent)
        {
            break;
        }
        BOOL reaches = indent >= 0 && (NSInteger)[line length] > indent;
        [content addObject:reaches ? [line substringFromIndex:(NSUInteger)indent] : @""];
        if (!blank)
        {
            lastSolid = [content count];
        }
        _next++;
    }

    NSMutableString *text = [NSMutableString string];
    for (NSUInteger n = 0; n < lastSolid; n++)
    {
        NSString *line = [content objectAtIndex:n];
        [text appendString:line];
        if (n + 1 == lastSolid)
        {
            break;
        }
        NSString *following = [content objectAtIndex:n + 1];
        BOOL joins = folded && [line length] > 0 && !IsBlank([line characterAtIndex:0]);
        if (joins && [following length] > 0 && !IsBlank([following characterAtIndex:0]))
        {
            [text appendString:@" "];
        }
        else if (joins)
        {
            /* The first line end before empty lines is not counted, unless
               an indented line follows, which keeps all of them. */
            NSUInteger after = n + 1;
            while (after < lastSolid && [[content objectAtIndex:after] length] == 0)
            {
                after++;
            }
            if (after == n + 1 || IsBlank([[content objectAtIndex:after] characterAtIndex:0]))
            {
                [text appendString:@"\n"];
            }
        }
        else
        {
            [text appendString:@"\n"];
        }
    }
    if (chomp == '+')
    {
        for (NSUInteger n = lastSolid; n <= [content count]; n++)
        {
            if (n > lastSolid || lastSolid > 0)
            {
                [text appendString:@"\n"];
            }
        }
    }
    else if (chomp == 0 && lastSolid > 0)
    {
        [text appendString:@"\n"];
    }
    return text;
}

/* The value that starts with text on the current line, or nil: none or an
   error.  parent is the indentation of what the value belongs to. */
- (id)readValue:(NSString *)text indent:(NSInteger)parent listAtSameIndent:(BOOL)sameIndent
{
    NSString *trimmed = Trimmed(text);
    if (IsEmptyOrComment(trimmed))
    {
        _next++;
        [self skipEmptyLines];
        if (_next == [_lines count])
        {
            return nil;
        }
        NSString *line = [_lines objectAtIndex:_next];
        NSInteger indent = (NSInteger)IndentOf(line);
        if (indent > parent || (sameIndent && indent == parent && StartsItem([line substringFromIndex:(NSUInteger)indent])))
        {
            return [self readBlockAtIndent:(NSUInteger)indent];
        }
        return nil;
    }
    unichar c = [trimmed characterAtIndex:0];
    if (c == '"' || c == '\'')
    {
        return [self readQuoted:trimmed indent:parent];
    }
    if (c == '|' || c == '>')
    {
        return [self readBlockText:trimmed indent:parent];
    }
    if ((c == '[' || c == '{') && [trimmed length] > 1)
    {
        unichar close = c == '[' ? ']' : '}';
        if ([trimmed characterAtIndex:1] == close && IsEmptyOrComment([trimmed substringFromIndex:2]))
        {
            _next++;
            return c == '[' ? (id)[NSArray array] : (id)[[[BTYAMLMap alloc] init] autorelease];
        }
    }
    if ([@"[]{}&*!%@`,?" rangeOfString:[NSString stringWithCharacters:&c length:1]].location != NSNotFound
        || StartsItem(trimmed))
    {
        return [self failAtLine:_next because:[NSString stringWithFormat:
            @"A value that starts with %C is not supported.", c]];
    }
    if ([trimmed isEqualToString:@"~"] || [trimmed isEqualToString:@"null"])
    {
        _next++;
        return nil;
    }
    return [self readPlain:trimmed indent:parent];
}

- (NSArray *)readListAtIndent:(NSUInteger)indent
{
    NSMutableArray *list = [NSMutableArray array];
    for (;;)
    {
        [self skipEmptyLines];
        if (_next == [_lines count])
        {
            return list;
        }
        NSString *line = [_lines objectAtIndex:_next];
        NSUInteger here = IndentOf(line);
        NSString *content = [line substringFromIndex:here];
        if (here < indent || (here == indent && !StartsItem(content)))
        {
            return list;
        }
        if (here > indent)
        {
            return [self failAtLine:_next because:@"The indentation does not fit the lines above."];
        }
        NSUInteger start = indent + 1;
        while (start < [line length] && [line characterAtIndex:start] == ' ')
        {
            start++;
        }
        NSString *rest = [line substringFromIndex:start];
        id value;
        if (KeyLength(rest) > 0 || StartsItem(rest))
        {
            /* A map or list that starts behind the dash: its first line is
               read as if the dash were a blank. */
            NSString *blanked = [[@"" stringByPaddingToLength:start withString:@" " startingAtIndex:0]
                stringByAppendingString:rest];
            [_lines replaceObjectAtIndex:_next withObject:blanked];
            value = [self readBlockAtIndent:start];
        }
        else
        {
            NSUInteger at = _next;
            value = [self readValue:rest indent:(NSInteger)indent listAtSameIndent:NO];
            if (value == nil)
            {
                [self failAtLine:at because:@"The list entry is empty."];
            }
        }
        if (_error != nil)
        {
            return nil;
        }
        [list addObject:value];
    }
}

- (BTYAMLMap *)readMapAtIndent:(NSUInteger)indent
{
    BTYAMLMap *map = [[[BTYAMLMap alloc] init] autorelease];
    for (;;)
    {
        [self skipEmptyLines];
        if (_next == [_lines count])
        {
            return map;
        }
        NSString *line = [_lines objectAtIndex:_next];
        NSUInteger here = IndentOf(line);
        if (here < indent)
        {
            return map;
        }
        if (here > indent)
        {
            return [self failAtLine:_next because:@"The indentation does not fit the lines above."];
        }
        NSString *content = [line substringFromIndex:here];
        NSUInteger length = KeyLength(content);
        if (length == 0)
        {
            return [self failAtLine:_next because:@"A key and a colon are expected here."];
        }
        NSString *key = [content substringToIndex:length];
        if ([map lineForKey:key] != 0)
        {
            return [self failAtLine:_next because:[NSString stringWithFormat:@"%@ is given twice.", key]];
        }
        NSUInteger at = _next;
        id value = [self readValue:[content substringFromIndex:length + 1] indent:(NSInteger)indent
                  listAtSameIndent:YES];
        if (_error != nil)
        {
            return nil;
        }
        [map setObject:value forKey:key line:at + 1];
    }
}

- (id)readBlockAtIndent:(NSUInteger)indent
{
    if (_depth == kMaxDepth)
    {
        return [self failAtLine:_next because:@"The nesting is too deep."];
    }
    _depth++;
    NSString *content = [[_lines objectAtIndex:_next] substringFromIndex:indent];
    id result;
    if (StartsItem(content))
    {
        result = [self readListAtIndent:indent];
    }
    else if (KeyLength(content) > 0)
    {
        result = [self readMapAtIndent:indent];
    }
    else
    {
        /* Text that starts below its key. */
        result = [self readValue:content indent:(NSInteger)indent - 1 listAtSameIndent:NO];
    }
    _depth--;
    return result;
}

- (BTYAMLMap *)readData:(NSData *)data
{
    if ([data length] > kMaxSize)
    {
        return [self failAtLine:0 because:@"The file is too large."];
    }
    NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (text == nil)
    {
        return [self failAtLine:0 because:@"The file is not UTF-8 text."];
    }
    if ([text length] > 0 && [text characterAtIndex:0] == 0xfeff)
    {
        text = [text substringFromIndex:1];
    }
    _lines = [[NSMutableArray alloc] init];
    NSMutableCharacterSet *control = [[[NSCharacterSet characterSetWithRange:NSMakeRange(0, 32)]
        mutableCopy] autorelease];
    [control removeCharactersInString:@"\t"];
    for (NSString *line in [text componentsSeparatedByString:@"\n"])
    {
        if ([line hasSuffix:@"\r"])
        {
            line = [line substringToIndex:[line length] - 1];
        }
        if ([line rangeOfCharacterFromSet:control].location != NSNotFound)
        {
            return [self failAtLine:[_lines count] because:@"There is a control character."];
        }
        [_lines addObject:line];
    }
    if ([[_lines lastObject] length] == 0)
    {
        /* What follows the last line end is no line. */
        [_lines removeLastObject];
    }
    [self skipEmptyLines];
    if (_next < [_lines count] && [Trimmed([_lines objectAtIndex:_next]) isEqualToString:@"---"])
    {
        _next++;
        [self skipEmptyLines];
    }
    if (_next == [_lines count])
    {
        return [self failAtLine:0 because:@"The file is empty."];
    }
    NSUInteger indent = IndentOf([_lines objectAtIndex:_next]);
    if (KeyLength([[_lines objectAtIndex:_next] substringFromIndex:indent]) == 0)
    {
        return [self failAtLine:_next because:@"A key and a colon are expected here."];
    }
    BTYAMLMap *map = [self readMapAtIndent:indent];
    if (_error == nil && _next < [_lines count])
    {
        return [self failAtLine:_next because:@"The indentation does not fit the lines above."];
    }
    return map;
}

+ (BTYAMLMap *)mapWithData:(NSData *)data error:(NSError **)error
{
    BTYAMLReader *reader = [[[BTYAMLReader alloc] init] autorelease];
    BTYAMLMap *map = [reader readData:data];
    if (reader->_error != nil)
    {
        if (error != NULL)
        {
            *error = [[reader->_error retain] autorelease];
        }
        return nil;
    }
    return map;
}

@end
