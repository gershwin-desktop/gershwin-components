/* MailSpell: the system's spell checker (see MailSpell.h). */
#import "MailSpell.h"
#import "MailUtil.h"

static NSString *
words_path(void)
{
	return [MailSupportDirectory() stringByAppendingPathComponent: @"Words"];
}

@implementation MailSpell

+ (MailSpell *) shared
{
	static MailSpell *s;
	static BOOL tried;
	if (!tried) {
		tried = YES;
		s = [[MailSpell alloc] init];
	}
	return s;
}

- (id) init
{
	if ((self = [super init]) == nil)
		return nil;
	checker = [[NSSpellChecker sharedSpellChecker] retain];
	if (checker == nil) {
		[self release];
		return nil;
	}
	tag = [NSSpellChecker uniqueSpellDocumentTag];
	learned = [[NSMutableSet alloc] init];
	NSString *w = [NSString stringWithContentsOfFile: words_path() encoding: NSUTF8StringEncoding error: NULL];
	NSEnumerator *e = [[w componentsSeparatedByString: @"\n"] objectEnumerator];
	NSString *word;
	while ((word = [e nextObject]) != nil)
		if ([word length])
			[learned addObject: word];
	return self;
}

- (void) dealloc
{
	[checker release];
	[learned release];
	[super dealloc];
}

- (BOOL) isCorrect: (NSString *)word
{
	if ([learned containsObject: word])
		return YES;
	return [checker checkSpellingOfString: word startingAt: 0 language: nil wrap: NO
	    inSpellDocumentWithTag: tag wordCount: NULL].location == NSNotFound;
}

- (NSArray *) suggestionsFor: (NSString *)word
{
	NSArray *all = [checker guessesForWord: word];
	return [all count] > 8 ? [all subarrayWithRange: NSMakeRange(0, 8)] : (all ? all : [NSArray array]);
}

- (void) learn: (NSString *)word
{
	if ([word length] == 0 || [learned containsObject: word])
		return;
	[learned addObject: word];
	[checker ignoreWord: word inSpellDocumentWithTag: tag];
	NSArray *all = [[learned allObjects] sortedArrayUsingSelector: @selector(compare:)];
	[[[all componentsJoinedByString: @"\n"] stringByAppendingString: @"\n"] writeToFile: words_path() atomically: YES
	    encoding: NSUTF8StringEncoding error: NULL];
}

static BOOL
is_word_char(unichar c)
{
	return [[NSCharacterSet letterCharacterSet] characterIsMember: c];
}

- (NSArray *) misspellingsIn: (NSString *)text
{
	NSMutableArray *r = [NSMutableArray array];
	NSUInteger n = [text length], i = 0;
	while (i < n) {
		NSRange line = [text lineRangeForRange: NSMakeRange(i, 0)];
		NSString *l = [text substringWithRange: line];
		if ([[l stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] hasPrefix: @">"]) {
			i = NSMaxRange(line);	/* someone else's words */
			continue;
		}
		NSUInteger j = line.location, end = NSMaxRange(line);
		while (j < end) {
			/* a token: up to white space */
			while (j < end && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [text characterAtIndex: j]])
				j++;
			NSUInteger ts = j;
			while (j < end && ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [text characterAtIndex: j]])
				j++;
			if (j == ts)
				continue;
			NSString *tok = [text substringWithRange: NSMakeRange(ts, j - ts)];
			if ([tok rangeOfString: @"@"].location != NSNotFound || [tok rangeOfString: @"://"].location != NSNotFound ||
			    [tok hasPrefix: @"www."] || [tok rangeOfCharacterFromSet: [NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound)
				continue;
			/* the word inside the token: letters with apostrophes between them */
			NSUInteger a = 0, b = [tok length];
			while (a < b && !is_word_char([tok characterAtIndex: a])) a++;
			while (b > a && !is_word_char([tok characterAtIndex: b - 1])) b--;
			if (b <= a)
				continue;
			NSString *w = [tok substringWithRange: NSMakeRange(a, b - a)];
			BOOL clean = YES;
			NSUInteger k;
			for (k = 0; k < [w length]; k++) {
				unichar c = [w characterAtIndex: k];
				if (!is_word_char(c) && c != '\'' && c != 0x2019 && c != '-')
					clean = NO;
			}
			if (!clean || [w length] < 2)
				continue;
			if ([w length] <= 5 && [[w uppercaseString] isEqualToString: w])
				continue;	/* an acronym */
			if (![self isCorrect: w])
				[r addObject: [NSValue valueWithRange: NSMakeRange(ts + a, b - a)]];
		}
		i = NSMaxRange(line);
	}
	return r;
}

@end
