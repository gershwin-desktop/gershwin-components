/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "GSAssistantFramework.h"
#import "AppearanceMetrics.h"
#import "GSAssistantLocalization.h"

NSBundle *GSAssistantFrameworkBundle(void) {
    return [NSBundle bundleForClass:[GSAssistantStep class]];
}

// Base Assistant Step Implementation
@implementation GSAssistantStep

- (instancetype)initWithTitle:(NSString *)title 
                  description:(NSString *)description 
                         view:(NSView *)view {
    NSDebugLLog(@"gwcomp", @"[GSAssistantStep] Initializing step with title: '%@', description: '%@', view: %@", title, description, view);
    self = [super init];
    if (self) {
        _title = [title copy];
        _stepDescription = [description copy];
        _view = view;
        _stepType = GSAssistantStepTypeConfiguration; // Default type
        _canProceed = NO; // Disabled by default - steps must explicitly enable continuation
        _canReturn = YES;
        _progress = 0.0;
    }
    NSDebugLLog(@"gwcomp", @"[GSAssistantStep] Step initialized successfully");
    return self;
}

// GSAssistantStepProtocol implementation
- (NSString *)stepTitle {
    return self.title;
}

- (NSString *)stepDescription {
    return _stepDescription;
}

- (NSView *)stepView {
    NSDebugLLog(@"gwcomp", @"[GSAssistantStep] stepView called on step: %@", self);
    NSDebugLLog(@"gwcomp", @"[GSAssistantStep] Returning view: %@ with frame: %@", self.view, NSStringFromRect(self.view.frame));
    return self.view;
}

- (BOOL)canContinue {
    return self.canProceed;
}

@end

@implementation GSIntroductionStep

- (instancetype)initWithTitle:(NSString *)title 
                  description:(NSString *)description 
                         view:(NSView *)view {
    self = [super initWithTitle:title description:description view:view];
    if (self) {
        self.stepType = GSAssistantStepTypeIntroduction;
        self.customContinueTitle = GSAFLocalizedString(@"Get Started", @"Button title for starting the assistant");
        self.canReturn = NO; // Usually can't go back from introduction
        self.canProceed = YES; // Introduction steps can usually continue immediately
    }
    return self;
}

- (instancetype)initWithWelcomeMessage:(NSString *)welcomeMessage 
                           featureList:(NSArray<NSString *> *)featureList {
    NSView *introView = [self createIntroductionViewWithMessage:welcomeMessage features:featureList];
    self = [super initWithTitle:GSAFLocalizedString(@"Welcome", @"Welcome step title") description:welcomeMessage view:introView];
    if (self) {
        self.stepType = GSAssistantStepTypeIntroduction;
        self.customContinueTitle = GSAFLocalizedString(@"Get Started", @"Button title for starting the assistant");
        self.canReturn = NO;
        self.canProceed = YES; // Introduction steps can usually continue immediately
        _welcomeMessage = [welcomeMessage copy];
        _featureList = [featureList copy];
    }
    return self;
}

