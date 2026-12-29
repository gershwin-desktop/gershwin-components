// SPDX-License-Identifier: GPL-3.0-only
// The application settings the engraving library asks its host for.
#pragma once

#include <string_view>

#include "global/icryptographichash.h"
#include "engraving/iengravingconfiguration.h"
#include "engraving/iengravingcontextconfiguration.h"

using namespace muse;
using namespace mu::engraving;

class Configuration : public IEngravingConfiguration
{
public:
    io::path_t appDataPath() const override { return {}; }
    io::path_t defaultStyleFilePath() const override { return {}; }
    void setDefaultStyleFilePath(const io::path_t&) override {}
    async::Channel<io::path_t> defaultStyleFilePathChanged() const override { return {}; }
    io::path_t partStyleFilePath() const override { return {}; }
    void setPartStyleFilePath(const io::path_t&) override {}
    async::Channel<io::path_t> partStyleFilePathChanged() const override { return {}; }
    SizeF defaultPageSize() const override { return SizeF(8.27, 11.69); } // A4, in inches
    bool canLayoutIcons() const override { return false; }
    String iconsFontFamily() const override { return {}; }
    Color defaultColor() const override { return Color::BLACK; }
    Color displayedDefaultColor(bool) const override { return Color::BLACK; }
    void setDisplayedDefaultColor(Color, bool) override {}
    async::Channel<bool, Color> displayedDefaultColorChanged() const override { return {}; }
    void resetDisplayedDefaultColors() override {}
    Color indicatorIconInvertedSelectionColor() const override { return Color::BLACK; }
    Color lassoColor() const override { return Color::BLACK; }
    Color warningColor() const override { return Color::BLACK; }
    Color warningSelectedColor() const override { return Color::BLACK; }
    Color criticalColor() const override { return Color::BLACK; }
    Color criticalBackgroundColor() const override { return Color::WHITE; }
    Color criticalSelectedColor() const override { return Color::BLACK; }
    Color thumbnailBackgroundColor() const override { return Color::WHITE; }
    Color noteBackgroundColor() const override { return Color::WHITE; }
    Color fontPrimaryColor() const override { return Color::BLACK; }
    Color voiceColor(voice_idx_t) const override { return Color::BLACK; }
    Color selectionColor(voice_idx_t, bool, bool) const override { return Color::BLACK; }
    void setSelectionColor(voice_idx_t, Color) override {}
    async::Channel<voice_idx_t, Color> selectionColorChanged() const override { return {}; }
    bool dynamicsApplyToAllVoices() const override { return true; }
    void setDynamicsApplyToAllVoices(bool) override {}
    async::Channel<bool> dynamicsApplyToAllVoicesChanged() const override { return {}; }
    bool autoUpdateFretboardDiagrams() const override { return false; }
    void setAutoUpdateFretboardDiagrams(bool) override {}
    async::Channel<bool> autoUpdateFretboardDiagramsChanged() const override { return {}; }
    Color formattingColor() const override { return Color::BLACK; }
    async::Channel<Color> formattingColorChanged() const override { return {}; }
    Color invisibleColor() const override { return Color::BLACK; }
    async::Channel<Color> invisibleColorChanged() const override { return {}; }
    Color unlinkedColor() const override { return Color::BLACK; }
    async::Channel<Color> unlinkedColorChanged() const override { return {}; }
    Color frameColor() const override { return Color::BLACK; }
    async::Channel<Color> frameColorChanged() const override { return {}; }
    Color scoreGreyColor() const override { return Color::BLACK; }
    Color highlightSelectionColor(voice_idx_t) const override { return Color::BLACK; }
    Color highlightCriticalColor() const override { return Color::BLACK; }
    const DebuggingOptions& debuggingOptions() const override { return m_debugging; }
    void setDebuggingOptions(const DebuggingOptions&) override {}
    async::Notification debuggingOptionsChanged() const override { return {}; }
    bool allowReadingImagesFromOutsideMscz() const override { return false; }
    bool guitarProImportExperimental() const override { return false; }
    bool negativeFretsAllowed() const override { return false; }
    void setGuitarProMultivoiceEnabled(bool) override {}
    bool guitarProMultivoiceEnabled() const override { return false; }
    bool minDistanceForPartialSkylineCalculated() const override { return false; }
    bool specificSlursLayoutWorkaround() const override { return false; }
    bool preferSameStringForTranspose() const override { return false; }
    void setPreferSameStringForTranspose(bool) override {}
    bool keepDeadNotesUnchangedOnTranspose() const override { return false; }

private:
    DebuggingOptions m_debugging;
};

class ContextConfiguration : public IEngravingContextConfiguration
{
public:
    double guiScaling() const override { return 1.0; }
    bool isAccessibleEnabled() const override { return false; }
};

// Only used to tell embedded pictures apart; the framework's own needs Qt.
class PictureHash : public muse::ICryptographicHash
{
public:
    ByteArray hash(const ByteArray& data, Algorithm) const override
    {
        const size_t h = std::hash<std::string_view>()({ reinterpret_cast<const char*>(data.constData()), data.size() });
        return ByteArray(reinterpret_cast<const char*>(&h), sizeof(h));
    }
};
