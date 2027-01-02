/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// InstallationSteps.h
// Installation Assistant - Disk-based System Installer Steps
//

#import <Foundation/Foundation.h>
#import "GSAssistantFramework.h"
#import "IAISORoute.h"

// ============================================================================
// Helper: get path to the correct installer script based on uname
// ============================================================================
NSString *IAInstallerScriptPath(void);
IAISORoute *IACheckISORoute(void);

// ============================================================================
// IAWelcomeDelegate - Callback when "Start from ISO file" changes
// ============================================================================
@protocol IAWelcomeDelegate <NSObject>
- (void)welcomeStep:(id)step didChooseISO:(BOOL)useISO;
@end

// ============================================================================
// IAWelcomeStep - Introduction screen
// ============================================================================
@interface IAWelcomeStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSButton *_isoCheckbox;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
@property (assign, nonatomic) id<IAWelcomeDelegate> delegate;
- (instancetype)initWithRoute:(IAISORoute *)route;
@end

// ============================================================================
// IALicenseStep - License agreement with checkbox
// ============================================================================
@interface IALicenseStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSTextView *_licenseTextView;
    NSButton *_agreeCheckbox;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
- (BOOL)userAgreedToLicense;
@end

// ============================================================================
// IADestinationStep - Choose installation destination
// ============================================================================
@interface IADestinationStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSPopUpButton *_destinationPopup;
    NSTextField *_spaceRequiredLabel;
    NSTextField *_spaceAvailableLabel;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
- (NSString *)selectedDestination;
@end

// ============================================================================
// IAOptionsStep - Choose optional components
// ============================================================================
@interface IAOptionsStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSButton *_installDevelopmentToolsCheckbox;
    NSButton *_installLinuxCompatibilityCheckbox;
    NSButton *_installDocumentationCheckbox;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
- (BOOL)installDevelopmentTools;
- (BOOL)installLinuxCompatibility;
- (BOOL)installDocumentation;
@end

// ============================================================================
// IADiskInfo - Model object for a physical disk
// ============================================================================
@interface IADiskInfo : NSObject
@property (copy, nonatomic) NSString *devicePath;
@property (copy, nonatomic) NSString *name;
@property (copy, nonatomic) NSString *diskDescription;
@property (assign, nonatomic) unsigned long long sizeBytes;
@property (copy, nonatomic) NSString *formattedSize;
// What the user sees, named as in Disk Utility: "256.0 GB Virtual Disk"
@property (copy, nonatomic) NSString *displayName;
@end

// ============================================================================
// IADiskSelectionDelegate - Callback when disk is selected
// ============================================================================
@protocol IADiskSelectionDelegate <NSObject>
- (void)diskSelectionStep:(id)step didSelectDisk:(IADiskInfo *)disk;
@end

// ============================================================================
// IADiskSelectionStep - Shows available physical disks in a table
// ============================================================================
@interface IADiskSelectionStep : NSObject <GSAssistantStepProtocol, NSTableViewDataSource, NSTableViewDelegate>
{
    NSView *_stepView;
    NSTableView *_tableView;
    NSMutableArray *_disks;
    NSTextField *_statusLabel;
    NSProgressIndicator *_spinner;
    NSMutableString *_diagnostics;
    BOOL _isLoading;
    NSView *_fileSystemRow;
    NSPopUpButton *_fileSystemPopup;
    NSTextField *_fileSystemHint;
    BOOL _useISO;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
@property (assign, nonatomic) id<IADiskSelectionDelegate> delegate;
- (IADiskInfo *)selectedDisk;
- (void)refreshDiskList;
/* nil to install the system; else the disk starts the live system from its
 * ISO file and these are the file systems to choose from. */
- (void)setISOFileSystems:(NSArray *)fileSystems;
/* "ufs", "zfs" or "fat32"; nil when installing. */
- (NSString *)selectedFileSystem;
@end

// ============================================================================
// IAConfirmStep - Confirm before erasing disk
// ============================================================================
@interface IAConfirmStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSButton *_confirmCheckbox;
    NSTextField *_warningLabel;
    NSTextField *_diskInfoLabel;
    NSTextField *_isoNoteLabel;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
- (void)updateWithDisk:(IADiskInfo *)disk ISOFileSystem:(NSString *)fileSystemOrNil;
@end

// ============================================================================
// IALogWindowController - Separate window for installer log output
// ============================================================================
@interface IALogWindowController : NSWindowController
{
    NSScrollView *_scrollView;
    NSTextView *_logView;
}
- (void)appendLog:(NSString *)text;
- (void)clearLog;
@end

// ============================================================================
// IAInstallProgressDelegate - Callback for installation progress
// ============================================================================
@protocol IAInstallProgressDelegate <NSObject>
- (void)installProgressDidFinish:(BOOL)success;
@end

// ============================================================================
// IAInstallProgressStep - Runs the installer script as NSTask
// ============================================================================
@interface IAInstallProgressStep : NSObject <GSAssistantStepProtocol>
{
    NSView *_stepView;
    NSProgressIndicator *_progressBar;
    NSTextField *_detailLabel;
    NSTextField *_etaLabel;
    NSTask *_installerTask;
    NSPipe *_outputPipe;
    NSMutableString *_lineBuffer;
    NSTimer *_etaTimer;
    BOOL _isRunning;
    BOOL _isFinished;
    BOOL _wasSuccessful;
    NSDate *_startTime;
    double _currentPercent;
}
@property (copy, nonatomic) NSString *stepTitle;
@property (copy, nonatomic) NSString *stepDescription;
@property (assign, nonatomic) id<IAInstallProgressDelegate> delegate;
@property (retain, nonatomic) IALogWindowController *logWindowController;
/* A file system makes a disk that starts from the ISO file; nil installs. */
- (void)startInstallationToDisk:(IADiskInfo *)disk fileSystem:(NSString *)fileSystemOrNil;
- (BOOL)isFinished;
- (BOOL)wasSuccessful;
@end
