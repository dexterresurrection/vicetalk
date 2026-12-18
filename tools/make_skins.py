#!/usr/bin/env python3
"""12 themes of the design kit (tokens/skins.json — the Vice Me set, owner 15.12.2026: «все программы к единому виду»)
as Telegram themes for Talk Android:

    tools/make_skins.py <Telegram-Android checkout> <wallpapers dir: <skin id>.jpg> [tokens/skins.json]

Writes
  android/overlay/TMessagesProj/src/main/assets/<asset>.attheme — every colour of Telegram's night / day theme mapped
      onto the skin (header = sky, accent = accent, lists = glass, texts = text / dim, bubbles from glass and accent),
      key texts checked for contrast ≥ 4.5:1 (as the kit checks its text on glass) and moved towards black / white
      until they pass; the chat wallpaper = sky + scene of the skin, still (rendered by the kit's own cv-skins.js,
      tools/skins/render.mjs), embedded as WPS…WPE (Telegram reads it from the asset, no chat_wallpaper colour);
  android/skins.json — the table for apply.py (ThemeInfo entries in Theme.java) and uk.zjd.tgx.SkinThemes;
  android/overlay/…/uk/zjd/tgx/SkinThemes.java — the same table in Java (generated, do not edit).

The list glass (SkinBackdrop: live sky behind the chat list) is the skin's glass with the lowest alpha at which the
chat names and previews keep 4.5:1 over every pixel of the still sky + scene."""
import colorsys
import io
import json
import os
import re
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ASSETS = os.path.join(ROOT, 'android/overlay/TMessagesProj/src/main/assets')
JAVA = os.path.join(ROOT, 'android/overlay/TMessagesProj/src/main/java/uk/zjd/tgx/SkinThemes.java')
TABLE = os.path.join(ROOT, 'android/skins.json')

# Telegram theme key (ThemeInfo.name, kept in mainconfig «theme») and asset of every skin. Vice Night / Vice Day keep
# their 0.1.x keys and files: people who chose them stay on them.
KEYS = {
    'vice-night': ('Vice Night', 'vice_night.attheme'),
    'vice-day': ('Vice Day', 'vice_day.attheme'),
    'vice-sunset': ('Vice Sunset', 'tgx_skin_vice_sunset.attheme'),
    'vice-ocean': ('Vice Ocean', 'tgx_skin_vice_ocean.attheme'),
    'vice-noir': ('Neon Noir', 'tgx_skin_vice_noir.attheme'),
    'vice-tropics': ('Vice Tropics', 'tgx_skin_vice_tropics.attheme'),
    'vice-xmas-night': ('Vice New Year Night', 'tgx_skin_vice_xmas_night.attheme'),
    'vice-xmas-day': ('Vice New Year Day', 'tgx_skin_vice_xmas_day.attheme'),
    'dark': ('Matrix', 'tgx_skin_matrix.attheme'),
    'ff7': ('Classic RPG', 'tgx_skin_rpg.attheme'),
    'xmas-night': ('New Year Night', 'tgx_skin_xmas_night.attheme'),
    'xmas-day': ('New Year Day', 'tgx_skin_xmas_day.attheme'),
}


def hx(s):
    s = s.lstrip('#')
    if len(s) == 8:
        s = s[2:]
    return tuple(int(s[i:i + 2], 16) / 255 for i in (0, 2, 4))


def alpha_of(s):
    s = s.lstrip('#')
    return int(s[:2], 16) / 255 if len(s) == 8 else 1.0


def argb(v):
    v &= 0xFFFFFFFF
    return (v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255


def to_int(a, r, g, b):
    v = (a << 24) | (round(min(1, max(0, r)) * 255) << 16) | (round(min(1, max(0, g)) * 255) << 8) | round(min(1, max(0, b)) * 255)
    return v - (1 << 32) if v & 0x80000000 else v


def rgb_of(v):
    _, r, g, b = argb(v)
    return r / 255, g / 255, b / 255


def lum(c):
    def f(x):
        return x / 12.92 if x <= .03928 else ((x + .055) / 1.055) ** 2.4
    return .2126 * f(c[0]) + .7152 * f(c[1]) + .0722 * f(c[2])


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + .05) / (lb + .05)


