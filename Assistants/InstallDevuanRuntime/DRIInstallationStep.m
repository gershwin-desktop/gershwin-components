/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// DRIInstallationStep.m
// Install Devuan Runtime - Installation Step
//

#import "DRIInstallationStep.h"

@implementation DRIInstallationStep

- (instancetype)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"DRIInstallationStep: init");
        _downloader = [[DRIDownloader alloc] init];
        _downloader.delegate = self;
        _installer = [[DRIInstaller alloc] init];
        _installer.delegate = self;
        
        // Initialize progress tracking
        _installationCompleted = NO;
        _currentProgress = 0.0;
        _currentTask = @"";
    }
    return self;
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-missing-super-calls"
- (void)dealloc
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: dealloc");
    [_downloader cancelDownload];
    [_installer cancelInstallation];
    [_linuxSetup setDelegate:nil];
    [_linuxSetup cancel];
    [_linuxSetup release];
    _downloader = nil;
    _installer = nil;
}
#pragma clang diagnostic pop

- (void)cancel
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: cancel");
    [_downloader cancelDownload];
    [_installer cancelInstallation];
    [_linuxSetup cancel];
}

- (NSString *)stepTitle
{
    return NSLocalizedString(@"Installing Devuan Runtime", @"");
}

- (NSString *)stepDescription
{
    return NSLocalizedString(@"Please wait while the runtime is downloaded and installed", @"");
}

- (NSView *)stepView
{
    if (!_stepView) {
        // View sized to the installer card content (354x204). We'll keep 12pt margins.
        _stepView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 354, 204)];
        
        // Status label (top)
        _statusLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(12, 170, 330, 16)];
        [_statusLabel setStringValue:NSLocalizedString(@"Preparing...", @"")]; 
        [_statusLabel setFont:[NSFont systemFontOfSize:12]];
        [_statusLabel setBezeled:NO];
        [_statusLabel setDrawsBackground:NO];
        [_statusLabel setEditable:NO];
        [_statusLabel setSelectable:NO];
        [_stepView addSubview:_statusLabel];
        
        // Progress bar
        _progressBar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(12, 146, 330, 16)];
        [_progressBar setStyle:NSProgressIndicatorBarStyle];
        [_progressBar setIndeterminate:NO];
        [_progressBar setMinValue:0.0];
        [_progressBar setMaxValue:100.0];
        [_progressBar setDoubleValue:0.0];
        [_stepView addSubview:_progressBar];
        
        // Log view (monospaced, inside bordered scroll view)
        NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(12, 12, 330, 124)];
        [scrollView setHasVerticalScroller:YES];
        [scrollView setBorderType:NSBezelBorder];
        
        _logView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 310, 124)];
        [_logView setString:NSLocalizedString(@"Ready to start installation...\n", @"")]; 
        [_logView setEditable:NO];
        [_logView setFont:[NSFont userFixedPitchFontOfSize:10]];
        
        [scrollView setDocumentView:_logView];
        [_stepView addSubview:scrollView];
    }
    return _stepView;
}

- (BOOL)canContinue
{
    return NO; // Never allow continue during installation
}

- (BOOL)canGoBack
{
    return NO;
}

- (BOOL)showsProgress
{
    return YES;
}

- (NSString *)continueButtonTitle
{
    return _installationCompleted ? NSLocalizedString(@"Done", @"") : NSLocalizedString(@"Continue", @"");
}

- (NSString *)finishButtonTitle
{
    return NSLocalizedString(@"Done", @"");
}

- (BOOL)isLastStep
{
    return _installationCompleted;
}

- (GSAssistantStepType)stepType
{
    return GSAssistantStepTypeProgress;
}

- (CGFloat)progressValue
{
    return _currentProgress;
}

