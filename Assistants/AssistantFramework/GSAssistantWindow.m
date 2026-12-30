/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "GSAssistantFramework.h"
#import "AppearanceMetrics.h"
#import "GSAssistantLocalization.h"
#import <GNUstepGUI/GSTheme.h>

// Layout constants implementation
const CGFloat GSAssistantDefaultWindowWidth = 700.0;
const CGFloat GSAssistantDefaultWindowHeight = 500.0;
const CGFloat GSAssistantInstallerWindowWidth = 620.0;
const CGFloat GSAssistantInstallerWindowHeight = 460.0;
const CGFloat GSAssistantInstallerSidebarWidth = 170.0;
const CGFloat GSAssistantInstallerButtonAreaHeight = 60.0;
static const CGFloat GSAssistantBackgroundOpacity = 0.24;
// An assistant's own background picture is fitted into a square of this
// size (points).
static const CGFloat GSAssistantBackgroundMaxSize = 320.0;
// The shared picture is a figure cut at the chest: it spans the whole
// height so the head is not cut off, and this part of its width lies left
// of the window so it does not crowd the step list.
static const CGFloat GSAssistantSharedBackgroundHiddenFraction = 0.4;
// The step title is the topmost element of the content area and the card
// starts a control gap below it; the step list lines up with the card.
static const CGFloat GSAssistantInstallerTitleHeight = 26.0;
static const CGFloat GSAssistantInstallerCardTopInset =
  METRICS_CONTENT_TOP_MARGIN + GSAssistantInstallerTitleHeight + METRICS_SPACE_8;

// Legacy constants for compatibility
static const CGFloat GSAssistantWindowMinWidth = 600.0;
static const CGFloat GSAssistantWindowMinHeight = 450.0;

// Helper view for colored backgrounds (GNUstep compatible)
@interface GSColoredBackgroundView : NSView
@property (nonatomic, strong) NSColor *backgroundColor;
@end

@implementation GSColoredBackgroundView
- (void)drawRect:(NSRect)rect {
    if (_backgroundColor) {
        [_backgroundColor setFill];
        NSRectFill(rect);
    }
    [super drawRect:rect];
}
@end

// Rectangular translucent card view for installer content area (no rounded corners)
@interface GSInstallerCardView : NSView
@property (nonatomic, strong) NSColor *fillColor;   // With alpha, e.g., white 0.90–0.92
@property (nonatomic, strong) NSColor *strokeColor; // Light gray stroke
@property (nonatomic, assign) CGFloat cornerRadius; // kept for compatibility, set to 0.0
@end

@implementation GSInstallerCardView
- (instancetype)initWithFrame:(NSRect)frameRect {
    if ((self = [super initWithFrame:frameRect])) {
        _fillColor = [NSColor colorWithCalibratedWhite:1.0 alpha:0.33];
        _strokeColor = [NSColor colorWithCalibratedWhite:0.72 alpha:1.0];
        _cornerRadius = 0.0;
    }
    return self;
}
- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSRect bounds = self.bounds;
    NSBezierPath *path = [NSBezierPath bezierPathWithRect:NSInsetRect(bounds, 0.5, 0.5)];
    [_fillColor setFill];
    [path fill];
    [_strokeColor setStroke];
    [path setLineWidth:1.0];
    [path stroke];
}
@end

/* The window's content view, with the background picture in its lower left
 * corner.  It is the content view rather than a sibling behind the steps
 * because a view invalidated on its own (unhidden, say) is redrawn without
 * the views lying on top of it: a sibling would paint over the step title,
 * while every redraw of the content view repaints its subviews too. */
@interface GSAssistantBackgroundView : NSView
@property (nonatomic, strong) NSImage *image;
@property (nonatomic, assign) BOOL isSharedImage;
@property (nonatomic, assign) BOOL showsImage;
@end

@implementation GSAssistantBackgroundView
- (BOOL)isOpaque {
    return YES;
}
- (void)setShowsImage:(BOOL)showsImage {
    if (showsImage != _showsImage) {
        _showsImage = showsImage;
        [self setNeedsDisplay:YES];
    }
}
- (void)drawRect:(NSRect)dirtyRect {
    // Drawing the translucent picture over what is already there would
    // darken it a little more with every partial redraw
    [[GSTheme theme] drawWindowBackground:dirtyRect view:self];
    NSSize imageSize = [_image size];
    if (!_showsImage || imageSize.width <= 0.0 || imageSize.height <= 0.0) {
        return;
    }
    NSRect target;
    if (_isSharedImage) {
        CGFloat fit = NSHeight([self bounds]) / imageSize.height;
        CGFloat width = imageSize.width * fit;
        target = NSMakeRect(-width * GSAssistantSharedBackgroundHiddenFraction, 0.0,
                            width, imageSize.height * fit);
    } else {
        CGFloat fit = MIN(GSAssistantBackgroundMaxSize / imageSize.width,
                          GSAssistantBackgroundMaxSize / imageSize.height);
        target = NSMakeRect(0.0, 0.0, imageSize.width * fit, imageSize.height * fit);
    }
    // Snapped to whole device pixels so the edges stay crisp at
    // fractional scale factors such as 1.5
    target = [self centerScanRect:target];
    // The pulsing default button redraws its strip many times a second;
    // scaling the large picture there for nothing would cost CPU
    if (!NSIntersectsRect(target, dirtyRect)) {
        return;
    }
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    NSImageInterpolation oldInterpolation = [context imageInterpolation];
    // The picture has many more pixels than it is drawn with even at
    // scale 2; only the best filter downsamples it without aliasing
    [context setImageInterpolation:NSImageInterpolationHigh];
    [_image drawInRect:target
              fromRect:NSZeroRect
#if defined(NSCompositingOperationSourceOver)
             operation:NSCompositingOperationSourceOver
#else
             operation:NSCompositeSourceOver
#endif
              fraction:GSAssistantBackgroundOpacity];
    [context setImageInterpolation:oldInterpolation];
}
@end

#import "GSStepBulletView.h"
#import "GSStepViewLayout.h"

@interface GSAssistantWindow ()

@property (nonatomic, strong) NSView *contentView;
@property (nonatomic, strong) NSView *sidebarView;
@property (nonatomic, strong) NSView *mainContentView;
@property (nonatomic, strong) NSView *stepContentView;
@property (nonatomic, strong) NSView *footerView;
@property (nonatomic, strong) NSView *navigationView;

// Sidebar elements
@property (nonatomic, strong) NSImageView *sidebarImageView;
@property (nonatomic, strong) NSMutableArray<NSView *> *stepLabels;

// Main content elements
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nonatomic, strong) NSTextField *stepTitleLabel;
@property (nonatomic, strong) NSTextField *stepDescriptionLabel;

// Navigation elements
@property (nonatomic, strong) NSButton *backButton;
@property (nonatomic, strong) NSButton *continueButton;
@property (nonatomic, strong) NSButton *cancelButton;
@property (nonatomic, strong) NSButton *optionsButton; // For installer layout

@property (nonatomic, strong) NSMutableArray<id<GSAssistantStepProtocol>> *stepsArray;
@property (nonatomic, assign) NSInteger currentIndex;

// Layout properties
@property (nonatomic, assign) CGFloat windowWidth;
@property (nonatomic, assign) CGFloat windowHeight;

// Installer layout views
@property (nonatomic, strong) NSView *installerButtonAreaView;
@property (nonatomic, strong) NSMutableArray<NSView *> *stepIndicatorViews;

// New: installer content card & watermark/title refs
@property (nonatomic, strong) GSInstallerCardView *installerContentCardView;
@property (nonatomic, strong) GSAssistantBackgroundView *backgroundView;
@property (nonatomic, strong) NSTextField *installerStepTitleField;
@property (nonatomic, strong) NSTextField *installerStepDescriptionField;
/* The view of a step that fills the window, while it is shown. */
@property (nonatomic, strong) NSView *fullWindowStepView;

