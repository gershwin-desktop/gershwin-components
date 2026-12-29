// SPDX-License-Identifier: GPL-3.0-only
// Glyph outlines from the font files MuseScore lays out with.
#pragma once

#include <map>
#include <string>
#include <tuple>

#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_OUTLINE_H
#include <hb.h>
#include <hb-ft.h>

class Outlines
{
public:
    struct Face {
        FT_Face ft = nullptr;
        hb_font_t* hb = nullptr;
    };

    Outlines() { FT_Init_FreeType(&m_library); }

    void add(const std::string& family, bool bold, bool italic, const std::string& path)
    {
        m_paths[{ lower(family), bold, italic }] = path;
    }

    // The face for a font, or the closest one we have.
    const Face* face(const std::string& family, bool bold, bool italic)
    {
        const std::string name = lower(family); // the framework does not keep the case
        for (const Key& key : { Key { name, bold, italic }, Key { name, false, false }, Key { "edwin", bold, italic } }) {
            auto path = m_paths.find(key);
            if (path == m_paths.end()) {
                continue;
            }
            Face& f = m_faces[path->second];
            if (!f.ft && FT_New_Face(m_library, path->second.c_str(), 0, &f.ft) == 0) {
                f.hb = hb_font_create(hb_ft_face_create_referenced(f.ft));
            }
            if (f.ft) {
                return &f;
            }
        }
        return nullptr;
    }

private:
    static std::string lower(std::string s)
    {
        for (char& c : s) {
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        return s;
    }

    using Key = std::tuple<std::string, bool, bool>;
    FT_Library m_library = nullptr;
    std::map<Key, std::string> m_paths;
    std::map<std::string, Face> m_faces;
};
