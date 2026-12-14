/* MailUtil: small shared helpers (see MailUtil.h). */
#import "MailUtil.h"
#import <AppKit/AppKit.h>
#include <libetpan/libetpan-config.h>
#include <libetpan/mailimf.h>
#include <libetpan/mailmime_decode.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

@interface MailBlockBox : NSObject
{
	void (^blk)(void);
}
- (id) initWithBlock: (void (^)(void))b;
- (void) fire;
@end

@implementation MailBlockBox
- (id) initWithBlock: (void (^)(void))b { self = [super init]; blk = [b copy]; return self; }
- (void) fire
{
	blk();
	MailWakeEventLoop();
}
- (void) dealloc { [blk release]; [super dealloc]; }
@end

/* GNUstep draws windows that need it (and flushes to X) after it handles an event; a performSelector from another
 * thread is not one, so without an event (a mouse move, a key) the change stays undrawn. An application-defined
 * event, at most one queued at a time, makes the event loop go round. */
static BOOL wake_pending;

void
MailWakeEventLoop(void)
{
	if (wake_pending || NSApp == nil)
		return;
	wake_pending = YES;
	[NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined location: NSZeroPoint modifierFlags: 0
	    timestamp: 0 windowNumber: 0 context: nil subtype: MAILAPP_WAKE_SUBTYPE data1: 0 data2: 0] atStart: NO];
}

void
MailWakeEventHandled(void)
{
	wake_pending = NO;
}

void
MailRunOnMain(void (^block)(void))
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	MailBlockBox *b = [[MailBlockBox alloc] initWithBlock: block];
	[b performSelectorOnMainThread: @selector(fire) withObject: nil waitUntilDone: NO
	    modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode, nil]];
	[b release];
	[pool release];
}

NSString *
MailSupportDirectory(void)
{
	static NSString *dir;
	if (dir == nil) {
		NSArray *a = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
		NSString *lib = [a count] ? [a objectAtIndex: 0] : [NSHomeDirectory() stringByAppendingPathComponent: @"GNUstep/Library"];
		const char *env = getenv("MAILAPP_SUPPORT_DIR");	/* tests: a scratch directory */
		dir = [(env && *env ? [NSString stringWithUTF8String: env] : [lib stringByAppendingPathComponent: @"Mail"]) retain];
		[[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes:
		    [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0700] forKey: NSFilePosixPermissions] error: NULL];
	}
	return dir;
}

static NSString *
string_from_bytes(const char *s, size_t n)
{
	NSString *r = [[[NSString alloc] initWithBytes: s length: n encoding: NSUTF8StringEncoding] autorelease];
	if (r == nil)	/* not UTF-8: take it as Latin-1, which never fails */
		r = [[[NSString alloc] initWithBytes: s length: n encoding: NSISOLatin1StringEncoding] autorelease];
	return r;
}

