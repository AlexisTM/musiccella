#!/usr/bin/env python3
"""Play Store images from the app renders: python3 tool/store/make_listing.py

Run `flutter test tool/store/screens_test.dart` first. Writes tool/store/build/listing/.
"""
import html
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCREENS = ROOT / 'tool/store/build/screens'
OUT = ROOT / 'tool/store/build/listing'
PAGES = ROOT / 'tool/store/build/pages'
FLUTTER_FONTS = Path(shutil.which('flutter')).resolve().parents[1] / 'bin/cache/artifacts/material_fonts'
# Copied next to the pages: a snap Chromium cannot read the Flutter SDK's folder.
FONTS = PAGES / 'fonts'

BLUE, DEEP, ORANGE, GROUND, INK = '#3D7DF5', '#1F3A9E', '#F08A24', '#F7F8FC', '#1B1F3B'

NAME = 'Musiccella'
TAGLINE = 'Learn piano with short lessons, on any keyboard.'

# Screen, title, subtitle. Phone and tablet use the same captions.
SHOTS = [
    ('home', 'Learn piano,<br>one step at a time', 'Short lessons that pick up where you left off.'),
    ('player', 'Play along<br>with real music', 'Falling notes and the score, in time with you.'),
    ('course', 'A clear path,<br>lane by lane', 'Notes, hands, rhythm and chords, unlocked as you go.'),
    ('freeplay', 'Or just<br>play', 'Touch the keys, or plug in your own keyboard.'),
    ('courses', 'Five courses,<br>first notes to songs', 'Basics, scales, rhythm, chords and songs.'),
    ('library', 'Classics<br>to practise', 'Beethoven, Bach, Mozart and more, or import your own scores.'),
]

# Material Icons codepoints from Flutter's icons.dart.
FEATURES = [
    ('', 'USB or Bluetooth MIDI keyboards'),
    ('', 'Any acoustic piano, through the microphone'),
    ('', 'The keys on screen, no piano needed'),
    ('', 'Phones, tablets and Android TV'),
]

TV = ['home', 'player', 'course', 'courses']

BASE_CSS = f'''
@font-face{{font-family:Roboto;font-weight:400;src:url('{(FONTS / 'Roboto-Regular.ttf').as_uri()}')}}
@font-face{{font-family:Roboto;font-weight:500;src:url('{(FONTS / 'Roboto-Medium.ttf').as_uri()}')}}
@font-face{{font-family:Roboto;font-weight:700;src:url('{(FONTS / 'Roboto-Bold.ttf').as_uri()}')}}
@font-face{{font-family:MaterialIcons;src:url('{(FONTS / 'MaterialIcons-Regular.otf').as_uri()}')}}
*{{margin:0;padding:0;box-sizing:border-box}}
html,body{{width:var(--w);height:var(--h);overflow:hidden;font-family:Roboto,sans-serif;-webkit-font-smoothing:antialiased}}
.blob{{position:absolute;border-radius:50%}}
.device{{position:absolute;background:#11131C;box-shadow:0 50px 110px rgba(10,20,60,.45),0 0 0 3px rgba(255,255,255,.08) inset}}
.device .glass{{width:100%;height:100%;overflow:hidden;background:{GROUND}}}
.device img{{display:block;width:100%;height:100%}}
.bar{{width:72px;height:9px;border-radius:5px;background:{ORANGE};margin-bottom:34px}}
'''


def page(path, w, h, body):
    path.write_text(f'<!doctype html><html><head><meta charset="utf-8"><style>:root{{--w:{w}px;--h:{h}px}}'
                    f'{BASE_CSS}</style></head><body>{body}</body></html>')
    return path


def background(dark):
    if dark:
        return (f'<div style="position:absolute;inset:0;background:radial-gradient(90% 120% at 0% 0%,{BLUE} 0%,{DEEP} 80%)"></div>'
                '<div class="blob" style="width:900px;height:900px;left:-380px;bottom:-560px;background:#fff;opacity:.07"></div>'
                '<div class="blob" style="width:700px;height:700px;right:-260px;top:-380px;background:#fff;opacity:.06"></div>')
    return (f'<div style="position:absolute;inset:0;background:radial-gradient(90% 120% at 0% 0%,#FFFFFF 0%,{GROUND} 60%,#E6ECFA 100%)"></div>'
            f'<div class="blob" style="width:900px;height:900px;left:-380px;bottom:-560px;background:{BLUE};opacity:.07"></div>'
            f'<div class="blob" style="width:700px;height:700px;right:-260px;top:-380px;background:{ORANGE};opacity:.07"></div>')


def caption(left, width, title, sub, dark):
    fg, sub_fg = ('#FFFFFF', 'rgba(255,255,255,.85)') if dark else (INK, '#454B63')
    return f'''<div style="position:absolute;left:{left}px;top:0;bottom:0;width:{width}px;display:flex;flex-direction:column;justify-content:center">
  <div class="bar"></div>
  <h1 style="font-size:62px;line-height:1.08;font-weight:700;color:{fg};letter-spacing:-.5px">{title}</h1>
  <p style="margin-top:26px;font-size:31px;line-height:1.32;color:{sub_fg}">{html.escape(sub)}</p>
</div>'''


