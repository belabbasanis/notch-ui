// Aerial grass LANDSCAPE, built terrain-first. p5.js global mode.
//
// Layer order:
//   1. TERRAIN    : warped low-frequency height field lit as a 2.5D surface
//                   (normals vs one sun) — broad dune/fold value shapes.
//   2. GRASS MASS : soft brush strokes that follow terrain contours, baked
//                   onto the smooth base — velvety, never isolated.
//   3. BLADES     : dense grid with cast shadows and cursor-driven lean.

// ══════════════════════════════════════════════════════════════════════
// ─── GRASS FIELD CONFIG ──────────────────────────────────────────────
// Every tuneable knob lives here. Nothing below this block should hold
// a "magic number" that changes the look — those all route through a
// named constant so this file has one place to iterate on the feel.
// ══════════════════════════════════════════════════════════════════════

// ─── BLADES ────────────────────────────────────────────────────────────
// Grid density and per-blade geometry. Density scales as (5/SPACING)^2 so
// SPACING = 5 gives "1.00 blade amount". Length uses the base range times
// LENMUL; width is BLADE_W * (BLADE_W_OFF + rand * BLADE_W_JIT).
const SPACING       = 5.0;   // grid step in px between blade bases
const JITTER_FRAC   = 0.6;   // per-blade position jitter as a fraction of SPACING
const LEN_MIN       = 9;     // shortest blade in px (before LENMUL)
const LEN_JITTER    = 9.75;  // extra random length in px (before LENMUL)
const LENMUL        = 1.05;  // global blade-length multiplier
const BLADE_W       = 2.1;   // base blade width in px
const BLADE_W_OFF   = 0.8;   // random-width offset (per-blade width = BLADE_W * (OFF + rand * JIT))
const BLADE_W_JIT   = 0.5;   // random-width jitter
const TIP_GAIN_BASE = 0.7;   // how much a blade tip catches gusts (base)
const TIP_GAIN_JIT  = 0.5;   // random extra tip-gain per blade

// ─── WIND ──────────────────────────────────────────────────────────────
// Global wind direction is a slow sine sway plus a macro-noise wobble.
// Per-blade wind angle adds a spatial noise wobble so gusts have shape.
// Sway magnitude scales with the gust field.
const WIND_ANG_BASE = 0.5;    // resting wind angle offset (rad)
const WIND_ANG_AMP  = 0.4;    // amplitude of the wind-direction sine sway
const WIND_ANG_FREQ = 0.0016; // frequency of that sine sway (per frame)
const WIND_MAC_AMP  = 0.4;    // macro-noise contribution to the wind angle
const WIND_MAC_FREQ = 0.0007; // macro-noise time frequency
const WIND_WOB_S    = 0.002;  // per-blade wind-angle wobble spatial freq
const WIND_WOB_AMP  = 0.4;    // per-blade wind-angle wobble amplitude (rad)
const WIND_MAG_BASE = 2;      // always-on sway magnitude in px
const WIND_MAG_GUST = 11;     // extra sway per unit gust

// ─── BOBBING (per-blade sine wave animating the blade tip) ────────────
// Each blade gets a random frequency in [BOB_HZ_BASE, BOB_HZ_BASE+BOB_HZ_JIT]
// and its own phase. Amplitude BOB_AMP is modulated by BOB_GUST_BASE +
// BOB_GUST_MIX * gust so bobbing is stronger under wind gusts.
const BOB_HZ_BASE   = 0.13;
const BOB_HZ_JIT    = 0.07;
const BOB_AMP       = 3.2;
const BOB_GUST_BASE = 0.35;
const BOB_GUST_MIX  = 0.65;