- (void)updateProgress:(CGFloat)progress withTask:(NSString *)task
{
    NSDebugLLog(@"gwcomp", @"[DRIInstallationStep] *** updateProgress called: %.1f%% task: %@", progress * 100.0, task);
    
    _currentProgress = progress;
    if (task) {
        _currentTask = [task copy];
    }
    
    // Update the internal progress bar
    if (_progressBar) {
        [_progressBar setDoubleValue:progress * 100.0];
        [_progressBar setNeedsDisplay:YES]; // Force redraw
    } else {
        NSDebugLLog(@"gwcomp", @"[DRIInstallationStep] *** ERROR: _progressBar is nil!");
    }
    
    // Update status label
    if (_statusLabel && task) {
        [_statusLabel setStringValue:task];
        [_statusLabel setNeedsDisplay:YES]; // Force redraw
    } else if (!_statusLabel) {
        NSDebugLLog(@"gwcomp", @"[DRIInstallationStep] *** ERROR: _statusLabel is nil!");
    }
}

- (void)stepWillAppear
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: stepWillAppear");
    _installationCompleted = NO;
}

- (void)stepDidAppear
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: stepDidAppear - starting installation");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self startInstallation];
    });
}

- (void)setSelectedImageURL:(NSString *)url
{
    _selectedImageURL = [url copy];
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: set selected image URL: %@", url);
}

- (void)setNextBSDLinuxSetup:(DRINextBSDLinuxSetup *)setup
{
    [_linuxSetup setDelegate:nil];
    [setup retain];
    [_linuxSetup release];
    _linuxSetup = setup;
    [_linuxSetup setDelegate:self];
}

- (void)setController:(DRIController *)controller
{
    _controller = controller; // weak ref, owned by app
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: set controller reference");
}

- (void)startInstallation
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: startInstallation");
    
    if (_linuxSetup) {
        [self logMessage:NSLocalizedString(@"Setting up NextBSD's Linux root...", @"")];
        [_linuxSetup start];
        return;
    }
    
    if (!_selectedImageURL || [_selectedImageURL length] == 0) {
        [self logMessage:NSLocalizedString(@"✗ Error: No image URL provided", @"")]; 
        [self installationFailed:NSLocalizedString(@"No runtime image selected", @"")]; 
        return;
    }
    
    [self logMessage:NSLocalizedString(@"Starting Debian Runtime installation...", @"")]; 
    if (_statusLabel) { [_statusLabel setStringValue:NSLocalizedString(@"Starting download...", @"")]; }
    
    // Create download path
    NSString *tmp = NSTemporaryDirectory();
    _downloadPath = [[tmp stringByAppendingPathComponent:@"debian-runtime.img"] copy];
    
    [self logMessage:[NSString stringWithFormat:NSLocalizedString(@"Downloading from: %@", @""), _selectedImageURL]];
    [self logMessage:[NSString stringWithFormat:NSLocalizedString(@"Temporary file: %@", @""), _downloadPath]];
    
    // Start download
    [_downloader downloadFileFromURL:_selectedImageURL toPath:_downloadPath];
}

#pragma mark - DRIDownloaderDelegate

- (void)downloader:(id)downloader didStartDownloadWithExpectedSize:(long long)expectedSize
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: download started, expected size: %lld", expectedSize);
    [self logMessage:[NSString stringWithFormat:NSLocalizedString(@"Download started, expected size: %@", @""), [self formatFileSize:expectedSize]]];
    [self updateProgress:0.0 withTask:NSLocalizedString(@"Downloading runtime image...", @"")];
}

- (void)downloader:(id)downloader didUpdateProgress:(double)progress bytesDownloaded:(long long)bytesDownloaded
{
    // Download is 0-80% of total progress
    double overallProgress = progress * 0.8;
    
    NSString *statusText = [NSString stringWithFormat:NSLocalizedString(@"Downloading... %.1f%% (%@)", @""), 
                           progress * 100.0, [self formatFileSize:bytesDownloaded]];
    
    [self updateProgress:overallProgress withTask:statusText];
    
    if ((long long)(progress * 100) % 10 == 0) { // Log every 10%
        [self logMessage:[NSString stringWithFormat:NSLocalizedString(@"Downloaded %.0f%%", @""), progress * 100.0]];
    }
}

- (void)downloader:(id)downloader didCompleteWithFilePath:(NSString *)filePath
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: download completed: %@", filePath);
    [self logMessage:NSLocalizedString(@"✓ Download completed successfully", @"")]; 
    if (_statusLabel) { [_statusLabel setStringValue:NSLocalizedString(@"Download completed, starting installation...", @"")]; }
    if (_progressBar) { [_progressBar setDoubleValue:80.0]; }
    
    // Start system installation
    [self startSystemInstallation];
}

