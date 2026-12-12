/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * vCard 2.1, 3.0 and 4.0 in, vCard 3.0 out (RFC 2425, 2426, 6350).
 *
 * The address book keeps each card as a vCard file, so everything a card
 * holds must survive the trip: values of no vCard field go into
 * X-AB-PROPERTY lines (text, dates and numbers as text, other values as a
 * base64 property list), and each value of a list keeps its identifier in
 * an X-AB-ID parameter, because groups
 * refer to values (which email address a group mails to) by identifier.
 * Other programs ignore both.
 */

#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>

/* One content line: item1.TEL;TYPE=CELL:+1 555 */
@interface ABVCardLine : NSObject
{
@public
	NSString *group;
	NSString *name;
	NSMutableDictionary *params; /* uppercase name -> array of values */
	NSString *value;             /* still escaped */
	NSData *binary;              /* the decoded bytes of a base64 value */
}
- (NSArray *)types;
- (BOOL)hasType:(NSString *)type;
- (NSString *)param:(NSString *)name;
@end

@implementation ABVCardLine

- (NSArray *)types
{
	NSMutableArray *types = [NSMutableArray array];
	for (NSString *t in params[@"TYPE"]) {
		[types addObject: [t lowercaseString]];
	}
	return types;
}

- (BOOL)hasType:(NSString *)type
{
	return [[self types] containsObject: [type lowercaseString]];
}

- (NSString *)param:(NSString *)n
{
	NSArray *a = params[[n uppercaseString]];
	return [a count] > 0 ? a[0] : nil;
}

@end

#pragma mark Reading

