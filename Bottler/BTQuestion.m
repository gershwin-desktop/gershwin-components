/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTQuestion.h"

static NSString *cancelText(void)
{
    return NSLocalizedString(@"Cancel", @"Button");
}

static NSString *showLogText(void)
{
    return NSLocalizedString(@"Show Log", @"Button, opens the installation log");
}

static long long megabytes(long long bytes)
{
    return (bytes + 500000) / 1000000;
}

@implementation BTQuestion

@synthesize title = _title;
@synthesize text = _text;
@synthesize defaultButton = _defaultButton;
@synthesize cancelButton = _cancelButton;
@synthesize otherButton = _otherButton;
@synthesize choices = _choices;

- (id)initWithTitle:(NSString *)title text:(NSString *)text defaultButton:(NSString *)defaultButton
       cancelButton:(NSString *)cancelButton otherButton:(NSString *)otherButton choices:(NSArray *)choices
{
    self = [super init];
    if (self != nil) {
        _title = [title copy];
        _text = [text copy];
        _defaultButton = [defaultButton copy];
        _cancelButton = [cancelButton copy];
        _otherButton = [otherButton copy];
        _choices = [choices copy];
    }
    return self;
}

- (void)dealloc
{
    [_title release];
    [_text release];
    [_defaultButton release];
    [_cancelButton release];
    [_otherButton release];
    [_choices release];
    [super dealloc];
}

- (NSString *)buttonForAnswer:(BTAnswer)answer
{
    switch (answer) {
        case BTAnswerDefault:
            return _defaultButton;
        case BTAnswerCancel:
            return _cancelButton;
        case BTAnswerOther:
            return _otherButton;
    }
    return nil;
}

#pragma mark - The questions

+ (instancetype)preparationQuestionInstallingRuntime:(BOOL)installingRuntime
{
    NSString *text = NSLocalizedString(
        @"A setting of the system has to be changed, which needs administrator rights. It stays after a restart.",
        @"Below the question whether to prepare the computer");
    if (installingRuntime) {
        text = [text stringByAppendingFormat:@"\n\n%@", NSLocalizedString(
            @"A Linux runtime is also installed, which downloads several hundred MB and takes a while.",
            @"Below the question whether to prepare the computer")];
    }
    return [[[self alloc] initWithTitle:NSLocalizedString(@"Prepare this computer for Windows programs?", @"Question")
                                   text:text
                          defaultButton:NSLocalizedString(@"Prepare", @"Button")
                           cancelButton:cancelText()
                            otherButton:nil
                                choices:nil] autorelease];
}

+ (instancetype)supportQuestionWithSize:(long long)size withProgram:(BTDownloadSize *)all
{
    NSString *text = [NSString stringWithFormat:NSLocalizedString(
        @"It lets Windows programs run on this computer. All of them share it, so it is downloaded only once (%lld MB).",
        @"Below the question about the software needed for Windows programs, with the size of the download"),
        megabytes(size)];
    if (all != nil) {
        text = [text stringByAppendingFormat:@"\n\n%@", [all text]];
    }
    return [[[self alloc] initWithTitle:NSLocalizedString(@"Install the software needed for Windows programs?", @"Question")
                                   text:text
                          defaultButton:NSLocalizedString(@"Install", @"Button")
                           cancelButton:cancelText()
                            otherButton:nil
                                choices:nil] autorelease];
}

+ (instancetype)changedInstallerQuestionForName:(NSString *)name size:(long long)size date:(NSDate *)date
{
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    [formatter setDateStyle:NSDateFormatterMediumStyle];
    [formatter setTimeStyle:NSDateFormatterNoStyle];
    NSString *text = [NSString stringWithFormat:NSLocalizedString(
        @"The maker changed the file on %@, after the list was last updated. Whether it is still the one "
        @"the list describes is known only after the download (%lld MB).",
        @"Below the question whether to download, with a date and the size of the download"),
        [formatter stringFromDate:date], megabytes(size)];
    return [[[self alloc] initWithTitle:[NSString stringWithFormat:
                                            NSLocalizedString(@"Download %@ anyway?", @"Question with a program name"), name]
                                   text:text
                          defaultButton:NSLocalizedString(@"Download", @"Button")
                           cancelButton:cancelText()
                            otherButton:nil
                                choices:nil] autorelease];
}

