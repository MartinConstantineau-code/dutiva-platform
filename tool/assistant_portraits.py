#!/usr/bin/env python3
"""The assistants' portraits, as one set of seven (the founder, 2026-11-29:
designed together in Mira's style, then refined to look less off: hair
built from tapered locks with an uneven hairline, curly hair as one mass
with coil texture, natural eye openings, full-width lips, a squarer jaw for
the men, stubble and beards as soft shadow and texture). Every face starts
from Mira's own head in packages/dutiva_mira/art/figure.svg, so the set
can't drift from her. Eyes and mouth are still drawings here (her rig
draws them live in the app).

  python3 tool/assistant_portraits.py   # writes docs/design/assistants/*.svg

A draft for the founder's review: nothing ships from here yet.
"""
# Portraits v2: Mira's own head and face, with layered hair, per-person
# faces, more lifelike eyes, mouths and clothes. Head space: face x 237-370,
# brow line ~268, eyes y 291, mouth y 357, chin 392, crown ~(305,150).
import xml.etree.ElementTree as ET, copy, re, math, random, os
NS='http://www.w3.org/2000/svg'; ET.register_namespace('', NS)
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC=os.path.join(ROOT,'packages','dutiva_mira','art','figure.svg')
root=ET.parse(SRC).getroot()
idx={e.get('id'):e for e in root.iter() if e.get('id')}
DEFS=ET.tostring(root.find(f'{{{NS}}}defs'),encoding='unicode')
S=lambda e: ET.tostring(e,encoding='unicode')
T='translate(300 332) scale(.79) translate(-300 -393)'

def head(keep_hair, earring, nose=(1,1), brow=(1,1,0)):
    h=copy.deepcopy(idx['head'])
    pm={c:p for p in h.iter() for c in p}
    drop=[]
    for e in h.iter():
        i=e.get('id')
        if i in ('eyeL','eyeR','mouth'): drop.append(e)
        if not keep_hair:
            if i in ('hairSide','hairFront','hairFrontR','hairPart','locks'): drop.append(e)
            if e.get('clip-path') in ('url(#clipHairR)','url(#clipHairTop)'): drop.append(e)
            if e.get('fill') in ('url(#gEarSh)','#a9684c'): drop.append(e)
            if e.get('stroke')=='#3a2014' and (e.get('d') or '').startswith('M378.5 271.3'): drop.append(e)
        if not earring and e.get('fill') in ('#f0c273','#fff6dc'): drop.append(e)
        if not earring and e.get('fill')=='#a5604a' and e.get('cy')=='328.3': drop.append(e)
    for e in drop:
        if e in pm and e in list(pm[e]): pm[e].remove(e)
    for e in h.iter():
        i=e.get('id')
        if i=='nose' and nose!=(1,1):
            e.set('transform',f'translate(300 336) scale({nose[0]} {nose[1]}) translate(-300 -336)')
        if i in ('brL','brR') and brow!=(1,1,0):
            tr=e.get('transform')
            e.set('transform',f'{tr} translate(0 {brow[2]}) scale({brow[0]} {brow[1]})')
    for p in list(h.iter()):
        for c in list(p):
            if c.tag.endswith('}g') and len(list(c))==0 and c.get('id') is None: p.remove(c)
    return S(h)

# ---------------------------------------------------------------- features
def eyes(iris, lid, lashes=False, age=0, shape=1.0):
    out=''
    for side,cx in ((-1,268.5),(1,332.5)):
        k=f'{int(cx)}'
        up=-8.8*shape; dn=6.2*shape
        a=f'M-16 1.5 C-10 {up:.1f} 8 {up:.1f} 16 0.5 C9 {dn:.1f} -9 {dn:.1f} -16 1.5 Z'
        out+=f'''<g transform="translate({cx} 290)">
<path d="M-18 0 C-12 {up-7:.1f} 10 {up-8:.1f} 18 -1 C10 {up-3:.1f} -10 {up-3:.1f} -18 0 Z" fill="#9a5a44" opacity=".16"/>
<path d="{a}" fill="#fbf7f2"/>
<clipPath id="ce{k}"><path d="{a}"/></clipPath>
<g clip-path="url(#ce{k})"><radialGradient id="ir{k}"><stop offset="0" stop-color="{iris}" stop-opacity=".55"/><stop offset=".7" stop-color="{iris}"/><stop offset="1" stop-color="#1d110a"/></radialGradient>
<circle cx="{-1.2*side:.1f}" cy="1.2" r="7.6" fill="url(#ir{k})"/><circle cx="{-1.2*side:.1f}" cy="1.2" r="3.1" fill="#120a06"/><circle cx="{1.4-1.2*side:.1f}" cy="-1.6" r="1.8" fill="#fff"/><circle cx="{-3.2-1.2*side:.1f}" cy="3.6" r=".8" fill="#fff" opacity=".55"/>
<path d="M-17 -2 C-8 -8 8 -8 17 -2 L17 -12 L-17 -12 Z" fill="#6b3f2e" opacity=".3"/></g>
<path d="M-16.5 1.8 C-10 {up-0.6:.1f} 8 {up-0.8:.1f} 16.5 0.4" fill="none" stroke="{lid}" stroke-width="2.2" stroke-linecap="round"/>
<path d="M-13 -5.5 C-6 {up-5:.1f} 7 {up-5:.1f} 14 -5" fill="none" stroke="#8a4c38" stroke-width=".9" opacity=".4"/>
<path d="M-12 {dn-2:.1f} C-4 {dn+0.8:.1f} 5 {dn+0.8:.1f} 13 {dn-2.5:.1f}" fill="none" stroke="#9a5a44" stroke-width=".8" opacity=".35"/>'''
        if lashes:
            o=16.5*side
            out+=f'<path d="M{o:.1f} 0.5 q{2.4*side:.1f} -1.2 {3.6*side:.1f} -3.4 M{o-3.5*side:.1f} -3.2 q{1.6*side:.1f} -1.4 {2.2*side:.1f} -3.6" stroke="{lid}" stroke-width=".9" stroke-linecap="round" fill="none"/>'
        if age:
            o=19*side
            out+=f'<path d="M{o:.1f} -1 q{3*side:.1f} -1 {5*side:.1f} -3 M{o:.1f} 2.5 q{3*side:.1f} .5 {5.5*side:.1f} .5 M{o-1*side:.1f} 6 q{2.5*side:.1f} 1.5 {4.5*side:.1f} 3.5" stroke="#9a5a44" stroke-width=".8" opacity="{.38*age:.2f}" fill="none" stroke-linecap="round"/>'
        out+='</g>'
    return out

