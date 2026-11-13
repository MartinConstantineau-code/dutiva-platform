'use strict';
// Records the rig goldens (packages/dutiva_mira/test/goldens/rig_*.json) from
// the prototype's own avatar/rig.js, so the Dart port is checked against what
// the prototype really draws.
//
// The handoff bundle is untrusted, and node:vm is NOT a security boundary:
// the stubs below are host functions, and any host function's constructor
// is the host's Function, which reaches `process` and everything Node can
// do. Running the copy here is running it with your rights. So, before every
// run: (1) read the copied rig.js in full, and search it for constructor,
// process, require, import, eval, Function, fetch and globalThis; (2) run
// this only in a throwaway sandbox with no network and no repository or
// home folder mounted, for example
//   docker run --rm --network none -v /tmp/rig:/rig:ro -v /tmp/out:/out //     -v "$PWD/tool/mira/rig_goldens.cjs:/rec.cjs:ro" node:<pinned> //     node /rec.cjs /rig/rig.js /out
// (3) review /out before copying it into packages/dutiva_mira/test/goldens.
// The context holds the stubs below (a DOM of attribute recorders, a voice
// engine the script drives, a clock, a fixed random sequence) so the rig
// runs; they are scaffolding, not isolation. Two lines are appended inside
// its closure to reach its functions and state; nothing it does is changed.
//
//   node tool/mira/rig_goldens.cjs <copy of rig.js> <out dir> [--dry]
//
// --dry prints a per-frame trace instead (to choose the frames to check).
// The .cjs extension keeps it CommonJS whatever package.json is above it.
const vm = require('vm');
const fs = require('fs');
const path = require('path');

const [rigPath, outDir, flag] = process.argv.slice(2);
const DRY = flag === '--dry';
const SRC = fs.readFileSync(rigPath, 'utf8');
const FACE = 'M237 264 C236 224 264 196 300 196 C338 196 371 224 370 266 C370 290 367 308 359 326 C351 346 338 366 321 380 C313 386.5 305 392 297 392.5 C289.5 392.5 282 388 275 382 C260 369 251 349 245 327 C239 312 237 288 237 264 Z';

// Accessors appended inside the rig's closure, just before its end: they only
// expose functions and state, nothing the rig does changes.
const INJECT = `
window.__rig = {
  eye: eye, mouth: mouth, jaw: jaw, drawArm: drawArm, drawHand: drawHand, drawLeg: drawLeg,
  setView: setView, setPose: setPose, setGesture: setGesture, setExpr: setExpr, say: say,
  layout: layout, frame: frame,
  arm: function(){ return arm; }, leg: function(){ return leg; },
  setBreath: function(b){ breath = b; },
  state: function(){ return {cam: cam, M: M, stand: stand, breath: breath, hairLag: hairLag, talk: talk,
    mo: mo, mw: mw, mt: mt, mg: mg, cur: cur, gesture: gesture, ci: ci, blinkAt: blinkAt, blinkS: blinkS,
    sacAt: sacAt, sacX: sacX, sacY: sacY, eyeF: eyeF, jawWas: jawWas, view: view, legPose: legPose,
    exprName: exprName, speech: !!speech}; }
};
`;
const end = SRC.lastIndexOf('})();');
if (end < 0) throw new Error('rig.js: closure end not found');
const CODE = SRC.slice(0, end) + INJECT + SRC.slice(end);

const KEEP = ['d', 'transform', 'opacity', 'cx', 'cy', 'rx'];

