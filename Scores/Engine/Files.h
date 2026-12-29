// SPDX-License-Identifier: GPL-3.0-only
// Read-only file access for the framework, whose own needs Qt.
#pragma once

#include <filesystem>
#include <fstream>

#include "global/io/ifilesystem.h"
#include "global/io/ioretcodes.h"

class Files : public muse::io::IFileSystem
{
    using path_t = muse::io::path_t;
    using Ret = muse::Ret;
    template<class T> using RetVal = muse::RetVal<T>;

    static std::filesystem::path fs(const path_t& p) { return p.toStdString(); }
    static path_t pt(const std::filesystem::path& p) { return path_t(p.string()); }
    static Ret ok(bool good) { return muse::io::make_ret(good ? muse::io::Err::NoError : muse::io::Err::FSReadError); }
    static Ret readOnly() { return muse::io::make_ret(muse::io::Err::FSWriteError); }

public:
    Ret exists(const path_t& p) const override { std::error_code e; return ok(std::filesystem::exists(fs(p), e)); }
    Ret remove(const path_t&, bool) override { return readOnly(); }
    Ret clear(const path_t&) override { return readOnly(); }
    Ret copy(const path_t&, const path_t&, bool) override { return readOnly(); }
    Ret move(const path_t&, const path_t&, bool) override { return readOnly(); }
    Ret makePath(const path_t&) const override { return readOnly(); }
    Ret makeLink(const path_t&, const path_t&) const override { return readOnly(); }

    muse::io::EntryType entryType(const path_t& p) const override
    {
        std::error_code e;
        if (std::filesystem::is_directory(fs(p), e)) {
            return muse::io::EntryType::Dir;
        }
        return std::filesystem::is_regular_file(fs(p), e) ? muse::io::EntryType::File : muse::io::EntryType::Undefined;
    }

    RetVal<uint64_t> fileSize(const path_t& p) const override
    {
        std::error_code e;
        const auto size = std::filesystem::file_size(fs(p), e);
        RetVal<uint64_t> r;
        r.ret = ok(!e);
        r.val = e ? 0 : size;
        return r;
    }

    RetVal<uint64_t> availableSpace(const path_t&) const override { return {}; }
    RetVal<muse::io::paths_t> scanFiles(const path_t&, const std::vector<std::string>&, muse::io::ScanMode) const override
    {
        return {};
    }

    void setAttribute(const path_t&, Attribute) const override {}
    bool setPermissionsAllowedForAll(const path_t&) const override { return false; }

    Ret readFile(const path_t& p, muse::ByteArray& data) const override
    {
        std::ifstream in(fs(p), std::ios::binary | std::ios::ate);
        if (!in) {
            return ok(false);
        }
        data.resize(static_cast<size_t>(in.tellg()));
        in.seekg(0);
        in.read(reinterpret_cast<char*>(data.data()), data.size());
        return ok(in.good());
    }

    RetVal<muse::ByteArray> readFile(const path_t& p) const override
    {
        RetVal<muse::ByteArray> r;
        r.ret = readFile(p, r.val);
        return r;
    }

    Ret writeFile(const path_t&, const muse::ByteArray&) override { return readOnly(); }
    RetVal<muse::io::StreamId> openStream(const path_t&, muse::io::OpenMode) override { return {}; }
    Ret writeToStream(muse::io::StreamId, const muse::ByteArray&, uint64_t) override { return readOnly(); }
    Ret closeStream(muse::io::StreamId) override { return readOnly(); }

    path_t temporaryDirectoryPath() const override { return path_t("/tmp"); }
    path_t canonicalFilePath(const path_t& p) const override { std::error_code e; return pt(std::filesystem::canonical(fs(p), e)); }
    path_t absolutePath(const path_t& p) const override { return pt(std::filesystem::absolute(fs(p)).parent_path()); }
    path_t absoluteFilePath(const path_t& p) const override { return pt(std::filesystem::absolute(fs(p))); }
    path_t cleanPath(const path_t& p) const override { return pt(fs(p).lexically_normal()); }
    bool isSymLink(const path_t& p) const override { std::error_code e; return std::filesystem::is_symlink(fs(p), e); }
    path_t symLinkTarget(const path_t& p) const override { std::error_code e; return pt(std::filesystem::read_symlink(fs(p), e)); }
    muse::DateTime birthTime(const path_t&) const override { return {}; }
    muse::DateTime lastModified(const path_t&) const override { return {}; }
    Ret isWritable(const path_t&) const override { return readOnly(); }
};
