# Mail

Mail reads and sends your mail. It shows your mailboxes beside the messages
of the selected mailbox, in sortable columns over the selected message (or,
in the widescreen layout of the View menu, all three side by side), and
works with any IMAP and SMTP account.

## What it does

- **Accounts**: any IMAP account. The servers are filled in from the address
  (Gmail, iCloud, Fastmail, Yahoo, Outlook.com). For any other domain Mail
  looks them up: the domain's own configuration file (`autoconfig.<domain>`
  and `.well-known`, HTTPS only), the Thunderbird provider database, the
  domain's service records (RFC 6186), and who receives its mail (MX, so a
  domain of one's own at Google, Microsoft 365, Fastmail or iCloud gets
  their servers). Only the domain is sent, never the address; `imap.` and
  `smtp.` on the domain are left when nothing is found. Sign In checks the
  servers before saving. Sign in with a
  password (or app password), or with OAuth for Google and Microsoft (see
  Gmail and OAuth below). Several accounts get an All Inboxes mailbox.
- **Reading**: mailboxes with unread counts, conversations (one row each, all
  their messages in the message pane), quote levels in color, attachments to
  preview, save (one by one or all with File > Save Attachments) or drag out,
  smart mailboxes (Unread, Flagged, Follow Up, the Outbox, saved searches, and
  your own: Mailbox > New Smart Mailbox takes a name and the conditions the
  messages meet), any mailbox as an account's Drafts, Sent, Junk,
  Trash or Archive (Mailbox > Use This Mailbox For),
  search with `from:`, `to:`, `subject:`, `has:attachment`, `is:unread`,
  `before:` and `after:` (a scope bar narrows it to all mailboxes or one, and
  to the sender, recipients or subject; the words found are marked in the
  message), the classic or widescreen layout,
  the mailbox list to hide (View > Hide Mailboxes), columns to choose in
  View > Columns (Priority among them: an exclamation mark for high, an
  arrow for low), all headers or the raw source, another text encoding for
  mail that names the wrong one (View > Text Encoding), Unsubscribe, Mute
  Conversation and Block Sender. A message in Junk says so in a bar over
  its text, with Not Junk to move it back to the Inbox. Space reads on, a page at a time and then
  the next message (Shift-Space goes back). Format > Bigger and Smaller
  size the text of messages. A right click on an address in a message's
  header writes to it or copies it. The list marks messages you replied to
  or forwarded (the `$Forwarded` keyword, which other mail programs read
  too). A message opened in its own
  window has its own toolbar.
- **HTML mail** is shown as text for now, keeping its headings, bold and
  italic words, links, quotations, numbered lists and the columns of its
  tables; an HTML view will follow once the desktop has a web view.
- **Writing**: rich text (fonts, colors, lists, links, alignment), quoted
  text in the colors of its depth as you write, spelling as you type (the
  system spell checker), addresses completed from the desktop's address
  book and from your mail (Message > Add Sender to Address Book makes a card
  of the sender; Window > Address Panel, also the Address button of a
  message being written, shows its groups and people to add to To, Cc or
  Bcc or to write to; Window > Previous
  Recipients lists everyone you wrote to, adds them to the To, Cc or Bcc of
  the message being written and takes people off the list),
  attachments, Undo Send, Send Later, Remind Me If No Reply, Paste As
  Quotation, the files of the message replied to (Edit > Attachments > Include
  Original Attachments in Reply), Forward as Attachment, Redirect, Send Again
  for a sent message, Bcc and Reply-To addresses (View > Bcc Address Field and
  Reply-To Address Field; a field in use always shows, and Sent keeps the Bcc
  of what you sent), a priority (View > Priority Field; a message's own shows
  in its header), signatures to choose beside From (each account's own, and
  those of Preferences > Signatures, above or under the quoted text), and an
  Outbox on disk, so mail written offline is sent when it can be. Drafts are
  saved on the server.