- (NSView *)createIntroductionViewWithMessage:(NSString *)message features:(NSArray<NSString *> *)features {
    NSDebugLLog(@"gwcomp", @"[GSIntroductionStep] Creating introduction view with message: %@", message);
    
    // Create container with explicit frame instead of relying solely on Auto Layout
    NSView *containerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    containerView.translatesAutoresizingMaskIntoConstraints = NO;
    NSDebugLLog(@"gwcomp", @"[GSIntroductionStep] Created container view with frame: %@", NSStringFromRect(containerView.frame));
    
    // Welcome message with explicit frame positioning - moved much lower
    NSTextField *messageLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 180, 338, 40)];
    messageLabel.editable = NO;
    messageLabel.selectable = NO;
    messageLabel.bordered = NO;
    messageLabel.bezeled = NO;
    messageLabel.drawsBackground = NO;
    messageLabel.backgroundColor = [NSColor clearColor];
    messageLabel.font = [NSFont systemFontOfSize:14.0];
    messageLabel.stringValue = message ?: GSAFLocalizedString(@"Welcome to the setup assistant.", @"Default welcome message");
    [containerView addSubview:messageLabel];
    NSDebugLLog(@"gwcomp", @"[GSIntroductionStep] Added message label: %@", messageLabel);
    
    CGFloat currentY = 130; // Moved down from 200 to 130
    
    // Feature list
    if (features && features.count > 0) {
        NSTextField *featuresLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, currentY, 338, 20)];
        featuresLabel.editable = NO;
        featuresLabel.selectable = NO;
        featuresLabel.bordered = NO;
        featuresLabel.bezeled = NO;
        featuresLabel.drawsBackground = NO;
        featuresLabel.backgroundColor = [NSColor clearColor];
        featuresLabel.font = [NSFont boldSystemFontOfSize:12.0];
        featuresLabel.stringValue = GSAFLocalizedString(@"This assistant will help you:", @"Features list header");
        [containerView addSubview:featuresLabel];
        NSDebugLLog(@"gwcomp", @"[GSIntroductionStep] Added features label");
        
        currentY -= 30;
        
        for (NSString *feature in features) {
            NSTextField *featureLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(40, currentY, 320, 20)];
            featureLabel.editable = NO;
            featureLabel.selectable = NO;
            featureLabel.bordered = NO;
            featureLabel.bezeled = NO;
            featureLabel.drawsBackground = NO;
            featureLabel.backgroundColor = [NSColor clearColor];
            featureLabel.font = [NSFont systemFontOfSize:12.0];
            featureLabel.stringValue = [NSString stringWithFormat:@"• %@", feature];
            [containerView addSubview:featureLabel];
            NSDebugLLog(@"gwcomp", @"[GSIntroductionStep] Added feature: %@", feature);
            
            currentY -= 25;
        }
    }
    
    NSDebugLLog(@"gwcomp", @"[GSIntroductionStep] Introduction view creation complete, container has %lu subviews", (unsigned long)containerView.subviews.count);
    return containerView;
}

@end

@implementation GSConfigurationStep

- (instancetype)initWithTitle:(NSString *)title 
                  description:(NSString *)description 
                         view:(NSView *)view {
    self = [super initWithTitle:title description:description view:view];
    if (self) {
        self.stepType = GSAssistantStepTypeConfiguration;
        _configuration = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (BOOL)validateConfiguration {
    // Override in subclasses to provide specific validation
    return YES;
}

- (BOOL)validateStep {
    return [self validateConfiguration];
}

@end

/* Home for the progress step's two controls.  Their frames are derived from
 * this view's own bounds, because the assistant window only assigns a frame to
 * the step view - nothing asks for a constraint pass - and a constraint-built
 * view is left at 0x0 and renders as an empty card. */
@interface GSProgressContentView : NSView
@property (nonatomic, strong) NSTextField *taskLabel;
@property (nonatomic, strong) NSProgressIndicator *progressIndicator;
@end

@implementation GSProgressContentView

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutProgressContent];
}

- (void)setFrame:(NSRect)frame {
    [super setFrame:frame];
    [self layoutProgressContent];
}

- (void)layoutProgressContent {
    NSRect bounds = [self bounds];
    if (bounds.size.width < 80.0 || bounds.size.height < 60.0) {
        return;
    }
    // Task label centred a little above the middle, bar 20pt below it -
    // the spacing the original constraint pair produced.
    CGFloat midY = bounds.size.height / 2.0;
    [_taskLabel setFrame:NSMakeRect(20.0, midY - 40.0, bounds.size.width - 40.0, 20.0)];
    [_progressIndicator setFrame:NSMakeRect(60.0, midY - 80.0, bounds.size.width - 120.0, 20.0)];
}

@end

@implementation GSProgressStep

- (instancetype)initWithTitle:(NSString *)title 
                  description:(NSString *)description 
                         view:(NSView *)view {
    self = [super initWithTitle:title description:description view:view];
    if (self) {
        self.stepType = GSAssistantStepTypeProgress;
        self.canReturn = NO; // Usually can't go back during progress
        self.canProceed = NO; // Usually controlled by the progress itself
        _isIndeterminate = NO;
        if (!view) {
            self.view = [self createProgressView];
        }
    }
    return self;
}

