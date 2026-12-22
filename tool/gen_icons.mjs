// 梅梅影院 app icon generator (国风 themes).
//
// Usage (from meimei_application/):
//   node tool/gen_icons.mjs --preview            # all themes -> tmp/preview_<theme>.png
//   node tool/gen_icons.mjs --theme=paper        # write the chosen theme to every platform
//
// Themes: paper (宣纸红梅) | night (墨夜白梅) | red (中国红) | celadon (青瓷白梅) | seal (印章)
//
// Rendering is done by headless Edge/Chrome (no npm dependencies needed).

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PREVIEW = process.argv.includes('--preview');
const THEME_ARG = (process.argv.find((a) => a.startsWith('--theme=')) || '--theme=paper').split('=')[1];

// ---------------------------------------------------------------- themes
const PAPER = '#F4EAD3';
const VERMILION = '#C8372D';
const REDPLUM = {
  petal: ['#F9C3CB', '#EC7C8E', '#DB5068'],
  petalStroke: '#B02A44',
  centre: '#B52C47',
  stamenLine: '#8A2036',
  stamenDot: '#F4C95D',
  bud: ['#D4465F', '#EE8B9B'],
};
const WHITEPLUM = {
  petal: ['#FFFFFF', '#FCEBEE', '#F2B8C4'],
  petalStroke: '#C7788A',
  centre: '#D9667B',
  stamenLine: '#A8465C',
  stamenDot: '#F2BE4A',
  bud: ['#E58AA0', '#F7C6D0'],
};

const THEMES = {
  paper: {
    kind: 'branch',
    bg: [PAPER, PAPER],
    noise: [0.45, 0.33, 0.2, 0.32],
    vig: ['#9A7650', 0.26],
    moon: { c: '#E9A890', a0: 0.62, a1: 0.5 },
    hills: ['#BFAF93', '#8F7E68'],
    ink: '#2A201C',
    ...REDPLUM,
    seal: { bg: VERMILION, fg: PAPER },
  },
  night: {
    kind: 'branch',
    bg: ['#242C3E', '#0D1016'],
    noise: [1, 1, 1, 0.07],
    vig: ['#000000', 0.42],
    moon: { c: '#F6E7B8', a0: 0.96, a1: 0.9 },
    hills: ['#6A7790', '#3F4A60'],
    ink: '#6B5649',
    ...WHITEPLUM,
    seal: { bg: VERMILION, fg: '#F7EBD2' },
  },
  red: {
    kind: 'branch',
    bg: ['#C42B2F', '#8F1A20'],
    noise: [0.25, 0, 0, 0.2],
    vig: ['#3A0509', 0.35],
    moon: { c: '#F4CB7C', a0: 0.95, a1: 0.9 },
    hills: ['#7A1519', '#4E0C10'],
    ink: '#2B1411',
    ...WHITEPLUM,
    petalStroke: '#C98F7E',
    petal: ['#FFFFFF', '#FBEFE4', '#F0CDBE'],
    seal: { bg: '#F4EAD3', fg: '#B3262B' },
  },
  celadon: {
    kind: 'branch',
    bg: ['#D8E7DB', '#B4CDBE'],
    noise: [0.2, 0.3, 0.25, 0.26],
    vig: ['#4F6F62', 0.22],
    moon: { c: '#F6EDD2', a0: 0.96, a1: 0.9 },
    hills: ['#6F9484', '#46695B'],
    ink: '#1E2B27',
    ...WHITEPLUM,
    seal: { bg: VERMILION, fg: '#F4EAD3' },
  },
  seal: {
    kind: 'seal',
    bg: [PAPER, PAPER],
    noise: [0.45, 0.33, 0.2, 0.32],
    vig: ['#9A7650', 0.26],
    moon: { c: '#E9A890', a0: 0.5, a1: 0.4 },
    hills: ['#BFAF93', '#8F7E68'],
    ink: '#2A201C',
    ...WHITEPLUM,
    seal: { bg: VERMILION, fg: PAPER },
  },
};

