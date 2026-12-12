/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AddressBook/ABGlobals.h>

/* Properties */
NSString * const kABAIMInstantProperty = @"AIMInstant";
NSString * const kABAddressProperty = @"Address";
NSString * const kABBirthdayComponentsProperty = @"BirthdayComponents";
NSString * const kABBirthdayProperty = @"Birthday";
NSString * const kABCalendarURIsProperty = @"CalendarURIs";
NSString * const kABCreationDateProperty = @"CreationDate";
NSString * const kABDepartmentProperty = @"Department";
NSString * const kABEmailProperty = @"Email";
NSString * const kABFirstNamePhoneticProperty = @"FirstNamePhonetic";
NSString * const kABFirstNameProperty = @"FirstName";
NSString * const kABGroupNameProperty = @"GroupName";
NSString * const kABHomePageProperty = @"HomePage";
NSString * const kABICQInstantProperty = @"ICQInstant";
NSString * const kABInstantMessageProperty = @"InstantMessage";
NSString * const kABJabberInstantProperty = @"JabberInstant";
NSString * const kABJobTitleProperty = @"JobTitle";
NSString * const kABLastNamePhoneticProperty = @"LastNamePhonetic";
NSString * const kABLastNameProperty = @"LastName";
NSString * const kABMSNInstantProperty = @"MSNInstant";
NSString * const kABMaidenNameProperty = @"MaidenName";
NSString * const kABMiddleNamePhoneticProperty = @"MiddleNamePhonetic";
NSString * const kABMiddleNameProperty = @"MiddleName";
NSString * const kABModificationDateProperty = @"ModificationDate";
NSString * const kABNicknameProperty = @"Nickname";
NSString * const kABNoteProperty = @"Note";
NSString * const kABOrganizationProperty = @"Organization";
NSString * const kABOtherDateComponentsProperty = @"OtherDateComponents";
NSString * const kABOtherDatesProperty = @"OtherDates";
NSString * const kABPhoneProperty = @"Phone";
NSString * const kABRelatedNamesProperty = @"RelatedNames";
NSString * const kABSocialProfileProperty = @"SocialProfile";
NSString * const kABSuffixProperty = @"Suffix";
NSString * const kABTitleProperty = @"Title";
NSString * const kABUIDProperty = @"UID";
NSString * const kABURLsProperty = @"URLs";
NSString * const kABYahooInstantProperty = @"YahooInstant";

/* Labels of the values in a multi-value */
NSString * const kABAIMHomeLabel = @"home";
NSString * const kABAIMMobileMeLabel = @"MobileMe";
NSString * const kABAIMWorkLabel = @"work";
NSString * const kABAddressHomeLabel = @"home";
NSString * const kABAddressWorkLabel = @"work";
NSString * const kABAnniversaryLabel = @"anniversary";
NSString * const kABAssistantLabel = @"assistant";
NSString * const kABBrotherLabel = @"brother";
NSString * const kABChildLabel = @"child";
NSString * const kABEmailHomeLabel = @"home";
NSString * const kABEmailMobileMeLabel = @"MobileMe";
NSString * const kABEmailWorkLabel = @"work";
NSString * const kABFatherLabel = @"father";
NSString * const kABFriendLabel = @"friend";
NSString * const kABHomeLabel = @"home";
NSString * const kABHomePageLabel = @"home page";
NSString * const kABICQHomeLabel = @"home";
NSString * const kABICQWorkLabel = @"work";
NSString * const kABJabberHomeLabel = @"home";
NSString * const kABJabberWorkLabel = @"work";
NSString * const kABMSNHomeLabel = @"home";
NSString * const kABMSNWorkLabel = @"work";
NSString * const kABManagerLabel = @"manager";
NSString * const kABMobileMeLabel = @"MobileMe";
NSString * const kABMotherLabel = @"mother";
NSString * const kABOtherLabel = @"other";
NSString * const kABParentLabel = @"parent";
NSString * const kABPartnerLabel = @"partner";
NSString * const kABPhoneHomeFAXLabel = @"home fax";
NSString * const kABPhoneHomeLabel = @"home";
NSString * const kABPhoneMainLabel = @"main";
NSString * const kABPhoneMobileLabel = @"mobile";
NSString * const kABPhonePagerLabel = @"pager";
NSString * const kABPhoneWorkFAXLabel = @"work fax";
NSString * const kABPhoneWorkLabel = @"work";
NSString * const kABPhoneiPhoneLabel = @"iPhone";
NSString * const kABSisterLabel = @"sister";
NSString * const kABSpouseLabel = @"spouse";
NSString * const kABWorkLabel = @"work";
NSString * const kABYahooHomeLabel = @"home";
NSString * const kABYahooWorkLabel = @"work";

/* Keys of the dictionaries of addresses, chat names and social profiles */
NSString * const kABAddressCityKey = @"City";
NSString * const kABAddressCountryCodeKey = @"CountryCode";
NSString * const kABAddressCountryKey = @"Country";
NSString * const kABAddressStateKey = @"State";
NSString * const kABAddressStreetKey = @"Street";
NSString * const kABAddressZIPKey = @"ZIP";
NSString * const kABInstantMessageServiceKey = @"Service";
NSString * const kABInstantMessageUsernameKey = @"Username";
NSString * const kABSocialProfileServiceKey = @"Service";
NSString * const kABSocialProfileURLKey = @"URL";
NSString * const kABSocialProfileUserIdentifierKey = @"UserIdentifier";
NSString * const kABSocialProfileUsernameKey = @"Username";

