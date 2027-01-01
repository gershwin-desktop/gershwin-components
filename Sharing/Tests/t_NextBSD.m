/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* NextBSD keeps the computer name in configd preferences, so the helper must
 * read it through "scutil --get" and tell "not set" apart from a failure;
 * reading a failure as a name would put an error text into the pane. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "nextbsd.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char name[64];

    PASS(nextbsd_is_sysname("NextBSD"), "NextBSD names the computer through scutil");
    PASS(!nextbsd_is_sysname("FreeBSD"), "FreeBSD keeps its rc.conf path");
    PASS(!nextbsd_is_sysname("Linux"), "Linux keeps its /etc/hostname path");
    PASS(!nextbsd_is_sysname("OpenBSD"), "OpenBSD keeps its /etc/myname path");
    PASS(!nextbsd_is_sysname("nextbsd"), "the sysname match is exact");

    strcpy(name, "stale");
    PASS(computer_name_parse_scutil_get("ComputerName", "pi500\n", 0, name, sizeof(name)) == COMPUTER_NAME_SET
         && strcmp(name, "pi500") == 0,
         "a set name is returned without its newline");
    /* The name as text in a sentence. Each test file keeps at least one
     * string object longer than eight characters (shorter ones live in the
     * pointer itself): in a file without one, clang's runtime setup refers
     * to a constant string section that the GNU linker cannot resolve, and
     * the tool does not link. */
    PASS_EQUAL(([NSString stringWithFormat:@"Computer name: %s", name]), @"Computer name: pi500",
               "the name reads as text");

    strcpy(name, "stale");
    PASS(computer_name_parse_scutil_get("ComputerName", "ComputerName: not set\n", 1, name, sizeof(name)) == COMPUTER_NAME_NOT_SET
         && name[0] == '\0',
         "\"not set\" with a failing status means no name was chosen");

    PASS(computer_name_parse_scutil_get("ComputerName", "HostName: not set\n", 1, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "\"not set\" for another key is an error");

    PASS(computer_name_parse_scutil_get("ComputerName", "SCPreferencesCreate() failed\n", 1, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "any other failure is an error");

    PASS(computer_name_parse_scutil_get("ComputerName", "ComputerName: not set\n", 0, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "\"not set\" with a success status is not trusted");

    PASS(computer_name_parse_scutil_get("ComputerName", "\n", 0, name, sizeof(name)) == COMPUTER_NAME_ERROR,
         "an empty name on success is an error");

    PASS(computer_name_parse_scutil_get("ComputerName", "a very long computer name\n", 0, name, 8) == COMPUTER_NAME_ERROR,
         "a name that does not fit is an error, not truncated");

    /* NextBSD's mDNSResponder skips a file without a Name. */
    char plist[2048];
    PASS(nextbsd_service_plist("My PC", "_sftp-ssh._tcp", 22, plist, sizeof(plist)) == 0
         && strstr(plist, "<key>Name</key>\n\t<string>My PC</string>") != NULL
         && strstr(plist, "<key>Type</key>\n\t<string>_sftp-ssh._tcp</string>") != NULL
         && strstr(plist, "<key>Port</key>\n\t<integer>22</integer>") != NULL,
         "a service file carries Name, Type and Port, the port as an integer");

    PASS(nextbsd_service_plist("A&B <C>", "_sftp-ssh._tcp", 22, plist, sizeof(plist)) == 0
         && strstr(plist, "<string>A&amp;B &lt;C&gt;</string>") != NULL,
         "text is escaped for XML");

    PASS(nextbsd_service_plist("", "_sftp-ssh._tcp", 22, plist, sizeof(plist)) != 0,
         "an empty name is refused");

    PASS(nextbsd_service_plist("pc", "_sftp-ssh._tcp", 0, plist, sizeof(plist)) != 0
         && nextbsd_service_plist("pc", "_sftp-ssh._tcp", 65536, plist, sizeof(plist)) != 0,
         "a port outside 1-65535 is refused");

    PASS(nextbsd_service_plist("pc", "_sftp-ssh._tcp", 22, plist, 64) != 0,
         "a file that does not fit is refused, not truncated");

    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [[NSProcessInfo processInfo] globallyUniqueString]];
    const char *d = [[dir stringByAppendingPathComponent: @"Services"] fileSystemRepresentation];
    [[NSFileManager defaultManager] createDirectoryAtPath: dir
        withIntermediateDirectories: YES attributes: nil error: NULL];
    NSString *file = [dir stringByAppendingPathComponent:
      @"Services/io.github.gershwin-desktop.sharing.web.plist"];

    PASS(nextbsd_publish(d, "web", "old", "_http._tcp", 80) == 0
         && [[NSString stringWithContentsOfFile: file] rangeOfString: @"<string>old</string>"].length > 0,
         "publishing writes the service's file, creating the directory");
    PASS(nextbsd_is_published(d, "web") && !nextbsd_is_published(d, "smb"),
         "only the written service is published");

    NSNumber *inode = [[[NSFileManager defaultManager] fileAttributesAtPath: file traverseLink: NO]
      objectForKey: NSFileSystemFileNumber];
    PASS(nextbsd_publish(d, "web", "old", "_http._tcp", 80) == 0
         && [inode isEqual: [[[NSFileManager defaultManager] fileAttributesAtPath: file traverseLink: NO]
              objectForKey: NSFileSystemFileNumber]],
         "an unchanged announcement is not written again");

    PASS(nextbsd_publish(d, "web", "new", "_http._tcp", 80) == 0
         && [[NSString stringWithContentsOfFile: file] rangeOfString: @"<string>new</string>"].length > 0,
         "a rename rewrites the file");

    PASS(nextbsd_unpublish(d, "web") == 0 && !nextbsd_is_published(d, "web")
         && nextbsd_unpublish(d, "web") == 0,
         "unpublishing removes the file, and is fine when there is none");
    [[NSFileManager defaultManager] removeFileAtPath: dir handler: nil];

    PASS(nextbsd_publication("ssh") == PUBLICATION_BY_SSHD
         && nextbsd_publication("sftp") == PUBLICATION_RENAME_ONLY
         && nextbsd_publication("vnc") == PUBLICATION_FOLLOWS_SERVICE,
         "sshd announces SSH, the SFTP file is its own switch, the rest follow their daemon");

    [pool release];
    return 0;
}