def mix(a, b, t):
    """a → b by t (0 = a)."""
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def readable(fg, bg, need=4.5):
    """fg moved towards black or white (whichever side is away from bg) until it reaches the contrast."""
    if contrast(fg, bg) >= need:
        return fg
    target = (0, 0, 0) if lum(bg) > .18 else (1, 1, 1)
    for i in range(1, 41):
        c = mix(fg, target, i / 40)
        if contrast(c, bg) >= need:
            return c
    return target


def palette(s):
    dark = s['dark']
    sky = [hx(c) for c in s['sky']]
    glass = hx(s['glass'])
    text, dim, accent = hx(s['text']), hx(s['dim']), hx(s['accent'])
    p = {'dark': dark, 'sky': sky, 'glass': glass, 'text': text, 'dim': dim, 'accent': accent, 'accent2': hx(s['accent2']),
         'on_accent': (11 / 255, 6 / 255, 22 / 255) if dark else (1, 1, 1)}
    if dark:
        p['base'] = glass                               # lists, panels: the glass of the skin, opaque
        p['raised'] = mix(glass, text, .09)             # cards, incoming bubbles, dialogs
        p['deep'] = mix(sky[0], glass, .35)             # grey backgrounds between sections
        p['header'] = mix(sky[1], glass, .25)
    else:
        p['base'] = glass
        p['raised'] = mix(glass, (1, 1, 1), .6)
        p['deep'] = mix(glass, sky[0], .10)
        p['header'] = sky[0]
    return p


def convert(key, v, p):
    """A colour of Telegram's own night/day theme → the skin (as tools/make_themes.py did for Vice Night/Day)."""
    a, r8, g8, b8 = argb(v)
    r, g, b = r8 / 255, g8 / 255, b8 / 255
    h, s, val = colorsys.rgb_to_hsv(r, g, b)
    hd = h * 360
    dark = p['dark']
    fg = bool(re.search(r'Text|Icon|Title|Link|Check|Arrow|Placeholder|Hint', key))
    if s > .22 and 175 <= hd <= 265:                      # Telegram's blues (accents, links, bubbles) → the skin's accent
        ph, ps, pv = colorsys.rgb_to_hsv(*p['accent'])
        if fg:
            nv = min(1, val * 1.15 + .12) if dark else min(1, val)
            rr = colorsys.hsv_to_rgb(ph, min(1, ps * .95), max(nv, pv * .85) if dark else min(nv, pv))
        else:
            rr = colorsys.hsv_to_rgb(ph, min(1, ps), min(1, (val if dark else val * .95)) * (.72 if dark else .92) if val > .55 else val)
        return to_int(a, *rr)
    if s < .22:                                            # greys, black, white
        if dark:
            lo, base, raised = p['deep'], p['base'], p['raised']
            if val < .30:
                t = min(1, val / .30)
                rr = mix(lo, mix(base, raised, min(1, max(0, (t - .35) / .65))), 1 if t > .55 else t / .55)
            elif val < .55:
                rr = mix(raised, p['dim'], (val - .30) / .25)
            else:
                rr = mix(p['dim'], p['text'], min(1, (val - .55) / .4))
            return to_int(a, *rr)
        if val > .9:
            return to_int(a, *mix((r, g, b), p['base'], .35))
        if val < .45:
            return to_int(a, *mix(p['text'], (r, g, b), .18))
        return to_int(a, *mix((r, g, b), p['dim'], .22))
    return to_int(a, r, g, b)                              # greens, reds, yellows stay