NSString *
MailDecodeHeader(const char *s)
{
	char *out = NULL;
	size_t idx = 0;
	NSString *r;
	if (s == NULL)
		return nil;
	/* raw 8-bit bytes in a header are most often UTF-8 nowadays */
	if (mailmime_encoded_phrase_parse("utf-8", s, strlen(s), &idx, "utf-8", &out) == MAILIMF_NO_ERROR && out != NULL) {
		r = string_from_bytes(out, strlen(out));
		free(out);
	} else
		r = string_from_bytes(s, strlen(s));
	/* folded headers keep their line breaks and tabs */
	r = [[r componentsSeparatedByCharactersInSet: [NSCharacterSet characterSetWithCharactersInString: @"\r\n\t"]]
	    componentsJoinedByString: @" "];
	return [r stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
}

static int
b64val(unichar c)
{
	if (c >= 'A' && c <= 'Z') return c - 'A';
	if (c >= 'a' && c <= 'z') return c - 'a' + 26;
	if (c >= '0' && c <= '9') return c - '0' + 52;
	if (c == '+') return 62;
	if (c == ',') return 63;
	return -1;
}

NSString *
MailDecodeMailboxName(const char *s)
{
	NSMutableString *r = [NSMutableString string];
	size_t i, n = strlen(s);
	for (i = 0; i < n; i++) {
		if (s[i] != '&') {
			[r appendFormat: @"%c", s[i]];
			continue;
		}
		if (i + 1 < n && s[i + 1] == '-') {	/* "&-" is "&" */
			[r appendString: @"&"];
			i++;
			continue;
		}
		/* "&" base64(UTF-16BE) "-" */
		unsigned bits = 0, nbits = 0;
		unichar u[256];
		int nu = 0;
		for (i++; i < n && s[i] != '-'; i++) {
			int v = b64val(s[i]);
			if (v < 0)
				break;
			bits = (bits << 6) | v;
			nbits += 6;
			if (nbits >= 16) {
				nbits -= 16;
				if (nu < 256)
					u[nu++] = (bits >> nbits) & 0xffff;
			}
		}
		[r appendString: [NSString stringWithCharacters: u length: nu]];
	}
	return r;
}

NSString *
MailEncodeHeader(NSString *s)
{
	if (s == nil || [s canBeConvertedToEncoding: NSASCIIStringEncoding])
		return s;
	/* encoded words of at most 45 bytes of UTF-8 (60 base64 chars), split between characters */
	NSMutableArray *words = [NSMutableArray array];
	NSUInteger i = 0, len = [s length];
	while (i < len) {
		NSUInteger j = i;
		NSUInteger bytes = 0;
		while (j < len) {
			NSRange cr = [s rangeOfComposedCharacterSequenceAtIndex: j];
			NSUInteger b = [[s substringWithRange: cr] lengthOfBytesUsingEncoding: NSUTF8StringEncoding];
			if (bytes + b > 45 && j > i)
				break;
			bytes += b;
			j = NSMaxRange(cr);
		}
		NSData *d = [[s substringWithRange: NSMakeRange(i, j - i)] dataUsingEncoding: NSUTF8StringEncoding];
		static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
		const unsigned char *p = [d bytes];
		NSUInteger k, dl = [d length];
		NSMutableString *w = [NSMutableString stringWithString: @"=?UTF-8?B?"];
		for (k = 0; k < dl; k += 3) {
			unsigned v = p[k] << 16 | (k + 1 < dl ? p[k + 1] << 8 : 0) | (k + 2 < dl ? p[k + 2] : 0);
			[w appendFormat: @"%c%c%c%c", tbl[v >> 18 & 63], tbl[v >> 12 & 63],
			    k + 1 < dl ? tbl[v >> 6 & 63] : '=', k + 2 < dl ? tbl[v & 63] : '='];
		}
		[w appendString: @"?="];
		[words addObject: w];
		i = j;
	}
	return [words componentsJoinedByString: @" "];
}

static NSCalendar *
calendar(void)
{
	return [NSCalendar currentCalendar];
}

/* dates as the user's locale writes them ("12/4/26", "11:28 PM" in the US); a formatter per thread, as a formatter
 * is not safe to share between threads */
static NSDateFormatter *
formatter(NSDateFormatterStyle date, NSDateFormatterStyle time)
{
	NSMutableDictionary *t = [[NSThread currentThread] threadDictionary];
	NSString *key = [NSString stringWithFormat: @"MailDateFormatter-%d-%d", (int)date, (int)time];
	NSDateFormatter *f = [t objectForKey: key];
	if (f == nil) {
		f = [[[NSDateFormatter alloc] init] autorelease];
		[f setFormatterBehavior: NSDateFormatterBehavior10_4];
		[f setLocale: [NSLocale currentLocale]];
		[f setDateStyle: date];
		[f setTimeStyle: time];
		[t setObject: f forKey: key];
	}
	return f;
}

NSString *
MailListDate(NSDate *d)
{
	if (d == nil) {
		return @"";
	}
	NSCalendar *cal = calendar();
	NSDate *now = [NSDate date];
	unsigned units = NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit;
	NSDateComponents *a = [cal components: units fromDate: d], *b = [cal components: units fromDate: now];
	NSDate *da = [cal dateFromComponents: a], *db = [cal dateFromComponents: b];
	NSInteger days = (NSInteger)floor(([db timeIntervalSinceReferenceDate] - [da timeIntervalSinceReferenceDate]) / 86400.0 + 0.5);
	if (days <= 0) {
		return [formatter(NSDateFormatterNoStyle, NSDateFormatterShortStyle) stringFromDate: d];
	}
	if (days == 1) {
		return NSLocalizedString(@"Yesterday", nil);
	}
	if (days < 7) {
		return [d descriptionWithCalendarFormat: @"%A" timeZone: nil locale: nil];
	}
	return [formatter(NSDateFormatterShortStyle, NSDateFormatterNoStyle) stringFromDate: d];
}

NSString *
MailColumnDate(NSDate *d)
{
	if (d == nil) {
		return @"";
	}
	NSCalendar *cal = calendar();
	unsigned units = NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit;
	NSDate *da = [cal dateFromComponents: [cal components: units fromDate: d]];
	NSDate *db = [cal dateFromComponents: [cal components: units fromDate: [NSDate date]]];
	NSInteger days = (NSInteger)floor(([db timeIntervalSinceReferenceDate] - [da timeIntervalSinceReferenceDate]) / 86400.0 + 0.5);
	NSString *time = [formatter(NSDateFormatterNoStyle, NSDateFormatterShortStyle) stringFromDate: d];
	if (days == 0) {
		return [NSString stringWithFormat: NSLocalizedString(@"Today %@", nil), time];
	}
	if (days == 1) {
		return [NSString stringWithFormat: NSLocalizedString(@"Yesterday %@", nil), time];
	}
	return [NSString stringWithFormat: @"%@ %@", [formatter(NSDateFormatterShortStyle, NSDateFormatterNoStyle) stringFromDate: d], time];
}

NSString *
MailLongDate(NSDate *d)
{
	if (d == nil) {
		return @"";
	}
	return [NSString stringWithFormat: NSLocalizedString(@"%@ at %@", nil), [formatter(NSDateFormatterFullStyle, NSDateFormatterNoStyle) stringFromDate: d],
	    [formatter(NSDateFormatterNoStyle, NSDateFormatterShortStyle) stringFromDate: d]];
}

NSArray *
MailSignatures(void)
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[[NSUserDefaults standardUserDefaults] arrayForKey: @"MailSignatures"] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		if ([d isKindOfClass: [NSDictionary class]] && [[d objectForKey: @"Name"] isKindOfClass: [NSString class]]) {
			[r addObject: d];
		}
	}
	return r;
}

void
MailSetSignatures(NSArray *signatures)
{
	[[NSUserDefaults standardUserDefaults] setObject: signatures forKey: @"MailSignatures"];
}

