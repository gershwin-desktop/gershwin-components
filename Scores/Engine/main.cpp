// SPDX-License-Identifier: GPL-3.0-only
// score-engine: loads and lays out scores with MuseScore's engraving library
// and sends pages as drawing lines. See PROTOCOL.md.
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <string>
#include <unistd.h>

#include "global/modularity/ioc.h"
#include "draw/painter.h"
#include "draw/internal/fontprovider.h"
#include "draw/internal/fontsengine.h"
#include "draw/internal/fontsdatabase.h"

#include "engraving/compat/mscxcompat.h"
#include "engraving/dom/drumset.h"
#include "engraving/dom/figuredbass.h"
#include "engraving/dom/masterscore.h"
#include "engraving/dom/mscore.h"
#include "engraving/dom/page.h"
#include "engraving/dom/stafftype.h"
#include "engraving/engravingproject.h"
#include "engraving/infrastructure/smufl.h"
#include "engraving/rendering/score/scorerenderer.h"
#include "engraving/rendering/single/singlerenderer.h"
#include "engraving/style/defaultstyle.h"

#include "Files.h"
#include "MusicFonts.h"
#include "PathProvider.h"
#include "Stubs.h"

using namespace muse::modularity;

static Outlines outlines;

static void setUp(const ContextPtr& ctx)
{
    auto files = std::make_shared<Files>();
    globalIoc()->registerExport<muse::io::IFileSystem>("engine", files);

    globalIoc()->registerExport<muse::ICryptographicHash>("engine", std::make_shared<PictureHash>());

    auto fontsEngine = std::make_shared<FontsEngine>(globalCtx());
    auto fontsDb = std::make_shared<FontsDatabase>();
    globalIoc()->registerExport<IFontProvider>("engine", std::make_shared<FontProvider>(globalCtx()));
    globalIoc()->registerExport<IFontsEngine>("engine", fontsEngine);
    globalIoc()->registerExport<IFontsDatabase>("engine", fontsDb);
    fontsEngine->init();

    auto configuration = std::make_shared<Configuration>();
    auto musicFonts = std::make_shared<MusicFonts>();
    globalIoc()->registerExport<IEngravingConfiguration>("engine", configuration);
    globalIoc()->registerExport<IEngravingFontsProvider>("engine", musicFonts);
    globalIoc()->registerExport<rendering::IScoreRenderer>("engine", new rendering::score::ScoreRenderer());
    globalIoc()->registerExport<rendering::ISingleRenderer>("engine", new rendering::single::SingleRenderer());
    muse::modularity::ioc(ctx)->registerExport<IEngravingContextConfiguration>("engine", std::make_shared<ContextConfiguration>());

    auto font = [&](const char16_t* family, const char* path, bool bold = false, bool italic = false) {
        fontsDb->addFont(FontDataKey(family, bold, italic), path);
        outlines.add(String(family).toStdString(), bold, italic, path);
    };
    auto music = [&](const char* name, const char16_t* family, const char* path) {
        font(family, path);
        musicFonts->addInternalFont(name, String(family).toStdString(), path);
    };

    // The same fonts as EngravingModule::onInit, which needs Qt's resources.
    font(u"Edwin", ":/fonts/edwin/Edwin-Roman.otf");
    font(u"Edwin", ":/fonts/edwin/Edwin-Italic.otf", false, true);
    font(u"Edwin", ":/fonts/edwin/Edwin-Bold.otf", true);
    font(u"Edwin", ":/fonts/edwin/Edwin-BdIta.otf", true, true);
    music("Bravura", u"Bravura", ":/fonts/bravura/Bravura.otf");
    font(u"Bravura Text", ":/fonts/bravura/BravuraText.otf");
    music("Leland", u"Leland", ":/fonts/leland/Leland.otf");
    font(u"Leland Text", ":/fonts/leland/LelandText.otf");
    music("Emmentaler", u"MScore", ":/fonts/mscore/MScore.otf");
    font(u"MScore Text", ":/fonts/mscore/MScoreText.otf");
    music("Gonville", u"Gootville", ":/fonts/gootville/Gootville.otf");
    font(u"Gootville Text", ":/fonts/gootville/GootvilleText.otf");
    music("MuseJazz", u"MuseJazz", ":/fonts/musejazz/MuseJazz.otf");
    font(u"MuseJazz Text", ":/fonts/musejazz/MuseJazzText.otf");
    music("Petaluma", u"Petaluma", ":/fonts/petaluma/Petaluma.otf");
    font(u"Petaluma Text", ":/fonts/petaluma/PetalumaText.otf");
    music("Finale Maestro", u"Finale Maestro", ":/fonts/finalemaestro/FinaleMaestro.otf");
    font(u"Finale Maestro Text", ":/fonts/finalemaestro/FinaleMaestroText.otf");
    music("Finale Broadway", u"Finale Broadway", ":/fonts/finalebroadway/FinaleBroadway.otf");
    font(u"Finale Broadway Text", ":/fonts/finalebroadway/FinaleBroadwayText.otf");
    font(u"FreeSerif", ":/fonts/FreeSerif.ttf");
    font(u"FreeSerif", ":/fonts/FreeSerifBold.ttf", true);
    font(u"FreeSerif", ":/fonts/FreeSerifItalic.ttf", false, true);
    font(u"FreeSerif", ":/fonts/FreeSerifBoldItalic.ttf", true, true);
    font(u"FreeSans", ":/fonts/FreeSans.ttf");
    font(u"Campania", ":/fonts/campania/Campania.otf");

    fontsDb->setDefaultFont(Font::Type::Unknown, FontDataKey(u"Edwin"));
    fontsDb->setDefaultFont(Font::Type::Text, FontDataKey(u"Edwin"));
    fontsDb->setDefaultFont(Font::Type::Tablature, FontDataKey(u"FreeSans"));
    fontsDb->setDefaultFont(Font::Type::MusicSymbolText, FontDataKey(u"Bravura Text"));
    fontsDb->setDefaultFont(Font::Type::MusicSymbol, FontDataKey(u"Bravura"));
    musicFonts->setFallbackFont("Bravura");

    Smufl::init();
    musicFonts->loadAllFonts();

    DefaultStyle::instance()->init({}, {}, configuration->defaultPageSize());
    StaffType::initStaffTypes(configuration->defaultColor());
    Drumset::initDrumset();
    FiguredBass::readConfigFile({});
    MScore::setNudgeStep(0.1);
    MScore::setNudgeStep10(1.0);
}