/* While an error page is shown it stands in for the current step, which
 * stays the current index so the sidebar marks the step that failed. */
@property (nonatomic, strong) id<GSAssistantStepProtocol> errorStep;
@property (nonatomic, assign) NSInteger errorReturnIndex;

@end

@implementation GSAssistantWindow

#pragma mark - Shared main menu

+ (void)setupMainMenu
{
  /* Assistants are single-window apps, but they still get the standard menu
   * bar so Hide, Quit, the editing shortcuts and Minimize work as they do
   * everywhere else.  An assistant that builds its own menu keeps it. */
  if ([NSApp mainMenu] != nil)
    return;

  /* GNUstep's menu organizer looks the application menu up by this exact
   * title and inserts a second, empty one when it does not find it, so use
   * the same name it uses. */
  NSString *appName = [[[NSBundle mainBundle] localizedInfoDictionary]
                          objectForKey: @"ApplicationName"];
  if (appName == nil)
    appName = [[NSProcessInfo processInfo] processName];

  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle: appName];

  NSMenu *appMenu = [[NSMenu alloc] initWithTitle: appName];
  [appMenu addItemWithTitle: [NSString stringWithFormat:
                               GSAFLocalizedString(@"About %@", @"About menu item"), appName]
                     action: @selector(orderFrontStandardAboutPanel:)
              keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: [NSString stringWithFormat:
                               GSAFLocalizedString(@"Hide %@", @"Hide menu item"), appName]
                     action: @selector(hide:)
              keyEquivalent: @"h"];
  NSMenuItem *hideOthers = (NSMenuItem *)[appMenu addItemWithTitle:
                              GSAFLocalizedString(@"Hide Others", @"Hide Others menu item")
                                              action: @selector(hideOtherApplications:)
                                       keyEquivalent: @"h"];
  [hideOthers setKeyEquivalentModifierMask: (NSCommandKeyMask | NSAlternateKeyMask)];
  [appMenu addItemWithTitle: GSAFLocalizedString(@"Show All", @"Show All menu item")
                     action: @selector(unhideAllApplications:)
              keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: [NSString stringWithFormat:
                               GSAFLocalizedString(@"Quit %@", @"Quit menu item"), appName]
                     action: @selector(terminate:)
              keyEquivalent: @"q"];
  NSMenuItem *appItem = (NSMenuItem *)[mainMenu addItemWithTitle: appName
                                            action: NULL
                                     keyEquivalent: @""];
  [mainMenu setSubmenu: appMenu forItem: appItem];

  NSString *editTitle = GSAFLocalizedString(@"Edit", @"Edit menu title");
  NSMenu *editMenu = [[NSMenu alloc] initWithTitle: editTitle];
  [editMenu addItemWithTitle: GSAFLocalizedString(@"Undo", @"Undo menu item")
                      action: @selector(undo:) keyEquivalent: @"z"];
  [editMenu addItemWithTitle: GSAFLocalizedString(@"Redo", @"Redo menu item")
                      action: @selector(redo:) keyEquivalent: @"Z"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: GSAFLocalizedString(@"Cut", @"Cut menu item")
                      action: @selector(cut:) keyEquivalent: @"x"];
  [editMenu addItemWithTitle: GSAFLocalizedString(@"Copy", @"Copy menu item")
                      action: @selector(copy:) keyEquivalent: @"c"];
  [editMenu addItemWithTitle: GSAFLocalizedString(@"Paste", @"Paste menu item")
                      action: @selector(paste:) keyEquivalent: @"v"];
  [editMenu addItemWithTitle: GSAFLocalizedString(@"Select All", @"Select All menu item")
                      action: @selector(selectAll:) keyEquivalent: @"a"];
  NSMenuItem *editItem = (NSMenuItem *)[mainMenu addItemWithTitle: editTitle
                                             action: NULL
                                      keyEquivalent: @""];
  [mainMenu setSubmenu: editMenu forItem: editItem];

  NSString *windowTitle = GSAFLocalizedString(@"Window", @"Window menu title");
  NSMenu *windowMenu = [[NSMenu alloc] initWithTitle: windowTitle];
  [windowMenu addItemWithTitle: GSAFLocalizedString(@"Minimize", @"Minimize menu item")
                        action: @selector(performMiniaturize:) keyEquivalent: @"m"];
  [windowMenu addItemWithTitle: GSAFLocalizedString(@"Zoom", @"Zoom menu item")
                        action: @selector(performZoom:) keyEquivalent: @""];
  [windowMenu addItemWithTitle: GSAFLocalizedString(@"Close", @"Close menu item")
                        action: @selector(performClose:) keyEquivalent: @"w"];
  NSMenuItem *windowItem = (NSMenuItem *)[mainMenu addItemWithTitle: windowTitle
                                               action: NULL
                                        keyEquivalent: @""];
  [mainMenu setSubmenu: windowMenu forItem: windowItem];
  [NSApp setWindowsMenu: windowMenu];

  [NSApp setMainMenu: mainMenu];
}

#pragma mark - Properties

- (NSMutableArray<id<GSAssistantStepProtocol>> *)steps {
    return _stepsArray;
}

- (NSInteger)currentStepIndex {
    return _currentIndex;
}

#pragma mark - Initialization

- (instancetype)init {
    return [self initWithAssistantTitle:nil icon:nil steps:@[]];
}

- (instancetype)initWithSteps:(NSArray<id<GSAssistantStepProtocol>> *)steps {
    return [self initWithAssistantTitle:nil icon:nil steps:steps];
}

- (instancetype)initWithAssistantTitle:(NSString *)title 
                                  icon:(NSImage *)icon
                                 steps:(NSArray<id<GSAssistantStepProtocol>> *)steps {
    // Use default layout style for backward compatibility
    return [self initWithLayoutStyle:GSAssistantLayoutStyleDefault 
                               title:title 
                                icon:icon 
                               steps:steps];
}

