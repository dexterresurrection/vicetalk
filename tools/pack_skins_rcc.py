#!/usr/bin/env python3
"""skins.rcc — the 12 skins of Talk Windows as a Qt binary resource next to CloudTalk.exe (tools/release-windows.sh):

    tools/pack_skins_rcc.py <out skins.rcc> [desktop/skins]

:/gui/tgx/skins/<id>.tdesktop-theme (zip: colors.tdesktop-theme + background.jpg, what Telegram reads for its own themes),
<id>-cover.jpg (first screen), <id>-card.jpg (the sheet «Оформление»). The prefix :/gui/ makes them Telegram's built-in
themes (Window::Theme::IsEmbeddedTheme). The same input gives the same bytes. Format: qrc.cpp of Qt, version 1."""
import io
import os
import re
import struct
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))


def qt_hash(name):
    h = 0
    for u in struct.unpack('>%dH' % len(name), name.encode('utf-16-be')):
        h = ((h << 4) + u) & 0xFFFFFFFF
        h ^= (h & 0xF0000000) >> 23
        h &= 0x0FFFFFFF
    return h


def theme(palette, wall):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w') as z:
        for name, data, method in (('colors.tdesktop-theme', palette, zipfile.ZIP_DEFLATED), ('background.jpg', wall, zipfile.ZIP_STORED)):
            z.writestr(zipfile.ZipInfo(name, (2026, 12, 18, 0, 0, 0)), data, method)
    return buf.getvalue()


def rcc(files):
    """{'a/b/c': bytes} → a binary resource."""
    root = {}
    for path, data in files.items():
        node = root
        *dirs, leaf = path.split('/')
        for d in dirs:
            node = node.setdefault(d, {})
        node[leaf] = data
    names, offsets, blob = bytearray(), {}, bytearray()

    def name_at(n):
        if n not in offsets:
            offsets[n] = len(names)
            names.extend(struct.pack('>HI', len(n), qt_hash(n)) + n.encode('utf-16-be'))
        return offsets[n]

    entries, queue = [['', root, 0]], [0]          # breadth first: children of a folder stand together, sorted by hash
    while queue:
        e = entries[queue.pop(0)]
        if isinstance(e[1], dict):
            e[2] = len(entries)
            for n in sorted(e[1], key=lambda k: (qt_hash(k), k)):
                queue.append(len(entries))
                entries.append([n, e[1][n], 0])
    tree = bytearray()
    for n, value, first in entries:
        at = name_at(n) if n else 0
        if isinstance(value, dict):
            tree += struct.pack('>IHII', at, 2, len(value), first)
        else:
            tree += struct.pack('>IHHHI', at, 0, 0, 1, len(blob))   # flags, any country, language C
            blob += struct.pack('>I', len(value)) + value
    head = 20
    return b'qres' + struct.pack('>IIII', 1, head + len(blob) + len(names), head, head + len(blob)) + bytes(blob) + bytes(names) + bytes(tree)


def main():
    out = sys.argv[1]
    src = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(HERE), 'desktop/skins')
    table = open(os.path.join(os.path.dirname(HERE), 'desktop/overlay/Telegram/SourceFiles/tgx/tgx_skins_data.h'), encoding='utf-8').read()
    ids = re.findall(r'^\t\{ "([a-z0-9-]+)"', table, re.M)
    if len(ids) != 12:
        sys.exit(f'{len(ids)} skins in tgx_skins_data.h, want 12')
    read = lambda n: open(os.path.join(src, n), 'rb').read()   # noqa: E731
    files = {}
    for i in ids:
        t = theme(read(i + '.palette'), read(i + '.jpg'))
        if len(t) > 5 * 1024 * 1024:
            sys.exit(f'{i}: theme file over 5 MB')             # Telegram's limit
        files[f'gui/tgx/skins/{i}.tdesktop-theme'] = t
        for kind in ('cover', 'card'):
            files[f'gui/tgx/skins/{i}-{kind}.jpg'] = read(f'{i}-{kind}.jpg')
    data = rcc(files)
    open(out, 'wb').write(data)
    print(f'{out}: {len(files)} files, {len(data) // 1024} KB')


if __name__ == '__main__':
    main()
