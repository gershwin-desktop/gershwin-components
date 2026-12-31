/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* zsync2 wants the cpr library, which upstream's build downloads at build
   time and no system packages. This is the small part of cpr's interface
   zsync2 uses, on libcurl, so the vendored sources stay unchanged. */

#ifndef AU_CPR_COMPAT_H
#define AU_CPR_COMPAT_H

#include <curl/curl.h>
#include <initializer_list>
#include <map>
#include <string>
#include <utility>

namespace cpr {

struct Url {
    std::string value;
    Url() {}
    Url(const std::string &v) : value(v) {}
    const std::string &str() const { return value; }
};

typedef std::map<std::string, std::string> Header;

struct Redirect {
    long maximum;
    explicit Redirect(long m) : maximum(m) {}
};

struct Error {
    std::string message;
};

struct Response {
    unsigned int status_code = 0;
    std::string text;
    Header header;
    Url url;
    Error error;
};

namespace ssl {
struct CaInfo {
    std::string path;
    explicit CaInfo(const char *p) : path(p) {}
};
}

struct SslOptions {
    std::string ca;
    void SetOption(const ssl::CaInfo &info) { ca = info.path; }
};

class Session {
public:
    void SetUrl(const std::string &u) { _url = u; }
    void SetHeader(const Header &h) { _header = h; }
    void SetOption(const SslOptions &o) { _ca = o.ca; }
    void SetRedirect(const Redirect &r) { _redirects = r.maximum; }
    Response Get() { return perform(onBody); }
    /* The answer to a GET without its body, which is refused as soon as it
       begins. */
    Response Head() { return perform(refuseBody); }

private:
    std::string _url;
    std::string _ca;
    Header _header;
    long _redirects = 50;

    static size_t onBody(char *data, size_t size, size_t count, void *user)
    {
        static_cast<std::string *>(user)->append(data, size * count);
        return size * count;
    }

    static size_t refuseBody(char *, size_t, size_t, void *) { return 0; }

    static size_t onHeader(char *data, size_t size, size_t count, void *user)
    {
        std::string line(data, size * count);
        Header *header = static_cast<Header *>(user);
        if (line.compare(0, 5, "HTTP/") == 0) {
            /* Only the headers of the last response count. */
            header->clear();
        } else {
            std::string::size_type colon = line.find(':');
            if (colon != std::string::npos) {
                std::string value = line.substr(colon + 1);
                value.erase(0, value.find_first_not_of(" \t"));
                value.erase(value.find_last_not_of("\r\n") + 1);
                (*header)[line.substr(0, colon)] = value;
            }
        }
        return size * count;
    }

    Response perform(curl_write_callback receiveBody)
    {
        Response response;
        CURL *curl = curl_easy_init();
        if (curl == nullptr) {
            response.error.message = "curl_easy_init failed";
            return response;
        }
        struct curl_slist *list = nullptr;
        for (Header::const_iterator i = _header.begin(); i != _header.end(); ++i) {
            list = curl_slist_append(list, (i->first + ": " + i->second).c_str());
        }
        char message[CURL_ERROR_SIZE] = "";
        curl_easy_setopt(curl, CURLOPT_URL, _url.c_str());
        curl_easy_setopt(curl, CURLOPT_HTTPHEADER, list);
        curl_easy_setopt(curl, CURLOPT_USERAGENT, "AppImageUpdate");
        curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, _redirects > 0 ? 1L : 0L);
        curl_easy_setopt(curl, CURLOPT_MAXREDIRS, _redirects);
        curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, message);
        curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, receiveBody);
        curl_easy_setopt(curl, CURLOPT_WRITEDATA, &response.text);
        curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, onHeader);
        curl_easy_setopt(curl, CURLOPT_HEADERDATA, &response.header);
        if (!_ca.empty()) {
            curl_easy_setopt(curl, CURLOPT_CAINFO, _ca.c_str());
        }
        CURLcode code = curl_easy_perform(curl);
        bool wasRefused = receiveBody == refuseBody && code == CURLE_WRITE_ERROR;
        if (code != CURLE_OK && !wasRefused) {
            response.error.message = message[0] != '\0' ? message : curl_easy_strerror(code);
        }
        long status = 0;
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
        response.status_code = static_cast<unsigned int>(status);
        char *effective = nullptr;
        curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &effective);
        response.url = Url(effective != nullptr ? effective : _url);
        curl_slist_free_all(list);
        curl_easy_cleanup(curl);
        return response;
    }
};

/* Asks with GET, although zsync2 says HEAD: it wants to know where the address
   leads in order to download from there, and GitHub signs the address it
   redirects to for the method of the request. One found with HEAD answers a
   download with 401. */
inline Response Head(const Url &url)
{
    Session session;
    session.SetUrl(url.str());
    return session.Head();
}

}

#endif
