"""Resize the icon masters drawn by Codex (design/fox/icon_round.png and
icon_full.png, 1024 px) into the Android, Windows and iOS icon locations.

    python tool/make_icons.py
"""
import json
import os

from PIL import Image

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = os.path.join(root, 'design', 'fox')
rounded = Image.open(os.path.join(src, 'icon_round.png')).convert('RGBA')
full = Image.open(os.path.join(src, 'icon_full.png')).convert('RGB')


def fit(img, px):
    return img.resize((px, px), Image.LANCZOS)


# Android legacy launcher icons.
for folder, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    fit(rounded, px).save(os.path.join(root, 'android', 'app', 'src', 'main', 'res',
                                       f'mipmap-{folder}', 'ic_launcher.png'))

# Windows .ico with the usual sizes.
fit(rounded, 256).save(os.path.join(root, 'windows', 'runner', 'resources', 'app_icon.ico'),
                       sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

# iOS: opaque, full-bleed (the system rounds the corners).
ios = os.path.join(root, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
for img in json.load(open(os.path.join(ios, 'Contents.json'), encoding='utf-8'))['images']:
    name = img.get('filename')
    if not name:
        continue
    base = float(img['size'].split('x')[0])
    px = round(base * int(img['scale'].rstrip('x')))
    fit(full, px).save(os.path.join(ios, name))
print('icons written')