static void sendPage(MasterScore* score, size_t n)
{
    Page* page = score->pages().at(n);
    const double scale = 72.0 / mu::engraving::DPI;
    const RectF box = page->ldata()->bbox();
    std::printf("page %zu %.3f %.3f\n", n, box.width() * scale, box.height() * scale);

    Painter painter(std::make_shared<PathProvider>(outlines, scale), "page");
    rendering::IScoreRenderer::ScorePaintOptions options;
    options.fromPage = options.toPage = static_cast<int>(n);
    options.isPrinting = true;
    options.printPageBackground = false;
    options.deviceDpi = static_cast<int>(mu::engraving::DPI);
    GlobalInject<rendering::IScoreRenderer> renderer;
    renderer()->paintScore(&painter, score, options);
    std::printf("end\n");
}

int main(int, char** argv)
{
    // ":/fonts/..." is looked up below the data directory next to the program.
    const auto self = std::filesystem::canonical("/proc/self/exe");
    const auto startDir = std::filesystem::current_path();
    const auto dataDir = std::getenv("SCORE_ENGINE_DATA")
                         ? std::filesystem::path(std::getenv("SCORE_ENGINE_DATA")) : self.parent_path() / "data";
    if (chdir(dataDir.c_str()) != 0) {
        std::cerr << argv[0] << ": no data directory " << dataDir << std::endl;
        return 1;
    }

    // Standard output carries the protocol, so the library's log goes to standard error.
    const int protocol = dup(STDOUT_FILENO);
    dup2(STDERR_FILENO, STDOUT_FILENO);
    std::fflush(stdout);
    auto toProtocol = [&](auto&& body) {
        std::fflush(stdout);
        dup2(protocol, STDOUT_FILENO);
        body();
        std::fflush(stdout);
        dup2(STDERR_FILENO, STDOUT_FILENO);
    };

    ContextPtr ctx = std::make_shared<Context>(1);
    setUp(ctx);

    std::shared_ptr<EngravingProject> project;
    std::string line;
    while (std::getline(std::cin, line)) {
        if (line == "quit") {
            break;
        }
        if (line.rfind("open ", 0) == 0) {
            const std::filesystem::path given = line.substr(5);
            const std::string path = (given.is_absolute() ? given : startDir / given).string();
            project = EngravingProject::create(ctx);
            const Ret ret = compat::loadMsczOrMscx(project, path, true);
            if (!ret) {
                project.reset();
                toProtocol([&] { std::printf("error cannot load the score (%d)\n", ret.code()); });
                continue;
            }
            project->setupMasterScore(true);
            toProtocol([&] { std::printf("score %zu\n", project->masterScore()->pages().size()); });
        } else if (line.rfind("page ", 0) == 0) {
            const size_t n = std::strtoul(line.c_str() + 5, nullptr, 10);
            if (!project || n >= project->masterScore()->pages().size()) {
                toProtocol([] { std::printf("error no such page\n"); });
                continue;
            }
            toProtocol([&] { sendPage(project->masterScore(), n); });
        } else {
            toProtocol([] { std::printf("error unknown command\n"); });
        }
    }
    std::_Exit(0); // no orderly teardown of the library's globals yet
}
