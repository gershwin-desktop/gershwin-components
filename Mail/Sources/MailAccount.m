/* MailAccount: one account's settings (see MailAccount.h). */
#import "MailAccount.h"
#import "MailUtil.h"
#include <sys/stat.h>

static NSString *
accounts_path(void)
{
	return [MailSupportDirectory() stringByAppendingPathComponent: @"Accounts.plist"];
}

/* A file-name-safe identifier from the address: "jane.doe@gmail.com" -> "jane.doe@gmail.com" with anything but
 * letters, digits, ".", "-", "_" and "@" replaced by "_". */
static NSString *
identifier_for(NSString *email)
{
	NSMutableString *r = [NSMutableString string];
	NSCharacterSet *ok = [NSCharacterSet characterSetWithCharactersInString:
	    @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_@"];
	NSUInteger i;
	for (i = 0; i < [email length]; i++) {
		unichar c = [email characterAtIndex: i];
		[r appendFormat: @"%C", (unichar)([ok characterIsMember: c] ? c : '_')];
	}
	return [r length] ? [r lowercaseString] : @"account";
}

NSString *const MailAccountChanged = @"MailAccountChanged";

@implementation MailAccount

+ (MailAuth) oauthProviderForEmail: (NSString *)addr
{
	NSString *domain = [[[addr componentsSeparatedByString: @"@"] lastObject] lowercaseString];
	if ([domain isEqualToString: @"gmail.com"] || [domain isEqualToString: @"googlemail.com"])
		return MailAuthGoogle;
	if ([domain isEqualToString: @"outlook.com"] || [domain isEqualToString: @"hotmail.com"] || [domain isEqualToString: @"live.com"] ||
	    [domain isEqualToString: @"msn.com"] || [domain hasPrefix: @"outlook."] || [domain hasPrefix: @"hotmail."])
		return MailAuthMicrosoft;
	return MailAuthPassword;
}

+ (BOOL) isGmail: (NSString *)addr
{
	NSString *domain = [[[addr componentsSeparatedByString: @"@"] lastObject] lowercaseString];
	return [addr rangeOfString: @"@"].location != NSNotFound &&
	    ([domain isEqualToString: @"gmail.com"] || [domain isEqualToString: @"googlemail.com"]);
}

+ (BOOL) isGoogleHosted: (NSString *)addr imapHost: (NSString *)host
{
	/* a domain of one's own can have its mail at Google; the server tells */
	NSString *h = [[host stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
	return [self isGmail: addr] || [h hasSuffix: @"gmail.com"] || [h hasSuffix: @"googlemail.com"];
}

+ (NSString *) gmailAppPasswordURL
{
	return @"https://myaccount.google.com/apppasswords";
}

+ (NSString *) password: (NSString *)password forEmail: (NSString *)addr imapHost: (NSString *)host
{
	if (![self isGoogleHosted: addr imapHost: host] || password == nil) {
		return password;
	}
	/* an app password is 16 letters; the spaces are only how Google shows it, and a copy from
	   the browser can bring no-break and zero-width spaces along */
	NSMutableCharacterSet *blanks = [[[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopy] autorelease];
	[blanks addCharactersInString: @"\u00A0\u200B\u200C\u200D\u2060\uFEFF"];
	return [[password componentsSeparatedByCharactersInSet: blanks] componentsJoinedByString: @""];
}

+ (NSString *) gmailAppPasswordProblem: (NSString *)password
{
	NSUInteger i, n = [password length];
	for (i = 0; i < n; i++) {
		unichar c = [password characterAtIndex: i];
		if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) {
			return NSLocalizedString(@"A Gmail app password has only letters. Copy the 16 letters Google shows, or type them; the spaces between them do not matter.", nil);
		}
	}
	if (n != 16) {
		return [NSString stringWithFormat: NSLocalizedString(@"A Gmail app password has 16 letters, this one has %lu. Copy the letters Google shows, or type them again; the spaces between them do not matter.", nil), (unsigned long)n];
	}
	return nil;
}

+ (NSString *) gmailAdviceForError: (NSString *)error
{
	NSString *e = [error lowercaseString];
	/* a message to nil answers location 0, which reads as found */
	if (e == nil) {
		return nil;
	}
	/* Google's own words follow the advice, so its reason is never hidden */
	NSString *reply = error;
	if ([reply hasPrefix: @"Login failed: "]) {
		reply = [reply substringFromIndex: [@"Login failed: " length]];
	}
	reply = [reply stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([e rangeOfString: @"web browser"].location != NSNotFound ||
	    [e rangeOfString: @"webalert"].location != NSNotFound) {
		return [NSString stringWithFormat: NSLocalizedString(@"Google wants this sign-in confirmed: sign in to Gmail in the browser, then choose Sign In again. Google answered: %@", nil), reply];
	}
	if ([e rangeOfString: @"application-specific password"].location != NSNotFound ||
	    [e rangeOfString: @"authenticationfailed"].location != NSNotFound ||
	    [e rangeOfString: @"invalid credentials"].location != NSNotFound ||
	    [e rangeOfString: @"refused the user name or password"].location != NSNotFound) {
		return [NSString stringWithFormat: NSLocalizedString(@"Google did not accept the password. Use an app password of this Google account (with 2-Step Verification on); changing the Google password revokes the old ones. Google answered: %@", nil), reply];
	}
	return nil;
}

+ (BOOL) knowsServersForEmail: (NSString *)addr
{
	NSString *domain = [[[addr componentsSeparatedByString: @"@"] lastObject] lowercaseString];
	return [addr rangeOfString: @"@"].location != NSNotFound &&
	    ([self isGmail: addr] || [domain isEqualToString: @"icloud.com"] || [domain isEqualToString: @"me.com"] ||
	     [domain isEqualToString: @"fastmail.com"] || [domain isEqualToString: @"fastmail.fm"] ||
	     [self oauthProviderForEmail: addr] == MailAuthMicrosoft ||
	     [domain hasPrefix: @"yahoo."] || [domain isEqualToString: @"ymail.com"]);
}

+ (MailAccount *) accountForEmail: (NSString *)addr
{
	MailAccount *a = [[[MailAccount alloc] init] autorelease];
	NSString *domain = [[[addr componentsSeparatedByString: @"@"] lastObject] lowercaseString];
	[a setEmail: addr];
	[a setImapUser: addr];
	[a setSmtpUser: addr];
	[a setImapPort: 993];
	[a setImapSecurity: MailSecurityTLS];
	[a setSmtpPort: 465];
	[a setSmtpSecurity: MailSecurityTLS];
	if ([domain isEqualToString: @"gmail.com"] || [domain isEqualToString: @"googlemail.com"]) {
		[a setImapHost: @"imap.gmail.com"];
		[a setSmtpHost: @"smtp.gmail.com"];
	} else if ([domain isEqualToString: @"icloud.com"] || [domain isEqualToString: @"me.com"]) {
		[a setImapHost: @"imap.mail.me.com"];
		[a setSmtpHost: @"smtp.mail.me.com"];
		[a setSmtpPort: 587];
		[a setSmtpSecurity: MailSecuritySTARTTLS];
		/* iCloud logs in with the name before the @ */
		[a setImapUser: [[addr componentsSeparatedByString: @"@"] objectAtIndex: 0]];
	} else if ([domain isEqualToString: @"fastmail.com"] || [domain isEqualToString: @"fastmail.fm"]) {
		[a setImapHost: @"imap.fastmail.com"];
		[a setSmtpHost: @"smtp.fastmail.com"];
	} else if ([MailAccount oauthProviderForEmail: addr] == MailAuthMicrosoft) {
		/* Outlook.com and Microsoft 365: OAuth only */
		[a setImapHost: @"outlook.office365.com"];
		[a setSmtpHost: @"smtp.office365.com"];
		[a setSmtpPort: 587];
		[a setSmtpSecurity: MailSecuritySTARTTLS];
		[a setAuth: MailAuthMicrosoft];
	} else if ([domain hasPrefix: @"yahoo."] || [domain isEqualToString: @"ymail.com"]) {
		[a setImapHost: @"imap.mail.yahoo.com"];
		[a setSmtpHost: @"smtp.mail.yahoo.com"];
	} else if ([domain length] > 0) {
		[a setImapHost: [@"imap." stringByAppendingString: domain]];
		[a setSmtpHost: [@"smtp." stringByAppendingString: domain]];
	}
	return a;
}

+ (NSArray *) loadAccounts
{
	NSArray *plist = [NSArray arrayWithContentsOfFile: accounts_path()];
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [plist objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		if (![d isKindOfClass: [NSDictionary class]] || [d objectForKey: @"Email"] == nil)
			continue;
		MailAccount *a = [[[MailAccount alloc] init] autorelease];
		ASSIGN(a->identifier, [d objectForKey: @"Identifier"]);
		[a setFullName: [d objectForKey: @"FullName"]];
		[a setEmail: [d objectForKey: @"Email"]];
		[a setPassword: [d objectForKey: @"Password"]];
		[a setImapHost: [d objectForKey: @"IMAPHost"]];
		[a setImapUser: [d objectForKey: @"IMAPUser"]];
		[a setImapPort: [[d objectForKey: @"IMAPPort"] intValue]];
		[a setImapSecurity: [[d objectForKey: @"IMAPSecurity"] intValue]];
		[a setSmtpHost: [d objectForKey: @"SMTPHost"]];
		[a setSmtpUser: [d objectForKey: @"SMTPUser"]];
		[a setSmtpPort: [[d objectForKey: @"SMTPPort"] intValue]];
		[a setSmtpSecurity: [[d objectForKey: @"SMTPSecurity"] intValue]];
		[a setAuth: [[d objectForKey: @"Auth"] intValue]];
		[a setRefreshToken: [[d objectForKey: @"RefreshToken"] length] ? [d objectForKey: @"RefreshToken"] : nil];
		[a setSignature: [d objectForKey: @"Signature"]];
		[a setAliases: [d objectForKey: @"Aliases"]];
		[r addObject: a];
	}
	return r;
}

+ (BOOL) saveAccounts: (NSArray *)accounts
{
	NSMutableArray *plist = [NSMutableArray array];
	NSEnumerator *e = [accounts objectEnumerator];
	MailAccount *a;
	while ((a = [e nextObject]) != nil) {
		[plist addObject: [NSDictionary dictionaryWithObjectsAndKeys:
		    [a identifier], @"Identifier",
		    [a fullName] ? [a fullName] : @"", @"FullName",
		    [a email], @"Email",
		    [a password] ? [a password] : @"", @"Password",
		    [a imapHost] ? [a imapHost] : @"", @"IMAPHost",
		    [a imapUser] ? [a imapUser] : @"", @"IMAPUser",
		    [NSNumber numberWithInt: [a imapPort]], @"IMAPPort",
		    [NSNumber numberWithInt: [a imapSecurity]], @"IMAPSecurity",
		    [a smtpHost] ? [a smtpHost] : @"", @"SMTPHost",
		    [a smtpUser] ? [a smtpUser] : @"", @"SMTPUser",
		    [NSNumber numberWithInt: [a smtpPort]], @"SMTPPort",
		    [NSNumber numberWithInt: [a smtpSecurity]], @"SMTPSecurity",
		    [NSNumber numberWithInt: [a auth]], @"Auth",
		    [a refreshToken] ? [a refreshToken] : @"", @"RefreshToken",
		    [a signature] ? [a signature] : @"", @"Signature",
		    [a aliases] ? [a aliases] : [NSArray array], @"Aliases",
		    nil]];
	}
	NSString *p = accounts_path();
	/* created 0600 before the password is written into it */
	if (![[NSFileManager defaultManager] fileExistsAtPath: p])
		[[NSFileManager defaultManager] createFileAtPath: p contents: [NSData data] attributes:
		    [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0600] forKey: NSFilePosixPermissions]];
	chmod([p fileSystemRepresentation], 0600);
	BOOL ok = [plist writeToFile: p atomically: NO];
	chmod([p fileSystemRepresentation], 0600);
	return ok;
}

- (void) dealloc
{
	[identifier release]; [fullName release]; [email release]; [password release];
	[imapHost release]; [imapUser release]; [smtpHost release]; [smtpUser release]; [refreshToken release];
	[signature release]; [aliases release];
	[super dealloc];
}

- (NSString *) identifier
{
	if (identifier == nil)
		ASSIGN(identifier, identifier_for(email ? email : @""));
	return identifier;
}
- (NSString *) fullName { return fullName; }
- (NSString *) email { return email; }
- (NSString *) password { return password; }
- (NSString *) imapHost { return imapHost; }
- (NSString *) imapUser { return [imapUser length] ? imapUser : email; }
- (int) imapPort { return imapPort > 0 ? imapPort : (imapSecurity == MailSecurityTLS ? 993 : 143); }
- (MailSecurity) imapSecurity { return imapSecurity; }
- (NSString *) smtpHost { return smtpHost; }
- (NSString *) smtpUser { return [smtpUser length] ? smtpUser : [self imapUser]; }
- (int) smtpPort { return smtpPort > 0 ? smtpPort : (smtpSecurity == MailSecurityTLS ? 465 : 587); }
- (MailSecurity) smtpSecurity { return smtpSecurity; }

- (NSString *) fromAddress
{
	if ([fullName length] == 0)
		return email;
	/* quoted when the name has characters with a meaning in an address */
	NSCharacterSet *special = [NSCharacterSet characterSetWithCharactersInString: @"()<>[]:;@\\,.\""];
	NSString *n = fullName;
	if ([n rangeOfCharacterFromSet: special].location != NSNotFound)
		n = [NSString stringWithFormat: @"\"%@\"", [[n stringByReplacingOccurrencesOfString: @"\\" withString: @"\\\\"]
		    stringByReplacingOccurrencesOfString: @"\"" withString: @"\\\""]];
	return [NSString stringWithFormat: @"%@ <%@>", n, email];
}

- (void) setFullName: (NSString *)s { ASSIGN(fullName, s); }
- (void) setEmail: (NSString *)s { ASSIGN(email, [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]); }
- (void) setPassword: (NSString *)s { ASSIGN(password, s); }
- (void) setImapHost: (NSString *)s { ASSIGN(imapHost, [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]); }
- (void) setImapUser: (NSString *)s { ASSIGN(imapUser, s); }
- (void) setImapPort: (int)p { imapPort = p; }
- (void) setImapSecurity: (MailSecurity)s { imapSecurity = s; }
- (void) setSmtpHost: (NSString *)s { ASSIGN(smtpHost, [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]); }
- (void) setSmtpUser: (NSString *)s { ASSIGN(smtpUser, s); }
- (void) setSmtpPort: (int)p { smtpPort = p; }
- (void) setSmtpSecurity: (MailSecurity)s { smtpSecurity = s; }
- (MailAuth) auth { return auth; }
- (void) setAuth: (MailAuth)a { auth = a; }
- (NSString *) refreshToken { return refreshToken; }
- (void) setRefreshToken: (NSString *)t { ASSIGN(refreshToken, t); }
- (BOOL) usesOAuth { return auth != MailAuthPassword; }
- (NSString *) signature { return signature; }
- (void) setSignature: (NSString *)s { ASSIGN(signature, [s length] ? s : nil); }
- (NSArray *) aliases { return aliases; }
- (void) setAliases: (NSArray *)a { ASSIGN(aliases, [a isKindOfClass: [NSArray class]] && [a count] ? a : nil); }

- (NSArray *) fromAddresses
{
	NSMutableArray *r = [NSMutableArray arrayWithObject: [self fromAddress]];
	NSEnumerator *e = [aliases objectEnumerator];
	NSString *al;
	while ((al = [e nextObject]) != nil) {
		if ([al rangeOfString: @"<"].location != NSNotFound || [fullName length] == 0)
			[r addObject: al];
		else {
			NSString *saved = email;
			email = al;	/* fromAddress with this address: the name quoted the same way */
			[r addObject: [self fromAddress]];
			email = saved;
		}
	}
	return r;
}
@end