/* Cancel is the default, because the answer is usually no. */
+ (instancetype)questionToInstall:(NSString *)name anyway:(NSString *)text
{
    return [[[self alloc] initWithTitle:[NSString stringWithFormat:
                                            NSLocalizedString(@"Install %@ anyway?", @"Question with a program name"), name]
                                   text:text
                          defaultButton:cancelText()
                           cancelButton:nil
                            otherButton:NSLocalizedString(@"Install Anyway", @"Button, against the advice in the question")
                                choices:nil] autorelease];
}

+ (instancetype)unexpectedFileQuestionForName:(NSString *)name
{
    return [self questionToInstall:name anyway:NSLocalizedString(
        @"The downloaded file is not the one the list describes. The maker has probably changed it since the list "
        @"was last updated, but it could also be damaged or tampered with. If you are not sure, cancel and get "
        @"the program from the website of its maker.", @"Below the question whether to install a file anyway")];
}

+ (instancetype)administratorQuestion
{
    return [[[self alloc] initWithTitle:NSLocalizedString(@"Install it only for you?", @"Question")
                                   text:NSLocalizedString(
        @"The software needed for Windows programs cannot be installed for all users without an administrator's "
        @"password. It can be kept in your home folder instead.", @"Below the question whether to install only for you")
                          defaultButton:NSLocalizedString(@"Only for Me", @"Button")
                           cancelButton:cancelText()
                            otherButton:nil
                                choices:nil] autorelease];
}

+ (instancetype)failedProgramQuestionForName:(NSString *)name
{
    return [self questionToInstall:name anyway:NSLocalizedString(
        @"This program did not work in our test. You can install it and try, but probably its installation will not "
        @"finish or it will not open.", @"Below the question whether to install a program anyway")];
}

+ (instancetype)folderQuestionForFile:(NSString *)fileName neighbors:(BTProgramNeighbors *)neighbors
{
    NSString *text = [NSString stringWithFormat:NSLocalizedString(
        @"There are other program files beside \"%@\", which it may need. The folder has %lu files (%lld MB).",
        @"Below the question whether to use a whole folder, with a file name, a number and a size"),
        fileName, (unsigned long)[neighbors fileCount], MAX(1, megabytes([neighbors size]))];
    return [[[self alloc] initWithTitle:[NSString stringWithFormat:
                                            NSLocalizedString(@"Use the whole folder \"%@\"?", @"Question with a folder name"),
                                            [[neighbors folder] lastPathComponent]]
                                   text:text
                          defaultButton:NSLocalizedString(@"Use Folder", @"Button")
                           cancelButton:cancelText()
                            otherButton:NSLocalizedString(@"Only This File", @"Button, instead of the whole folder")
                                choices:nil] autorelease];
}

/* The parts of the list together, or nil when their own sizes say enough. */
static NSString *totalOfParts(NSArray *parts)
{
    long long total = 0;
    NSUInteger known = 0;
    for (BTPartMatch *part in parts) {
        total += [part downloadSize];
        known += [part downloadSize] > 0;
    }
    if (known < 2) {
        return nil;
    }
    NSString *format = known == [parts count]
        ? NSLocalizedString(@"Together they are a download of %lld MB.", @"Below a list of required parts")
        : NSLocalizedString(@"Together they are a download of at least %lld MB.",
                            @"Below a list of required parts, not all sizes are known");
    return megabytes(total) < 10 ? nil : [NSString stringWithFormat:format, megabytes(total)];
}

+ (instancetype)questionForParts:(NSArray *)parts name:(NSString *)name
{
    NSMutableArray *lines = [NSMutableArray array];
    for (BTPartMatch *part in parts) {
        NSString *line = [NSString stringWithFormat:@"\u2022 %@", [part titleWithSize]];
        /* The same part for 32 and for 64 bits is one to the person. */
        if (![lines containsObject:line]) {
            [lines addObject:line];
        }
    }
    NSString *text = [NSString stringWithFormat:@"%@\n\n%@", [NSString stringWithFormat:
        NSLocalizedString(@"%@ may not start without these parts of Windows:",
                          @"Question about required parts with a program name, a list follows"), name],
        [lines componentsJoinedByString:@"\n"]];
    NSString *total = totalOfParts(parts);
    if (total != nil) {
        text = [text stringByAppendingFormat:@"\n\n%@", total];
    }
    return [[[self alloc] initWithTitle:NSLocalizedString(@"Install required parts?", @"Question")
                                   text:text
                          defaultButton:NSLocalizedString(@"Install", @"Button")
                           cancelButton:cancelText()
                            otherButton:NSLocalizedString(@"Skip", @"Button, goes on without the required parts")
                                choices:nil] autorelease];
}

