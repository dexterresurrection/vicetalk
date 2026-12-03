#!/usr/bin/env python3
"""Icons from the design kit (/root/cloudvpn-design) into this repository under our resource names.
    python3 tools/import_icons.py [kit dir]
    python3 tools/import_icons.py --xmas [kit dir]   holiday set (builds 10.12…15.01, see xmas_main)
Cloud: appicon/cloudtalk (or the earlier appicon/cloudgram); Vice: appicon/vice/vice-talk. Writes:
  android/overlay/TMessagesProj/src/main/res/{mipmap-*/tgx_ic_{cloud,vice}*.png, mipmap-anydpi-v26/*.xml, drawable/…}
  desktop/overlay/Telegram/Resources/art/icon*.png, icon256.ico, logo_256*.png, icon_round512@2x.png (Cloud look)
  desktop/installer/assets{,-vice}/ (icon.ico, wizard.bmp, header.bmp), brand/*.png|ico (downloads, logos.py)"""
import os
import re
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KIT = next((a for a in sys.argv[1:] if not a.startswith('--')), '/root/cloudvpn-design')
CLOUD = next(p for p in (f'{KIT}/appicon/cloudtalk', f'{KIT}/appicon/cloudgram') if os.path.isdir(p))
CPFX = os.path.basename(CLOUD)            # cloudtalk | cloudgram (file name prefix in the kit)
VICE = f'{KIT}/appicon/vice/vice-talk'
RES = f'{ROOT}/android/overlay/TMessagesProj/src/main/res'


