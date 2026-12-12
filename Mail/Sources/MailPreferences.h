/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailPreferences: Mail > Preferences, one window whose toolbar picks a pane:
 * General (how often mail is checked, the new mail sound, how far back a
 * mailbox is first fetched), Accounts and Rules (the lists that were windows
 * of their own), Viewing, Composing and Signatures (named signatures to choose
 * from in a message, next to From).  Every choice takes effect at once and
 * is kept in the application's defaults.
 */
#import <AppKit/AppKit.h>

/* the panes, as the toolbar names them */
extern NSString *const MailPrefsGeneral;
extern NSString *const MailPrefsAccounts;
extern NSString *const MailPrefsRules;
extern NSString *const MailPrefsFonts;
extern NSString *const MailPrefsViewing;
extern NSString *const MailPrefsComposing;
extern NSString *const MailPrefsSignatures;

/* posted when a choice the open windows show changes; the userInfo's "Key" is the defaults key */
extern NSString *const MailPreferencesChanged;

/* what the window asks of the application */
@protocol MailPreferencesOwner
- (NSView *) accountsPaneView;		/* the list of accounts with Add, Edit and Remove */
- (NSView *) rulesPaneView;		/* the list of rules */
- (void) preparePane: (NSString *)pane;	/* fills a list before it is shown */
@end

@interface MailPreferences : NSObject
{
	NSWindow *window;
	id owner;
	NSMutableDictionary *panes;	/* identifier -> view */
	NSString *shown;
	NSPopUpButton *checkPopup, *soundPopup, *daysPopup, *layoutPopup, *formatPopup, *undoPopup;
	NSPopUpButton *downloadsPopup;	/* the folder chosen, Downloads, Desktop, Other... */
	NSButton *conversationsBox, *unreadBoldBox, *plainBox, *spellingBox, *notifyBox, *fixedBox, *quotesBox;
	NSButton *bccMyselfBox, *quoteOriginalBox, *sameFormatBox;
	NSPopUpButton *listSizePopup, *messageSizePopup;
	NSMutableArray *signatures;	/* the Signatures pane's: mutable dictionaries of Name and Text */
	NSTableView *signatureTable;
	NSTextView *signatureText;
	NSButton *removeSignatureButton;
	BOOL renamingSignature;		/* a name was just typed: the row stays chosen */
}
- (id) initWithOwner: (id)o;
- (void) showPane: (NSString *)identifier;
/* Mail > Preferences: the pane last shown, General the first time */
- (void) showLastPane;
/* Format > Bigger (up > 0) or Smaller in a message: the next size of Fonts & Colors' Message text */
- (void) stepMessageTextSize: (int)up;
@end

/* the seconds between checks of every folder (MailCheckInterval, 120) */
NSTimeInterval MailCheckInterval(void);
/* plays the sound chosen for new mail, if any (MailNewMailSound) */
void MailPlayNewMailSound(void);
/* the sounds in the Library/Sounds folders by name, sorted; one played by its name (nothing if it is not there) */
NSArray *MailSoundNames(void);
void MailPlaySoundNamed(NSString *name);
/* a notification on the desktop for new messages (MailNotifyNewMail, on), while Mail is not in front */
void MailNotifyNewMail(NSArray *msgs);