function makeWorld({ width, height, bottom, reduce, loadMs, random }) {
  const els = {};
  let log = null; // attribute writes of the current part call
  function el(id) {
    const e = {
      id, attrs: {}, children: [], dataset: {}, textContent: '', hidden: id === 'tune', className: '',
      offsetHeight: 0, offsetWidth: 0,
      style: { setProperty(k, v) { this[k] = v; } },
      setAttribute(k, v) { v = String(v); this.attrs[k] = v; if (log && KEEP.includes(k)) log[id + '.' + k] = v; },
      getAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attrs, k) ? this.attrs[k] : null; },
      addEventListener() {}, removeEventListener() {}, querySelectorAll() { return []; },
      querySelector() { return el('?'); }, classList: { toggle() {}, add() {}, remove() {} },
      focus() {}, blur() {}, closest() { return null; },
    };
    return e;
  }
  const get = (id) => els[id] || (els[id] = el(id));
  for (const id of ['faceFill', 'faceClip', 'faceLine']) get(id).attrs.d = FACE;
  get('bottom').offsetHeight = bottom;

  let nowMs = loadMs;
  let ri = 0;
  const rand = () => { const v = random[ri % random.length]; ri++; return v; };
  const listeners = {};
  let V = { active: false, loading: false, exact: false, pose: { open: 0, wide: 0, tuck: 0, tongue: 0 }, accent: 0, chars: 0, level: 0 };
  let queued = { start: false, sentences: 0 };
  let pending = null;
  const fire = (ev, ...a) => (listeners[ev] || []).forEach((fn) => fn(...a));
  const VOICE = {
    use() { return VOICE; }, provider() { return null; },
    on(ev, fn) { (listeners[ev] || (listeners[ev] = [])).push(fn); return VOICE; },
    update() {
      if (queued.start) fire('start', { provider: 'device' });
      for (let i = 0; i < queued.sentences; i++) fire('sentence', {});
      queued = { start: false, sentences: 0 };
      return V;
    },
    speak() { return new Promise((res) => { pending = res; }); },
    stop() {}, prime() {}, unlock() {}, wake() { return Promise.resolve(true); }, setMuted() {},
    info() { return { audio: 'none' }; }, rest() {},
  };
  const MiraVoice = {
    create() { return VOICE; },
    packProvider(o) { return { id: o.id, load() {}, ready() { return false; } }; },
    deviceProvider() { return {}; }, silentProvider() { return {}; }, remoteProvider() { return {}; },
    spokenForm(t) { return t; }, toCaption() { return ''; },
  };
  let raf = null;
  const sandbox = {
    document: {
      getElementById: get, querySelector: (s) => get('q:' + s), hidden: false, addEventListener() {},
      documentElement: { style: { setProperty() {} } }, body: { classList: { toggle() {} } },
    },
    performance: { now: () => nowMs },
    matchMedia: (q) => ({ matches: /reduced-motion/.test(q) ? reduce : false }),
    localStorage: { getItem() { return null; }, setItem() {} },
    addEventListener() {}, removeEventListener() {},
    requestAnimationFrame: (fn) => { raf = fn; return 1; },
    setTimeout() { return 0; }, clearTimeout() {}, setInterval() { return 0; }, clearInterval() {},
    innerWidth: width, innerHeight: height,
    MiraVoice, console, __rand: rand,
  };
  sandbox.window = sandbox;
  const ctx = vm.createContext(sandbox);
  vm.runInContext('Math.random = function(){ return __rand(); };', ctx);
  vm.runInContext(CODE, ctx, { filename: 'rig.js' });
  return {
    rig: sandbox.__rig, els, get,
    setNow(ms) { nowMs = ms; },
    setVoice(v) { V = v; },
    queue(start, sentences) { queued = { start, sentences }; },
    resolve(ok) { const p = pending; pending = null; if (p) p(ok); },
    frame() { raf(); },
    startLog() { log = {}; }, stopLog() { const l = log; log = null; return l; },
    randUsed() { return ri; },
    set size([w, h]) { sandbox.innerWidth = w; sandbox.innerHeight = h; },
    snapshot() {
      const out = {};
      for (const id of Object.keys(els).sort()) {
        const e = els[id];
        for (const k of KEEP) if (Object.prototype.hasOwnProperty.call(e.attrs, k)) out[id + '.' + k] = e.attrs[k];
      }
      for (const id of ['bg', 'art']) {
        const s = els[id].style;
        out[id + '.style'] = [s.width, s.height, s.left, s.top].join(' ');
      }
      return out;
    },
  };
}

// A fixed random sequence (Park-Miller, 6 decimals: the same doubles in JS and Dart).
function randomList(n, seed) {
  const out = [];
  let s = seed;
  for (let i = 0; i < n; i++) { s = (s * 16807) % 2147483647; out.push(Math.round((s / 2147483647) * 1e6) / 1e6); }
  return out;
}


