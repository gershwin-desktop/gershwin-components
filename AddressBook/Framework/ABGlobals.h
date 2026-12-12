/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The names of the properties, labels and keys of the address book, and its
 * notifications. A property name is what -valueForProperty: takes.
 */

#ifndef AB_GLOBALS_H
#define AB_GLOBALS_H

#import <Foundation/Foundation.h>

#ifndef AB_EXTERN
#define AB_EXTERN extern
#endif

/* Properties */
AB_EXTERN NSString * const kABAIMInstantProperty;
AB_EXTERN NSString * const kABAddressProperty;
AB_EXTERN NSString * const kABBirthdayComponentsProperty;
AB_EXTERN NSString * const kABBirthdayProperty;
AB_EXTERN NSString * const kABCalendarURIsProperty;
AB_EXTERN NSString * const kABCreationDateProperty;
AB_EXTERN NSString * const kABDepartmentProperty;
AB_EXTERN NSString * const kABEmailProperty;
AB_EXTERN NSString * const kABFirstNamePhoneticProperty;
AB_EXTERN NSString * const kABFirstNameProperty;
AB_EXTERN NSString * const kABGroupNameProperty;
AB_EXTERN NSString * const kABHomePageProperty;
AB_EXTERN NSString * const kABICQInstantProperty;
AB_EXTERN NSString * const kABInstantMessageProperty;
AB_EXTERN NSString * const kABJabberInstantProperty;
AB_EXTERN NSString * const kABJobTitleProperty;
AB_EXTERN NSString * const kABLastNamePhoneticProperty;
AB_EXTERN NSString * const kABLastNameProperty;
AB_EXTERN NSString * const kABMSNInstantProperty;
AB_EXTERN NSString * const kABMaidenNameProperty;
AB_EXTERN NSString * const kABMiddleNamePhoneticProperty;
AB_EXTERN NSString * const kABMiddleNameProperty;
AB_EXTERN NSString * const kABModificationDateProperty;
AB_EXTERN NSString * const kABNicknameProperty;
AB_EXTERN NSString * const kABNoteProperty;
AB_EXTERN NSString * const kABOrganizationProperty;
AB_EXTERN NSString * const kABOtherDateComponentsProperty;
AB_EXTERN NSString * const kABOtherDatesProperty;
AB_EXTERN NSString * const kABPhoneProperty;
AB_EXTERN NSString * const kABRelatedNamesProperty;
AB_EXTERN NSString * const kABSocialProfileProperty;
AB_EXTERN NSString * const kABSuffixProperty;
AB_EXTERN NSString * const kABTitleProperty;
AB_EXTERN NSString * const kABUIDProperty;
AB_EXTERN NSString * const kABURLsProperty;
AB_EXTERN NSString * const kABYahooInstantProperty;

/* Labels of the values in a multi-value */
AB_EXTERN NSString * const kABAIMHomeLabel;
AB_EXTERN NSString * const kABAIMMobileMeLabel;
AB_EXTERN NSString * const kABAIMWorkLabel;
AB_EXTERN NSString * const kABAddressHomeLabel;
AB_EXTERN NSString * const kABAddressWorkLabel;
AB_EXTERN NSString * const kABAnniversaryLabel;
AB_EXTERN NSString * const kABAssistantLabel;
AB_EXTERN NSString * const kABBrotherLabel;
AB_EXTERN NSString * const kABChildLabel;
AB_EXTERN NSString * const kABEmailHomeLabel;
AB_EXTERN NSString * const kABEmailMobileMeLabel;
AB_EXTERN NSString * const kABEmailWorkLabel;
AB_EXTERN NSString * const kABFatherLabel;
AB_EXTERN NSString * const kABFriendLabel;
AB_EXTERN NSString * const kABHomeLabel;
AB_EXTERN NSString * const kABHomePageLabel;
AB_EXTERN NSString * const kABICQHomeLabel;
AB_EXTERN NSString * const kABICQWorkLabel;
AB_EXTERN NSString * const kABJabberHomeLabel;
AB_EXTERN NSString * const kABJabberWorkLabel;
AB_EXTERN NSString * const kABMSNHomeLabel;
AB_EXTERN NSString * const kABMSNWorkLabel;
AB_EXTERN NSString * const kABManagerLabel;
AB_EXTERN NSString * const kABMobileMeLabel;
AB_EXTERN NSString * const kABMotherLabel;
AB_EXTERN NSString * const kABOtherLabel;
AB_EXTERN NSString * const kABParentLabel;
AB_EXTERN NSString * const kABPartnerLabel;
AB_EXTERN NSString * const kABPhoneHomeFAXLabel;
AB_EXTERN NSString * const kABPhoneHomeLabel;
AB_EXTERN NSString * const kABPhoneMainLabel;
AB_EXTERN NSString * const kABPhoneMobileLabel;
AB_EXTERN NSString * const kABPhonePagerLabel;
AB_EXTERN NSString * const kABPhoneWorkFAXLabel;
AB_EXTERN NSString * const kABPhoneWorkLabel;
AB_EXTERN NSString * const kABPhoneiPhoneLabel;
AB_EXTERN NSString * const kABSisterLabel;
AB_EXTERN NSString * const kABSpouseLabel;
AB_EXTERN NSString * const kABWorkLabel;
AB_EXTERN NSString * const kABYahooHomeLabel;
AB_EXTERN NSString * const kABYahooWorkLabel;

