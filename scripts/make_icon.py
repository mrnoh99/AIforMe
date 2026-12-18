#!/usr/bin/env python3
"""앱 아이콘(1024x1024, 알파 없음) 생성. 필요: pip install pillow, Inter 폰트."""
from PIL import Image, ImageDraw, ImageFont
import os

S = 1024
OUT = os.path.join(os.path.dirname(__file__), '..', 'App/AIforMe/Assets.xcassets/AppIcon.appiconset/icon-1024.png')
FONT = '/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf'

# 오렌지 그라데이션 (위 밝게 → 아래 진하게)
top, bot = (255, 156, 64), (240, 100, 0)
img = Image.new('RGB', (S, S))
px = img.load()
for y in range(S):
    t = y / (S - 1)
    c = tuple(round(top[i] + (bot[i] - top[i]) * t) for i in range(3))
    for x in range(S):
        px[x, y] = c

d = ImageDraw.Draw(img)

def centered(text, size, cy, fill):
    f = ImageFont.truetype(FONT, size)
    l, t, r, b = d.textbbox((0, 0), text, font=f)
    d.text(((S - (r - l)) / 2 - l, cy - (b - t) / 2 - t), text, font=f, fill=fill)

# 은은한 그림자 + 본문
for dx, dy, col in [(0, 10, (200, 80, 0))]:
    centered('AI', 560, 400 + dy, col)
centered('AI', 560, 400, (255, 255, 255))
centered('for Me', 215, 770 + 6, (200, 80, 0))
centered('for Me', 215, 770, (255, 244, 230))

img.save(OUT, 'PNG')
print('saved', os.path.abspath(OUT))