// ─── PRESSURE / CURSOR ────────────────────────────────────────────────
// Cursor pushes blade tips away with a teardrop-shaped influence region:
// a semicircle of radius HOVER_SIZE on the leading edge (in the cursor's
// motion direction), and a triangular tail of length HOVER_SIZE * HOVER_TAIL
// trailing behind. Only the top of each blade is affected — HOVER_TIP is
// the push fraction applied at the mid control point p2 (p1 = 0, p3 = 1).
const HOVER_STR     = 60;    // push strength in px inside the teardrop
const HOVER_SIZE    = 40;     // teardrop head radius (px)
const HOVER_TAIL    = 1.8;    // tail length as a multiple of HOVER_SIZE
const HOVER_TIP     = 0.10;   // push fraction at p2 (mid); p1 = 0, p3 = 1
const HOVER_VEL     = 0.6;    // fraction of mouse velocity added to the push
const VEL_SMOOTH    = 0.3;    // mouse velocity easing factor per frame
const CDIR_MIN_V    = 0.5;    // ignore velocities below this when rotating the teardrop
const CDIR_EASE     = 0.15;   // easing factor when rotating the teardrop to match motion

// ─── PERLIN NOISE ──────────────────────────────────────────────────────
// TER_FREQ / WARP shape the terrain. GUST_S / GUST_SPEED tile and advect
// the wind-gust noise field. HUE_* add per-pixel colour drift on top of
// the ramp so the field isn't flat: +hd nudges warm-olive, -hd cool-moss.
const TER_FREQ      = 0.00353;
const WARP          = 34;
const GUST_S        = 0.010;
const GUST_SPEED    = 0.050;
const HUE_S         = 0.02;   // hue-drift spatial freq
const HUE_AMP       = 7;      // hue-drift amplitude
const HUE_MIX_R     = 0.5;    // +hd nudges R by HUE_MIX_R,
const HUE_MIX_G     = 0.5;    //                G by HUE_MIX_G,
const HUE_MIX_B     = -0.4;   //                B by HUE_MIX_B (negative = cools)

// ─── SUN + SURFACE ─────────────────────────────────────────────────────
// Sun direction (normalised in setup). RELIEF scales the terrain normals
// used for lighting; AMB is the ambient floor; DIFF is the diffuse gain.
// AO_* control the ambient-occlusion darkening in troughs.
let LX = -0.6, LY = -0.45, LZ = 0.4;
const RELIEF        = 30;
const AMB           = 0.28;
const DIFF          = 1.02;
const AO_BASE       = 0.58;   // ambient-occlusion floor (troughs)
const AO_MUL        = 0.42;   // ambient-occlusion gain (crests)
const AO_LO         = -0.4;   // height that maps to AO = AO_BASE
const AO_HI         = 0.9;    // height range above AO_LO that maps to AO = AO_BASE + AO_MUL

// ─── CAST SHADOWS ──────────────────────────────────────────────────────
// A soft quadratic streak from the blade base along -sun direction. Alpha
// = SHADOW * SH_ALPHA_K per blade so the SHADOW slider drives the whole
// look. SH_BEND puts a gentle sideways curve on each streak.
const SHADOW        = 0.10;
const SH_ALPHA_K    = 0.22;
const SH_LEN_MUL    = 1.15;   // shadow length = L * SH_LEN_MUL + SH_LEN_ADD
const SH_LEN_ADD    = 6;
const SH_BEND       = 0.18;   // sideways bend as a fraction of shadow length
const SH_WIDTH      = 1.3;    // shadow line width = blade width * SH_WIDTH

// ─── COLOURS (vivid daylight greens) ───
// terrain/blade ramp: [position 0..1, [r,g,b]]
const RAMP = [
  [0.00, [ 20,  52,  26]],   // deep shadow green (troughs)
  [0.26, [ 46, 110,  44]],   // low mid
  [0.50, [ 86, 158,  64]],   // mid green
  [0.74, [140, 196,  88]],   // highlight
  [1.00, [186, 216, 120]],   // brightest tip
];

const BG_HEX      = "#12240f";               // page / canvas background (set in grass.html)
const SHADOW_RGB  = "10,24,12";              // cast-shadow colour (green-black)