- (void)downloader:(id)downloader didFailWithError:(NSError *)error
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: download failed: %@", error.localizedDescription);
    [self logMessage:[NSString stringWithFormat:NSLocalizedString(@"✗ Download failed: %@", @""), error.localizedDescription]]; 
    [self installationFailed:[NSString stringWithFormat:NSLocalizedString(@"Download failed: %@", @""), error.localizedDescription]];
}

- (void)startSystemInstallation
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: startSystemInstallation");
    [self logMessage:NSLocalizedString(@"Starting system installation...", @"")]; 
    [_installer installRuntimeFromImagePath:_downloadPath];
}

#pragma mark - DRINextBSDLinuxSetupDelegate

- (void)linuxSetup:(DRINextBSDLinuxSetup *)setup
      didBeginStep:(NSString *)title
           atIndex:(NSUInteger)index
             count:(NSUInteger)count
{
    [self logMessage:title];
    [self updateProgress:(CGFloat)index / (CGFloat)count withTask:title];
}

- (void)linuxSetup:(DRINextBSDLinuxSetup *)setup didOutputLine:(NSString *)line
{
    [self logMessage:line];
}

- (void)linuxSetup:(DRINextBSDLinuxSetup *)setup didFinishWithError:(NSString *)error
{
    if (error) {
        [self installationFailed:error];
        return;
    }
    [self updateProgress:1.0 withTask:NSLocalizedString(@"Installation completed successfully!", @"")];
    _installationCompleted = YES;
    if (_controller) {
        NSString *message = NSLocalizedString(@"Linux programs can now be installed with apt and run as your user; they play sound through the current output.", @"");
        if ([setup installsFirefox]) {
            message = [message stringByAppendingFormat:NSLocalizedString(@"\n\nStart Firefox with %@", @""),
                [[setup rootPath] stringByAppendingPathComponent:@"usr/lib/firefox-esr/firefox-esr"]];
        }
        [_controller showInstallationSuccess:message];
    }
}

#pragma mark - DRIInstallerDelegate

- (void)installer:(id)installer didStartInstallationWithMessage:(NSString *)message
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: installer started: %@", message);
    [self logMessage:message]; 
    if (_statusLabel) { [_statusLabel setStringValue:message]; }
    if (_progressBar) { [_progressBar setDoubleValue:85.0]; }
}

- (void)installer:(id)installer didUpdateProgress:(NSString *)message
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: installer progress: %@", message);
    [self logMessage:message]; 
    if (_statusLabel) { [_statusLabel setStringValue:message]; }
    
    // Update progress (installation is 80-100% of total progress)
    if (_progressBar) {
        double currentProgress = [_progressBar doubleValue];
        if (currentProgress < 95.0) {
            [_progressBar setDoubleValue:currentProgress + 2.0];
        }
    }
}

- (void)installer:(id)installer didCompleteSuccessfully:(BOOL)success withMessage:(NSString *)message
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: installer completed: %@ - %@", success ? @"SUCCESS" : @"FAILED", message);
    
    if (success) {
        [self logMessage:[NSString stringWithFormat:@"✓ %@", message]]; 
        if (_statusLabel) { [_statusLabel setStringValue:NSLocalizedString(@"Installation completed successfully!", @"")]; }
        if (_progressBar) { [_progressBar setDoubleValue:100.0]; }
        
        // Clean up downloaded file
        if (_downloadPath && [[NSFileManager defaultManager] fileExistsAtPath:_downloadPath]) {
            [[NSFileManager defaultManager] removeItemAtPath:_downloadPath error:nil];
            [self logMessage:NSLocalizedString(@"Temporary file cleaned up", @"")]; 
        }
        
        [self logMessage:NSLocalizedString(@"\n=== INSTALLATION COMPLETED SUCCESSFULLY ===", @"")]; 
        [self logMessage:NSLocalizedString(@"The Debian runtime is now installed and ready to use.", @"")]; 
        
        // Show success page via controller
        if (_controller) {
            [_controller showInstallationSuccess:NSLocalizedString(@"Debian runtime has been installed successfully. You can now run Linux applications.", @"")];
        }
    } else {
        [self logMessage:[NSString stringWithFormat:@"✗ %@", message]]; 
        [self installationFailed:message];
    }
}