- (NSView *)createProgressView {
    GSProgressContentView *containerView = [[GSProgressContentView alloc] initWithFrame:NSZeroRect];
    // Lays its controls out from whatever area the window gives it
    [containerView setAutoresizingMask:(NSViewWidthSizable | NSViewHeightSizable)];

    // Current task label
    NSTextField *taskLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
    taskLabel.editable = NO;
    taskLabel.selectable = NO;
    taskLabel.bordered = NO;
    taskLabel.bezeled = NO;
    taskLabel.drawsBackground = NO;
    taskLabel.backgroundColor = [NSColor clearColor];
    taskLabel.font = [NSFont systemFontOfSize:14.0];
    taskLabel.stringValue = _currentTask ?: GSAFLocalizedString(@"Processing...", @"Default progress task message");
    taskLabel.alignment = NSCenterTextAlignment;
    containerView.taskLabel = taskLabel;
    [containerView addSubview:taskLabel];

    // Progress indicator
    NSProgressIndicator *progressIndicator = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect];
    progressIndicator.style = NSProgressIndicatorBarStyle;
    progressIndicator.indeterminate = _isIndeterminate;
    if (_isIndeterminate) {
        [progressIndicator startAnimation:nil];
    } else {
        progressIndicator.minValue = 0.0;
        progressIndicator.maxValue = 1.0;
        progressIndicator.doubleValue = self.progress;
    }
    containerView.progressIndicator = progressIndicator;
    [containerView addSubview:progressIndicator];

    return containerView;
}

- (void)updateProgress:(CGFloat)progress withTask:(NSString *)task {
    self.progress = progress;
    _currentTask = [task copy];
    
    // Update UI if the view exists
    if (self.view) {
        NSDictionary *params = @{@"progress": @(progress), @"task": task ?: GSAFLocalizedString(@"Processing...", @"Default progress task message")};
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf) {
                [strongSelf updateProgressUI:params];
            }
        });
    }
    
    // Check for auto-completion when progress reaches 100%
    if (_autoCompleteOnFinish && progress >= 1.0) {
        if (self.assistantWindow != nil) {
            NSDebugLLog(@"gwcomp", @"[GSProgressStep] Auto-completing: progress=%.2f, autoComplete=%d", progress, _autoCompleteOnFinish);
                 // Delay auto-completion slightly to let users see the 100% progress
        NSString *message = _completionMessage ?: GSAFLocalizedString(@"Setup completed successfully!", @"Default completion message");
        [NSTimer scheduledTimerWithTimeInterval:1.5
                                              target:self
                                            selector:@selector(performAutoCompletion:)
                                            userInfo:@{@"message": message}
                                             repeats:NO];
        }
    }
}

- (void)updateProgressUI:(NSDictionary *)params {
    NSNumber *progressValue = params[@"progress"];
    NSString *task = params[@"task"];
    
    // Find and update the labels and progress indicators
    for (NSView *subview in self.view.subviews) {
        if ([subview isKindOfClass:[NSTextField class]]) {
            NSTextField *label = (NSTextField *)subview;
            label.stringValue = task;
        } else if ([subview isKindOfClass:[NSProgressIndicator class]]) {
            NSProgressIndicator *indicator = (NSProgressIndicator *)subview;
            if (![indicator isIndeterminate]) {
                indicator.doubleValue = [progressValue doubleValue];
            }
        }
    }
}

- (void)performAutoCompletion:(NSTimer *)timer {
    NSString *message = timer.userInfo[@"message"];
    if (self.assistantWindow && message) {
        [self.assistantWindow autoCompleteWithSuccessMessage:message];
    }
}

- (BOOL)showsProgress {
    return YES;
}

- (CGFloat)progressValue {
    return self.progress;
}

@end

/* The body of a completion or error page: a large check mark or cross,
 * and for a success the message under it, the two together in the middle
 * of the card, as the classic assistants showed the outcome. It may be stretched, so it lays itself out on every resize. */
@interface GSCompletionContentView : NSView
- (instancetype)initWithFrame:(NSRect)frame icon:(NSImage *)icon success:(BOOL)success message:(NSString *)message;
@end

@implementation GSCompletionContentView
{
    NSView *_iconView;
    NSTextField *_label;
}

static const CGFloat GSCompletionIconSide = 128.0;
static const CGFloat GSCompletionSmallestIcon = 48.0;

