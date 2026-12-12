/* MailSMTP: sends one message through the account's submission server (libetpan's mailsmtp over MailTLS).
 * Synchronous: call it off the main thread. */
#import <Foundation/Foundation.h>
#import "MailAccount.h"

/* recipients: the bare addresses of To, Cc and Bcc. NO with a reason in *err on failure. */
BOOL MailSendMessage(MailAccount *account, NSData *raw, NSArray *recipients, NSString **err);
/* connects and signs in to the outgoing server, sending nothing (Connection Doctor) */
BOOL MailCheckOutgoingServer(MailAccount *account, NSString **err);
