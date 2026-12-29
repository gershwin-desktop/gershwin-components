#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Lays out MuseScore's Qt resources as plain files: mkdata.py <musescore> <out>.

Without Qt there is no resource system, so ":/fonts/..." is opened as a
relative path. The engine changes into <out>, which holds a directory ":"."""
import os, shutil, sys, xml.etree.ElementTree as ET

src = os.path.join(sys.argv[1], "src/engraving")
fonts = os.path.join(src, "data/fonts")
qrcs = [os.path.join(src, "engraving.qrc")]
qrcs += [os.path.join(fonts, n) for n in sorted(os.listdir(fonts)) if n.endswith(".qrc")]
for qrc in qrcs:
    for res in ET.parse(qrc).getroot().iter("qresource"):
        for f in res.iter("file"):
            dst = os.path.join(sys.argv[2], ":", res.get("prefix", "/").strip("/"),
                               f.get("alias", f.text))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(os.path.join(os.path.dirname(qrc), f.text), dst)
