/* t_RegistryText.m - reading and changing the text of Wine's registry files.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTRegistryText.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *text = @"WINE REGISTRY Version 2\n\n"
        @"[Control Panel\\\\Desktop] 1797971753\n#time=1dd92540a401756\n\"CaretWidth\"=dword:00000001\n\n"
        @"[Control Panel\\\\Desktop\\\\WindowMetrics] 1797971753\n#time=1dd92540a401756\n\"LogPixels\"=\"x\"\n";
    NSString *once = [BTRegistryText text:text bySettingNumber:192 forName:@"LogPixels" key:@"Control Panel\\Desktop"];
    PASS_EQUAL(once, [text stringByReplacingOccurrencesOfString:@"\"CaretWidth\""
                                                     withString:@"\"LogPixels\"=dword:000000c0\n\"CaretWidth\""],
               "a new value goes into its key, behind the time");
    PASS_EQUAL([BTRegistryText text:once bySettingNumber:192 forName:@"logpixels" key:@"control panel\\desktop"],
               [once stringByReplacingOccurrencesOfString:@"\"LogPixels\"=d" withString:@"\"logpixels\"=d"],
               "setting it again adds nothing, whatever the case");
    NSString *less = [BTRegistryText text:once bySettingNumber:96 forName:@"LogPixels" key:@"Control Panel\\Desktop"];
    PASS([less rangeOfString:@"dword:00000060"].length > 0 && [less rangeOfString:@"dword:000000c0"].length == 0,
         "another number replaces the first");
    NSString *added = [BTRegistryText text:text bySettingNumber:1 forName:@"Number" key:@"Software\\New Key"];
    PASS([added hasPrefix:text] && [added hasSuffix:@"\n[Software\\\\New Key]\n\"Number\"=dword:00000001\n"],
         "a missing key is added");

    NSString *uninstall = @"[Software\\\\Uninstall\\\\One] 1\n#time=1\n\"DisplayName\"=\"One \\\"quoted\\\" \\x00e4\"\n"
        @"\"Size\"=dword:0000000a\n\"Place\"=str(2):\"%ProgramFiles%\\\\One\"\n\"Data\"=hex:01,02\n@=\"standard\"\n"
        @"[Software\\\\Other] 1\n\"DisplayName\"=\"Other\"\n"
        @"[Software\\\\Uninstall\\\\Two\\\\Inner] 1\n\"broken\n\"DisplayName\"=\"Two\"\n";
    NSDictionary *keys = [BTRegistryText valuesInText:uninstall belowKey:@"software\\uninstall\\"];
    NSDictionary *one = [keys objectForKey:@"One"];
    PASS([keys count] == 2 && [keys objectForKey:@"Two\\Inner"] != nil, "only keys below the asked one");
    PASS_EQUAL([one objectForKey:@"displayname"], ([NSString stringWithFormat:@"One \"quoted\" %C", (unichar)0xe4]),
               "escapes are resolved");
    PASS_EQUAL([one objectForKey:@"size"], @10, "a number");
    PASS_EQUAL([one objectForKey:@"place"], @"%ProgramFiles%\\One", "a string with a variable");
    PASS_EQUAL([one objectForKey:@""], @"standard", "the default value");
    PASS([one objectForKey:@"data"] == [NSNull null], "another kind is only noted");
    PASS_EQUAL([[keys objectForKey:@"Two\\Inner"] objectForKey:@"displayname"], @"Two",
               "a malformed line does not end the reading");
    [pool release];
    return 0;
}
