/* MailSpell: spell checking with the system's spell checker (NSSpellChecker, which asks the GSspell service), in the
 * language the user chose for it. Words the user teaches it ("Learn Spelling") are kept in Mail's support folder as
 * well, so they stay learned whichever spell checker the system has. */
#import <AppKit/AppKit.h>

@interface MailSpell : NSObject
{
	NSSpellChecker *checker;
	NSInteger tag;		/* the document tag the learned and ignored words belong to */
	NSMutableSet *learned;
}
/* nil when the system has no spell checker */
+ (MailSpell *) shared;
- (BOOL) isCorrect: (NSString *)word;
- (NSArray *) suggestionsFor: (NSString *)word;	/* at most 8, best first */
- (void) learn: (NSString *)word;
/* the ranges of the misspelled words of a text: quoted lines (">"), web and mail addresses, words with digits and
 * short all-capital words are left alone */
- (NSArray *) misspellingsIn: (NSString *)text;
@end
