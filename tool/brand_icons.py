"""Draws an app's bitmap icons from its brand mark (Pillow).

The mark is the product web app's favicon, redrawn here from the same
geometry: Wellness's sprout before a low sun, on a hill, on sage
(`packages/dutiva_design/marks/wellness.svg`, a 32-unit grid), Invest's three
rising bars on deep green (inlined in its `index.html`, a 24-unit grid). Android's launcher uses the
vector drawables in `res/` (adaptive, with a themed variant); these bitmaps
are for Android before 8.0 and for iOS, which takes no vectors for its icon.

    python tool/brand_icons.py wellness
    python tool/brand_icons.py invest
    python tool/brand_icons.py sentinel   # the lantern
    python tool/brand_icons.py library    # the shelf
    python tool/brand_icons.py careers    # the briefcase
    python tool/brand_icons.py press      # the page
    python tool/brand_icons.py ops        # the helm
    python tool/brand_icons.py careers --site   # also the site's 128 px mark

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
    # Wellness's sprout (the founder, 2026-11-29, redrawn from the ground
    # up; it replaced a leaf whose veins read as a cactus): two leaves on a
    # stem, in front of a low sun, on a hill. Growth and a calm morning, not
    # a medical sign. The master is packages/dutiva_design/marks/wellness.svg;
    # Android's vectors (res/drawable) carry the same paths.
    'wellness': {
        'grid': 32,
        'radius': 9,
        'centre': (16, 16),
        'ground': (0x5C, 0x7A, 0x57),
        'sun': ((16, 12.6), 7.2, (0xF2, 0xCB, 0x7C)),
        'hill': ([((-6, 25.2), (7, 20.6), (25, 20.6), (38, 25.2))], (0x46, 0x63, 0x45)),
        'stem': ([((16, 24.2), (16.1, 21), (16.1, 18), (16, 15.4))], 1.9),
        'leaves': [
            [((16, 18.6), (14.6, 14.6), (11.4, 13), (7.6, 13.4)),
             ((7.6, 13.4), (8.4, 17.2), (11.6, 19.6), (16, 18.6))],
            [((16, 16), (16.8, 11.4), (20, 8.4), (24.8, 8.2)),
             ((24.8, 8.2), (25, 12.6), (21.4, 16.6), (16, 16))],
        ],
        'ink': (0xF7, 0xF4, 0xEC),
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
    # Careers' briefcase (the founder's direction, 2026-11-24): the mark the
    # app draws (`CareersMark`, Lucide's briefcase-business on the signal
    # green), in the page's cream, on a 24-unit grid. Until 2026-11-26 the
    # web icons were HR's maple leaf.
    'careers': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12.5),
        'ground': (0x27, 0x57, 0x3A),
        'ink': (0xFD, 0xF8, 0xEC),
        # Shapes in order: an outlined rounded rectangle is (x, y, w, h, r, pen).
        'shapes': [
            ('rrect_outline', (4.5, 8, 15, 11, 2, 1.5)),
            ('rrect_outline', (9.25, 5, 5.5, 3, 1.2, 1.4)),
            ('line', ((4.75, 13), (19.25, 13)), 1.4),
            ('rrect', (10.75, 11.75, 2.5, 2.5, 0.6)),
        ],
    },
    # Press's page (2026-11-26): a page of news, a headline block and three
    # lines, in the page's cream on the shared clay (ADR-0017's light clay
    # #8E5235), on a 24-unit grid. Until then the site showed a "P".
    'press': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12),
        'ground': (0x8E, 0x52, 0x35),
        'ink': (0xFD, 0xF8, 0xEC),
        'shapes': [
            ('rrect_outline', (5.5, 4.75, 13, 14.5, 1.8, 1.5)),
            ('rrect', (8, 7.25, 8, 3, 0.6)),
            ('line', ((8.25, 12.5), (15.75, 12.5)), 1.3),
            ('line', ((8.25, 14.75), (15.75, 14.75)), 1.3),
            ('line', ((8.25, 17), (12.75, 17)), 1.3),
        ],
    },
    # Ops's helm (2026-11-26): Helm proposes the heading, the person steers.
    # A ship's wheel in the page's cream on the shared deep gold (ADR-0017's
    # light gold #7A5F10), on a 24-unit grid. Until then the site showed an
    # "O".
    'ops': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12),
        'ground': (0x7A, 0x5F, 0x10),
        'ink': (0xFD, 0xF8, 0xEC),
        'shapes': [
            ('circle_outline', ((12, 12), 5.2, 1.5)),
            ('circle', ((12, 12), 1.9)),
        ] + [
            ('spoke', ((12, 12), 1.9, 8.2, angle), 1.3) for angle in range(0, 360, 45)
        ],
    },
    # Économie's ledger wallet (2026-12-27): a calm account book with one
    # coin, money kept in order rather than a bank or investment sign.
    'economie': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12),
        'ground': (0x23, 0x6B, 0x63),
        'ink': (0xFD, 0xF8, 0xEC),
        'shapes': [
            ('rrect_outline', (4.5, 7.25, 15, 11, 2, 1.5)),
            ('line', ((8, 7.25), (8, 18.25)), 1.2),
            ('circle', ((14.7, 12.75), 2.1)),
            ('line', ((6.3, 10.4), (7.7, 10.4)), 1.0),
            ('line', ((6.3, 13.0), (7.7, 13.0)), 1.0),
        ],
    },
    # Intelligence's constellation (2026-12-27): one central light linked to
    # smaller points — personal context coming together on the device.
    'intelligence': {
        'grid': 24,
        'radius': 6,
        'centre': (12, 12),
        'ground': (0x13, 0x29, 0x4E),
        'ink': (0xFD, 0xF8, 0xEC),
        'shapes': [
            ('line', ((12, 12), (6.4, 7.4)), 1.1),
            ('line', ((12, 12), (17.7, 6.7)), 1.1),
            ('line', ((12, 12), (18.3, 16.9)), 1.1),
            ('line', ((12, 12), (6.2, 17.2)), 1.1),
            ('circle', ((12, 12), 2.6)),
            ('circle_outline', ((6.4, 7.4), 1.7, 1.1)),
            ('circle_outline', ((17.7, 6.7), 1.7, 1.1)),
            ('circle_outline', ((18.3, 16.9), 1.7, 1.1)),
            ('circle_outline', ((6.2, 17.2), 1.7, 1.1)),
        ],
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

    if 'sprout' in m or 'leaves' in m:
        # Drawn on a full square, then cut to the ground's shape, so the
        # hill runs out to the edges and stops at the corners.
        art = Image.new('RGBA', (px, px), m['ground'] + (255,))
        a = ImageDraw.Draw(art)
        (sx, sy), sr, sun = m['sun']
        (x0, y0), (x1, y1) = at((sx - sr, sy - sr)), at((sx + sr, sy + sr))
        a.ellipse([x0, y0, x1, y1], fill=sun + (255,))
        segs, hill = m['hill']
        edge = [at(p) for seg in segs for p in bezier(seg)]
        far = px * 2
        a.polygon(edge + [(edge[-1][0], far), (edge[0][0], far)], fill=hill + (255,))
        segs, width = m['stem']
        r = width * k / 2
        for x, y in [at(p) for seg in segs for p in bezier(seg, steps=400)]:
            a.ellipse([x - r, y - r, x + r, y + r], fill=m['ink'] + (255,))
        for leaf in m['leaves']:
            a.polygon([at(p) for seg in leaf for p in bezier(seg, steps=96)], fill=m['ink'] + (255,))
        mask = Image.new('L', (px, px), 0)
        cut = ImageDraw.Draw(mask)
        if rounded:
            cut.rounded_rectangle([0, 0, px - 1, px - 1], radius=m['radius'] * unit, fill=255)
        else:
            cut.rectangle([0, 0, px, px], fill=255)
        art.putalpha(mask)
        return art.resize((size, size), Image.LANCZOS)

    if 'bars' in m:
        for x, y, w, h in m['bars']:
            (x0, y0), (x1, y1) = at((x, y)), at((x + w, y + h))
            d.rounded_rectangle([x0, y0, x1, y1], radius=k, fill=m['bar'] + (255,))
        return img.resize((size, size), Image.LANCZOS)

    if 'shapes' in m:
        import math
        ink = m['ink'] + (255,)

        def pen_line(a, b, width):
            # A round pen stamped along the line: round ends.
            rr = width * k / 2
            for i in range(401):
                t = i / 400
                x_, y_ = at((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
                d.ellipse([x_ - rr, y_ - rr, x_ + rr, y_ + rr], fill=ink)

        for kind, args, *rest in m['shapes']:
            if kind == 'rrect_outline':
                x, y, w, h, r, pen = args
                half = pen / 2
                (x0, y0), (x1, y1) = at((x - half, y - half)), at((x + w + half, y + h + half))
                d.rounded_rectangle([x0, y0, x1, y1], radius=(r + half) * k, outline=ink,
                                    width=round(pen * k))
            elif kind == 'rrect':
                x, y, w, h, r = args
                (x0, y0), (x1, y1) = at((x, y)), at((x + w, y + h))
                d.rounded_rectangle([x0, y0, x1, y1], radius=r * k, fill=ink)
            elif kind == 'line':
                pen_line(args[0], args[1], rest[0])
            elif kind == 'circle':
                (cx_, cy_), r = args
                (x0, y0), (x1, y1) = at((cx_ - r, cy_ - r)), at((cx_ + r, cy_ + r))
                d.ellipse([x0, y0, x1, y1], fill=ink)
            elif kind == 'circle_outline':
                (cx_, cy_), r, pen = args
                half = pen / 2
                (x0, y0), (x1, y1) = at((cx_ - r - half, cy_ - r - half)), at((cx_ + r + half, cy_ + r + half))
                d.ellipse([x0, y0, x1, y1], outline=ink, width=round(pen * k))
            elif kind == 'spoke':
                (cx_, cy_), r0, r1, angle = args
                c, s_ = math.cos(math.radians(angle)), math.sin(math.radians(angle))
                pen_line((cx_ + c * r0, cy_ + s_ * r0), (cx_ + c * r1, cy_ + s_ * r1), rest[0])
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


def finish_ios_from_web(name, app):
    """iOS bitmaps from an app's existing web icons, for a mark that predates
    the geometry in this file (HR's maple leaf). iOS masks the icon itself,
    so the maskable tile is enlarged until its safe zone fills the square."""
    ios = os.path.join(app, 'ios', 'Runner', 'Assets.xcassets')
    web = os.path.join(app, 'web', 'icons')
    maskable = os.path.join(web, 'Icon-maskable-512.png')
    rounded_file = os.path.join(web, 'Icon-512.png')
    if not (os.path.isdir(ios) and os.path.exists(maskable) and os.path.exists(rounded_file)):
        return

    tile = Image.open(maskable).convert('RGB')
    grown = tile.resize((640, 640), Image.LANCZOS).crop((64, 64, 576, 576))
    icons = os.path.join(ios, 'AppIcon.appiconset')
    contents = json.load(open(os.path.join(icons, 'Contents.json'), encoding='utf-8'))
    for entry in contents['images']:
        base = float(entry['size'].split('x')[0])
        scale = int(entry['scale'].rstrip('x'))
        size = round(base * scale)
        grown.resize((size, size), Image.LANCZOS).save(os.path.join(icons, entry['filename']))

    rounded = Image.open(rounded_file).convert('RGBA')
    launch = os.path.join(ios, 'LaunchImage.imageset')
    for suffix, scale in [('', 1), ('@2x', 2), ('@3x', 3)]:
        rounded.resize((96 * scale, 96 * scale), Image.LANCZOS).save(
            os.path.join(launch, f'LaunchImage{suffix}.png')
        )


def finish_android(name, app, res):
    """Android's adaptive layers and launch mark from the web icons already
    drawn here. The maskable tile is scaled down onto its own ground, so the
    launcher's safe zone matches the web's; the themed icon is the mark's
    silhouette. This works for HR too, whose maple leaf predates the other
    geometry in this file."""
    web = os.path.join(app, 'web', 'icons')
    maskable = os.path.join(web, 'Icon-maskable-512.png')
    rounded = os.path.join(web, 'Icon-512.png')
    if not (os.path.isdir(res) and os.path.exists(maskable) and os.path.exists(rounded)):
        return
    # An app with its own vector drawables (Wellness) keeps them: bitmaps of
    # the same name in drawable-nodpi would be chosen over them.
    if os.path.exists(os.path.join(res, 'drawable', 'ic_launcher_foreground.xml')):
        return
    from collections import Counter

    mask = Image.open(maskable).convert('RGB')
    data = mask.tobytes()
    ground = Counter(zip(data[0::3], data[1::3], data[2::3])).most_common(1)[0][0]
    nodpi = os.path.join(res, 'drawable-nodpi')
    os.makedirs(nodpi, exist_ok=True)

    foreground = Image.new('RGB', (432, 432), ground)
    inner = mask.resize((312, 312), Image.LANCZOS)
    foreground.paste(inner, (60, 60))
    foreground.save(os.path.join(nodpi, 'ic_launcher_foreground.png'))

    monochrome = Image.new('RGBA', (432, 432), (255, 255, 255, 0))
    source, target = inner.load(), monochrome.load()
    gr, gg, gb = ground
    for y in range(312):
        for x in range(312):
            r, g, b = source[x, y]
            alpha = min(255, max(abs(r - gr), abs(g - gg), abs(b - gb)) * 5)
            if alpha:
                target[x + 60, y + 60] = (255, 255, 255, alpha)
    monochrome.save(os.path.join(nodpi, 'ic_launcher_monochrome.png'))

    Image.open(rounded).convert('RGBA').resize((192, 192), Image.LANCZOS).save(
        os.path.join(nodpi, 'launch_mark.png')
    )


def main(name, site=False):
    app = os.path.join(ROOT, 'apps', name)
    res = os.path.join(app, 'android', 'app', 'src', 'main', 'res')
    densities = [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]
    if name not in MARKS:
        # HR's maple leaf predates the geometry below: its web icons are the
        # source, and Android's generated layers still come from them.
        finish_android(name, app, res)
        finish_ios_from_web(name, app)
        print('ok')
        return
    # Only the platforms the app has (Sentinel is a web app so far).
    if os.path.isdir(res) and name in MARKS:
        for folder, size in densities:
            draw(name, size, rounded=True).save(os.path.join(res, f'mipmap-{folder}', 'ic_launcher.png'))
    finish_android(name, app, res)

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

    # The site's mark (site/assets/marks), at 128 px, as WebP.
    if site:
        draw(name, 128, rounded=True).save(
            os.path.join(ROOT, 'site', 'assets', 'marks', f'{name}.webp'), 'WEBP', quality=90
        )
    print('ok')


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    main(args[0] if args else 'wellness', site='--site' in sys.argv)