def cp(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copyfile(src, dst)


def android(kitdir, name, res=RES):
    a = f'{kitdir}/android'
    for d in sorted(os.listdir(a)):
        if not d.startswith('mipmap-') or d == 'mipmap-anydpi-v26':
            continue
        for f in os.listdir(f'{a}/{d}'):
            m = re.fullmatch(r'ic_launcher(_round|_foreground|_background|_monochrome)?\.png', f)
            if m:
                cp(f'{a}/{d}/{f}', f'{res}/{d}/{name}{m.group(1) or ""}.png')
    bg = f'{a}/drawable/cv_ic_launcher_background.xml'
    bgref = f'@mipmap/{name}_background'
    if os.path.exists(bg):
        cp(bg, f'{res}/drawable/{name}_background.xml')
        bgref = f'@drawable/{name}_background'
    for variant in ('', '_round'):
        x = ('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
             f'    <background android:drawable="{bgref}" />\n'
             f'    <foreground android:drawable="@mipmap/{name}_foreground" />\n'
             f'    <monochrome android:drawable="@mipmap/{name}_monochrome" />\n</adaptive-icon>\n')
        os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
        open(f'{res}/mipmap-anydpi-v26/{name}{variant}.xml', 'w').write(x)


def main():
    android(CLOUD, 'tgx_ic_cloud')
    android(VICE, 'tgx_ic_vice')
    # brand files: logos.py source, downloads images, Windows icons
    cp(f'{CLOUD}/png/{CPFX}-1024.png', f'{ROOT}/brand/cloud-1024.png')
    cp(f'{VICE}/png/vice-talk-1024.png', f'{ROOT}/brand/vice-1024.png')
    # the logo of the first screen (Brand.introIcon): 512 px is enough for ICON_HEIGHT_DP = 150 dp at 3.5x
    nod = f'{RES}/drawable-nodpi'
    os.makedirs(nod, exist_ok=True)
    Image.open(f'{CLOUD}/png/{CPFX}-1024.png').convert('RGBA').resize((512, 512), Image.LANCZOS).save(f'{nod}/tgx_logo_cloud.png')
    Image.open(f'{VICE}/png/vice-talk-1024.png').convert('RGBA').resize((512, 512), Image.LANCZOS).save(f'{nod}/tgx_logo_vice.png')
    cp(f'{CLOUD}/{CPFX}.ico', f'{ROOT}/brand/cloud.ico')
    cp(f'{VICE}/vice-talk.ico', f'{ROOT}/brand/vice.ico')
    cp(f'{CLOUD}/png/{CPFX}-256.png', f'{ROOT}/brand/downloads/talk/icon.png')
    for n in (64, 256, 512):
        cp(f'{VICE}/png/vice-talk-{n}.png', f'{ROOT}/brand/downloads/vice/vice-talk-{n}.png')
    # desktop art (Cloud look inside the app for both lines)
    art = f'{ROOT}/desktop/overlay/Telegram/Resources/art'
    desktop_art(CLOUD, art)
    # installer pictures
    inst = f'{ROOT}/desktop/installer'
    installer(CLOUD, VICE, f'{inst}/assets', f'{inst}/assets-vice')
    rev = subprocess.run(['git', '-C', KIT, 'log', '-1', '--format=%h'], capture_output=True, text=True).stdout.strip()
    open(f'{ROOT}/brand/KIT-COMMIT', 'w').write(rev + '\n')
    print('icons imported from kit', rev)


def desktop_art(cloud, art):
    """Telegram Desktop's art files (icon*.png, icon256.ico, logo_256*.png, icon_round512@2x.png) from a Cloud icon set."""
    os.makedirs(art, exist_ok=True)
    for base, px in (('icon16', 16), ('icon32', 32), ('icon48', 48), ('icon64', 64), ('icon128', 128), ('icon256', 256), ('icon512', 512)):
        for suffix, k in (('', 1), ('@2x', 2)):
            p = f'{cloud}/png/{CPFX}-{px * k}.png'
            img = Image.open(p) if os.path.exists(p) else Image.open(f'{cloud}/png/{CPFX}-1024.png').resize((px * k, px * k), Image.LANCZOS)
            img.save(f'{art}/{base}{suffix}.png')
    big = Image.open(f'{cloud}/png/{CPFX}-1024.png').convert('RGBA')
    big.resize((256, 256), Image.LANCZOS).save(f'{art}/logo_256.png')
    big.resize((256, 256), Image.LANCZOS).save(f'{art}/logo_256_no_margin.png')
    m = Image.new('L', big.size, 0)
    ImageDraw.Draw(m).ellipse([0, 0, big.size[0] - 1, big.size[1] - 1], fill=255)
    rnd = Image.new('RGBA', big.size, (0, 0, 0, 0))
    rnd.paste(big, (0, 0), m)
    rnd.save(f'{art}/icon_round512@2x.png')
    shutil.copyfile(f'{cloud}/{CPFX}.ico', f'{art}/icon256.ico')


def installer(cloud, vice, out, out_vice):
    """Installer pictures: Vice from the kit as is, Cloud drawn by the NSIS kit (make_assets.py) from the Cloud icon."""
    for f in ('wizard.bmp', 'header.bmp', 'icon.ico'):
        cp(f'{vice}/installer/{f}', f'{out_vice}/{f}')
    cp(f'{cloud}/{CPFX}.ico', f'{out}/icon.ico')
    for f in ('wizard.bmp', 'header.bmp'):
        if os.path.exists(f'{out}/{f}'):
            os.remove(f'{out}/{f}')
    subprocess.run([sys.executable, '/root/cloudvpn-windows/installer/kit/make_assets.py', f'{cloud}/png/{CPFX}-256.png',
                    'Cloud Talk', 'неофициальный клиент Telegram', out], check=True)


# holiday set: the same files under the same names in separate folders; android/apply.py and desktop/apply.py put them
# over the usual ones in builds made 10.12…15.01 (or CV_ICONS=xmas), tools/release-windows.sh takes the installer ones
XRES = f'{ROOT}/android/overlay-xmas/TMessagesProj/src/main/res'
XART = f'{ROOT}/desktop/overlay-xmas/Telegram/Resources/art'
XINST = f'{ROOT}/desktop/installer/xmas'
XBRAND = f'{ROOT}/brand/xmas'


def xmas_main():
    """--xmas: appicon/cloudgram-xmas and appicon/vice-xmas/vice-talk → android/overlay-xmas, desktop/overlay-xmas,
    desktop/installer/xmas/assets{,-vice}, brand/xmas/cloud-1024.png (android/logos.py). Files equal to the usual ones
    are left out (the holiday folders only go over the usual ones)."""
    cloud, vice = f'{CLOUD}-xmas', f'{KIT}/appicon/vice-xmas/vice-talk'
    for d in (XRES, XART, XINST, XBRAND):
        shutil.rmtree(d, ignore_errors=True)
    android(cloud, 'tgx_ic_cloud', XRES)
    android(vice, 'tgx_ic_vice', XRES)
    os.makedirs(f'{XRES}/drawable-nodpi', exist_ok=True)
    Image.open(f'{cloud}/png/{CPFX}-1024.png').convert('RGBA').resize((512, 512), Image.LANCZOS).save(f'{XRES}/drawable-nodpi/tgx_logo_cloud.png')
    Image.open(f'{vice}/png/vice-talk-1024.png').convert('RGBA').resize((512, 512), Image.LANCZOS).save(f'{XRES}/drawable-nodpi/tgx_logo_vice.png')
    cp(f'{cloud}/png/{CPFX}-1024.png', f'{XBRAND}/cloud-1024.png')
    desktop_art(cloud, XART)
    # the Vice window icon (tgx_vice_256*, desktop/apply.py): the 256 icon and the 1024 one without its outer margin
    # (the usual one is cut to its frame; here the square around everything drawn, so the snow above the frame stays)
    cp(f'{vice}/png/vice-talk-256.png', f'{XART}/tgx_vice_256.png')
    big = Image.open(f'{vice}/png/vice-talk-1024.png').convert('RGBA')
    x0, y0, x1, y1 = big.getchannel('A').getbbox()
    side = max(x1 - x0, y1 - y0)
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    big.crop((cx - side // 2, cy - side // 2, cx - side // 2 + side, cy - side // 2 + side)).resize((256, 256), Image.LANCZOS).save(
        f'{XART}/tgx_vice_256_no_margin.png')
    installer(cloud, vice, f'{XINST}/assets', f'{XINST}/assets-vice')
    usual = {XRES: RES, XART: f'{ROOT}/desktop/overlay/Telegram/Resources/art',
             f'{XINST}/assets': f'{ROOT}/desktop/installer/assets', f'{XINST}/assets-vice': f'{ROOT}/desktop/installer/assets-vice'}
    same = 0
    for xd, nd in usual.items():
        for dp, _, files in os.walk(xd):
            for f in files:
                p = os.path.join(dp, f)
                q = os.path.join(nd, os.path.relpath(p, xd))
                if os.path.exists(q) and open(p, 'rb').read() == open(q, 'rb').read():
                    os.remove(p)
                    same += 1
        for dp, _, _ in sorted(os.walk(xd), reverse=True):
            if not os.listdir(dp):
                os.rmdir(dp)
    rev = subprocess.run(['git', '-C', KIT, 'log', '-1', '--format=%h'], capture_output=True, text=True).stdout.strip()
    open(f'{XBRAND}/KIT-COMMIT', 'w').write(rev + '\n')
    print('holiday icons imported from kit', rev, f'({same} files equal to the usual ones left out)')


if __name__ == '__main__':
    if '--xmas' in sys.argv:
        xmas_main()
    else:
        main()
