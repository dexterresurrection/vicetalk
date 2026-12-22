#!/usr/bin/env python3
"""12 themes of the design kit (tokens/skins.json — the Vice Me set, owner 15.12.2026: «все программы к единому виду»)
as Telegram Desktop themes for Talk Windows (the Android twin: tools/make_skins.py):

    tools/make_skins_desktop.py <tdesktop checkout> <lib_ui colors.palette> <pictures dir> [tokens/skins.json]

pictures dir: <id>.jpg (chat wallpaper), <id>-cover.jpg, <id>-card.jpg from tools/skins/render-desktop.mjs.
Writes
  desktop/skins/<id>.palette          every colour of Telegram Desktop's palette for the skin (header, lists, bubbles and
      accents from the kit; the rest is Telegram's night / day theme turned to the skin's accent); every text/background
      pair of CHECKS is measured (WCAG) and moved towards black / white until it passes — texts 4.5:1, icons 3:1;
  desktop/skins/<id>{,-cover,-card}.jpg  the pictures;
  desktop/overlay/Telegram/SourceFiles/tgx/tgx_skins_data.h  the table of the skins for tgx_skins.cpp.
tools/pack_skins_rcc.py makes skins.rcc of them: the file next to CloudTalk.exe (installer), so colours and pictures can
be corrected without building the exe again."""
import json
import os
import re
import shutil
import sys
import zipfile

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from make_skins import colorsys, contrast, hx, lum, mix, palette as skin_palette  # noqa: E402

OUT = os.path.join(ROOT, 'desktop/skins')
HEADER = os.path.join(ROOT, 'desktop/overlay/Telegram/SourceFiles/tgx/tgx_skins_data.h')
W, K = (1., 1., 1.), (0., 0., 0.)
TEXT, ICON = 4.6, 3.1     # aimed at; after rounding to 8 bits a channel at least 4.5 and 3.0 must be left (SLACK)
SLACK = .1

# the first screen's cover is a band of the wallpaper where the sun / skyline is (top of the band, px of 1200); the other
# skins have their scene low enough for the cover drawn on its own
COVER_BAND = {'vice-night': 330, 'vice-sunset': 400, 'vice-ocean': 400, 'vice-noir': 330, 'dark': 60, 'ff7': 420}

# Telegram's fixed colours: calls, the media viewer, toasts, covers — their own dark panels with white texts on them
KEEP = re.compile(r'^(call(Bg|Icon|Answer|Hangup|Mute|Name|Status)|groupCall|mediaview(?!File)|toast|important|youtube|video|'
                  r'msgDateImg|wallet|credits|currency|premium|statisticsChartLine|outdate|photo|songCover|mapPoint|imageBg|'
                  r'trayCounter|historyPeer\dUserpic|settingsIcon|slideFade|stickerPan|stickerPreview|searchedText|layerBg|'
                  r'radialBg|titleButtonCloseBg(Active)?Over|historyForwardChoose|botKb(Inline)?(Primary|Danger|Success)|'
                  r'historyFileThumb|historyVideo|overviewCheckBg$|spell|msgBotKb(Over|Ripple))')


def rgba(v):
    v = v.lstrip('#')
    a = int(v[6:8], 16) / 255 if len(v) == 8 else 1.
    return tuple(int(v[i:i + 2], 16) / 255 for i in (0, 2, 4)) + (a,)


def hexa(c, a=None):
    a = a if a is not None else (c[3] if len(c) > 3 else 1.)
    s = '#' + ''.join(f'{round(min(1, max(0, x)) * 255):02x}' for x in c[:3])
    return s if a >= .9999 else s + f'{round(a * 255):02x}'


def over(c, bg):
    """c (with alpha) painted over the opaque bg."""
    a = c[3] if len(c) > 3 else 1.
    return tuple(x * a + y * (1 - a) for x, y in zip(c[:3], bg[:3]))


def towards(c, bgs, need):
    """c moved to black or white (whichever gets there sooner) until it reads on every bg."""
    if all(contrast(c, b) >= need for b in bgs):
        return c
    best = None
    for target in (W, K):
        for i in range(1, 101):
            m = mix(c, target, i / 100)
            if all(contrast(m, b) >= need for b in bgs):
                if best is None or i < best[0]:
                    best = (i, m)
                break
    return best[1] if best else (W if lum(bgs[0]) < .18 else K)


def under(bg, fg, need, dark_side=None):
    """The fill bg moved away from its text fg until the text reads."""
    target = dark_side or (K if lum(fg) > lum(bg) else W)
    for i in range(0, 101):
        m = mix(bg, target, i / 100)
        if contrast(fg, m) >= need:
            return m
    return target


