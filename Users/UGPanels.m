/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGPanels.h"
#import "UGControls.h"
#import "UGAccountRules.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 440.0;
static const CGFloat kErrorHeight = 30.0;

/* Lays out rows of label + control from the top of a panel's content
   view, the error label and the two buttons at the bottom, and runs it
   modally. Subclasses supply the rows and check them. */
@interface UGFormPanel : NSObject
{
    @protected
    NSPanel *_panel;
    NSTextField *_errorLabel;
    NSButton *_okButton;
    NSButton *_cancelButton;
}
- (instancetype)initWithTitle:(NSString *)title okTitle:(NSString *)okTitle;
/* Pairs of (label or nil, control); a hidden control's row is left out. */
- (NSArray *)rows;
/* nil when what was typed is accepted, else why not. */
- (NSString *)validationError;
- (void)layoutRows;
- (BOOL)runPanel;
@end

@implementation UGFormPanel

- (instancetype)initWithTitle:(NSString *)title okTitle:(NSString *)okTitle
{
    if ((self = [super init])) {
        _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, 200)
                                            styleMask:NSTitledWindowMask
                                              backing:NSBackingStoreBuffered
                                                defer:YES];
        [_panel setTitle:title];
        [_panel setReleasedWhenClosed:NO];
        _errorLabel = UGMakeWrappingLabel(METRICS_FONT_SYSTEM_REGULAR_11);
        [_errorLabel setTextColor:[NSColor redColor]];
        _okButton = UGMakeButton(okTitle, self, @selector(ok:));
        [_okButton setKeyEquivalent:@"\r"];
        _cancelButton = UGMakeButton(UGLocalized(@"Cancel"), self, @selector(cancel:));
        [_cancelButton setKeyEquivalent:@"\e"];
        NSView *content = [_panel contentView];
        [content addSubview:_errorLabel];
        [content addSubview:_okButton];
        [content addSubview:_cancelButton];
    }
    return self;
}

- (NSArray *)rows
{
    return @[];
}

- (NSString *)validationError
{
    return nil;
}