// Attributes the rig always writes from another one's value: dropped from the
// goldens (after checking they match) and rebuilt by the Dart test. Keyed by
// the dropped attribute; value: [source attribute, suffix rule].
function aliases() {
  const a = {};
  for (const s of ['L', 'R']) {
    for (const i of [0, 1, 2, 3]) { a[`hoF${i}${s}.d`] = [`hlF${i}${s}.d`, 'Z']; a[`hfF${i}${s}.d`] = [`hlF${i}${s}.d`, 'Z']; }
    for (const u of ['T', 'U']) { a[`ho${u}${s}.d`] = [`hl${u}${s}.d`, 'Z']; a[`hf${u}${s}.d`] = [`hl${u}${s}.d`, 'Z']; }
    a[`sU${s}.d`] = [`aU${s}.d`, '']; a[`sF${s}.d`] = [`aF${s}.d`, ''];
    a[`ec${s}.d`] = [`ew${s}.d`, ''];
    a[`cSn${s}.d`] = [`gSn${s}.d`, '']; a[`cTh${s}.d`] = [`gTh${s}.d`, '']; a[`gThp${s}.d`] = [`gTh${s}.d`, '']; a[`gSno${s}.d`] = [`gSnl${s}.d`, ''];
  }
  a['mc.d'] = ['mf.d', '']; a['faceClip.d'] = ['faceFill.d', '']; a['faceLine.d'] = ['faceFill.d', ''];
  a['clT.d'] = ['gThL.d', '']; a['clS.d'] = ['gSnL.d', '']; a['lsT.d'] = ['gThR.d', '']; a['lsS.d'] = ['gSnR.d', ''];
  a['cLapL.d'] = ['gThL.d', '']; a['cLapR.d'] = ['gThR.d', ''];
  return a;
}
const ALIAS = aliases();
const aliasValue = (src, rule) => (rule === 'Z' ? (src === '' ? '' : src + ' Z') : src);
function compact(map) {
  const out = {}, dropped = [];
  for (const [k, v] of Object.entries(map)) {
    const al = ALIAS[k];
    if (al && Object.prototype.hasOwnProperty.call(map, al[0]) && aliasValue(map[al[0]], al[1]) === v) { dropped.push(k); continue; }
    if (al) console.error('alias kept', k);
    out[k] = v;
  }
  return { attrs: out, aliased: dropped.sort() };
}

const RAD = Math.PI / 180;
const VIS = {
  sil: [0, 0, 0, 0], PP: [0, -.05, 0, 0], FF: [.15, .1, 1, 0], TH: [.22, .1, 0, 1], DD: [.2, .2, 0, .25],
  kk: [.26, .1, 0, 0], CH: [.2, -.5, 0, 0], SS: [.11, .5, 0, 0], nn: [.22, .2, 0, .6], RR: [.24, -.45, 0, 0],
  aa: [.78, .2, 0, 0], E: [.48, .55, 0, 0], I: [.28, .8, 0, 0], O: [.6, -.65, 0, 0], U: [.28, -.9, 0, 0],
};