def read_palette(path):
    """colors.palette of lib_ui → [(key, value or key, fallback or None)] in its order."""
    out = []
    for line in open(path, encoding='utf-8'):
        m = re.match(r'^([a-zA-Z0-9]+):\s*([^;|]+?)\s*(?:\|\s*([a-zA-Z0-9]+)\s*)?;', line)
        if m:
            out.append((m.group(1), m.group(2).strip(), m.group(3)))
    return out


def read_theme(path):
    t = zipfile.ZipFile(path).read('colors.tdesktop-theme').decode()
    t = re.sub(r'//[^\n]*', '', re.sub(r'/\*.*?\*/', '', t, flags=re.S))
    return dict(re.findall(r'([a-zA-Z0-9]+)\s*:\s*([#a-zA-Z0-9]+)\s*;', t))


def resolve(pal, theme):
    """Every key → (colour of Telegram's base theme, its parent key or None). Parent: the key it takes the colour from."""
    col, parent = {}, {}
    for key, value, fallback in pal:
        v = theme.get(key)
        link = value if not value.startswith('#') else fallback
        if v is None:
            if not value.startswith('#'):
                v = value
            elif fallback and fallback in theme:
                v = fallback
            else:
                v = value
        seen = 0
        while not v.startswith('#'):
            seen += 1
            if seen > 20:
                sys.exit(f'loop at {key}')
            v = theme.get(v) if v in theme else (hexa(col[v]) if v in col else None)
            if v is None:
                sys.exit(f'{key}: no value')
        col[key] = rgba(v)
        parent[key] = link if link and link in col and hexa(col[link]) == hexa(col[key]) else None
    return col, parent


def convert(key, c, p):
    """A colour of Telegram's night / day theme → the skin (the rule of make_skins.convert)."""
    r, g, b, a = c
    h, s, v = colorsys.rgb_to_hsv(r, g, b)
    dark, hd = p['dark'], h * 360
    if s > .22 and 175 <= hd <= 265:
        fg = bool(re.search(r'(Fg|Icon|Color)', key))
        ph, ps, pv = colorsys.rgb_to_hsv(*p['accent'])
        if fg:
            nv = max(min(1, v * 1.15 + .12), pv * .85) if dark else min(v, pv)
            return colorsys.hsv_to_rgb(ph, min(1, ps * .95), nv) + (a,)
        if dark:
            return mix(p['base'], p['accent'], min(.6, v * .75)) + (a,)
        return mix(W, p['accent'], min(1, s * 1.2)) + (a,)
    if s < .22 or (dark and v < .35):
        if dark:
            if v < .30:
                return mix(p['deep'], p['raised'], min(1, v / .30)) + (a,)
            if v < .55:
                return mix(p['raised'], p['dim'], (v - .30) / .25) + (a,)
            return mix(p['dim'], p['text'], min(1, (v - .55) / .4)) + (a,)
        if v > .9:
            return mix(p['base'], p['text'], (1 - v) * .9) + (a,)
        if v < .45:
            return mix(p['text'], (r, g, b), .18) + (a,)
        return mix((r, g, b), p['dim'], .3) + (a,)
    return c