- (instancetype)initWithFrame:(NSRect)frame icon:(NSImage *)icon success:(BOOL)success message:(NSString *)message {
    if ((self = [super initWithFrame:frame])) {
        [self setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        if (icon) {
            NSImageView *imageView = [[NSImageView alloc] initWithFrame:NSZeroRect];
            [imageView setImage:icon];
            [imageView setImageScaling:NSImageScaleProportionallyUpOrDown];
            [imageView setEditable:NO];
            _iconView = imageView;
        } else {
            NSTextField *mark = [[NSTextField alloc] initWithFrame:NSZeroRect];
            [mark setEditable:NO];
            [mark setSelectable:NO];
            [mark setBordered:NO];
            [mark setBezeled:NO];
            [mark setDrawsBackground:NO];
            [mark setAlignment:NSCenterTextAlignment];
            [mark setFont:[NSFont systemFontOfSize:96.0]];
            [mark setStringValue:success ? @"\u2713" : @"\u2717"];
            [mark setTextColor:success ? [NSColor colorWithCalibratedRed:0.0 green:0.6 blue:0.0 alpha:1.0]
                                       : [NSColor controlTextColor]];
            _iconView = mark;
        }
        [self addSubview:_iconView];
        if ([message length] > 0) {
            _label = [[NSTextField alloc] initWithFrame:NSZeroRect];
            [_label setEditable:NO];
            [_label setSelectable:NO];
            [_label setBordered:NO];
            [_label setBezeled:NO];
            [_label setDrawsBackground:NO];
            [_label setFont:[NSFont systemFontOfSize:14.0]];
            [_label setAlignment:NSCenterTextAlignment];
            [[_label cell] setWraps:YES];
            [_label setStringValue:message];
            [self addSubview:_label];
        }
        [self layoutContent];
    }
    return self;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutContent];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [self layoutContent];
}

- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    [self layoutContent];
}

- (void)layoutContent {
    NSRect bounds = [self bounds];
    CGFloat textHeight = 0.0;
    if (_label) {
        /* Measured as wrapped text: a text field cell reports one line. */
        NSRect measured = [[_label stringValue] boundingRectWithSize:NSMakeSize(NSWidth(bounds) - 8.0, 4000.0)
                                                             options:NSStringDrawingUsesLineFragmentOrigin
                                                          attributes:@{NSFontAttributeName: [_label font]}];
        textHeight = ceil(NSHeight(measured)) + 6.0;
    }
    CGFloat gap = _label ? METRICS_SPACE_16 : 0.0;
    /* As large as the room allows, never smaller than an icon reads. */
    CGFloat side = MIN(GSCompletionIconSide, NSHeight(bounds) - textHeight - gap);
    side = MAX(side, MIN(GSCompletionSmallestIcon, NSHeight(bounds)));
    side = MIN(side, NSWidth(bounds));
    CGFloat total = side + gap + textHeight;
    /* The middle of the box the page sits in, the card, so the mark stands
     * where the eye expects it whatever the description above it takes;
     * only a description too long for that pushes it down. */
    NSPoint middle = NSMakePoint(NSMidX(bounds), NSMidY(bounds));
    NSView *box = [self superview];
    if (box != nil) {
        NSRect boxBounds = [box bounds];
        middle = [self convertPoint:NSMakePoint(NSMidX(boxBounds), NSMidY(boxBounds)) fromView:box];
    }
    CGFloat top = floor(MIN(middle.y + total / 2.0, NSMaxY(bounds)));
    top = MAX(top, NSMinY(bounds) + total);
    [_iconView setFrame:NSMakeRect(floor(NSMidX(bounds) - side / 2.0), top - side, side, side)];
    [_label setFrame:NSMakeRect(NSMinX(bounds), top - side - gap - textHeight, NSWidth(bounds), textHeight)];
}

@end

@implementation GSCompletionStep

- (instancetype)initWithTitle:(NSString *)title 
                  description:(NSString *)description 
                         view:(NSView *)view {
    self = [super initWithTitle:title description:description view:view];
    if (self) {
        self.stepType = GSAssistantStepTypeCompletion;
        self.customContinueTitle = GSAFLocalizedString(@"Finish", @"Button title for finishing the assistant");
        self.canReturn = NO; // Can't go back from completion
        self.canProceed = YES; // Completion steps can finish immediately
        _wasSuccessful = YES;
        if (!view) {
            self.view = [self createCompletionView];
        }
    }
    return self;
}