- (void)installationFailed:(NSString *)error
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: installation failed: %@", error);
    [self logMessage:[NSString stringWithFormat:NSLocalizedString(@"\n=== INSTALLATION FAILED ===\nError: %@", @""), error]]; 
    if (_statusLabel) { [_statusLabel setStringValue:NSLocalizedString(@"Installation failed", @"")]; }
    
    // Clean up downloaded file on failure
    if (_downloadPath && [[NSFileManager defaultManager] fileExistsAtPath:_downloadPath]) {
        [[NSFileManager defaultManager] removeItemAtPath:_downloadPath error:nil];
        [self logMessage:NSLocalizedString(@"Temporary file cleaned up", @"")]; 
    }
    
    // Show error page via controller
    if (_controller) {
        NSDebugLLog(@"gwcomp", @"DRIInstallationStep: calling controller showInstallationError");
        [_controller showInstallationError:error];
    } else {
        NSDebugLLog(@"gwcomp", @"DRIInstallationStep: ERROR - no controller reference to show error page");
    }
}

- (void)cancelInstallation
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: cancelInstallation called");
    
    // Cancel ongoing download
    if (_downloader && _downloader.isDownloading) {
        NSDebugLLog(@"gwcomp", @"DRIInstallationStep: canceling download");
        [_downloader cancelDownload];
        [self logMessage:NSLocalizedString(@"Download canceled by user", @"")]; 
    }
    
    // Cancel ongoing installation 
    if (_installer) {
        NSDebugLLog(@"gwcomp", @"DRIInstallationStep: canceling installation");
        [_installer cancelInstallation];
        [self logMessage:NSLocalizedString(@"Installation canceled by user", @"")]; 
    }
    
    // Clean up any temporary files
    if (_downloadPath && [[NSFileManager defaultManager] fileExistsAtPath:_downloadPath]) {
        NSError *error;
        if ([[NSFileManager defaultManager] removeItemAtPath:_downloadPath error:&error]) {
            NSDebugLLog(@"gwcomp", @"DRIInstallationStep: cleaned up temporary file: %@", _downloadPath);
            [self logMessage:NSLocalizedString(@"Temporary files cleaned up", @"")]; 
        } else {
            NSDebugLLog(@"gwcomp", @"DRIInstallationStep: failed to cleanup temporary file %@: %@", _downloadPath, error.localizedDescription);
        }
    }
    
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: cancellation complete");
}

- (void)notifyCompletion
{
    NSDebugLLog(@"gwcomp", @"DRIInstallationStep: notifyCompletion - user can proceed to next step");
    // The GSAssistantFramework will automatically detect canContinue change
}

- (void)logMessage:(NSString *)message
{
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    [formatter setDateFormat:@"HH:mm:ss"]; 
    NSString *timestamp = [formatter stringFromDate:[NSDate date]]; 
    NSString *logEntry = [NSString stringWithFormat:@"[%@] %@\n", timestamp, message];
    
    if (_logView) {
        // -insertText: is user typing and does nothing in a non-editable view.
        NSAttributedString *entry = [[NSAttributedString alloc] initWithString:logEntry
                                                                    attributes:[_logView typingAttributes]];
        [[_logView textStorage] appendAttributedString:entry];
        [entry release];
        // Scroll to bottom
        NSRange range = NSMakeRange([[_logView string] length], 0);
        [_logView scrollRangeToVisible:range];
    }
}

- (NSString *)formatFileSize:(long long)bytes
{
    if (bytes > 1000000000) {
        return [NSString stringWithFormat:@"%.1f GB", bytes / 1000000000.0];
    } else if (bytes > 1000000) {
        return [NSString stringWithFormat:@"%.1f MB", bytes / 1000000.0];
    } else {
        return [NSString stringWithFormat:@"%.1f KB", bytes / 1000.0];
    }
}

@end
