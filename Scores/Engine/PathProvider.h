// SPDX-License-Identifier: GPL-3.0-only
// A MuseScore paint provider that writes protocol drawing lines.
#pragma once

#include <cstdio>
#include <string>
#include <vector>

#include "draw/ipaintprovider.h"

#include "Outlines.h"

using namespace muse;
using namespace muse::draw;

class PathProvider : public IPaintProvider
{
public:
    // scale turns engraving units into points
    PathProvider(Outlines& outlines, double scale)
        : m_outlines(outlines), m_scale(scale) {}

    bool isActive() const override { return true; }
    void beginTarget(const std::string&) override {}
    void beforeEndTargetHook(Painter*) override {}
    bool endTarget(bool) override { return true; }
    void beginObject(const std::string&) override {}
    void endObject() override {}
    void setAntialiasing(bool) override {}
    void setCompositionMode(CompositionMode) override {}
    void setWindow(const RectF&) override {}
    void setViewport(const RectF&) override {}

    void setFont(const Font& font) override { m_state.font = font; }
    const Font& font() const override { return m_state.font; }
    void setPen(const Pen& pen) override { m_state.pen = pen; }
    void setNoPen() override { m_state.pen = Pen(PenStyle::NoPen); }
    const Pen& pen() const override { return m_state.pen; }
    void setBrush(const Brush& brush) override { m_state.brush = brush; }
    const Brush& brush() const override { return m_state.brush; }
    void save() override { m_stack.push_back(m_state); }
    void restore() override
    {
        if (!m_stack.empty()) {
            m_state = m_stack.back();
            m_stack.pop_back();
        }
    }

    // The engraving resolution, so that Painter leaves font sizes alone.
    double deviceLogicalDpi() const override { return 1200.0; }
    void setTransform(const Transform& transform) override { m_state.transform = transform; }
    const Transform& transform() const override { return m_state.transform; }

    void drawPath(const PainterPath& path) override
    {
        std::string d;
        for (size_t i = 0; i < path.elementCount(); ++i) {
            const PainterPath::Element e = path.elementAt(i);
            if (e.isMoveTo()) {
                point(d, "M", e.x, e.y);
            } else if (e.isLineTo()) {
                point(d, "L", e.x, e.y);
            } else if (e.isCurveTo() && i + 2 < path.elementCount()) {
                point(d, "C", e.x, e.y);
                point(d, "", path.elementAt(i + 1).x, path.elementAt(i + 1).y);
                point(d, "", path.elementAt(i + 2).x, path.elementAt(i + 2).y);
                i += 2;
            }
        }
        if (m_state.brush.style() != BrushStyle::NoBrush) {
            fill(d, m_state.brush.color(), path.fillRule() == PainterPath::FillRule::WindingFill);
        }
        stroke(d);
    }

    void drawPolygon(const PointF* points, size_t count, PolygonMode mode) override
    {
        std::string d;
        for (size_t i = 0; i < count; ++i) {
            point(d, i ? "L" : "M", points[i].x(), points[i].y());
        }
        if (mode != PolygonMode::Polyline) {
            d += " Z";
            if (m_state.brush.style() != BrushStyle::NoBrush) {
                fill(d, m_state.brush.color(), mode != PolygonMode::OddEven);
            }
        }
        stroke(d);
    }

    void drawText(const PointF& at, const String& text) override { glyphs(at.x(), at.y(), text.toStdString()); }

    void drawText(const RectF& rect, Alignment alignment, TextFlags, const String& text) override
    {
        const Outlines::Face* face = currentFace();
        if (!face) {
            return;
        }
        const std::string utf8 = text.toStdString();
        const double em = emSize();
        const double unit = em / face->ft->units_per_EM;
        const double width = advance(face, utf8);
        const int a = static_cast<int>(alignment);
        double x = rect.left();
        if (a & static_cast<int>(AlignHCenter)) {
            x += (rect.width() - width) / 2;
        } else if (a & static_cast<int>(AlignRight)) {
            x = rect.right() - width;
        }
        double y = rect.top() + face->ft->ascender * unit;
        if (a & static_cast<int>(AlignVCenter)) {
            y += (rect.height() - (face->ft->ascender - face->ft->descender) * unit) / 2;
        } else if (a & static_cast<int>(AlignBottom)) {
            y = rect.bottom() + face->ft->descender * unit;
        }
        glyphs(x, y, utf8);
    }