- (instancetype)initWithCompletionMessage:(NSString *)message success:(BOOL)success {
    NSView *completionView = [self createCompletionViewWithMessage:message success:success];
    NSString *title = success ? GSAFLocalizedString(@"Setup Complete", @"Success completion title") : GSAFLocalizedString(@"Setup Failed", @"Error completion title");
    self = [super initWithTitle:title description:message view:completionView];
    if (self) {
        self.stepType = GSAssistantStepTypeCompletion;
        self.customContinueTitle = success ? GSAFLocalizedString(@"Finish", @"Button title for finishing the assistant") : GSAFLocalizedString(@"Close", @"Button title for closing after error");
        self.canReturn = NO; // Can't go back from completion
        self.canProceed = YES; // Completion steps can finish immediately
        _completionMessage = [message copy];
        _wasSuccessful = success;
        _hideNavigationButtons = success; // Hide navigation for successful completion
    }
    return self;
}

- (void)setCompletionMessage:(NSString *)completionMessage {
    _completionMessage = [completionMessage copy];
    self.view = [self createCompletionView];
}

- (NSView *)createCompletionView {
    return [self createCompletionViewWithMessage:_completionMessage success:_wasSuccessful];
}

- (NSView *)createCompletionViewWithMessage:(NSString *)message success:(BOOL)success {
    NSString *iconFileName = success ? @"check" : @"cross";

    // Look for icons in the framework bundle first
    NSBundle *frameworkBundle = [NSBundle bundleWithIdentifier:@"org.gnustep.GSAssistantFramework"];
    if (!frameworkBundle) {
        // Fallback to finding the framework bundle by path relative to main bundle
        NSString *frameworkPath = [[[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"Frameworks"]
                                   stringByAppendingPathComponent:@"GSAssistantFramework.framework"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:frameworkPath]) {
            frameworkBundle = [NSBundle bundleWithPath:frameworkPath];
        }
    }
    NSString *iconPath = [frameworkBundle pathForResource:iconFileName ofType:@"png"];
    if (!iconPath) {
        iconPath = [[NSBundle mainBundle] pathForResource:iconFileName ofType:@"png"];
    }
    NSImage *icon = iconPath ? [[NSImage alloc] initWithContentsOfFile:iconPath] : nil;

    /* A failure is explained by the page description, which reads as the
     * heading of the card; repeating it under the icon would say it twice. */
    NSString *text = nil;
    if (success) {
        text = message ?: GSAFLocalizedString(@"Setup completed successfully!", @"Default success message");
    }
    GSCompletionContentView *view = [[GSCompletionContentView alloc] initWithFrame:NSMakeRect(0, 0, 378, 264)
                                                                              icon:icon
                                                                           success:success
                                                                           message:text];
    return view;
}

- (BOOL)canGoBack {
    return NO; // Never allow going back from completion steps
}

/* The window asks the step for its button title; without this the title an
 * assistant chose for its last page was ignored and every page said Finish. */
- (NSString *)continueButtonTitle {
    return self.customContinueTitle;
}

@end

#pragma mark - Localized Content Steps

@implementation GSWelcomeStep

- (instancetype)initWithContent:(NSString *)content {
    NSDebugLLog(@"gwcomp", @"[GSWelcomeStep] Initializing welcome step with content length: %lu", (unsigned long)content.length);
    
    NSView *welcomeView = [self createContentViewWithText:content title:GSAFLocalizedString(@"Welcome", @"Welcome step title")];
    
    self = [super initWithTitle:GSAFLocalizedString(@"Welcome", @"Welcome step title") 
                    description:GSAFLocalizedString(@"Welcome to the assistant", @"Welcome step description")
                           view:welcomeView];
    if (self) {
        _welcomeContent = [content copy];
        self.stepType = GSAssistantStepTypeWelcome;
        self.canProceed = YES; // Welcome pages can always be continued
    }
    NSDebugLLog(@"gwcomp", @"[GSWelcomeStep] Welcome step initialized successfully");
    return self;
}

