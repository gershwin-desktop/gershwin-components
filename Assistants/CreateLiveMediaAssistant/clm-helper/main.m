#import <Foundation/Foundation.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>
#import "GSDiskUtilities.h"

/* Unmounts the mount points the assistant found for the disk; it has
   already told the workspace, so the volumes do not count as pulled. */
static int helperUmount(int count, const char *paths[])
{
    int status = 0;
    for (int i = 0; i < count; i++) {
        if (paths[i][0] != '/') {
            fprintf(stderr, "unmount: not a mount point: %s\n", paths[i]);
            status = 1;
            continue;
        }
        NSTask *um = [[NSTask alloc] init];
        [um setLaunchPath:GSUmountToolPath];
        [um setArguments:@[[NSString stringWithUTF8String:paths[i]]]];
        @try {
            [um launch];
            [um waitUntilExit];
            if ([um terminationStatus] != 0) {
                status = 1;
            }
        } @catch (NSException *e) {
            fprintf(stderr, "umount %s failed: %s\n", paths[i], [[e reason] UTF8String]);
            status = 1;
        }
    }
    return status;
}

static int helperWrite(NSString *device)
{
    const char *path = [device UTF8String];
    int fd = open(path, O_WRONLY | O_SYNC);
    if (fd < 0) {
        fprintf(stderr, "open %s: %s\n", path, strerror(errno));
        return 1;
    }

    char buf[65536];
    ssize_t n;
    while ((n = read(STDIN_FILENO, buf, sizeof(buf))) > 0) {
        const char *ptr = buf;
        ssize_t remaining = n;
        while (remaining > 0) {
            ssize_t written = write(fd, ptr, remaining);
            if (written < 0) {
                if (errno == EINTR) continue;
                fprintf(stderr, "write %s: %s\n", path, strerror(errno));
                close(fd);
                return 1;
            }
            ptr += written;
            remaining -= written;
        }
    }

    if (fsync(fd) < 0) {
        fprintf(stderr, "fsync %s: %s\n", path, strerror(errno));
    }
    close(fd);
    return 0;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "Usage: clm-helper unmount <mount point>...\n");
            fprintf(stderr, "       clm-helper write <device>\n");
            return 1;
        }

        NSString *cmd = [NSString stringWithUTF8String:argv[1]];

        if ([cmd isEqualToString:@"unmount"]) {
            if (argc < 3) { fprintf(stderr, "unmount: missing mount point\n"); return 1; }
            return helperUmount(argc - 2, argv + 2);
        } else if ([cmd isEqualToString:@"write"]) {
            if (argc < 3) { fprintf(stderr, "write: missing device\n"); return 1; }
            return helperWrite([NSString stringWithUTF8String:argv[2]]);
        } else {
            fprintf(stderr, "unknown command: %s\n", [cmd UTF8String]);
            return 1;
        }
    }
}
