/* t_PanelExchange.m - questions of Windows programs and the answers to them. */

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "BTPanelExchange.h"

static NSData *bytes(NSArray *texts)
{
    NSMutableData *data = [NSMutableData data];
    for (NSString *text in texts) {
        [data appendData:[text dataUsingEncoding:NSUTF8StringEncoding]];
        [data appendBytes:"" length:1];
    }
    return data;
}

static BTPanelExchange *exchange(NSArray *texts)
{
    return [[[BTPanelExchange alloc] initWithData:bytes(texts)] autorelease];
}

static NSDictionary *request(NSArray *texts)
{
    return [exchange(texts) requestWithIdentifier:@"7-1" processIdentifier:7];
}

static NSDictionary *chosen(NSString *path)
{
    return @{ @"Result": @"OK", @"Paths": @[path] };
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    NSDictionary *open = request(@[@"Mode", @"Open", @"Title", @"\u00d6ffnen", @"Folder", @"/home/me/My Files",
        @"File", @"*.txt", @"FilterName", @"Text files (*.txt)", @"FilterPatterns", @"*.txt; *.LOG",
        @"FilterName", @"All files", @"FilterPatterns", @"*.*", @"FilterIndex", @"2", @"Multiple", @"1",
        @"Window", @"4194307"]);
    PASS_EQUAL([open objectForKey:@"Mode"], @"Open", "the mode");
    PASS_EQUAL([open objectForKey:@"RequestID"], @"7-1", "the identifier");
    PASS_EQUAL([open objectForKey:@"PID"], @7, "the process");
    PASS_EQUAL([open objectForKey:@"Title"], @"\u00d6ffnen", "a title outside ASCII");
    PASS_EQUAL([open objectForKey:@"Folder"], @"/home/me/My Files", "the folder");
    PASS(open != nil && [open objectForKey:@"Name"] == nil, "a pattern is no proposed name");
    NSArray *filters = @[@{ @"Name": @"Text files (*.txt)", @"Patterns": @[@"*.txt", @"*.LOG"] },
                         @{ @"Name": @"All files", @"Patterns": @[@"*"] }];
    PASS_EQUAL([open objectForKey:@"Filters"], filters, "filters, and *.* means names without a dot too");
    PASS_EQUAL([open objectForKey:@"CurrentFilter"], @1, "Windows counts filters from 1");
    PASS([[open objectForKey:@"AllowsMultiple"] boolValue], "several files");
    PASS_EQUAL([open objectForKey:@"ParentWindow"], @4194307, "the window");

    NSArray *saving = @[@"Mode", @"Save", @"File", @"Letter", @"FilterName", @"All", @"FilterPatterns", @"*.*",
                        @"DefaultExtension", @"txt", @"Overwrite", @"1"];
    NSDictionary *save = request(saving);
    PASS_EQUAL([save objectForKey:@"Name"], @"Letter", "the proposed name");
    PASS([[save objectForKey:@"ConfirmOverwrite"] boolValue], "asks before replacing");
    PASS([save objectForKey:@"CurrentFilter"] == nil && save != nil, "no filter chosen");
    save = request(@[@"Mode", @"Save"]);
    PASS([save objectForKey:@"ConfirmOverwrite"] != nil && ![[save objectForKey:@"ConfirmOverwrite"] boolValue],
         "a program that asks by itself");
    PASS([save objectForKey:@"Filters"] == nil && [save objectForKey:@"ParentWindow"] == nil, "nothing made up");

    NSDictionary *folder = request(@[@"Mode", @"ChooseFolder", @"Prompt", @"&Select && Go", @"Multiple", @"1"]);
    PASS_EQUAL([folder objectForKey:@"Mode"], @"ChooseFolder", "choosing a folder");
    PASS_EQUAL([folder objectForKey:@"Prompt"], @"Select & Go", "the button's label without the mark of the keyboard");
    PASS([[folder objectForKey:@"AllowsMultiple"] boolValue], "several folders");
    PASS(folder != nil && [folder objectForKey:@"ConfirmOverwrite"] == nil, "nothing is replaced");
    PASS([open objectForKey:@"Prompt"] == nil && open != nil, "the panel's own label");

    PASS(exchange(@[@"Mode"]) == nil, "a name without a value");
    PASS(exchange(@[@"Title", @"x"]) == nil, "no mode");
    PASS(exchange(@[@"Mode", @"Delete"]) == nil, "an unknown mode");
    PASS([[[BTPanelExchange alloc] initWithData:[NSData data]] autorelease] == nil, "nothing at all");
    PASS([[[BTPanelExchange alloc] initWithData:[NSData dataWithBytes:"Mode\0Open" length:9]] autorelease] == nil,
         "cut off");

    BTPanelExchange *opening = exchange(@[@"Mode", @"Open", @"DefaultExtension", @"txt"]);
    PASS_EQUAL([opening dataForAnswer:nil], bytes(@[@"Result", @"Unavailable", @"End", @""]), "no server");
    PASS_EQUAL([opening dataForAnswer:@{ @"Result": @"Cancel" }], bytes(@[@"Result", @"Cancel", @"End", @""]),
               "canceled");
    PASS_EQUAL([opening dataForAnswer:@{ @"Result": @"OK" }], bytes(@[@"Result", @"Cancel", @"End", @""]),
               "no file chosen");
    NSDictionary *two = @{ @"Result": @"OK", @"Paths": @[@"/a/b", @"/a/\u00fc c"], @"CurrentFilter": @0 };
    PASS_EQUAL([opening dataForAnswer:two],
               bytes(@[@"Result", @"OK", @"FilterIndex", @"1", @"Path", @"/a/b", @"Path", @"/a/\u00fc c", @"End", @""]),
               "opened files keep their names");

    BTPanelExchange *choosing = exchange(@[@"Mode", @"ChooseFolder", @"DefaultExtension", @"txt"]);
    PASS_EQUAL([choosing dataForAnswer:chosen(@"/a/Photos")],
               bytes(@[@"Result", @"OK", @"Path", @"/a/Photos", @"End", @""]), "a folder gets no extension");

    NSString *place = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [[NSProcessInfo processInfo] globallyUniqueString]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:place withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *plain = [place stringByAppendingPathComponent:@"Letter"];
    NSString *full = [plain stringByAppendingString:@".txt"];
    NSArray *answer = @[@"Result", @"OK", @"Path", full, @"End", @""];
    PASS_EQUAL([exchange(saving) dataForAnswer:chosen(plain)], bytes(answer),
               "the program's extension is added");
    [[NSData data] writeToFile:full atomically:NO];
    PASS_EQUAL([exchange(saving) dataForAnswer:chosen(plain)],
               bytes(@[@"Result", @"OK", @"Path", full, @"Exists", @"1", @"End", @""]),
               "the panel asked about another name");
    PASS_EQUAL([exchange(saving) dataForAnswer:chosen(full)], bytes(answer),
               "the panel asked about this name");
    [fm removeItemAtPath:full error:NULL];
    [fm removeItemAtPath:place error:NULL];

    [pool release];
    return 0;
}