// ---------------------------------------------------------------- geometry
const bez = (c, t) => {
  const u = 1 - t;
  const [p0, p1, p2, p3] = c;
  return [
    u * u * u * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t * t * t * p3[0],
    u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1],
  ];
};
const dbez = (c, t) => {
  const u = 1 - t;
  const [p0, p1, p2, p3] = c;
  return [
    3 * u * u * (p1[0] - p0[0]) + 6 * u * t * (p2[0] - p1[0]) + 3 * t * t * (p3[0] - p2[0]),
    3 * u * u * (p1[1] - p0[1]) + 6 * u * t * (p2[1] - p1[1]) + 3 * t * t * (p3[1] - p2[1]),
  ];
};
const f = (n) => n.toFixed(1);

/** Tapered ink stroke along a cubic bezier (thick -> thin, slightly wobbly). */
function taper(c, w0, w1, seed, fill, N = 90) {
  const L = [];
  const R = [];
  for (let i = 0; i <= N; i++) {
    const t = i / N;
    const [x, y] = bez(c, t);
    const [dx, dy] = dbez(c, t);
    const len = Math.hypot(dx, dy) || 1;
    const nx = -dy / len;
    const ny = dx / len;
    let w = w0 + (w1 - w0) * Math.pow(t, 0.85);
    w *= 1 + 0.09 * Math.sin(t * 11 + seed) + 0.05 * Math.sin(t * 29 + seed * 2);
    L.push([x + (nx * w) / 2, y + (ny * w) / 2]);
    R.push([x - (nx * w) / 2, y - (ny * w) / 2]);
  }
  const pts = [...L, ...R.reverse()].map((p) => `${f(p[0])} ${f(p[1])}`).join('L');
  const [ex, ey] = bez(c, 1);
  return `<path d="M${pts}Z" fill="${fill}"/><circle cx="${f(ex)}" cy="${f(ey)}" r="${f(w1 / 2)}" fill="${fill}"/>`;
}

/** Plum blossom: five round petals, deep centre, gold-tipped stamens. */
function blossom(T, x, y, r, rot = 0) {
  let s = '';
  for (let k = 0; k < 5; k++) {
    const a = ((rot + k * 72) * Math.PI) / 180;
    const cx = x + Math.sin(a) * r * 0.58;
    const cy = y - Math.cos(a) * r * 0.58;
    s += `<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(r * 0.52)}" fill="url(#petal)" stroke="${T.petalStroke}" stroke-opacity=".4" stroke-width="${f(r * 0.03)}"/>`;
  }
  s += `<circle cx="${f(x)}" cy="${f(y)}" r="${f(r * 0.16)}" fill="${T.centre}"/>`;
  for (let j = 0; j < 9; j++) {
    const a = ((rot + 12 + j * 40) * Math.PI) / 180;
    const len = r * (0.4 + 0.08 * (j % 2));
    const ex = x + Math.sin(a) * len;
    const ey = y - Math.cos(a) * len;
    s += `<line x1="${f(x)}" y1="${f(y)}" x2="${f(ex)}" y2="${f(ey)}" stroke="${T.stamenLine}" stroke-width="${f(Math.max(1.4, r * 0.03))}" stroke-linecap="round"/>`;
    s += `<circle cx="${f(ex)}" cy="${f(ey)}" r="${f(r * 0.055)}" fill="${T.stamenDot}"/>`;
  }
  return s;
}

const bud = (T, x, y, r) =>
  `<circle cx="${f(x)}" cy="${f(y)}" r="${f(r)}" fill="${T.bud[0]}"/><circle cx="${f(x)}" cy="${f(y)}" r="${f(r * 0.45)}" fill="${T.bud[1]}" opacity=".85"/>`;

/** Stalk from start point s to target (tx, ty). */
const stalk = ([sx, sy], tx, ty) => [
  [sx, sy],
  [sx + (tx - sx) * 0.3, sy + (ty - sy) * 0.1 - 6],
  [sx + (tx - sx) * 0.65, sy + (ty - sy) * 0.6],
  [tx, ty],
];