def defaults(java):
    """Telegram's default colours (ThemeColors.java) → {name: int}."""
    src = open(java, encoding='utf-8').read()
    consts = {m.group(1): m.group(2) for m in re.finditer(r'public static final int (\w+) = (0x[0-9a-fA-F]+|-?\d+)', src)}
    names = dict(re.findall(r'colorKeysMap\.put\((key_\w+), "([^"]+)"\)', src))
    out = {}
    for m in re.finditer(r'defaultColors\[(key_\w+)\] = ([^;]+);', src):
        k, e = m.group(1), m.group(2).strip()
        e = consts.get(e, e)
        mm = re.fullmatch(r'(0x[0-9a-fA-F]+|-?\d+)', e)
        if not mm or k not in names:
            continue
        v = int(mm.group(1), 0) & 0xFFFFFFFF
        out[names[k]] = v - (1 << 32) if v & 0x80000000 else v
    return out


def explicit(p):
    """The colours the person looks at most: set from the skin, then checked."""
    o = {}
    base, raised, deep, text, dim, acc = p['base'], p['raised'], p['deep'], p['text'], p['dim'], p['accent']
    hdr = p['header']
    on_hdr = text if contrast(text, hdr) >= contrast((1, 1, 1), hdr) else (1, 1, 1)
    o.update({
        'windowBackgroundWhite': base, 'windowBackgroundGray': deep, 'windowBackgroundWhiteBlackText': text,
        'chats_name': text, 'chats_secretName': p['accent2'] if p['dark'] else text, 'chats_message': dim,
        'chats_message_threeLines': dim, 'chats_date': dim, 'chats_menuBackground': base,
        'actionBarDefault': hdr, 'actionBarDefaultTitle': on_hdr, 'actionBarDefaultIcon': on_hdr,
        'actionBarDefaultSubtitle': mix(on_hdr, hdr, .25), 'actionBarDefaultSearch': on_hdr,
        'actionBarDefaultSearchPlaceholder': mix(on_hdr, hdr, .4),
        'actionBarDefaultSubmenuBackground': raised, 'actionBarDefaultSubmenuItem': text,
        'actionBarDefaultSubmenuItemIcon': dim,
        'chat_inBubble': raised, 'chat_messageTextIn': text,
        'chat_messagePanelBackground': base, 'chat_messagePanelText': text, 'chat_messagePanelHint': dim,
        'dialogBackground': raised, 'dialogTextBlack': text, 'dialogTextGray': dim,
        'chats_unreadCounter': acc, 'chats_unreadCounterText': p['on_accent'],
        'chats_actionBackground': acc, 'chats_actionIcon': p['on_accent'],
        'featuredStickers_addButton': acc, 'featuredStickers_buttonText': p['on_accent'],
        'telegram_color_dialogsLogo': acc if contrast(acc, base) >= 3 else text,
    })
    for k in ('windowBackgroundWhiteGrayText', 'windowBackgroundWhiteGrayText2', 'windowBackgroundWhiteGrayText3',
              'windowBackgroundWhiteGrayText4', 'windowBackgroundWhiteGrayText5', 'windowBackgroundWhiteGrayText6',
              'windowBackgroundWhiteGrayText7', 'windowBackgroundWhiteGrayText8'):
        o[k] = dim
    # outgoing bubble: the accent on the glass, as strong as the text on it allows
    out = None
    for t in ([.40, .45, .5, .55, .6, .65, .7, .75] if p['dark'] else [.16, .2, .24, .28]):
        c = mix(base, acc, t) if p['dark'] else mix((1, 1, 1), acc, t)
        if contrast(text, c) >= 5:
            out = c
    out = out or (mix(base, acc, .3) if p['dark'] else mix((1, 1, 1), acc, .12))
    o.update({'chat_outBubble': out, 'chat_outBubbleGradient': out, 'chat_outBubbleGradient2': out,
              'chat_outBubbleGradient3': out, 'chat_outBubbleSelected': mix(out, text, .08),
              'chat_messageTextOut': text, 'chat_outTimeText': mix(text, out, .3), 'chat_outSentCheck': mix(text, out, .3),
              'chat_outSentCheckRead': mix(text, out, .1), 'chat_outViews': mix(text, out, .3),
              'chat_inTimeText': mix(text, raised, .4), 'chat_inViews': mix(text, raised, .4),
              'chat_messageLinkIn': readable(acc if p['dark'] else mix(acc, text, .2), raised),
              'chat_messageLinkOut': readable(text, out), 'chat_outReplyLine': text, 'chat_outReplyNameText': text,
              'chat_inReplyLine': acc, 'chat_inReplyNameText': readable(acc, raised)})
    for k in ('windowBackgroundWhiteBlueText', 'windowBackgroundWhiteBlueText2', 'windowBackgroundWhiteBlueText3',
              'windowBackgroundWhiteBlueText4', 'windowBackgroundWhiteBlueText5', 'windowBackgroundWhiteBlueText6',
              'windowBackgroundWhiteBlueText7', 'windowBackgroundWhiteBlueHeader', 'windowBackgroundWhiteLinkText',
              'chats_nameMessage', 'chats_nameMessage_threeLines', 'chats_actionMessage', 'chats_attachMessage'):
        o[k] = readable(acc, base)
    return o