// light washes (drawn with globalCompositeOperation = "lighter")
const AMBIENT  = ["rgba(205,228,158,0.09)", "rgba(175,208,120,0.03)", "rgba(175,208,120,0)"]; // sun-side wash, anchored ~ (0.22w, 0.16h), radius 0.95w
const SUNPATCH = ["rgba(214,234,160,0.05)", "rgba(188,216,128,0.018)", "rgba(188,216,128,0)"]; // 3 drifting patches, R = w*(0.34 + 0.06*i)
const CURSOR   = ["rgba(225,240,180,0.05)", "rgba(225,240,180,0)"];                            // hover glow, radius = HOVER_SIZE

// derived at setup(): unit vector from sun to ground shadow, and its perpendicular
let SDX = 0, SDY = 0, SPX = 0, SPY = 0;

// ─── PERFORMANCE ───────────────────────────────────────────────────────
// The blade loop runs for every blade every frame (~4k blades at notch
// size), so the per-frame work per blade must stay minimal:
//   - Everything static per blade (terrain sample, contour angle, wind
//     wobble, base colour) is precomputed once in buildScene().
//   - The gust noise field is sampled on a coarse grid once per frame
//     (~dozens of Perlin calls) and bilinearly interpolated per blade,
//     instead of two Perlin calls per blade (~8k/frame — the old cost).
//   - Cast shadows never move, so they are baked into the static base
//     image instead of stroked per frame.
//   - Blade fill is a single solid colour (base->tip blend) instead of a
//     per-blade per-frame createLinearGradient.
const GUST_CELL   = 40;     // px between gust-field samples; interpolated between
const TIP_BLEND   = 0.62;   // solid blade colour = lerp(base colour, tip colour, TIP_BLEND)
// Taper profile for the 5 blade outline samples: pow(1 - i/4, 0.9),
// precomputed because Math.pow per point per blade per frame adds up.
const TAPER = [1, 0.7724, 0.5359, 0.2872, 0];
let gustGrid = null, gustW = 0, gustH = 0;

let nTer, nWarp, nHue, nMac, nGust, nWob;
let lr, hr, Hg, Bg, Ag, base, acc = [], t = 0;
let pmx = 0, pmy = 0, vx = 0, vy = 0;
// Smoothed cursor motion direction (unit vector). Used to orient the
// cursor's teardrop influence region. Held between frames so a stationary
// cursor still displays its last-known bias rather than snapping to (0,0).
let cdx = 1, cdy = 0;

function setup() {
  // pixelDensity(1) is load-bearing on HiDPI (Retina) displays. buildScene()
  // fills the terrain via loadPixels()/updatePixels() and indexes the buffer
  // as `p = idx * 4` with idx in CSS-pixel space. Under the default density
  // of 2 the underlying buffer is 4x that size, so the loop only writes the
  // top-left quadrant and the rest of the buffer stays alpha=0 — which is
  // why the sketch shows a strip of clean terrain over a strip of visible
  // canvas backdrop. Forcing density 1 makes CSS pixels and device pixels
  // match 1:1 so the whole buffer is covered. Softness cost is negligible
  // at the notch's viewport size and the sketch is already using half-res
  // internally (lr, hr = width/2, height/2) anyway.
  pixelDensity(1);
  createCanvas(windowWidth, windowHeight);
  const m = Math.hypot(LX, LY, LZ); LX /= m; LY /= m; LZ /= m;
  // Ground shadow points away from the sun. Perpendicular is used to give
  // the cast-shadow streak a slight sideways bend so it doesn't look like
  // a straight-out line for every blade.
  const sm = Math.hypot(-LX, -LY) || 1;
  SDX = -LX / sm; SDY = -LY / sm;
  SPX = -SDY;    SPY =  SDX;
  nTer = (x, y) => noise(x + 1000, y + 1000) * 2 - 1;
  nWarp = (x, y) => noise(x + 3000, y + 3000) * 2 - 1;
  nHue = (x, y) => noise(x + 5000, y + 5000) * 2 - 1;
  nMac = (x, y) => noise(x + 7000, y + 7000) * 2 - 1;
  nGust = (x, y) => noise(x + 9000, y + 9000) * 2 - 1;
  nWob = (x, y) => noise(x + 11000, y + 11000) * 2 - 1;
  buildScene();
}