def mouth(upper, lower, smile=1.0, width=1.0, full=1.0):
    w=19*width; u=4.2*full; lo=6.5*full; s=2.2*smile
    return f'''<g transform="translate(300 358)">
<path d="M{-w:.1f} {-s*.3:.1f} C{-w*.6:.1f} {-u-1:.1f} -4 {-u-1.6:.1f} 0 {-u+0.6:.1f} C4 {-u-1.6:.1f} {w*.6:.1f} {-u-1:.1f} {w:.1f} {-s*.3:.1f} C{w*.5:.1f} {s*.4:.1f} {-w*.5:.1f} {s*.4:.1f} {-w:.1f} {-s*.3:.1f} Z" fill="{upper}"/>
<path d="M{-w:.1f} {-s*.3:.1f} C{-w*.5:.1f} {s*.4:.1f} {w*.5:.1f} {s*.4:.1f} {w:.1f} {-s*.3:.1f} C{w*.6:.1f} {lo+1:.1f} {-w*.6:.1f} {lo+1:.1f} {-w:.1f} {-s*.3:.1f} Z" fill="{lower}"/>
<path d="M{-w*.35:.1f} {lo*.55:.1f} C-2 {lo*.75:.1f} 2 {lo*.75:.1f} {w*.35:.1f} {lo*.55:.1f}" stroke="#fff4ec" stroke-width="1.6" opacity=".3" fill="none" stroke-linecap="round"/>
<path d="M{-w-0.5:.1f} {-s*.3:.1f} C{-w*.5:.1f} {s*.5:.1f} {w*.5:.1f} {s*.5:.1f} {w+0.5:.1f} {-s*.3:.1f}" fill="none" stroke="#7a3a38" stroke-width="1.3" stroke-linecap="round" opacity=".85"/>
<path d="M{-w-1.5:.1f} {-s*.3-1.5:.1f} q-1.5 1.6 -.4 3.2 M{w+1.5:.1f} {-s*.3-1.5:.1f} q1.5 1.6 .4 3.2" stroke="#9a5a44" stroke-width=".9" opacity=".4" fill="none"/>
<path d="M-2.6 {-u-6:.1f} L-1.8 {-u-1.6:.1f} M2.6 {-u-6:.1f} L1.8 {-u-1.6:.1f}" stroke="#a8604f" stroke-width=".9" opacity=".3"/>
<ellipse cx="0" cy="{lo+8:.1f}" rx="10" ry="3" fill="#9a5a44" opacity=".16"/>
</g>'''

def age_lines(a):
    return f'''<g fill="none" stroke="#a5654d" stroke-linecap="round" opacity="{.26*a:.2f}">
<path d="M282 333 Q276 348 280 362" stroke-width="1.2"/><path d="M320 333 Q327 348 323 362" stroke-width="1.2"/>
<path d="M266 240 Q300 233 336 240 M272 250 Q300 244 330 250" stroke-width=".9"/></g>'''

def stubble(alpha, color='#2a1d16'):
    jaw='M244 316 C248 350 266 380 298 395 C330 382 350 352 358 316 C352 334 344 346 334 352 C328 370 314 380 300 380 C286 380 272 370 266 352 C256 346 249 334 244 316 Z'
    lip='M282 349 C292 344 308 344 318 349 C310 352 290 352 282 349 Z'
    return f'<g clip-path="url(#clipFace)"><g fill="{color}" filter="url(#soft)"><path d="{jaw}" opacity="{alpha:.2f}"/><path d="{lip}" opacity="{alpha*1.1:.2f}"/></g></g>'

