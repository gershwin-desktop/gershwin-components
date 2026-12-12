# Address Book

The address book every program of the desktop shares: people and companies
(cards) and groups of them.

## AddressBook.framework

Programs read and change the cards with the classes of the common address
book interface, so code written for it builds here unchanged:
`ABAddressBook` (`sharedAddressBook`, `people`, `groups`, `me`,
`recordForUniqueId:`, `addRecord:`, `removeRecord:`, `save`,
`recordsMatchingSearchElement:`, `formattedAddressFromDictionary:`),
`ABPerson` and `ABGroup` (`valueForProperty:`, `setValue:forProperty:`,
members and subgroups, the address a group mails, vCards in and out, the
picture), `ABMultiValue` / `ABMutableMultiValue` (labelled values with
identifiers and a primary value), `ABSearchElement`, the property, label and
key names (`kABFirstNameProperty`, `kABHomeLabel`, `kABAddressCityKey`...)
and the notifications `kABDatabaseChangedNotification` and
`kABDatabaseChangedExternallyNotification`. Action plug-ins (a command in
the menu of an email address or phone number) follow `ABActionDelegate`.
`ABExtensions.h` adds what the desktop's programs share beyond that: the
name a card goes by, the order the list sorts in, reading and writing files
of several vCards.

The framework is written from the published interface only; its code and
headers are its own.

## Where the cards are

`~/Library/Address Book`:

- `People/*.vcf`: one vCard 3.0 file per card. A vCard put there by hand
  is a card. Values of no vCard field go into `X-AB-PROPERTY` lines, and
  each value of a list keeps its identifier in an `X-AB-ID` parameter;
  other programs ignore both.
- `Groups/*.plist`: one property list per group (name, members, subgroups,
  which address each member is mailed at).
- `AddressBook.plist`: the user's own card and the properties programs
  added.
- `.changed`: rewritten by every save. Address books open in other
  programs see it change (and get a distributed notification), read the
  files again and post `kABDatabaseChangedExternallyNotification`; changes
  they have not saved yet stay.

vCards 2.1, 3.0 and 4.0 are read (quoted-printable, character sets, folded
lines, `itemN.X-ABLabel` labels, `tel:` and `xmpp:` URIs, pictures).

## Building and testing

`gmake` builds the framework, `sudo gmake install` installs it to
`/System/Library/Frameworks`. `gmake check` builds and runs the tests in
`Tests/Model` (lists of values, cards, groups, searches, vCards, saving and
two address books on the same files); each keeps its cards in a folder of
its own (`ADDRESSBOOK_DIR`), never in the user's address book.
