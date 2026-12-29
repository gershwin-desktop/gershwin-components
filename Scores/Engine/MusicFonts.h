// SPDX-License-Identifier: GPL-3.0-only
// The music fonts. MuseScore's own provider needs Qt for external fonts.
#pragma once

#include <map>

#include "engraving/iengravingfontsprovider.h"
#include "engraving/internal/engravingfont.h"

class MusicFonts : public mu::engraving::IEngravingFontsProvider
{
    using Font = mu::engraving::EngravingFont;
    using Ptr = mu::engraving::IEngravingFontPtr;

public:
    void addInternalFont(const std::string& name, const std::string& family, const muse::io::path_t& file) override
    {
        const muse::io::path_t metadata(muse::io::path_t(std::filesystem::path(file.toStdString()).parent_path().string())
                                        + "/metadata.json");
        m_fonts[lower(name)] = std::make_shared<Font>(name, family, file, metadata);
    }

    void addExternalFont(const std::string&, const std::string&, const muse::io::path_t&, const muse::io::path_t&) override {}
    void addExternalFont(const std::string&, const std::string&, std::shared_ptr<muse::io::IODevice>,
                         std::shared_ptr<muse::io::IODevice>) override {}

    Ptr fontByName(const std::string& name) const override
    {
        auto it = m_fonts.find(lower(name));
        if (it == m_fonts.end()) {
            return fallbackFont();
        }
        it->second->ensureLoad();
        return it->second;
    }

    std::vector<Ptr> fonts() const override
    {
        std::vector<Ptr> all;
        for (const auto& [_, font] : m_fonts) {
            all.push_back(font);
        }
        return all;
    }

    void setFallbackFont(const std::string& name) override { m_fallback = lower(name); }
    Ptr fallbackFont() const override
    {
        auto& font = m_fonts.at(m_fallback);
        font->ensureLoad();
        return font;
    }

    bool isFallbackFont(const mu::engraving::IEngravingFont* f) const override { return fallbackFont().get() == f; }
    void clearExternalFonts() override {}
    void loadAllFonts() override
    {
        for (auto& [_, font] : m_fonts) {
            font->ensureLoad();
        }
    }

private:
    static std::string lower(std::string s)
    {
        for (char& c : s) {
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        return s;
    }

    mutable std::map<std::string, std::shared_ptr<Font> > m_fonts;
    std::string m_fallback;
};
