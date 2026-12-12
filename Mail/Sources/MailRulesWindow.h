/* MailRulesWindow: Mail > Rules…, the list of rules (MailRules.h) with each one's checkbox, Add, Edit and Remove,
 * and the editor of one rule: account, field, text, action and the mailbox to move to. */
#import <AppKit/AppKit.h>
#import "MailRules.h"

@interface MailRulesWindow : NSObject
{
	NSPanel *panel;
	NSTableView *table;
	NSButton *editButton, *removeButton;
	NSMutableArray *rules;
	NSArray *accounts;		/* MailAccount, for the editor's popups */
	NSView *paneView;
}
- (id) initWithAccounts: (NSArray *)accounts;
- (void) setAccounts: (NSArray *)accounts;
- (void) show;
- (NSView *) paneView;	/* the list and its buttons, for the Rules pane of Preferences */
- (void) reload;	/* the rules as saved */
@end