# ------------------------------------------------------------------- hair
def grad(id, stops, y0=140, y1=320):
    s=''.join(f'<stop offset="{o}" stop-color="{c}"/>' for o,c in stops)
    return f'<linearGradient id="{id}" gradientUnits="userSpaceOnUse" x1="0" y1="{y0}" x2="0" y2="{y1}">{s}</linearGradient>'

def bez(p0,p1,p2,p3,t):
    return tuple((1-t)**3*a+3*(1-t)**2*t*b+3*(1-t)*t**2*c+t**3*d for a,b,c,d in zip(p0,p1,p2,p3))

def strand_field(crown, ends, dark, light, seed=1, bend=10, width=1.3):
    random.seed(seed); out=''
    for i,(ex,ey) in enumerate(ends):
        # Strands fan from a band at the crown, not one point, so they lie
        # side by side as hair does.
        cx=crown[0]+(ex-crown[0])*.45+random.uniform(-4,4); cy=crown[1]+random.uniform(-4,6)
        mx=(cx+ex)/2+(ex-crown[0])*.18+random.uniform(-bend*.4,bend*.4); my=(cy+ey)/2-random.uniform(0,bend)
        col=light if i%3==0 else dark
        op=.3 if col==light else .32
        out+=f'<path d="M{cx:.1f} {cy:.1f} Q{mx:.1f} {my:.1f} {ex:.1f} {ey:.1f}" stroke="{col}" stroke-width="{width*random.uniform(.6,1.0):.2f}" opacity="{op}" fill="none" stroke-linecap="round"/>'
    return out

def sample(p0,p1,p2,p3,n): return [bez(p0,p1,p2,p3,i/(n-1)) for i in range(n)]

def lock(sx,sy,ex,ey,w,fill,op):
    mx,my=(sx+ex)/2,(sy+ey)/2; dx,dy=ex-sx,ey-sy; L=math.hypot(dx,dy) or 1
    nx,ny=-dy/L*w,dx/L*w
    bx,by=mx+dx*.08,my+dy*.08
    return f'<path d="M{sx:.1f} {sy:.1f} Q{bx+nx:.1f} {by+ny:.1f} {ex:.1f} {ey:.1f} Q{bx-nx*.6:.1f} {by-ny*.6:.1f} {sx:.1f} {sy:.1f} Z" fill="{fill}" opacity="{op}"/>'

def short_hair(c, fringe, outline, seed=1, part=None, sideburn=True, n=60, length=1.0):
    """Short hair as a mass under many tapered locks that run from the crown
    to an uneven hairline, the way short hair lies. c: (light, mid, dark,
    line, shine)."""
    random.seed(seed)
    hl=[float(x) for x in re.findall(r'-?\d+\.?\d*',fringe)]
    pts=[(hl[i],hl[i+1]) for i in range(0,len(hl),2)]
    segs=[(pts[0],pts[1],pts[2],pts[3]),(pts[3],pts[4],pts[5],pts[6]),(pts[6],pts[7],pts[8],pts[9])]
    rev=' '.join(f'C{s[2][0]} {s[2][1]} {s[1][0]} {s[1][1]} {s[0][0]} {s[0][1]}' for s in reversed(segs))
    d=outline+' '+rev+' Z'
    ol=[float(x) for x in re.findall(r'-?\d+\.?\d*',outline)]
    op=[(ol[i],ol[i+1]) for i in range(0,len(ol),2)]
    osegs=[(op[k],op[k+1],op[k+2],op[k+3]) for k in range(0,len(op)-1,3)]
    out=f'<defs>{grad(f"hg{seed}",[(0,c[1]),(.5,c[1]),(1,c[2])],140,300)}</defs>'
    # the shadow the hair casts on the forehead
    out+=f'<g clip-path="url(#clipFace)"><path d="{d}" fill="{c[2]}" opacity=".18" transform="translate(0 6)"/></g>'
    out+=f'<path d="{d}" fill="url(#hg{seed})" stroke="{c[3]}" stroke-width=".9" stroke-opacity=".5"/>'
    crown=(304,160)
    edge=[]
    for s in segs: edge+=sample(*s,int(n*.45/3)+2)
    for s in osegs: edge+=[p for p in sample(*s,int(n*.55/len(osegs))+2) if p[1]<262]
    locks=''
    for k,(ex,ey) in enumerate(edge):
        # each lock starts on a band around the crown, aimed at its edge point
        f=random.uniform(.25,.55)
        sx=crown[0]+(ex-crown[0])*f+random.uniform(-6,6); sy=crown[1]+(ey-crown[1])*f*.55+random.uniform(-5,5)
        # the tip runs a little past the edge, so the hairline is uneven
        over=random.uniform(.0,.05)*length if ey<262 else 0
        tx=ex+(ex-sx)*over; ty=ey+(ey-sy)*over
        shade=c[0] if (ex<300 and ey<230 and random.random()<.55) else (c[2] if random.random()<.35 else c[1])
        locks+=lock(sx,sy,tx,ty,random.uniform(3.5,6.5),shade,round(random.uniform(.55,.85),2))
        locks+=f'<path d="M{sx:.1f} {sy:.1f} Q{(sx+tx)/2+random.uniform(-3,3):.1f} {(sy+ty)/2:.1f} {tx:.1f} {ty:.1f}" stroke="{c[3]}" stroke-width=".6" opacity=".35" fill="none"/>'
    out+=locks
    out+=f'<path d="M256 196 C272 178 296 170 322 172" fill="none" stroke="{c[4]}" stroke-width="7" opacity=".12" stroke-linecap="round"/>'
    if part: out+=f'<path d="{part}" fill="none" stroke="{c[3]}" stroke-width="1.4" opacity=".45"/>'
    if sideburn:
        out+=lock(240,262,242,306,3.5,c[2],.8)+lock(368,262,367,304,3.2,c[2],.7)
    return out

