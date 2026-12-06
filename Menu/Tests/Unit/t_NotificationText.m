/* t_NotificationText.m - the markup a notification body may carry becomes
 * plain text.  Headless.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NotificationText.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    PASS_EQUAL([GWNotificationText plainTextFromMarkup:nil], @"", "nil gives an empty string");
    PASS_EQUAL([GWNotificationText plainTextFromMarkup:@"plain"], @"plain", "plain text is untouched");
    PASS_EQUAL([GWNotificationText plainTextFromMarkup:@"a <b>bold</b> <a href=\"x\">link</a>"],
               @"a bold link", "tags are removed");
    PASS_EQUAL([GWNotificationText plainTextFromMarkup:@"Tom &amp; Jerry &lt;3"],
               @"Tom & Jerry <3", "entities come back as characters");
    PASS_EQUAL([GWNotificationText plainTextFromMarkup:@"&amp;lt;"], @"&lt;",
               "an escaped entity is decoded once only");
    PASS_EQUAL([GWNotificationText plainTextFromMarkup:@"one<br/>two"], @"one\ntwo",
               "a line break stays a line break");

    [arp release];
    return 0;
}
