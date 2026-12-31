/* MailAccountPanel: adding or editing an account. The servers are filled in from the address (Gmail, iCloud,
 * Fastmail, Yahoo, Outlook.com, else imap./smtp. on its domain) and can be changed. "Sign in with" is a password or
 * OAuth with Google or Microsoft (MailOAuth: the browser, or a code to enter). Sign In logs in to the IMAP server
 * before the account is saved, so a wrong password or server is reported here and not later.
 *
 * MailAccountsWindow: Mail > Accounts…, the list of accounts with Add, Edit and Remove. */
#import <AppKit/AppKit.h>
#import "MailAccount.h"

@interface MailAccountPanel : NSObject
{
	NSPanel *panel;
	NSTextField *nameField, *emailField, *imapHost, *imapPort, *imapUser, *smtpHost, *smtpPort, *smtpUser;
	NSSecureTextField *passField;
	NSPopUpButton *imapSec, *smtpSec, *authPopup;
	BOOL authChosen;		/* the user picked the sign-in method: the address no longer decides it */
	MailAccount *existing;
	int cancelPipe[2];
	void (^completion)(MailAccount *);
	NSTextField *message;
	NSTextView *sigView;
	NSTextField *aliasField;
	NSButton *okButton, *cancelButton;
	NSButton *appPasswordButton;	/* Gmail with a password: where Google makes an app password */
	NSString *autoDomain;
	NSString *lookingUpDomain;	/* its servers are being looked up */
	NSString *lookedUpDomain;	/* its servers were looked up (found or not) */
	BOOL signInAfterLookup;		/* Sign In waits for the lookup */
	BOOL testing;
	BOOL cancelled;		/* the sign-in under way was called off */
	MailAccount *result;
}
/* Shows the panel (one at a time); done gets the account to save, or nil if cancelled. `existing` fills the fields
 * for editing. */
+ (void) showForAccount: (MailAccount *)existing completion: (void (^)(MailAccount *a))done;
@end

/* what the accounts window asks of its owner (the application) */
@protocol MailAccountsOwner
- (NSArray *) accounts;
- (void) addAccount: (id)sender;
- (void) editAccountAtIndex: (NSUInteger)i;
- (void) removeAccountAtIndex: (NSUInteger)i;
@end

@interface MailAccountsWindow : NSObject
{
	NSPanel *panel;
	NSTableView *table;
	NSButton *editButton, *removeButton;
	id owner;
	NSView *paneView;
}
- (id) initWithOwner: (id)o;
- (void) show;
- (void) reload;
- (NSView *) paneView;	/* the list and its buttons, for the Accounts pane of Preferences */
@end