+ (instancetype)questionForPrograms:(NSArray *)programs name:(NSString *)name
{
    return [[[self alloc] initWithTitle:NSLocalizedString(@"Which program do you want to use?", @"Question")
                                   text:[NSString stringWithFormat:NSLocalizedString(
                                       @"%@ comes with several programs. The new application opens the one you choose.",
                                       @"Below the question which program to use"), name]
                          defaultButton:NSLocalizedString(@"Choose", @"Button, takes the program of the pop-up menu")
                           cancelButton:cancelText()
                            otherButton:nil
                                choices:[self titlesForPrograms:programs]] autorelease];
}

+ (instancetype)readyMessageForName:(NSString *)name lacksFiles:(BOOL)lacksFiles
{
    NSString *title = [NSString stringWithFormat:lacksFiles
        ? NSLocalizedString(@"%@ is installed, but it may not start.", @"Message with a program name")
        : NSLocalizedString(@"%@ is ready.", @"Message with a program name"), name];
    NSString *text = lacksFiles
        ? NSLocalizedString(@"Some files that it needs are missing. The log lists them.",
                            @"Below the message that a program may not start")
        : NSLocalizedString(@"You can find it in your Applications folder.", @"Below the message that a program is ready");
    return [[[self alloc] initWithTitle:title
                                   text:text
                          defaultButton:NSLocalizedString(@"Open", @"Button, starts the new application")
                           cancelButton:NSLocalizedString(@"Done", @"Button, closes the window without opening the application")
                            otherButton:lacksFiles ? showLogText() : nil
                                choices:nil] autorelease];
}

+ (instancetype)failureMessageForName:(NSString *)name error:(NSError *)error
{
    return [self failureWithTitle:[NSString stringWithFormat:
        NSLocalizedString(@"%@ could not be installed.", @"Error with a program name"), name] error:error];
}

+ (instancetype)openingFailureMessageForName:(NSString *)name error:(NSError *)error
{
    return [self failureWithTitle:[NSString stringWithFormat:
        NSLocalizedString(@"\"%@\" could not be opened.", @"Error with an application"), name] error:error];
}

+ (instancetype)failureWithTitle:(NSString *)title error:(NSError *)error
{
    return [[[self alloc] initWithTitle:title
                                   text:[error localizedDescription]
                          defaultButton:NSLocalizedString(@"OK", @"Button")
                           cancelButton:nil
                            otherButton:showLogText()
                                choices:nil] autorelease];
}

#pragma mark - Telling programs apart

/* What could tell programs of one name apart, each as one text, the plainest first. */
static NSArray *detailsOfProgram(BTProgramChoice *program)
{
    NSArray *path = [[program program] componentsSeparatedByCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@"\\/"]];
    NSString *file = [path lastObject];
    NSString *folder = [path count] > 1 ? [path objectAtIndex:[path count] - 2] : @"";
    NSString *both = [NSString stringWithFormat:@"%@, %@", folder, file];
    NSString *arguments = [[program arguments] componentsJoinedByString:@" "];
    return @[file, folder, both, [arguments length] > 0 ? [NSString stringWithFormat:@"%@ %@", file, arguments] : file];
}

+ (NSArray *)titlesForPrograms:(NSArray *)programs
{
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    for (BTProgramChoice *program in programs) {
        NSString *key = [[program name] lowercaseString];
        if ([groups objectForKey:key] == nil) {
            [groups setObject:[NSMutableArray array] forKey:key];
        }
        [[groups objectForKey:key] addObject:detailsOfProgram(program)];
    }
    NSMutableArray *titles = [NSMutableArray array];
    for (BTProgramChoice *program in programs) {
        NSArray *group = [groups objectForKey:[[program name] lowercaseString]];
        NSString *title = [program name];
        if ([group count] > 1) {
            NSArray *details = detailsOfProgram(program);
            NSUInteger kind = 0;
            for (NSUInteger i = 0; i < [details count]; i++) {
                NSMutableSet *different = [NSMutableSet set];
                for (NSArray *other in group) {
                    [different addObject:[[other objectAtIndex:i] lowercaseString]];
                }
                if ([different count] == [group count]) {
                    kind = i;
                    break;
                }
            }
            title = [NSString stringWithFormat:@"%@ (%@)", title, [details objectAtIndex:kind]];
        }
        NSString *numbered = title;
        for (int number = 2; [titles containsObject:numbered]; number++) {
            numbered = [NSString stringWithFormat:@"%@ %d", title, number];
        }
        [titles addObject:numbered];
    }
    return titles;
}

@end