/* Record types, flags and notifications */
NSString * const kABDatabaseChangedExternallyNotification = @"ABDatabaseChangedExternallyNotification";
NSString * const kABDatabaseChangedNotification = @"ABDatabaseChangedNotification";
NSString * const kABDeletedRecords = @"ABDeletedRecords";
NSString * const kABGroupRecordType = @"ABGroup";
NSString * const kABInsertedRecords = @"ABInsertedRecords";
NSString * const kABInstantMessageServiceAIM = @"AIM";
NSString * const kABInstantMessageServiceFacebook = @"Facebook";
NSString * const kABInstantMessageServiceGaduGadu = @"GaduGadu";
NSString * const kABInstantMessageServiceGoogleTalk = @"GoogleTalk";
NSString * const kABInstantMessageServiceICQ = @"ICQ";
NSString * const kABInstantMessageServiceJabber = @"Jabber";
NSString * const kABInstantMessageServiceMSN = @"MSN";
NSString * const kABInstantMessageServiceQQ = @"QQ";
NSString * const kABInstantMessageServiceSkype = @"Skype";
NSString * const kABInstantMessageServiceYahoo = @"Yahoo";
NSString * const kABPersonFlags = @"ABPersonFlags";
NSString * const kABPersonRecordType = @"ABPerson";
NSString * const kABSocialProfileServiceFacebook = @"facebook";
NSString * const kABSocialProfileServiceFlickr = @"flickr";
NSString * const kABSocialProfileServiceLinkedIn = @"linkedin";
NSString * const kABSocialProfileServiceMySpace = @"myspace";
NSString * const kABSocialProfileServiceSinaWeibo = @"sinaweibo";
NSString * const kABSocialProfileServiceTencentWeibo = @"tencentweibo";
NSString * const kABSocialProfileServiceTwitter = @"twitter";
NSString * const kABUpdatedRecords = @"ABUpdatedRecords";

/* The picker's notifications and the error domain */
NSString * const ABAddressBookErrorDomain = @"ABAddressBookErrorDomain";
NSString * const ABMultiValueIdentifiersErrorKey = @"ABMultiValueIdentifiersErrorKey";
NSString * const ABPeoplePickerDisplayedPropertyDidChangeNotification = @"ABPeoplePickerDisplayedPropertyDidChangeNotification";
NSString * const ABPeoplePickerGroupSelectionDidChangeNotification = @"ABPeoplePickerGroupSelectionDidChangeNotification";
NSString * const ABPeoplePickerNameSelectionDidChangeNotification = @"ABPeoplePickerNameSelectionDidChangeNotification";
NSString * const ABPeoplePickerValueSelectionDidChangeNotification = @"ABPeoplePickerValueSelectionDidChangeNotification";/* Titles for properties and labels; anything not in the table is shown as is */
NSString *ABLocalizedPropertyOrLabel(NSString *propertyOrLabel)
{
	static NSDictionary *titles;
	if (titles == nil) {
		titles = @{
			kABFirstNameProperty: @"First", kABLastNameProperty: @"Last", kABMiddleNameProperty: @"Middle",
			kABFirstNamePhoneticProperty: @"Phonetic First", kABLastNamePhoneticProperty: @"Phonetic Last",
			kABMiddleNamePhoneticProperty: @"Phonetic Middle", kABNicknameProperty: @"Nickname",
			kABMaidenNameProperty: @"Maiden Name", kABTitleProperty: @"Title", kABSuffixProperty: @"Suffix",
			kABOrganizationProperty: @"Company", kABDepartmentProperty: @"Department", kABJobTitleProperty: @"Job Title",
			kABBirthdayProperty: @"Birthday", kABBirthdayComponentsProperty: @"Birthday",
			kABEmailProperty: @"Email", kABPhoneProperty: @"Phone", kABAddressProperty: @"Address",
			kABURLsProperty: @"URL", kABHomePageProperty: @"Home Page", kABNoteProperty: @"Note",
			kABInstantMessageProperty: @"Instant Message", kABAIMInstantProperty: @"AIM",
			kABJabberInstantProperty: @"Jabber", kABMSNInstantProperty: @"MSN", kABYahooInstantProperty: @"Yahoo",
			kABICQInstantProperty: @"ICQ", kABSocialProfileProperty: @"Profile", kABRelatedNamesProperty: @"Related Name",
			kABOtherDatesProperty: @"Date", kABOtherDateComponentsProperty: @"Date", kABCalendarURIsProperty: @"Calendar",
			kABGroupNameProperty: @"Group Name", kABCreationDateProperty: @"Created", kABModificationDateProperty: @"Modified",
			kABAddressStreetKey: @"Street", kABAddressCityKey: @"City", kABAddressStateKey: @"State",
			kABAddressZIPKey: @"ZIP", kABAddressCountryKey: @"Country", kABAddressCountryCodeKey: @"Country Code",
			kABPhoneiPhoneLabel: @"iPhone", kABMobileMeLabel: @"MobileMe", kABHomePageLabel: @"home page"
		};
	}
	if (propertyOrLabel == nil) {
		return nil;
	}
	NSString *title = titles[propertyOrLabel];
	return title != nil ? title : propertyOrLabel;
}
