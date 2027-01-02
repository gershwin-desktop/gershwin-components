/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The part of AppImageUpdate that runs zsync2. It is a program of its own
   because the library ends the process on some errors, carries its own zlib,
   and can only be stopped by ending it. The application reads one line per
   event from standard output:

     progress <fraction> <bytes of the new file>
     result <path of the new file>
     error <what went wrong>

   and everything zsync2 says goes to standard error, for the log. */

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <sys/stat.h>
#include <thread>
#include <unistd.h>
#include <vector>

#include <gcrypt.h>
#include <curl/curl.h>

#include "install.h"
#include "zsclient.h"

static void line(const std::string &text)
{
    std::fputs(text.c_str(), stdout);
    std::fputc('\n', stdout);
    std::fflush(stdout);
}

static size_t toStdout(char *data, size_t size, size_t count, void *)
{
    return std::fwrite(data, 1, size * count, stdout);
}

/* Writes the body of a document to standard output. */
static int get(const char *url)
{
    CURL *curl = curl_easy_init();
    if (curl == nullptr) {
        std::fputs("curl_easy_init failed\n", stderr);
        return 1;
    }
    char message[CURL_ERROR_SIZE] = "";
    curl_easy_setopt(curl, CURLOPT_URL, url);
    curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1L);
    curl_easy_setopt(curl, CURLOPT_FAILONERROR, 1L);
    curl_easy_setopt(curl, CURLOPT_USERAGENT, "AppImageUpdate");
    curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 30L);
    curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1L);
    curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, 60L);
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, message);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, toStdout);
    CURLcode code = curl_easy_perform(curl);
    long status = 0;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    curl_easy_cleanup(curl);
    if (code != CURLE_OK) {
        /* The application tells the causes apart by these words. */
        if (code == CURLE_HTTP_RETURNED_ERROR) {
            std::fprintf(stderr, "http %ld\n", status);
            return 3;
        }
        std::fprintf(stderr, "%s\n", message[0] != '\0' ? message : curl_easy_strerror(code));
        return 2;
    }
    return std::fflush(stdout) == 0 ? 0 : 1;
}

/* The digest of a file, with the given ranges read as zeros: the signature of
   an AppImage is over the file without the signature in it. */
static int digest(int algorithm, const char *path, int count, char **ranges)
{
    std::vector<std::pair<long long, long long> > zeroed;
    for (int i = 0; i + 1 < count; i += 2) {
        zeroed.push_back(std::make_pair(std::atoll(ranges[i]), std::atoll(ranges[i + 1])));
    }
    FILE *f = std::fopen(path, "rb");
    if (f == nullptr) {
        std::fprintf(stderr, "%s: %s\n", path, std::strerror(errno));
        return 1;
    }
    gcry_md_hd_t handle;
    if (gcry_md_open(&handle, algorithm, 0) != 0) {
        std::fclose(f);
        std::fputs("gcry_md_open failed\n", stderr);
        return 1;
    }
    std::vector<unsigned char> buffer(1 << 16);
    long long offset = 0;
    size_t n;
    while ((n = std::fread(buffer.data(), 1, buffer.size(), f)) > 0) {
        for (size_t z = 0; z < zeroed.size(); z++) {
            long long from = zeroed[z].first - offset;
            long long to = from + zeroed[z].second;
            if (from < 0) {
                from = 0;
            }
            if (to > static_cast<long long>(n)) {
                to = static_cast<long long>(n);
            }
            if (to > from) {
                std::memset(buffer.data() + from, 0, static_cast<size_t>(to - from));
            }
        }
        gcry_md_write(handle, buffer.data(), n);
        offset += static_cast<long long>(n);
    }
    bool failed = std::ferror(f) != 0;
    std::fclose(f);
    if (failed) {
        gcry_md_close(handle);
        std::fprintf(stderr, "%s: read error\n", path);
        return 1;
    }
    const unsigned char *result = gcry_md_read(handle, algorithm);
    for (unsigned int i = 0; i < gcry_md_get_algo_dlen(algorithm); i++) {
        std::printf("%02x", result[i]);
    }
    std::printf("\n");
    gcry_md_close(handle);
    return 0;
}