# what must be readable (fg, bg, minimum)
CHECKS = [('windowBackgroundWhiteBlackText', 'windowBackgroundWhite', 4.5), ('windowBackgroundWhiteGrayText', 'windowBackgroundWhite', 4.5),
          ('chats_name', 'windowBackgroundWhite', 4.5), ('chats_message', 'windowBackgroundWhite', 4.5),
          ('chat_messageTextIn', 'chat_inBubble', 4.5), ('chat_messageTextOut', 'chat_outBubble', 4.5),
          ('chat_messageLinkIn', 'chat_inBubble', 4.5), ('chat_messageLinkOut', 'chat_outBubble', 4.5),
          ('actionBarDefaultTitle', 'actionBarDefault', 4.5), ('chats_unreadCounterText', 'chats_unreadCounter', 4.5),
          ('chats_actionIcon', 'chats_actionBackground', 3), ('featuredStickers_buttonText', 'featuredStickers_addButton', 4.5),
          ('dialogTextBlack', 'dialogBackground', 4.5), ('dialogTextGray', 'dialogBackground', 4.5),
          ('chat_messagePanelText', 'chat_messagePanelBackground', 4.5), ('windowBackgroundWhiteBlueText4', 'windowBackgroundWhite', 4.5),
          ('chat_inTimeText', 'chat_inBubble', 3), ('chat_outTimeText', 'chat_outBubble', 3)]


def list_glass(s, p, wall):
    """Lowest alpha of the glass over the still sky + scene at which names and previews keep 4.5:1 everywhere."""
    if wall is None:
        return int(round(alpha_of(s['glass']) * 255))
    im = Image.open(wall).convert('RGB').resize((90, 180), Image.BOX)
    px = list(im.getdata())
    g = [c * 255 for c in p['glass']]
    fgs = [p['text'], p['dim']]
    for a in range(140, 256, 4):                         # 0.55 … 1.0
        t = a / 255
        ok = True
        for q in px:
            c = tuple((g[i] * t + q[i] * (1 - t)) / 255 for i in range(3))
            if any(contrast(f, c) < 4.5 for f in fgs):
                ok = False
                break
        if ok:
            return a
    return 255