    void drawSymbol(const PointF& at, char32_t code) override
    {
        const Outlines::Face* face = currentFace();
        if (face) {
            glyph(face, FT_Get_Char_Index(face->ft, code), at.x(), at.y());
        }
    }

    // Embedded pictures are not sent yet.
    void drawPixmap(const PointF&, const Pixmap&) override {}
    void drawTiledPixmap(const RectF&, const Pixmap&, const PointF&) override {}
    bool hasClipping() const override { return false; }
    void setClipRect(const RectF&) override {}
    void setMask(const RectF&, const std::vector<RectF>&) override {}
    void setClipping(bool) override {}

private:
    struct State {
        Font font;
        Pen pen;
        Brush brush;
        Transform transform;
    };

    struct Decompose {
        PathProvider* self;
        std::string d;
        double x, y, unit;
        double lastX = 0, lastY = 0;
        bool open = false;

        void add(const char* op, const FT_Vector* to)
        {
            lastX = to->x;
            lastY = to->y;
            self->point(d, op, x + to->x * unit, y - to->y * unit);
        }
    };

    void point(std::string& d, const char* op, double x, double y) const
    {
        const PointF p = m_state.transform.map(PointF(x, y));
        char buf[80];
        std::snprintf(buf, sizeof(buf), "%s%s %.3f %.3f", *op ? " " : "", op, p.x() * m_scale, p.y() * m_scale);
        d += buf;
    }

    void fill(const std::string& d, const Color& c, bool winding) const
    {
        if (!d.empty() && c.alpha() > 0) {
            std::printf("fill %d %d %d %d %s%s\n", c.red(), c.green(), c.blue(), c.alpha(),
                        winding ? "winding" : "evenodd", d.c_str());
        }
    }

    void stroke(const std::string& d) const
    {
        const Pen& p = m_state.pen;
        const Color c = p.color();
        if (d.empty() || p.style() == PenStyle::NoPen || c.alpha() == 0) {
            return;
        }
        const Transform& t = m_state.transform;
        const double width = p.widthF() * std::hypot(t.m11(), t.m12()) * m_scale;
        const char* cap = p.capStyle() == PenCapStyle::RoundCap ? "round"
                          : p.capStyle() == PenCapStyle::SquareCap ? "square" : "flat";
        const char* join = p.joinStyle() == PenJoinStyle::RoundJoin ? "round"
                           : p.joinStyle() == PenJoinStyle::MiterJoin ? "miter" : "bevel";
        const std::vector<double> dashes = p.style() == PenStyle::SolidLine ? std::vector<double>() : p.dashPattern();
        std::printf("stroke %d %d %d %d %.3f %s %s %zu", c.red(), c.green(), c.blue(), c.alpha(), width, cap, join,
                    dashes.size());
        for (double dash : dashes) {
            std::printf(" %.3f", dash);
        }
        std::printf("%s\n", d.c_str());
    }

    const Outlines::Face* currentFace() const
    {
        const Font& f = m_state.font;
        return m_outlines.face(f.family().id().toStdString(), f.bold(), f.italic());
    }

    double emSize() const
    {
        const Font& f = m_state.font;
        return f.pixelSize() > 0 ? f.pixelSize() : f.pointSizeF() * 1200.0 / 72.0;
    }

    static hb_buffer_t* shape(const Outlines::Face* face, const std::string& utf8)
    {
        hb_buffer_t* buffer = hb_buffer_create();
        hb_buffer_add_utf8(buffer, utf8.c_str(), -1, 0, -1);
        hb_buffer_guess_segment_properties(buffer);
        hb_font_set_scale(face->hb, face->ft->units_per_EM, face->ft->units_per_EM);
        hb_shape(face->hb, buffer, nullptr, 0);
        return buffer;
    }

    struct Run {
        const Outlines::Face* face;
        std::string utf8;
    };