// ---------------------------------------------------------------- artwork
function sealMark(T, w, fontSize, textY, border) {
  return `<rect x="0" y="0" width="${w}" height="${w}" rx="${f(w * 0.07)}" fill="${T.seal.bg}"/>
    <rect x="${border}" y="${border}" width="${w - 2 * border}" height="${w - 2 * border}" rx="${f(w * 0.03)}" fill="none" stroke="${T.seal.fg}" stroke-opacity=".55" stroke-width="${f(w * 0.02)}"/>
    <text x="${w / 2}" y="${textY}" text-anchor="middle" font-family="KaiTi, SimKai, STKaiti, 'Kaiti SC', 'Noto Serif CJK SC', serif"
          font-size="${fontSize}" font-weight="700" fill="${T.seal.fg}" stroke="${T.seal.fg}" stroke-width="${f(fontSize * 0.022)}">梅</text>`;
}

function branchArt(T) {
  const TR = [[-220, 1040], [120, 930], [300, 800], [430, 660]];
  const B1 = [[430, 660], [540, 590], [650, 600], [790, 470]];
  const B2 = [[440, 650], [450, 540], [395, 440], [440, 290]];
  const [a0x, a0y] = bez(B1, 0.38);
  const TWa = [[a0x, a0y], [a0x + 25, a0y - 70], [a0x + 35, a0y - 130], [a0x + 95, a0y - 170]];
  const [b0x, b0y] = bez(B1, 0.62);
  const TWb = [[b0x, b0y], [b0x + 5, b0y + 70], [b0x + 50, b0y + 115], [b0x + 135, b0y + 125]];
  const [c0x, c0y] = bez(B2, 0.55);
  const TWc = [[c0x, c0y], [c0x - 40, c0y - 25], [c0x - 100, c0y - 45], [c0x - 175, c0y - 40]];
  const [d0x, d0y] = bez(B1, 0.2);
  const TWd = [[d0x, d0y], [d0x + 10, d0y + 50], [d0x + 40, d0y + 85], [d0x + 80, d0y + 110]];

  const [e1x, e1y] = bez(B1, 1);
  const [e2x, e2y] = bez(B2, 1);
  const ea = bez(TWa, 1);
  const eb = bez(TWb, 1);
  const ec = bez(TWc, 1);
  const ed = bez(TWd, 1);

  const budSpots = [
    [bez(B1, 0.84), e1x + 78, e1y + 54],
    [bez(B2, 0.8), e2x + 62, e2y + 60],
    [bez(TWa, 0.75), ea[0] + 62, ea[1] + 30],
  ];
  const budTwigs = budSpots.map(([s, tx, ty], i) => taper(stalk(s, tx, ty), 7, 3, 10 + i, T.ink)).join('');
  const moss = [[0.18, -14, 4], [0.3, 10, -12], [0.45, -8, 16], [0.58, 14, 2], [0.72, -12, -9], [0.86, 6, 14]]
    .map(([t, ox, oy], i) => {
      const [x, y] = bez(TR, t);
      return `<circle cx="${f(x + ox)}" cy="${f(y + oy)}" r="${f(3.2 + (i % 3) * 1.4)}" fill="${T.ink}"/>`;
    })
    .join('');

  const ink =
    taper(TR, 60, 30, 1, T.ink) +
    taper(B1, 30, 9, 2, T.ink) +
    taper(B2, 24, 7, 3, T.ink) +
    taper(TWa, 11, 3, 4, T.ink) +
    taper(TWb, 10, 3, 5, T.ink) +
    taper(TWc, 10, 3, 6, T.ink) +
    taper(TWd, 9, 3, 7, T.ink) +
    budTwigs +
    moss;

  const blossoms =
    blossom(T, ec[0] - 6, ec[1] + 4, 40, 20) +
    blossom(T, ed[0] + 6, ed[1] + 6, 34, 50) +
    blossom(T, eb[0] + 2, eb[1] + 2, 48, 10) +
    blossom(T, ea[0] + 4, ea[1] - 6, 50, 35) +
    blossom(T, e2x + 4, e2y - 8, 62, 0) +
    blossom(T, e1x + 6, e1y - 6, 74, 18) +
    bud(T, e1x + 78, e1y + 54, 15) +
    bud(T, e2x + 62, e2y + 60, 13) +
    bud(T, ea[0] + 62, ea[1] + 30, 12);

  return `
  <circle cx="700" cy="360" r="235" fill="url(#moon)"/>
  <path d="M300 1024 L300 880 C400 820 470 860 560 800 S760 790 1024 730 L1024 1024 Z" fill="url(#hill1)"/>
  <path d="M520 1024 L520 930 C620 880 700 920 800 870 S940 860 1024 840 L1024 1024 Z" fill="url(#hill2)"/>
  <g filter="url(#rough)">${ink}</g>
  <g filter="url(#roughSoft)">${blossoms}</g>
  <g transform="translate(792 790) rotate(-4)" filter="url(#rough)">${sealMark(T, 150, 112, 113, 9)}</g>`;
}