- (instancetype)initWithLayoutStyle:(GSAssistantLayoutStyle)layoutStyle
                               title:(nullable NSString *)title 
                                icon:(nullable NSImage *)icon
                               steps:(NSArray<id<GSAssistantStepProtocol>> *)steps {
    
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Initializing with layout style %ld, title: '%@', steps count: %lu", 
          (long)layoutStyle, title, (unsigned long)steps.count);

    // Determine window dimensions based on layout style
    CGFloat windowWidth, windowHeight;
    NSUInteger styleMask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
    
    switch (layoutStyle) {
        case GSAssistantLayoutStyleInstaller:
            windowWidth = GSAssistantInstallerWindowWidth;
            windowHeight = GSAssistantInstallerWindowHeight;
            // Installer windows are not resizable
            break;
            
        case GSAssistantLayoutStyleDefault:
        default:
            windowWidth = GSAssistantDefaultWindowWidth;
            windowHeight = GSAssistantDefaultWindowHeight;
            styleMask |= NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
            break;
    }
    
    NSRect windowFrame = NSMakeRect(0, 0, windowWidth, windowHeight);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:windowFrame
                                                   styleMask:styleMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
    
        self = [super initWithWindow:window];
    if (self) {
        _layoutStyle = layoutStyle;
        _windowWidth = windowWidth;
        _windowHeight = windowHeight;
        _assistantTitle = [title copy];
        _assistantIcon = icon;

        /* Unless the assistant built its own, give it the standard menu bar. */
        [GSAssistantWindow setupMainMenu];

        _stepsArray = [[NSMutableArray alloc] initWithArray:steps];
        _currentIndex = 0;
        _showsProgressBar = (layoutStyle == GSAssistantLayoutStyleDefault);
        _allowsCancel = YES;
        _terminatesApplicationOnClose = YES;
        _showsSidebar = (layoutStyle == GSAssistantLayoutStyleInstaller);
        _showsStepIndicators = (layoutStyle == GSAssistantLayoutStyleInstaller);
        _stepIndicatorViews = [[NSMutableArray alloc] init];

        if (icon) {
            [window setMiniwindowImage:icon];
        }

        // Set assistant window reference for all steps that support it
        for (id<GSAssistantStepProtocol> step in _stepsArray) {
            if ([step isKindOfClass:[GSAssistantStep class]]) {
                GSAssistantStep *assistantStep = (GSAssistantStep *)step;
                assistantStep.assistantWindow = self;
            } else if ([step respondsToSelector:@selector(setAssistantWindow:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                [step performSelector:@selector(setAssistantWindow:) withObject:self];
#pragma clang diagnostic pop
            }
        }

        [self setupWindow];
        [self setupViews];
        if (_stepsArray.count > 0) {
            [self showCurrentStep];
        }
    }

    return self;
}

#pragma mark - Window Setup

- (void)setupWindow {
    NSWindow *window = self.window;
    window.title = _assistantTitle ?: GSAFLocalizedString(@"Setup Assistant", @"Default assistant window title");
    
    /* Window size constraints are in the window's base coordinate system,
     * which is device pixels, while GSAssistantInstallerWindowWidth/Height are
     * point constants.  Handing the point constants to minSize/maxSize clamps
     * the window down to those pixel dimensions once it is mapped: at
     * GSScaleFactor 1.2 the 620x460 point window became a 620x460 *pixel*
     * window, every subview laid out for 620 points overflowed it and the
     * Continue button ended up outside the window altogether. */
    if (_layoutStyle == GSAssistantLayoutStyleInstaller) {
        NSSize frameSize = [window frame].size;
        window.minSize = frameSize;
        window.maxSize = frameSize;
    } else {
        CGFloat scale = [window userSpaceScaleFactor];
        if (scale <= 0.0) scale = 1.0;
        window.minSize = NSMakeSize(GSAssistantWindowMinWidth * scale,
                                    GSAssistantWindowMinHeight * scale);
    }
    
    [window center];
    
    // Make sure the application quits when window is closed
    [window setReleasedWhenClosed:YES];
    window.delegate = self;
    
    // Opaque window background so semi-transparent card views blend against it, not the desktop
    [window setBackgroundColor:[NSColor windowBackgroundColor]];
    
    _backgroundView = [[GSAssistantBackgroundView alloc]
                          initWithFrame:NSMakeRect(0, 0, _windowWidth, _windowHeight)];
    _contentView = _backgroundView;
    window.contentView = _contentView;
    
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Window setup complete with layout style %ld, size: %.0fx%.0f", 
          (long)_layoutStyle, _windowWidth, _windowHeight);
}

- (void)setupViews {
    if (_layoutStyle == GSAssistantLayoutStyleInstaller) {
        [self setupInstallerLayout];
    } else {
        [self setupDefaultLayout];
    }
}

- (void)setupDefaultLayout {
    [self setupSidebarView];
    [self setupMainContentView];
    [self setupFooterView];
}

- (void)setupInstallerLayout {
    [self setupInstallerSidebarView];
    [self setupInstallerContentView];
    [self setupInstallerButtonArea];
}

- (void)setupSidebarView {
    _sidebarView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 180, 500)];
    [_contentView addSubview:_sidebarView];
    
    // Add separator line
    NSView *separator = [[NSView alloc] initWithFrame:NSMakeRect(179, 0, 1, 500)];
    [_contentView addSubview:separator];
    
    // Background image area
    _sidebarImageView = [[NSImageView alloc] initWithFrame:NSMakeRect(10, 150, 160, 200)];
    _sidebarImageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _sidebarImageView.alphaValue = 0.08;
    [_sidebarView addSubview:_sidebarImageView];
    
    // Initialize step labels array
    _stepLabels = [[NSMutableArray alloc] init];
    
    // Create step indicators
    CGFloat currentY = 400;
    for (NSUInteger i = 0; i < _stepsArray.count; i++) {
        id<GSAssistantStepProtocol> step = _stepsArray[i];
        
        NSView *stepContainer = [[NSView alloc] initWithFrame:NSMakeRect(15, currentY, 150, 30)];
        
        // Step number
        NSTextField *stepNumber = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 5, 20, 20)];
        stepNumber.editable = NO;
        stepNumber.selectable = NO;
        stepNumber.bordered = NO;
        stepNumber.drawsBackground = NO;
        stepNumber.backgroundColor = [NSColor clearColor];
        stepNumber.font = [NSFont boldSystemFontOfSize:11.0];
        stepNumber.stringValue = [NSString stringWithFormat:@"%lu", (unsigned long)(i+1)];
        stepNumber.textColor = [NSColor colorWithCalibratedRed:0.2 green:0.2 blue:0.2 alpha:1.0];
        stepNumber.alignment = NSCenterTextAlignment;
        [stepContainer addSubview:stepNumber];
        
        // Step title
        NSTextField *stepLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(25, 5, 125, 20)];
        stepLabel.editable = NO;
        stepLabel.selectable = NO;
        stepLabel.bordered = NO;
        stepLabel.drawsBackground = NO;
        stepLabel.backgroundColor = [NSColor clearColor];
        stepLabel.font = [NSFont systemFontOfSize:12.0];
        stepLabel.stringValue = [step stepTitle];
        stepLabel.textColor = [NSColor colorWithCalibratedRed:0.25 green:0.25 blue:0.25 alpha:1.0];
        [stepContainer addSubview:stepLabel];
        
        [_sidebarView addSubview:stepContainer];
        [_stepLabels addObject:stepContainer];
        
        currentY -= 35;
    }
}

- (void)setupMainContentView {
    _mainContentView = [[NSView alloc] initWithFrame:NSMakeRect(180, 60, 520, 380)];
    [_contentView addSubview:_mainContentView];
    
    // Main title
    _titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(30, 296, 460, 30)];
    _titleLabel.editable = NO;
    _titleLabel.selectable = NO;
    _titleLabel.bordered = NO;
    _titleLabel.bezeled = NO;
    _titleLabel.drawsBackground = NO;
    _titleLabel.backgroundColor = [NSColor clearColor];
    _titleLabel.font = [NSFont boldSystemFontOfSize:20.0];
    _titleLabel.stringValue = _assistantTitle ?: GSAFLocalizedString(@"Setup Assistant", @"Default assistant window title");
    [_mainContentView addSubview:_titleLabel];
    
    // Step title
    _stepTitleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(30, 212, 420, 24)];
    _stepTitleLabel.editable = NO;
    _stepTitleLabel.selectable = NO;
    _stepTitleLabel.bordered = NO;
    _stepTitleLabel.bezeled = NO;
    _stepTitleLabel.drawsBackground = NO;
    _stepTitleLabel.backgroundColor = [NSColor clearColor];
    _stepTitleLabel.font = [NSFont boldSystemFontOfSize:16.0];
    [_mainContentView addSubview:_stepTitleLabel];
    
    // Step description
    _stepDescriptionLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(30, 236, 430, 20)];
    _stepDescriptionLabel.editable = NO;
    _stepDescriptionLabel.selectable = NO;
    _stepDescriptionLabel.bordered = NO;
    _stepDescriptionLabel.bezeled = NO;
    _stepDescriptionLabel.drawsBackground = NO;
    _stepDescriptionLabel.backgroundColor = [NSColor clearColor];
    _stepDescriptionLabel.font = [NSFont systemFontOfSize:13.0];
    _stepDescriptionLabel.textColor = [NSColor colorWithCalibratedRed:0.4 green:0.4 blue:0.4 alpha:1.0];
    [_mainContentView addSubview:_stepDescriptionLabel];
    
    // Step content area
    _stepContentView = [[NSView alloc] initWithFrame:NSMakeRect(30, 20, 460, 190)];
    [_mainContentView addSubview:_stepContentView];
}

