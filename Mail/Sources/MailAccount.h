/* MailAccount: one mail account's settings, kept in ~/Library/Mail/Accounts.plist (mode 0600: it holds the
 * password, there being no keychain on this system). */
#import <Foundation/Foundation.h>

typedef enum { MailSecurityTLS = 0, MailSecuritySTARTTLS = 1, MailSecurityNone = 2 } MailSecurity;
/* how the account logs in: a password (or app password), or OAuth 2.0 (XOAUTH2) with Google or Microsoft */
typedef enum { MailAuthPassword = 0, MailAuthGoogle = 1, MailAuthMicrosoft = 2 } MailAuth;

@interface MailAccount : NSObject
{
	NSString *identifier, *fullName, *email, *password;
	NSString *imapHost, *imapUser, *smtpHost, *smtpUser;
	int imapPort, smtpPort;
	MailSecurity imapSecurity, smtpSecurity;
	MailAuth auth;
	NSString *refreshToken;		/* OAuth: kept in Accounts.plist like the password */
	NSString *signature;
	NSArray *aliases;		/* other addresses mail can be sent from ("addr" or "Name <addr>") */
}
/* the OAuth provider for an address (gmail.com: Google; outlook.com, hotmail.com, live.com, msn.com: Microsoft), else
 * MailAuthPassword */
+ (MailAuth) oauthProviderForEmail: (NSString *)email;
/* settings guessed from the address: Gmail, iCloud, Fastmail, Yahoo, else imap./smtp. on the domain */
+ (MailAccount *) accountForEmail: (NSString *)email;
/* the address is at a provider whose servers Mail knows (accountForEmail: needs no guess) */
+ (BOOL) knowsServersForEmail: (NSString *)email;

/* Gmail (gmail.com, googlemail.com). Google takes an account's own password for mail from no application: signing
 * in is with Google's page (OAuth, with a client ID, see MailOAuth.h), or with an app password, which Google offers
 * once 2-Step Verification is on. */
+ (BOOL) isGmail: (NSString *)email;
/* where Google makes app passwords */
+ (NSString *) gmailAppPasswordURL;
/* the password as the server wants it: Google shows an app password in groups of four ("abcd efgh ijkl mnop") */
/* Gmail, or a domain of one's own whose mail Google keeps (the IMAP server is Google's) */
+ (BOOL) isGoogleHosted: (NSString *)email imapHost: (NSString *)host;
+ (NSString *) password: (NSString *)password forEmail: (NSString *)email imapHost: (NSString *)host;
/* what to tell a Gmail user whose sign-in the server refused with ERROR, or nil when it is not that */
/* why a Gmail app password cannot be right (not 16 letters once blanks are gone), or nil */
+ (NSString *) gmailAppPasswordProblem: (NSString *)password;
+ (NSString *) gmailAdviceForError: (NSString *)error;
+ (NSArray *) loadAccounts;
+ (BOOL) saveAccounts: (NSArray *)accounts;

- (NSString *) identifier;	/* stable: the folder name of its Maildirs and its key in the index */
- (NSString *) fullName;
- (NSString *) email;
- (NSString *) password;
- (NSString *) imapHost;
- (NSString *) imapUser;
- (int) imapPort;
- (MailSecurity) imapSecurity;
- (NSString *) smtpHost;
- (NSString *) smtpUser;
- (int) smtpPort;
- (MailSecurity) smtpSecurity;
/* "Full Name <email>" */
- (NSString *) fromAddress;

- (void) setFullName: (NSString *)s;
- (void) setEmail: (NSString *)s;
- (void) setPassword: (NSString *)s;
- (void) setImapHost: (NSString *)s;
- (void) setImapUser: (NSString *)s;
- (void) setImapPort: (int)p;
- (void) setImapSecurity: (MailSecurity)s;
- (void) setSmtpHost: (NSString *)s;
- (void) setSmtpUser: (NSString *)s;
- (void) setSmtpPort: (int)p;
- (void) setSmtpSecurity: (MailSecurity)s;
- (MailAuth) auth;
- (void) setAuth: (MailAuth)a;
- (NSString *) refreshToken;
- (void) setRefreshToken: (NSString *)t;
- (BOOL) usesOAuth;
- (NSString *) signature;	/* added under "-- " to new messages, replies and forwards; nil or empty for none */
- (void) setSignature: (NSString *)s;
- (NSArray *) aliases;
- (void) setAliases: (NSArray *)a;
/* "Name <email>" and each alias with the account's name (unless it has one): the From menu's choices */
- (NSArray *) fromAddresses;
@end

/* posted (main thread) when a background refresh changed an account's saved settings (a new refresh token) */
extern NSString *const MailAccountChanged;