NSString *
MailByteSize(unsigned long long n)
{
	if (n < 1024)
		return [NSString stringWithFormat: NSLocalizedString(@"%llu bytes", nil), n];
	if (n < 1024 * 1024)
		return [NSString stringWithFormat: NSLocalizedString(@"%llu KB", nil), (n + 1023) / 1024];
	return [NSString stringWithFormat: NSLocalizedString(@"%.1f MB", nil), n / 1048576.0];
}

NSString *
MailAddressPart(NSString *s)
{
	NSRange lt = [s rangeOfString: @"<" options: NSBackwardsSearch];
	if (lt.location != NSNotFound) {
		NSRange gt = [s rangeOfString: @">" options: 0 range: NSMakeRange(lt.location, [s length] - lt.location)];
		if (gt.location != NSNotFound)
			return [[s substringWithRange: NSMakeRange(lt.location + 1, gt.location - lt.location - 1)]
			    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	}
	return [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *
MailFormatAddress(NSString *name, NSString *addr)
{
	name = [name stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([name length] == 0) {
		return addr;
	}
	if ([name rangeOfCharacterFromSet: [NSCharacterSet characterSetWithCharactersInString: @",;:\"<>()[]@\\"]].location
	    != NSNotFound) {
		name = [name stringByReplacingOccurrencesOfString: @"\\" withString: @"\\\\"];
		name = [NSString stringWithFormat: @"\"%@\"", [name stringByReplacingOccurrencesOfString: @"\"" withString: @"\\\""]];
	}
	return [NSString stringWithFormat: @"%@ <%@>", name, addr];
}

/* the name in "Name <addr>", without its quotes; "" for a bare address */
static NSString *
name_part(NSString *s)
{
	NSRange lt = [s rangeOfString: @"<" options: NSBackwardsSearch];
	if (lt.location == NSNotFound) {
		return @"";
	}
	NSString *n = [[s substringToIndex: lt.location] stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([n length] >= 2 && [n hasPrefix: @"\""] && [n hasSuffix: @"\""]) {
		n = [n substringWithRange: NSMakeRange(1, [n length] - 2)];
		/* what MailFormatAddress escaped */
		n = [[n stringByReplacingOccurrencesOfString: @"\\\"" withString: @"\""]
		    stringByReplacingOccurrencesOfString: @"\\\\" withString: @"\\"];
	}
	return n;
}

NSString *
MailDisplayNames(NSString *list)
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [MailSplitAddresses(list) objectEnumerator];
	NSString *a;
	while ((a = [e nextObject]) != nil) {
		NSString *n = name_part(a);
		[r addObject: [n length] ? n : MailAddressPart(a)];
	}
	return [r componentsJoinedByString: @", "];
}

static NSComparisonResult
newest_first(id a, id b, void *ctx)
{
	(void)ctx;
	return [[b objectForKey: @"Date"] compare: [a objectForKey: @"Date"]];
}

NSArray *
MailRecipientsWrittenTo(NSArray *rows, NSSet *forgotten)
{
	NSMutableDictionary *byAddress = [NSMutableDictionary dictionary];
	NSEnumerator *e = [rows objectEnumerator];
	NSArray *r;
	while ((r = [e nextObject]) != nil) {
		if ([r count] < 2) {
			continue;
		}
		NSDate *date = [r objectAtIndex: 1];
		NSEnumerator *ae = [MailSplitAddresses([r objectAtIndex: 0]) objectEnumerator];
		NSString *a;
		while ((a = [ae nextObject]) != nil) {
			NSString *addr = MailAddressPart(a);
			NSString *key = [addr lowercaseString];
			if ([addr rangeOfString: @"@"].location == NSNotFound || [forgotten containsObject: key]) {
				continue;
			}
			NSDictionary *had = [byAddress objectForKey: key];
			if (had != nil && [[had objectForKey: @"Date"] compare: date] != NSOrderedAscending) {
				continue;
			}
			[byAddress setObject: [NSDictionary dictionaryWithObjectsAndKeys: name_part(a), @"Name", addr, @"Address",
			    date, @"Date", nil] forKey: key];
		}
	}
	return [[byAddress allValues] sortedArrayUsingFunction: newest_first context: NULL];
}

NSArray *
MailSplitAddresses(NSString *s)
{
	NSMutableArray *out = [NSMutableArray array];
	NSUInteger i, start = 0, len = [s length];
	BOOL quoted = NO, angle = NO;
	for (i = 0; i <= len; i++) {
		unichar c = i < len ? [s characterAtIndex: i] : ',';
		if (c == '"')
			quoted = !quoted;
		else if (c == '<' && !quoted)
			angle = YES;
		else if (c == '>' && !quoted)
			angle = NO;
		else if ((c == ',' || c == ';') && !quoted && !angle) {
			NSString *a = [[s substringWithRange: NSMakeRange(start, i - start)]
			    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
			if ([a length] > 0)
				[out addObject: a];
			start = i + 1;
		}
	}
	return out;
}

BOOL
MailDebug(void)
{
	static int v = -1;
	if (v < 0) {
		const char *e = getenv("MAILAPP_DEBUG");
		v = (e != NULL && *e == '1') || [[NSUserDefaults standardUserDefaults] boolForKey: @"MailDebug"];
	}
	return v;
}

NSString *
MailMessageIDsIn(NSString *s)
{
	NSMutableArray *ids = [NSMutableArray array];
	NSScanner *sc;
	if (s == nil)
		return nil;
	sc = [NSScanner scannerWithString: s];
	[sc setCharactersToBeSkipped: nil];
	while (![sc isAtEnd]) {
		NSString *idv = nil;
		[sc scanUpToString: @"<" intoString: NULL];
		if (![sc scanString: @"<" intoString: NULL])
			break;
		if ([sc scanUpToString: @">" intoString: &idv] && [sc scanString: @">" intoString: NULL] &&
		    [idv rangeOfCharacterFromSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]].location == NSNotFound)
			[ids addObject: [NSString stringWithFormat: @"<%@>", idv]];
	}
	return [ids count] ? [ids componentsJoinedByString: @" "] : nil;
}

NSString *
MailBaseSubject(NSString *s)
{
	NSString *t = [[s ? s : @"" stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
	static NSString *prefixes[] = { @"re:", @"re :", @"fwd:", @"fw:", @"aw:", @"wg:", @"sv:", @"vs:", @"tr:", @"rif:" };
	BOOL again = YES;
	while (again && [t length]) {
		unsigned i;
		again = NO;
		for (i = 0; i < sizeof(prefixes) / sizeof(prefixes[0]); i++)
			if ([t hasPrefix: prefixes[i]]) {
				t = [[t substringFromIndex: [prefixes[i] length]] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
				again = YES;
			}
		/* "[list-name] " */
		if ([t hasPrefix: @"["]) {
			NSRange e = [t rangeOfString: @"]"];
			if (e.location != NSNotFound && e.location < 40) {
				t = [[t substringFromIndex: e.location + 1] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
				again = YES;
			}
		}
	}
	return t;
}

NSString *
MailBase64(NSData *d)
{
	static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	const unsigned char *p = [d bytes];
	NSUInteger k, n = [d length];
	NSMutableString *s = [NSMutableString stringWithCapacity: (n + 2) / 3 * 4];
	for (k = 0; k < n; k += 3) {
		unsigned v = p[k] << 16 | (k + 1 < n ? p[k + 1] << 8 : 0) | (k + 2 < n ? p[k + 2] : 0);
		[s appendFormat: @"%c%c%c%c", tbl[v >> 18 & 63], tbl[v >> 12 & 63], k + 1 < n ? tbl[v >> 6 & 63] : '=', k + 2 < n ? tbl[v & 63] : '='];
	}
	return s;
}

NSString *
MailEncodeMailboxName(NSString *s)
{
	static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+,";
	NSMutableString *out = [NSMutableString string];
	NSUInteger i = 0, n = [s length];
	while (i < n) {
		unichar c = [s characterAtIndex: i];
		if (c >= 0x20 && c <= 0x7e) {
			[out appendString: c == '&' ? @"&-" : [NSString stringWithCharacters: &c length: 1]];
			i++;
			continue;
		}
		/* a run of others: UTF-16 big-endian, base64 with "," for "/", no padding */
		NSMutableData *d = [NSMutableData data];
		while (i < n && ((c = [s characterAtIndex: i]) < 0x20 || c > 0x7e)) {
			unsigned char be[2] = { c >> 8, c & 0xff };
			[d appendBytes: be length: 2];
			i++;
		}
		const unsigned char *p = [d bytes];
		NSUInteger k, len = [d length];
		[out appendString: @"&"];
		for (k = 0; k < len; k += 3) {
			unsigned v = p[k] << 16 | (k + 1 < len ? p[k + 1] << 8 : 0) | (k + 2 < len ? p[k + 2] : 0);
			[out appendFormat: @"%c%c", tbl[v >> 18 & 63], tbl[v >> 12 & 63]];
			if (k + 1 < len) [out appendFormat: @"%c", tbl[v >> 6 & 63]];
			if (k + 2 < len) [out appendFormat: @"%c", tbl[v & 63]];
		}
		[out appendString: @"-"];
	}
	return out;
}

static NSString *
pct(NSString *s)
{
	NSString *d = [[s stringByReplacingOccurrencesOfString: @"+" withString: @"%2B"] stringByReplacingPercentEscapesUsingEncoding: NSUTF8StringEncoding];
	return d ? d : s;
}

NSDictionary *
MailParseMailto(NSString *url)
{
	NSMutableDictionary *r = [NSMutableDictionary dictionary];
	NSString *s = [[url lowercaseString] hasPrefix: @"mailto:"] ? [url substringFromIndex: 7] : url;
	NSRange q = [s rangeOfString: @"?"];
	NSString *to = q.location == NSNotFound ? s : [s substringToIndex: q.location];
	if ([to length])
		[r setObject: pct(to) forKey: @"To"];
	if (q.location != NSNotFound) {
		NSEnumerator *e = [[[s substringFromIndex: q.location + 1] componentsSeparatedByString: @"&"] objectEnumerator];
		NSString *kv;
		while ((kv = [e nextObject]) != nil) {
			NSRange eq = [kv rangeOfString: @"="];
			if (eq.location == NSNotFound)
				continue;
			NSString *k = [[kv substringToIndex: eq.location] lowercaseString], *v = pct([kv substringFromIndex: eq.location + 1]);
			NSString *key = [k isEqualToString: @"to"] ? @"To" : [k isEqualToString: @"cc"] ? @"Cc" : [k isEqualToString: @"bcc"] ? @"Bcc"
			    : [k isEqualToString: @"subject"] ? @"Subject" : [k isEqualToString: @"body"] ? @"Body" : nil;
			if (key == nil)
				continue;
			NSString *old = [r objectForKey: key];
			[r setObject: old && ([key isEqualToString: @"To"] || [key isEqualToString: @"Cc"] || [key isEqualToString: @"Bcc"])
			    ? [NSString stringWithFormat: @"%@, %@", old, v] : v forKey: key];
		}
	}
	return r;
}

NSString *
MailScopedSearch(NSString *text, NSString *field)
{
	NSString *t = [text stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	if ([field length] == 0) {
		return t;
	}
	NSMutableArray *out = [NSMutableArray array];
	NSUInteger i = 0, n = [t length];
	while (i < n) {
		while (i < n && [t characterAtIndex: i] == ' ') {
			i++;
		}
		if (i >= n) {
			break;
		}
		/* a token as MailParseSearch reads it: up to a space outside quotes */
		NSUInteger start = i;
		BOOL quoted = NO;
		while (i < n && (quoted || [t characterAtIndex: i] != ' ')) {
			if ([t characterAtIndex: i++] == '"') {
				quoted = !quoted;
			}
		}
		NSString *tok = [t substringWithRange: NSMakeRange(start, i - start)];
		NSRange colon = [tok rangeOfString: @":"];
		BOOL filter = colon.location != NSNotFound && ![tok hasPrefix: @"\""];
		[out addObject: filter ? tok : [NSString stringWithFormat: @"%@:%@", field, tok]];
	}
	return [out componentsJoinedByString: @" "];
}

NSString *
MailDownloadsFolder(void)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *chosen = [[NSUserDefaults standardUserDefaults] stringForKey: @"MailDownloadsFolder"];
	BOOL dir = NO;
	if ([chosen length] > 0 && [fm fileExistsAtPath: chosen isDirectory: &dir] && dir) {
		return chosen;
	}
	NSString *downloads = [NSHomeDirectory() stringByAppendingPathComponent: @"Downloads"];
	if ([fm fileExistsAtPath: downloads isDirectory: &dir] && dir) {
		return downloads;
	}
	return NSHomeDirectory();
}

NSString *
MailCountOf(NSUInteger n, NSString *noun)
{
	/* the counts said in the program's own words, so that they can be translated */
	if ([noun isEqualToString: @"message"]) {
		return n == 1 ? NSLocalizedString(@"1 message", nil)
		    : [NSString stringWithFormat: NSLocalizedString(@"%lu messages", nil), (unsigned long)n];
	}
	if ([noun isEqualToString: @"mailbox"]) {
		return n == 1 ? NSLocalizedString(@"1 mailbox", nil)
		    : [NSString stringWithFormat: NSLocalizedString(@"%lu mailboxes", nil), (unsigned long)n];
	}
	if (n == 1) {
		return [NSString stringWithFormat: @"1 %@", noun];
	}
	/* mailbox, mailboxes */
	return [NSString stringWithFormat: [noun hasSuffix: @"x"] || [noun hasSuffix: @"s"] ? @"%lu %@es" : @"%lu %@s",
	    (unsigned long)n, noun];
}

NSArray *
MailApplyMailboxUses(NSArray *list, NSDictionary *uses)
{
	if ([uses count] == 0) {
		return list;
	}
	NSMutableArray *out = [NSMutableArray array];
	NSEnumerator *e = [list objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		NSString *name = [d objectForKey: @"Name"], *special = [d objectForKey: @"Special"];
		if ([special isEqualToString: @"inbox"]) {
			[out addObject: d];
			continue;
		}
		NSString *chosen = nil;
		NSEnumerator *ke = [uses keyEnumerator];
		NSString *use;
		while ((use = [ke nextObject]) != nil) {
			if ([[uses objectForKey: use] isEqualToString: name]) {
				chosen = use;
			}
		}
		NSString *now = chosen ? chosen : ([uses objectForKey: special] != nil ? nil : special);
		if (now == special || [now isEqualToString: special]) {
			[out addObject: d];
			continue;
		}
		NSMutableDictionary *m = [[d mutableCopy] autorelease];
		if (now != nil) {
			[m setObject: now forKey: @"Special"];
		} else {
			[m removeObjectForKey: @"Special"];
		}
		[out addObject: m];
	}
	return out;
}

NSDictionary *
MailMailboxUses(NSString *account)
{
	NSDictionary *all = [[NSUserDefaults standardUserDefaults] dictionaryForKey: @"MailMailboxUses"];
	return account ? [all objectForKey: account] : nil;
}

void
MailSetMailboxUse(NSString *account, NSString *special, NSString *name)
{
	if (account == nil || special == nil || name == nil) {
		return;
	}
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary: [ud dictionaryForKey: @"MailMailboxUses"]];
	NSMutableDictionary *mine = [NSMutableDictionary dictionaryWithDictionary: [all objectForKey: account]];
	/* one use per mailbox: whatever this one was chosen for before, it is not any more */
	NSEnumerator *e = [[mine allKeys] objectEnumerator];
	NSString *k;
	while ((k = [e nextObject]) != nil) {
		if ([[mine objectForKey: k] isEqualToString: name]) {
			[mine removeObjectForKey: k];
		}
	}
	[mine setObject: name forKey: special];
	[all setObject: mine forKey: account];
	[ud setObject: all forKey: @"MailMailboxUses"];
}

NSArray *
MailSubscribedMailboxes(NSArray *list, NSSet *subscribed)
{
	if (subscribed == nil) {
		return list;
	}
	/* the parents of a mailbox subscribed to, by its delimiter */
	NSMutableSet *keep = [NSMutableSet setWithSet: subscribed];
	NSEnumerator *e = [list objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		NSString *name = [d objectForKey: @"Name"], *delim = [d objectForKey: @"Delimiter"];
		if (![subscribed containsObject: name] || [delim length] == 0) {
			continue;
		}
		NSRange r = [name rangeOfString: delim options: NSBackwardsSearch];
		while (r.location != NSNotFound && r.location > 0) {
			name = [name substringToIndex: r.location];
			[keep addObject: name];
			r = [name rangeOfString: delim options: NSBackwardsSearch];
		}
	}
	NSMutableArray *out = [NSMutableArray array];
	e = [list objectEnumerator];
	while ((d = [e nextObject]) != nil) {
		if ([d objectForKey: @"Special"] != nil || [keep containsObject: [d objectForKey: @"Name"]]) {
			[out addObject: d];
		}
	}
	return out;
}

NSString *
MailMailboxEntryTitle(NSDictionary *entry)
{
	NSString *name = [entry objectForKey: @"Name"], *delim = [entry objectForKey: @"Delimiter"];
	NSArray *parts = [delim length] ? [name componentsSeparatedByString: delim] : [NSArray arrayWithObject: name];
	NSString *leaf = MailDecodeMailboxName([[parts lastObject] UTF8String]);
	NSUInteger depth = [parts count] - 1;
	if (depth == 0 || leaf == nil) {
		return leaf ? leaf : name;
	}
	return [[@"" stringByPaddingToLength: 4 * depth withString: @" " startingAtIndex: 0] stringByAppendingString: leaf];
}

NSInteger
MailCompareMailboxEntries(NSDictionary *a, NSDictionary *b, void *unused)
{
	/* part by part, so "A/B" comes right after "A" and before "A B" */
	NSString *da = [a objectForKey: @"Delimiter"], *db = [b objectForKey: @"Delimiter"];
	NSArray *pa = [da length] ? [[a objectForKey: @"Name"] componentsSeparatedByString: da]
	                          : [NSArray arrayWithObject: [a objectForKey: @"Name"]];
	NSArray *pb = [db length] ? [[b objectForKey: @"Name"] componentsSeparatedByString: db]
	                          : [NSArray arrayWithObject: [b objectForKey: @"Name"]];
	NSUInteger i;
	for (i = 0; i < [pa count] && i < [pb count]; i++) {
		NSComparisonResult r = [[pa objectAtIndex: i] caseInsensitiveCompare: [pb objectAtIndex: i]];
		if (r != NSOrderedSame) {
			return r;
		}
	}
	return [pa count] < [pb count] ? NSOrderedAscending : [pa count] > [pb count] ? NSOrderedDescending : NSOrderedSame;
}

BOOL
MailShowsSubscribedOnly(NSString *account, NSSet *subscribed)
{
	id chosen = account ? [[[NSUserDefaults standardUserDefaults] dictionaryForKey: @"MailSubscribedOnly"]
	    objectForKey: account] : nil;
	if (chosen != nil) {
		return [chosen boolValue];
	}
	NSEnumerator *e = [subscribed objectEnumerator];
	NSString *n;
	while ((n = [e nextObject]) != nil) {
		if (![n isEqualToString: @"INBOX"]) {
			return YES;
		}
	}
	return NO;
}

void
MailSetShowsSubscribedOnly(NSString *account, BOOL on)
{
	if (account == nil) {
		return;
	}
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary: [ud dictionaryForKey: @"MailSubscribedOnly"]];
	[all setObject: [NSNumber numberWithBool: on] forKey: account];
	[ud setObject: all forKey: @"MailSubscribedOnly"];
}

NSDictionary *
MailParseSearch(NSString *text)
{
	NSMutableDictionary *q = [NSMutableDictionary dictionary];
	NSMutableArray *words = [NSMutableArray array], *from = [NSMutableArray array], *to = [NSMutableArray array],
	    *subject = [NSMutableArray array];
	NSUInteger i = 0, n = [text length];
	while (i < n) {
		while (i < n && [text characterAtIndex: i] == ' ')
			i++;
		if (i >= n)
			break;
		/* a token: up to a space outside quotes */
		NSMutableString *tok = [NSMutableString string];
		BOOL quoted = NO;
		while (i < n && (quoted || [text characterAtIndex: i] != ' ')) {
			unichar c = [text characterAtIndex: i++];
			if (c == '"')
				quoted = !quoted;
			else
				[tok appendFormat: @"%C", c];
		}
		NSRange colon = [tok rangeOfString: @":"];
		NSString *key = colon.location != NSNotFound ? [[tok substringToIndex: colon.location] lowercaseString] : nil;
		NSString *val = colon.location != NSNotFound ? [tok substringFromIndex: colon.location + 1] : nil;
		NSCalendarDate *day = nil;
		if (key && ([key isEqualToString: @"before"] || [key isEqualToString: @"after"]))
			day = [NSCalendarDate dateWithString: val calendarFormat: @"%Y-%m-%d"];
		if ([key isEqualToString: @"from"] && [val length])
			[from addObject: val];
		else if ([key isEqualToString: @"to"] && [val length])
			[to addObject: val];
		else if ([key isEqualToString: @"subject"] && [val length])
			[subject addObject: val];
		else if ([key isEqualToString: @"has"] && [[val lowercaseString] hasPrefix: @"attach"])
			[q setObject: [NSNumber numberWithBool: YES] forKey: @"Attachment"];
		else if ([key isEqualToString: @"is"] && [[val lowercaseString] isEqualToString: @"unread"])
			[q setObject: [NSNumber numberWithBool: YES] forKey: @"Unread"];
		else if ([key isEqualToString: @"is"] && [[val lowercaseString] isEqualToString: @"read"])
			[q setObject: [NSNumber numberWithBool: YES] forKey: @"Read"];
		else if ([key isEqualToString: @"is"] && [[val lowercaseString] isEqualToString: @"flagged"])
			[q setObject: [NSNumber numberWithBool: YES] forKey: @"Flagged"];
		else if (day != nil)
			[q setObject: day forKey: [key isEqualToString: @"before"] ? @"Before" : @"After"];
		else if ([tok length])
			[words addObject: tok];
	}
	[q setObject: words forKey: @"Words"];
	[q setObject: from forKey: @"From"];
	[q setObject: to forKey: @"To"];
	[q setObject: subject forKey: @"Subject"];
	return q;
}

BOOL
MailSmartFieldTakesValue(MailSmartField field)
{
	return field <= MailSmartText || field == MailSmartBefore || field == MailSmartAfter;
}

/* a value as one token of the search: quoted when it has spaces (a quote itself the parser cannot keep) */
static NSString *
search_token(NSString *key, NSString *value)
{
	NSString *v = [[value stringByReplacingOccurrencesOfString: @"\"" withString: @""]
	    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	if ([v rangeOfString: @" "].location != NSNotFound) {
		v = [NSString stringWithFormat: @"\"%@\"", v];
	}
	return key ? [NSString stringWithFormat: @"%@:%@", key, v] : v;
}

NSString *
MailSmartQuery(NSArray *conditions)
{
	static NSString *const keys[] = { @"from", @"to", @"subject", nil, @"is:unread", @"is:read", @"is:flagged",
	    @"has:attachment", @"before", @"after" };
	NSMutableArray *out = [NSMutableArray array];
	NSEnumerator *e = [conditions objectEnumerator];
	NSDictionary *c;
	while ((c = [e nextObject]) != nil) {
		int f = [[c objectForKey: @"Field"] intValue];
		NSString *v = [c objectForKey: @"Value"];
		if (f < MailSmartFrom || f > MailSmartAfter) {
			continue;
		}
		if (!MailSmartFieldTakesValue(f)) {
			[out addObject: keys[f]];
		} else if ([[v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] length] > 0) {
			[out addObject: search_token(keys[f], v)];
		}
	}
	return [out componentsJoinedByString: @" "];
}

static void
add_condition(NSMutableArray *out, MailSmartField f, NSString *value)
{
	[out addObject: [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: f], @"Field",
	    value ? value : @"", @"Value", nil]];
}

NSArray *
MailSmartConditions(NSString *query)
{
	NSDictionary *q = MailParseSearch(query ? query : @"");
	NSMutableArray *out = [NSMutableArray array];
	static NSString *const lists[] = { @"From", @"To", @"Subject", @"Words" };
	static NSString *const marks[] = { @"Unread", @"Read", @"Flagged", @"Attachment" };
	int i;
	for (i = 0; i < 4; i++) {
		NSEnumerator *e = [[q objectForKey: lists[i]] objectEnumerator];
		NSString *v;
		while ((v = [e nextObject]) != nil) {
			add_condition(out, MailSmartFrom + i, v);
		}
	}
	for (i = 0; i < 4; i++) {
		if ([q objectForKey: marks[i]]) {
			add_condition(out, MailSmartUnread + i, nil);
		}
	}
	if ([q objectForKey: @"Before"]) {
		add_condition(out, MailSmartBefore, [[q objectForKey: @"Before"] descriptionWithCalendarFormat: @"%Y-%m-%d"]);
	}
	if ([q objectForKey: @"After"]) {
		add_condition(out, MailSmartAfter, [[q objectForKey: @"After"] descriptionWithCalendarFormat: @"%Y-%m-%d"]);
	}
	return out;
}

#define MAP_FROM (256 * 1024)	/* below it a read is cheaper than setting up a mapping */

/* A Maildir file's name ends in its flags (":2,FS"), so marking a message read renames it; a reader that took the
 * name a moment before finds it under the same name with other flags. */
static NSString *
renamed_message_file(NSString *path)
{
	NSString *dir = [path stringByDeletingLastPathComponent];
	NSString *name = [path lastPathComponent];
	NSRange colon = [name rangeOfString: @":2," options: NSBackwardsSearch];
	NSString *stem = colon.location == NSNotFound ? name : [name substringToIndex: colon.location];
	NSString *prefix = [stem stringByAppendingString: @":2,"];
	NSEnumerator *e = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath: dir error: NULL] objectEnumerator];
	NSString *f;
	while ((f = [e nextObject]) != nil) {
		if ([f isEqualToString: stem] || [f hasPrefix: prefix]) {
			return [dir stringByAppendingPathComponent: f];
		}
	}
	return nil;
}

static NSData *
read_file(NSString *path)
{
	NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath: path error: NULL];
	if (a != nil && [a fileSize] >= MAP_FROM) {
		NSData *d = [NSData dataWithContentsOfMappedFile: path];
		if (d != nil) {
			return d;
		}
	}
	return [NSData dataWithContentsOfFile: path];
}

const char *
MailFindBytes(const char *hay, size_t n, const char *needle, size_t m)
{
	size_t i;
	if (m == 0) {
		return hay;
	}
	for (i = 0; i + m <= n; i++) {
		if (hay[i] == needle[0] && memcmp(hay + i, needle, m) == 0) {
			return hay + i;
		}
	}
	return NULL;
}

NSData *
MailReadMessageFile(NSString *path)
{
	NSData *d;
	NSString *now;
	if (path == nil) {
		return nil;
	}
	if ((d = read_file(path)) != nil) {
		return d;
	}
	now = renamed_message_file(path);
	return now != nil ? read_file(now) : nil;
}

/* one line ([b, e), without its line end) into out with CRLF; mboxrd's quoting of "From " lines undone */
static void
mbox_append_line(NSMutableData *out, const char *b, const char *e)
{
	const char *p = b;
	while (p < e && *p == '>') {
		p++;
	}
	if (p > b && e - p >= 5 && memcmp(p, "From ", 5) == 0) {
		b++;
	}
	[out appendBytes: b length: (NSUInteger)(e - b)];
	[out appendBytes: "\r\n" length: 2];
}

/* the message being collected, without the empty line that ends it in the file */
static void
mbox_finish(NSMutableArray *msgs, NSMutableData *cur)
{
	if (cur == nil) {
		return;
	}
	NSUInteger n = [cur length];
	const char *b = [cur bytes];
	while (n >= 4 && memcmp(b + n - 4, "\r\n\r\n", 4) == 0) {
		n -= 2;
	}
	if (n == 2 && memcmp(b, "\r\n", 2) == 0) {	/* only the empty line: no message */
		n = 0;
	}
	if (n > 0) {
		[msgs addObject: [NSData dataWithBytes: b length: n]];
	}
}

NSArray *
MailMboxMessages(NSData *mbox)
{
	NSMutableArray *msgs = [NSMutableArray array];
	const char *b = [mbox bytes], *end = b + [mbox length], *p = b;
	BOOL isMbox = [mbox length] >= 5 && memcmp(b, "From ", 5) == 0;
	NSMutableData *cur = isMbox ? nil : [NSMutableData data];
	BOOL prevEmpty = YES;
	while (p < end) {
		const char *nl = memchr(p, '\n', (size_t)(end - p));
		const char *le = nl ? nl : end;
		const char *ce = le > p && le[-1] == '\r' ? le - 1 : le;
		if (isMbox && prevEmpty && ce - p >= 5 && memcmp(p, "From ", 5) == 0) {
			mbox_finish(msgs, cur);
			cur = [NSMutableData data];
		} else if (cur != nil) {
			if (isMbox) {
				mbox_append_line(cur, p, ce);
			} else {
				[cur appendBytes: p length: (NSUInteger)(ce - p)];
				[cur appendBytes: "\r\n" length: 2];
			}
		}
		prevEmpty = ce == p;
		p = nl ? nl + 1 : end;
	}
	mbox_finish(msgs, cur);
	return msgs;
}

NSData *
MailMboxData(NSArray *raws, NSArray *senders, NSArray *dates)
{
	NSMutableData *out = [NSMutableData data];
	NSUInteger i;
	for (i = 0; i < [raws count]; i++) {
		NSString *sender = i < [senders count] ? [senders objectAtIndex: i] : nil;
		NSDate *date = i < [dates count] ? [dates objectAtIndex: i] : nil;
		if (![sender isKindOfClass: [NSString class]] || [sender length] == 0 ||
		    [sender rangeOfCharacterFromSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) {
			sender = @"MAILER-DAEMON";
		}
		if (![date isKindOfClass: [NSDate class]]) {
			date = [NSDate date];
		}
		/* asctime's form, in UTC: "Sat Dec 12 01:02:03 2026" */
		char when[32];
		time_t t = (time_t)[date timeIntervalSince1970];
		struct tm tm;
		gmtime_r(&t, &tm);
		strftime(when, sizeof(when), "%a %b %e %H:%M:%S %Y", &tm);
		[out appendData: [[NSString stringWithFormat: @"From %@ %s\n", sender, when] dataUsingEncoding: NSUTF8StringEncoding]];

		NSData *raw = [raws objectAtIndex: i];
		const char *b = [raw bytes], *end = b + [raw length], *p = b;
		while (p < end) {
			const char *nl = memchr(p, '\n', (size_t)(end - p));
			const char *le = nl ? nl : end;
			const char *ce = le > p && le[-1] == '\r' ? le - 1 : le;
			const char *q = p;
			while (q < ce && *q == '>') {
				q++;
			}
			if (ce - q >= 5 && memcmp(q, "From ", 5) == 0) {
				[out appendBytes: ">" length: 1];
			}
			[out appendBytes: p length: (NSUInteger)(ce - p)];
			[out appendBytes: "\n" length: 1];
			p = nl ? nl + 1 : end;
		}
		[out appendBytes: "\n" length: 1];
	}
	return out;
}


NSString *
MailFileNameForSubject(NSString *subject)
{
	NSMutableString *n = [NSMutableString string];
	NSUInteger i;
	for (i = 0; i < [subject length]; i++) {
		unichar c = [subject characterAtIndex: i];
		if (c == '/' || c == ':') {
			[n appendString: @"-"];
		} else if (c < 0x20 || c == 0x7f) {
			[n appendString: @" "];
		} else {
			[n appendFormat: @"%C", c];
		}
	}
	NSString *t = [n stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	while ([t hasPrefix: @"."]) {
		t = [t substringFromIndex: 1];
	}
	if ([t length] > 100) {
		t = [[t substringToIndex: [t rangeOfComposedCharacterSequenceAtIndex: 99].location] stringByAppendingString: @"…"];
	}
	return [t length] ? t : @"Message";
}
