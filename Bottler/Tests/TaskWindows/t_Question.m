/* t_Question.m - what the windows of one installation say.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "BTQuestion.h"

static BTPartMatch *part(NSString *title, long long size)
{
    BTPartMatch *match = [BTPartMatch matchWithTitle:title entry:@"entry" megabytes:0];
    [match setDownloadSize:size];
    return match;
}

static BTProgramChoice *program(NSString *name, NSString *path, NSArray *arguments)
{
    BTProgramChoice *choice = [[[BTProgramChoice alloc] initWithName:name program:path isWindowProgram:YES] autorelease];
    [choice setValue:arguments forKey:@"arguments"];
    return choice;
}

static BOOL contains(NSString *text, NSString *part)
{
    return [text rangeOfString:part].length > 0;
}

static NSArray *buttons(BTQuestion *question)
{
    return @[[question defaultButton], [question cancelButton] ?: @"-", [question otherButton] ?: @"-"];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    BTQuestion *question = [BTQuestion supportQuestionWithSize:198216663 withProgram:nil];
    PASS_EQUAL([question title], @"Install the software needed for Windows programs?", "asked once before everything");
    PASS(contains([question text], @"only once (198 MB)"), "says that it happens once, and the size");
    PASS_EQUAL(buttons(question), (@[@"Install", @"Cancel", @"-"]), "Install or Cancel");
    PASS([question choices] == nil, "no pop-up menu");
    question = [BTQuestion supportQuestionWithSize:198216663 withProgram:
        [[[BTDownloadSize alloc] initWithProgram:13000000 support:198216663 parts:0] autorelease]];
    PASS([[question text] hasSuffix:@"(198 MB).\n\nDownload: at least 211 MB (program 13 MB, Windows support 198 MB)"],
         "with a program of the list, all there is to download");

    question = [BTQuestion unexpectedFileQuestionForName:@"Pad"];
    PASS_EQUAL([question title], @"Install Pad anyway?", "a file that is not the expected one");
    PASS_EQUAL(buttons(question), (@[@"Cancel", @"-", @"Install Anyway"]), "Return and Escape cancel");
    question = [BTQuestion changedInstallerQuestionForName:@"Pad" size:866194203
                                                     date:[NSDate dateWithTimeIntervalSince1970:1765202883]];
    PASS(contains([question text], @"2025") && contains([question text], @"(866 MB)"), "a file changed later: date and size");
    PASS_EQUAL(buttons(question), (@[@"Download", @"Cancel", @"-"]), "Download or Cancel");

    question = [BTQuestion administratorQuestion];
    PASS_EQUAL([question title], @"Install it only for you?", "without the administrator's password");
    PASS_EQUAL(buttons(question), (@[@"Only for Me", @"Cancel", @"-"]), "Only for Me or Cancel");
    question = [BTQuestion openingFailureMessageForName:@"Pad" error:[NSError errorWithDomain:@"d" code:1
        userInfo:@{ NSLocalizedDescriptionKey: @"No network." }]];
    PASS([[question title] isEqual:@"\"Pad\" could not be opened."] && [[question text] isEqual:@"No network."],
         "an application whose layers cannot be completed");

    BTProgramNeighbors *neighbors = [[[BTProgramNeighbors alloc] init] autorelease];
    [neighbors setValue:@"/Downloads/Gain" forKey:@"folder"];
    [neighbors setValue:@43 forKey:@"fileCount"];
    [neighbors setValue:@5400000 forKey:@"size"];
    question = [BTQuestion folderQuestionForFile:@"GainGUI.exe" neighbors:neighbors];
    PASS_EQUAL([question title], @"Use the whole folder \"Gain\"?", "a program with others beside it");
    PASS_EQUAL([question text], @"There are other program files beside \"GainGUI.exe\", which it may need. "
               @"The folder has 43 files (5 MB).", "says how much that is");
    PASS_EQUAL(buttons(question), (@[@"Use Folder", @"Cancel", @"Only This File"]), "the folder, the file or neither");
    [neighbors setValue:@400 forKey:@"size"];
    PASS(contains([[BTQuestion folderQuestionForFile:@"a.exe" neighbors:neighbors] text], @"(1 MB)"), "never 0 MB");

    question = [BTQuestion questionForParts:@[part(@"Visual Basic 6 runtime", 0)] name:@"Pad"];
    PASS_EQUAL([question title], @"Install required parts?", "asks for parts");
    PASS_EQUAL([question text], @"Pad may not start without these parts of Windows:\n\n"
               @"\u2022 Visual Basic 6 runtime", "one small part, no size");
    PASS_EQUAL(buttons(question), (@[@"Install", @"Cancel", @"Skip"]), "Install, Skip or Cancel");
    question = [BTQuestion questionForParts:@[part(@"A", 60000000), part(@"B", 317000000)] name:@"Pad"];
    PASS([[question text] hasSuffix:@"\u2022 A (60 MB)\n\u2022 B (317 MB)\n\nTogether they are a download of 377 MB."],
         "sizes and their sum");
    question = [BTQuestion questionForParts:@[part(@"A", 60000000), part(@"B", 317000000), part(@"C", 0)] name:@"Pad"];
    PASS([[question text] hasSuffix:@"\u2022 C\n\nTogether they are a download of at least 377 MB."],
         "a sum that lacks a size says so");
    question = [BTQuestion questionForParts:@[part(@"A", 60000000), part(@"C", 0)] name:@"Pad"];
    PASS([[question text] hasSuffix:@"\u2022 A (60 MB)\n\u2022 C"], "a single size needs no sum");
    question = [BTQuestion questionForParts:@[part(@"A", 24000000), part(@"A", 24000000)] name:@"Pad"];
    PASS([[question text] hasSuffix:@"Windows:\n\n\u2022 A (24 MB)\n\nTogether they are a download of 48 MB."],
         "a part for 32 and 64 bits is listed once and counted twice");
    question = [BTQuestion questionForParts:@[part(@"A", 1000000), part(@"B", 2000000)] name:@"Pad"];
    PASS([[question text] hasSuffix:@"\u2022 A\n\u2022 B"], "small sizes are not worth a thought");

    NSArray *several = @[program(@"PuTTY", @"C:\\PuTTY\\putty.exe", nil), program(@"PSFTP", @"C:\\PuTTY\\psftp.exe", nil)];
    question = [BTQuestion questionForPrograms:several name:@"PuTTY 0.8"];
    PASS_EQUAL([question choices], (@[@"PuTTY", @"PSFTP"]), "different names stay plain, in their order");
    PASS_EQUAL(buttons(question), (@[@"Choose", @"Cancel", @"-"]), "Choose or Cancel");
    PASS([[question text] hasPrefix:@"PuTTY 0.8 comes with"], "names the product");
    several = @[program(@"Pad", @"C:\\Pad\\pad.exe", nil), program(@"pad", @"C:\\Pad\\padcfg.exe", nil),
                program(@"Other", @"C:\\Pad\\pad.exe", nil)];
    PASS_EQUAL([BTQuestion titlesForPrograms:several], (@[@"Pad (pad.exe)", @"pad (padcfg.exe)", @"Other"]),
               "equal names get their file");
    several = @[program(@"Pad", @"C:\\Pad\\x64\\pad.exe", nil), program(@"Pad", @"C:\\Pad\\x86\\pad.exe", nil)];
    PASS_EQUAL([BTQuestion titlesForPrograms:several], (@[@"Pad (x64)", @"Pad (x86)"]), "equal files their folder");
    several = @[program(@"Pad", @"x64/pad.exe", nil), program(@"Pad", @"x86/pad.exe", nil), program(@"Pad", @"x86/cfg.exe", nil)];
    PASS_EQUAL([BTQuestion titlesForPrograms:several],
               (@[@"Pad (x64, pad.exe)", @"Pad (x86, pad.exe)", @"Pad (x86, cfg.exe)"]), "or both");
    several = @[program(@"Pad", @"C:\\Pad\\pad.exe", nil), program(@"Pad", @"C:\\Pad\\pad.exe", @[@"--safe", @"1"])];
    PASS_EQUAL([BTQuestion titlesForPrograms:several], (@[@"Pad (pad.exe)", @"Pad (pad.exe --safe 1)"]),
               "one file started in two ways");
    several = @[program(@"Pad", @"pad.exe", nil), program(@"Pad", @"pad.exe", nil), program(@"Pad (pad.exe)", @"b.exe", nil)];
    PASS_EQUAL([BTQuestion titlesForPrograms:several], (@[@"Pad (pad.exe)", @"Pad (pad.exe) 2", @"Pad (pad.exe) 3"]),
               "numbers when nothing else is left");

    question = [BTQuestion readyMessageForName:@"Notepad++" lacksFiles:NO];
    PASS_EQUAL([question title], @"Notepad++ is ready.", "ready");
    PASS_EQUAL(buttons(question), (@[@"Open", @"Done", @"-"]), "Open or Done");
    question = [BTQuestion readyMessageForName:@"Pad" lacksFiles:YES];
    PASS_EQUAL([question title], @"Pad is installed, but it may not start.", "missing files are said in plain words");
    PASS_EQUAL(buttons(question), (@[@"Open", @"Done", @"Show Log"]), "and the log names them");

    NSError *error = [NSError errorWithDomain:@"Test" code:1 userInfo:@{NSLocalizedDescriptionKey: @"No room."}];
    question = [BTQuestion failureMessageForName:@"Pad" error:error];
    PASS_EQUAL([question title], @"Pad could not be installed.", "an error names the program");
    PASS_EQUAL([question text], @"No room.", "and the reason");
    PASS_EQUAL(buttons(question), (@[@"OK", @"-", @"Show Log"]), "OK or Show Log");
    PASS_EQUAL([question buttonForAnswer:BTAnswerOther], @"Show Log", "the button of an answer");
    [pool release];
    return 0;
}
