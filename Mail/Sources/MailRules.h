/* MailRules: rules for new mail, kept in ~/Library/Mail/Rules.plist. A rule applies to messages arriving in
 * an Inbox (not to the first sync's backlog): when any or all of its conditions are met (a field that contains, does
 * not contain, begins with, ends with or is a text; case and accents ignored), it moves the message to a mailbox,
 * copies it to one, marks it read, flags it, moves it to the Trash, gives it a color or plays a sound. Rules run in
 * their order; a move ends the run for that message. Message > Apply Rules runs them on the selection by hand. */
#import <Foundation/Foundation.h>
#import "MailStore.h"

typedef enum { MailRuleFrom = 0, MailRuleTo = 1, MailRuleSubject = 2, MailRuleAny = 3 } MailRuleField;
typedef enum { MailRuleContains = 0, MailRuleNotContains = 1, MailRuleBeginsWith = 2, MailRuleEndsWith = 3,
	MailRuleIsEqual = 4 } MailRuleOperator;
typedef enum { MailRuleMove = 0, MailRuleMarkRead = 1, MailRuleFlag = 2, MailRuleTrash = 3, MailRuleColor = 4,
	MailRuleCopy = 5, MailRuleSound = 6 } MailRuleAction;

/* one condition of a rule: {Field, Operator (NSNumber), Text} */
NSDictionary *MailRuleCondition(MailRuleField field, MailRuleOperator op, NSString *text);
/* the names of the fields and operators, in the order of their numbers, as the editor's pop-ups show them */
NSArray *MailRuleFieldNames(void);
NSArray *MailRuleOperatorNames(void);

@interface MailRule : NSObject
{
@public
	NSString *name, *account, *mailbox;	/* account: an identifier, or nil for every account; mailbox: IMAP name */
	NSArray *conditions;	/* MailRuleCondition dictionaries, at least one */
	BOOL matchAll;		/* all of them must be met, else any */
	MailRuleAction action;
	int color;	/* for MailRuleColor: a number of MailMessageColorNames */
	NSString *sound;	/* for MailRuleSound: a name of MailSoundNames */
	BOOL enabled;
}
+ (NSArray *) loadRules;
+ (BOOL) saveRules: (NSArray *)rules;
- (NSDictionary *) plist;
+ (MailRule *) ruleWithPlist: (NSDictionary *)d;
/* Message > Make Rule from Sender: mail from this message's sender, for its account, moved (to a mailbox the
 * editor asks for) */
+ (MailRule *) ruleFromSenderOf: (MailMessageInfo *)m account: (NSString *)ident;
/* the rule's condition, for a message of the given account */
- (BOOL) matches: (MailMessageInfo *)m account: (NSString *)ident;
- (BOOL) endsRun;	/* a move: nothing after it applies */
- (NSString *) summary;	/* "From contains “ann” → Move to Friends"; conditions joined by "and" or "or" */
/* whether the conditions say anything (each has a text) */
- (BOOL) hasConditions;
@end

/* the names of the colors a message can have, from color 1 on (color 0 is none) */
NSArray *MailMessageColorNames(void);

/* the enabled rules for an account, in order */
NSArray *MailRulesForAccount(NSString *ident);