/* Passes on what zsync2 says, and the stage it has reached where it says so. */
static void forward(zsync2::ZSyncClient &client, std::string &stage)
{
    static const struct {
        const char *said;
        const char *stage;
    } stages[] = {
        { "Reading seed file: ", "reading" },
        { "Fetching remaining blocks", "downloading" },
        { "Verifying downloaded file", "verifying" }
    };
    std::string message;
    while (client.nextStatusMessage(message)) {
        std::fprintf(stderr, "%s\n", message.c_str());
        for (const auto &entry : stages) {
            if (message.compare(0, std::strlen(entry.said), entry.said) == 0 && stage != entry.stage) {
                stage = entry.stage;
                line("stage " + stage);
            }
        }
    }
}

/* Without a directory the new file is the one open as standard input. */
static int update(const std::string &zsync, const std::string &url, const std::string &directory,
                  const std::string &seed)
{
    zsync2::ZSyncClient client(zsync);
    if (directory.empty()) {
        client.setTargetFile(STDIN_FILENO);
    } else if (!client.setCwd(directory)) {
        line("error cannot use the folder " + directory);
        return 1;
    }
    if (!seed.empty()) {
        client.addSeedFile(seed);
    }
    client.setNewUrl(url);
    client.setRangesOptimizationThreshold(64 * 4096);

    std::atomic<bool> running(true);
    std::string stage;
    std::thread reporter([&]() {
        while (running.load()) {
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
            forward(client, stage);
            long long size = 0;
            /* Only a download has an amount to show. */
            if (stage == "downloading" && client.remoteFileSize(size) && size > 0) {
                char text[96];
                std::snprintf(text, sizeof(text), "progress %.4f %lld", client.progress(),
                              size);
                line(text);
            }
        }
    });

    bool ok = client.run();
    running.store(false);
    reporter.join();
    forward(client, stage);

    std::string path;
    if (!ok || !client.pathToNewFile(path)) {
        line("error update failed");
        return 1;
    }
    struct stat written;
    if ((directory.empty() ? fstat(STDIN_FILENO, &written) : stat(path.c_str(), &written)) == 0) {
        /* A small update can finish before the first report. */
        char text[96];
        std::snprintf(text, sizeof(text), "progress 1.0000 %lld", static_cast<long long>(written.st_size));
        line(text);
    }
    line("result " + path);
    return 0;
}

int main(int argc, char **argv)
{
    std::string command = argc > 1 ? argv[1] : "";
    /* This one runs as root, so nothing of the network is set up for it. */
    if (command == "install" && argc == 7) {
        return install(argv[2], argv[3], argv[4], std::atoll(argv[5]),
                       static_cast<unsigned int>(std::strtoul(argv[6], nullptr, 8)));
    }

    curl_global_init(CURL_GLOBAL_DEFAULT);

    if (command == "get" && argc == 3) {
        return get(argv[2]);
    }
    if (command == "sha1" && argc == 3) {
        return digest(GCRY_MD_SHA1, argv[2], 0, nullptr);
    }
    if (command == "sha256" && argc >= 3 && (argc - 3) % 2 == 0) {
        return digest(GCRY_MD_SHA256, argv[2], argc - 3, argv + 3);
    }
    if (command == "update" && argc == 6) {
        return update(argv[2], argv[3], argv[4], argv[5]);
    }
    if (command == "fill" && argc == 5) {
        return update(argv[2], argv[3], "", argv[4]);
    }
    std::fputs("usage: zsync2-update get URL | sha1 FILE | sha256 FILE [OFFSET LENGTH]... |\n"
               "       update ZSYNC URL DIRECTORY SEED | fill ZSYNC URL SEED |\n"
               "       install DIRECTORY NAME PREVIOUS LENGTH MODE\n",
               stderr);
    return 64;
}