def explicit(p, s, wall):
    """What the person looks at: set from the skin."""
    dark, base, raised, deep = p['dark'], p['base'], p['raised'], p['deep']
    text, dim, acc, acc2, on_acc = p['text'], p['dim'], p['accent'], p['accent2'], p['on_accent']
    tint = lambda t: mix(base, text, t)                                                     # noqa: E731
    hover, ripple = tint(.07 if dark else .05), tint(.13 if dark else .10)
    shade = deep if dark else mix(base, p['sky'][0], .14)                                   # between sections, search
    fill = under(acc, W, TEXT, K)                                                           # accent under white texts
    btn = under(acc, on_acc, TEXT) if dark else under(acc, W, TEXT, K)                      # buttons, counters
    btn_fg = on_acc if dark else W
    link = towards(acc, [base, hover, raised, shade], TEXT)
    soft = towards(dim, [base, hover, shade, raised], TEXT)
    good = towards(hx('#4ED071') if dark else hx('#1E8A3B'), [base, raised], TEXT)
    bad = towards(hx('#FF6470') if dark else hx('#C62F3B'), [base, hover, raised], TEXT)
    # the open chat in the list
    if dark:
        active = base
        for i in range(60, 10, -2):
            active = mix(base, acc, i / 100)
            if contrast(text, active) >= 5.5:
                break
        active_fg = text
    else:
        active, active_fg = fill, W
    active_soft = towards(mix(active_fg, active, .18), [active], TEXT)
    # bubbles
    if dark:
        out = base
        for i in range(75, 20, -5):
            out = mix(base, acc, i / 100)
            if contrast(text, out) >= 5.5:
                break
        out_sel = under(mix(out, acc, .18), text, TEXT, K)
        in_sel = under(mix(raised, acc, .30), text, TEXT, K)
    else:
        out = under(mix(W, acc, .20), text, 7, W)
        out_sel, in_sel = under(mix(W, acc, .36), text, TEXT, W), under(mix(raised, acc, .18), text, TEXT, W)
    out_soft = towards(mix(text, out, .28), [out, out_sel], TEXT)
    in_soft = towards(dim, [raised, in_sel], TEXT)
    in_link, out_link = towards(acc, [raised, in_sel], TEXT), towards(mix(acc, text, .45 if dark else .1), [out, out_sel], TEXT)
    in_mono, out_mono = towards(acc2, [raised, in_sel], TEXT), towards(mix(acc2, text, .3), [out, out_sel], TEXT)
    muted = under(mix(dim, base, .12), btn_fg, TEXT)
    title = p['header'] if dark else mix(base, p['sky'][0], .30)
    title_soft = towards(dim, [title, shade], TEXT)
    side = mix(deep, K, .25) if dark else mix(base, p['sky'][0], .22)
    side_active = mix(side, acc, .22)
    side_fg, side_fg_active = towards(dim, [side, side_active], TEXT), towards(acc, [side, side_active], TEXT)
    o = {
        'windowBg': base, 'windowFg': text, 'windowBgOver': hover, 'windowBgRipple': ripple, 'windowFgOver': text,
        'windowSubTextFg': soft, 'windowSubTextFgOver': soft, 'windowBoldFg': text, 'windowBoldFgOver': text,
        'windowBgActive': fill, 'windowFgActive': W, 'windowActiveTextFg': link, 'windowShadowFg': K,
        'windowShadowFgFallback': base, 'shadowFg': K + (.34 if dark else .12,),
        'activeButtonBg': btn, 'activeButtonBgOver': mix(btn, W if dark else K, .08), 'activeButtonBgRipple': mix(btn, W if dark else K, .16),
        'activeButtonFg': btn_fg, 'activeButtonFgOver': btn_fg, 'activeButtonSecondaryFg': towards(mix(btn_fg, btn, .15), [btn], TEXT),
        'activeLineFg': towards(acc, [base], ICON), 'activeLineFgError': bad,
        'lightButtonBg': base, 'lightButtonBgOver': mix(base, acc, .10), 'lightButtonBgRipple': mix(base, acc, .18),
        'lightButtonFg': towards(link, [mix(base, acc, .18), base], TEXT),
        'attentionButtonFg': bad, 'attentionButtonFgOver': towards(bad, [mix(base, bad, .14)], TEXT),
        'attentionButtonBgOver': mix(base, bad, .14), 'attentionButtonBgRipple': mix(base, bad, .22),
        'menuBg': base, 'menuBgOver': hover, 'menuBgRipple': ripple, 'menuIconFg': soft, 'menuIconFgOver': text,
        'menuSubmenuArrowFg': soft, 'menuFgDisabled': mix(dim, base, .45), 'menuSeparatorFg': tint(.10),
        'scrollBarBg': text + (.33,), 'scrollBarBgOver': text + (.48,), 'scrollBg': text + (.10,), 'scrollBgOver': text + (.17,),
        'smallCloseIconFg': soft, 'smallCloseIconFgOver': text, 'placeholderFg': soft, 'placeholderFgActive': soft,
        'inputBorderFg': mix(base, dim, .55), 'filterInputBorderFg': towards(acc, [base], ICON),
        'filterInputActiveBg': shade, 'filterInputInactiveBg': shade, 'checkboxFg': soft,
        'botKbBg': tint(.10), 'botKbDownBg': tint(.16), 'botKbColor': text,
        'sliderBgInactive': mix(base, dim, .38), 'sliderBgActive': towards(fill, [base], ICON),
        'tooltipBg': raised if dark else mix(base, K, .03), 'tooltipFg': text, 'tooltipBorderFg': mix(base, dim, .5),
        'titleBg': mix(title, shade, .5), 'titleBgActive': title, 'titleShadow': K + (0.,),
        'titleButtonBg': mix(title, shade, .5), 'titleButtonBgActive': title, 'titleButtonFg': title_soft, 'titleButtonFgActive': title_soft,
        'titleButtonBgOver': mix(title, text, .10), 'titleButtonBgActiveOver': mix(title, text, .10),
        'titleButtonFgOver': text, 'titleButtonFgActiveOver': text, 'titleFg': title_soft, 'titleFgActive': towards(text, [title], TEXT),
        'titleButtonCloseBg': mix(title, shade, .5), 'titleButtonCloseBgActive': title, 'titleButtonCloseFg': title_soft,
        'titleButtonCloseFgActive': title_soft, 'titleButtonCloseFgOver': W, 'titleButtonCloseFgActiveOver': W,
        'cancelIconFg': soft, 'cancelIconFgOver': text,
        'boxBg': base, 'boxTextFg': text, 'boxTextFgGood': good, 'boxTextFgError': bad, 'boxTitleFg': text, 'boxSearchBg': base,
        'boxTitleAdditionalFg': soft, 'boxTitleCloseFg': soft, 'boxTitleCloseFgOver': text, 'boxDividerBg': shade,
        'membersAboutLimitFg': soft, 'contactsBg': base, 'contactsBgOver': hover, 'contactsNameFg': text,
        'contactsStatusFg': soft, 'contactsStatusFgOver': soft, 'contactsStatusFgOnline': link,
        'callArrowFg': good, 'callArrowMissedFg': bad, 'paymentsTipActive': under(hx('#01AD0F'), W, TEXT, K),
        'introBg': base, 'introTitleFg': text, 'introDescriptionFg': soft,
        'introCoverTopBg': p['sky'][0], 'introCoverBottomBg': p['sky'][min(2, len(p['sky']) - 1)], 'introCoverIconsFg': mix(p['sky'][1], acc, .3),
        'dialogsMenuIconFg': soft, 'dialogsMenuIconFgOver': text, 'dialogsBg': base, 'dialogsNameFg': text, 'dialogsChatIconFg': text,
        'dialogsDateFg': soft, 'dialogsTextFg': soft, 'dialogsTextFgService': link, 'dialogsDraftFg': bad, 'dialogsScamFg': bad,
        'dialogsVerifiedIconBg': fill, 'dialogsVerifiedIconFg': W, 'dialogsSendingIconFg': soft, 'dialogsSentIconFg': towards(acc, [base, hover], ICON),
        'dialogsUnreadBg': btn, 'dialogsUnreadBgMuted': muted, 'dialogsUnreadFg': btn_fg, 'dialogsArchiveFg': text,
        'dialogsOnlineBadgeFg': towards(hx('#4DC920'), [base], ICON if dark else 2),
        'dialogsBgOver': hover, 'dialogsNameFgOver': text, 'dialogsChatIconFgOver': text, 'dialogsDateFgOver': soft, 'dialogsTextFgOver': soft,
        'dialogsTextFgServiceOver': link, 'dialogsDraftFgOver': bad, 'dialogsScamFgOver': bad, 'dialogsVerifiedIconBgOver': fill,
        'dialogsVerifiedIconFgOver': W, 'dialogsSendingIconFgOver': soft, 'dialogsSentIconFgOver': towards(acc, [base, hover], ICON),
        'dialogsUnreadBgOver': btn, 'dialogsUnreadBgMutedOver': muted, 'dialogsUnreadFgOver': btn_fg, 'dialogsArchiveFgOver': text,
        'dialogsBgActive': active, 'dialogsNameFgActive': active_fg, 'dialogsChatIconFgActive': active_fg, 'dialogsDateFgActive': active_soft,
        'dialogsTextFgActive': active_soft, 'dialogsTextFgServiceActive': active_fg, 'dialogsDraftFgActive': active_soft, 'dialogsScamFgActive': active_soft,
        'dialogsVerifiedIconBgActive': active_fg, 'dialogsVerifiedIconFgActive': active, 'dialogsSendingIconFgActive': active_soft,
        'dialogsSentIconFgActive': active_fg, 'dialogsUnreadBgActive': active_fg, 'dialogsUnreadBgMutedActive': active_soft,
        'dialogsUnreadFgActive': active, 'dialogsOnlineBadgeFgActive': active_fg, 'dialogsRippleBg': ripple,
        'dialogsRippleBgActive': mix(active, active_fg, .12),
        'dialogsMentionIconFg': towards(acc, [base], ICON), 'dialogsReactionIconFg': bad, 'dialogsPollIconFg': towards(hx('#9A7BE6'), [base], ICON),
        'searchedBarBg': shade, 'searchedBarFg': soft, 'topBarBg': base, 'emojiPanBg': base, 'emojiPanCategories': base,
        'emojiPanHeaderFg': soft, 'emojiPanHeaderBg': base + (.95,), 'emojiIconFg': soft, 'emojiSubIconFgActive': text,
        # the chat
        'historyTextInFg': text, 'historyTextInFgSelected': text, 'historyTextOutFg': text, 'historyTextOutFgSelected': text,
        'historyFileNameInFg': text, 'historyFileNameInFgSelected': text, 'historyFileNameOutFg': text, 'historyFileNameOutFgSelected': text,
        'historyLinkInFg': in_link, 'historyLinkInFgSelected': in_link, 'historyLinkOutFg': out_link, 'historyLinkOutFgSelected': out_link,
        'msgInBg': raised, 'msgInBgSelected': in_sel, 'msgOutBg': out, 'msgOutBgSelected': out_sel,
        'msgInDateFg': in_soft, 'msgInDateFgSelected': in_soft, 'msgOutDateFg': out_soft, 'msgOutDateFgSelected': out_soft,
        'msgInServiceFg': in_link, 'msgInServiceFgSelected': in_link, 'msgOutServiceFg': out_link, 'msgOutServiceFgSelected': out_link,
        'msgInReplyBarColor': towards(acc, [raised], ICON), 'msgInReplyBarSelColor': towards(acc, [in_sel], ICON),
        'msgOutReplyBarColor': towards(mix(acc, text, .4), [out], ICON), 'msgOutReplyBarSelColor': towards(mix(acc, text, .4), [out_sel], ICON),
        'msgInMonoFg': in_mono, 'msgInMonoFgSelected': in_mono, 'msgOutMonoFg': out_mono, 'msgOutMonoFgSelected': out_mono,
        'mediaInFg': in_soft, 'mediaInFgSelected': in_soft, 'mediaOutFg': out_soft, 'mediaOutFgSelected': out_soft,
        'historyOutIconFg': towards(mix(acc, text, .5), [out, out_sel], ICON), 'historyOutIconFgSelected': towards(mix(acc, text, .5), [out, out_sel], ICON),
        'historySendingInIconFg': in_soft, 'historySendingOutIconFg': out_soft, 'historyIconFgInverted': W,
        'historyCallArrowInFg': towards(good, [raised], ICON), 'historyCallArrowInFgSelected': towards(good, [in_sel], ICON),
        'historyCallArrowMissedInFg': towards(bad, [raised], ICON), 'historyCallArrowMissedInFgSelected': towards(bad, [in_sel], ICON),
        'historyCallArrowOutFg': towards(good, [out], ICON), 'historyCallArrowOutFgSelected': towards(good, [out_sel], ICON),
        'msgInShadow': K + (0. if dark else .10,), 'msgInShadowSelected': K + (0. if dark else .10,),
        'msgOutShadow': K + (0. if dark else .10,), 'msgOutShadowSelected': K + (0. if dark else .10,),
        'msgSelectOverlay': acc + (.30,), 'msgStickerOverlay': acc + (.50,),
        'msgFileInBg': fill, 'msgFileInBgOver': mix(fill, W if dark else K, .10), 'msgFileInBgSelected': fill,
        'historyFileInIconFg': W, 'historyFileInIconFgSelected': W, 'historyFileInRadialFg': W, 'historyFileInRadialFgSelected': W,
        'msgFileOutBg': text if dark else fill, 'msgFileOutBgSelected': text if dark else fill,
        'historyFileOutIconFg': out if dark else W, 'historyFileOutIconFgSelected': out if dark else W,
        'historyFileOutRadialFg': out if dark else W, 'historyFileOutRadialFgSelected': out if dark else W,
        'msgFileThumbLinkInFg': in_link, 'msgFileThumbLinkInFgSelected': in_link, 'msgFileThumbLinkOutFg': out_link, 'msgFileThumbLinkOutFgSelected': out_link,
        'msgWaveformInActive': towards(acc, [raised], ICON), 'msgWaveformInActiveSelected': towards(acc, [in_sel], ICON),
        'msgWaveformInInactive': mix(raised, dim, .45), 'msgWaveformInInactiveSelected': mix(in_sel, text, .35),
        'msgWaveformOutActive': text if dark else fill, 'msgWaveformOutActiveSelected': text if dark else fill,
        'msgWaveformOutInactive': mix(out, text, .42), 'msgWaveformOutInactiveSelected': mix(out_sel, text, .42),
        'historyUnreadBarBg': mix(base, acc, .14), 'historyUnreadBarFg': towards(text, [mix(base, acc, .14)], TEXT), 'historyUnreadBarBorder': K + (0.,),
        'historyScrollBarBg': text + (.45,), 'historyScrollBarBgOver': text + (.62,), 'historyScrollBg': (K if dark else text) + (.20,), 'historyScrollBgOver': (K if dark else text) + (.28,),
        'historyToDownBg': raised, 'historyToDownBgOver': mix(raised, text, .07), 'historyToDownBgRipple': mix(raised, text, .13),
        'historyToDownFg': soft, 'historyToDownFgOver': text,
        'historyComposeAreaBg': base, 'historyComposeAreaFg': text, 'historyComposeAreaFgService': soft, 'historyComposeIconFg': soft, 'historyComposeIconFgOver': text,
        'historySendIconFg': towards(acc, [base], ICON), 'historySendIconFgOver': towards(acc, [base], ICON), 'historyPinnedBg': base, 'historyReplyBg': base,
        'historyReplyIconFg': towards(acc, [base], ICON), 'historyReplyCancelFg': soft, 'historyReplyCancelFgOver': text,
        'historyComposeButtonBg': base, 'historyComposeButtonBgOver': hover, 'historyComposeButtonBgRipple': ripple,
        'msgServiceFg': W, 'msgBotKbIconFg': W, 'msgImgReplyBarColor': W, 'msgServiceBgSelected': fill + (.85,),
        'profileStatusFgOver': soft, 'profileVerifiedCheckBg': fill, 'profileVerifiedCheckFg': W, 'profileAdminStartFg': towards(acc, [base], ICON),
        'overviewCheckBgActive': fill, 'overviewCheckFgActive': W, 'overviewCheckBorder': base if not dark else W, 'overviewPhotoSelectOverlay': acc + (.2,),
        'notificationsBoxMonitorFg': text, 'notificationsBoxScreenBg': active, 'notificationSampleUserpicFg': fill,
        'mainMenuBg': base, 'mainMenuCoverBg': fill, 'mainMenuCloudFg': W, 'mainMenuCloudBg': mix(fill, K, .2),
        'mediaPlayerBg': base, 'mediaPlayerActiveFg': towards(acc, [base], ICON), 'mediaPlayerInactiveFg': mix(base, dim, .38), 'mediaPlayerDisabledFg': mix(base, acc, .5),
        'mediaviewFileBg': base, 'mediaviewFileNameFg': text, 'mediaviewFileSizeFg': soft, 'mediaviewFileExtFg': W, 'notificationBg': base,
        'callBarBg': fill, 'callBarFg': W, 'callBarMuteRipple': mix(fill, W, .14), 'callBarBgMuted': under(mix(base, dim, .5), W, TEXT, K),
        'sideBarBg': side, 'sideBarBgActive': side_active, 'sideBarBgRipple': mix(side, text, .10), 'sideBarTextFg': side_fg, 'sideBarTextFgActive': side_fg_active,
        'sideBarIconFg': side_fg, 'sideBarIconFgActive': side_fg_active, 'sideBarBadgeBg': btn, 'sideBarBadgeBgActive': btn, 'sideBarBadgeFg': btn_fg,
        'sideBarBadgeBgMuted': muted, 'sideBarBadgeBgMutedActive': muted,
        'statisticsChartInactive': mix(base, dim, .3) + (.78,), 'statisticsChartActive': mix(base, dim, .6) + (.85,),
        'rankAdminFg': towards(hx('#49A355'), [raised], TEXT), 'rankOwnerFg': towards(hx('#956AC8'), [raised], TEXT), 'rankUserFg': in_soft,
        'historyPeerUserpicFg': W, 'radialFg': W, 'stickerPanDeleteFg': W, 'historyForwardChooseFg': W,
    }
    # «yesterday» and service lines float over the wallpaper: the panel as thin as the white text on it allows
    tone = mix(p['deep'], K, .2) if dark else mix(text, K, .1)
    px = list(Image.open(wall).convert('RGB').resize((96, 60), Image.BOX).getdata())
    for a in range(45, 101):
        bgs = [over(tone + (a / 100,), tuple(x / 255 for x in q)) for q in px]
        if all(contrast(W, b) >= TEXT for b in bgs):
            break
    o['msgServiceBg'] = tone + (max(a, 55) / 100,)
    return o


