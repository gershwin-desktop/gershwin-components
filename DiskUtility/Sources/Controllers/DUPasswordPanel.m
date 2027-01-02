/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUPasswordPanel.h"

#import "DUPoolMapView.h"
#import "DUZFSAction.h"

@implementation DUPasswordPanel

+ (NSString *)newPasswordForVolumeNamed:(NSString *)name
{
    DUFormPanel *panel = [[DUFormPanel alloc] initWithTitle:
        [NSString stringWithFormat:NSLocalizedString(@"Password for \"%@\"", nil),
                  name]];
    [panel addNote:NSLocalizedString(
        @"If you forget the password, the data cannot be recovered.", nil)];
    NSSecureTextField *first =
        [panel addSecureFieldWithLabel:NSLocalizedString(@"Password:", nil)];
    NSSecureTextField *second =
        [panel addSecureFieldWithLabel:NSLocalizedString(@"Verify:", nil)];
    panel.validate = ^NSString * {
        NSString *problem = [DUZFSAction problemWithPassword:first.stringValue];
        if (problem != nil) {
            return problem;
        }
        return [first.stringValue isEqualToString:second.stringValue]
            ? nil : NSLocalizedString(@"The passwords do not match.", nil);
    };
    return [panel runWithButton:NSLocalizedString(@"OK", nil)] == DUFormPanelOK
        ? first.stringValue : nil;
}

+ (NSString *)passwordForVolumeNamed:(NSString *)name failed:(BOOL)failed
{
    DUFormPanel *panel = [[DUFormPanel alloc] initWithTitle:
        [NSString stringWithFormat:NSLocalizedString(@"Unlock \"%@\"", nil),
                  name]];
    if (failed) {
        [panel addNote:NSLocalizedString(@"The password is wrong. Try again.",
                                         nil)];
    }
    NSSecureTextField *field =
        [panel addSecureFieldWithLabel:NSLocalizedString(@"Password:", nil)];
    return [panel runWithButton:NSLocalizedString(@"Unlock", nil)] == DUFormPanelOK
        ? field.stringValue : nil;
}

@end