- (void)setupFooterView {
    _footerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 700, 60)];
    [_contentView addSubview:_footerView];
    
    // Top border
    NSView *topBorder = [[NSView alloc] initWithFrame:NSMakeRect(0, 59, 700, 1)];
    [_footerView addSubview:topBorder];
    
    [self setupNavigationView];
}

- (void)setupNavigationView {
    _navigationView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 700, 60)];
    [_footerView addSubview:_navigationView];
    
    // Cancel button with standard margins and height (20px from bottom)
    _cancelButton = [[NSButton alloc] initWithFrame:NSMakeRect(24, 20, 85, 24)];
    _cancelButton.title = GSAFLocalizedString(@"Cancel", @"Cancel button title");
    _cancelButton.bezelStyle = NSRoundedBezelStyle;
    _cancelButton.target = self;
    _cancelButton.action = @selector(cancelButtonClicked:);
    [_navigationView addSubview:_cancelButton];
    
    // Back button with standard spacing and height (20px from bottom)
    _backButton = [[NSButton alloc] initWithFrame:NSMakeRect(494, 20, 85, 24)];
    _backButton.title = GSAFLocalizedString(@"Go Back", @"Go back button title");
    _backButton.bezelStyle = NSRoundedBezelStyle;
    _backButton.target = self;
    _backButton.action = @selector(backButtonClicked:);
    [_navigationView addSubview:_backButton];
    
    // Continue button - standard height and spacing (20px from bottom)
    _continueButton = [[NSButton alloc] initWithFrame:NSMakeRect(591, 20, 85, 24)];
    _continueButton.title = GSAFLocalizedString(@"Continue", @"Continue button title");
    _continueButton.bezelStyle = NSRoundedBezelStyle;
    _continueButton.target = self;
    _continueButton.keyEquivalent = @"\r";
    _continueButton.action = @selector(continueButtonClicked:);
    _continueButton.enabled = NO; // Disabled by default until step allows it
    [_navigationView addSubview:_continueButton];
}

#pragma mark - Button Actions

- (void)cancelButtonClicked:(id)sender {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Cancel button clicked from default layout");
    [self cancelAssistant];
}

- (void)backButtonClicked:(id)sender {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Back button clicked from default layout");
    [self goToPreviousStep];
}

- (void)continueButtonClicked:(id)sender {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Continue button clicked from default layout");
    [self continueFromCurrentStep];
}

#pragma mark - Step Management

