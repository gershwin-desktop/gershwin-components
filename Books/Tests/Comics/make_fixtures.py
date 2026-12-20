#!/usr/bin/env python3
"""Writes the comic fixtures the test and the live check read: a CBZ, a
CBR (RAR5, stored files, written by hand so no rar program is needed) and a
CB7 (7z).  Usage: make_fixtures.py OUTDIR"""
import os, struct, subprocess, sys, zlib, zipfile

def png(w, h, rgb):
    raw = b''.join(b'\x00' + bytes(rgb) * w for _ in range(h))
    def chunk(t, d):
        c = struct.pack('>I', len(d)) + t + d
        return c + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))

def vint(n):
    out = bytearray()
    while True:
        b = n & 0x7f
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)

def rar5(files):
    out = b'Rar!\x1a\x07\x01\x00'
    def block(htype, flags, extra_hdr, data=b''):
        body = vint(htype) + vint(flags) + extra_hdr
        hdr = vint(len(body)) + body
        return struct.pack('<I', zlib.crc32(hdr) & 0xffffffff) + hdr
    # main header
    body = vint(1) + vint(0) + vint(0)
    hdr = vint(len(body)) + body
    out += struct.pack('<I', zlib.crc32(hdr) & 0xffffffff) + hdr
    for name, data in files:
        n = name.encode()
        # file header: flags(0x2 = data area), data size, file flags, unpacked size, attrs, [crc], comp info, host os, name
        body = (vint(2) + vint(0x2) + vint(len(data)) + vint(0x4) + vint(len(data)) + vint(0o100644)
                + struct.pack('<I', zlib.crc32(data) & 0xffffffff) + vint(0) + vint(1)
                + vint(len(n)) + n)
        hdr = vint(len(body)) + body
        out += struct.pack('<I', zlib.crc32(hdr) & 0xffffffff) + hdr + data
    body = vint(5) + vint(0) + vint(0)
    hdr = vint(len(body)) + body
    out += struct.pack('<I', zlib.crc32(hdr) & 0xffffffff) + hdr
    return out

def main(outdir):
    os.makedirs(outdir, exist_ok=True)
    pages = [('page1.png', png(300, 450, (200, 40, 40))),
             ('page10.png', png(300, 450, (40, 40, 200))),
             ('page2.png', png(300, 450, (40, 160, 40))),
             ('spread.png', png(600, 450, (200, 160, 40)))]
    junk = [('__MACOSX/._page1.png', b'junk'), ('.hidden.png', b'junk'),
            ('Thumbs.db', b'junk'), ('ComicInfo.xml', b'<ComicInfo><Title> Test Issue </Title></ComicInfo>')]
    with zipfile.ZipFile(os.path.join(outdir, 'sample.cbz'), 'w', zipfile.ZIP_DEFLATED) as z:
        for n, d in pages + junk:
            z.writestr(n, d)
    with open(os.path.join(outdir, 'sample.cbr'), 'wb') as f:
        f.write(rar5(pages + junk))
    # a ZIP named .cbr, as many are
    with zipfile.ZipFile(os.path.join(outdir, 'zipinside.cbr'), 'w') as z:
        for n, d in pages:
            z.writestr(n, d)
    with open(os.path.join(outdir, 'empty.cbz'), 'wb') as f:
        with zipfile.ZipFile(f, 'w') as z:
            z.writestr('readme.txt', b'no pages')
    open(os.path.join(outdir, 'garbage.cbz'), 'wb').write(b'not an archive' * 100)
    d7 = os.path.join(outdir, 'sample.cb7')
    if os.path.exists(d7):
        os.remove(d7)
    tmp = os.path.join(outdir, 'src7')
    os.makedirs(tmp, exist_ok=True)
    for n, d in pages:
        open(os.path.join(tmp, n), 'wb').write(d)
    subprocess.check_call(['7z', 'a', '-bd', '-y', d7 + '.7z', tmp + '/*'], stdout=subprocess.DEVNULL)
    os.rename(d7 + '.7z', d7)

main(sys.argv[1])