# (text or icon, what it is painted on, minimum)
CHECKS = [(f, b, n) for fs, bs, n in [
    ('windowFg windowBoldFg windowSubTextFg windowActiveTextFg placeholderFg boxTextFg boxTitleFg boxTitleAdditionalFg boxTextFgGood '
     'boxTextFgError attentionButtonFg contactsStatusFgOnline membersAboutLimitFg introTitleFg introDescriptionFg dialogsNameFg dialogsTextFg '
     'dialogsDateFg dialogsTextFgService dialogsDraftFg dialogsArchiveFg emojiPanHeaderFg historyComposeAreaFg historyComposeAreaFgService '
     'mediaviewFileSizeFg profileStatusFgOver', 'windowBg', TEXT),
    ('windowFgOver windowBoldFgOver windowSubTextFgOver windowActiveTextFg dialogsNameFgOver dialogsTextFgOver dialogsDateFgOver '
     'dialogsTextFgServiceOver dialogsDraftFgOver contactsStatusFgOver', 'windowBgOver', TEXT),
    ('windowSubTextFg windowFg windowActiveTextFg', 'boxDividerBg', TEXT), ('placeholderFg windowFg', 'filterInputActiveBg filterInputInactiveBg', TEXT),
    ('searchedBarFg', 'searchedBarBg', TEXT), ('botKbColor', 'botKbBg botKbDownBg', TEXT), ('tooltipFg', 'tooltipBg', TEXT), ('toastFg', 'toastBg', TEXT),
    ('windowFgActive', 'windowBgActive mainMenuCoverBg callBarBg callBarBgMuted', TEXT), ('mainMenuCloudFg', 'mainMenuCloudBg', TEXT),
    ('activeButtonFg activeButtonSecondaryFg', 'activeButtonBg', TEXT), ('activeButtonFgOver', 'activeButtonBgOver activeButtonBgRipple', TEXT),
    ('lightButtonFg', 'lightButtonBg lightButtonBgOver', TEXT), ('attentionButtonFgOver', 'attentionButtonBgOver', TEXT),
    ('titleFgActive titleButtonFgActive', 'titleBgActive', TEXT), ('titleFg', 'titleBg', TEXT),
    ('dialogsNameFgActive dialogsTextFgActive dialogsDateFgActive dialogsDraftFgActive dialogsTextFgServiceActive', 'dialogsBgActive', TEXT),
    ('dialogsUnreadFg', 'dialogsUnreadBg dialogsUnreadBgMuted', TEXT), ('dialogsUnreadFgActive', 'dialogsUnreadBgActive dialogsUnreadBgMutedActive', TEXT),
    ('historyTextInFg historyLinkInFg historyFileNameInFg msgInDateFg msgInServiceFg msgInMonoFg mediaInFg msgFileThumbLinkInFg rankAdminFg rankOwnerFg rankUserFg '
     + ' '.join(f'historyPeer{i}NameFg' for i in range(1, 9)), 'msgInBg', TEXT),
    ('historyTextInFgSelected historyLinkInFgSelected historyFileNameInFgSelected msgInDateFgSelected msgInServiceFgSelected msgInMonoFgSelected mediaInFgSelected '
     + ' '.join(f'historyPeer{i}NameFgSelected' for i in range(1, 9)), 'msgInBgSelected', TEXT),
    ('historyTextOutFg historyLinkOutFg historyFileNameOutFg msgOutDateFg msgOutServiceFg msgOutMonoFg mediaOutFg msgFileThumbLinkOutFg', 'msgOutBg', TEXT),
    ('historyTextOutFgSelected historyLinkOutFgSelected historyFileNameOutFgSelected msgOutDateFgSelected msgOutServiceFgSelected msgOutMonoFgSelected mediaOutFgSelected', 'msgOutBgSelected', TEXT),
    ('historyUnreadBarFg', 'historyUnreadBarBg', TEXT), ('sideBarTextFg', 'sideBarBg', TEXT), ('sideBarTextFgActive', 'sideBarBgActive', TEXT),
    ('sideBarBadgeFg', 'sideBarBadgeBg sideBarBadgeBgMuted', TEXT), ('mediaviewFileExtFg', 'windowBgActive', TEXT),
    ('menuIconFg menuIconFgOver dialogsMenuIconFg historySendIconFg historyComposeIconFg historyReplyIconFg activeLineFg checkboxFg emojiIconFg '
     'smallCloseIconFg cancelIconFg dialogsSentIconFg dialogsSendingIconFg mediaPlayerActiveFg sliderBgActive windowBgActive activeButtonBg', 'windowBg', ICON),
    ('historyToDownFg', 'historyToDownBg', ICON), ('historyFileInIconFg', 'msgFileInBg', ICON), ('historyFileOutIconFg', 'msgFileOutBg', ICON),
    ('msgInReplyBarColor msgWaveformInActive', 'msgInBg', ICON), ('historyOutIconFg msgOutReplyBarColor msgWaveformOutActive msgFileOutBg', 'msgOutBg', ICON),
    ('sideBarIconFg', 'sideBarBg', ICON), ('sideBarIconFgActive', 'sideBarBgActive', ICON),
] for f in fs.split() for b in bs.split()]


