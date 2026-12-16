/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuTerminationSignals.h"
#include <pthread.h>
#include <signal.h>

static void MenuMaskTerminationSignals(int how)
{
    sigset_t set;
    sigemptyset(&set);
    sigaddset(&set, SIGTERM);
    sigaddset(&set, SIGINT);
    pthread_sigmask(how, &set, NULL);
}

void MenuHoldTerminationSignals(void)
{
    MenuMaskTerminationSignals(SIG_BLOCK);
}

void MenuReleaseTerminationSignals(void)
{
    MenuMaskTerminationSignals(SIG_UNBLOCK);
}