- **Organizing**: Archive, Delete, Flag, Junk, Move (and Move Again), Snooze,
  Undo, Remove Attachments (the files deleted from the server, a note left
  in their place), colors for messages (Message > Color, kept on this
  computer), rules for new mail that move, copy, mark, flag, color it or play a sound
  when any or all of their conditions are met (a field that contains, does not
  contain, begins with, ends with or is a text; also as a Sieve script on the
  server, without the colors and sounds; Message > Make Rule from Sender starts
  one for the chosen message's sender), folders and Gmail labels,
  Erase Deleted Items and Erase Junk Mail, Mailbox > Rebuild to read a
  mailbox from the server again, mbox files to import (File > Import
  Mailboxes) and export (Mailbox > Export Mailbox), and messages dragged onto
  a mailbox, or out of Mail as .eml files (onto the desktop, or into a
  message as attachments).
- **Staying in sync**: new mail is pushed to the Inbox (IMAP IDLE), the other
  folders are checked every 2 minutes; with CONDSTORE only changes are fetched.
- **On the desktop**: the unread count of the Inboxes (or of all mailboxes,
  Preferences > General) is a badge on Mail's icon in the dock, new mail shows as a notification while Mail is in the
  background, `mailto:` links open a new message, and Services > Mail >
  Send Selection or Send File starts one from text or files in any
  application.
- **When something is wrong**: Window > Activity shows what each account is
  doing, and Window > Connection Doctor checks that every account's servers
  can be reached and take its sign-in.

Passwords and OAuth tokens are kept in `~/Library/Mail/Accounts.plist`
(mode 600). The index is `~/Library/Mail/Index.sqlite`, the messages are
Maildir files next to it.

## Gmail

Google never accepts your Google password from a mail application. Mail
offers two ways in, and the account panel picks the one this copy can use:

- **App password** (needs 2-Step Verification on the Google account): with a
  Gmail address and Password chosen, the panel shows *Create App
  Password...*, which opens Google's app password page. Enter the 16 letters
  Google shows as the password; the spaces Google puts between them do not
  matter. If Google refuses the password, the panel says what to do instead
  of the server's answer.
- **Google sign-in** (OAuth, works with or without 2-Step Verification):
  when this copy of Mail has a Google client ID (built in or set as below),
  a Gmail address chooses Google, and Sign In opens Google's page in the
  browser.

A Google account without 2-Step Verification can only use Google sign-in.

## OAuth

Google and Microsoft give mail access only to applications registered with
them. A distribution that registered its own clients builds them in:

```sh
gmake MAIL_GOOGLE_CLIENT_ID=<id> MAIL_GOOGLE_CLIENT_SECRET=<secret> \
    MAIL_MICROSOFT_CLIENT_ID=<id>
```

Otherwise, or to use other clients, set client IDs you register yourself
(a user default wins over a built-in one):

- **Google**: in the Google Cloud console create a project, enable the Gmail
  API, set up the consent screen and create an OAuth client of type
  *Desktop app*. Then:

  ```sh
  defaults write io.github.gershwin-desktop.Mail MailGoogleClientID <id>
  defaults write io.github.gershwin-desktop.Mail MailGoogleClientSecret <secret>
  ```

- **Microsoft**: in Microsoft Entra (App registrations) register an
  application for personal and organizational accounts, allow public client
  flows and add the delegated permissions `IMAP.AccessAsUser.All`,
  `SMTP.Send` and `offline_access`. Then
  `defaults write io.github.gershwin-desktop.Mail MailMicrosoftClientID <id>`.

## Preferences and defaults

Mail > Preferences has seven panes: General (how often every folder is
checked, the sound new mail plays, what the dock icon counts, the folder
attachments are saved to first, whether new mail shows on the desktop, how far
back a mailbox is first fetched), Accounts, Rules, Fonts & Colors (the sizes
of the list's and the message's text, a fixed-width font, colored quotes),
Viewing (the layout, conversations, unread messages in bold, plain text, Smart
Addresses: names only in a message's header, the address when you point at
one), Composing (rich or plain text, the Undo Send delay, spelling as you
type, a Bcc to yourself, quoting the message replied to, replying in its
format) and Signatures (named signatures, above or under the quoted text; a
message starts with the one last chosen for its account). Every choice applies
at once. Window > Activity shows what each account is doing, when it last
checked and what went wrong; the round button at the end of an account's bar
stops its checking. Mailbox > Subscriptions lists every mailbox on the server
with a check box for those subscribed to; when the server keeps subscriptions,
the sidebar shows only those (and the Inbox, Sent, Drafts, Junk, Trash and
Archive) until "Show only subscribed mailboxes" is turned off. Mailboxes made,
renamed or deleted in Mail are subscribed or unsubscribed with them. Plain text goes out wrapped at 72 columns as format=flowed,
which readers join again into paragraphs.

Mail's defaults are in the domain `io.github.gershwin-desktop.Mail`:
`MailLayout` (`classic` or `widescreen`), `MailSortKey` and
`MailSortAscending` (the list's order), `MailShowAllHeaders` (View > All
Headers), `MailListFontSize` (12), `MailMessageFontSize` (13),
`MailFixedWidthText`, `MailColorQuotes` (on), `MailSmartAddresses` (on), `MailHiddenColumns` (the
columns View > Columns turned off; To, Mailbox and Size at first),
`MailShowPriorityColumn` (off),
`MailCheckInterval` (seconds,
120), `MailNewMailSound` (a sound's name from a `Library/Sounds` folder,
`Glass`; empty for none), `MailNotifyNewMail` (a notification on the
desktop for new mail while Mail is not in front, on), `MailSyncDays` (30), `MailConversations`,
`MailComposeRich`, `MailUndoSendDelay` (5 seconds; 0 sends at once),
`MailPreferPlainText`, `MailCheckSpelling`, `MailBccMyself`,
`MailQuoteOriginal` (on), `MailShowReplyTo`, `MailShowBcc`, `MailSignatureAboveQuote` (on), `MailGoogleClientID`, `MailGoogleClientSecret`, `MailMicrosoftClientID`,
`MailDebug` (logs the IMAP and SMTP conversation, passwords left out; also
`MAILAPP_DEBUG=1` in the environment). `MAILAPP_SUPPORT_DIR` puts the
account settings, index and messages in another directory (for tests).

## How it is built

Each account has a serial dispatch queue that owns one IMAP connection; the
results reach the main thread through the run loop. Changes are written to
the index first, so the window shows them before the server hears of them.

- `Sources/MailTLS.c` is a libetpan stream driver on OpenSSL (LibreSSL on
  OpenBSD): TLS 1.2 or later, the certificate checked against the system's
  CA bundle and the host name, sessions kept per server.
- `Sources/MailSpell.m` uses the system spell checker.
- `ThirdParty/libetpan` is the part of libetpan Mail uses (IMAP, SMTP, IMF,
  MIME and the stream layer), built into the application so no system needs
  libetpan installed. It is libetpan 2.0.1 at commit
  `404efbd1981d99b2480163997c728262391d94da`, BSD licensed (`COPYRIGHT`),
  unchanged except that the headers are gathered in `include/libetpan` and
  `config/config.h` and `include/libetpan/libetpan-config.h` are written
  for this build (no SASL, no TLS of libetpan's own: `MailTLS.c` provides it).

The build needs only what the desktop already installs: OpenSSL, SQLite,
libxml2, zlib and libdispatch (and libiconv on OpenBSD).

## Origin

Mail is adopted from [Mail2](https://github.com/anurodhp/mail2) by Anurodh
Pokharel (MIT, see `LICENSE`), at commit
`d832d61cebd3db9c63f8335093301c04e3a19017`. The icons are from Lucide (ISC,
`Resources/Icons/LICENSE-lucide`).
