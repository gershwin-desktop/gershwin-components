/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// DRIConfirmationStep.m
// Install Devuan Runtime - Confirmation Step
//

#import "DRIConfirmationStep.h"

@interface DRIConfirmationStep()
@property (nonatomic, strong) NSString *selectedImageURL;
@property (nonatomic, strong) NSString *selectedImageName;
@property (nonatomic, assign) long long selectedImageSize;
@end

@implementation DRIConfirmationStep

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: init");
        _selectedImageURL = @"";
        _selectedImageName = NSLocalizedString(@"Unknown", @"");
        _selectedImageSize = 0;
    }
    return self;
}

- (NSString *)stepTitle
{
    return NSLocalizedString(@"Confirm Installation", @"");
}

- (NSString *)stepDescription
{
    return NSLocalizedString(@"Review installation details", @"");
}

- (NSView *)stepView
{
    if (_contentView) {
        return _contentView;
    }

    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: creating stepView");

    _contentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 354, 204)];

    // Summary label
    NSTextField *titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 172, 322, 18)];
    [titleLabel setStringValue:NSLocalizedString(@"Ready to Install", @"")];
    [titleLabel setFont:[NSFont boldSystemFontOfSize:13]];
    [titleLabel setBezeled:NO];
    [titleLabel setDrawsBackground:NO];
    [titleLabel setEditable:NO];
    [titleLabel setSelectable:NO];
    [titleLabel setAlignment:NSTextAlignmentCenter];
    [_contentView addSubview:titleLabel];
    [titleLabel release];

    // Summary view inside card
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 16, 322, 148)];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setBorderType:NSBezelBorder];

    _summaryView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 304, 148)];
    [_summaryView setEditable:NO];
    [_summaryView setFont:[NSFont systemFontOfSize:11]];

    [scrollView setDocumentView:_summaryView];
    [_contentView addSubview:scrollView];

    return _contentView;
}

- (void)stepWillAppear
{
    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: stepWillAppear");
    [self updateSummary];
}

- (void)stepDidAppear
{
    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: stepDidAppear");
}

- (BOOL)canContinue
{
    return YES;
}

- (BOOL)canGoBack
{
    return YES;
}

- (NSString *)continueButtonTitle
{
    return NSLocalizedString(@"Install", @"");
}

- (void)setSelectedImageURL:(NSString *)url
{
    _selectedImageURL = url ?: @"";
    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: set image URL: %@", _selectedImageURL);
    [self updateSummary];
}

- (void)setSelectedImageName:(NSString *)name
{
    _selectedImageName = name ?: NSLocalizedString(@"Unknown", @"");
    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: set image name: %@", _selectedImageName);
    [self updateSummary];
}

- (void)setSelectedImageSize:(long long)size
{
    _selectedImageSize = size;
    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: set image size: %lld", size);
    [self updateSummary];
}

- (void)updateSummary
{
    if (!_summaryView) {
        return; // UI not ready yet
    }

    NSDebugLLog(@"gwcomp", @"DRIConfirmationStep: updateSummary");

    NSMutableString *summary = [[NSMutableString alloc] init];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"DEBIAN RUNTIME INSTALLATION SUMMARY", @"")];
    [summary appendString:@"=====================================\n\n"];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"Selected Runtime Image:", @"")];
    [summary appendFormat:NSLocalizedString(@"• Name: %@", @""), _selectedImageName];
    [summary appendString:@"\n"];
    [summary appendFormat:NSLocalizedString(@"• Size: %@", @""), [self formatFileSize:_selectedImageSize]];
    [summary appendString:@"\n"];
    if ([_selectedImageURL length] > 0) {
        [summary appendFormat:NSLocalizedString(@"• Source: %@", @""), _selectedImageURL];
        [summary appendString:@"\n"];
    }
    [summary appendString:@"\n"];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"What will be installed:", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Debian Linux Runtime Image", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Service script for automatic startup", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Integration with FreeBSD's rc system", @"")];
    [summary appendFormat:@"%@\n\n", NSLocalizedString(@"• Linux compatibility layer configuration", @"")];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"Installation details:", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Destination: /compat/debian.img", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Service script: /usr/local/etc/rc.d/debian", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• RC configuration: /etc/rc.conf", @"")];
    [summary appendFormat:@"%@\n\n", NSLocalizedString(@"• Mount point: /compat/debian", @"")];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"System requirements:", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• FreeBSD system with Linux compatibility layer", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Internet connection for downloading", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Root privileges (application running as root)", @"")];
    [summary appendFormat:NSLocalizedString(@"• At least %@ free space in /compat", @""), [self formatFileSize:_selectedImageSize + 100*1024*1024]];
    [summary appendString:@"\n\n"];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"IMPORTANT WARNINGS:", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• This installation requires root privileges", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• You will be prompted for administrator password", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Any existing Linux runtime will be replaced", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• The download may take several minutes", @"")];
    [summary appendFormat:@"%@\n\n", NSLocalizedString(@"• Installation will modify system configuration", @"")];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"Installation process:", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"1. Download runtime image from source", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"2. Verify Linux compatibility layer", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"3. Create /compat directory structure", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"4. Install runtime image", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"5. Configure service scripts", @"")];
    [summary appendFormat:@"%@\n\n", NSLocalizedString(@"6. Enable automatic startup", @"")];

    [summary appendFormat:@"%@\n", NSLocalizedString(@"After installation:", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• Linux applications will be able to run", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• The runtime will start automatically on boot", @"")];
    [summary appendFormat:@"%@\n", NSLocalizedString(@"• You can manage it using 'service debian start/stop'", @"")];
    [summary appendFormat:@"%@\n\n", NSLocalizedString(@"• Runtime will be mounted at /compat/debian", @"")];

    [summary appendString:NSLocalizedString(@"Click 'Install' to begin the installation process.", @"")];

    [_summaryView setString:summary];

    // Scroll to top
    [_summaryView scrollRangeToVisible:NSMakeRange(0, 0)];
}

- (NSString *)formatFileSize:(long long)bytes
{
    if (bytes > 1000000000) {
        return [NSString stringWithFormat:@"%.1f GB", bytes / 1000000000.0];
    } else if (bytes > 1000000) {
        return [NSString stringWithFormat:@"%.1f MB", bytes / 1000000.0];
    } else if (bytes > 1000) {
        return [NSString stringWithFormat:@"%.1f KB", bytes / 1000.0];
    } else {
        return [NSString stringWithFormat:@"%lld bytes", bytes];
    }
}

@end
