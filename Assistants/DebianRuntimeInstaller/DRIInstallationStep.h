/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// DRIInstallationStep.h
// Debian Runtime Installer - Installation Step
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import "DRIDownloader.h"
#import "DRIInstaller.h"
#import "DRIController.h"
#import "DRINextBSDLinuxSetup.h"

@interface DRIInstallationStep : NSObject <GSAssistantStepProtocol, DRIDownloaderDelegate, DRIInstallerDelegate, DRINextBSDLinuxSetupDelegate>
{
    NSView *_stepView;
    DRIDownloader *_downloader;
    DRIInstaller *_installer;
    NSString *_selectedImageURL;
    NSString *_downloadPath;
    DRIController *_controller;  // Reference to controller for success/error pages
    DRINextBSDLinuxSetup *_linuxSetup;  // Set on NextBSD instead of the image download
    
    // UI elements
    NSProgressIndicator *_progressBar;
    NSTextField *_statusLabel;
    NSTextView *_logView;
    
    // Progress tracking
    BOOL _installationCompleted;
    CGFloat _currentProgress;
    NSString *_currentTask;
}

- (void)setSelectedImageURL:(NSString *)url;
- (void)setNextBSDLinuxSetup:(DRINextBSDLinuxSetup *)setup;
- (void)setController:(DRIController *)controller;
- (void)cancel;

@end