- (NSView *)createContentViewWithText:(NSString *)text title:(NSString *)title {
    NSView *containerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 350)];
    
    // Title with proper spacing from top (20px)
    NSTextField *titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(24, 306, 452, 24)];
    titleLabel.editable = NO;
    titleLabel.selectable = NO;
    titleLabel.bordered = NO;
    titleLabel.bezeled = NO;
    titleLabel.drawsBackground = NO;
    titleLabel.backgroundColor = [NSColor clearColor];
    titleLabel.font = [NSFont boldSystemFontOfSize:18.0];
    titleLabel.stringValue = title;
    [containerView addSubview:titleLabel];
    
    // Text content in scroll view with proper spacing (24px from sides, 20px from bottom)
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(24, 20, 452, 276)];
    scrollView.hasVerticalScroller = YES;
    scrollView.hasHorizontalScroller = NO;
    scrollView.autohidesScrollers = YES;
    scrollView.borderType = NSBezelBorder;
    
    NSTextView *textView = [[NSTextView alloc] init];
    textView.editable = NO;
    textView.selectable = YES;
    textView.font = [NSFont systemFontOfSize:12.0];
    textView.backgroundColor = [NSColor textBackgroundColor];
    textView.textColor = [NSColor textColor];
    
    // Set the text and ensure it's displayed
    [textView setString:text];
    [textView setNeedsDisplay:YES];
    
    // Configure the text view frame properly
    NSSize textSize = [textView.textStorage size];
    [textView setFrame:NSMakeRect(0, 0, 452, MAX(276, textSize.height))];
    
    scrollView.documentView = textView;
    
    [containerView addSubview:scrollView];
    
    return containerView;
}

@end

@implementation GSReadMeStep

- (instancetype)initWithContent:(NSString *)content {
    NSDebugLLog(@"gwcomp", @"[GSReadMeStep] Initializing read me step with content length: %lu", (unsigned long)content.length);
    
    NSView *readMeView = [self createContentViewWithText:content title:GSAFLocalizedString(@"Read Me", @"Read Me step title")];
    
    self = [super initWithTitle:GSAFLocalizedString(@"Read Me", @"Read Me step title") 
                    description:GSAFLocalizedString(@"Important information", @"Read Me step description")
                           view:readMeView];
    if (self) {
        _readMeContent = [content copy];
        self.stepType = GSAssistantStepTypeReadMe;
        self.canProceed = YES; // Read me pages can always be continued
    }
    NSDebugLLog(@"gwcomp", @"[GSReadMeStep] Read me step initialized successfully");
    return self;
}

- (NSView *)createContentViewWithText:(NSString *)text title:(NSString *)title {
    NSView *containerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 350)];
    
    // Title with proper spacing from top (20px)
    NSTextField *titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(24, 306, 452, 24)];
    titleLabel.editable = NO;
    titleLabel.selectable = NO;
    titleLabel.bordered = NO;
    titleLabel.bezeled = NO;
    titleLabel.drawsBackground = NO;
    titleLabel.backgroundColor = [NSColor clearColor];
    titleLabel.font = [NSFont boldSystemFontOfSize:18.0];
    titleLabel.stringValue = title;
    [containerView addSubview:titleLabel];
    
    // Text content in scroll view with proper spacing (24px from sides, 20px from bottom)
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(24, 20, 452, 276)];
    scrollView.hasVerticalScroller = YES;
    scrollView.hasHorizontalScroller = NO;
    scrollView.autohidesScrollers = YES;
    scrollView.borderType = NSBezelBorder;
    
    NSTextView *textView = [[NSTextView alloc] init];
    textView.editable = NO;
    textView.selectable = YES;
    textView.font = [NSFont systemFontOfSize:12.0];
    textView.backgroundColor = [NSColor textBackgroundColor];
    textView.textColor = [NSColor textColor];
    
    // Set the text and ensure it's displayed
    [textView setString:text];
    [textView setNeedsDisplay:YES];
    
    // Configure the text view frame properly
    NSSize textSize = [textView.textStorage size];
    [textView setFrame:NSMakeRect(0, 0, 452, MAX(276, textSize.height))];
    
    scrollView.documentView = textView;
    
    [containerView addSubview:scrollView];
    
    return containerView;
}

@end

@implementation GSLicenseStep