// ---------------------------------------------------------------- parts
function recordParts() {
  const w = makeWorld({ width: 400, height: 860, bottom: 200, reduce: false, loadMs: 1000, random: randomList(50, 7) });
  const R = w.rig;
  const cases = [];
  function call(name, args, fn) {
    w.startLog();
    const ret = fn();
    const writes = w.stopLog();
    const c = compact(writes);
    cases.push({ fn: name, args, writes: c.attrs, aliased: c.aliased, ret: ret === undefined ? null : ret });
  }
  // eyes
  const eyes = [[1, 0, 0, 0], [0, 0, 0, 0], [.5, .35, .3, -.2], [.84, .75, 0, 0], [.794, .15, .7, -.7],
    [.2, .1, -1, 1], [.07, .12, .2, .1], [1, .35, -.37, .05], [.9, .1, .123, -.456], [.15, .05, 0, 0]];
  for (const [s, o] of [['L', -1], ['R', 1]]) {
    for (const [open, sq, gx, gy] of eyes) call('eye', [s, o, open, sq, gx, gy], () => R.eye(s, o, open, sq, gx, gy));
  }
  // mouths: (open, wide, smile, tuck, tongue)
  const mouths = [[0, 0, .3, 0, 0], [0, 0, 1, 0, 0], [.45, .35, 1, 0, 0], [0, -.45, .1, 0, 0], [0, .15, .8, 0, 0],
    [0, 0, .12, 0, 0], [0, 0, .45, 0, 0], [0, 0, .5, 0, 0], [.3, -1, .3, .5, .5], [1, 1, 0, 0, 1], [.05, .02, .76, .3, .1]];
  for (const [n, [o, wd, tk, tg]] of Object.entries(VIS)) {
    mouths.push([o, wd, .3 * (1 - .4 * o), tk, tg]);          // neutral face, exact voice
    mouths.push([o, wd * .8, .8 * (1 - .4 * o), tk, tg]);     // smile face, device voice
  }
  for (const m of mouths) call('mouth', m, () => R.mouth(...m));
  // jaw (cached on the rounded drop)
  for (const o of [0, 0, .01, .014, .016, .5, .78, .78, 1, 1.3, -0.2, .333, .2941]) call('jaw', [o], () => R.jaw(o));
  // arms: [side, ix, t, sxB, syB, by, breath, gesture, pose]
  const REST = { L: [8, -44.5, 1, 1, -38.5, .1, .82, -1], R: [9, -48.3, 1, 1, -35.7, .1, .82, -1] };
  const G = {
    openR: { R: [14, 98, 1, .8, 10, .7, 1, 1] }, openL: { L: [10, 96, 1, .82, 10, .7, 1, 1] },
    both: { L: [8, 92, 1, .8, 12, .65, 1, 1], R: [14, 100, 1, .8, 10, .7, 1, 1] },
    heart: { R: [35, -146, 1, .92, -7, .15, .95, -1] }, chin: { L: [35, -176.3, .3, .95, 6.3, 0, .5, -1] },
    wave: { R: [50, 120, 1, 1, 0, .8, 1, 1] },
  };
  const mix = (a, b, f) => a.map((x, i) => x + (b[i] - x) * f);
  const arms = [];
  for (const s of ['L', 'R']) arms.push([s, 'rest', REST[s], 0, 0]);
  arms.push(['R', 'openR', G.openR.R, 0, 0], ['L', 'openL', G.openL.L, 0, 0], ['L', 'both', G.both.L, 0, 0],
    ['R', 'both', G.both.R, 0, 0], ['R', 'heart', G.heart.R, 0, 0], ['L', 'chin', G.chin.L, 0, 0],
    ['R', 'wave', G.wave.R, 0, 0], ['R', 'wave', G.wave.R, 0, 0], ['L', 'rest', REST.L, .7, 0],
    ['R', 'rest', REST.R, .7, 0], ['R', 'openR', mix(REST.R, G.openR.R, .37), .3, 0],
    ['L', 'chin', mix(REST.L, G.chin.L, .5), .5, 0], ['R', 'heart', mix(REST.R, G.heart.R, .81), .9, 0],
    ['L', 'openL', mix(REST.L, G.openL.L, .123), .1, 0], ['R', 'wave', mix(G.both.R, G.wave.R, .66), .4, 0],
    ['L', 'both', mix(REST.L, G.both.L, .5), 0, 0], ['L', 'both', mix(REST.L, G.both.L, .5), 0, 0]);
  let t = 1.75;
  for (const [s, g, p, breath] of arms) {
    t += .37;
    const ix = s === 'L' ? 0 : 1;
    R.setGesture(g);
    R.setBreath(breath);
    const sxB = 1 + .006 * breath, syB = 1 + .008 * breath, by = -3.2 * breath;
    const arm = R.arm();
    for (let i = 0; i < 8; i++) arm[s][i] = p[i];
    call('arm', [s, ix, t, sxB, syB, by, breath, g, p.slice()], () => R.drawArm(s, ix, t, 0, sxB, syB, by, { rest: {}, ...G }[g] || {}));
  }
  // legs: [side, t, q]
  const LP = {
    crossed: { L: [279, 676, 287, 812, 3, .4, 1], R: [262, 660, 232, 758, 44, .92, 1] },
    planted: { L: [268, 662, 270, 812, 8, .4, 1], R: [332, 662, 330, 812, -6, .4, 1] },
    standing: { L: [268, 780, 270, 925, 9, .4, 0], R: [332, 780, 330, 925, -9, .4, 0] },
  };
  const legs = [];
  for (const s of ['L', 'R']) for (const p of ['crossed', 'planted', 'standing']) legs.push([s, LP[p][s]]);
  for (const f of [.2, .5, .83]) for (const s of ['L', 'R']) legs.push([s, mix(LP.crossed[s], LP.standing[s], f)]);
  for (const s of ['L', 'R']) legs.push([s, mix(LP.crossed[s], LP.planted[s], .5)]);
  legs.push(['R', LP.crossed.R], ['R', LP.crossed.R], ['L', LP.crossed.L], ['L', LP.crossed.L]);  // bob; and a still leg (cached)
  t = 3.1;
  for (const [s, q] of legs) {
    t += .41;
    const leg = R.leg();
    for (let i = 0; i < 7; i++) leg[s][i] = q[i];
    call('leg', [s, t, q.slice()], () => {
      const c = R.drawLeg(s, t, 0, q);
      return { ch: c.ch, th: c.th, sn: c.sn, kx: c.kx, ky: c.ky, rk: c.rk, kf: c.kf };
    });
  }
  return { source: 'avatar/rig.js (handoff bundle), run under Node with a stub DOM', cases };
}

