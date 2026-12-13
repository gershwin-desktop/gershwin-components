/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The card is laid out anew whenever the person or the mode changes: a
 * header (picture, name, job, company), then a row for each value with its
 * label in a column on the left, as on an index card. In edit mode every
 * value is a field; a change goes into the card when the field is left,
 * and empty values are dropped when editing ends.
 */

#import "ABPersonView.h"
#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>
#import <AddressBook/ABImageLoading.h>
#import <AddressBook/ABActions.h>
#import <AddressBook/ABExtensions.h>

NSString * const ABPersonViewDidChangePersonNotification = @"ABPersonViewDidChangePersonNotification";

#define PAD 16.0
#define LABEL_W 110.0
#define GAP 8.0
#define IMAGE 64.0
#define ROW_GAP 3.0
#define FIELD_H 21.0
#define BUTTON 17.0

/* Where a field's text goes: a property, the value of a list at index, a key of an address */
@interface ABPVField : NSTextField
@property (nonatomic, copy) NSString *property;
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic, copy) NSString *key;
@end
@implementation ABPVField
@end

@interface ABPVControl : NSButton
@property (nonatomic, copy) NSString *property;
@property (nonatomic, assign) NSUInteger index;
@end
@implementation ABPVControl
@end

@interface ABPVPopUp : NSPopUpButton
@property (nonatomic, copy) NSString *property;
@property (nonatomic, assign) NSUInteger index;
@end
@implementation ABPVPopUp
@end

/* The view's own flipped coordinates: rows go down from the top */
@interface ABPVImageView : NSImageView
@end
@implementation ABPVImageView
@end

/* Large Type: a phone number across the screen, to read from across the room; any key or click
 * takes it away */
@interface ABLargeTypeView : NSView
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSFont *font;
@end

@implementation ABLargeTypeView
- (void)drawRect:(NSRect)rect
{
	[[NSColor clearColor] set];
	NSRectFill(rect);
	[[NSColor colorWithCalibratedWhite: 0.1 alpha: 0.85] set];
	[[NSBezierPath bezierPathWithRoundedRect: [self bounds] xRadius: 24 yRadius: 24] fill];
	NSDictionary *attrs = @{ NSFontAttributeName: self.font, NSForegroundColorAttributeName: [NSColor whiteColor] };
	NSSize size = [self.text sizeWithAttributes: attrs];
	NSRect b = [self bounds];
	[self.text drawAtPoint: NSMakePoint(NSMidX(b) - size.width / 2, NSMidY(b) - size.height / 2) withAttributes: attrs];
}

- (void)mouseDown:(NSEvent *)event
{
	[[self window] orderOut: nil];
}
@end

@interface ABLargeTypeWindow : NSWindow
@end

@implementation ABLargeTypeWindow
- (BOOL)canBecomeKeyWindow
{
	return YES;
}

- (void)keyDown:(NSEvent *)event
{
	[self orderOut: nil];
}

- (void)resignKeyWindow
{
	[super resignKeyWindow];
	[self orderOut: nil];
}
@end

static void show_large_type(NSString *text)
{
	static ABLargeTypeWindow *window;
	NSRect screen = [[NSScreen mainScreen] frame];
	/* as large as fits nine tenths of the screen's width */
	CGFloat size = 200;
	NSFont *font = [NSFont boldSystemFontOfSize: size];
	CGFloat w = [text sizeWithAttributes: @{ NSFontAttributeName: font }].width;
	if (w > screen.size.width * 0.85) {
		size = floor(size * screen.size.width * 0.85 / w);
		font = [NSFont boldSystemFontOfSize: size];
	}
	NSSize textSize = [text sizeWithAttributes: @{ NSFontAttributeName: font }];
	NSRect frame = NSMakeRect(0, 0, textSize.width + 80, textSize.height + 60);
	frame.origin = NSMakePoint(NSMidX(screen) - frame.size.width / 2, NSMidY(screen) - frame.size.height / 2);
	if (window == nil) {
		window = [[ABLargeTypeWindow alloc] initWithContentRect: frame styleMask: NSBorderlessWindowMask
			backing: NSBackingStoreBuffered defer: NO];
		[window setOpaque: NO];
		[window setBackgroundColor: [NSColor clearColor]];
		[window setLevel: NSStatusWindowLevel];
		[window setReleasedWhenClosed: NO];
		[window setContentView: [[ABLargeTypeView alloc] initWithFrame: NSMakeRect(0, 0, frame.size.width,
			frame.size.height)]];
	}
	[window setFrame: frame display: NO];
	ABLargeTypeView *v = (ABLargeTypeView *)[window contentView];
	v.text = text;
	v.font = font;
	[v setNeedsDisplay: YES];
	[window makeKeyAndOrderFront: nil];
}

static NSArray *action_plugins(void)
{
	static NSMutableArray *plugins;
	if (plugins != nil) {
		return plugins;
	}
	plugins = [NSMutableArray array];
	NSArray *libs = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES);
	NSMutableSet *seen = [NSMutableSet set];
	for (NSString *lib in libs) {
		NSString *dir = [lib stringByAppendingPathComponent: @"Address Book Plug-Ins"];
		for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath: dir error: NULL]) {
			/* a plug-in of the user's own wins over one of the same name in the system */
			if ([seen containsObject: name]) {
				continue;
			}
			NSBundle *b = [NSBundle bundleWithPath: [dir stringByAppendingPathComponent: name]];
			Class c = [b principalClass];
			id plugin = c != Nil ? [[c alloc] init] : nil;
			if ([plugin respondsToSelector: @selector(actionProperty)]
					&& [plugin respondsToSelector: @selector(titleForPerson:identifier:)]
					&& [plugin respondsToSelector: @selector(performActionForPerson:identifier:)]) {
				[plugins addObject: plugin];
				[seen addObject: name];
			}
		}
	}
	return plugins;
}