/* Keys of the dictionaries of addresses, chat names and social profiles */
AB_EXTERN NSString * const kABAddressCityKey;
AB_EXTERN NSString * const kABAddressCountryCodeKey;
AB_EXTERN NSString * const kABAddressCountryKey;
AB_EXTERN NSString * const kABAddressStateKey;
AB_EXTERN NSString * const kABAddressStreetKey;
AB_EXTERN NSString * const kABAddressZIPKey;
AB_EXTERN NSString * const kABInstantMessageServiceKey;
AB_EXTERN NSString * const kABInstantMessageUsernameKey;
AB_EXTERN NSString * const kABSocialProfileServiceKey;
AB_EXTERN NSString * const kABSocialProfileURLKey;
AB_EXTERN NSString * const kABSocialProfileUserIdentifierKey;
AB_EXTERN NSString * const kABSocialProfileUsernameKey;

/* Record types, flags and notifications */
AB_EXTERN NSString * const kABDatabaseChangedExternallyNotification;
AB_EXTERN NSString * const kABDatabaseChangedNotification;
AB_EXTERN NSString * const kABDeletedRecords;
AB_EXTERN NSString * const kABGroupRecordType;
AB_EXTERN NSString * const kABInsertedRecords;
AB_EXTERN NSString * const kABInstantMessageServiceAIM;
AB_EXTERN NSString * const kABInstantMessageServiceFacebook;
AB_EXTERN NSString * const kABInstantMessageServiceGaduGadu;
AB_EXTERN NSString * const kABInstantMessageServiceGoogleTalk;
AB_EXTERN NSString * const kABInstantMessageServiceICQ;
AB_EXTERN NSString * const kABInstantMessageServiceJabber;
AB_EXTERN NSString * const kABInstantMessageServiceMSN;
AB_EXTERN NSString * const kABInstantMessageServiceQQ;
AB_EXTERN NSString * const kABInstantMessageServiceSkype;
AB_EXTERN NSString * const kABInstantMessageServiceYahoo;
AB_EXTERN NSString * const kABPersonFlags;
AB_EXTERN NSString * const kABPersonRecordType;
AB_EXTERN NSString * const kABSocialProfileServiceFacebook;
AB_EXTERN NSString * const kABSocialProfileServiceFlickr;
AB_EXTERN NSString * const kABSocialProfileServiceLinkedIn;
AB_EXTERN NSString * const kABSocialProfileServiceMySpace;
AB_EXTERN NSString * const kABSocialProfileServiceSinaWeibo;
AB_EXTERN NSString * const kABSocialProfileServiceTencentWeibo;
AB_EXTERN NSString * const kABSocialProfileServiceTwitter;
AB_EXTERN NSString * const kABUpdatedRecords;

/* The picker's notifications and the error domain */
AB_EXTERN NSString * const ABAddressBookErrorDomain;
AB_EXTERN NSString * const ABMultiValueIdentifiersErrorKey;
AB_EXTERN NSString * const ABPeoplePickerDisplayedPropertyDidChangeNotification;
AB_EXTERN NSString * const ABPeoplePickerGroupSelectionDidChangeNotification;
AB_EXTERN NSString * const ABPeoplePickerNameSelectionDidChangeNotification;
AB_EXTERN NSString * const ABPeoplePickerValueSelectionDidChangeNotification;

/* The localized name of a property or a label, for showing it */
AB_EXTERN NSString *ABLocalizedPropertyOrLabel(NSString *propertyOrLabel);

#endif