- (instancetype)initWithContent:(NSString *)content requiresAcceptance:(BOOL)requiresAcceptance {
    NSDebugLLog(@"gwcomp", @"[GSLicenseStep] Initializing license step with content length: %lu, requires acceptance: %@", 
          (unsigned long)content.length, requiresAcceptance ? @"YES" : @"NO");
    
    NSView *licenseView = [self createLicenseViewWithText:content requiresAcceptance:requiresAcceptance];
    
    self = [super initWithTitle:GSAFLocalizedString(@"Software License Agreement", @"License step title") 
                    description:GSAFLocalizedString(@"Please read the license agreement", @"License step description")
                           view:licenseView];
    if (self) {
        _licenseContent = [content copy];
        _requiresAcceptance = requiresAcceptance;
        self.stepType = GSAssistantStepTypeLicense;
        self.canProceed = !requiresAcceptance; // Can only proceed if acceptance not required or checkbox is checked
    }
    NSDebugLLog(@"gwcomp", @"[GSLicenseStep] License step initialized successfully");
    return self;
}

- (NSView *)createLicenseViewWithText:(NSString *)text requiresAcceptance:(BOOL)requiresAcceptance {
    NSView *containerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 350)];
    
    // Title with proper spacing from top (20px)
    NSTextField *titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(24, 306, 452, 24)];
    titleLabel.editable = NO;
    titleLabel.selectable = NO;
    titleLabel.bordered = NO;
    titleLabel.bezeled = NO;
    titleLabel.drawsBackground = NO;
    titleLabel.backgroundColor = [NSColor clearColor];
    titleLabel.font = [NSFont boldSystemFontOfSize:18.0];
    titleLabel.stringValue = GSAFLocalizedString(@"Software License Agreement", @"License agreement title");
    [containerView addSubview:titleLabel];
    
    // Determine scroll view frame based on whether acceptance checkbox is needed (24px from sides, spacing for checkbox)
    NSRect scrollFrame = requiresAcceptance ? 
        NSMakeRect(24, 56, 452, 240) :   // Leave 56px from bottom (20px + 24px for checkbox + 12px spacing)
        NSMakeRect(24, 20, 452, 276);    // Standard 20px from bottom
    
    // Text content in scroll view
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:scrollFrame];
    scrollView.hasVerticalScroller = YES;
    scrollView.hasHorizontalScroller = NO;
    scrollView.autohidesScrollers = YES;
    scrollView.borderType = NSBezelBorder;
    
    NSTextView *textView = [[NSTextView alloc] init];
    textView.editable = NO;
    textView.selectable = YES;
    textView.font = [NSFont systemFontOfSize:12.0];
    textView.backgroundColor = [NSColor textBackgroundColor];
    textView.textColor = [NSColor textColor];
    
    // Set the text and ensure it's displayed
    [textView setString:text];
    [textView setNeedsDisplay:YES];
    
    // Configure the text view frame properly
    NSSize textSize = [textView.textStorage size];
    CGFloat scrollHeight = requiresAcceptance ? 240 : 276;
    [textView setFrame:NSMakeRect(0, 0, 452, MAX(scrollHeight, textSize.height))];
    
    scrollView.documentView = textView;
    
    [containerView addSubview:scrollView];
    
    // Add acceptance checkbox if required (24px from sides, 20px from bottom, 24px height)
    if (requiresAcceptance) {
        NSButton *acceptCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect(24, 20, 452, 24)];
        acceptCheckbox.title = GSAFLocalizedString(@"I agree to the terms of this license agreement", @"License agreement checkbox");
        [acceptCheckbox setButtonType:NSSwitchButton];
        acceptCheckbox.target = self;
        acceptCheckbox.action = @selector(acceptanceChanged:);
        [containerView addSubview:acceptCheckbox];
    }
    
    return containerView;
}

- (void)acceptanceChanged:(NSButton *)sender {
    NSDebugLLog(@"gwcomp", @"[GSLicenseStep] License acceptance changed to: %@", sender.state == NSOnState ? @"YES" : @"NO");
    self.canProceed = (sender.state == NSOnState);
    
    // Notify the assistant window to update navigation buttons
    if (self.assistantWindow) {
        [self.assistantWindow updateNavigationButtons];
    }
}

- (NSString *)continueButtonTitle {
    return GSAFLocalizedString(@"Continue", @"Continue button title");
}

@end
