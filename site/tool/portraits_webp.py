#!/usr/bin/env python3
"""The assistants' portraits for the site: each drawn SVG in
docs/design/assistants/ (tool/assistant_portraits.py writes them) rendered
to a 224 px WebP in site/assets/assistants/, shown at 112 px on the
assistants page. The founder approved the set for the site on 2026-11-30.

  python3 site/tool/portraits_webp.py   # needs Playwright and Chrome

Run it again whenever the drawn set changes, then rebuild the site.
"""
import os, pathlib
from playwright.sync_api import sync_playwright
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / 'docs' / 'design' / 'assistants'
OUT = ROOT / 'site' / 'assets' / 'assistants'
NAMES = ['advisor', 'claire', 'mira', 'tally', 'paige', 'helm', 'vigil']
S = 224

with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get('CHROME', '/usr/bin/google-chrome'))
    page = browser.new_page(viewport={'width': S, 'height': S}, device_scale_factor=1)
    for name in NAMES:
        svg = (SRC / f'{name}.svg').read_text()
        page.set_content(
            f'<html><body style="margin:0;background:transparent">{svg}'
            f'<style>svg{{width:{S}px;height:{S}px;display:block}}</style></body></html>'
        )
        tmp = f'/tmp/portrait-{name}.png'
        page.screenshot(path=tmp, omit_background=True, clip={'x': 0, 'y': 0, 'width': S, 'height': S})
        Image.open(tmp).convert('RGBA').save(OUT / f'{name}.webp', 'WEBP', quality=86, method=6)
        print(name, (OUT / f'{name}.webp').stat().st_size, 'bytes')
    browser.close()