static NSArray *labels_for(NSString *property)
{
	if ([property isEqualToString: kABPhoneProperty]) {
		return @[kABPhoneMobileLabel, kABPhoneHomeLabel, kABPhoneWorkLabel, kABPhoneMainLabel,
			kABPhoneHomeFAXLabel, kABPhoneWorkFAXLabel, kABPhonePagerLabel, kABOtherLabel];
	}
	if ([property isEqualToString: kABURLsProperty]) {
		return @[kABHomePageLabel, kABHomeLabel, kABWorkLabel, kABOtherLabel];
	}
	if ([property isEqualToString: kABRelatedNamesProperty]) {
		return @[kABSpouseLabel, kABPartnerLabel, kABMotherLabel, kABFatherLabel, kABParentLabel, kABBrotherLabel,
			kABSisterLabel, kABChildLabel, kABFriendLabel, kABAssistantLabel, kABManagerLabel, kABOtherLabel];
	}
	if ([property isEqualToString: kABOtherDatesProperty]) {
		return @[kABAnniversaryLabel, kABOtherLabel];
	}
	return @[kABHomeLabel, kABWorkLabel, kABOtherLabel];
}

/* The lists a card shows, in the order of an index card */
static NSArray *list_properties(void)
{
	return @[kABPhoneProperty, kABEmailProperty, kABURLsProperty, kABOtherDatesProperty, kABRelatedNamesProperty,
		kABInstantMessageProperty, kABSocialProfileProperty, kABAddressProperty];
}