function ramp(b) {
  b = constrain(b, 0, 1);
  for (let i = 1; i < RAMP.length; i++) if (b <= RAMP[i][0]) {
    const a = RAMP[i - 1], c = RAMP[i], u = (b - a[0]) / (c[0] - a[0]);
    return [a[1][0] + (c[1][0] - a[1][0]) * u, a[1][1] + (c[1][1] - a[1][1]) * u, a[1][2] + (c[1][2] - a[1][2]) * u];
  }
  return RAMP[4][1];
}
function fbm(nz, x, y, f) { let a = 1, s = 0, n = 0, fx = x * f, fy = y * f; for (let o = 0; o < 3; o++) { s += a * nz(fx, fy); n += a; a *= 0.5; fx *= 2.03; fy *= 2.03; } return s / n; }
function hAt(x, y) { const wx = x + WARP * fbm(nWarp, x, y, TER_FREQ * 0.67), wy = y + WARP * fbm(nWarp, x + 99, y + 70, TER_FREQ * 0.67); return fbm(nTer, wx, wy * 0.7, TER_FREQ); }
function gi(ix, iy) { ix = ix < 0 ? 0 : ix >= lr ? lr - 1 : ix; iy = iy < 0 ? 0 : iy >= hr ? hr - 1 : iy; return iy * lr + ix; }
function bSample(x, y) { const fx = x * 0.5, fy = y * 0.5, ix = Math.floor(fx), iy = Math.floor(fy), tx = fx - ix, ty = fy - iy; const a = Bg[gi(ix, iy)], b = Bg[gi(ix + 1, iy)], c = Bg[gi(ix, iy + 1)], d = Bg[gi(ix + 1, iy + 1)]; return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty; }
function aNear(x, y) { return Ag[gi(Math.round(x * 0.5), Math.round(y * 0.5))]; }