def main():
    tg, walls = sys.argv[1], sys.argv[2]
    tokens = json.load(open(sys.argv[3] if len(sys.argv) > 3 else '/root/cloudvpn-design/tokens/skins.json'))
    tgm = os.path.join(tg, 'TMessagesProj/src/main')
    dflt = defaults(os.path.join(tgm, 'java/org/telegram/ui/ActionBar/ThemeColors.java'))
    table, bad = [], []
    for order, s in enumerate(tokens['skins']):
        p = palette(s)
        key, asset = KEYS[s['id']]
        src = os.path.join(tgm, 'assets', 'night.attheme' if s['dark'] else 'day.attheme')
        vals = {}
        for line in open(src, encoding='utf-8'):
            m = re.match(r'^([A-Za-z_0-9]+)=(-?\d+)\s*$', line.strip())
            if m:
                vals[m.group(1)] = convert(m.group(1), int(m.group(2)), p)
        for k, v in dflt.items():                          # keys the base theme leaves at Telegram's defaults
            if k in vals or v in (0, -1):
                continue
            _, r, g, b = argb(v)
            hue, sat, _ = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if not s['dark'] or (sat > .30 and 175 <= hue * 360 <= 265):
                vals[k] = convert(k, v, p)
        for k, c in explicit(p).items():
            vals[k] = to_int(255, *c)
        for k in [k for k in vals if k.startswith('chat_wallpaper')]:   # the wallpaper is the picture below
            del vals[k]
        for fg, bgk, need in CHECKS:                       # make it readable, then report
            if fg in vals and bgk in vals:
                f, b = rgb_of(vals[fg]), rgb_of(vals[bgk])
                if contrast(f, b) < need:
                    vals[fg] = to_int(255, *readable(f, b, need))
                cr = contrast(rgb_of(vals[fg]), b)
                if cr < need:
                    bad.append((s['id'], fg, bgk, round(cr, 2)))
        body = ''.join(f'{k}={v}\n' for k, v in vals.items())
        wall = os.path.join(walls, s['id'] + '.jpg')
        wall = wall if os.path.exists(wall) else None
        data = body.encode()
        if wall:
            data += b'WPS\n' + open(wall, 'rb').read() + b'\nWPE\n'
        open(os.path.join(ASSETS, asset), 'wb').write(data)
        ga = list_glass(s, p, wall)
        gl = (ga << 24) | (to_int(255, *p['glass']) & 0xFFFFFF)
        table.append({'id': s['id'], 'key': key, 'asset': asset, 'dark': s['dark'], 'sort': 5 + order,
                      'preview_bg': vals['windowBackgroundWhite'] & 0xFFFFFFFF, 'preview_in': vals['chat_inBubble'] & 0xFFFFFFFF,
                      'preview_out': vals['chat_outBubble'] & 0xFFFFFFFF, 'list_glass': gl, 'ru': s['ru'], 'en': s['en']})
        mins = {fg: round(contrast(rgb_of(vals[fg]), rgb_of(vals[bgk])), 1) for fg, bgk, _ in CHECKS if fg in vals and bgk in vals}
        print(f"{s['id']:16} {key:20} {len(vals)} colours, wallpaper {'yes' if wall else 'NO'}, list glass alpha {ga}/255, "
              f"min text {min(mins.values())}:1, {len(data) // 1024} KB")
    json.dump(table, open(TABLE, 'w'), ensure_ascii=False, indent=1)
    rows = ',\n'.join(f'            {{"{t["id"]}", "{t["key"]}"}}' for t in table)
    glass = ', '.join(f'0x{t["list_glass"]:08X}' for t in table)
    open(JAVA, 'w').write(f'''/*
 * Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN.
 * Licensed under GNU GPL v. 2 or later, like the Telegram for Android sources it is based on.
 *
 * GENERATED by tools/make_skins.py from the design kit's tokens/skins.json — do not edit.
 */
package uk.zjd.tgx;

/** The 12 skins of the kit as Telegram themes: skin id ↔ Telegram theme key, and the glass of the chat list. */
public final class SkinThemes {{
    /** skin id (CvSkin.id), Telegram theme key (ThemeInfo.name, mainconfig «theme»). */
    public static final String[][] KEYS = {{
{rows}
    }};
    /** Glass over the live sky behind the chat list (ARGB; alpha = the lowest that keeps names and previews 4.5:1). */
    public static final int[] LIST_GLASS = {{{glass}}};

    private SkinThemes() {{
    }}

    public static int index(String themeKey) {{
        for (int i = 0; i < KEYS.length; i++) {{
            if (KEYS[i][1].equals(themeKey)) {{
                return i;
            }}
        }}
        return -1;
    }}

    public static int indexOfSkin(String id) {{
        for (int i = 0; i < KEYS.length; i++) {{
            if (KEYS[i][0].equals(id)) {{
                return i;
            }}
        }}
        return -1;
    }}
}}
''')
    if bad:
        print('LOW CONTRAST:', bad)
        sys.exit(1)
    print('ok:', len(table), 'themes →', ASSETS)


if __name__ == '__main__':
    main()