# --------------------------------------------------------------- clothes
def torso(fill_top, fill_bot, line, neckw=1.0, inner='', over='', id='cl'):
    g=grad(id,[(0,fill_top),(1,fill_bot)],350,450)
    l=270-(neckw-1)*14; r=330+(neckw-1)*14
    body=f'<path d="M{l} 342 C{l-16} 347 {l-42} 350 {l-60} 357 C{l-78} 366 {l-86} 388 {l-88} 452 L{r+88} 452 C{r+86} 388 {r+78} 366 {r+60} 357 C{r+42} 350 {r+16} 347 {r} 342 Z"'
    out=f'<defs>{g}</defs>{body} fill="url(#{id})" stroke="{line}" stroke-width="2"/>'
    out+=f'<path d="M{l-56} 364 C{l-70} 374 {l-76} 400 {l-76} 452" fill="none" stroke="{line}" stroke-width="5" opacity=".18"/><path d="M{r+56} 364 C{r+70} 374 {r+76} 400 {r+76} 452" fill="none" stroke="{line}" stroke-width="5" opacity=".12"/>'
    out+=f'<path d="M{l-30} 408 C{l-24} 420 {l-22} 436 {l-24} 452 M{r+30} 410 C{r+26} 422 {r+25} 436 {r+26} 452" fill="none" stroke="{line}" stroke-width="1.4" opacity=".25"/>'
    return out+inner+over

def neck(w=1.0):
    n=S(idx['neck'])
    return f'<g transform="translate(296 330) scale({w} 1) translate(-296 -330)">{n}</g>' if w!=1 else n

# ---------------------------------------------------------------- portrait
SKIN=['#fbdcc0','#f5caa9','#ecb894','#f5cba9','#efc09d','#ecb696','#f4c8a8','#fad8bc','#b8735a','#c98568','#c98a6c','#c98b6c','#c48a6c','#c0806a','#c88467','#e9806c','#a9735a','#f8c9a8','#f1c4a2','#f6cdab','#e6b88a','#e2af80','#d79c7e','#cf9477','#c88c70','#d9a890','#f9decd','#b06a52','#b77a60','#a5654d','#a5604a','#f1c3a3','#fdecdc','#fde6d2','#a8604f','#9a5a44']
def tone(d, target=(110,62,38)):
    def mix(h):
        r,g,b=[int(h[i:i+2],16) for i in (1,3,5)]
        return '#%02x%02x%02x'%tuple(int(c+(t-c)*d) for c,t in zip((r,g,b),target))
    return {c:mix(c) for c in SKIN}

