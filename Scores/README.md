# Scores (prototype)

Shows MuseScore scores. It draws; a separate program, `score-engine`, loads and
lays them out with MuseScore's engraving library.

* The application (this directory) is BSD-2-Clause and uses no MuseScore code.
* `Engine/` is GPL-3.0-only. It is run as its own process and spoken to over
  the plain text protocol in `Engine/PROTOCOL.md`.

Build the engine from a MuseScore source tree with its `muse` and `muse_deps`
submodules, then the application:

    cmake -S Engine -B /var/tmp/score-engine -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
      -DMUSESCORE_DIR=/path/to/MuseScore
    make -C /var/tmp/score-engine -j4 score-engine
    gmake
    openapp ./Scores.app -ScoreEngine /var/tmp/score-engine/score-engine

Not done yet: editing, playback, pictures embedded in a score, clipping, and
reading from the engine without blocking the interface.
