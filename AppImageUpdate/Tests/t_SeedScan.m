/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "TestELF.h"
#include "rcksum.h"

#define BLOCK 2048
/* Several of the pieces the workers take, so that matches cross their edges. */
#define BLOCKS 8192

static void fill(unsigned char *p, size_t n, uint64_t seed)
{
    for (size_t i = 0; i < n; i++) {
        seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
        p[i] = (unsigned char)(seed >> 56);
    }
}

static struct rcksum_state *stateFor(const unsigned char *target, NSString *folder)
{
    struct rcksum_state *z = rcksum_init(BLOCKS, BLOCK, 4, 16, 2,
                                         (char *)[folder fileSystemRepresentation], -1);
    for (int i = 0; z != NULL && i < BLOCKS; i++) {
        unsigned char sum[CHECKSUM_SIZE];
        rcksum_calc_checksum(sum, target + (size_t)i * BLOCK, BLOCK);
        rcksum_add_target_block(z, i, rcksum_calc_rsum_block(target + (size_t)i * BLOCK, BLOCK), sum);
    }
    return z;
}

/* Every block said to be known must hold what the target holds there. */
static BOOL knownBlocksMatch(struct rcksum_state *z, const unsigned char *target)
{
    int count = 0;
    zs_blockid *needed = rcksum_needed_block_ranges(z, &count, 0, BLOCKS);
    BOOL good = YES;
    int next = 0;
    for (int r = 0; r <= count; r++) {
        int end = r < count ? needed[2 * r] : BLOCKS;
        for (int i = next; i < end; i++) {
            unsigned char data[BLOCK];
            if (rcksum_read_known_data(z, data, (off_t)i * BLOCK, BLOCK) != BLOCK
                || memcmp(data, target + (size_t)i * BLOCK, BLOCK) != 0) {
                good = NO;
            }
        }
        next = r < count ? needed[2 * r + 1] : BLOCKS;
    }
    free(needed);
    return good;
}

static int scan(const unsigned char *target, NSString *seed, NSString *folder, int threads, BOOL *good)
{
    struct rcksum_state *z = stateFor(target, folder);
    rcksum_set_threads(z, threads);
    FILE *f = fopen([seed fileSystemRepresentation], "r");
    rcksum_submit_source_file(z, f, 0);
    fclose(f);
    int todo = rcksum_blocks_todo(z);
    *good = knownBlocksMatch(z, target);
    rcksum_end(z);
    return todo;
}

int main(void)
{
    @autoreleasepool {
        START_SET("scanning the old file on several processors")
        NSString *folder = TestFolder();
        size_t size = (size_t)BLOCKS * BLOCK;
        unsigned char *target = malloc(size);
        fill(target, size, 1);
        /* Runs of equal blocks, as images have them. */
        memset(target + 100 * BLOCK, 0, 50 * BLOCK);
        memset(target + 5000 * BLOCK, 0, 50 * BLOCK);

        /* The old file: the second half first, everything moved off the block
           grid, and a stretch only the old version has. */
        NSMutableData *old = [NSMutableData data];
        unsigned char junk[123457];
        fill(junk, sizeof(junk), 2);
        [old appendBytes:junk length:77];
        [old appendBytes:target + size / 2 length:size / 2];
        [old appendBytes:junk length:sizeof(junk)];
        [old appendBytes:target length:size / 2];
        NSString *seed = [folder stringByAppendingPathComponent:@"old-version"];
        [old writeToFile:seed atomically:NO];

        BOOL one, many;
        int alone = scan(target, seed, folder, 1, &one);
        int together = scan(target, seed, folder, 8, &many);
        PASS(alone < 32, "one processor finds nearly every block (%d missing)", alone);
        PASS(together <= alone + 8, "several find as many (%d missing)", together);
        PASS(one && many, "and only true ones");

        /* Shorter than one piece, and the last block only partly in the file. */
        NSData *tail = [NSData dataWithBytes:target + size - 3 * BLOCK length:3 * BLOCK];
        [tail writeToFile:seed atomically:NO];
        int few = scan(target, seed, folder, 8, &many);
        PASS(few == BLOCKS - 3 && many, "a short file is read to its end (%d missing)", few);
        free(target);
        END_SET("scanning the old file on several processors")
    }
    return 0;
}