def portrait(name, ring, clothes, hair_back='', hair_front='', skin=0.0, target=(110,62,38), brows='#5a3725',
             iris='#6b4a2e', lid='#3a2014', lashes=False, age=0, face_w=1.0, neck_w=1.0, lips=('#c5706c','#da8c85'),
             smile=1.0, mouth_w=1.0, extra='', earring=False, keep_hair=False, eye_shape=1.0,
             nose=(1,1), brow=(1,1,0), full=1.0, jaw='soft', blush=1.0):
    h=head(keep_hair, earring, nose, brow)
    feat=eyes(iris, lid, lashes, age, eye_shape)+mouth(lips[0],lips[1],smile,mouth_w,full)+(age_lines(age) if age else '')
    h=re.sub(r'(<g id="feat"[^>]*>)', lambda m: m.group(1)+feat, h, count=1)
    hb=S(idx['headB']) if keep_hair else ''
    fw=f'translate(303 0) scale({face_w} 1) translate(-303 0)'
    svg=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="148 128 304 304" role="img" aria-label="{name}">
{DEFS}
<clipPath id="disc"><circle cx="300" cy="280" r="150"/></clipPath>
<radialGradient id="bg" cx=".35" cy=".3" r=".9"><stop offset="0" stop-color="#fffaf2"/><stop offset=".7" stop-color="#f4ece0"/><stop offset="1" stop-color="{ring}" stop-opacity=".22"/></radialGradient>
<filter id="soft" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="2.6"/></filter>
<radialGradient id="chin"><stop offset="0" stop-color="#5a2e1e" stop-opacity=".28"/><stop offset="1" stop-color="#5a2e1e" stop-opacity="0"/></radialGradient>
<circle cx="300" cy="280" r="150" fill="url(#bg)"/>
<g clip-path="url(#disc)">
<g transform="{T}"><g transform="{fw}">{hb}{hair_back}</g></g>
{clothes}
{neck(neck_w)}
<ellipse cx="298" cy="337" rx="{26*neck_w:.0f}" ry="9" fill="url(#chin)"/>
<g transform="{T}"><g transform="{fw}">{h}{hair_front}{extra}</g></g>
</g>
<circle cx="300" cy="280" r="148.5" fill="none" stroke="{ring}" stroke-width="3"/>
</svg>'''
    if skin:
        for a,b in tone(skin,target).items(): svg=svg.replace(a,b)
    svg=svg.replace('#5a3725',brows)
    if jaw!='soft': svg=svg.replace(MIRA_FACE, JAWS[jaw])
    if skin>.3:
        # Mira's highlights are for light skin: on deeper tones they read as
        # pale patches, so they soften with the tone.
        svg=re.sub(r'(<radialGradient id="gLite"><stop offset="0" stop-color="#fff3e2" stop-opacity=")0\.6(" ?/>)', lambda m: m.group(1)+f'{max(.12,.6-skin*.7):.2f}'+m.group(2), svg)
    svg=svg.replace('gBlush2"><stop offset="0" stop-color="#e9806c" stop-opacity="0.3"', f'gBlush2"><stop offset="0" stop-color="#e9806c" stop-opacity="{0.3*blush:.2f}"')
    return svg

MIRA_FACE='M237 264 C236 224 264 196 300 196 C338 196 371 224 370 266 C370 290 367 308 359 326 C351 346 338 366 321 380 C313 386.5 305 392 297 392.5 C289.5 392.5 282 388 275 382 C260 369 251 349 245 327 C239 312 237 288 237 264 Z'
JAWS={
  # broader cheeks and a squarer chin
  'square':'M237 264 C236 224 264 196 300 196 C338 196 371 224 370 266 C370 292 368 316 363 336 C358 358 344 376 326 387 C316 393 306 395 298 395 C290 395 280 393 272 388 C256 377 246 359 241 337 C237 316 237 290 237 264 Z',
  # a little fuller than Mira's, a rounder chin
  'round':'M237 264 C236 224 264 196 300 196 C338 196 371 224 370 266 C370 292 367 312 360 330 C352 352 338 372 320 384 C312 390 305 393 298 393 C290 393 283 390 276 385 C260 373 250 353 244 332 C239 314 237 290 237 264 Z',
}

# --------------------------------------------------------------- the seven
def mira():
    cl=torso('#b4d3bf','#8db29b','#55806a', inner='<path d="M273 349 C283 366 317 366 327 349 L331 452 L269 452 Z" fill="#fbf3e6" stroke="#e3d6c2" stroke-width="1.2"/>',
             over='<path d="M270 347 L252 360 L280 452 L268 452 Z M330 347 L348 360 L320 452 L332 452 Z" fill="#c4dccb" stroke="#55806a" stroke-width="1.4"/><circle cx="324" cy="410" r="2.6" fill="#c99a6a"/><circle cx="326" cy="440" r="2.6" fill="#c99a6a"/>'+''.join(f'<path d="M{x} 420 L{x+2} 452" stroke="#55806a" stroke-width=".8" opacity=".25"/>' for x in range(196,262,6))+''.join(f'<path d="M{x} 420 L{x-2} 452" stroke="#55806a" stroke-width=".8" opacity=".2"/>' for x in range(340,406,6)))
    return portrait('Mira', '#4f7f57', cl, keep_hair=True, earring=True, lashes=True, iris='#6b4a2e', lips=('#c5706c','#da8c85'))

def tally():
    hair=short_hair(('#e4e0d9','#c4bdb2','#a39b90','#7e776d','#ffffff'), seed=3,
        fringe='M238 300 C236 270 242 246 256 232 C272 206 330 200 348 232 C362 246 370 270 372 302',
        outline='M238 300 C230 270 228 242 234 218 C244 184 270 162 306 160 C342 160 372 182 378 222 C380 254 378 282 372 302', sideburn=True)
    random.seed(31)
    shape='M242 312 C246 350 266 382 298 398 C332 384 352 350 360 312 C354 332 345 344 334 350 C328 370 314 381 300 381 C286 381 272 370 266 350 C255 344 247 332 242 312 Z'
    beard=f'<defs>{grad("bd",[(0,"#c9c3ba"),(1,"#a39c92")],320,398)}<clipPath id="bdc"><path d="{shape}"/></clipPath></defs>'
    beard+=f'<path d="{shape}" fill="#b9b2a8" opacity=".55" filter="url(#soft)"/>'
    beard+=f'<path d="{shape}" fill="url(#bd)"/>'
    tex=''
    for _ in range(140):
        x=random.uniform(244,358); y=random.uniform(316,398)
        tex+=f'<path d="M{x:.1f} {y:.1f} l{(x-300)*.04+random.uniform(-.6,.6):.1f} {random.uniform(3,6):.1f}" stroke="{random.choice(["#e6e1da","#8f887e","#d2ccc3"])}" stroke-width=".9" opacity=".7"/>'
    beard+=f'<g clip-path="url(#bdc)">{tex}</g>'
    beard+='<path d="M275 348 C286 340 296 341 300 344 C304 341 314 340 325 348 C318 355 308 352 300 350 C292 352 282 355 275 348 Z" fill="#c4bdb3"/>'
    beard+=''.join(f'<path d="M{300+s*k:.1f} {345.5:.1f} l{s*2.5:.1f} {3.5:.1f}" stroke="#8f887e" stroke-width=".8" opacity=".6"/>' for s in (-1,1) for k in (4,9,14,19))
    glasses='<g fill="none" stroke="#2c3438" stroke-width="2.6"><circle cx="268.5" cy="292" r="18.5"/><circle cx="333.5" cy="292" r="18.5"/><path d="M287 289 Q301 283 315 289M352 288 L374 281"/></g><g fill="#ffffff" opacity=".16"><circle cx="268.5" cy="292" r="17"/><circle cx="333.5" cy="292" r="17"/></g><path d="M256 282 l7 -6" stroke="#fff" stroke-width="2" opacity=".5" stroke-linecap="round"/>'
    cl=torso('#3f5d7e','#2b4560','#1f344b', neckw=1.15, inner='<path d="M268 348 L300 396 L332 348 Z" fill="#f4efe6"/><path d="M268 348 L286 374 L276 384 L258 352 Z M332 348 L314 374 L324 384 L342 352 Z" fill="#fbf8f2" stroke="#c9c0b0" stroke-width="1.2"/>',
             over='<path d="M256 351 C270 392 330 392 344 351" fill="none" stroke="#4d6d90" stroke-width="8" stroke-linecap="round"/><path d="M256 351 C270 392 330 392 344 351" fill="none" stroke="#2b4560" stroke-width="1" stroke-dasharray="2 3" opacity=".6"/>')
    return portrait('Tally', '#2e6f73', cl, hair_front=hair+beard+glasses, skin=.14, brows='#a39b90', iris='#4a5d66', age=1, face_w=1.05, neck_w=1.12, lips=('#b4675f','#c98278'), smile=.8, nose=(1.06,1.12), brow=(1.12,1.7,-1), full=.75, jaw='square', blush=.45)

def paige():
    random.seed(11)
    coils=[]
    for ring_r,n,yo in ((96,22,0),(80,18,6),(64,14,14)):
        for i in range(n):
            a=math.pi*(0.98+1.04*i/(n-1))
            x=304+ring_r*1.12*math.cos(a); y=262+ring_r*1.05*math.sin(a)+yo
            if y<330: coils.append((x,y,random.uniform(13,17)))
    back=f'<defs>{grad("hc",[(0,"#3b2820"),(.6,"#291a13"),(1,"#1b110c")],150,330)}<radialGradient id="cl1" cx=".38" cy=".35"><stop offset="0" stop-color="#5a3c2e"/><stop offset="1" stop-color="#1e130e"/></radialGradient></defs>'
    back+='<path d="M210 318 C198 258 216 176 302 160 C390 174 408 258 396 318 C380 332 366 330 356 322 L250 322 C240 330 222 332 210 318 Z" fill="url(#hc)"/>'
    coils+=[(x,322+random.uniform(-4,4),random.uniform(12,15)) for x in (214,232,372,390)]
    back+=''.join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.1f}" fill="url(#hc)"/>' for x,y,r in coils)
    random.seed(13)
    tex=''
    for _ in range(260):
        a=random.uniform(math.pi*.95,math.pi*2.05); rr=random.uniform(40,112)
        x=304+rr*1.1*math.cos(a); y=262+rr*1.0*math.sin(a)
        if y>328 or (abs(x-304)<62 and y>214): continue
        r=random.uniform(2.2,4.2)
        tex+=f'<path d="M{x-r:.1f} {y:.1f} a{r:.1f} {r:.1f} 0 1 1 {r*1.2:.1f} {r*.9:.1f}" fill="none" stroke="{random.choice(["#6a4a3a","#4a3226","#8a6650"])}" stroke-width="1" opacity=".55"/>'
    back+=tex
    front=''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="url(#hc)"/>' for x,y,r in [(252,206,17),(276,192,17),(302,186,17),(328,192,17),(352,206,17),(238,228,13),(366,228,13)])
    random.seed(14)
    front+=''.join(f'<path d="M{x-r:.1f} {y:.1f} a{r:.1f} {r:.1f} 0 1 1 {r*1.2:.1f} {r*.9:.1f}" fill="none" stroke="{random.choice(["#6a4a3a","#4a3226","#8a6650"])}" stroke-width="1" opacity=".55"/>' for x,y,r in ((random.uniform(232,372),random.uniform(176,230),random.uniform(2.2,4)) for _ in range(70)) if not (250<x<356 and y>222))
    front+='<g clip-path="url(#clipFace)"><path d="M238 236 C262 206 340 206 368 236" fill="none" stroke="#3a2117" stroke-width="10" opacity=".16"/></g>'
    hoop='<circle cx="381" cy="336" r="9.5" fill="none" stroke="#d9ab52" stroke-width="2.8"/><path d="M374 330 a9 9 0 0 1 9 -3" stroke="#fff3c8" stroke-width="1.2" fill="none"/>'
    cl=torso('#c06c43','#9a4f2c','#7a3a1f', inner='<path d="M273 349 C283 368 317 368 327 349 L330 452 L270 452 Z" fill="#f6eadb" stroke="#d8c6ae" stroke-width="1.2"/>',
             over='<path d="M270 346 L246 364 L262 382 L252 392 L290 452 L272 452 Z M330 346 L354 364 L338 382 L348 392 L310 452 L328 452 Z" fill="#cd7a50" stroke="#7a3a1f" stroke-width="1.5"/><path d="M286 452 L290 410" stroke="#7a3a1f" stroke-width="1" opacity=".4"/>')
    return portrait('Paige', '#a5532f', cl, hair_back=back, hair_front=front+hoop, skin=.64, brows='#1e120c', iris='#3b2418', lid='#1e120c', lashes=True, lips=('#8f4a44','#a65d55'), face_w=.99, nose=(1.22,1.0), brow=(1.0,1.25,0), full=1.35, jaw='round', blush=.6)

def helm():
    hair=short_hair(('#2f2722','#211a16','#16110e','#0f0b09','#6e5d52'), seed=9,
        fringe='M240 296 C240 262 250 236 266 222 C288 206 320 206 344 220 C360 232 368 262 370 298',
        outline='M240 296 C230 268 228 238 234 212 C242 176 270 156 306 154 C344 154 374 176 380 214 C384 244 380 274 370 298', part='M276 214 C282 196 292 180 304 170')
    cl=torso('#a88a35','#836a23','#5f4d17', neckw=1.2, inner='<path d="M300 362 L300 452" stroke="#5f4d17" stroke-width="2"/><rect x="296.5" y="378" width="7" height="13" rx="2" fill="#e0cf96" stroke="#7a6420" stroke-width=".8"/>'+''.join(f'<path d="M297 {y} h6" stroke="#5f4d17" stroke-width=".8" opacity=".6"/>' for y in range(396,452,4)),
             over='<path d="M262 342 C266 364 284 374 300 376 C316 374 334 364 338 342 L346 352 C340 378 318 390 300 390 C282 390 260 378 254 352 Z" fill="#b8983f" stroke="#5f4d17" stroke-width="1.6"/><path d="M300 376 L300 390" stroke="#5f4d17" stroke-width="1.6"/>')
    return portrait('Helm', '#8a6a1f', cl, hair_front=hair+stubble(.16), jaw='square', blush=.35, skin=.4, brows='#1a120d', iris='#3d2a1c', lid='#22150e', face_w=1.07, neck_w=1.22, lips=('#a86a5c','#b97a6a'), smile=.7, mouth_w=1.05, nose=(1.12,1.04), brow=(1.08,1.55,0), full=.85)

def vigil():
    hair=short_hair(('#eef0f4','#c9ced7','#a9b0bc','#7f8796','#ffffff'), seed=4,
        fringe='M236 290 C238 256 252 228 276 218 C300 210 326 216 346 232 C360 244 368 268 372 294',
        outline='M236 290 C226 264 224 236 230 212 C240 174 270 152 306 150 C348 150 378 176 384 220 C386 250 382 274 372 294', sideburn=False)
    random.seed(44)
    sweep=''
    for k in range(26):
        f=k/25
        ex=242+f*70+random.uniform(-3,3); ey=268-f*48+random.uniform(-3,3)
        sx=352+random.uniform(-8,8); sy=196+random.uniform(-6,6)
        sweep+=lock(sx,sy,ex,ey,random.uniform(3,5.5),random.choice(['#eef0f4','#d5d9e0','#bfc5cf','#e3e6eb']),.9)
        sweep+=f'<path d="M{sx:.1f} {sy:.1f} Q{(sx+ex)/2:.1f} {(sy+ey)/2-8:.1f} {ex:.1f} {ey:.1f}" stroke="#8d939e" stroke-width=".5" opacity=".4" fill="none"/>'
    stud='<circle cx="380" cy="329" r="3.3" fill="#a9bde0" stroke="#5b6d8f" stroke-width="1"/><circle cx="379" cy="328" r="1" fill="#fff"/>'
    cl=torso('#3d5089','#2a3866','#1f2b4e', inner='<path d="M300 358 L300 452" stroke="#1f2b4e" stroke-width="2"/>',
             over='<path d="M262 336 C260 354 266 370 278 382 L300 364 L322 382 C334 370 340 354 338 336 C328 350 314 356 300 356 C286 356 272 350 262 336 Z" fill="#4a5ea0" stroke="#1f2b4e" stroke-width="1.6"/><path d="M320 410 L346 404" stroke="#1f2b4e" stroke-width="1.2" opacity=".5"/>')
    return portrait('Vigil', '#2c3d6b', cl, hair_front=hair+sweep+stud, skin=.02, brows='#7c8290', iris='#4e6a8a', lid='#3a3e48', face_w=.99, lips=('#bd7470','#cf8a84'), smile=.75, brow=(1,.9,0), jaw='round', blush=.6)

def ellis():
    # Ellis (HR; the Advisor, then Hart, before 2026-12-06). A woman in her fifties: dark hair with a grey streak, in a low bun.
    hair=short_hair(('#4a362c','#35261f','#241913','#140d09','#8a7a70'), seed=6,
        fringe='M238 300 C238 262 250 232 270 220 C292 206 330 210 348 226 C362 240 370 268 372 302',
        outline='M238 300 C226 268 224 236 232 210 C242 174 270 154 306 152 C346 152 378 176 384 222 C386 254 382 282 372 302', part='M270 220 C276 196 288 176 300 166', sideburn=False)
    random.seed(21)
    streak=''.join(lock(300+random.uniform(-4,4),168+random.uniform(-3,3),262+k*5+random.uniform(-2,2),226-k*2,random.uniform(2.5,4),'#cfc8be',.75) for k in range(5))
    bun=f'<defs>{grad("bn",[(0,"#4a362c"),(1,"#1d140f")],130,200)}</defs><ellipse cx="372" cy="196" rx="30" ry="26" fill="url(#bn)" stroke="#140d09" stroke-width="1.4"/><clipPath id="bnc"><ellipse cx="372" cy="196" rx="30" ry="26"/></clipPath><g clip-path="url(#bnc)">'+strand_field((372,196),[(350,184),(356,212),(390,180),(394,206),(372,172)],'#140d09','#8a7a70',seed=2,bend=6,width=1)+'</g>'
    pearls='<circle cx="380" cy="330" r="3.8" fill="#f6f1e8" stroke="#c9bfae" stroke-width=".8"/><circle cx="379" cy="328.8" r="1.1" fill="#fff"/>'
    cl=torso('#25324f','#18223a','#0f1729', inner='<path d="M272 349 C280 372 296 384 300 392 C304 384 320 372 328 349 Z" fill="#f7f4ee" stroke="#d6cfc2" stroke-width="1.2"/>',
             over='<path d="M270 345 L244 362 L262 380 L250 392 L294 452 L276 452 Z M330 345 L356 362 L338 380 L350 392 L306 452 L324 452 Z" fill="#2e3d5f" stroke="#0f1729" stroke-width="1.5"/><path d="M246 364 L262 381 M354 364 L338 381" stroke="#4a5d86" stroke-width="1.2" opacity=".6"/><circle cx="300" cy="364" r="2.6" fill="#d6b25e"/>')
    return portrait('Ellis', '#c39a3a', cl, hair_back=bun, hair_front=hair+streak+pearls, skin=.3, target=(120,72,44), brows='#2b1d16', iris='#3e2a1c', lid='#22150e', lashes=True, age=.5, lips=('#a8605a','#bb746c'), smile=.85, nose=(1.0,1.06), brow=(1,1.1,0))

def claire():
    # A young woman: long straight black hair, middle part, behind her shoulders.
    hair=short_hair(('#2a2a30','#1b1b20','#111114','#08080a','#6e7280'), seed=12,
        fringe='M236 304 C236 266 250 232 272 216 C290 206 318 206 336 216 C358 232 370 266 372 304',
        outline='M236 304 C224 272 222 238 230 210 C240 172 270 150 304 148 C344 148 378 174 384 220 C388 254 384 284 372 304', part='M304 150 C304 170 304 190 304 210', sideburn=False)
    long='M232 236 C220 300 214 400 218 520 L390 520 C394 400 388 300 376 236 Z'
    back=f'<defs>{grad("lg",[(0,"#1f1f24"),(1,"#0a0a0c")],220,520)}</defs><path d="{long}" fill="url(#lg)" stroke="#08080a" stroke-width="1.4"/>'
    back+='<clipPath id="lgc"><path d="'+long+'"/></clipPath><g clip-path="url(#lgc)">'+''.join(f'<path d="M{x} 250 C{x-4} 340 {x-2} 430 {x+(3 if x>300 else -3)} 520" stroke="{"#6e7280" if k%3==0 else "#000"}" stroke-width="1.1" opacity=".3" fill="none"/>' for k,x in enumerate(range(222,388,7)))+'</g>'
    cl=torso('#2f6a47','#235237','#173b27', inner='', over='<path d="M270 347 C278 364 290 372 300 374 C310 372 322 364 330 347" fill="none" stroke="#173b27" stroke-width="2"/><path d="M272 349 C282 364 318 364 328 349" fill="#ffffff" opacity=".12"/>')
    return portrait('Claire', '#27573a', cl, hair_back=back, hair_front=hair, skin=.12, target=(150,105,70), brows='#151518', iris='#2a1d14', lid='#151518', lashes=True, face_w=.97, lips=('#c36d6b','#d78682'), eye_shape=.8, nose=(.92,.96), brow=(.95,.9,1))

ALL=(ellis, claire, mira, tally, paige, helm, vigil)
if __name__=='__main__':
    out=os.path.join(ROOT,'docs','design','assistants'); os.makedirs(out,exist_ok=True)
    for f in ALL: open(f'{out}/{f.__name__}.svg','w',encoding='utf-8').write(f())
    print('ok')
