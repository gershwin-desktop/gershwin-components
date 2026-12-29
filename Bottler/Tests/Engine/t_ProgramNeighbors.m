/* t_ProgramNeighbors.m - when a program is offered together with its folder.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "../Unit/BTTestPE.h"
#import "BTProgramNeighbors.h"

static NSString *root;

static void putProgram(NSString *name)
{
    putFile(root, name, @"");
    [BTTestPE(@{}) writeToFile:[root stringByAppendingPathComponent:name] atomically:NO];
}

static BTProgramNeighbors *neighborsOf(NSString *name)
{
    return [BTProgramNeighbors neighborsOfProgramAtPath:[root stringByAppendingPathComponent:name]
                                                 home:[root stringByAppendingPathComponent:@"people/me"]];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    root = newTestFolder();

    putProgram(@"alone/tool.exe");
    putFile(root, @"alone/readme.txt", @"read");
    putFile(root, @"alone/letter.exe", @"text");
    PASS(neighborsOf(@"alone/tool.exe") == nil, "a program with documents beside it is only a file");
    PASS(neighborsOf(@"alone/none.exe") == nil, "so is one that is not there");

    putProgram(@"Downloads/tool.exe");
    putProgram(@"Downloads/other-setup.exe");
    PASS(neighborsOf(@"Downloads/tool.exe") == nil, "an installer beside it does not belong to it");

    putProgram(@"Gain/GainGUI.exe");
    putProgram(@"Gain/gain.exe");
    putProgram(@"Gain/setup.exe");
    putFile(root, @"Gain/languages/de.ini", @"12345");
    BTProgramNeighbors *found = neighborsOf(@"Gain/GainGUI.exe");
    long long program = (long long)[BTTestPE(@{}) length];
    PASS_EQUAL([[found folder] lastPathComponent], @"Gain", "another program beside it may");
    PASS([found fileCount] == 4 && [found size] == 3 * program + 5, "everything in the folder is counted");
    PASS(neighborsOf(@"Gain/setup.exe") == nil, "an installer brings what it needs");

    putProgram(@"Editor/editor.exe");
    putFile(root, @"Editor/Spelling.DLL", @"library");
    PASS(neighborsOf(@"Editor/editor.exe") != nil, "so may a library");
    PASS(neighborsOf(@"Editor/Spelling.DLL") == nil, "which is no program itself");
    PASS([[NSFileManager defaultManager] changeCurrentDirectoryPath:[root stringByAppendingPathComponent:@"Editor"]]
         && [[[[BTProgramNeighbors neighborsOfProgramAtPath:@"editor.exe"] folder] lastPathComponent] isEqual:@"Editor"],
         "a name without a folder is meant where the terminal is");

    putProgram(@"people/me/tool.exe");
    putFile(root, @"people/me/some.dll", @"library");
    putProgram(@"people/tool.exe");
    putFile(root, @"people/some.dll", @"library");
    PASS(neighborsOf(@"people/me/tool.exe") == nil && neighborsOf(@"people/tool.exe") == nil,
         "the home folder is never offered, nor one around it");
    putProgram(@"people/meals/tool.exe");
    putFile(root, @"people/meals/some.dll", @"library");
    PASS(neighborsOf(@"people/meals/tool.exe") != nil, "one with a similar name is");

    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