static NSString *string_from_data(NSData *data)
{
	NSString *s = [[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding];
	if (s == nil) {
		s = [[NSString alloc] initWithData: data encoding: NSISOLatin1StringEncoding];
	}
	if ([s hasPrefix: @"﻿"]) {
		s = [s substringFromIndex: 1];
	}
	return s;
}

static NSData *decode_quoted_printable(NSString *s)
{
	NSData *ascii = [s dataUsingEncoding: NSUTF8StringEncoding];
	const unsigned char *p = [ascii bytes];
	NSUInteger n = [ascii length];
	NSMutableData *out = [NSMutableData dataWithCapacity: n];
	for (NSUInteger i = 0; i < n; i++) {
		if (p[i] == '=' && i + 2 < n && isxdigit(p[i + 1]) && isxdigit(p[i + 2])) {
			char hex[3] = { (char)p[i + 1], (char)p[i + 2], 0 };
			unsigned char b = (unsigned char)strtol(hex, NULL, 16);
			[out appendBytes: &b length: 1];
			i += 2;
		} else if (p[i] == '=' && i + 1 >= n) {
			/* a soft break at the very end */
		} else {
			[out appendBytes: p + i length: 1];
		}
	}
	return out;
}

static NSStringEncoding encoding_named(NSString *charset)
{
	if (charset == nil) {
		return NSUTF8StringEncoding;
	}
	NSString *c = [charset lowercaseString];
	if ([c isEqualToString: @"iso-8859-1"] || [c isEqualToString: @"latin1"]) {
		return NSISOLatin1StringEncoding;
	}
	if ([c isEqualToString: @"windows-1252"] || [c isEqualToString: @"cp1252"]) {
		return NSWindowsCP1252StringEncoding;
	}
	if ([c isEqualToString: @"iso-8859-2"]) {
		return NSISOLatin2StringEncoding;
	}
	if ([c isEqualToString: @"us-ascii"]) {
		return NSASCIIStringEncoding;
	}
	if ([c isEqualToString: @"utf-16"]) {
		return NSUnicodeStringEncoding;
	}
	return NSUTF8StringEncoding;
}

/* Splits "name;params" at the first colon outside quotes */
static ABVCardLine *parse_line(NSString *line)
{
	NSUInteger len = [line length], colon = NSNotFound;
	BOOL quoted = NO;
	for (NSUInteger i = 0; i < len; i++) {
		unichar c = [line characterAtIndex: i];
		if (c == '"') {
			quoted = !quoted;
		} else if (c == ':' && !quoted) {
			colon = i;
			break;
		}
	}
	if (colon == NSNotFound) {
		return nil;
	}
	ABVCardLine *l = [[ABVCardLine alloc] init];
	l->params = [NSMutableDictionary dictionary];
	l->value = [line substringFromIndex: colon + 1];
	NSString *head = [line substringToIndex: colon];

	/* the parameters, split at semicolons outside quotes */
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableString *part = [NSMutableString string];
	quoted = NO;
	for (NSUInteger i = 0; i < [head length]; i++) {
		unichar c = [head characterAtIndex: i];
		if (c == '"') {
			quoted = !quoted;
			continue;
		}
		if (c == ';' && !quoted) {
			[parts addObject: [part copy]];
			[part setString: @""];
			continue;
		}
		[part appendFormat: @"%C", c];
	}
	[parts addObject: part];

	NSString *n = parts[0];
	NSRange dot = [n rangeOfString: @"." options: NSBackwardsSearch];
	if (dot.location != NSNotFound) {
		l->group = [[n substringToIndex: dot.location] lowercaseString];
		n = [n substringFromIndex: dot.location + 1];
	}
	l->name = [n uppercaseString];
	for (NSUInteger i = 1; i < [parts count]; i++) {
		NSString *p = parts[i];
		NSRange eq = [p rangeOfString: @"="];
		NSString *pname, *pvalue;
		if (eq.location == NSNotFound) {
			/* vCard 2.1 writes types bare: TEL;HOME;VOICE */
			NSString *up = [p uppercaseString];
			if ([up isEqualToString: @"QUOTED-PRINTABLE"] || [up isEqualToString: @"BASE64"] || [up isEqualToString: @"B"]) {
				pname = @"ENCODING";
			} else {
				pname = @"TYPE";
			}
			pvalue = p;
		} else {
			pname = [[p substringToIndex: eq.location] uppercaseString];
			pvalue = [p substringFromIndex: eq.location + 1];
		}
		NSMutableArray *values = l->params[pname];
		if (values == nil) {
			values = [NSMutableArray array];
			l->params[pname] = values;
		}
		for (NSString *v in [pvalue componentsSeparatedByString: @","]) {
			if ([v length] > 0) {
				[values addObject: v];
			}
		}
	}
	return l;
}

/* The lines of the vCards in text, folding and quoted-printable soft breaks undone */
static NSArray *logical_lines(NSString *text)
{
	NSString *t = [[text stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"]
		stringByReplacingOccurrencesOfString: @"\r" withString: @"\n"];
	NSMutableArray *lines = [NSMutableArray array];
	BOOL continueQP = NO;
	for (NSString *raw in [t componentsSeparatedByString: @"\n"]) {
		if (continueQP && [lines count] > 0) {
			NSString *last = [lines lastObject];
			[lines replaceObjectAtIndex: [lines count] - 1
				withObject: [[last substringToIndex: [last length] - 1] stringByAppendingString: raw]];
		} else if (([raw hasPrefix: @" "] || [raw hasPrefix: @"\t"]) && [lines count] > 0) {
			[lines replaceObjectAtIndex: [lines count] - 1
				withObject: [[lines lastObject] stringByAppendingString: [raw substringFromIndex: 1]]];
		} else if ([raw length] > 0) {
			[lines addObject: raw];
		}
		NSString *cur = [lines lastObject];
		continueQP = cur != nil && [cur hasSuffix: @"="]
			&& [[cur uppercaseString] rangeOfString: @"QUOTED-PRINTABLE"].location != NSNotFound
			&& [cur rangeOfString: @":"].location != NSNotFound;
	}
	return lines;
}

static NSString *unescape(NSString *s)
{
	if ([s rangeOfString: @"\\"].location == NSNotFound) {
		return s;
	}
	NSMutableString *out = [NSMutableString stringWithCapacity: [s length]];
	NSUInteger n = [s length];
	for (NSUInteger i = 0; i < n; i++) {
		unichar c = [s characterAtIndex: i];
		if (c == '\\' && i + 1 < n) {
			unichar d = [s characterAtIndex: ++i];
			if (d == 'n' || d == 'N') {
				[out appendString: @"\n"];
			} else {
				[out appendFormat: @"%C", d];
			}
		} else {
			[out appendFormat: @"%C", c];
		}
	}
	return out;
}

/* The components of a structured value, split at semicolons not escaped */
static NSArray *components(NSString *s)
{
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableString *part = [NSMutableString string];
	NSUInteger n = [s length];
	for (NSUInteger i = 0; i < n; i++) {
		unichar c = [s characterAtIndex: i];
		if (c == '\\' && i + 1 < n) {
			[part appendFormat: @"%C%C", c, [s characterAtIndex: ++i]];
		} else if (c == ';') {
			[parts addObject: unescape(part)];
			part = [NSMutableString string];
		} else {
			[part appendFormat: @"%C", c];
		}
	}
	[parts addObject: unescape(part)];
	return parts;
}

static NSString *component(NSArray *parts, NSUInteger i)
{
	if (i >= [parts count]) {
		return nil;
	}
	NSString *s = [parts[i] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	return [s length] > 0 ? s : nil;
}

/* The text of a line, quoted-printable and character sets undone */
static NSString *text_of(ABVCardLine *l)
{
	NSString *encoding = [[l param: @"ENCODING"] uppercaseString];
	if ([encoding isEqualToString: @"QUOTED-PRINTABLE"]) {
		NSData *bytes = decode_quoted_printable(l->value);
		NSString *s = [[NSString alloc] initWithData: bytes encoding: encoding_named([l param: @"CHARSET"])];
		if (s == nil) {
			s = [[NSString alloc] initWithData: bytes encoding: NSISOLatin1StringEncoding];
		}
		return s != nil ? s : @"";
	}
	return l->value;
}

static NSDate *date_from_string(NSString *s, NSDateComponents **partial)
{
	s = [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	NSString *digits = [[s componentsSeparatedByCharactersInSet:
		[[NSCharacterSet decimalDigitCharacterSet] invertedSet]] componentsJoinedByString: @""];
	NSDateComponents *c = [[NSDateComponents alloc] init];
	if ([s hasPrefix: @"--"] && [digits length] >= 4) {
		/* vCard 4: a day of no year */
		[c setMonth: [[digits substringWithRange: NSMakeRange(0, 2)] integerValue]];
		[c setDay: [[digits substringWithRange: NSMakeRange(2, 2)] integerValue]];
		if (partial != NULL) {
			*partial = c;
		}
		return nil;
	}
	if ([digits length] < 8) {
		return nil;
	}
	[c setYear: [[digits substringWithRange: NSMakeRange(0, 4)] integerValue]];
	[c setMonth: [[digits substringWithRange: NSMakeRange(4, 2)] integerValue]];
	[c setDay: [[digits substringWithRange: NSMakeRange(6, 2)] integerValue]];
	if ([digits length] >= 14) {
		[c setHour: [[digits substringWithRange: NSMakeRange(8, 2)] integerValue]];
		[c setMinute: [[digits substringWithRange: NSMakeRange(10, 2)] integerValue]];
		[c setSecond: [[digits substringWithRange: NSMakeRange(12, 2)] integerValue]];
	} else {
		/* a day: noon, so that no time zone moves it to the day before */
		[c setHour: 12];
	}
	NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
	[cal setTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
	return [cal dateFromComponents: c];
}

/* A label written as _$!<Home Page>!$_ by some programs, plainly by others */
static NSString *clean_label(NSString *label)
{
	if ([label hasPrefix: @"_$!<"] && [label hasSuffix: @">!$_"] && [label length] > 8) {
		NSString *inner = [label substringWithRange: NSMakeRange(4, [label length] - 8)];
		NSMutableString *spaced = [NSMutableString string];
		for (NSUInteger i = 0; i < [inner length]; i++) {
			unichar c = [inner characterAtIndex: i];
			if (i > 0 && [[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember: c]
					&& ![[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember: [inner characterAtIndex: i - 1]]) {
				[spaced appendString: @" "];
			}
			[spaced appendFormat: @"%C", c];
		}
		return [spaced lowercaseString];
	}
	return label;
}

/* The label of a value from its TYPE parameters (or from its item's X-ABLABEL) */
static NSString *label_of(ABVCardLine *l, NSDictionary *itemLabels, NSString *property)
{
	if (l->group != nil && itemLabels[l->group] != nil) {
		return clean_label(itemLabels[l->group]);
	}
	if ([l param: @"X-AB-LABEL"] != nil) {
		return [l param: @"X-AB-LABEL"];
	}
	NSArray *t = [l types];
	BOOL fax = [t containsObject: @"fax"];
	if ([property isEqualToString: kABPhoneProperty]) {
		if (fax) {
			return [t containsObject: @"work"] ? kABPhoneWorkFAXLabel : kABPhoneHomeFAXLabel;
		}
		if ([t containsObject: @"cell"]) {
			return kABPhoneMobileLabel;
		}
		if ([t containsObject: @"iphone"]) {
			return kABPhoneiPhoneLabel;
		}
		if ([t containsObject: @"pager"]) {
			return kABPhonePagerLabel;
		}
		if ([t containsObject: @"main"]) {
			return kABPhoneMainLabel;
		}
	}
	if ([t containsObject: @"home"]) {
		return kABHomeLabel;
	}
	if ([t containsObject: @"work"]) {
		return kABWorkLabel;
	}
	for (NSString *type in t) {
		/* a related name or a date says what it is in TYPE: spouse, anniversary */
		if (![type isEqualToString: @"pref"] && ![type isEqualToString: @"internet"] && ![type isEqualToString: @"voice"]
				&& ![type isEqualToString: @"x400"] && ![type isEqualToString: @"text"]) {
			return type;
		}
	}
	return kABOtherLabel;
}

/* Values of a property collected from several lines into one list */
@interface ABListBuilder : NSObject
{
@public
	NSMutableArray *ids, *values, *labels;
	NSString *primary;
}
@end

@implementation ABListBuilder
- (id)init
{
	if ((self = [super init]) != nil) {
		ids = [NSMutableArray array];
		values = [NSMutableArray array];
		labels = [NSMutableArray array];
	}
	return self;
}
@end

static void add_to_list(NSMutableDictionary *lists, NSString *property, id value, ABVCardLine *l, NSDictionary *itemLabels)
{
	if (value == nil) {
		return;
	}
	ABListBuilder *b = lists[property];
	if (b == nil) {
		b = [[ABListBuilder alloc] init];
		lists[property] = b;
	}
	NSString *identifier = [l param: @"X-AB-ID"];
	if (identifier == nil || [b->ids containsObject: identifier]) {
		identifier = ABNewIdentifier();
	}
	[b->ids addObject: identifier];
	[b->values addObject: value];
	[b->labels addObject: label_of(l, itemLabels, property)];
	if (b->primary == nil && ([l hasType: @"pref"] || [[l param: @"PREF"] isEqualToString: @"1"])) {
		b->primary = identifier;
	}
}

/* Values of no vCard field, decoded from X-AB-PROPERTY */
static id plist_to_value(id p)
{
	if ([p isKindOfClass: [NSDictionary class]]) {
		NSDictionary *d = p;
		if (d[@"ABMultiValue"] != nil) {
			NSDictionary *m = d[@"ABMultiValue"];
			NSMutableArray *values = [NSMutableArray array];
			for (id v in m[@"Values"]) {
				[values addObject: plist_to_value(v)];
			}
			return [[ABMultiValue alloc] initWithIdentifiers: m[@"Identifiers"] values: values labels: m[@"Labels"]
				primaryIdentifier: m[@"Primary"]];
		}
		if (d[@"ABDateComponents"] != nil) {
			NSDictionary *c = d[@"ABDateComponents"];
			NSDateComponents *dc = [[NSDateComponents alloc] init];
			if (c[@"Year"] != nil) {
				[dc setYear: [c[@"Year"] integerValue]];
			}
			if (c[@"Month"] != nil) {
				[dc setMonth: [c[@"Month"] integerValue]];
			}
			if (c[@"Day"] != nil) {
				[dc setDay: [c[@"Day"] integerValue]];
			}
			return dc;
		}
		if (d[@"ABDictionary"] != nil) {
			NSMutableDictionary *out = [NSMutableDictionary dictionary];
			NSDictionary *inner = d[@"ABDictionary"];
			for (id k in inner) {
				out[k] = plist_to_value(inner[k]);
			}
			return out;
		}
	}
	if ([p isKindOfClass: [NSArray class]]) {
		NSMutableArray *out = [NSMutableArray array];
		for (id v in p) {
			[out addObject: plist_to_value(v)];
		}
		return out;
	}
	return p;
}

static id value_to_plist(id v)
{
	if ([v isKindOfClass: [ABMultiValue class]]) {
		NSMutableArray *values = [NSMutableArray array];
		for (id x in [v ab_values]) {
			[values addObject: value_to_plist(x)];
		}
		NSMutableDictionary *m = [NSMutableDictionary dictionaryWithDictionary: @{
			@"Identifiers": [v ab_identifiers], @"Values": values, @"Labels": [v ab_labels] }];
		if ([v ab_storedPrimaryIdentifier] != nil) {
			m[@"Primary"] = [v ab_storedPrimaryIdentifier];
		}
		return @{ @"ABMultiValue": m };
	}
	if ([v isKindOfClass: [NSDateComponents class]]) {
		NSMutableDictionary *c = [NSMutableDictionary dictionary];
		if ([v year] != NSDateComponentUndefined) {
			c[@"Year"] = @([v year]);
		}
		if ([v month] != NSDateComponentUndefined) {
			c[@"Month"] = @([v month]);
		}
		if ([v day] != NSDateComponentUndefined) {
			c[@"Day"] = @([v day]);
		}
		return @{ @"ABDateComponents": c };
	}
	if ([v isKindOfClass: [NSDictionary class]]) {
		NSMutableDictionary *out = [NSMutableDictionary dictionary];
		for (id k in v) {
			out[k] = value_to_plist(v[k]);
		}
		/* wrapped, so that a stored dictionary is never taken for one of the markers above */
		return @{ @"ABDictionary": out };
	}
	if ([v isKindOfClass: [NSArray class]]) {
		NSMutableArray *out = [NSMutableArray array];
		for (id x in v) {
			[out addObject: value_to_plist(x)];
		}
		return out;
	}
	return v;
}

static NSString *im_service(NSString *scheme, NSString *named)
{
	if (named != nil) {
		for (NSString *s in @[kABInstantMessageServiceAIM, kABInstantMessageServiceFacebook, kABInstantMessageServiceGaduGadu,
				kABInstantMessageServiceGoogleTalk, kABInstantMessageServiceICQ, kABInstantMessageServiceJabber,
				kABInstantMessageServiceMSN, kABInstantMessageServiceQQ, kABInstantMessageServiceSkype,
				kABInstantMessageServiceYahoo]) {
			if ([s caseInsensitiveCompare: named] == NSOrderedSame) {
				return s;
			}
		}
		return named;
	}
	NSDictionary *schemes = @{ @"xmpp": kABInstantMessageServiceJabber, @"aim": kABInstantMessageServiceAIM,
		@"msnim": kABInstantMessageServiceMSN, @"ymsgr": kABInstantMessageServiceYahoo,
		@"skype": kABInstantMessageServiceSkype, @"icq": kABInstantMessageServiceICQ,
		@"gtalk": kABInstantMessageServiceGoogleTalk, @"qq": kABInstantMessageServiceQQ,
		@"gadugadu": kABInstantMessageServiceGaduGadu };
	NSString *s = schemes[[scheme lowercaseString]];
	return s != nil ? s : scheme;
}

static NSDictionary *card_from_lines(NSArray *lines)
{
	NSMutableDictionary *values = [NSMutableDictionary dictionary];
	NSMutableDictionary *lists = [NSMutableDictionary dictionary];
	NSMutableDictionary *itemLabels = [NSMutableDictionary dictionary];
	NSMutableDictionary *itemCountries = [NSMutableDictionary dictionary];
	NSString *uid = nil, *fn = nil;
	NSData *image = nil;
	NSInteger flags = 0;
	BOOL company = NO;

	for (ABVCardLine *l in lines) {
		if (l->group != nil && [l->name isEqualToString: @"X-ABLABEL"]) {
			itemLabels[l->group] = unescape(text_of(l));
		} else if (l->group != nil && [l->name isEqualToString: @"X-ABADR"]) {
			itemCountries[l->group] = unescape(text_of(l));
		}
	}
	for (ABVCardLine *l in lines) {
		NSString *n = l->name;
		NSString *text = text_of(l);
		if ([n isEqualToString: @"UID"]) {
			uid = unescape(text);
		} else if ([n isEqualToString: @"N"]) {
			NSArray *p = components(text);
			NSString *v;
			if ((v = component(p, 0)) != nil) {
				values[kABLastNameProperty] = v;
			}
			if ((v = component(p, 1)) != nil) {
				values[kABFirstNameProperty] = v;
			}
			if ((v = component(p, 2)) != nil) {
				values[kABMiddleNameProperty] = v;
			}
			if ((v = component(p, 3)) != nil) {
				values[kABTitleProperty] = v;
			}
			if ((v = component(p, 4)) != nil) {
				values[kABSuffixProperty] = v;
			}
		} else if ([n isEqualToString: @"FN"]) {
			fn = component(components(text), 0);
		} else if ([n isEqualToString: @"NICKNAME"]) {
			values[kABNicknameProperty] = unescape(text);
		} else if ([n isEqualToString: @"X-MAIDENNAME"]) {
			values[kABMaidenNameProperty] = unescape(text);
		} else if ([n isEqualToString: @"X-PHONETIC-FIRST-NAME"]) {
			values[kABFirstNamePhoneticProperty] = unescape(text);
		} else if ([n isEqualToString: @"X-PHONETIC-LAST-NAME"]) {
			values[kABLastNamePhoneticProperty] = unescape(text);
		} else if ([n isEqualToString: @"X-PHONETIC-MIDDLE-NAME"]) {
			values[kABMiddleNamePhoneticProperty] = unescape(text);
		} else if ([n isEqualToString: @"ORG"]) {
			NSArray *p = components(text);
			NSString *v;
			if ((v = component(p, 0)) != nil) {
				values[kABOrganizationProperty] = v;
			}
			if ((v = component(p, 1)) != nil) {
				values[kABDepartmentProperty] = v;
			}
		} else if ([n isEqualToString: @"TITLE"]) {
			values[kABJobTitleProperty] = unescape(text);
		} else if ([n isEqualToString: @"BDAY"]) {
			NSDateComponents *partial = nil;
			NSDate *d = date_from_string(text, &partial);
			if (d != nil) {
				values[kABBirthdayProperty] = d;
			} else if (partial != nil) {
				values[kABBirthdayComponentsProperty] = partial;
			}
		} else if ([n isEqualToString: @"EMAIL"]) {
			add_to_list(lists, kABEmailProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"TEL"]) {
			NSString *number = unescape(text);
			if ([[number lowercaseString] hasPrefix: @"tel:"]) {
				number = [number substringFromIndex: 4];
			}
			add_to_list(lists, kABPhoneProperty, number, l, itemLabels);
		} else if ([n isEqualToString: @"ADR"]) {
			NSArray *p = components(text);
			NSMutableDictionary *a = [NSMutableDictionary dictionary];
			NSMutableArray *street = [NSMutableArray array];
			for (NSUInteger i = 0; i <= 2; i++) {
				if (component(p, i) != nil) {
					[street addObject: component(p, i)];
				}
			}
			if ([street count] > 0) {
				a[kABAddressStreetKey] = [street componentsJoinedByString: @"\n"];
			}
			NSString *v;
			if ((v = component(p, 3)) != nil) {
				a[kABAddressCityKey] = v;
			}
			if ((v = component(p, 4)) != nil) {
				a[kABAddressStateKey] = v;
			}
			if ((v = component(p, 5)) != nil) {
				a[kABAddressZIPKey] = v;
			}
			if ((v = component(p, 6)) != nil) {
				a[kABAddressCountryKey] = v;
			}
			NSString *code = [l param: @"X-AB-COUNTRYCODE"];
			if (code == nil && l->group != nil) {
				code = itemCountries[l->group];
			}
			if ([code length] > 0) {
				a[kABAddressCountryCodeKey] = [code lowercaseString];
			}
			if ([a count] > 0) {
				add_to_list(lists, kABAddressProperty, a, l, itemLabels);
			}
		} else if ([n isEqualToString: @"URL"]) {
			add_to_list(lists, kABURLsProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"NOTE"]) {
			values[kABNoteProperty] = unescape(text);
		} else if ([n isEqualToString: @"IMPP"]) {
			NSString *v = unescape(text);
			NSRange colon = [v rangeOfString: @":"];
			NSString *scheme = colon.location != NSNotFound ? [v substringToIndex: colon.location] : nil;
			NSString *user = colon.location != NSNotFound ? [v substringFromIndex: colon.location + 1] : v;
			NSString *service = im_service(scheme, [l param: @"X-SERVICE-TYPE"]);
			NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject: user forKey: kABInstantMessageUsernameKey];
			if (service != nil) {
				d[kABInstantMessageServiceKey] = service;
			}
			add_to_list(lists, kABInstantMessageProperty, d, l, itemLabels);
		} else if ([n isEqualToString: @"X-AIM"]) {
			add_to_list(lists, kABAIMInstantProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"X-JABBER"]) {
			add_to_list(lists, kABJabberInstantProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"X-MSN"]) {
			add_to_list(lists, kABMSNInstantProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"X-YAHOO"]) {
			add_to_list(lists, kABYahooInstantProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"X-ICQ"]) {
			add_to_list(lists, kABICQInstantProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"X-SOCIALPROFILE"]) {
			NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject: unescape(text) forKey: kABSocialProfileURLKey];
			NSArray *t = [l types];
			if ([l param: @"X-SERVICE"] != nil) {
				d[kABSocialProfileServiceKey] = [l param: @"X-SERVICE"];
			} else if ([t count] > 0) {
				d[kABSocialProfileServiceKey] = t[0];
			}
			if ([l param: @"X-USER"] != nil) {
				d[kABSocialProfileUsernameKey] = [l param: @"X-USER"];
			}
			if ([l param: @"X-USERID"] != nil) {
				d[kABSocialProfileUserIdentifierKey] = [l param: @"X-USERID"];
			}
			add_to_list(lists, kABSocialProfileProperty, d, l, itemLabels);
		} else if ([n isEqualToString: @"X-ABRELATEDNAMES"] || [n isEqualToString: @"RELATED"]) {
			add_to_list(lists, kABRelatedNamesProperty, unescape(text), l, itemLabels);
		} else if ([n isEqualToString: @"X-ABDATE"] || [n isEqualToString: @"ANNIVERSARY"]) {
			NSDate *d = date_from_string(text, NULL);
			if (d != nil) {
				if ([n isEqualToString: @"ANNIVERSARY"] && [l types].count == 0) {
					[l->params setObject: @[@"anniversary"] forKey: @"TYPE"];
				}
				add_to_list(lists, kABOtherDatesProperty, d, l, itemLabels);
			}
		} else if ([n isEqualToString: @"PHOTO"]) {
			NSString *enc = [[l param: @"ENCODING"] uppercaseString];
			NSString *v = [text stringByReplacingOccurrencesOfString: @" " withString: @""];
			if ([enc isEqualToString: @"B"] || [enc isEqualToString: @"BASE64"]) {
				image = [[NSData alloc] initWithBase64EncodedString: v options: NSDataBase64DecodingIgnoreUnknownCharacters];
			} else if ([v hasPrefix: @"data:"]) {
				NSRange comma = [v rangeOfString: @","];
				if (comma.location != NSNotFound) {
					image = [[NSData alloc] initWithBase64EncodedString: [v substringFromIndex: comma.location + 1]
						options: NSDataBase64DecodingIgnoreUnknownCharacters];
				}
			}
		} else if ([n isEqualToString: @"REV"]) {
			NSDate *d = date_from_string(text, NULL);
			if (d != nil) {
				values[kABModificationDateProperty] = d;
			}
		} else if ([n isEqualToString: @"X-ABSHOWAS"]) {
			company = [[text uppercaseString] isEqualToString: @"COMPANY"];
		} else if ([n isEqualToString: @"X-AB-PROPERTY"]) {
			NSString *name = [l param: @"X-NAME"];
			NSString *type = [[l param: @"VALUE"] lowercaseString];
			id value = nil;
			if ([type isEqualToString: @"text"]) {
				value = unescape(text);
			} else if ([type isEqualToString: @"date-time"] || [type isEqualToString: @"date"]) {
				value = date_from_string(text, NULL);
			} else if ([type isEqualToString: @"integer"]) {
				value = [NSNumber numberWithLongLong: [text longLongValue]];
			} else if ([type isEqualToString: @"float"]) {
				value = [NSNumber numberWithDouble: [text doubleValue]];
			} else {
				/* a property list in base64 */
				NSData *data = [[NSData alloc] initWithBase64EncodedString: text
					options: NSDataBase64DecodingIgnoreUnknownCharacters];
				id plist = data != nil ? [NSPropertyListSerialization propertyListWithData: data options: 0 format: NULL
					error: NULL] : nil;
				value = plist != nil ? plist_to_value(plist) : nil;
			}
			if (name != nil && value != nil) {
				values[name] = value;
			}
		}
	}
	for (NSString *property in lists) {
		ABListBuilder *b = lists[property];
		if (values[property] == nil) {
			values[property] = [[ABMultiValue alloc] initWithIdentifiers: b->ids values: b->values labels: b->labels
				primaryIdentifier: b->primary];
		}
	}
	if (values[kABFirstNameProperty] == nil && values[kABLastNameProperty] == nil && fn != nil
			&& ![fn isEqualToString: values[kABOrganizationProperty] ?: @""]) {
		/* only a formatted name: the last word is the last name */
		NSRange space = [fn rangeOfString: @" " options: NSBackwardsSearch];
		if (space.location != NSNotFound) {
			values[kABFirstNameProperty] = [fn substringToIndex: space.location];
			values[kABLastNameProperty] = [fn substringFromIndex: space.location + 1];
		} else {
			values[kABFirstNameProperty] = fn;
		}
	}
	if (values[kABPersonFlags] != nil) {
		flags = [values[kABPersonFlags] integerValue];
	}
	if (company) {
		flags = (flags & ~kABShowAsMask) | kABShowAsCompany;
	}
	if (flags != 0) {
		values[kABPersonFlags] = @(flags);
	}
	NSMutableDictionary *card = [NSMutableDictionary dictionaryWithObject: values forKey: @"Values"];
	if (uid != nil) {
		card[@"UID"] = uid;
	}
	if (image != nil) {
		card[@"Image"] = image;
	}
	return card;
}

#pragma mark Writing

static NSString *escape(NSString *s)
{
	NSMutableString *out = [NSMutableString stringWithCapacity: [s length] + 8];
	for (NSUInteger i = 0; i < [s length]; i++) {
		unichar c = [s characterAtIndex: i];
		switch (c) {
		case '\\': [out appendString: @"\\\\"]; break;
		case ';': [out appendString: @"\\;"]; break;
		case ',': [out appendString: @"\\,"]; break;
		case '\n': [out appendString: @"\\n"]; break;
		case '\r': break;
		default: [out appendFormat: @"%C", c]; break;
		}
	}
	return out;
}

static NSString *param_value(NSString *s)
{
	/* a parameter value with these characters must be quoted, and cannot hold a quote */
	NSString *clean = [s stringByReplacingOccurrencesOfString: @"\"" withString: @"'"];
	if ([clean rangeOfCharacterFromSet: [NSCharacterSet characterSetWithCharactersInString: @":;,"]].location != NSNotFound) {
		return [NSString stringWithFormat: @"\"%@\"", clean];
	}
	return clean;
}

/* Folds a line at 75 characters, as the format asks */
static void append_line(NSMutableString *out, NSString *line)
{
	NSUInteger n = [line length], i = 0, width = 75;
	while (n - i > width) {
		NSRange r = [line rangeOfComposedCharacterSequencesForRange: NSMakeRange(i, width)];
		if (NSMaxRange(r) > n) {
			r.length = n - r.location;
		}
		[out appendString: [line substringWithRange: r]];
		[out appendString: @"\r\n "];
		i = NSMaxRange(r);
		width = 74;
	}
	[out appendString: [line substringFromIndex: i]];
	[out appendString: @"\r\n"];
}

static NSString *date_string(NSDate *d, BOOL withTime)
{
	NSDateFormatter *f = [[NSDateFormatter alloc] init];
	[f setLocale: [[NSLocale alloc] initWithLocaleIdentifier: @"en_US_POSIX"]];
	[f setTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
	[f setDateFormat: withTime ? @"yyyy-MM-dd'T'HH:mm:ss'Z'" : @"yyyy-MM-dd"];
	return [f stringFromDate: d];
}

/* The TYPE of a label the format has a word for; nil when it must go in X-ABLABEL */
static NSString *type_for_label(NSString *label, NSString *property)
{
	if (label == nil || [label length] == 0) {
		return @"";
	}
	if ([property isEqualToString: kABPhoneProperty]) {
		NSDictionary *phone = @{ kABPhoneMobileLabel: @"CELL", kABPhoneHomeFAXLabel: @"HOME,FAX",
			kABPhoneWorkFAXLabel: @"WORK,FAX", kABPhonePagerLabel: @"PAGER", kABPhoneMainLabel: @"MAIN",
			kABPhoneiPhoneLabel: @"IPHONE" };
		if (phone[label] != nil) {
			return phone[label];
		}
	}
	if ([property isEqualToString: kABRelatedNamesProperty] || [property isEqualToString: kABOtherDatesProperty]) {
		if ([label rangeOfCharacterFromSet: [[NSCharacterSet alphanumericCharacterSet] invertedSet]].location == NSNotFound) {
			return [label uppercaseString];
		}
		return nil;
	}
	if ([label isEqualToString: kABHomeLabel]) {
		return @"HOME";
	}
	if ([label isEqualToString: kABWorkLabel]) {
		return @"WORK";
	}
	if ([label isEqualToString: kABOtherLabel]) {
		return @"OTHER";
	}
	return nil;
}

@interface ABVCardWriter : NSObject
{
@public
	NSMutableString *out;
	NSInteger items;
}
@end

@implementation ABVCardWriter

- (void)writeList:(ABMultiValue *)list property:(NSString *)property name:(NSString *)name extraType:(NSString *)extra
	value:(NSString *(^)(id value, NSMutableString *params))render
{
	NSString *primary = [list primaryIdentifier];
	for (NSUInteger i = 0; i < [list count]; i++) {
		NSMutableString *params = [NSMutableString string];
		NSString *text = render([list valueAtIndex: i], params);
		if (text == nil) {
			continue;
		}
		NSString *label = [list labelAtIndex: i];
		NSString *type = type_for_label(label, property);
		NSMutableArray *types = [NSMutableArray array];
		if (extra != nil) {
			[types addObject: extra];
		}
		if ([type length] > 0) {
			[types addObject: type];
		}
		if ([list count] > 1 && [[list identifierAtIndex: i] isEqual: primary]) {
			[types addObject: @"pref"];
		}
		NSString *group = @"";
		if (type == nil) {
			group = [NSString stringWithFormat: @"item%ld.", (long)++items];
		}
		NSMutableString *line = [NSMutableString stringWithFormat: @"%@%@", group, name];
		if ([types count] > 0) {
			[line appendFormat: @";TYPE=%@", [types componentsJoinedByString: @","]];
		}
		[line appendString: params];
		[line appendFormat: @";X-AB-ID=%@:%@", param_value([list identifierAtIndex: i]), text];
		append_line(out, line);
		if (type == nil) {
			append_line(out, [NSString stringWithFormat: @"%@X-ABLabel:%@", group, escape(label)]);
		}
	}
}

@end

static NSString *image_type(NSData *d)
{
	const unsigned char *b = [d bytes];
	if ([d length] >= 4 && b[0] == 0x89 && b[1] == 'P') {
		return @"PNG";
	}
	if ([d length] >= 4 && ((b[0] == 'I' && b[1] == 'I') || (b[0] == 'M' && b[1] == 'M'))) {
		return @"TIFF";
	}
	if ([d length] >= 3 && b[0] == 'G' && b[1] == 'I') {
		return @"GIF";
	}
	return @"JPEG";
}

@implementation ABVCard

+ (NSArray *)cardsFromData:(NSData *)data
{
	NSMutableArray *cards = [NSMutableArray array];
	NSString *text = data != nil ? string_from_data(data) : nil;
	if (text == nil) {
		return cards;
	}
	NSMutableArray *current = nil;
	NSInteger depth = 0;
	for (NSString *raw in logical_lines(text)) {
		ABVCardLine *l = parse_line(raw);
		if (l == nil) {
			continue;
		}
		NSString *v = [[l->value stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] uppercaseString];
		if ([l->name isEqualToString: @"BEGIN"] && [v isEqualToString: @"VCARD"]) {
			/* a card inside a card (AGENT in vCard 2.1) is skipped */
			if (depth++ == 0) {
				current = [NSMutableArray array];
			}
			continue;
		}
		if ([l->name isEqualToString: @"END"] && [v isEqualToString: @"VCARD"]) {
			if (depth > 0 && --depth == 0 && current != nil) {
				[cards addObject: card_from_lines(current)];
				current = nil;
			}
			continue;
		}
		if (depth == 1) {
			[current addObject: l];
		}
	}
	return cards;
}

+ (NSString *)stringFromUniqueId:(NSString *)uniqueId values:(NSDictionary *)values image:(NSData *)image
{
	ABVCardWriter *w = [[ABVCardWriter alloc] init];
	w->out = [NSMutableString string];
	NSMutableString *out = w->out;
	NSMutableSet *written = [NSMutableSet set];
	NSString *(^text)(NSString *) = ^NSString *(NSString *p) {
		[written addObject: p];
		id v = values[p];
		return [v isKindOfClass: [NSString class]] ? escape(v) : @"";
	};

	append_line(out, @"BEGIN:VCARD");
	append_line(out, @"VERSION:3.0");
	if (uniqueId != nil) {
		append_line(out, [NSString stringWithFormat: @"UID:%@", escape(uniqueId)]);
	}
	append_line(out, [NSString stringWithFormat: @"N:%@;%@;%@;%@;%@", text(kABLastNameProperty), text(kABFirstNameProperty),
		text(kABMiddleNameProperty), text(kABTitleProperty), text(kABSuffixProperty)]);

	NSInteger flags = [values[kABPersonFlags] integerValue];
	BOOL company = (flags & kABShowAsMask) == kABShowAsCompany;
	NSMutableArray *nameParts = [NSMutableArray array];
	for (NSString *p in @[kABTitleProperty, kABFirstNameProperty, kABMiddleNameProperty, kABLastNameProperty, kABSuffixProperty]) {
		if ([values[p] length] > 0) {
			[nameParts addObject: values[p]];
		}
	}
	NSString *fn = [nameParts componentsJoinedByString: @" "];
	if (company || [fn length] == 0) {
		fn = values[kABOrganizationProperty] ?: fn;
	}
	append_line(out, [NSString stringWithFormat: @"FN:%@", escape(fn ?: @"")]);

	NSDictionary *simple = @{ kABNicknameProperty: @"NICKNAME", kABMaidenNameProperty: @"X-MAIDENNAME",
		kABFirstNamePhoneticProperty: @"X-PHONETIC-FIRST-NAME", kABLastNamePhoneticProperty: @"X-PHONETIC-LAST-NAME",
		kABMiddleNamePhoneticProperty: @"X-PHONETIC-MIDDLE-NAME", kABJobTitleProperty: @"TITLE",
		kABNoteProperty: @"NOTE" };
	for (NSString *p in @[kABNicknameProperty, kABMaidenNameProperty, kABFirstNamePhoneticProperty,
			kABLastNamePhoneticProperty, kABMiddleNamePhoneticProperty, kABJobTitleProperty, kABNoteProperty]) {
		if ([values[p] isKindOfClass: [NSString class]] && [values[p] length] > 0) {
			append_line(out, [NSString stringWithFormat: @"%@:%@", simple[p], text(p)]);
		}
		[written addObject: p];
	}
	if ([values[kABOrganizationProperty] length] > 0 || [values[kABDepartmentProperty] length] > 0) {
		append_line(out, [NSString stringWithFormat: @"ORG:%@;%@", text(kABOrganizationProperty), text(kABDepartmentProperty)]);
	}
	[written addObjectsFromArray: @[kABOrganizationProperty, kABDepartmentProperty]];
	if (company) {
		append_line(out, @"X-ABShowAs:COMPANY");
	}
	if ([values[kABBirthdayProperty] isKindOfClass: [NSDate class]]) {
		append_line(out, [NSString stringWithFormat: @"BDAY:%@", date_string(values[kABBirthdayProperty], NO)]);
		[written addObject: kABBirthdayProperty];
	}

	ABMultiValue *list;
	if ([(list = values[kABEmailProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABEmailProperty name: @"EMAIL" extraType: @"INTERNET"
			value: ^NSString *(id v, NSMutableString *params) { return [v isKindOfClass: [NSString class]] ? escape(v) : nil; }];
		[written addObject: kABEmailProperty];
	}
	if ([(list = values[kABPhoneProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABPhoneProperty name: @"TEL" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) { return [v isKindOfClass: [NSString class]] ? escape(v) : nil; }];
		[written addObject: kABPhoneProperty];
	}
	if ([(list = values[kABAddressProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABAddressProperty name: @"ADR" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) {
				if (![v isKindOfClass: [NSDictionary class]]) {
					return nil;
				}
				NSDictionary *a = v;
				if ([a[kABAddressCountryCodeKey] length] > 0) {
					[params appendFormat: @";X-AB-COUNTRYCODE=%@", param_value(a[kABAddressCountryCodeKey])];
				}
				return [NSString stringWithFormat: @";;%@;%@;%@;%@;%@", escape(a[kABAddressStreetKey] ?: @""),
					escape(a[kABAddressCityKey] ?: @""), escape(a[kABAddressStateKey] ?: @""),
					escape(a[kABAddressZIPKey] ?: @""), escape(a[kABAddressCountryKey] ?: @"")];
			}];
		[written addObject: kABAddressProperty];
	}
	if ([(list = values[kABURLsProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABURLsProperty name: @"URL" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) { return [v isKindOfClass: [NSString class]] ? escape(v) : nil; }];
		[written addObject: kABURLsProperty];
	}
	if ([(list = values[kABInstantMessageProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABInstantMessageProperty name: @"IMPP" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) {
				if (![v isKindOfClass: [NSDictionary class]] || v[kABInstantMessageUsernameKey] == nil) {
					return nil;
				}
				NSString *service = v[kABInstantMessageServiceKey];
				NSDictionary *schemes = @{ kABInstantMessageServiceJabber: @"xmpp", kABInstantMessageServiceAIM: @"aim",
					kABInstantMessageServiceMSN: @"msnim", kABInstantMessageServiceYahoo: @"ymsgr",
					kABInstantMessageServiceSkype: @"skype", kABInstantMessageServiceICQ: @"icq",
					kABInstantMessageServiceGoogleTalk: @"xmpp", kABInstantMessageServiceQQ: @"qq",
					kABInstantMessageServiceGaduGadu: @"gadugadu" };
				NSString *scheme = service != nil && schemes[service] != nil ? schemes[service] : @"x-im";
				if (service != nil) {
					[params appendFormat: @";X-SERVICE-TYPE=%@", param_value(service)];
				}
				return [NSString stringWithFormat: @"%@:%@", scheme, escape(v[kABInstantMessageUsernameKey])];
			}];
		[written addObject: kABInstantMessageProperty];
	}
	NSDictionary *legacy = @{ kABAIMInstantProperty: @"X-AIM", kABJabberInstantProperty: @"X-JABBER",
		kABMSNInstantProperty: @"X-MSN", kABYahooInstantProperty: @"X-YAHOO", kABICQInstantProperty: @"X-ICQ" };
	for (NSString *p in @[kABAIMInstantProperty, kABJabberInstantProperty, kABMSNInstantProperty,
			kABYahooInstantProperty, kABICQInstantProperty]) {
		if ([(list = values[p]) isKindOfClass: [ABMultiValue class]]) {
			[w writeList: list property: p name: legacy[p] extraType: nil
				value: ^NSString *(id v, NSMutableString *params) { return [v isKindOfClass: [NSString class]] ? escape(v) : nil; }];
			[written addObject: p];
		}
	}
	if ([(list = values[kABSocialProfileProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABSocialProfileProperty name: @"X-SOCIALPROFILE" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) {
				if (![v isKindOfClass: [NSDictionary class]]) {
					return nil;
				}
				if ([v[kABSocialProfileServiceKey] length] > 0) {
					[params appendFormat: @";X-SERVICE=%@", param_value(v[kABSocialProfileServiceKey])];
				}
				if ([v[kABSocialProfileUsernameKey] length] > 0) {
					[params appendFormat: @";X-USER=%@", param_value(v[kABSocialProfileUsernameKey])];
				}
				if ([v[kABSocialProfileUserIdentifierKey] length] > 0) {
					[params appendFormat: @";X-USERID=%@", param_value(v[kABSocialProfileUserIdentifierKey])];
				}
				return escape(v[kABSocialProfileURLKey] ?: @"");
			}];
		[written addObject: kABSocialProfileProperty];
	}
	if ([(list = values[kABRelatedNamesProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABRelatedNamesProperty name: @"X-ABRELATEDNAMES" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) { return [v isKindOfClass: [NSString class]] ? escape(v) : nil; }];
		[written addObject: kABRelatedNamesProperty];
	}
	if ([(list = values[kABOtherDatesProperty]) isKindOfClass: [ABMultiValue class]]) {
		[w writeList: list property: kABOtherDatesProperty name: @"X-ABDATE" extraType: nil
			value: ^NSString *(id v, NSMutableString *params) { return [v isKindOfClass: [NSDate class]] ? date_string(v, NO) : nil; }];
		[written addObject: kABOtherDatesProperty];
	}
	if ([values[kABModificationDateProperty] isKindOfClass: [NSDate class]]) {
		append_line(out, [NSString stringWithFormat: @"REV:%@", date_string(values[kABModificationDateProperty], YES)]);
		[written addObject: kABModificationDateProperty];
	}
	if (image != nil) {
		append_line(out, [NSString stringWithFormat: @"PHOTO;ENCODING=b;TYPE=%@:%@", image_type(image),
			[image base64EncodedStringWithOptions: 0]]);
	}
	/* the rest, in an order that keeps a saved file the same when nothing changed */
	NSArray *rest = [[values allKeys] sortedArrayUsingSelector: @selector(compare:)];
	for (NSString *p in rest) {
		if ([written containsObject: p] || [p isEqualToString: kABUIDProperty]) {
			continue;
		}
		/* a type the second list missed above, or a property of its own: text, dates and numbers
		 * readable, anything else as a property list */
		id v = values[p];
		NSString *typed = nil;
		if ([v isKindOfClass: [NSString class]]) {
			typed = [NSString stringWithFormat: @"VALUE=text:%@", escape(v)];
		} else if ([v isKindOfClass: [NSDate class]]) {
			typed = [NSString stringWithFormat: @"VALUE=date-time:%@", date_string(v, YES)];
		} else if ([v isKindOfClass: [NSNumber class]]) {
			double n = [v doubleValue];
			typed = n == floor(n) && fabs(n) < 1e15 ? [NSString stringWithFormat: @"VALUE=integer:%lld", (long long)n]
				: [NSString stringWithFormat: @"VALUE=float:%.17g", n];
		}
		if (typed != nil) {
			append_line(out, [NSString stringWithFormat: @"X-AB-PROPERTY;X-NAME=%@;%@", param_value(p), typed]);
			continue;
		}
		NSError *err = nil;
		NSData *d = [NSPropertyListSerialization dataWithPropertyList: value_to_plist(v)
			format: NSPropertyListXMLFormat_v1_0 options: 0 error: &err];
		if (d == nil) {
			continue;
		}
		append_line(out, [NSString stringWithFormat: @"X-AB-PROPERTY;X-NAME=%@;ENCODING=b:%@", param_value(p),
			[d base64EncodedStringWithOptions: 0]]);
	}
	append_line(out, @"END:VCARD");
	return out;
}

@end
