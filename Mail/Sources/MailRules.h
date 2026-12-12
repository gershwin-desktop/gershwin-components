/* MailRules: rules for new mail, kept in ~/Library/Mail/Rules.plist. A rule applies to messages arriving in
 * an Inbox (not to the first sync's backlog): when its field contains its text (case and accents
 * ignored), it moves the message to a mailbox, copies it to one, marks it read, flags it, moves it to the Trash, or gives it a color. Rules run in their
 * order; a move ends the run for that message. Message > Apply Rules runs them on the selection by hand. */
#import <Foundation/Foundation.h>
#import "MailStore.h"

typedef enum { MailRuleFrom = 0, MailRuleTo = 1, MailRuleSubject = 2, MailRuleAny = 3 } MailRuleField;
typedef enum { MailRuleMove = 0, MailRuleMarkRead = 1, MailRuleFlag = 2, MailRuleTrash = 3, MailRuleColor = 4,
	MailRuleCopy = 5 } MailRuleAction;

@interface MailRule : NSObject
{
@public
	NSString *name, *account, *text, *mailbox;	/* account: an identifier, or nil for every account; mailbox: IMAP name */
	MailRuleField field;
	MailRuleAction action;
	int color;	/* for MailRuleColor: a number of MailMessageColorNames */
	BOOL enabled;
}
+ (NSArray *) loadRules;
+ (BOOL) saveRules: (NSArray *)rules;
- (NSDictionary *) plist;
+ (MailRule *) ruleWithPlist: (NSDictionary *)d;
/* the rule's condition, for a message of the given account */
- (BOOL) matches: (MailMessageInfo *)m account: (NSString *)ident;
- (BOOL) endsRun;	/* a move: nothing after it applies */
- (NSString *) summary;	/* "From contains “ann” → Move to Friends" */
@end

/* the names of the colors a message can have, from color 1 on (color 0 is none) */
NSArray *MailMessageColorNames(void);

/* the enabled rules for an account, in order */
NSArray *MailRulesForAccount(NSString *ident);