- (void)addStep:(id<GSAssistantStepProtocol>)step {
    [_stepsArray addObject:step];

    // Set assistant window reference for all steps that support it
    if ([step isKindOfClass:[GSAssistantStep class]]) {
        GSAssistantStep *assistantStep = (GSAssistantStep *)step;
        assistantStep.assistantWindow = self;
    } else if ([step respondsToSelector:@selector(setAssistantWindow:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        [step performSelector:@selector(setAssistantWindow:) withObject:self];
#pragma clang diagnostic pop
    }
}

- (void)insertStep:(id<GSAssistantStepProtocol>)step atIndex:(NSInteger)index {
    [_stepsArray insertObject:step atIndex:index];

    // Set assistant window reference for all steps that support it
    if ([step isKindOfClass:[GSAssistantStep class]]) {
        GSAssistantStep *assistantStep = (GSAssistantStep *)step;
        assistantStep.assistantWindow = self;
    } else if ([step respondsToSelector:@selector(setAssistantWindow:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        [step performSelector:@selector(setAssistantWindow:) withObject:self];
#pragma clang diagnostic pop
    }
}

- (void)removeStepAtIndex:(NSInteger)index {
    if (index >= 0 && (NSUInteger)index < _stepsArray.count) {
        [_stepsArray removeObjectAtIndex:index];
        if ((NSUInteger)_currentIndex >= _stepsArray.count) {
            _currentIndex = _stepsArray.count - 1;
        }
    }
}

- (void)removeStep:(id<GSAssistantStepProtocol>)step {
    NSInteger index = [_stepsArray indexOfObject:step];
    if (index != NSNotFound) {
        [self removeStepAtIndex:index];
    }
}

- (id<GSAssistantStepProtocol>)currentStep {
    if (_errorStep != nil) {
        return _errorStep;
    }
    if (_currentIndex >= 0 && (NSUInteger)_currentIndex < _stepsArray.count) {
        return _stepsArray[_currentIndex];
    }
    return nil;
}

#pragma mark - Navigation

- (void)showCurrentStep {
    id<GSAssistantStepProtocol> step = [self currentStep];
    if (!step) return;
    
    // Notify delegate
    if ([self.delegate respondsToSelector:@selector(assistantWindow:willShowStep:)]) {
        [self.delegate assistantWindow:self willShowStep:step];
    }
    
    // Call step lifecycle methods
    if ([step respondsToSelector:@selector(stepWillAppear)]) {
        [step stepWillAppear];
    }
    
    // Update UI based on layout style
    if (_layoutStyle == GSAssistantLayoutStyleInstaller) {
        [self setupInstallerStepContent];
        [self updateInstallerStepIndicators];
        [self updateInstallerNavigationButtons];
    } else {
        [self updateStepInfo];
        [self showStepView:step];
        [self updateSidebarHighlighting];
        [self updateDefaultNavigationButtons];
    }
    
    // Call step lifecycle methods
    if ([step respondsToSelector:@selector(stepDidAppear)]) {
        [step stepDidAppear];
    }
    
    // Notify delegate
    if ([self.delegate respondsToSelector:@selector(assistantWindow:didShowStep:)]) {
        [self.delegate assistantWindow:self didShowStep:step];
    }
}

- (void)showStepView:(id<GSAssistantStepProtocol>)step {
    // Remove current step view
    for (NSView *subview in _stepContentView.subviews) {
        [subview removeFromSuperview];
    }
    
    // Add new step view
    NSView *stepView = [step stepView];
    if (stepView) {
        NSRect stepFrame = stepView.frame;
        CGFloat centeredX = (460 - stepFrame.size.width) / 2;  // Updated for new content area width
        CGFloat centeredY = (190 - stepFrame.size.height) / 2; // Updated for new content area height
        
        if (centeredX < 0) centeredX = 0;
        if (centeredY < 0) centeredY = 0;
        
        stepView.frame = NSMakeRect(centeredX, centeredY, stepFrame.size.width, stepFrame.size.height);
        [_stepContentView addSubview:stepView];
    }
}

- (void)updateSidebarHighlighting {
    for (NSInteger i = 0; i < (NSInteger)_stepLabels.count; i++) {
        NSView *stepContainer = _stepLabels[i];
        
        NSTextField *numberLabel = nil;
        NSTextField *titleLabel = nil;
        
        for (NSView *subview in stepContainer.subviews) {
            if ([subview isKindOfClass:[NSTextField class]]) {
                NSTextField *textField = (NSTextField *)subview;
                if (textField.frame.origin.x < 15) {
                    numberLabel = textField;
                } else {
                    titleLabel = textField;
                }
            }
        }
        
        if (i < _currentIndex) {
            // Completed step
            if (numberLabel) {
                numberLabel.textColor = [NSColor colorWithCalibratedRed:0.6 green:0.6 blue:0.6 alpha:1.0];
                numberLabel.font = [NSFont systemFontOfSize:11.0];
            }
            if (titleLabel) {
                titleLabel.textColor = [NSColor colorWithCalibratedRed:0.6 green:0.6 blue:0.6 alpha:1.0];
                titleLabel.font = [NSFont systemFontOfSize:12.0];
            }
        } else if (i == _currentIndex) {
            // Current step
            if (numberLabel) {
                numberLabel.textColor = [NSColor colorWithCalibratedRed:0.0 green:0.0 blue:0.0 alpha:1.0];
                numberLabel.font = [NSFont boldSystemFontOfSize:11.0];
            }
            if (titleLabel) {
                titleLabel.textColor = [NSColor colorWithCalibratedRed:0.0 green:0.0 blue:0.0 alpha:1.0];
                titleLabel.font = [NSFont boldSystemFontOfSize:12.0];
            }
        } else {
            // Future step
            if (numberLabel) {
                numberLabel.textColor = [NSColor colorWithCalibratedRed:0.4 green:0.4 blue:0.4 alpha:1.0];
                numberLabel.font = [NSFont systemFontOfSize:11.0];
            }
            if (titleLabel) {
                titleLabel.textColor = [NSColor colorWithCalibratedRed:0.4 green:0.4 blue:0.4 alpha:1.0];
                titleLabel.font = [NSFont systemFontOfSize:12.0];
            }
        }
    }
}

/* Continue clicked: the page may hold it, see stepShouldContinue. An error
 * page has nothing to ask. */
- (void)continueFromCurrentStep {
    id<GSAssistantStepProtocol> step = _errorStep == nil ? [self currentStep] : nil;
    if ([step respondsToSelector:@selector(stepShouldContinue)] && ![step stepShouldContinue]) {
        return;
    }
    [self goToNextStep];
}

- (void)goToNextStep {
    if (_errorStep != nil) {
        [self finishAssistant];
        return;
    }
    if ((NSUInteger)_currentIndex < _stepsArray.count - 1) {
        _currentIndex++;
        [self showCurrentStep];
    } else {
        [self finishAssistant];
    }
}

- (void)goToPreviousStep {
    if (_errorStep != nil) {
        if (_errorReturnIndex != NSNotFound) {
            _errorStep = nil;
            _currentIndex = _errorReturnIndex;
            [self showCurrentStep];
        }
        return;
    }
    if (_currentIndex > 0) {
        _currentIndex--;
        [self showCurrentStep];
    }
}

- (void)goToStepAtIndex:(NSInteger)index {
    if (index >= 0 && (NSUInteger)index < _stepsArray.count && index != _currentIndex) {
        _currentIndex = index;
        [self showCurrentStep];
    }
}

- (void)finishAssistant {
    if ([self.delegate respondsToSelector:@selector(assistantWindow:didFinishWithResult:)]) {
        [self.delegate assistantWindow:self didFinishWithResult:YES];
    }
    if ([self.delegate respondsToSelector:@selector(assistantWindowWillFinish:)]) {
        [self.delegate assistantWindowWillFinish:self];
    }
    if ([self.delegate respondsToSelector:@selector(assistantWindowDidFinish:)]) {
        [self.delegate assistantWindowDidFinish:self];
    }
    [self close];
}

- (void)cancelAssistant {
    BOOL shouldCancel = YES;
    if ([self.delegate respondsToSelector:@selector(assistantWindow:shouldCancelWithConfirmation:)]) {
        shouldCancel = [self.delegate assistantWindow:self shouldCancelWithConfirmation:YES];
    }
    
    if (shouldCancel) {
        if ([self.delegate respondsToSelector:@selector(assistantWindowDidCancel:)]) {
            [self.delegate assistantWindowDidCancel:self];
        }
        [self close];
    }
}

#pragma mark - UI Updates

- (void)updateNavigationButtons {
    // Delegate to the appropriate layout-specific method
    if (_layoutStyle == GSAssistantLayoutStyleInstaller) {
        [self updateInstallerNavigationButtons];
    } else {
        [self updateDefaultNavigationButtons];
    }
}

- (void)updateDefaultNavigationButtons {
    id<GSAssistantStepProtocol> step = [self currentStep];
    if (!step) return;
    
    // Check if this is a completion step that should hide navigation
    BOOL shouldHideButtons = NO;
    if ([step isKindOfClass:[GSCompletionStep class]]) {
        GSCompletionStep *completionStep = (GSCompletionStep *)step;
        shouldHideButtons = completionStep.hideNavigationButtons;
    }
    
    BOOL canContinue = [step canContinue] && !shouldHideButtons;
    BOOL isLastStep = ((NSUInteger)_currentIndex == _stepsArray.count - 1);
    
    _continueButton.enabled = canContinue;
    _continueButton.hidden = shouldHideButtons;
    
    if ([step respondsToSelector:@selector(continueButtonTitle)]) {
        NSString *customTitle = [step continueButtonTitle];
        if (customTitle) {
            _continueButton.title = customTitle;
        } else {
            _continueButton.title = isLastStep ? GSAFLocalizedString(@"Finish", @"Finish button title") : GSAFLocalizedString(@"Continue", @"Continue button title");
        }
    } else {
        _continueButton.title = isLastStep ? GSAFLocalizedString(@"Finish", @"Finish button title") : GSAFLocalizedString(@"Continue", @"Continue button title");
    }
    
    BOOL canGoBack = (_currentIndex > 0);
    if ([step respondsToSelector:@selector(canGoBack)]) {
        canGoBack = canGoBack && [step canGoBack];
    }
    if (_errorStep != nil) {
        canGoBack = (_errorReturnIndex != NSNotFound);
    }
    
    _backButton.enabled = canGoBack && !shouldHideButtons;
    _backButton.hidden = !canGoBack || shouldHideButtons;
    
    if ([step respondsToSelector:@selector(backButtonTitle)]) {
        NSString *customTitle = [step backButtonTitle];
        if (customTitle) {
            _backButton.title = customTitle;
        } else {
            _backButton.title = GSAFLocalizedString(@"Go Back", @"Go back button title");
        }
    } else {
        _backButton.title = GSAFLocalizedString(@"Go Back", @"Go back button title");
    }
    
    _cancelButton.hidden = !_allowsCancel;
}

- (void)updateProgressBar {
    // Basic implementation
}

- (void)updateStepInfo {
    id<GSAssistantStepProtocol> step = [self currentStep];
    if (!step) return;
    
    _stepTitleLabel.stringValue = [step stepTitle] ?: @"";
    _stepDescriptionLabel.stringValue = [step stepDescription] ?: @"";
}

#pragma mark - Error and Success Pages

- (void)showErrorPageWithMessage:(NSString *)message {
    [self showErrorPageWithTitle:GSAFLocalizedString(@"Error", @"Error page title") message:message];
}

- (void)showErrorPageWithTitle:(NSString *)title message:(NSString *)message {
    [self showErrorPageWithTitle:title message:message returnToStepAtIndex:NSNotFound];
}

- (void)showErrorPageWithTitle:(NSString *)title message:(NSString *)message returnToStepAtIndex:(NSInteger)index {
    GSCompletionStep *errorStep = [[GSCompletionStep alloc] initWithCompletionMessage:message success:NO];
    errorStep.title = title;
    errorStep.assistantWindow = self;
    /* The only way on from an error page is out: say whether that ends the
     * application or only closes this window. */
    errorStep.customContinueTitle = _terminatesApplicationOnClose
        ? GSAFLocalizedString(@"Quit", @"Button title on an error page that quits the application")
        : GSAFLocalizedString(@"Close", @"Button title on an error page that closes the window");
    _errorReturnIndex = (index >= 0 && (NSUInteger)index < _stepsArray.count) ? index : NSNotFound;
    _errorStep = errorStep;
    [self showCurrentStep];
}

- (void)showSuccessPageWithTitle:(NSString *)title message:(NSString *)message {
    GSCompletionStep *successStep = [[GSCompletionStep alloc] initWithCompletionMessage:message success:YES];
    successStep.title = title;
    successStep.stepDescription = GSAFLocalizedString(@"The process completed successfully.", @"Success page description");
    
    [self.steps removeAllObjects];
    [self addStep:successStep];
    
    _currentIndex = 0;
    [self showCurrentStep];
    
}

- (void)autoCompleteWithSuccessMessage:(NSString *)message {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Auto-completing with success message: %@", message);
    
    // Create a completion step that auto-hides navigation buttons
    GSCompletionStep *successStep = [[GSCompletionStep alloc] initWithCompletionMessage:message success:YES];
    successStep.title = GSAFLocalizedString(@"Setup Complete", @"Success completion title");
    successStep.stepDescription = GSAFLocalizedString(@"The process completed successfully.", @"Success completion description");
    successStep.hideNavigationButtons = YES; // Hide all navigation buttons
    
    [self.steps removeAllObjects];
    [self addStep:successStep];
    
    _currentIndex = 0;
    [self showCurrentStep];
    
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Auto-completion step displayed");
}

#pragma mark - Installer Layout Methods

/* An assistant shows its own Background.png from its Resources; all others
 * share the framework's. */
- (void)setupBackgroundImage {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"Background" ofType:@"png"];
    if (path == nil) {
        path = [[NSBundle bundleForClass:[GSAssistantWindow class]]
                   pathForResource:@"Background" ofType:@"png"];
        [_backgroundView setIsSharedImage:YES];
    }
    NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
    if (image == nil) {
        [NSException raise:NSInternalInconsistencyException
                    format:@"Assistant background image missing (%@)", path];
    }
    // A cached copy would be made at the picture's own size and scaled a
    // second time when drawn, which blurs it; draw from the pixels directly
    [image setCacheMode:NSImageCacheNever];
    [_backgroundView setImage:image];
    [_backgroundView setShowsImage:YES];
}

- (void)setupInstallerSidebarView {
    NSRect sidebarFrame = NSMakeRect(0, GSAssistantInstallerButtonAreaHeight, 
                                   GSAssistantInstallerSidebarWidth, 
                                   _windowHeight - GSAssistantInstallerButtonAreaHeight);
    
    // Sidebar should be visually flat: no colored background and no separator line here
    _sidebarView = [[NSView alloc] initWithFrame:sidebarFrame];

    [self setupBackgroundImage];

    [_contentView addSubview:_sidebarView];
    
    // Create step indicators
    [self createInstallerStepIndicators];
    
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Installer sidebar setup complete (no background, no separators)");
}

- (void)setupInstallerContentView {
    NSRect contentFrame = NSMakeRect(GSAssistantInstallerSidebarWidth, GSAssistantInstallerButtonAreaHeight,
                                   _windowWidth - GSAssistantInstallerSidebarWidth, 
                                   _windowHeight - GSAssistantInstallerButtonAreaHeight);

    // Content area should be flat/transparent
    _mainContentView = [[NSView alloc] initWithFrame:contentFrame];
    [_contentView addSubview:_mainContentView];

    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Content view setup. assistantIcon=%@", _assistantIcon);

    CGFloat cw = [_mainContentView frame].size.width;
    CGFloat ch = [_mainContentView frame].size.height;

    // Space around the semi-transparent card - optimize for maximum vertical space
    CGFloat sideInset = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat bottomInset = METRICS_CONTENT_BOTTOM_MARGIN;
    NSRect cardFrame = NSMakeRect(sideInset, bottomInset, cw - (2*sideInset),
                                  ch - (bottomInset + GSAssistantInstallerCardTopInset));

    // Card first (rectangular, semi-transparent, subtle border)
    _installerContentCardView = [[GSInstallerCardView alloc] initWithFrame:cardFrame];
    [_installerContentCardView setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];
    [_mainContentView addSubview:_installerContentCardView];

    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Installer content area setup complete (card only; watermark handled globally). card=%@", _installerContentCardView);
}

- (void)setupInstallerButtonArea {
    NSRect buttonFrame = NSMakeRect(0, 0, _windowWidth, GSAssistantInstallerButtonAreaHeight);
    // Button area should be flat: no background and no separator line
    _installerButtonAreaView = [[NSView alloc] initWithFrame:buttonFrame];
    [_contentView addSubview:_installerButtonAreaView];
    
    // Options button (lower left, hidden by default)
    _optionsButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_optionsButton setTitle:GSAFLocalizedString(@"Options...", @"Options button title")];
    [_optionsButton setBezelStyle:NSRoundedBezelStyle];
    [_optionsButton setTarget:self];
    [_optionsButton setAction:@selector(optionsButtonClicked:)];
    [_optionsButton setHidden:YES];
    [_installerButtonAreaView addSubview:_optionsButton];

    // Continue is the default button, in the lower right corner
    _continueButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_continueButton setTitle:GSAFLocalizedString(@"Continue", @"Continue button title")];
    [_continueButton setBezelStyle:NSRoundedBezelStyle];
    [_continueButton setKeyEquivalent:@"\r"];
    [_continueButton setTarget:self];
    [_continueButton setAction:@selector(continueClicked:)];
    [_continueButton setEnabled:NO];
    [_installerButtonAreaView addSubview:_continueButton];

    // Go Back sits directly to the left of Continue
    _backButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_backButton setTitle:GSAFLocalizedString(@"Go Back", @"Go back button title")];
    [_backButton setBezelStyle:NSRoundedBezelStyle];
    [_backButton setTarget:self];
    [_backButton setAction:@selector(backClicked:)];
    [_backButton setEnabled:NO];
    [_installerButtonAreaView addSubview:_backButton];

    [self layoutInstallerButtons];

    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Installer button area setup complete (flat)");
}

