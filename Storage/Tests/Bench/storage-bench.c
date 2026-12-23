/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Times the scanner on a real folder and prints its totals in bytes, to
 * compare with "du -sx -B1" and "du -sx -B1 --apparent-size":
 *
 *   cc -O2 -pthread -I../../Sources/Core storage-bench.c ../../Sources/Core/STScan.c
 *   ./a.out /usr
 */

#include "STScan.h"

#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: %s FOLDER [THREADS]\n", argv[0]);
        return 2;
    }
    st_scan_options options = { argc > 2 ? atoi(argv[2]) : 0, 1 };
    struct timeval t0, t1;
    gettimeofday(&t0, NULL);
    st_scan *scan = st_scan_start(argv[1], &options);
    st_scan_wait(scan);
    gettimeofday(&t1, NULL);
    double seconds = (double)(t1.tv_sec - t0.tv_sec) + (double)(t1.tv_usec - t0.tv_usec) / 1e6;
    st_node *root = st_scan_node(scan, 0);
    printf("%s: %.3f s, %u nodes, %llu allocated, %llu apparent, %llu problems\n", argv[1], seconds,
           st_scan_count(scan), (unsigned long long)root->alloc, (unsigned long long)root->apparent,
           (unsigned long long)st_scan_problems(scan));
    st_scan_free(scan);
    return 0;
}