static NSString *text_of_value(NSString *property, id value)
{
	if ([value isKindOfClass: [NSString class]]) {
		return value;
	}
	if ([value isKindOfClass: [NSDate class]]) {
		NSDateFormatter *f = [[NSDateFormatter alloc] init];
		[f setDateStyle: NSDateFormatterLongStyle];
		[f setTimeStyle: NSDateFormatterNoStyle];
		[f setTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
		return [f stringFromDate: value];
	}
	if ([value isKindOfClass: [NSDictionary class]]) {
		if ([property isEqualToString: kABAddressProperty]) {
			return [[[ABAddressBook sharedAddressBook] formattedAddressFromDictionary: value] string];
		}
		if ([property isEqualToString: kABInstantMessageProperty]) {
			NSString *service = value[kABInstantMessageServiceKey];
			return service != nil ? [NSString stringWithFormat: @"%@ (%@)", value[kABInstantMessageUsernameKey] ?: @"",
				service] : value[kABInstantMessageUsernameKey];
		}
		if ([property isEqualToString: kABSocialProfileProperty]) {
			return value[kABSocialProfileURLKey] ?: value[kABSocialProfileUsernameKey];
		}
	}
	return [value description];
}

@implementation ABPersonView
{
	ABPerson *_person;
	BOOL _editing;
	BOOL _laying;
}

@synthesize shouldShowLinkedPeople = _shouldShowLinkedPeople;

- (id)initWithFrame:(NSRect)frame
{
	if ((self = [super initWithFrame: frame]) != nil) {
		[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(bookChanged:)
			name: kABDatabaseChangedExternallyNotification object: nil];
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
}

- (BOOL)isFlipped
{
	return YES;
}

- (void)drawRect:(NSRect)rect
{
	[[NSColor textBackgroundColor] set];
	NSRectFill(rect);
}

- (void)bookChanged:(NSNotification *)note
{
	NSString *uid = [_person uniqueId];
	if (!_editing && uid != nil && [[[note userInfo] objectForKey: kABUpdatedRecords] containsObject: uid]) {
		[self layoutCard];
	}
}

- (ABPerson *)person
{
	return _person;
}

- (void)setPerson:(ABPerson *)person
{
	if (_editing) {
		[self finishEditing];
	}
	_person = person;
	[self layoutCard];
}

- (BOOL)editing
{
	return _editing;
}

- (void)setEditing:(BOOL)editing
{
	if (editing == _editing) {
		return;
	}
	if (!editing) {
		[self finishEditing];
	}
	_editing = editing;
	[self layoutCard];
	if (editing) {
		/* start in the first name, as on a new card */
		for (NSView *v in [self subviews]) {
			if ([v isKindOfClass: [ABPVField class]]) {
				[[self window] makeFirstResponder: v];
				break;
			}
		}
	}
}

- (void)setFrameSize:(NSSize)size
{
	CGFloat width = [self frame].size.width;
	[super setFrameSize: size];
	if (!_laying && fabs(width - size.width) > 0.5) {
		[self layoutCard];
	}
}

#pragma mark Building the card

- (NSTextField *)labelWithText:(NSString *)text font:(NSFont *)font color:(NSColor *)color
{
	NSTextField *t = [[NSTextField alloc] initWithFrame: NSZeroRect];
	[t setStringValue: text ?: @""];
	[t setFont: font];
	[t setTextColor: color];
	[t setBezeled: NO];
	[t setBordered: NO];
	[t setDrawsBackground: NO];
	[t setEditable: NO];
	[t setSelectable: YES];
	return t;
}

- (CGFloat)heightOfText:(NSString *)text font:(NSFont *)font width:(CGFloat)width
{
	NSUInteger lines = MAX((NSUInteger)1, [[text componentsSeparatedByString: @"\n"] count]);
	CGFloat line = ceil([font defaultLineHeightForFont]);
	/* long lines wrap too */
	NSDictionary *attrs = @{ NSFontAttributeName: font };
	for (NSString *l in [text componentsSeparatedByString: @"\n"]) {
		CGFloat w = [l sizeWithAttributes: attrs].width;
		if (w > width && width > 20) {
			lines += (NSUInteger)floor(w / width);
		}
	}
	return lines * line + 2;
}

- (ABPVField *)fieldFor:(NSString *)property index:(NSUInteger)index key:(NSString *)key text:(NSString *)text
	placeholder:(NSString *)placeholder frame:(NSRect)frame
{
	ABPVField *f = [[ABPVField alloc] initWithFrame: frame];
	f.property = property;
	f.index = index;
	f.key = key;
	[f setStringValue: text ?: @""];
	[[f cell] setPlaceholderString: placeholder];
	[f setFont: [NSFont systemFontOfSize: 12]];
	[f setEditable: YES];
	[f setBezeled: YES];
	[f setDelegate: (id)self];
	[f setTarget: self];
	[f setAction: @selector(fieldDone:)];
	[self addSubview: f];
	return f;
}

- (void)layoutCard
{
	_laying = YES;
	for (NSView *v in [[self subviews] copy]) {
		[v removeFromSuperview];
	}
	CGFloat width = MAX([self frame].size.width, 320);
	CGFloat y = PAD;
	if (_person == nil) {
		NSTextField *none = [self labelWithText: ABLocalized(@"No Card Selected") font: [NSFont systemFontOfSize: 13]
			color: [NSColor disabledControlTextColor]];
		[none setAlignment: NSCenterTextAlignment];
		[none setFrame: NSMakeRect(0, 60, width, 20)];
		[self addSubview: none];
		[self setFrameSize: NSMakeSize(width, [self visibleHeight])];
		_laying = NO;
		[self setNeedsDisplay: YES];
		return;
	}
	y = _editing ? [self layoutEditHeaderAt: y width: width] : [self layoutHeaderAt: y width: width];
	y += 12;
	for (NSString *property in list_properties()) {
		y = [self layoutList: property at: y width: width];
	}
	y = [self layoutSingles: y width: width];
	y += PAD;
	[self setFrameSize: NSMakeSize(width, MAX(y, [self visibleHeight]))];
	_laying = NO;
	[self setNeedsDisplay: YES];
}

- (CGFloat)visibleHeight
{
	NSClipView *clip = (NSClipView *)[self superview];
	return [clip isKindOfClass: [NSClipView class]] ? [clip bounds].size.height : [self frame].size.height;
}

- (NSImage *)personImage
{
	NSData *data = [_person imageData];
	NSImage *image = data != nil ? [[NSImage alloc] initWithData: data] : nil;
	if (image == nil) {
		/* a silhouette drawn here, since the framework ships no pictures: a building for a company */
		BOOL company = ([[_person valueForProperty: kABPersonFlags] integerValue] & kABShowAsMask) == kABShowAsCompany;
		image = [[NSImage alloc] initWithSize: NSMakeSize(IMAGE, IMAGE)];
		[image lockFocus];
		[[NSColor colorWithCalibratedWhite: 0.88 alpha: 1] set];
		NSRectFill(NSMakeRect(0, 0, IMAGE, IMAGE));
		[[NSColor colorWithCalibratedWhite: 0.7 alpha: 1] set];
		if (company) {
			NSRect body = NSMakeRect(IMAGE * 0.25, 0, IMAGE * 0.5, IMAGE * 0.8);
			NSRectFill(body);
			NSRectFill(NSMakeRect(IMAGE * 0.1, 0, IMAGE * 0.8, IMAGE * 0.4));
			[[NSColor colorWithCalibratedWhite: 0.88 alpha: 1] set];
			for (int row = 0; row < 4; row++) {
				for (int col = 0; col < 3; col++) {
					NSRectFill(NSMakeRect(NSMinX(body) + IMAGE * (0.06 + col * 0.15), IMAGE * (0.44 + row * 0.09),
						IMAGE * 0.07, IMAGE * 0.05));
				}
			}
			NSRectFill(NSMakeRect(IMAGE * 0.44, 0, IMAGE * 0.12, IMAGE * 0.16));
		} else {
			[[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(IMAGE * 0.32, IMAGE * 0.45, IMAGE * 0.36, IMAGE * 0.36)] fill];
			[[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(IMAGE * 0.15, -IMAGE * 0.25, IMAGE * 0.7, IMAGE * 0.65)] fill];
		}
		[[NSColor colorWithCalibratedWhite: 0.6 alpha: 1] set];
		NSFrameRect(NSMakeRect(0, 0, IMAGE, IMAGE));
		[image unlockFocus];
	}
	return image;
}

- (NSImageView *)addImageViewAt:(CGFloat)y
{
	NSImageView *iv = [[ABPVImageView alloc] initWithFrame: NSMakeRect(PAD, y, IMAGE, IMAGE)];
	[iv setImageScaling: NSImageScaleProportionallyUpOrDown];
	[iv setImage: [self personImage]];
	[iv setEditable: _editing];
	if (_editing) {
		[iv setImageFrameStyle: NSImageFrameGrayBezel];
		[iv setTarget: self];
		[iv setAction: @selector(imageChanged:)];
	}
	[self addSubview: iv];
	return iv;
}

- (CGFloat)layoutHeaderAt:(CGFloat)y width:(CGFloat)width
{
	[self addImageViewAt: y];
	CGFloat x = PAD + IMAGE + 12, w = width - x - PAD;
	BOOL company = ([[_person valueForProperty: kABPersonFlags] integerValue] & kABShowAsMask) == kABShowAsCompany;
	NSMutableArray *parts = [NSMutableArray array];
	for (NSString *p in @[kABTitleProperty, kABFirstNameProperty, kABMiddleNameProperty, kABLastNameProperty,
			kABSuffixProperty]) {
		NSString *s = [_person valueForProperty: p];
		if ([s length] > 0) {
			[parts addObject: s];
		}
	}
	NSString *name = company ? ABPersonDisplayName(_person) : ([parts count] > 0 ? [parts componentsJoinedByString: @" "]
		: ABPersonDisplayName(_person));
	NSFont *big = [NSFont boldSystemFontOfSize: 16];
	CGFloat ty = y + 4;
	NSTextField *n = [self labelWithText: name font: big color: [NSColor controlTextColor]];
	[n setFrame: NSMakeRect(x, ty, w, ceil([big defaultLineHeightForFont]) + 2)];
	[self addSubview: n];
	ty += ceil([big defaultLineHeightForFont]) + 4;
	NSMutableArray *lines = [NSMutableArray array];
	NSString *nick = [_person valueForProperty: kABNicknameProperty];
	if ([nick length] > 0) {
		[lines addObject: [NSString stringWithFormat: @"“%@”", nick]];
	}
	NSString *job = [_person valueForProperty: kABJobTitleProperty], *dept = [_person valueForProperty: kABDepartmentProperty];
	NSString *jobLine = [[@[job ?: @"", dept ?: @""] filteredArrayUsingPredicate:
		[NSPredicate predicateWithFormat: @"length > 0"]] componentsJoinedByString: @", "];
	if ([jobLine length] > 0) {
		[lines addObject: jobLine];
	}
	NSString *org = [_person valueForProperty: kABOrganizationProperty];
	if (!company && [org length] > 0) {
		[lines addObject: org];
	}
	NSFont *small = [NSFont systemFontOfSize: 12];
	for (NSString *line in lines) {
		NSTextField *t = [self labelWithText: line font: small color: [NSColor controlTextColor]];
		[t setFrame: NSMakeRect(x, ty, w, ceil([small defaultLineHeightForFont]) + 2)];
		[self addSubview: t];
		ty += ceil([small defaultLineHeightForFont]) + 2;
	}
	return MAX(y + IMAGE, ty);
}

- (CGFloat)layoutEditHeaderAt:(CGFloat)y width:(CGFloat)width
{
	[self addImageViewAt: y];
	CGFloat x = PAD + IMAGE + 12, w = width - x - PAD, half = floor((w - GAP) / 2);
	CGFloat ty = y;
	[self fieldFor: kABFirstNameProperty index: NSNotFound key: nil text: [_person valueForProperty: kABFirstNameProperty]
		placeholder: ABLocalized(@"First") frame: NSMakeRect(x, ty, half, FIELD_H)];
	[self fieldFor: kABLastNameProperty index: NSNotFound key: nil text: [_person valueForProperty: kABLastNameProperty]
		placeholder: ABLocalized(@"Last") frame: NSMakeRect(x + half + GAP, ty, w - half - GAP, FIELD_H)];
	ty += FIELD_H + 4;
	[self fieldFor: kABJobTitleProperty index: NSNotFound key: nil text: [_person valueForProperty: kABJobTitleProperty]
		placeholder: ABLocalized(@"Job Title") frame: NSMakeRect(x, ty, half, FIELD_H)];
	[self fieldFor: kABDepartmentProperty index: NSNotFound key: nil text: [_person valueForProperty: kABDepartmentProperty]
		placeholder: ABLocalized(@"Department") frame: NSMakeRect(x + half + GAP, ty, w - half - GAP, FIELD_H)];
	ty += FIELD_H + 4;
	[self fieldFor: kABOrganizationProperty index: NSNotFound key: nil text: [_person valueForProperty: kABOrganizationProperty]
		placeholder: ABLocalized(@"Company") frame: NSMakeRect(x, ty, half, FIELD_H)];
	ABPVControl *company = [[ABPVControl alloc] initWithFrame: NSMakeRect(x + half + GAP, ty + 1, w - half - GAP, 19)];
	[company setButtonType: NSSwitchButton];
	[company setTitle: ABLocalized(@"Company")];
	[company setFont: [NSFont systemFontOfSize: 12]];
	[company setState: ([[_person valueForProperty: kABPersonFlags] integerValue] & kABShowAsMask) == kABShowAsCompany
		? NSOnState : NSOffState];
	[company setTarget: self];
	[company setAction: @selector(companyChanged:)];
	[self addSubview: company];
	ty += FIELD_H + 4;
	[self fieldFor: kABNicknameProperty index: NSNotFound key: nil text: [_person valueForProperty: kABNicknameProperty]
		placeholder: ABLocalized(@"Nickname") frame: NSMakeRect(x, ty, half, FIELD_H)];
	ty += FIELD_H;
	return MAX(y + IMAGE, ty);
}

/* The label of a row: in view mode a button that opens the value's menu */
- (void)addLabel:(NSString *)label property:(NSString *)property index:(NSUInteger)index at:(CGFloat)y
{
	NSString *title = ABLocalizedPropertyOrLabel(label);
	if (_editing && index != NSNotFound) {
		ABPVPopUp *pop = [[ABPVPopUp alloc] initWithFrame: NSMakeRect(PAD, y - 1, LABEL_W, FIELD_H + 2) pullsDown: NO];
		pop.property = property;
		pop.index = index;
		[pop setFont: [NSFont systemFontOfSize: 11]];
		NSMutableArray *choices = [labels_for(property) mutableCopy];
		if (label != nil && ![choices containsObject: label]) {
			[choices insertObject: label atIndex: 0];
		}
		for (NSString *l in choices) {
			[pop addItemWithTitle: ABLocalizedPropertyOrLabel(l)];
			[[pop lastItem] setRepresentedObject: l];
		}
		[pop selectItemAtIndex: MAX((NSInteger)0, (NSInteger)[choices indexOfObject: label])];
		[pop setTarget: self];
		[pop setAction: @selector(labelChanged:)];
		[self addSubview: pop];
		return;
	}
	ABPVControl *b = [[ABPVControl alloc] initWithFrame: NSMakeRect(PAD, y, LABEL_W, 17)];
	b.property = property;
	b.index = index;
	[b setBordered: NO];
	[b setButtonType: NSMomentaryChangeButton];
	[b setAlignment: NSRightTextAlignment];
	[b setFont: [NSFont boldSystemFontOfSize: 11]];
	/* against the values, as a label of the column; an attributed title takes no alignment of the button */
	NSMutableParagraphStyle *right = [[NSMutableParagraphStyle alloc] init];
	[right setAlignment: NSRightTextAlignment];
	NSAttributedString *t = [[NSAttributedString alloc] initWithString: title ?: @"" attributes: @{
		NSFontAttributeName: [NSFont boldSystemFontOfSize: 11],
		NSForegroundColorAttributeName: [NSColor disabledControlTextColor],
		NSParagraphStyleAttributeName: right }];
	[b setAttributedTitle: t];
	[b setTarget: self];
	[b setAction: @selector(showValueMenu:)];
	[self addSubview: b];
}

- (CGFloat)layoutList:(NSString *)property at:(CGFloat)y width:(CGFloat)width
{
	ABMultiValue *list = [_person valueForProperty: property];
	CGFloat x = PAD + LABEL_W + GAP, w = width - x - PAD;
	NSFont *font = [NSFont systemFontOfSize: 12];
	BOOL any = [list count] > 0;
	for (NSUInteger i = 0; i < [list count]; i++) {
		id value = [list valueAtIndex: i];
		[self addLabel: [list labelAtIndex: i] property: property index: i at: y];
		if (_editing) {
			y = [self layoutEditValue: value property: property index: i at: y x: x width: w - BUTTON - 4];
		} else {
			NSString *text = text_of_value(property, value);
			CGFloat h = [self heightOfText: text font: font width: w];
			NSTextField *t = [self labelWithText: text font: font color: [NSColor controlTextColor]];
			[t setFrame: NSMakeRect(x, y, w, h)];
			[self addSubview: t];
			y += MAX(h, 17) + ROW_GAP;
		}
	}
	if (_editing) {
		/* a + to add a value of this kind, with the name of the kind */
		NSTextField *kind = [self labelWithText: ABLocalizedPropertyOrLabel(property) font: [NSFont systemFontOfSize: 11]
			color: [NSColor disabledControlTextColor]];
		[kind setAlignment: NSRightTextAlignment];
		[kind setFrame: NSMakeRect(PAD, y + 1, LABEL_W, 16)];
		[self addSubview: kind];
		ABPVControl *add = [self smallButton: @"+" property: property index: NSNotFound
			frame: NSMakeRect(x, y, BUTTON, BUTTON) action: @selector(addValue:)];
		[add setToolTip: [NSString stringWithFormat: ABLocalized(@"Add %@"), ABLocalizedPropertyOrLabel(property)]];
		y += BUTTON + 8;
	} else if (any) {
		y += 6;
	}
	return y;
}

- (ABPVControl *)smallButton:(NSString *)title property:(NSString *)property index:(NSUInteger)index frame:(NSRect)frame
	action:(SEL)action
{
	ABPVControl *b = [[ABPVControl alloc] initWithFrame: frame];
	b.property = property;
	b.index = index;
	[b setTitle: title];
	[b setFont: [NSFont boldSystemFontOfSize: 11]];
	[b setBezelStyle: NSCircularBezelStyle];
	[b setTarget: self];
	[b setAction: action];
	[self addSubview: b];
	return b;
}

- (CGFloat)layoutEditValue:(id)value property:(NSString *)property index:(NSUInteger)i at:(CGFloat)y x:(CGFloat)x width:(CGFloat)w
{
	CGFloat top = y;
	if ([property isEqualToString: kABAddressProperty]) {
		NSDictionary *a = [value isKindOfClass: [NSDictionary class]] ? value : @{};
		CGFloat third = floor((w - 2 * GAP) / 3);
		[self fieldFor: property index: i key: kABAddressStreetKey text: a[kABAddressStreetKey] placeholder: ABLocalized(@"Street")
			frame: NSMakeRect(x, y, w, FIELD_H)];
		y += FIELD_H + 3;
		[self fieldFor: property index: i key: kABAddressCityKey text: a[kABAddressCityKey] placeholder: ABLocalized(@"City")
			frame: NSMakeRect(x, y, third, FIELD_H)];
		[self fieldFor: property index: i key: kABAddressStateKey text: a[kABAddressStateKey] placeholder: ABLocalized(@"State")
			frame: NSMakeRect(x + third + GAP, y, third, FIELD_H)];
		[self fieldFor: property index: i key: kABAddressZIPKey text: a[kABAddressZIPKey] placeholder: @"ZIP"
			frame: NSMakeRect(x + 2 * (third + GAP), y, w - 2 * (third + GAP), FIELD_H)];
		y += FIELD_H + 3;
		[self fieldFor: property index: i key: kABAddressCountryKey text: a[kABAddressCountryKey] placeholder: ABLocalized(@"Country")
			frame: NSMakeRect(x, y, third * 2 + GAP, FIELD_H)];
	} else if ([property isEqualToString: kABInstantMessageProperty]) {
		NSDictionary *d = [value isKindOfClass: [NSDictionary class]] ? value : @{};
		CGFloat pw = 110;
		[self fieldFor: property index: i key: kABInstantMessageUsernameKey text: d[kABInstantMessageUsernameKey]
			placeholder: ABLocalized(@"Name") frame: NSMakeRect(x, y, w - pw - GAP, FIELD_H)];
		ABPVPopUp *service = [[ABPVPopUp alloc] initWithFrame: NSMakeRect(x + w - pw, y - 1, pw, FIELD_H + 2) pullsDown: NO];
		service.property = property;
		service.index = i;
		[service setFont: [NSFont systemFontOfSize: 11]];
		for (NSString *s in @[kABInstantMessageServiceJabber, kABInstantMessageServiceGoogleTalk,
				kABInstantMessageServiceSkype, kABInstantMessageServiceICQ, kABInstantMessageServiceAIM,
				kABInstantMessageServiceMSN, kABInstantMessageServiceYahoo, kABInstantMessageServiceQQ,
				kABInstantMessageServiceGaduGadu, kABInstantMessageServiceFacebook]) {
			[service addItemWithTitle: s];
		}
		if (d[kABInstantMessageServiceKey] != nil) {
			if ([service itemWithTitle: d[kABInstantMessageServiceKey]] == nil) {
				[service addItemWithTitle: d[kABInstantMessageServiceKey]];
			}
			[service selectItemWithTitle: d[kABInstantMessageServiceKey]];
		}
		[service setTarget: self];
		[service setAction: @selector(serviceChanged:)];
		[self addSubview: service];
	} else if ([property isEqualToString: kABSocialProfileProperty]) {
		NSDictionary *d = [value isKindOfClass: [NSDictionary class]] ? value : @{};
		[self fieldFor: property index: i key: kABSocialProfileURLKey text: d[kABSocialProfileURLKey]
			placeholder: @"URL" frame: NSMakeRect(x, y, w, FIELD_H)];
	} else if ([property isEqualToString: kABOtherDatesProperty]) {
		[self fieldFor: property index: i key: nil text: [value isKindOfClass: [NSDate class]] ? text_of_value(property, value) : @""
			placeholder: ABLocalized(@"Date") frame: NSMakeRect(x, y, w, FIELD_H)];
	} else {
		[self fieldFor: property index: i key: nil text: [value isKindOfClass: [NSString class]] ? value : @""
			placeholder: ABLocalizedPropertyOrLabel(property) frame: NSMakeRect(x, y, w, FIELD_H)];
	}
	[self smallButton: @"−" property: property index: i frame: NSMakeRect(x + w + 4, top + 2, BUTTON, BUTTON)
		action: @selector(removeValue:)];
	return y + FIELD_H + 4;
}

- (CGFloat)layoutSingles:(CGFloat)y width:(CGFloat)width
{
	CGFloat x = PAD + LABEL_W + GAP, w = width - x - PAD;
	NSFont *font = [NSFont systemFontOfSize: 12];
	NSDate *birthday = [_person valueForProperty: kABBirthdayProperty];
	NSDateComponents *partial = [_person valueForProperty: kABBirthdayComponentsProperty];
	NSString *bday = birthday != nil ? text_of_value(kABBirthdayProperty, birthday) : nil;
	if (bday == nil && partial != nil) {
		NSDateFormatter *f = [[NSDateFormatter alloc] init];
		[f setDateFormat: @"MMMM d"];
		NSDateComponents *c = [partial copy];
		[c setYear: 2000];
		NSDate *d = [[NSCalendar currentCalendar] dateFromComponents: c];
		bday = d != nil ? [f stringFromDate: d] : nil;
	}
	if (_editing || bday != nil) {
		[self addLabel: kABBirthdayProperty property: kABBirthdayProperty index: NSNotFound at: y + (_editing ? 2 : 0)];
		if (_editing) {
			[self fieldFor: kABBirthdayProperty index: NSNotFound key: nil text: bday placeholder: ABLocalized(@"Birthday")
				frame: NSMakeRect(x, y, MIN(w, 200), FIELD_H)];
			y += FIELD_H + 8;
		} else {
			NSTextField *t = [self labelWithText: bday font: font color: [NSColor controlTextColor]];
			[t setFrame: NSMakeRect(x, y, w, 17)];
			[self addSubview: t];
			y += 17 + 8;
		}
	}
	NSString *note = [_person valueForProperty: kABNoteProperty];
	if (_editing || [note length] > 0) {
		[self addLabel: kABNoteProperty property: kABNoteProperty index: NSNotFound at: y + (_editing ? 2 : 0)];
		if (_editing) {
			ABPVField *f = [self fieldFor: kABNoteProperty index: NSNotFound key: nil text: note placeholder: ABLocalized(@"Note")
				frame: NSMakeRect(x, y, w, 60)];
			[[f cell] setWraps: YES];
			[[f cell] setScrollable: NO];
			y += 60 + 4;
		} else {
			CGFloat h = [self heightOfText: note font: font width: w];
			NSTextField *t = [self labelWithText: note font: font color: [NSColor controlTextColor]];
			[[t cell] setWraps: YES];
			[t setFrame: NSMakeRect(x, y, w, h)];
			[self addSubview: t];
			y += h + 4;
		}
	}
	return y;
}

#pragma mark Changes

- (void)changed
{
	[[NSNotificationCenter defaultCenter] postNotificationName: ABPersonViewDidChangePersonNotification object: self];
}

- (ABMutableMultiValue *)mutableList:(NSString *)property
{
	ABMultiValue *list = [_person valueForProperty: property];
	return list != nil ? [list mutableCopy] : [[ABMutableMultiValue alloc] init];
}

- (void)controlTextDidEndEditing:(NSNotification *)note
{
	if ([[note object] isKindOfClass: [ABPVField class]]) {
		[self commitField: [note object]];
	}
}

- (void)fieldDone:(id)sender
{
	[self commitField: sender];
}

static NSDate *date_from_text(NSString *text)
{
	NSDateFormatter *f = [[NSDateFormatter alloc] init];
	[f setTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
	for (NSNumber *style in @[@(NSDateFormatterLongStyle), @(NSDateFormatterMediumStyle), @(NSDateFormatterShortStyle)]) {
		[f setDateStyle: [style integerValue]];
		[f setTimeStyle: NSDateFormatterNoStyle];
		NSDate *d = [f dateFromString: text];
		if (d != nil) {
			return [d dateByAddingTimeInterval: 12 * 3600];
		}
	}
	[f setDateFormat: @"yyyy-MM-dd"];
	NSDate *d = [f dateFromString: text];
	return d != nil ? [d dateByAddingTimeInterval: 12 * 3600] : nil;
}

- (void)commitField:(ABPVField *)f
{
	if (_person == nil || f.property == nil) {
		return;
	}
	NSString *text = [[f stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	NSString *property = f.property;
	if (f.index == NSNotFound) {
		id old = [_person valueForProperty: property];
		if ([property isEqualToString: kABBirthdayProperty]) {
			NSDate *d = [text length] > 0 ? date_from_text(text) : nil;
			if ([text length] > 0 && d == nil) {
				NSBeep();
				return;
			}
			if (!(d == nil && old == nil) && ![d isEqual: old]) {
				[_person setValue: d forProperty: property];
				[_person removeValueForProperty: kABBirthdayComponentsProperty];
				[self changed];
			}
			return;
		}
		if ([text length] == 0 ? old != nil : ![text isEqual: old]) {
			[_person setValue: [text length] > 0 ? text : nil forProperty: property];
			[self changed];
		}
		return;
	}
	ABMutableMultiValue *list = [self mutableList: property];
	if (f.index >= [list count]) {
		return;
	}
	id old = [list valueAtIndex: f.index], value;
	if (f.key != nil) {
		NSMutableDictionary *d = [old isKindOfClass: [NSDictionary class]] ? [old mutableCopy] : [NSMutableDictionary dictionary];
		if ([text length] > 0) {
			d[f.key] = text;
		} else {
			[d removeObjectForKey: f.key];
		}
		value = d;
	} else if ([property isEqualToString: kABOtherDatesProperty]) {
		value = [text length] > 0 ? date_from_text(text) : nil;
		if (value == nil) {
			return;
		}
	} else {
		value = text;
	}
	if (![value isEqual: old]) {
		[list replaceValueAtIndex: f.index withValue: value];
		[_person setValue: list forProperty: property];
		[self changed];
	}
}

- (void)labelChanged:(ABPVPopUp *)pop
{
	ABMutableMultiValue *list = [self mutableList: pop.property];
	NSString *label = [[pop selectedItem] representedObject];
	if (pop.index < [list count] && label != nil) {
		[list replaceLabelAtIndex: pop.index withLabel: label];
		[_person setValue: list forProperty: pop.property];
		[self changed];
	}
}

- (void)serviceChanged:(ABPVPopUp *)pop
{
	ABMutableMultiValue *list = [self mutableList: pop.property];
	if (pop.index < [list count]) {
		id old = [list valueAtIndex: pop.index];
		NSMutableDictionary *d = [old isKindOfClass: [NSDictionary class]] ? [old mutableCopy] : [NSMutableDictionary dictionary];
		d[kABInstantMessageServiceKey] = [pop titleOfSelectedItem];
		[list replaceValueAtIndex: pop.index withValue: d];
		[_person setValue: list forProperty: pop.property];
		[self changed];
	}
}

- (void)companyChanged:(NSButton *)sender
{
	NSInteger flags = [[_person valueForProperty: kABPersonFlags] integerValue] & ~kABShowAsMask;
	flags |= [sender state] == NSOnState ? kABShowAsCompany : kABShowAsPerson;
	[_person setValue: @(flags) forProperty: kABPersonFlags];
	[self changed];
}

/* Fields of this view that still hold text not taken in */
- (void)commitAll
{
	NSResponder *first = [[self window] firstResponder];
	if ([first isKindOfClass: [NSTextView class]] && [(NSTextView *)first delegate] != nil) {
		id field = (id)[(NSTextView *)first delegate];
		if ([field isKindOfClass: [ABPVField class]] && [field superview] == self) {
			[self commitField: field];
		}
	}
}

- (void)addValue:(ABPVControl *)sender
{
	[self commitAll];
	ABMutableMultiValue *list = [self mutableList: sender.property];
	/* the next label not used yet, as a new row on a paper card would get */
	NSArray *labels = labels_for(sender.property);
	NSString *label = [labels lastObject];
	for (NSString *l in labels) {
		BOOL used = NO;
		for (NSUInteger i = 0; i < [list count]; i++) {
			used = used || [[list labelAtIndex: i] isEqualToString: l];
		}
		if (!used) {
			label = l;
			break;
		}
	}
	id empty = @"";
	if ([sender.property isEqualToString: kABAddressProperty]) {
		NSString *code = [[ABAddressBook sharedAddressBook] defaultCountryCode];
		empty = @{ kABAddressCountryCodeKey: code };
	} else if ([sender.property isEqualToString: kABInstantMessageProperty]) {
		empty = @{ kABInstantMessageServiceKey: kABInstantMessageServiceJabber };
	} else if ([sender.property isEqualToString: kABSocialProfileProperty]) {
		empty = @{};
	} else if ([sender.property isEqualToString: kABOtherDatesProperty]) {
		empty = ABNow();
	}
	[list addValue: empty withLabel: label];
	[_person setValue: list forProperty: sender.property];
	NSUInteger index = [list count] - 1;
	[self layoutCard];
	for (NSView *v in [self subviews]) {
		if ([v isKindOfClass: [ABPVField class]] && [((ABPVField *)v).property isEqualToString: sender.property]
				&& ((ABPVField *)v).index == index) {
			[[self window] makeFirstResponder: v];
			break;
		}
	}
	[self changed];
}

- (void)removeValue:(ABPVControl *)sender
{
	[self commitAll];
	ABMutableMultiValue *list = [self mutableList: sender.property];
	if (sender.index < [list count]) {
		[list removeValueAndLabelAtIndex: sender.index];
		[_person setValue: [list count] > 0 ? list : nil forProperty: sender.property];
		[self layoutCard];
		[self changed];
	}
}

- (void)imageChanged:(NSImageView *)sender
{
	NSImage *image = [sender image];
	NSData *data = nil;
	if (image != nil) {
		NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
		data = [rep representationUsingType: NSPNGFileType properties: @{}];
		if (data == nil) {
			data = [image TIFFRepresentation];
		}
	}
	[_person setImageData: data];
	[self changed];
}

/* Values left empty are taken out when editing ends */
- (void)finishEditing
{
	[self commitAll];
	if (_person == nil) {
		return;
	}
	for (NSString *property in list_properties()) {
		ABMultiValue *list = [_person valueForProperty: property];
		ABMutableMultiValue *kept = [list mutableCopy];
		BOOL dropped = NO;
		for (NSInteger i = (NSInteger)[kept count] - 1; i >= 0; i--) {
			id v = [kept valueAtIndex: i];
			BOOL empty = ([v isKindOfClass: [NSString class]] && [v length] == 0)
				|| ([v isKindOfClass: [NSDictionary class]] && ([v count] == 0
					|| ([v count] == 1 && v[kABAddressCountryCodeKey] != nil)
					|| ([v count] == 1 && v[kABInstantMessageServiceKey] != nil)));
			if (empty) {
				[kept removeValueAndLabelAtIndex: i];
				dropped = YES;
			}
		}
		if (dropped) {
			[_person setValue: [kept count] > 0 ? kept : nil forProperty: property];
		}
	}
}

#pragma mark The menu of a value

- (void)showValueMenu:(ABPVControl *)sender
{
	ABMultiValue *list = sender.index != NSNotFound ? [_person valueForProperty: sender.property] : nil;
	id value = list != nil ? [list valueAtIndex: sender.index] : [_person valueForProperty: sender.property];
	NSString *identifier = list != nil ? [list identifierAtIndex: sender.index] : nil;
	NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
	NSString *property = sender.property;

	if ([property isEqualToString: kABEmailProperty]) {
		NSMenuItem *i = (NSMenuItem *)[menu addItemWithTitle: ABLocalized(@"Send Email") action: @selector(sendEmail:) keyEquivalent: @""];
		[i setRepresentedObject: value];
		[i setTarget: self];
	}
	if ([property isEqualToString: kABPhoneProperty]) {
		NSMenuItem *i = (NSMenuItem *)[menu addItemWithTitle: ABLocalized(@"Large Type") action: @selector(largeType:) keyEquivalent: @""];
		[i setRepresentedObject: value];
		[i setTarget: self];
	}
	if ([property isEqualToString: kABURLsProperty] || [property isEqualToString: kABSocialProfileProperty]) {
		NSString *url = [value isKindOfClass: [NSDictionary class]] ? value[kABSocialProfileURLKey] : value;
		NSMenuItem *i = (NSMenuItem *)[menu addItemWithTitle: ABLocalized(@"Open URL") action: @selector(openURL:) keyEquivalent: @""];
		[i setRepresentedObject: url];
		[i setTarget: self];
	}
	for (id plugin in action_plugins()) {
		if (![[plugin actionProperty] isEqualToString: property]) {
			continue;
		}
		NSString *title = [plugin titleForPerson: _person identifier: identifier];
		if (title == nil) {
			continue;
		}
		NSMenuItem *i = (NSMenuItem *)[menu addItemWithTitle: title action: @selector(runPlugin:) keyEquivalent: @""];
		[i setRepresentedObject: @[plugin, identifier ?: [NSNull null]]];
		[i setTarget: self];
		if ([plugin respondsToSelector: @selector(shouldEnableActionForPerson:identifier:)]
				&& ![plugin shouldEnableActionForPerson: _person identifier: identifier]) {
			[i setEnabled: NO];
		}
	}
	if ([menu numberOfItems] > 0) {
		[menu addItem: [NSMenuItem separatorItem]];
	}
	NSMenuItem *copy = (NSMenuItem *)[menu addItemWithTitle: ABLocalized(@"Copy") action: @selector(copyValue:) keyEquivalent: @""];
	[copy setRepresentedObject: text_of_value(property, value)];
	[copy setTarget: self];
	[menu setAutoenablesItems: NO];
	[NSMenu popUpContextMenu: menu withEvent: [NSApp currentEvent] forView: sender];
}

- (void)largeType:(NSMenuItem *)item
{
	if ([[item representedObject] isKindOfClass: [NSString class]]) {
		show_large_type([item representedObject]);
	}
}

- (void)sendEmail:(NSMenuItem *)item
{
	NSString *address = [[item representedObject] stringByAddingPercentEncodingWithAllowedCharacters:
		[NSCharacterSet URLPathAllowedCharacterSet]];
	[[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: [@"mailto:" stringByAppendingString: address]]];
}

- (void)openURL:(NSMenuItem *)item
{
	NSString *s = [item representedObject];
	if ([s rangeOfString: @"://"].location == NSNotFound) {
		s = [@"http://" stringByAppendingString: s];
	}
	NSURL *url = [NSURL URLWithString: s];
	if (url != nil) {
		[[NSWorkspace sharedWorkspace] openURL: url];
	}
}

- (void)copyValue:(NSMenuItem *)item
{
	NSPasteboard *pb = [NSPasteboard generalPasteboard];
	[pb declareTypes: @[NSStringPboardType] owner: nil];
	[pb setString: [item representedObject] ?: @"" forType: NSStringPboardType];
}

- (void)runPlugin:(NSMenuItem *)item
{
	NSArray *a = [item representedObject];
	id identifier = a[1] == [NSNull null] ? nil : a[1];
	[a[0] performActionForPerson: _person identifier: identifier];
}

@end
