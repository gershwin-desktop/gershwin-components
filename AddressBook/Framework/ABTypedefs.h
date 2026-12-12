/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The value types, search comparisons and person flags of the address book.
 */

#ifndef AB_TYPEDEFS_H
#define AB_TYPEDEFS_H

#import <Foundation/Foundation.h>

/* A property holds one value of a type, or, with the mask set, a list of
 * labelled values of that type (an ABMultiValue). */
#define kABMultiValueMask 0x100

typedef NSInteger ABPropertyType;
enum {
	kABErrorInProperty = 0x0,
	kABStringProperty = 0x1,
	kABIntegerProperty = 0x2,
	kABRealProperty = 0x3,
	kABDateProperty = 0x4,
	kABArrayProperty = 0x5,
	kABDictionaryProperty = 0x6,
	kABDataProperty = 0x7,
	kABDateComponentsProperty = 0x8,
	kABMultiStringProperty = kABMultiValueMask | kABStringProperty,
	kABMultiIntegerProperty = kABMultiValueMask | kABIntegerProperty,
	kABMultiRealProperty = kABMultiValueMask | kABRealProperty,
	kABMultiDateProperty = kABMultiValueMask | kABDateProperty,
	kABMultiArrayProperty = kABMultiValueMask | kABArrayProperty,
	kABMultiDictionaryProperty = kABMultiValueMask | kABDictionaryProperty,
	kABMultiDataProperty = kABMultiValueMask | kABDataProperty,
	kABMultiDateComponentsProperty = kABMultiValueMask | kABDateComponentsProperty
};

typedef NSInteger ABSearchComparison;
enum {
	kABEqual,
	kABNotEqual,
	kABLessThan,
	kABLessThanOrEqual,
	kABGreaterThan,
	kABGreaterThanOrEqual,
	kABEqualCaseInsensitive,
	kABContainsSubString,
	kABContainsSubStringCaseInsensitive,
	kABPrefixMatch,
	kABPrefixMatchCaseInsensitive,
	kABBitsInBitFieldMatch,
	kABDoesNotContainSubString,
	kABDoesNotContainSubStringCaseInsensitive,
	kABNotEqualCaseInsensitive,
	kABSuffixMatch,
	kABSuffixMatchCaseInsensitive,
	kABWithinIntervalAroundToday,
	kABWithinIntervalAroundTodayYearless,
	kABNotWithinIntervalAroundToday,
	kABNotWithinIntervalAroundTodayYearless,
	kABWithinIntervalFromToday,
	kABWithinIntervalFromTodayYearless,
	kABNotWithinIntervalFromToday,
	kABNotWithinIntervalFromTodayYearless
};

typedef NSInteger ABSearchConjunction;
enum {
	kABSearchAnd,
	kABSearchOr
};

/* kABPersonFlags: how a card is shown (as a person or a company) and in
 * which order its names go. */
enum {
	kABShowAsMask = 7,
	kABShowAsPerson = 0,
	kABShowAsCompany = 1,
	kABShowAsResource = 2,
	kABShowAsRoom = 3,

	kABNameOrderingMask = 7 << 3,
	kABDefaultNameOrdering = 0,
	kABFirstNameFirst = 4 << 3,
	kABLastNameFirst = 2 << 3
};

/* Errors in ABAddressBookErrorDomain */
enum {
	ABAddRecordsError = 1001,
	ABRemoveRecordsError = 1002,
	ABPropertyValueValidationError = 1012,
	ABPropertyUnsupportedBySourceError = 1013,
	ABPropertyReadOnlyError = 1014
};

#endif