// ---------------------------------------------------------------- frames
function vis(name, accent = 0, exact = true) {
  const [o, wd, tk, tg] = VIS[name];
  return { active: true, loading: false, exact, open: o, wide: wd, tuck: tk, tongue: tg, accent };
}
const IDLE = (exact) => ({ active: false, loading: false, exact, open: 0, wide: 0, tuck: 0, tongue: 0, accent: 0 });
const LOADING = (exact) => ({ active: true, loading: true, exact, open: 0, wide: 0, tuck: 0, tongue: 0, accent: 0 });

function frameScript() {
  const steps = [];
  const S = (o) => steps.push({ frames: 1, dt: 16, do: [], voice: null, start: false, sentences: 0, ...o });
  S({ frames: 30 });                                       // smile eases in from neutral
  S({ frames: 30, do: [['gesture', 'openR']] });
  S({ frames: 40, do: [['expr', 'joy']] });                // joy: both hands
  S({ frames: 30, do: [['view', 'close']] });
  S({ frames: 20, do: [['expr', 'neutral']] });
  // an exact (studio) line: loading, start, visemes with accents, a sentence end
  S({ frames: 4, do: [['say', 'smile']], voice: LOADING(false) });
  const exactSeq = [['aa', .2], ['E', 0], ['O', .9], ['FF', 0], ['TH', .3], ['U', 0], ['I', .6], ['PP', 0], ['nn', .1], ['SS', 0], ['kk', 0], ['RR', .4], ['CH', 0], ['DD', 0], ['sil', 0]];
  exactSeq.forEach(([v, a], i) => S({ frames: 3, voice: vis(v, a), start: i === 0, sentences: i === 7 ? 1 : 0 }));
  S({ frames: 3, do: [['end', true]], voice: IDLE(true) });
  S({ frames: 20, voice: IDLE(true) });
  // a device-voice line (estimated: smoothed, wide x .8, head bob)
  S({ frames: 3, do: [['say', null]], voice: LOADING(true) });
  const devSeq = ['aa', 'O', 'E', 'U', 'I', 'FF', 'TH', 'sil'];
  devSeq.forEach((v, i) => S({ frames: 5, voice: vis(v, 0, false), start: i === 0, sentences: i === 4 ? 1 : 0 }));
  S({ frames: 2, do: [['end', true]], voice: IDLE(false) });
  S({ frames: 30, do: [['view', 'half']], voice: IDLE(false) });
  S({ frames: 45, do: [['expr', 'calm']], voice: IDLE(false) });     // eyes close, head lowers
  S({ frames: 60, do: [['view', 'standing'], ['expr', 'smile']], voice: IDLE(false) });
  S({ frames: 60, do: [['pose', 'planted']], voice: IDLE(false) });  // sits her down (seated view)
  S({ frames: 40, do: [['expr', 'thinking']], voice: IDLE(false) }); // chin
  S({ frames: 40, do: [['expr', 'empathy']], voice: IDLE(false) });  // heart
  S({ frames: 3, do: [['say', null]], voice: LOADING(false) });
  S({ frames: 10, voice: vis('aa', 0, false), start: true });
  S({ frames: 10, voice: vis('O', 0, false), sentences: 1 });         // empathy's quieter cycle
  S({ frames: 10, voice: vis('E', 0, false), sentences: 1 });
  S({ frames: 2, do: [['end', false]], voice: IDLE(false) });
  S({ frames: 30, do: [['gesture', 'wave'], ['pose', 'crossed']], voice: IDLE(false) });
  S({ frames: 1, dt: 200, voice: IDLE(false) });                     // a long gap: dt is capped at 50 ms
  S({ frames: 30, do: [['panel', 420]], voice: IDLE(false) });       // a panel grows: the free height eases
  S({ frames: 30, do: [['panel', 640]], voice: IDLE(false) });       // under 230 px left: in on her face
  S({ frames: 20, do: [['resize', 1280, 800], ['panel', 160]], voice: IDLE(false) });
  S({ frames: 30, do: [['view', 'seated'], ['gesture', 'both']], voice: IDLE(false) });
  S({ frames: 7, dt: 33, voice: IDLE(false) });
  S({ frames: 24, dt: 8, do: [['gesture', 'openL'], ['expr', 'listening']], voice: IDLE(false) });
  return steps;
}