/** Minimal 印章 version: one big seal carrying 「梅」 + a white-plum branch across its corner. */
function sealArt(T) {
  const TR = [[1130, -80], [950, 90], [810, 180], [690, 292]];
  const [a0x, a0y] = bez(TR, 0.62);
  const TWa = [[a0x, a0y], [a0x + 30, a0y + 40], [a0x + 70, a0y + 70], [a0x + 120, a0y + 80]];
  const [b0x, b0y] = bez(TR, 0.82);
  const TWb = [[b0x, b0y], [b0x - 40, b0y - 20], [b0x - 90, b0y - 45], [b0x - 150, b0y - 50]];
  const ea = bez(TWa, 1);
  const eb = bez(TWb, 1);
  const [e0x, e0y] = bez(TR, 1);

  const ink =
    taper(TR, 56, 18, 3, T.ink) +
    taper(TWa, 14, 4, 4, T.ink) +
    taper(TWb, 12, 4, 5, T.ink) +
    taper(stalk(bez(TR, 0.4), 880, 40), 8, 3, 6, T.ink);
  const blossoms =
    blossom(T, eb[0] - 8, eb[1] + 2, 54, 14) +
    blossom(T, ea[0] + 6, ea[1] + 4, 62, 40) +
    blossom(T, e0x, e0y, 88, 6) +
    bud(T, 886, 36, 13);

  return `
  <circle cx="700" cy="340" r="250" fill="url(#moon)"/>
  <g transform="translate(150 330) rotate(-3 250 250)" filter="url(#rough)">${sealMark(T, 500, 380, 408, 21)}</g>
  <g filter="url(#rough)">${ink}</g>
  <g filter="url(#roughSoft)">${blossoms}</g>`;
}

const art = (T) => (T.kind === 'seal' ? sealArt(T) : branchArt(T));

function defs(T) {
  const stop = (o, c, a) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a}"/>`;
  return `
  <defs>
    <radialGradient id="petal" cx=".5" cy=".5" r=".5">
      ${stop(0, T.petal[0], 1)}${stop(0.6, T.petal[1], 1)}${stop(1, T.petal[2], 1)}
    </radialGradient>
    <radialGradient id="moon" cx=".5" cy=".5" r=".5">
      ${stop(0, T.moon.c, T.moon.a0)}${stop(0.85, T.moon.c, T.moon.a1)}${stop(1, T.moon.c, 0)}
    </radialGradient>
    <linearGradient id="hill1" x1="0" y1="0" x2="1" y2="0">
      ${stop(0, T.hills[0], 0)}${stop(0.4, T.hills[0], 0.38)}${stop(1, T.hills[0], 0.5)}
    </linearGradient>
    <linearGradient id="hill2" x1="0" y1="0" x2="1" y2="0">
      ${stop(0, T.hills[1], 0)}${stop(0.4, T.hills[1], 0.3)}${stop(1, T.hills[1], 0.42)}
    </linearGradient>
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
      ${stop(0, T.bg[0], 1)}${stop(1, T.bg[1], 1)}
    </linearGradient>
    <radialGradient id="vignette" cx=".5" cy=".5" r=".72">
      ${stop(0.55, T.vig[0], 0)}${stop(1, T.vig[0], T.vig[1])}
    </radialGradient>
    <filter id="rough" x="-10%" y="-10%" width="120%" height="120%">
      <feTurbulence type="fractalNoise" baseFrequency="0.045" numOctaves="3" seed="4" result="n"/>
      <feDisplacementMap in="SourceGraphic" in2="n" scale="7" xChannelSelector="R" yChannelSelector="G"/>
    </filter>
    <filter id="roughSoft" x="-10%" y="-10%" width="120%" height="120%">
      <feTurbulence type="fractalNoise" baseFrequency="0.05" numOctaves="2" seed="9" result="n"/>
      <feDisplacementMap in="SourceGraphic" in2="n" scale="3.5" xChannelSelector="R" yChannelSelector="G"/>
    </filter>
    <filter id="paper" x="0" y="0" width="100%" height="100%">
      <feTurbulence type="fractalNoise" baseFrequency="0.85" numOctaves="2" seed="3"/>
      <feColorMatrix values="0 0 0 0 ${T.noise[0]}  0 0 0 0 ${T.noise[1]}  0 0 0 0 ${T.noise[2]}  ${T.noise[3]} 0 0 0 -0.02"/>
    </filter>
    <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">
      <feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity=".32"/>
    </filter>
  </defs>`;
}