    std::vector<Run> runs(const Outlines::Face* primary, const std::string& utf8) const
    {
        std::vector<Run> result;
        for (size_t i = 0; i < utf8.size();) {
            const unsigned char lead = utf8[i];
            const size_t length = lead < 0x80 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4;
            char32_t code = length == 1 ? lead : lead & (0x7F >> length);
            for (size_t k = 1; k < length && i + k < utf8.size(); ++k) {
                code = (code << 6) | (utf8[i + k] & 0x3F);
            }
            const Outlines::Face* face = primary;
            if (!FT_Get_Char_Index(primary->ft, code)) {
                for (const char* name : { "leland text", "bravura text" }) {
                    const Outlines::Face* other = m_outlines.face(name, false, false);
                    if (other && FT_Get_Char_Index(other->ft, code)) {
                        face = other;
                        break;
                    }
                }
            }
            if (result.empty() || result.back().face != face) {
                result.push_back({ face, {} });
            }
            result.back().utf8 += utf8.substr(i, length);
            i += length;
        }
        return result;
    }

    // Width of the text in engraving units.
    double advance(const Outlines::Face* primary, const std::string& utf8) const
    {
        double width = 0;
        for (const Run& run : runs(primary, utf8)) {
            hb_buffer_t* buffer = shape(run.face, run.utf8);
            unsigned int count = 0;
            const hb_glyph_position_t* pos = hb_buffer_get_glyph_positions(buffer, &count);
            for (unsigned int i = 0; i < count; ++i) {
                width += pos[i].x_advance * emSize() / run.face->ft->units_per_EM;
            }
            hb_buffer_destroy(buffer);
        }
        return width;
    }

    void glyphs(double x, double y, const std::string& utf8)
    {
        const Outlines::Face* primary = currentFace();
        if (!primary) {
            return;
        }
        for (const Run& run : runs(primary, utf8)) {
            const double unit = emSize() / run.face->ft->units_per_EM;
            hb_buffer_t* buffer = shape(run.face, run.utf8);
            unsigned int count = 0;
            const hb_glyph_info_t* info = hb_buffer_get_glyph_infos(buffer, &count);
            const hb_glyph_position_t* pos = hb_buffer_get_glyph_positions(buffer, &count);
            for (unsigned int i = 0; i < count; ++i) {
                glyph(run.face, info[i].codepoint, x + pos[i].x_offset * unit, y - pos[i].y_offset * unit);
                x += pos[i].x_advance * unit;
            }
            hb_buffer_destroy(buffer);
        }
    }

    // One glyph as a filled path in the pen colour.
    void glyph(const Outlines::Face* face, FT_UInt index, double x, double y)
    {
        if (FT_Load_Glyph(face->ft, index, FT_LOAD_NO_SCALE | FT_LOAD_NO_BITMAP) != 0) {
            return;
        }
        Decompose ctx { this, {}, x, y, emSize() / face->ft->units_per_EM };
        FT_Outline_Funcs funcs = {};
        funcs.move_to = [](const FT_Vector* to, void* user) {
            auto* c = static_cast<Decompose*>(user);
            if (c->open) {
                c->d += " Z";
            }
            c->open = true;
            c->add("M", to);
            return 0;
        };
        funcs.line_to = [](const FT_Vector* to, void* user) {
            static_cast<Decompose*>(user)->add("L", to);
            return 0;
        };
        funcs.conic_to = [](const FT_Vector* control, const FT_Vector* to, void* user) {
            auto* c = static_cast<Decompose*>(user);
            const double x0 = c->lastX, y0 = c->lastY;
            c->self->point(c->d, "C", c->x + (x0 + 2.0 / 3 * (control->x - x0)) * c->unit,
                           c->y - (y0 + 2.0 / 3 * (control->y - y0)) * c->unit);
            c->self->point(c->d, "", c->x + (to->x + 2.0 / 3 * (control->x - to->x)) * c->unit,
                           c->y - (to->y + 2.0 / 3 * (control->y - to->y)) * c->unit);
            c->add("", to);
            return 0;
        };
        funcs.cubic_to = [](const FT_Vector* c1, const FT_Vector* c2, const FT_Vector* to, void* user) {
            auto* c = static_cast<Decompose*>(user);
            c->add("C", c1);
            c->add("", c2);
            c->add("", to);
            return 0;
        };
        FT_Outline_Decompose(&face->ft->glyph->outline, &funcs, &ctx);
        if (ctx.open) {
            ctx.d += " Z";
            fill(ctx.d, m_state.pen.color(), true);
        }
    }

    Outlines& m_outlines;
    double m_scale;
    State m_state;
    std::vector<State> m_stack;
};