def build(s, pal, theme, wall):
    p = skin_palette(s)
    col, parent = resolve(pal, theme)
    fixed = explicit(p, s, wall)
    unknown = [k for k in fixed if k not in col]
    if unknown:
        sys.exit(f'not in colors.palette: {unknown}')
    out = {}
    for key, _, _ in pal:                                   # the palette's order: a parent is always before its children
        if key in fixed:
            out[key] = tuple(fixed[key])
        elif KEEP.match(key):
            out[key] = col[key]
        elif parent[key]:
            out[key] = out[parent[key]]
        else:
            out[key] = convert(key, col[key], p)
    bad, least = [], {TEXT: 99., ICON: 99.}
    for fg, bg, need in CHECKS:
        b = over(out[bg], out['windowBg'])
        f = over(out[fg], b)
        if contrast(f, b) < need and fg not in fixed:       # Telegram's own colour (names of people): move it
            out[fg] = towards(f, [b], need)
            f = out[fg][:3]
        f8, b8 = rgba(hexa(f, 1.))[:3], rgba(hexa(b, 1.))[:3]   # as written: 8 bits a channel
        c = contrast(f8, b8)
        least[need] = min(least[need], c)
        if c < need - SLACK:
            bad.append((fg, bg, round(c, 2)))
    return out, bad, least