/* Button titles change from step to step (Continue, Install, Finish, and
 * their translations), so the row is re-measured every time: standard height,
 * never narrower than the minimum width, right-aligned with Go Back to the
 * left of the default button. */
- (void)layoutInstallerButtons {
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat right = _windowWidth - METRICS_CONTENT_SIDE_MARGIN;
    for (NSButton *button in @[_continueButton, _backButton]) {
        [button sizeToFit];
        CGFloat width = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth([button frame]));
        [button setFrame:NSMakeRect(right - width, y, width, METRICS_BUTTON_HEIGHT)];
        right -= width + METRICS_BUTTON_HORIZ_INTERSPACE;
    }
    [_optionsButton sizeToFit];
    [_optionsButton setFrame:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y,
                                        MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth([_optionsButton frame])),
                                        METRICS_BUTTON_HEIGHT)];
}

- (void)createInstallerStepIndicators {
    // The first row starts level with the top of the content card
    CGFloat rowTop = NSHeight([_sidebarView frame]) - GSAssistantInstallerCardTopInset;
    CGFloat rowHeight = 24.0;
    CGFloat rowGap = 2.0;
    CGFloat bulletSize = 16.0;
    CGFloat bulletX = 4.0;
    CGFloat labelX = bulletX + bulletSize + METRICS_SPACE_8;
    CGFloat rowWidth = GSAssistantInstallerSidebarWidth - 8;
    CGFloat labelWidth = rowWidth - labelX;
    NSFont *labelFont = METRICS_FONT_SYSTEM_REGULAR_13;
    // The current step is shown in bold, which is wider
    NSFont *widestFont = METRICS_FONT_SYSTEM_BOLD_13;
    // What the text field keeps free left and right of its text
    CGFloat labelTextInsets = 4.0;

    for (NSInteger i = 0; i < (NSInteger)_stepsArray.count; i++) {
        id<GSAssistantStepProtocol> step = _stepsArray[i];
        NSString *title = [step stepTitle];
        CGFloat lineHeight = [title sizeWithAttributes:@{NSFontAttributeName: labelFont}].height;
        // A name too long for one line gets a second one rather than an
        // ellipsis; its row grows by that line
        BOOL wraps = [title sizeWithAttributes:@{NSFontAttributeName: widestFont}].width + labelTextInsets
                     > labelWidth;
        CGFloat stepRowHeight = wraps ? rowHeight + lineHeight : rowHeight;

        NSRect stepFrame = NSMakeRect(4, rowTop - stepRowHeight, rowWidth, stepRowHeight);
        rowTop -= stepRowHeight + rowGap;
        NSView *stepRow = [[NSView alloc] initWithFrame:stepFrame];

        // Bullet and first line share the middle of the top rowHeight
        CGFloat firstLineMiddle = stepRowHeight - rowHeight / 2.0;
        GSStepBulletView *bullet = [[GSStepBulletView alloc]
            initWithFrame:NSMakeRect(bulletX, firstLineMiddle - bulletSize / 2.0, bulletSize, bulletSize)];
        [bullet setState:(i == 0 ? 1 : 0)];

        CGFloat labelHeight = wraps ? 2.0 * lineHeight : lineHeight;
        NSTextField *label = [[NSTextField alloc]
            initWithFrame:NSMakeRect(labelX,
                                     [GSAssistantWindow labelOriginYCenteringFont:labelFont
                                                                       height:labelHeight
                                                                          atY:firstLineMiddle],
                                     labelWidth, labelHeight)];
        [label setStringValue:title];
        [label setBezeled:NO];
        [label setDrawsBackground:NO];
        [label setEditable:NO];
        [label setSelectable:NO];
        [label setBordered:NO];
        [label setFont:labelFont];
        [label setTextColor:[NSColor colorWithCalibratedWhite:0.25 alpha:1.0]];
        [[label cell] setWraps:wraps];
        // Whatever does not fit even then ends in an ellipsis instead of
        // being sliced off at the edge of the sidebar
        [[label cell] setLineBreakMode:(wraps ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail)];

        [stepRow addSubview:bullet];
        [stepRow addSubview:label];
        [_sidebarView addSubview:stepRow];
        [_stepIndicatorViews addObject:stepRow];
    }

    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Created %lu step indicators", (unsigned long)_stepIndicatorViews.count);
}

