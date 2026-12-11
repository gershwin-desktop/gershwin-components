/* MailOutbox: messages on their way out, kept in ~/Library/Mail/Outbox (the message as an .eml and its
 * details in a .plist beside it), so none is lost to a closed Mail or a missing network.
 *
 * Send puts a message here to go a few seconds later (MailUndoSendDelay, 5; 0 sends at once): until then Undo Send
 * takes it back. Send Later puts it here for a chosen time. A timer on the main thread sends what is due through the
 * account's session; a failure stays, with its reason, and is tried again after 30 s, 2, 5, then every 15 minutes.
 * Posts MailOutboxChanged (main thread) whenever an item comes, goes or changes. Main thread only. */
#import <Foundation/Foundation.h>

extern NSString *const MailOutboxChanged;

/* the item's details: Id, Account (identifier), Recipients, Bcc, SendAt (NSDate), Draft (Message-ID of the draft it
 * came from), ReplyTo (the rowid of the message answered), Subject, To, Error (the last failure), Undoable (YES while
 * the Undo Send moment lasts) */
@interface MailOutbox : NSObject
{
	NSMutableArray *items;		/* dictionaries, oldest first */
	NSTimer *timer;
	NSMutableSet *sending;		/* ids being sent */
	id (^sessionFor)(NSString *account);
}
+ (MailOutbox *) shared;
/* how to reach an account's session (MailSession), given by the application */
- (void) setSessionLookup: (id (^)(NSString *account))lookup;
- (NSString *) add: (NSData *)raw details: (NSDictionary *)details;
- (NSArray *) items;
- (NSData *) messageFor: (NSString *)ident;
- (NSDictionary *) itemFor: (NSString *)ident;
/* takes it out without sending: its message and details for the compose window (nil if it is already going) */
- (NSDictionary *) takeBack: (NSString *)ident;
- (void) sendNow: (NSString *)ident;
- (void) tick;			/* sends what is due, and sets the timer for what is next */
- (BOOL) isSending: (NSString *)ident;
- (NSDate *) nextWake;		/* when its timer fires next; nil: none set */
@end