def framed(form, i, key, title, sub, dark):
    """A landscape device on the right, its caption on the left, 1920x1080."""
    src = SCREENS / f'{form}-{key}.png'
    if form == 'phone':
        w, ratio, bezel, radius = 1290, 1080 / 2340, 22, 64
    else:
        w, ratio, bezel, radius = 1240, 1600 / 2560, 34, 46
    h = round(w * ratio)
    x, y = 1920 - w - 2 * bezel - 60, (1080 - h - 2 * bezel) // 2
    body = f'''{background(dark)}
{caption(70, x - 70 - 50, title, sub, dark)}
<div class="device" style="left:{x}px;top:{y}px;width:{w + 2 * bezel}px;height:{h + 2 * bezel}px;padding:{bezel}px;border-radius:{radius + bezel}px">
  <div class="glass" style="border-radius:{radius}px"><img src="{src.as_uri()}"></div>
</div>'''
    return page(PAGES / f'{form}-{i}.html', 1920, 1080, body)


def features_shot(form, i):
    rows = ''.join(
        f'''<div style="display:flex;align-items:center;gap:34px;padding:26px 0;border-bottom:2px solid rgba(255,255,255,.14)">
<div style="flex:none;width:96px;height:96px;border-radius:28px;background:rgba(255,255,255,.14);display:grid;place-items:center;
font-family:MaterialIcons;font-size:54px;color:#fff">{icon}</div>
<div style="font-size:40px;line-height:1.2;font-weight:500;color:#FFFFFF">{html.escape(text)}</div></div>'''
        for icon, text in FEATURES)
    body = f'''{background(True)}
{caption(90, 640, 'Any piano<br>will do', 'No special hardware. Whatever you have, it listens.', True)}
<div style="position:absolute;left:820px;right:100px;top:0;bottom:0;display:flex;flex-direction:column;justify-content:center">{rows}</div>
'''
    return page(PAGES / f'{form}-{i}.html', 1920, 1080, body)


def feature_graphic():
    k = 500 / 2340
    shot = SCREENS / 'phone-player.png'
    body = f'''{background(True)}
<div class="device" style="left:560px;top:150px;width:{500 + 24}px;height:{1080 * k + 24}px;padding:12px;border-radius:34px;transform:rotate(-4deg)">
  <div class="glass" style="border-radius:24px"><img src="{shot.as_uri()}"></div>
</div>
<div style="position:absolute;left:56px;top:0;bottom:0;width:480px;display:flex;flex-direction:column;justify-content:center">
  <div style="display:flex;align-items:center;gap:20px">
    <img src="{(ROOT / 'assets/icon/icon.png').as_uri()}" style="width:80px;height:80px;border-radius:20px;box-shadow:0 0 0 2px rgba(255,255,255,.25)">
    <span style="font-size:46px;font-weight:700;color:#FFFFFF;letter-spacing:-.5px">{NAME}</span>
  </div>
  <p style="margin-top:26px;font-size:28px;line-height:1.3;color:rgba(255,255,255,.9)">{html.escape(TAGLINE)}</p>
</div>'''
    return page(PAGES / 'feature.html', 1024, 500, body)


def rgb(src, dst, size=None):
    """Play wants 24-bit PNG, no alpha."""
    resize = f'.resize({size},Image.LANCZOS)' if size else ''
    subprocess.run(['python3', '-c', f"from PIL import Image; Image.open('{src}').convert('RGB'){resize}.save('{dst}')"],
                   check=True)


def render(html_path, png_path, w, h):
    chrome = shutil.which('chromium') or shutil.which('chromium-browser') or shutil.which('google-chrome')
    subprocess.run([chrome, '--headless', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files',
                    '--force-device-scale-factor=1', f'--window-size={w},{h}', f'--screenshot={png_path}',
                    html_path.as_uri()], check=True, capture_output=True)
    rgb(png_path, png_path)


def main():
    FONTS.mkdir(parents=True, exist_ok=True)
    for f in ('Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'MaterialIcons-Regular.otf'):
        shutil.copy(FLUTTER_FONTS / f, FONTS / f)
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob('*.png'):
        old.unlink()
    for form in ('phone', 'tablet'):
        for i, (key, title, sub) in enumerate(SHOTS, 1):
            render(framed(form, i, key, title, sub, dark=i % 2 == 1), OUT / f'{form}-{i}.png', 1920, 1080)
        render(features_shot(form, len(SHOTS) + 1), OUT / f'{form}-{len(SHOTS) + 1}.png', 1920, 1080)
    for i, key in enumerate(TV, 1):
        rgb(SCREENS / f'tv-{key}.png', OUT / f'tv-{i}.png')
    render(feature_graphic(), OUT / 'feature-graphic.png', 1024, 500)
    rgb(ROOT / 'assets/icon/icon.png', OUT / 'icon-512.png', (512, 512))
    subprocess.run(['rsvg-convert', '-w', '1280', '-h', '720', ROOT / 'assets/icon/tv_banner.svg', '-o', OUT / 'tv-banner.png'],
                   check=True)
    rgb(OUT / 'tv-banner.png', OUT / 'tv-banner.png')
    print(f'Wrote {OUT}')


if __name__ == '__main__':
    main()