def main():
    up, pal_path, pics = sys.argv[1:4]
    tokens = json.load(open(sys.argv[4] if len(sys.argv) > 4 else '/root/cloudvpn-design/tokens/skins.json', encoding='utf-8'))
    pal = read_palette(pal_path)
    res = os.path.join(up, 'Telegram/Resources')
    themes = {True: read_theme(os.path.join(res, 'night.tdesktop-theme')), False: read_theme(os.path.join(res, 'day-blue.tdesktop-theme'))}
    os.makedirs(OUT, exist_ok=True)
    failed, rows = [], []
    for s in tokens['skins']:
        i = s['id']
        wall = os.path.join(OUT, i + '.jpg')
        shutil.copyfile(os.path.join(pics, i + '.jpg'), wall)
        shutil.copyfile(os.path.join(pics, i + '-card.jpg'), os.path.join(OUT, i + '-card.jpg'))
        if i in COVER_BAND:
            im = Image.open(wall).convert('RGB')
            top = COVER_BAND[i]
            im.crop((0, top, im.width, top + 416)).save(os.path.join(OUT, i + '-cover.jpg'), quality=86, optimize=True)
        else:
            shutil.copyfile(os.path.join(pics, i + '-cover.jpg'), os.path.join(OUT, i + '-cover.jpg'))
        out, bad, least = build(s, pal, themes[s['dark']], wall)
        failed += [(i,) + b for b in bad]
        with open(os.path.join(OUT, i + '.palette'), 'w', encoding='utf-8', newline='\n') as f:
            f.write(f'// {s["en"]} — Cloud Talk / Vice Talk. GENERATED by tools/make_skins_desktop.py, do not edit\n')
            f.writelines(f'{k}: {hexa(v)};\n' for k, v in out.items())
        rows.append('\t{ ' + ', '.join([f'"{i}"', f'"{s["ru"]}"', f'"{s["en"]}"', f'"{s["base"]}"',
                                         'true' if s['group'] == 'vice' else 'false', 'true' if s['dark'] else 'false',
                                         'true' if s['xmas'] else 'false', f'0x{"".join(f"{round(x * 255):02x}" for x in hx(s["accent"]))}']) + ' },')
        print(f'{i:16} {len(out)} colours, least text {least[TEXT]:.2f}:1, least icon {least[ICON]:.2f}:1, service panel alpha {out["msgServiceBg"][3]:.2f}')
    open(HEADER, 'w', encoding='utf-8', newline='\n').write(f'''/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.

GENERATED by tools/make_skins_desktop.py from the design kit's tokens/skins.json — do not edit.
*/
#pragma once

namespace Tgx {{

// The 12 skins of the design kit; the colours and pictures of each are in skins.rcc next to the executable.
struct SkinInfo {{
	const char *id;     // cv_skin
	const char *ru;
	const char *en;
	const char *base;   // cv_theme: the kit's base theme
	bool vice;          // the group of the list: «Vice» or «Классические»
	bool dark;
	bool xmas;          // New Year: the icon set of the app too
	unsigned int accent;
}};

inline constexpr SkinInfo kSkins[] = {{
{chr(10).join(rows)}
}};

}} // namespace Tgx
''')
    if failed:
        print('LOW CONTRAST:')
        for f in failed:
            print('  ', *f)
        sys.exit(1)
    print('ok:', len(rows), 'palettes →', OUT)


if __name__ == '__main__':
    main()