function buildScene() {
  lr = width >> 1; hr = height >> 1;
  Hg = new Float32Array(lr * hr); Bg = new Float32Array(lr * hr); Ag = new Float32Array(lr * hr);
  for (let iy = 0; iy < hr; iy++) for (let ix = 0; ix < lr; ix++) Hg[iy * lr + ix] = hAt(ix * 2, iy * 2);

  const lc = createGraphics(lr, hr); lc.loadPixels();
  for (let iy = 0; iy < hr; iy++) for (let ix = 0; ix < lr; ix++) {
    const idx = iy * lr + ix;
    const gx = Hg[gi(ix + 1, iy)] - Hg[gi(ix - 1, iy)], gy = Hg[gi(ix, iy + 1)] - Hg[gi(ix, iy - 1)];
    let nx = -gx * RELIEF, ny = -gy * RELIEF, nz = 1; const nm = Math.hypot(nx, ny, nz); nx /= nm; ny /= nm; nz /= nm;
    let dif = nx * LX + ny * LY + nz * LZ; if (dif < 0) dif = 0;
    const Hh = Hg[idx], ao = AO_BASE + AO_MUL * constrain((Hh - AO_LO) / AO_HI, 0, 1);
    const b = constrain((AMB + DIFF * dif) * ao, 0, 1);
    Bg[idx] = b; Ag[idx] = Math.atan2(-gy, gx);
    // Organic olive/green variation — R and G climb together (yellowing),
    // B falls off (HUE_MIX_B is negative), so +hd nudges toward warm olive
    // and -hd toward cool moss. HUE_AMP is small so the ramp still owns
    // the colour story.
    const col = ramp(b), hd = nHue(ix * HUE_S, iy * HUE_S) * HUE_AMP;
    const p = idx * 4;
    lc.pixels[p] = col[0] + hd * HUE_MIX_R; lc.pixels[p + 1] = col[1] + hd * HUE_MIX_G; lc.pixels[p + 2] = col[2] + hd * HUE_MIX_B; lc.pixels[p + 3] = 255;
  }
  lc.updatePixels();

  base = createGraphics(width, height);
  base.drawingContext.imageSmoothingEnabled = true;
  base.image(lc, 0, 0, width, height);            // upscale = soft
  // grass-mass velvet along contours
  base.strokeCap(ROUND);
  const strokes = (width * height / 70) | 0;
  for (let s = 0; s < strokes; s++) {
    const x = Math.random() * width, y = Math.random() * height, ang = aNear(x, y) + random(-0.35, 0.35);
    const col = ramp(bSample(x, y) + random(-0.10, 0.10)), ln = 5 + Math.random() * 9;
    base.stroke(col[0], col[1], col[2], (0.10 + Math.random() * 0.12) * 255);
    base.strokeWeight(0.8 + Math.random() * 0.5);
    base.line(x, y, x + Math.cos(ang) * ln, y + Math.sin(ang) * ln);
  }

  // Blade field. Density scales as (5/SPACING)^2 so SPACING = 5 gives the
  // "amount = 1.00" default. Length, width, bobbing frequency, and tip
  // gain are all seeded from the config constants at the top of the file.
  acc = [];
  const step = SPACING;
  const jitter = step * JITTER_FRAC;
  for (let y = -step; y < height + step; y += step) for (let x = -step; x < width + step; x += step)
    acc.push({
      rx:    x + random(-jitter, jitter),
      ry:    y + random(-jitter, jitter),
      len:   (LEN_MIN + Math.random() * LEN_JITTER) * LENMUL,
      w:     BLADE_W * (BLADE_W_OFF + Math.random() * BLADE_W_JIT),
      phase: Math.random() * 6.283,
      fhz:   BOB_HZ_BASE + Math.random() * BOB_HZ_JIT,
      gain:  TIP_GAIN_BASE + Math.random() * TIP_GAIN_JIT,
      sh:    Math.random(),
    });
  acc.sort((a, b) => a.ry - b.ry);

  // Precompute everything that never changes per blade. This is the bulk
  // of the frame-time win: terrain brightness (bSample), contour angle
  // (aNear -> fx/fy), the Perlin wind wobble (nWob — one call per blade
  // per frame in the old code, now zero), and the static base colour.
  // cos/sin of the wobble are cached so the per-frame wind angle can be
  // composed via the angle-addition identity instead of two trig calls.
  for (const a of acc) {
    a.bb = bSample(a.rx, a.ry);
    const ang = aNear(a.rx, a.ry);
    a.fx = Math.cos(ang); a.fy = Math.sin(ang);
    const wob = nWob(a.rx * WIND_WOB_S, a.ry * WIND_WOB_S) * WIND_WOB_AMP;
    a.cw = Math.cos(wob); a.sw = Math.sin(wob);
    const kb = Math.min(1, Math.max(0, a.bb - 0.02 + 0.06 * (a.sh - 0.5)));
    a.cb = ramp(kb);
  }

  // Bake the cast shadows into the static base. Shadow position, length,
  // bend, width and alpha depend only on per-blade statics and the sun
  // direction — none of it moves with wind or cursor — so stroking them
  // per frame (one path per blade) was pure waste. Layering note: baked
  // shadows sit under the drifting sunlight patches now instead of over
  // them, but at alpha = SHADOW * SH_ALPHA_K (= 0.022) the difference is
  // invisible.
  if (SHADOW > 0) {
    const bctx = base.drawingContext;
    bctx.lineCap = "round";
    bctx.strokeStyle = `rgba(${SHADOW_RGB},${(SHADOW * SH_ALPHA_K).toFixed(3)})`;
    for (const a of acc) {
      const shLen = a.len * SH_LEN_MUL + SH_LEN_ADD;
      const bend  = shLen * SH_BEND;
      bctx.lineWidth = a.w * SH_WIDTH;
      bctx.beginPath();
      bctx.moveTo(a.rx, a.ry);
      bctx.quadraticCurveTo(
        a.rx + SDX * shLen * 0.5 + SPX * bend,
        a.ry + SDY * shLen * 0.5 + SPY * bend,
        a.rx + SDX * shLen,
        a.ry + SDY * shLen
      );
      bctx.stroke();
    }
  }
}

