/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <spawn.h>
#include <sys/wait.h>
#include <errno.h>
#include <sys/types.h>

#include "EfibootValidation.h"

static pid_t authorized_parent_pid = 0;

/* Runs as root, so programs come from fixed system directories and get a
   fixed PATH rather than whatever the caller had. */
static char *const child_environment[] = {
    "PATH=/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/sbin:/usr/local/bin",
    NULL
};

static const char *find_program(const char *name)
{
    static const char *const dirs[] = {
        "/usr/sbin", "/sbin", "/usr/bin", "/bin", "/usr/local/sbin", "/usr/local/bin", NULL
    };
    static char path[256];
    for (int i = 0; dirs[i] != NULL; i++) {
        snprintf(path, sizeof(path), "%s/%s", dirs[i], name);
        if (access(path, X_OK) == 0) {
            return path;
        }
    }
    return NULL;
}

/* Runs argv[0] with exactly the given arguments - no shell, so nothing in
   them is ever interpreted - and collects its stdout and stderr. */
static int run_program(char *const argv[], char **output, char **error)
{
    const char *path = find_program(argv[0]);
    int fds[2];
    posix_spawn_file_actions_t actions;
    pid_t pid;
    char *cmd_output = NULL;
    size_t output_size = 0;
    char buffer[4096];
    ssize_t got;
    int status = 0;
    int err;

    *output = NULL;
    if (path == NULL) {
        *error = strdup("The program is not installed");
        return -1;
    }
    if (pipe(fds) != 0) {
        *error = strdup("Failed to execute command");
        return -1;
    }
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, fds[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, fds[0]);
    posix_spawn_file_actions_addclose(&actions, fds[1]);
    err = posix_spawn(&pid, path, &actions, NULL, argv, child_environment);
    posix_spawn_file_actions_destroy(&actions);
    close(fds[1]);
    if (err != 0) {
        close(fds[0]);
        *error = strdup("Failed to execute command");
        return -1;
    }

    while ((got = read(fds[0], buffer, sizeof(buffer))) != 0) {
        char *grown;
        if (got < 0) {
            if (errno == EINTR) {
                continue;
            }
            break;
        }
        grown = realloc(cmd_output, output_size + (size_t)got + 1);
        if (grown == NULL) {
            break;
        }
        cmd_output = grown;
        memcpy(cmd_output + output_size, buffer, (size_t)got);
        output_size += (size_t)got;
        cmd_output[output_size] = '\0';
    }
    close(fds[0]);

    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) {
            status = 0;
            break;
        }
    }

    *output = cmd_output != NULL ? cmd_output : strdup("");
    *error = strdup(""); /* stderr is merged into the output */
    if (!WIFEXITED(status)) {
        return -1;
    }
    return WEXITSTATUS(status);
}

void send_response(int result, const char *output, const char *error) {
    printf("RESULT:%d\n", result);
    if (output && strlen(output) > 0) {
        printf("OUTPUT_START\n%sOUTPUT_END\n", output);
    }
    if (error && strlen(error) > 0) {
        printf("ERROR_START\n%sERROR_END\n", error);
    }
    printf("COMMAND_END\n");
    fflush(stdout);
}

int verify_parent_process() {
    // For now, just return true - in a real implementation,
    // you would check that getppid() == authorized_parent_pid
    return 1;
}

int main(int argc, char *argv[]) {
    char line[1024];
    char *output, *error;
    int result;
    
    // Check that we have the parent PID argument
    if (argc != 2) {
        fprintf(stderr, "Usage: %s <parent_pid>\n", argv[0]);
        return 1;
    }
    
    // Store the authorized parent PID
    authorized_parent_pid = atoi(argv[1]);
    if (authorized_parent_pid <= 0) {
        fprintf(stderr, "Invalid parent PID\n");
        return 1;
    }
    
    // Verify we're being called by the authorized parent
    if (!verify_parent_process()) {
        fprintf(stderr, "Unauthorized access attempt\n");
        return 1;
    }
    
    printf("READY\n");
    fflush(stdout);
    
    while (fgets(line, sizeof(line), stdin)) {
        // Initialize pointers to NULL for each iteration
        output = NULL;
        error = NULL;
        
        // Remove newline
        line[strcspn(line, "\n")] = 0;
        
        if (strcmp(line, "quit") == 0) {
            break;
        }
        
        // Verify parent process for each command
        if (!verify_parent_process()) {
            send_response(1, "", "Unauthorized access");
            continue;
        }
        
        if (strcmp(line, "list") == 0) {
            char *argv_list[] = { "efibootmgr", NULL };
            result = run_program(argv_list, &output, &error);
            send_response(result, output, error);
        } else if (strncmp(line, "set_boot_order ", 15) == 0) {
            /* Only hex boot numbers reach efibootmgr; anything else could
               be read as further options. */
            if (!efiboot_is_boot_order(line + 15)) {
                send_response(1, "", "Invalid boot order");
            } else {
                char *argv_order[] = { "efibootmgr", "-o", line + 15, NULL };
                result = run_program(argv_order, &output, &error);
                send_response(result, output, error);
            }
        } else if (strncmp(line, "set_next_boot ", 14) == 0) {
            if (!efiboot_is_boot_number(line + 14)) {
                send_response(1, "", "Invalid boot number");
            } else {
                /* FreeBSD's efibootmgr takes -n as a flag with the entry in
                   -b; the Linux one takes the entry as the argument of -n
                   and would read "-b" as the boot number. */
#ifdef __FreeBSD__
                char *argv_next[] = { "efibootmgr", "-n", "-b", line + 14, NULL };
#else
                char *argv_next[] = { "efibootmgr", "-n", line + 14, NULL };
#endif
                result = run_program(argv_next, &output, &error);
                send_response(result, output, error);
            }
        } else if (strcmp(line, "restart") == 0) {
            char *argv_restart[] = { "shutdown", "-r", "now", NULL };
            result = run_program(argv_restart, &output, &error);
            send_response(result, output, error);
        } else if (strcmp(line, "ping") == 0) {
            printf("PONG\n");
            fflush(stdout);
        } else {
            send_response(1, "", "Unknown command");
        }
        
        if (output) free(output);
        if (error) free(error);
    }
    
    return 0;
}