const background = () => `
  <rect width="1024" height="1024" fill="url(#bg)"/>
  <rect width="1024" height="1024" filter="url(#paper)"/>
  <rect width="1024" height="1024" fill="url(#vignette)"/>`;

/** mode: round (rounded square, transparent corners) | square (iOS) | mac | maskable */
function buildSvg(themeName, mode) {
  const T = THEMES[themeName];
  let body;
  switch (mode) {
    case 'square':
      body = background() + art(T);
      break;
    case 'maskable':
      body = background() + `<g transform="translate(102.4 102.4) scale(.8)">${art(T)}</g>`;
      break;
    case 'mac': {
      const s = 824 / 1024;
      body = `<rect x="100" y="100" width="824" height="824" rx="185" fill="${T.bg[0]}" filter="url(#shadow)"/>
        <g transform="translate(100 100) scale(${s})" clip-path="url(#clip)">${background()}${art(T)}</g>`;
      break;
    }
    default:
      body = `<g clip-path="url(#clip)">${background()}${art(T)}</g>`;
  }
  const rx = mode === 'mac' ? 230 : 228;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">${defs(T)}
  <clipPath id="clip"><rect width="1024" height="1024" rx="${rx}"/></clipPath>${body}</svg>`;
}

// ---------------------------------------------------------------- rendering
function findBrowser() {
  const candidates = [
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
  ];
  const hit = candidates.find((p) => fs.existsSync(p));
  if (!hit) throw new Error('Edge/Chrome not found');
  return hit;
}

/** jobs: [{key, theme, mode, size}] -> Map(key -> Buffer) */
function render(jobs) {
  const combos = [...new Set(jobs.map((j) => `${j.theme}:${j.mode}`))];
  const svgs = Object.fromEntries(combos.map((c) => [c, buildSvg(...c.split(':'))]));
  const html = `<!doctype html><meta charset="utf-8"><body><script>
const svgs = ${JSON.stringify(svgs)};
const jobs = ${JSON.stringify(jobs)};
(async () => {
  const imgs = {};
  for (const m in svgs) {
    const img = new Image();
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svgs[m]);
    await img.decode();
    imgs[m] = img;
  }
  const out = {};
  for (const j of jobs) {
    const c = document.createElement('canvas');
    c.width = c.height = j.size;
    const g = c.getContext('2d');
    g.imageSmoothingQuality = 'high';
    g.drawImage(imgs[j.theme + ':' + j.mode], 0, 0, j.size, j.size);
    out[j.key] = c.toDataURL('image/png');
  }
  const pre = document.createElement('pre');
  pre.id = 'out';
  pre.textContent = JSON.stringify(out);
  document.body.appendChild(pre);
})();
</script></body>`;
  const tmp = path.join(ROOT, 'tmp');
  fs.mkdirSync(tmp, { recursive: true });
  const htmlPath = path.join(tmp, 'icon_render.html');
  fs.writeFileSync(htmlPath, html);
  let dom;
  try {
    dom = execFileSync(
      findBrowser(),
      ['--headless=new', '--disable-gpu', '--virtual-time-budget=60000', '--dump-dom', 'file:///' + htmlPath.replace(/\\/g, '/')],
      { maxBuffer: 1 << 30, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] },
    );
  } finally {
    fs.rmSync(htmlPath, { force: true });
  }
  const m = dom.match(/<pre id="out">([\s\S]*?)<\/pre>/);
  if (!m) throw new Error('render failed: no output in DOM');
  const data = JSON.parse(m[1]);
  return new Map(Object.entries(data).map(([k, v]) => [k, Buffer.from(v.split(',')[1], 'base64')]));
}

// ---------------------------------------------------------------- targets
const pngSize = (file) => fs.readFileSync(file).readUInt32BE(16);

function buildIco(entries) {
  const n = entries.length;
  const head = Buffer.alloc(6 + 16 * n);
  head.writeUInt16LE(0, 0);
  head.writeUInt16LE(1, 2);
  head.writeUInt16LE(n, 4);
  let offset = head.length;
  entries.forEach(({ size, png }, i) => {
    const o = 6 + 16 * i;
    head.writeUInt8(size >= 256 ? 0 : size, o);
    head.writeUInt8(size >= 256 ? 0 : size, o + 1);
    head.writeUInt8(0, o + 2);
    head.writeUInt8(0, o + 3);
    head.writeUInt16LE(1, o + 4);
    head.writeUInt16LE(32, o + 6);
    head.writeUInt32LE(png.length, o + 8);
    head.writeUInt32LE(offset, o + 12);
    offset += png.length;
  });
  return Buffer.concat([head, ...entries.map((e) => e.png)]);
}

const walk = (dir, re) =>
  fs.existsSync(dir)
    ? fs.readdirSync(dir, { withFileTypes: true }).flatMap((d) => {
        const p = path.join(dir, d.name);
        return d.isDirectory() ? walk(p, re) : re.test(d.name) ? [p] : [];
      })
    : [];

function main() {
  if (PREVIEW) {
    const names = Object.keys(THEMES);
    const jobs = names.flatMap((n) => [
      { key: `${n}_round`, theme: n, mode: 'round', size: 720 },
      { key: `${n}_s64`, theme: n, mode: 'round', size: 64 },
    ]);
    const out = render(jobs);
    for (const [k, buf] of out) fs.writeFileSync(path.join(ROOT, 'tmp', `preview_${k}.png`), buf);
    console.log('previews written to tmp/preview_<theme>_round.png');
    return;
  }

  if (!THEMES[THEME_ARG]) throw new Error(`unknown theme "${THEME_ARG}"`);
  const theme = THEME_ARG;

  const targets = [];
  const add = (files, mode) => files.forEach((file) => targets.push({ file, mode, size: pngSize(file) }));
  add(walk(path.join(ROOT, 'macos/Runner/Assets.xcassets/AppIcon.appiconset'), /^app_icon_\d+\.png$/), 'mac');
  add(walk(path.join(ROOT, 'ios/Runner/Assets.xcassets/AppIcon.appiconset'), /\.png$/), 'square');
  add(walk(path.join(ROOT, 'android/app/src/main/res'), /^ic_launcher\.png$/), 'round');
  add(walk(path.join(ROOT, 'web/icons'), /^Icon-(192|512)\.png$/), 'round');
  add(walk(path.join(ROOT, 'web/icons'), /^Icon-maskable-.*\.png$/), 'maskable');
  add([path.join(ROOT, 'web/favicon.png')], 'round');

  const icoSizes = [16, 24, 32, 48, 64, 128, 256];
  const jobs = [
    ...targets.map((t, i) => ({ key: `t${i}`, theme, mode: t.mode, size: t.size })),
    ...icoSizes.map((s) => ({ key: `ico${s}`, theme, mode: 'round', size: s })),
    { key: 'source1024', theme, mode: 'round', size: 1024 },
  ];
  const out = render(jobs);

  targets.forEach((t, i) => fs.writeFileSync(t.file, out.get(`t${i}`)));
  console.log(`[${theme}] wrote ${targets.length} png files`);

  const ico = buildIco(icoSizes.map((s) => ({ size: s, png: out.get(`ico${s}`) })));
  fs.writeFileSync(path.join(ROOT, 'windows/runner/resources/app_icon.ico'), ico);
  console.log('wrote windows app_icon.ico');

  const srcDir = path.join(ROOT, 'assets/icon');
  fs.mkdirSync(srcDir, { recursive: true });
  fs.writeFileSync(path.join(srcDir, 'app_icon.svg'), buildSvg(theme, 'round'));
  fs.writeFileSync(path.join(srcDir, 'app_icon.png'), out.get('source1024'));
  console.log('wrote assets/icon/app_icon.{svg,png}');
}

main();