async function recordFrames(record) {
  const env = { width: 400, height: 860, bottom: 200, reduce: false, loadMs: 1000, random: randomList(400, 4242) };
  const w = makeWorld(env);
  const R = w.rig;
  const steps = frameScript();
  let ms = env.loadMs, n = 0, exact = false;
  const frames = [];
  const trace = [];
  let last = {};
  for (const st of steps) {
    for (const [op, a, b] of st.do) {
      if (op === 'expr') R.setExpr(a);
      else if (op === 'gesture') R.setGesture(a);
      else if (op === 'pose') R.setPose(a);
      else if (op === 'view') R.setView(a);
      else if (op === 'say') R.say('a line', a ? { expr: a } : {});
      else if (op === 'end') { w.resolve(a); await Promise.resolve(); await new Promise((r) => setImmediate(r)); }
      else if (op === 'panel') { w.get('bottom').offsetHeight = a; R.layout(); }
      else if (op === 'resize') { w.size = [a, b]; R.layout(true); }
      else throw new Error(op);
    }
    for (let i = 0; i < st.frames; i++) {
      ms += st.dt;
      n++;
      w.setNow(ms);
      const v = st.voice || IDLE(exact);
      exact = v.exact;
      w.setVoice({ active: v.active, loading: v.loading, exact: v.exact, accent: v.accent, chars: 0, level: 0,
        pose: { open: v.open, wide: v.wide, tuck: v.tuck, tongue: v.tongue } });
      w.queue(i === 0 && st.start, i === 0 ? st.sentences : 0);
      w.frame();
      const s = R.state();
      trace.push(`${n} ${ms} blinkS=${s.blinkS.toFixed(3)} blinkAt=${s.blinkAt.toFixed(3)} gest=${s.gesture} ci=${s.ci} talk=${s.talk.toFixed(3)} stand=${s.stand.toFixed(3)} s=${s.M.s.toFixed(4)} free=${s.M.free.toFixed(2)} r=${w.randUsed()} op=${s.cur.lid.toFixed(3)}`);
      if (record.includes(n)) {
        const snap = w.snapshot(), delta = {};
        for (const k of Object.keys(snap)) if (last[k] !== snap[k]) delta[k] = snap[k];
        last = snap;
        const c = compact(delta);
        frames.push({ frame: n, ms, attrs: c.attrs, aliased: c.aliased });
      }
    }
  }
  return { env, steps, frames, trace };
}

(async () => {
  const record = [1, 2, 45, 100, 128, 161, 172, 199, 236, 254, 300, 342, 350, 402, 420, 470, 520, 560, 580, 608, 620, 660, 700, 749];
  const fr = await recordFrames(record);
  if (DRY) { console.log(fr.trace.join('\n')); return; }
  const parts = recordParts();
  parts.aliases = ALIAS;
  fs.mkdirSync(outDir, { recursive: true });
  fs.writeFileSync(path.join(outDir, 'rig_parts.json'), JSON.stringify(parts, null, 1) + '\n');
  const { trace, ...frames } = fr;
  frames.source = 'avatar/rig.js (handoff bundle), run under Node with a stub DOM';
  frames.aliases = ALIAS;
  fs.writeFileSync(path.join(outDir, 'rig_frames.json'), JSON.stringify(frames, null, 1) + '\n');
  console.log('parts', parts.cases.length, 'frames', frames.frames.length, 'total frames', trace.length);
})().catch((e) => { console.error(e); process.exit(1); });
