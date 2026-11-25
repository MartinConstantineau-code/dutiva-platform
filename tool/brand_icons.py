"""Draws an app's bitmap icons from its brand mark (Pillow).

The mark is the product web app's favicon, redrawn here from the same
geometry: Wellness's leaf with its stem and two veins on sage
(`public/favicon.svg` in the Wellness repo, a 32-unit grid), Invest's three
rising bars on deep green (inlined in its `index.html`, a 24-unit grid). Android's launcher uses the
vector drawables in `res/` (adaptive, with a themed variant); these bitmaps
are for Android before 8.0 and for iOS, which takes no vectors for its icon.

    python tool/brand_icons.py wellness
    python tool/brand_icons.py invest
    python tool/brand_icons.py sentinel   # the lantern; web icons only, so far
    python tool/brand_icons.py library    # the shelf; web icons only, so far

Writes into the app's `android/app/src/main/res/mipmap-*`,
`ios/Runner/Assets.xcassets/{AppIcon.appiconset,LaunchImage.imageset}` and,
once the app has a web target, `web/favicon.png` and `web/icons/`.
"""

import json
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

MARKS = {
    'wellness': {
        'grid': 32,
        'radius': 9,
        'centre': (16, 14.5),
        'ground': (0x5C, 0x7A, 0x57),
        'leaf': (0xF7, 0xF4, 0xEC),
        # The favicon's leaf: M16 24 c-4.4 0-8-3.6-8-8 c0-5 4-8.6 8-11
        # c4 2.4 8 6 8 11 c0 4.4-3.6 8-8 8Z
        'outline': [
            ((16, 24), (11.6, 24), (8, 20.4), (8, 16)),
            ((8, 16), (8, 11), (12, 7.4), (16, 5)),
            ((16, 5), (20, 7.4), (24, 11), (24, 16)),
            ((24, 16), (24, 20.4), (20.4, 24), (16, 24)),
        ],
        # Stem and veins, drawn in the ground colour.
        'strokes': [
            ([((16, 22), (16, 22), (16, 12), (16, 12))], 1.6),
            ([((16, 16), (13.8, 16), (12, 14.2), (12, 12))], 1.4),
            ([((16, 19), (18.6, 19), (20.6, 17), (20.6, 14.4))], 1.4),
        ],
    },
    # Invest's favicon (inlined in its index.html): three rising bars in
    # signal green on deep green, on a 24-unit grid.
    'invest': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12),
        'ground': (0x0F, 0x2A, 0x20),
        'bar': (0x3D, 0xDC, 0x84),
        'bars': [(5, 11, 3, 7), (10.5, 8, 3, 8), (16, 5, 3, 8)],
    },
    # Sentinel's lantern (the founder's choice, 2026-11-23): Vigil keeping
    # watch, a light left on, no alarm. A cream lantern with a gold flame on
    # the shared navy, on a 24-unit grid (ADR-0017's palette: navy #13294E,
    # the light page #FDF8EC, dark-theme gold #D9B85C).
    'sentinel': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12.25),
        'ground': (0x13, 0x29, 0x4E),
        'ink': (0xFD, 0xF8, 0xEC),
        'flame': (0xD9, 0xB8, 0x5C),
        # The body: x, y, width, height, corner radius, pen.
        'body': (7.5, 7.5, 9, 11, 2.5, 1.4),
        # The handle, the hook and the base: straight lines with round ends.
        'lines': [(((9.5, 6.5), (14.5, 6.5)), 1.3), (((12, 4.5), (12, 6.5)), 1.3),
                  (((9, 20), (15, 20)), 1.3)],
        # The flame: a drop, its round foot two quarter arcs.
        'drop': [
            ((12, 10.2), (13.3, 11.5), (13.8, 12.5), (13.8, 13.5)),
            ((13.8, 13.5), (13.8, 14.494), (12.994, 15.3), (12, 15.3)),
            ((12, 15.3), (11.006, 15.3), (10.2, 14.494), (10.2, 13.5)),
            ((10.2, 13.5), (10.2, 12.5), (10.7, 11.5), (12, 10.2)),
        ],
    },
    # Library's shelf (ADR-0028): two upright books and one leaning, on a
    # shelf, in the page's cream on the shared navy (the in-app mark,
    # `LibraryMark`, is the same navy and cream), on a 24-unit grid.
    'library': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12),
        'ground': (0x13, 0x29, 0x4E),
        'ink': (0xFD, 0xF8, 0xEC),
        # Each book a polygon on the grid; the third leans on the second.
        'books': [
            [(5.5, 6.5), (8.5, 6.5), (8.5, 17.5), (5.5, 17.5)],
            [(9.75, 5), (12.75, 5), (12.75, 17.5), (9.75, 17.5)],
            [(14.2, 7.4), (16.95, 6.4), (19.6, 16.6), (16.85, 17.6)],
        ],
        # The shelf: x, y, width, height.
        'shelf': (4.5, 18.6, 15, 1.4),
    },
}