/* Where a label of the given height goes so that the optical middle of its
 * letters (halfway between the baseline and the mean of cap height and
 * x-height) lies at y, which centering the line box would miss by the
 * descender.  A text field draws its line at the top of its frame, so the
 * baseline is one ascender below the frame's top edge. */
+ (CGFloat)labelOriginYCenteringFont:(NSFont *)font height:(CGFloat)height atY:(CGFloat)y {
    CGFloat opticalAboveBaseline = ([font capHeight] + [font xHeight]) / 4.0;
    CGFloat baseline = y - opticalAboveBaseline;
    return baseline + [font ascender] - height;
}

- (void)updateInstallerStepIndicators {
    for (NSInteger i = 0; i < (NSInteger)_stepIndicatorViews.count; i++) {
        NSView *row = [_stepIndicatorViews objectAtIndex:i];
        if ([[row subviews] count] < 2) continue;
        GSStepBulletView *bullet = (GSStepBulletView *)[[row subviews] objectAtIndex:0];
        NSTextField *label = (NSTextField *)[[row subviews] objectAtIndex:1];

        if (i < _currentIndex) {
            [bullet setState:2];
            [label setTextColor:[NSColor colorWithCalibratedWhite:0.5 alpha:1.0]];
            [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
        } else if (i == _currentIndex) {
            [bullet setState:(_errorStep != nil ? 3 : 1)];
            [label setTextColor:[NSColor blackColor]];
            [label setFont:METRICS_FONT_SYSTEM_BOLD_13];
        } else {
            [bullet setState:0];
            [label setTextColor:[NSColor colorWithCalibratedWhite:0.6 alpha:1.0]];
            [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
        }
    }
}

+ (NSSize)installerStepContentSize {
    CGFloat contentWidth = GSAssistantInstallerWindowWidth - GSAssistantInstallerSidebarWidth;
    CGFloat contentHeight = GSAssistantInstallerWindowHeight - GSAssistantInstallerButtonAreaHeight;
    CGFloat cardWidth = contentWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
    CGFloat cardHeight = contentHeight - (METRICS_CONTENT_BOTTOM_MARGIN + GSAssistantInstallerCardTopInset);
    /* setupInstallerStepContent insets the card by 12 on every side. */
    return NSMakeSize(cardWidth - 24.0, cardHeight - 24.0);
}

+ (NSSize)installerFullWindowContentSize {
    return NSMakeSize(GSAssistantInstallerWindowWidth,
                      GSAssistantInstallerWindowHeight - GSAssistantInstallerButtonAreaHeight);
}

- (void)setupInstallerStepContent {
    if (_fullWindowStepView) { [_fullWindowStepView removeFromSuperview]; _fullWindowStepView = nil; }

    /* A step that fills the window hides the step list, the title and the
     * card for as long as it is shown; the buttons stay where they are. */
    id<GSAssistantStepProtocol> shownStep = [self currentStep];
    BOOL fillsWindow = (_errorStep == nil
                        && [shownStep respondsToSelector:@selector(stepFillsWindow)]
                        && [shownStep stepFillsWindow]);
    [_sidebarView setHidden:fillsWindow];
    [_mainContentView setHidden:fillsWindow];
    [_backgroundView setShowsImage:!fillsWindow];
    if (fillsWindow) {
        if (_installerStepTitleField) { [_installerStepTitleField removeFromSuperview]; _installerStepTitleField = nil; }
        if (_installerStepDescriptionField) { [_installerStepDescriptionField removeFromSuperview]; _installerStepDescriptionField = nil; }
        NSView *view = [shownStep stepView];
        if (view) {
            NSSize size = [GSAssistantWindow installerFullWindowContentSize];
            [view setFrame:NSMakeRect(0, GSAssistantInstallerButtonAreaHeight, size.width, size.height)];
            [_contentView addSubview:view];
            _fullWindowStepView = view;
        }
        return;
    }

    // Remove previous title/description fields if any
    if (_installerStepTitleField) { [_installerStepTitleField removeFromSuperview]; _installerStepTitleField = nil; }
    if (_installerStepDescriptionField) { [_installerStepDescriptionField removeFromSuperview]; _installerStepDescriptionField = nil; }

    // Clear card subviews but keep any future background layers
    if (_installerContentCardView) {
        NSArray *subviews = [_installerContentCardView.subviews copy];
        for (NSView *sub in subviews) {
            [sub removeFromSuperview];
        }
    }

    id<GSAssistantStepProtocol> currentStep = [self currentStep];
    if (currentStep != nil) {

        NSRect contentFrame = [_mainContentView frame];

        // Title above the card
        NSRect titleFrame = NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
                                       NSHeight(contentFrame) - METRICS_CONTENT_TOP_MARGIN - GSAssistantInstallerTitleHeight,
                                       NSWidth(contentFrame) - 2 * METRICS_CONTENT_SIDE_MARGIN,
                                       GSAssistantInstallerTitleHeight);
        _installerStepTitleField = [[NSTextField alloc] initWithFrame:titleFrame];
        [_installerStepTitleField setStringValue:[currentStep stepTitle] ?: @""];
        [_installerStepTitleField setBezeled:NO];
        [_installerStepTitleField setBordered:NO];
        [_installerStepTitleField setDrawsBackground:NO];
        [_installerStepTitleField setEditable:NO];
        [_installerStepTitleField setSelectable:NO];
        [_installerStepTitleField setFont:[NSFont boldSystemFontOfSize:20]];
        [_installerStepTitleField setTextColor:[NSColor blackColor]];
        [_mainContentView addSubview:_installerStepTitleField];

        // Optional description inside the card
        NSString *desc = nil;
        if ([currentStep respondsToSelector:@selector(stepDescription)]) {
            desc = [currentStep stepDescription];
        }
        CGFloat descBlockHeight = 0.0;
        if (desc && [desc length] > 0) {
            NSRect inner = NSInsetRect(_installerContentCardView.bounds, 12.0, 12.0);
            NSFont *descFont = [NSFont systemFontOfSize:12];
            NSRect descFrame = NSMakeRect(inner.origin.x, inner.origin.y + inner.size.height - 18.0, inner.size.width, 16.0);
            _installerStepDescriptionField = [[NSTextField alloc] initWithFrame:descFrame];
            [_installerStepDescriptionField setStringValue:desc];
            [_installerStepDescriptionField setBezeled:NO];
            [_installerStepDescriptionField setBordered:NO];
            [_installerStepDescriptionField setDrawsBackground:NO];
            [_installerStepDescriptionField setEditable:NO];
            [_installerStepDescriptionField setSelectable:NO];
            [_installerStepDescriptionField setFont:descFont];
            [_installerStepDescriptionField setTextColor:[NSColor colorWithCalibratedWhite:0.25 alpha:1.0]];
            // Enable wrapping for GNUstep labels
            if ([[_installerStepDescriptionField cell] respondsToSelector:@selector(setWraps:)]) {
                [[_installerStepDescriptionField cell] setWraps:YES];
            }
            if ([[_installerStepDescriptionField cell] respondsToSelector:@selector(setScrollable:)]) {
                [[_installerStepDescriptionField cell] setScrollable:NO];
            }

            /* Measure the wrapped text itself.  -[NSTextFieldCell
             * cellSizeForBounds:] reports one line no matter how the cell
             * wraps, and a frame a fraction shorter than the real text makes
             * the cell drop every line but the first - which is how the second
             * line of the step description went missing. */
            NSRect measured = [desc boundingRectWithSize:NSMakeSize(inner.size.width, 4000.0)
                                                 options:NSStringDrawingUsesLineFragmentOrigin
                                              attributes:@{NSFontAttributeName: descFont}];
            CGFloat descHeight = ceil(measured.size.height) + 2.0;

            // Ensure we leave sufficient space for the step content
            CGFloat available = inner.size.height - 80.0;
            descHeight = MIN(MAX(descHeight, 18.0), MAX(available, 18.0));

            // Description sits at the top of the card, step content below it
            NSRect finalDescFrame = NSMakeRect(inner.origin.x,
                                               inner.origin.y + inner.size.height - descHeight,
                                               inner.size.width, descHeight);
            _installerStepDescriptionField.frame = finalDescFrame;
            [_installerContentCardView addSubview:_installerStepDescriptionField];
            descBlockHeight = descHeight + METRICS_SPACE_8;
        }

        // Place step view below the description inside the card
        NSView *stepContentView = [currentStep stepView];
        if (stepContentView) {
            NSRect inner = NSInsetRect(_installerContentCardView.bounds, 12.0, 12.0);
            NSRect area = NSMakeRect(inner.origin.x,
                                     inner.origin.y,
                                     inner.size.width,
                                     inner.size.height - descBlockHeight);
            /* Most step views are fixed designs whose controls are placed
             * from their bottom edge.  Stretching such a view to the full
             * card pushes its controls to the bottom and leaves a gap under
             * the description, so only views that say they can grow are
             * stretched; the others keep their height and start right
             * below the description, the way a page reads. */
            NSRect frame = area;
            if (([stepContentView autoresizingMask] & NSViewHeightSizable) == 0) {
                CGFloat height = MIN(NSHeight([stepContentView frame]), NSHeight(area));
                frame.origin.y = NSMaxY(area) - height;
                frame.size.height = height;
            }
            [stepContentView setFrame:frame];
            GSStepViewFitWidth(stepContentView);
            [_installerContentCardView addSubview:stepContentView];
        }
    }
}

- (void)updateInstallerNavigationButtons {
    id<GSAssistantStepProtocol> step = [self currentStep];
    if (!step) return;
    
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Updating installer navigation buttons for step %ld", (long)_currentIndex);
    
    BOOL canContinue = [step canContinue];
    BOOL isLastStep = ((NSUInteger)_currentIndex == _stepsArray.count - 1);
    
    _continueButton.enabled = canContinue;
    
    // Set continue button title
    if ([step respondsToSelector:@selector(continueButtonTitle)]) {
        NSString *customTitle = [step continueButtonTitle];
        if (customTitle) {
            _continueButton.title = customTitle;
        } else {
            _continueButton.title = isLastStep ? GSAFLocalizedString(@"Finish", @"Finish button title") : GSAFLocalizedString(@"Continue", @"Continue button title");
        }
    } else {
        _continueButton.title = isLastStep ? GSAFLocalizedString(@"Finish", @"Finish button title") : GSAFLocalizedString(@"Continue", @"Continue button title");
    }
    
    // Set continue button as default
    [_continueButton setKeyEquivalent:@"\r"];
    
    // Back button logic
    BOOL canGoBack = (_currentIndex > 0);
    if ([step respondsToSelector:@selector(canGoBack)]) {
        canGoBack = canGoBack && [step canGoBack];
    }
    
    // There is nothing to go back to from the first step or from a finished
    // assistant, so the button is not offered there at all; other steps only
    // disable it when they refuse to go back (for example while working).
    // An error page offers it only when the error can be corrected.
    BOOL offerBack = (_currentIndex > 0 && ![step isKindOfClass:[GSCompletionStep class]]);
    /* A page that fills the window and has no way back, such as a closing
     * page, shows no Go Back either. */
    if (!canGoBack && [step respondsToSelector:@selector(stepFillsWindow)] && [step stepFillsWindow]) {
        offerBack = NO;
    }
    if (_errorStep != nil) {
        canGoBack = (_errorReturnIndex != NSNotFound);
        offerBack = canGoBack;
    }
    _backButton.enabled = canGoBack;
    _backButton.hidden = !offerBack;
    
    if ([step respondsToSelector:@selector(backButtonTitle)]) {
        NSString *customBackTitle = [step backButtonTitle];
        if (customBackTitle) {
            _backButton.title = customBackTitle;
        } else {
            _backButton.title = GSAFLocalizedString(@"Go Back", @"Go back button title");
        }
    } else {
        _backButton.title = GSAFLocalizedString(@"Go Back", @"Go back button title");
    }
    
    // Options button is hidden by default
    _optionsButton.hidden = YES;

    [self layoutInstallerButtons];
}

#pragma mark - Installer Button Actions

- (void)continueClicked:(id)sender {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Continue button clicked from installer layout");
    [self continueFromCurrentStep];
}

- (void)backClicked:(id)sender {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Back button clicked from installer layout");
    [self goToPreviousStep];
}

- (void)optionsButtonClicked:(id)sender {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Options button clicked");
    // Handle options - to be implemented based on specific step needs
}

#pragma mark - NSWindowDelegate

- (BOOL)windowShouldClose:(id)sender {
    if ([self.delegate respondsToSelector:@selector(assistantWindowShouldClose:)]) {
        return [self.delegate assistantWindowShouldClose:self];
    }
    return YES;
}

- (void)windowWillClose:(NSNotification *)notification {
    NSDebugLLog(@"gwcomp", @"[GSAssistantWindow] Window closing");
    if (_terminatesApplicationOnClose) {
        [NSApp terminate:nil];
    }
}

@end