// Bilinear sample of the coarse per-frame gust grid. Clamped so blades
// with slightly negative coords (grid jitter) stay in range.
function gustAt(x, y) {
  let fx = x / GUST_CELL, fy = y / GUST_CELL;
  if (fx < 0) fx = 0; if (fy < 0) fy = 0;
  let ix = fx | 0, iy = fy | 0;
  if (ix > gustW - 2) ix = gustW - 2;
  if (iy > gustH - 2) iy = gustH - 2;
  const tx = fx - ix, ty = fy - iy, i = iy * gustW + ix;
  const a = gustGrid[i], b = gustGrid[i + 1], c = gustGrid[i + gustW], d = gustGrid[i + gustW + 1];
  return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty;
}

function draw() {
  t += 1;
  vx += (mouseX - pmx - vx) * VEL_SMOOTH; vy += (mouseY - pmy - vy) * VEL_SMOOTH; pmx = mouseX; pmy = mouseY;
  // Rotate the cursor's motion direction gradually toward the current
  // velocity vector. CDIR_MIN_V prevents jitter from rotating the teardrop
  // while the cursor is essentially stationary; CDIR_EASE keeps the
  // rotation visibly smooth rather than snapping frame-to-frame.
  const vmag = Math.hypot(vx, vy);
  if (vmag > CDIR_MIN_V) {
    const tx = vx / vmag, ty = vy / vmag;
    cdx += (tx - cdx) * CDIR_EASE; cdy += (ty - cdy) * CDIR_EASE;
    const cm = Math.hypot(cdx, cdy) || 1; cdx /= cm; cdy /= cm;
  }
  const inside = mouseX > 0 && mouseX < width && mouseY > 0 && mouseY < height;
  const ctx = drawingContext;

  image(base, 0, 0, width, height);                 // 1) terrain + grass mass

  // 2) drifting sunlight patches
  const wa = WIND_ANG_BASE + WIND_ANG_AMP * Math.sin(t * WIND_ANG_FREQ) + WIND_MAC_AMP * nMac(t * WIND_MAC_FREQ, 11);
  const wdx = Math.cos(wa), wdy = Math.sin(wa);
  ctx.globalCompositeOperation = "lighter";
  // Sun-side ambient wash: uses AMBIENT (3-stop). Additive compositing so it
  // brightens the sunlit corner without shifting the dominant hue.
  const ag = ctx.createRadialGradient(width * 0.22, height * 0.16, 0, width * 0.22, height * 0.16, width * 0.95);
  ag.addColorStop(0, AMBIENT[0]); ag.addColorStop(0.5, AMBIENT[1]); ag.addColorStop(1, AMBIENT[2]);
  ctx.fillStyle = ag; ctx.fillRect(0, 0, width, height);
  // Three drifting sunlight patches — all use the same SUNPATCH triple, radii
  // grow with i so they overlap into softer regions. R = w * (0.34 + 0.06*i).
  for (let i = 0; i < 3; i++) {
    const ph = t * 0.00045 * (i + 1) + i * 2.1;
    const cx = (0.5 + 0.42 * Math.sin(ph * 1.3 + i)) * width + wdx * 40 * Math.sin(ph);
    const cy = (0.45 + 0.4 * Math.cos(ph + i * 1.7)) * height + wdy * 40 * Math.sin(ph);
    const R = width * (0.34 + 0.06 * i), g = ctx.createRadialGradient(cx, cy, 0, cx, cy, R);
    g.addColorStop(0, SUNPATCH[0]); g.addColorStop(0.5, SUNPATCH[1]); g.addColorStop(1, SUNPATCH[2]);
    ctx.fillStyle = g; ctx.fillRect(0, 0, width, height);
  }
  // Cursor as a soft light glow, shaped as a teardrop: semicircular head at
  // the cursor position, triangular tail extending backward along the cursor's
  // motion direction. Drawn in a rotated local frame so the shape aligns with
  // the motion vector; radial gradient centred at the cursor fills the whole
  // path, so the head glows brightest and the tail fades to zero at the point.
  if (inside) {
    const R = HOVER_SIZE, tail = R * HOVER_TAIL, ang = Math.atan2(cdy, cdx);
    ctx.save();
    ctx.translate(mouseX, mouseY);
    ctx.rotate(ang);
    ctx.beginPath();
    // semicircle on the +x (leading) side
    ctx.arc(0, 0, R, -Math.PI / 2, Math.PI / 2);
    // triangle tail back to the spear tip at -tail
    ctx.lineTo(-tail, 0);
    ctx.closePath();
    const gs = ctx.createRadialGradient(0, 0, 0, 0, 0, tail);
    gs.addColorStop(0, CURSOR[0]);
    gs.addColorStop(1, CURSOR[1]);
    ctx.fillStyle = gs;
    ctx.fill();
    ctx.restore();
  }
  ctx.globalCompositeOperation = "source-over";

  // 3) DENSE grass field, tone driven by the terrain light
  //
  // Per-frame gust field: instead of two Perlin calls per blade (~8k/frame),
  // sample the gust noise on a GUST_CELL-spaced grid (a few dozen calls) and
  // bilinearly interpolate per blade in gustAt(). The gust field is smooth
  // by construction, so interpolating between 40px samples is lossless to
  // the eye.
  gustW = ((width / GUST_CELL) | 0) + 2;
  gustH = ((height / GUST_CELL) | 0) + 2;
  if (!gustGrid || gustGrid.length < gustW * gustH) gustGrid = new Float32Array(gustW * gustH);
  for (let gy = 0; gy < gustH; gy++) for (let gx = 0; gx < gustW; gx++) {
    const x = gx * GUST_CELL, y = gy * GUST_CELL;
    const proj = x * wdx + y * wdy, pp = -x * wdy + y * wdx;
    gustGrid[gy * gustW + gx] = (nGust(proj * GUST_S - t * GUST_SPEED, pp * GUST_S) + 1) / 2;
  }

  ctx.lineJoin = "round";
  const cwa = Math.cos(wa), swa = Math.sin(wa);   // per-frame wind angle, composed with cached per-blade wobble below
  const px = [], py = [];
  for (const a of acc) {
    const gR = gustAt(a.rx, a.ry), gust = gR * gR * (3 - 2 * gR);
    // cos/sin(wa + wob) via angle addition using the cached per-blade
    // cos/sin(wob) — no per-blade trig for the wind direction.
    const wca = cwa * a.cw - swa * a.sw;
    const wsa = swa * a.cw + cwa * a.sw;
    // `mag` is the sway magnitude in the wind direction; `flt` is the tip
    // bobbing sine wave — random per-blade phase/frequency (a.fhz, a.phase),
    // amplitude BOB_AMP, modulated so bobbing is stronger under gusts.
    const mag = WIND_MAG_BASE + gust * WIND_MAG_GUST;
    const flt = Math.sin(t * a.fhz + a.phase) * (BOB_GUST_BASE + BOB_GUST_MIX * gust) * BOB_AMP;
    let bx = wca * mag - wsa * flt, by = wsa * mag + wca * flt;
    // Cursor as a teardrop-shaped parting wind. Influence region: semicircle
    // of radius HOVER_SIZE on the +motion side, triangular tail of length
    // HOVER_SIZE * HOVER_TAIL on the -motion side. Blades inside the teardrop
    // lean away from the cursor with strength HOVER_STR plus a velocity lean.
    // Push is accumulated into `bcx/bcy` (separate from wind `bx/by`) so it
    // can be applied only at the blade tips — the base and lower control
    // point stay anchored, so the cursor only bends the top of the grass.
    let bcx = 0, bcy = 0;
    if (inside) {
      const rx = a.rx - mouseX, ry = a.ry - mouseY;
      // Transform blade offset into cursor-local coords: +lx = ahead of
      // motion (semicircle side), -lx = behind (tail side).
      const lx = rx * cdx + ry * cdy;
      const ly = rx * (-cdy) + ry * cdx;
      const R = HOVER_SIZE, tail = R * HOVER_TAIL;
      let yMax = 0, nAxial = 0, ok = false;
      if (lx >= 0 && lx <= R) {
        yMax = Math.sqrt(R * R - lx * lx);        // semicircular boundary
        nAxial = lx / R;
        ok = true;
      } else if (lx < 0 && lx >= -tail) {
        yMax = R * (1 + lx / tail);               // triangular boundary
        nAxial = -lx / tail;
        ok = true;
      }
      if (ok && Math.abs(ly) <= yMax) {
        const nLat = yMax > 0.001 ? ly / yMax : 0;
        const d = Math.hypot(nAxial, nLat);
        const inf = Math.max(0, 1 - d), inf2 = inf * inf;
        const rr = Math.hypot(rx, ry) || 1;
        bcx = (rx / rr) * inf2 * HOVER_STR + vx * inf2 * HOVER_VEL;
        bcy = (ry / rr) * inf2 * HOVER_STR + vy * inf2 * HOVER_VEL;
      }
    }
    const L = a.len, fx = a.fx, fy = a.fy;
    const p0x = a.rx, p0y = a.ry;
    // Wind uses the full cantilever (0.05 / 0.35 / 1.0). Cursor push is
    // tip-only: p1 stays anchored, p2 gets HOVER_TIP of the push (small),
    // p3 gets the full push. The result is that the cursor bends only the
    // top of each blade, not the whole shaft.
    const p1x = a.rx + fx * L * 0.33 + bx * 0.05, p1y = a.ry + fy * L * 0.33 + by * 0.05;
    const p2x = a.rx + fx * L * 0.66 + bx * 0.35 + bcx * HOVER_TIP, p2y = a.ry + fy * L * 0.66 + by * 0.35 + bcy * HOVER_TIP;
    const p3x = a.rx + fx * L + bx + bcx, p3y = a.ry + fy * L + by + bcy;

    // (Cast shadows are baked into `base` in buildScene() — nothing to
    // stroke here per frame.)

    for (let i = 0; i <= 4; i++) { const u = i / 4, m = 1 - u, A = m * m * m, C = 3 * m * m * u, E = 3 * m * u * u, G = u * u * u; px[i] = A * p0x + C * p1x + E * p2x + G * p3x; py[i] = A * p0y + C * p1y + E * p2y + G * p3y; }
    // Solid fill: the cached static base colour blended toward the gust-lit
    // tip colour. Replaces a per-blade per-frame createLinearGradient — at
    // ~2px blade widths the vertical gradient was invisible anyway, and
    // the field's tonal variation comes from bb/gust varying per blade.
    const kt = Math.min(1, a.bb + 0.14 + 0.32 * gust * a.gain);
    const ct = ramp(kt), cb = a.cb;
    const r = (cb[0] + (ct[0] - cb[0]) * TIP_BLEND) | 0;
    const g = (cb[1] + (ct[1] - cb[1]) * TIP_BLEND) | 0;
    const b = (cb[2] + (ct[2] - cb[2]) * TIP_BLEND) | 0;
    ctx.fillStyle = `rgb(${r},${g},${b})`;
    ctx.beginPath();
    for (let i = 0; i <= 4; i++) { const w = a.w * TAPER[i] * 0.5 + 0.1; const axx = (i < 4 ? px[i + 1] - px[i] : px[i] - px[i - 1]), ayy = (i < 4 ? py[i + 1] - py[i] : py[i] - py[i - 1]); const ln = Math.hypot(axx, ayy) || 1, nx = -ayy / ln, ny = axx / ln; if (i === 0) ctx.moveTo(px[i] + nx * w, py[i] + ny * w); else ctx.lineTo(px[i] + nx * w, py[i] + ny * w); }
    for (let i = 4; i >= 0; i--) { const w = a.w * TAPER[i] * 0.5 + 0.1; const axx = (i < 4 ? px[i + 1] - px[i] : px[i] - px[i - 1]), ayy = (i < 4 ? py[i + 1] - py[i] : py[i] - py[i - 1]); const ln = Math.hypot(axx, ayy) || 1, nx = -ayy / ln, ny = axx / ln; ctx.lineTo(px[i] - nx * w, py[i] - ny * w); }
    ctx.closePath(); ctx.fill();
  }
}

function windowResized() { resizeCanvas(windowWidth, windowHeight); buildScene(); }