def bezier(seg, steps=48):
    (x0, y0), (x1, y1), (x2, y2), (x3, y3) = seg
    out = []
    for i in range(steps + 1):
        t = i / steps
        a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t**2, t**3
        out.append((a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3))
    return out


def draw(name, size, *, rounded, mark_scale=1.0):
    """The mark at `size` px: the ground (rounded like the favicon, or full
    bleed for iOS, which masks it), then the mark itself."""
    m = MARKS[name]
    ss = 4
    px = size * ss
    img = Image.new('RGBA', (px, px), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    unit = px / m['grid']
    if rounded:
        d.rounded_rectangle([0, 0, px - 1, px - 1], radius=m['radius'] * unit, fill=m['ground'] + (255,))
    else:
        d.rectangle([0, 0, px, px], fill=m['ground'] + (255,))
    # Scale the mark about its centre on the grid.
    k = unit * mark_scale
    cx, cy = m['centre']

    def at(p):
        return (px / 2 + (p[0] - cx) * k, px / 2 + (p[1] - cy) * k)

    if 'bars' in m:
        for x, y, w, h in m['bars']:
            (x0, y0), (x1, y1) = at((x, y)), at((x + w, y + h))
            d.rounded_rectangle([x0, y0, x1, y1], radius=k, fill=m['bar'] + (255,))
        return img.resize((size, size), Image.LANCZOS)

    if 'books' in m:
        for book in m['books']:
            d.polygon([at(p) for p in book], fill=m['ink'] + (255,))
        x, y, w, h = m['shelf']
        (x0, y0), (x1, y1) = at((x, y)), at((x + w, y + h))
        d.rounded_rectangle([x0, y0, x1, y1], radius=h * k / 2, fill=m['ink'] + (255,))
        return img.resize((size, size), Image.LANCZOS)

    if 'body' in m:
        x, y, w, h, r, pen = m['body']
        half = pen / 2
        (x0, y0), (x1, y1) = at((x - half, y - half)), at((x + w + half, y + h + half))
        d.rounded_rectangle(
            [x0, y0, x1, y1], radius=(r + half) * k, outline=m['ink'] + (255,), width=round(pen * k)
        )
        for (a, b), width in m['lines']:
            # A round pen stamped along the line: round ends.
            rr = width * k / 2
            for i in range(401):
                t = i / 400
                cx_, cy_ = at((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
                d.ellipse([cx_ - rr, cy_ - rr, cx_ + rr, cy_ + rr], fill=m['ink'] + (255,))
        d.polygon([at(p) for seg in m['drop'] for p in bezier(seg)], fill=m['flame'] + (255,))
        return img.resize((size, size), Image.LANCZOS)

    leaf = [at(p) for seg in m['outline'] for p in bezier(seg)]
    d.polygon(leaf, fill=m['leaf'] + (235,))
    for segs, width in m['strokes']:
        # A round pen stamped along the curve: smooth edges and round caps.
        pts = [at(p) for seg in segs for p in bezier(seg, steps=400)]
        r = width * k / 2
        for x, y in pts:
            d.ellipse([x - r, y - r, x + r, y + r], fill=m['ground'] + (255,))
    return img.resize((size, size), Image.LANCZOS)


def main(name):
    app = os.path.join(ROOT, 'apps', name)
    res = os.path.join(app, 'android', 'app', 'src', 'main', 'res')
    densities = [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]
    # Only the platforms the app has (Sentinel is a web app so far).
    for folder, size in densities if os.path.isdir(res) else []:
        draw(name, size, rounded=True).save(os.path.join(res, f'mipmap-{folder}', 'ic_launcher.png'))

    ios = os.path.join(app, 'ios', 'Runner', 'Assets.xcassets')
    if os.path.isdir(ios):
        icons = os.path.join(ios, 'AppIcon.appiconset')
        contents = json.load(open(os.path.join(icons, 'Contents.json'), encoding='utf-8'))
        for entry in contents['images']:
            base = float(entry['size'].split('x')[0])
            scale = int(entry['scale'].rstrip('x'))
            size = round(base * scale)
            # iOS masks the corners itself and wants no transparency.
            draw(name, size, rounded=False, mark_scale=1.15).convert('RGB').save(
                os.path.join(icons, entry['filename'])
            )

        launch = os.path.join(ios, 'LaunchImage.imageset')
        for suffix, scale in [('', 1), ('@2x', 2), ('@3x', 3)]:
            draw(name, 96 * scale, rounded=True).save(os.path.join(launch, f'LaunchImage{suffix}.png'))

    # The web app (ADR-0008): the tab's favicon, the installed icon, and a
    # maskable one (full bleed, the mark inside the 80% safe zone).
    web = os.path.join(app, 'web')
    if os.path.isdir(web):
        draw(name, 32, rounded=True).save(os.path.join(web, 'favicon.png'))
        for size in (192, 512):
            draw(name, size, rounded=True).save(os.path.join(web, 'icons', f'Icon-{size}.png'))
            draw(name, size, rounded=False, mark_scale=0.85).save(
                os.path.join(web, 'icons', f'Icon-maskable-{size}.png')
            )
    print('ok')


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'wellness')
