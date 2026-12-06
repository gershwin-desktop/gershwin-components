/* t_NotificationShape.m - the _WM_SHAPE_PATH values of a rounded rectangle:
 * version, one figure of four lines and four curves, closed, every point
 * inside the window.  Headless.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NotificationShape.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    NSData *data = [GWNotificationShape roundedRectPathWithRadius:10];
    const int32_t *v = [data bytes];
    NSUInteger count = [data length] / sizeof(int32_t);

    PASS(v[0] == 1, "version 1");
    PASS(v[count - 1] == 3, "the figure is closed");

    /* Walk the commands: 1 move, then lines (1 point) and curves (3). */
    NSUInteger i = 1, moves = 0, lines = 0, curves = 0;
    BOOL inside = YES;
    while (i < count - 1) {
        int32_t command = v[i++];
        NSUInteger points = command == 2 ? 3 : 1;
        if (command == 0) { moves++; } else if (command == 1) { lines++; } else { curves++; }
        for (NSUInteger p = 0; p < points; p++, i += 4) {
            /* Evaluated at a 100 x 50 window: x = fx * 100 + ox, y = fy * 50 + oy. */
            double x = v[i] / 65536.0 * 100 + v[i + 1] / 65536.0;
            double y = v[i + 2] / 65536.0 * 50 + v[i + 3] / 65536.0;
            inside = inside && x >= -0.001 && x <= 100.001 && y >= -0.001 && y <= 50.001;
        }
    }
    PASS(moves == 1 && lines == 4 && curves == 4, "one move, four lines and four curves");
    PASS(i == count - 1, "no command is cut short");
    PASS(inside, "every point lies inside the window");

    [arp release];
    return 0;
}