- (void)layoutRows
{
    NSArray *rows = [self rows];
    NSMutableArray *labels = [NSMutableArray array];
    NSUInteger visible = 0;
    for (NSUInteger i = 0; i + 1 < [rows count]; i += 2) {
        NSView *control = [rows objectAtIndex:i + 1];
        if ([control isHidden]) {
            continue;
        }
        visible++;
        if ([rows objectAtIndex:i] != [NSNull null]) {
            [labels addObject:[rows objectAtIndex:i]];
        }
    }
    const CGFloat margin = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
    CGFloat labelW = UGWidestLabel(labels);
    CGFloat fieldX = margin + labelW + METRICS_SPACE_8;
    CGFloat fieldW = kPanelWidth - fieldX - margin;
    CGFloat buttonsH = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
    CGFloat height = METRICS_CONTENT_TOP_MARGIN + METRICS_SPACE_8
        + visible * rowH + (visible > 0 ? visible - 1 : 0) * METRICS_SPACE_8
        + METRICS_SPACE_8 + kErrorHeight + buttonsH;
    [_panel setContentSize:NSMakeSize(kPanelWidth, height)];

    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - METRICS_SPACE_8 - rowH;
    for (NSUInteger i = 0; i + 1 < [rows count]; i += 2) {
        id label = [rows objectAtIndex:i];
        NSView *control = [rows objectAtIndex:i + 1];
        if (label != [NSNull null]) {
            [label setHidden:[control isHidden]];
        }
        if ([control isHidden]) {
            continue;
        }
        if (label != [NSNull null]) {
            UGPlaceLabel(label, margin, y, labelW);
        }
        [control setFrame:NSMakeRect(fieldX, y, fieldW, rowH)];
        y -= rowH + METRICS_SPACE_8;
    }
    [_errorLabel setFrame:NSMakeRect(fieldX, buttonsH, fieldW, kErrorHeight)];

    CGFloat x = kPanelWidth - margin - NSWidth([_okButton frame]);
    [_okButton setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
    x -= METRICS_BUTTON_HORIZ_INTERSPACE + NSWidth([_cancelButton frame]);
    [_cancelButton setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
}

- (void)ok:(id)sender
{
    NSString *error = [self validationError];
    if (error != nil) {
        [_errorLabel setStringValue:error];
        return;
    }
    [NSApp stopModalWithCode:NSOKButton];
}

- (void)cancel:(id)sender
{
    [NSApp stopModalWithCode:NSCancelButton];
}

- (BOOL)runPanel
{
    [self layoutRows];
    [_panel center];
    NSInteger result = [NSApp runModalForWindow:_panel];
    [_panel orderOut:nil];
    return result == NSOKButton;
}

@end

#pragma mark - New account

@interface UGNewAccountPanel ()
@property (nonatomic, readwrite) UGNewItemKind kind;
@property (nonatomic, readwrite) NSString *realName;
@property (nonatomic, readwrite) NSString *name;
@property (nonatomic, readwrite) NSString *password;
@end

@interface UGNewAccountForm : UGFormPanel <NSTextFieldDelegate>
{
    @public
    UGDirectory *_directory;
    BOOL (^_systemHasName)(NSString *);
    NSPopUpButton *_kindPopUp;
    NSTextField *_realNameField;
    NSTextField *_nameField;
    NSSecureTextField *_passwordField;
    NSSecureTextField *_verifyField;
    NSButton *_noPasswordBox;
    NSTextField *_kindLabel, *_realNameLabel, *_nameLabel, *_passwordLabel, *_verifyLabel;
    /* The user name follows the real name until the user types one. */
    BOOL _nameTyped;
}
@end

@implementation UGNewAccountForm

- (instancetype)initWithDirectory:(UGDirectory *)directory
                    systemHasName:(BOOL (^)(NSString *))systemHasName
{
    if ((self = [super initWithTitle:UGLocalized(@"New Account") okTitle:UGLocalized(@"Create")])) {
        _directory = directory;
        _systemHasName = [systemHasName copy];
        _kindLabel = UGMakeLabel(UGLocalized(@"Kind:"), NSRightTextAlignment);
        _kindPopUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [_kindPopUp addItemsWithTitles:@[ UGLocalized(@"Standard account"),
                                          UGLocalized(@"Administrator"),
                                          UGLocalized(@"Group") ]];
        [_kindPopUp setTarget:self];
        [_kindPopUp setAction:@selector(kindChanged:)];
        _realNameLabel = UGMakeLabel(UGLocalized(@"Full name:"), NSRightTextAlignment);
        _realNameField = [[NSTextField alloc] initWithFrame:NSZeroRect];
        [_realNameField setDelegate:self];
        _nameLabel = UGMakeLabel(UGLocalized(@"User name:"), NSRightTextAlignment);
        _nameField = [[NSTextField alloc] initWithFrame:NSZeroRect];
        [_nameField setDelegate:self];
        _passwordLabel = UGMakeLabel(UGLocalized(@"Password:"), NSRightTextAlignment);
        _passwordField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
        _verifyLabel = UGMakeLabel(UGLocalized(@"Verify:"), NSRightTextAlignment);
        _verifyField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
        _noPasswordBox = UGMakeCheckbox(UGLocalized(@"Log in without a password"), self, @selector(noPasswordChanged:));
        [_noPasswordBox setToolTip:UGLocalized(@"Anyone at this computer can then log in to the account.")];
        NSView *content = [_panel contentView];
        for (NSView *v in [self rows]) {
            if ((id)v != [NSNull null]) {
                [content addSubview:v];
            }
        }
        [_realNameField setNextKeyView:_nameField];
        [_nameField setNextKeyView:_passwordField];
        [_passwordField setNextKeyView:_verifyField];
        [_verifyField setNextKeyView:_realNameField];
        [_panel setInitialFirstResponder:_realNameField];
    }
    return self;
}

- (NSArray *)rows
{
    return @[ _kindLabel, _kindPopUp,
              _realNameLabel, _realNameField,
              _nameLabel, _nameField,
              _passwordLabel, _passwordField,
              _verifyLabel, _verifyField,
              [NSNull null], _noPasswordBox ];
}

- (UGNewItemKind)kind
{
    return (UGNewItemKind)[_kindPopUp indexOfSelectedItem];
}

- (void)kindChanged:(id)sender
{
    BOOL group = [self kind] == UGNewGroup;
    [_realNameField setHidden:group];
    [_passwordField setHidden:group];
    [_verifyField setHidden:group];
    [_noPasswordBox setHidden:group];
    [_nameLabel setStringValue:UGLocalized(group ? @"Group name:" : @"User name:")];
    [_errorLabel setStringValue:@""];
    [self layoutRows];
    [_panel makeFirstResponder:group ? _nameField : _realNameField];
}

- (void)noPasswordChanged:(id)sender
{
    BOOL none = [_noPasswordBox state] == NSOnState;
    [_passwordField setEnabled:!none];
    [_verifyField setEnabled:!none];
    if (none) {
        [_passwordField setStringValue:@""];
        [_verifyField setStringValue:@""];
    }
}

- (void)controlTextDidChange:(NSNotification *)note
{
    if ([note object] == _nameField) {
        _nameTyped = YES;
    } else if ([note object] == _realNameField && !_nameTyped) {
        [_nameField setStringValue:[UGAccountRules userNameForRealName:[_realNameField stringValue]]];
    }
}

- (NSString *)validationError
{
    NSString *name = [_nameField stringValue];
    if ([self kind] == UGNewGroup) {
        return [UGAccountRules errorForNewGroupName:name inDirectory:_directory systemHasName:_systemHasName];
    }
    NSString *error = [UGAccountRules errorForNewUserName:name inDirectory:_directory systemHasName:_systemHasName];
    if (error == nil && [_noPasswordBox state] != NSOnState) {
        error = [UGAccountRules errorForPassword:[_passwordField stringValue]
                                    verification:[_verifyField stringValue]];
    }
    return error;
}

@end

@implementation UGNewAccountPanel
{
    UGNewAccountForm *_form;
}

- (instancetype)initWithDirectory:(UGDirectory *)directory
                    systemHasName:(BOOL (^)(NSString *))systemHasName
{
    if ((self = [super init])) {
        _form = [[UGNewAccountForm alloc] initWithDirectory:directory systemHasName:systemHasName];
    }
    return self;
}

- (BOOL)runModal
{
    if (![_form runPanel]) {
        return NO;
    }
    self.kind = [_form kind];
    self.name = [_form->_nameField stringValue];
    self.realName = [[_form->_realNameField stringValue]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    self.password = [_form->_noPasswordBox state] == NSOnState ? nil : [_form->_passwordField stringValue];
    return YES;
}

@end

#pragma mark - Password

@interface UGPasswordForm : UGFormPanel
{
    @public
    NSSecureTextField *_passwordField;
    NSSecureTextField *_verifyField;
    NSTextField *_passwordLabel, *_verifyLabel;
}
@end

@implementation UGPasswordForm

- (instancetype)initWithAccountTitle:(NSString *)title
{
    NSString *panelTitle = [NSString stringWithFormat:UGLocalized(@"Password of \"%@\""), title];
    if ((self = [super initWithTitle:panelTitle okTitle:UGLocalized(@"Set Password")])) {
        _passwordLabel = UGMakeLabel(UGLocalized(@"New password:"), NSRightTextAlignment);
        _passwordField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
        _verifyLabel = UGMakeLabel(UGLocalized(@"Verify:"), NSRightTextAlignment);
        _verifyField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
        NSView *content = [_panel contentView];
        for (NSView *v in [self rows]) {
            [content addSubview:v];
        }
        [_passwordField setNextKeyView:_verifyField];
        [_verifyField setNextKeyView:_passwordField];
        [_panel setInitialFirstResponder:_passwordField];
    }
    return self;
}

- (NSArray *)rows
{
    return @[ _passwordLabel, _passwordField, _verifyLabel, _verifyField ];
}

- (NSString *)validationError
{
    return [UGAccountRules errorForPassword:[_passwordField stringValue] verification:[_verifyField stringValue]];
}

@end

@implementation UGPasswordPanel
{
    UGPasswordForm *_form;
}

- (instancetype)initWithAccountTitle:(NSString *)title
{
    if ((self = [super init])) {
        _form = [[UGPasswordForm alloc] initWithAccountTitle:title];
    }
    return self;
}

- (NSString *)runModal
{
    return [_form runPanel] ? [_form->_passwordField stringValue] : nil;
}

@end
