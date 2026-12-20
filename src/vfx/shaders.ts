/**
 * Procedural GLSL for Stickverse VFX.
 *
 * Every visible effect is generated here: no image textures, atlases or remote
 * assets. The shaders are intentionally small and use only cheap analytic
 * shapes plus one or two value-noise octaves so the low preset stays inside the
 * mobile fill-rate budget.
 */

/** Shared hash / value noise / 3-octave fbm. */
export const NOISE_GLSL = /* glsl */ `
float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
  float v = 0.0;
  float a = 0.52;
  for (int i = 0; i < 3; i++) {
    v += a * vnoise(p);
    p = p * 2.03 + vec2(13.1, 7.7);
    a *= 0.5;
  }
  return v;
}
`;

/* ------------------------------------------------------------------ */
/* Pooled particles                                                     */
/* ------------------------------------------------------------------ */

/** Camera-facing instanced quad. `aCenter` is world space; rotation is in screen space. */
export const PARTICLE_VERTEX = /* glsl */ `
attribute vec3 aCenter;
attribute vec2 aSize;
attribute vec3 aColor;
attribute float aAlpha;
attribute float aAngle;
attribute float aSeed;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vSeed;

void main() {
  vUv = uv;
  vColor = aColor;
  vAlpha = aAlpha;
  vSeed = aSeed;

  float c = cos(aAngle);
  float s = sin(aAngle);
  vec2 local = vec2(position.x * c - position.y * s, position.x * s + position.y * c);

  vec4 mvPosition = modelViewMatrix * vec4(aCenter, 1.0);
  mvPosition.xy += local * aSize;
  gl_Position = projectionMatrix * mvPosition;
}
`;

/** Hot sparks / embers: soft elliptical body with a white-hot core. */
export const SPARK_FRAGMENT = /* glsl */ `
precision highp float;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vSeed;

void main() {
  vec2 p = vUv - 0.5;
  float across = abs(p.x) * 2.0;
  float along = abs(p.y) * 2.0;
  float body = smoothstep(1.0, 0.05, length(vec2(across * 1.65, along * 0.85)));
  float core = smoothstep(0.55, 0.0, length(vec2(across * 3.0, along * 1.15)));
  float flicker = 0.82 + 0.18 * sin(vSeed * 43.0);
  float alpha = (body * 0.6 + core * 0.9) * vAlpha * flicker;
  if (alpha < 0.005) discard;
  vec3 color = mix(vColor, vec3(1.0), core * 0.72);
  gl_FragColor = vec4(color, alpha);
}
`;

/** Round ember motes. */
export const EMBER_FRAGMENT = /* glsl */ `
precision highp float;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vSeed;

void main() {
  float d = length(vUv - 0.5) * 2.0;
  float glow = smoothstep(1.0, 0.0, d);
  float core = smoothstep(0.42, 0.0, d);
  float flicker = 0.65 + 0.35 * sin(vSeed * 61.0);
  float alpha = (glow * 0.42 + core * 0.72) * vAlpha * flicker;
  if (alpha < 0.005) discard;
  vec3 color = mix(vColor, vec3(1.0), core * 0.5);
  gl_FragColor = vec4(color, alpha);
}
`;

/** Ink smoke: dark irregular blot with the fighter's energy colour on the rim. */
export const INK_FRAGMENT = /* glsl */ `
precision highp float;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vSeed;

${NOISE_GLSL}

void main() {
  vec2 p = vUv - 0.5;
  float d = length(p) * 2.0;
  vec2 np = vUv * 3.4 + vSeed * 13.0;
  float n = fbm3(np);
  float n2 = fbm3(vUv * 7.5 - vSeed * 7.0 + 4.7);
  float shape = smoothstep(1.0, 0.1, d + (n - 0.5) * 0.55 + (n2 - 0.5) * 0.2);
  float alpha = shape * vAlpha * 0.7;
  if (alpha < 0.006) discard;
  vec3 rim = vColor * (0.3 + 0.7 * smoothstep(0.35, 0.95, d));
  vec3 color = mix(vec3(0.035, 0.028, 0.05), rim, smoothstep(0.2, 0.8, n));
  gl_FragColor = vec4(color, alpha);
}
`;

/* ------------------------------------------------------------------ */
/* Afterimages                                                          */
/* ------------------------------------------------------------------ */

export const AFTERIMAGE_VERTEX = /* glsl */ `
attribute vec3 aColor;
attribute float aBirth;
attribute float aLife;

uniform float uTime;

varying vec3 vColor;
varying float vAlpha;
varying float vLocalY;

void main() {
  vec4 world = instanceMatrix * vec4(position, 1.0);
  float age = (uTime - aBirth) / max(aLife, 0.001);
  vAlpha = pow(clamp(1.0 - age, 0.0, 1.0), 1.2);
  vColor = aColor;
  vLocalY = position.y;
  gl_Position = projectionMatrix * modelViewMatrix * world;
}
`;

export const AFTERIMAGE_FRAGMENT = /* glsl */ `
precision highp float;

varying vec3 vColor;
varying float vAlpha;
varying float vLocalY;

void main() {
  if (vAlpha < 0.004) discard;
  vec3 color = mix(vColor * 0.55, vColor, smoothstep(-0.5, 0.5, vLocalY));
  gl_FragColor = vec4(color, vAlpha * 0.38);
}
`;

/* ------------------------------------------------------------------ */
/* Fighter aura                                                         */
/* ------------------------------------------------------------------ */

export const AURA_VERTEX = /* glsl */ `
varying vec2 vUv;
varying vec3 vNormalW;
varying vec3 vViewDirW;

void main() {
  vUv = uv;
  vec4 world = modelMatrix * vec4(position, 1.0);
  vNormalW = normalize(mat3(modelMatrix) * normal);
  vViewDirW = normalize(cameraPosition - world.xyz);
  gl_Position = projectionMatrix * viewMatrix * world;
}
`;

export const AURA_FRAGMENT = /* glsl */ `
precision highp float;

uniform float uTime;
uniform float uIntensity;
uniform float uMode;
uniform vec3 uColor;

varying vec2 vUv;
varying vec3 vNormalW;
varying vec3 vViewDirW;

${NOISE_GLSL}

void main() {
  float h = clamp(vUv.y, 0.0, 1.0);
  float facing = abs(dot(normalize(vNormalW), normalize(vViewDirW)));
  float rim = pow(1.0 - facing, 1.4);
  // Plane UVs: fade all four edges so the crossed quads disappear into the
  // scene instead of reading as rectangular cards.
  float seam = smoothstep(0.0, 0.28, vUv.x) * (1.0 - smoothstep(0.72, 1.0, vUv.x));
  float vertical = 1.0 - smoothstep(0.5, 1.0, h);
  float flame = 0.0;

  if (uMode < 0.5) {
    // Solar column: high-contrast rising tongues with real holes between them.
    float t = uTime * (1.2 + h * 1.4);
    float n1 = fbm3(vec2(vUv.x * 8.0, h * 3.6 - t * 1.4));
    float n2 = fbm3(vec2(vUv.x * 16.0 + 3.7, h * 6.5 - t * 2.3));
    float tongues = smoothstep(0.5, 0.9, n1 * 0.72 + n2 * 0.42 + 0.1 * sin(vUv.x * 22.0 - t * 3.0));
    flame = pow(tongues, 1.5) * vertical;
  } else if (uMode < 1.5) {
    // Void mantle: thin, counter-rotating wisps.
    float t = uTime * 0.9;
    float wisp = sin(vUv.x * 22.0 + h * 14.0 - t * 2.2 + sin(h * 10.0 + t) * 2.4);
    wisp = smoothstep(0.62, 1.0, wisp * 0.5 + 0.5);
    float n = fbm3(vec2(vUv.x * 6.0 + t * 0.3, h * 2.4 - t * 0.8));
    flame = wisp * smoothstep(0.48, 0.9, n) * vertical;
  } else if (uMode < 2.5) {
    // God-Ki lightning: sharp vertical filaments with stochastic flashes.
    float t = uTime * 1.6;
    float n = fbm3(vec2(vUv.x * 4.0, h * 2.4 - t));
    float column = fract(vUv.x * 6.0 + (n - 0.5) * 0.9);
    float filament = pow(smoothstep(0.42, 0.0, abs(column - 0.5)), 3.0);
    float flash = smoothstep(0.78, 0.98, fbm3(vec2(vUv.x * 11.0 + t, h * 5.0 - t * 2.4)));
    flame = (filament * 0.7 + flash * 0.5) * (0.45 + 0.55 * vertical);
  } else {
    // Form wing shell: one swept feather fan per plane, rooted near the
    // inner-bottom of the quad. The mirrored twin mesh covers the other side.
    vec2 p = vec2(vUv.x - 0.18, vUv.y - 0.16);
    float flap = 0.05 * sin(uTime * 2.4);
    float ang = atan(p.y - flap, p.x * 1.35);
    float r = length(vec2(p.x * 1.15, p.y * 0.95));
    float feathers = 0.0;
    for (int i = 0; i < 3; i++) {
      float lobeAng = 0.30 + float(i) * 0.42 + flap * 0.6;
      float rib = smoothstep(0.30, 0.04, abs(ang - lobeAng));
      float along = smoothstep(0.10, 0.42, r) * smoothstep(0.98, 0.55, r);
      feathers = max(feathers, rib * along * (0.45 + 0.55 * (1.0 - float(i) * 0.18)));
    }
    flame = feathers * smoothstep(0.0, 0.05, p.x);
  }

  // Fade edge-on planes and the silhouette so additive accumulation never
  // becomes a flat slab around the character.
  float planeFade = smoothstep(0.05, 0.6, facing);
  float alpha = (0.01 + flame * 0.45) * uIntensity * planeFade * seam * vertical;
  if (alpha < 0.004) discard;
  vec3 color = mix(uColor, vec3(1.0), flame * 0.22);
  gl_FragColor = vec4(color, clamp(alpha, 0.0, 0.3));
}
`;

/* ------------------------------------------------------------------ */
/* Shockwave rings                                                      */
/* ------------------------------------------------------------------ */

export const RING_VERTEX = /* glsl */ `
attribute vec3 aCenter;
attribute vec3 aColor;
attribute float aRadius;
attribute float aAlpha;
attribute float aProgress;
attribute float aMode;
attribute float aSeed;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vProgress;
varying float vSeed;

void main() {
  vUv = uv;
  vColor = aColor;
  vAlpha = aAlpha;
  vProgress = aProgress;
  vSeed = aSeed;

  vec3 offset;
  if (aMode < 0.5) {
    offset = vec3(position.x, 0.0, position.y) * aRadius;
  } else {
    offset = vec3(position.x, position.y, 0.0) * aRadius;
  }
  gl_Position = projectionMatrix * modelViewMatrix * vec4(aCenter + offset, 1.0);
}
`;

export const RING_FRAGMENT = /* glsl */ `
precision highp float;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vProgress;
varying float vSeed;

${NOISE_GLSL}

void main() {
  vec2 p = (vUv - 0.5) * 2.0;
  float r = length(p);
  float a = atan(p.y, p.x);

  float outer = smoothstep(0.045, 0.0, abs(r - 0.9));
  float inner = smoothstep(0.03, 0.0, abs(r - 0.72)) * 0.6;
  float band = smoothstep(0.55, 0.0, abs(r - 0.82)) * 0.12;
  float tick = hash21(vec2(floor((a / 6.2831853 + 0.5) * 64.0), vSeed * 91.0));
  tick = step(0.78, tick) * smoothstep(0.025, 0.0, abs(r - 0.84));

  float alpha = (outer + inner + band + tick * 0.6) * vAlpha;
  if (alpha < 0.005) discard;
  vec3 color = mix(vColor, vec3(1.0), outer * 0.5 + inner * 0.2);
  gl_FragColor = vec4(color, clamp(alpha, 0.0, 0.95));
}
`;

/* ------------------------------------------------------------------ */
/* Anime smear arcs                                                     */
/* ------------------------------------------------------------------ */

export const SMEAR_VERTEX = /* glsl */ `
attribute vec3 aCenter;
attribute vec3 aColor;
attribute float aAlpha;
attribute float aAngle;
attribute float aSpan;
attribute float aThickness;
attribute float aRadius;
attribute float aSeed;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float aSpanV;
varying float aThicknessV;
varying float vSeed;

void main() {
  vUv = uv;
  vColor = aColor;
  vAlpha = aAlpha;
  aSpanV = aSpan;
  aThicknessV = aThickness;
  vSeed = aSeed;

  float c = cos(aAngle);
  float s = sin(aAngle);
  vec2 local = vec2(position.x * c - position.y * s, position.x * s + position.y * c);
  vec3 world = aCenter + vec3(local, 0.0) * aRadius;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(world, 1.0);
}
`;

export const SMEAR_FRAGMENT = /* glsl */ `
precision highp float;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float aSpanV;
varying float aThicknessV;
varying float vSeed;

void main() {
  vec2 p = (vUv - 0.5) * 2.0;
  float r = length(p);
  float ang = atan(p.y, p.x);
  if (ang < 0.0) ang += 6.2831853;

  float inArc = step(0.0, ang) * step(ang, aSpanV);
  float edge = smoothstep(0.0, 0.18, ang) * smoothstep(aSpanV, aSpanV - 0.28, ang);
  float band = smoothstep(aThicknessV, 0.0, abs(r - 0.55));
  float sharp = smoothstep(0.025, 0.0, abs(r - 0.64)) * 0.5;

  float alpha = (band + sharp) * inArc * edge * vAlpha * 0.9;
  if (alpha < 0.005) discard;
  vec3 color = mix(vColor, vec3(1.0), band * 0.35);
  gl_FragColor = vec4(color, clamp(alpha, 0.0, 0.95));
}
`;

/* ------------------------------------------------------------------ */
/* Ground impact decals                                                 */
/* ------------------------------------------------------------------ */

export const DECAL_VERTEX = /* glsl */ `
attribute vec3 aCenter;
attribute vec3 aColor;
attribute float aAlpha;
attribute float aRadius;
attribute float aSeed;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vSeed;

void main() {
  vUv = uv;
  vColor = aColor;
  vAlpha = aAlpha;
  vSeed = aSeed;
  vec3 offset = vec3(position.x, 0.0, position.y) * aRadius;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(aCenter + offset, 1.0);
}
`;

export const DECAL_FRAGMENT = /* glsl */ `
precision highp float;

varying vec2 vUv;
varying vec3 vColor;
varying float vAlpha;
varying float vSeed;

${NOISE_GLSL}

void main() {
  vec2 p = (vUv - 0.5) * 2.0;
  float r = length(p);
  float a = atan(p.y, p.x);

  float n = fbm3(vec2(a * 1.5 + vSeed * 7.0, r * 3.5 - vSeed * 3.0));
  float splat = smoothstep(1.0, 0.2, r + (n - 0.5) * 0.5);

  float cracks = 0.0;
  for (int i = 0; i < 6; i++) {
    float ca = float(i) * 1.0471976 + vSeed * 2.0;
    float da = mod(a - ca + 3.14159265, 6.2831853) - 3.14159265;
    float len = 0.55 + hash21(vec2(vSeed * 17.0, float(i))) * 0.55;
    float spoke = smoothstep(0.045, 0.0, abs(da)) * smoothstep(len, 0.12, r);
    cracks = max(cracks, spoke);
  }

  float halo = smoothstep(0.16, 0.0, abs(r - 0.35)) * 0.1;
  float alpha = (splat * 0.28 + cracks * 0.45 + halo) * vAlpha;
  if (alpha < 0.004) discard;
  vec3 color = mix(vec3(0.02, 0.018, 0.03), vColor * 0.55, cracks * 0.8 + splat * 0.15);
  gl_FragColor = vec4(color, clamp(alpha, 0.0, 0.85));
}
`;

/* ------------------------------------------------------------------ */
/* Ribbon trails                                                        */
/* ------------------------------------------------------------------ */

export const RIBBON_VERTEX = /* glsl */ `
attribute float aAlpha;

varying float vAlpha;
varying vec2 vUv;

void main() {
  vUv = uv;
  vAlpha = aAlpha;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}
`;

export const RIBBON_FRAGMENT = /* glsl */ `
precision highp float;

uniform vec3 uColor;
uniform float uOpacity;

varying float vAlpha;
varying vec2 vUv;

void main() {
  float band = sin(clamp(vUv.x, 0.0, 1.0) * 3.14159265);
  float alpha = vAlpha * (0.15 + 0.85 * band) * uOpacity;
  if (alpha < 0.004) discard;
  vec3 color = mix(uColor, vec3(1.0), band * 0.35);
  gl_FragColor = vec4(color, alpha);
}
`;

/* ------------------------------------------------------------------ */
/* Projectiles and zones                                                */
/* ------------------------------------------------------------------ */

export const QUAD_VERTEX = /* glsl */ `
varying vec2 vUv;

void main() {
  vUv = uv;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}
`;

export const PROJECTILE_FRAGMENT = /* glsl */ `
precision highp float;

uniform vec3 uColor;
uniform float uTime;
uniform float uAlpha;
uniform float uMode;

varying vec2 vUv;

void main() {
  vec2 p = (vUv - 0.5) * 2.0;
  float alpha = 0.0;
  vec3 color = uColor;

  if (uMode < 0.5) {
    // Solar lance: spear head, white core and a flickering tail.
    float head = smoothstep(0.52, 0.0, length(vec2(p.x - 0.18, p.y * 2.3)));
    float core = smoothstep(0.18, 0.0, abs(p.y)) * smoothstep(-0.9, 0.2, p.x);
    float tail = smoothstep(0.34, 0.0, abs(p.y)) * smoothstep(-1.0, 0.0, p.x)
      * (0.55 + 0.45 * sin(p.x * 18.0 - uTime * 24.0));
    alpha = (head * 0.85 + core * 0.55 + tail * 0.32) * uAlpha;
    color = mix(uColor, vec3(1.0), head * 0.55 + core * 0.35);
  } else {
    // Void pulse: dark core held by a bright seam.
    float d = length(p);
    float orb = smoothstep(0.72, 0.35, d);
    float rim = smoothstep(0.075, 0.0, abs(d - 0.68));
    float ring = smoothstep(0.06, 0.0, abs(d - (0.9 + 0.05 * sin(uTime * 5.0))));
    alpha = (orb * 0.55 + rim * 0.8 + ring * 0.45) * uAlpha;
    color = mix(vec3(0.01, 0.005, 0.03), uColor, rim * 0.75 + ring * 0.55);
  }

  if (alpha < 0.004) discard;
  gl_FragColor = vec4(color, clamp(alpha, 0.0, 1.0));
}
`;

export const ZONE_FRAGMENT = /* glsl */ `
precision highp float;

uniform vec3 uColor;
uniform float uTime;
uniform float uAlpha;
uniform float uProgress;

varying vec2 vUv;

${NOISE_GLSL}

void main() {
  vec2 p = (vUv - 0.5) * 2.0;
  float r = length(p);
  float a = atan(p.y, p.x);

  float swirl = 0.5 + 0.5 * sin(a * 3.0 + r * 10.0 - uTime * 2.2);
  float n = fbm3(vec2(a * 1.4 + uTime * 0.05, r * 3.0 - uTime * 0.15));
  float field = smoothstep(1.0, 0.15, r) * smoothstep(0.05, 0.5, r)
    * (0.35 + 0.65 * swirl) * (0.5 + 0.5 * n);
  float ring = smoothstep(0.05, 0.0, abs(r - 0.82)) + 0.55 * smoothstep(0.035, 0.0, abs(r - 0.58));

  float alpha = (field * 0.45 + ring * 0.7) * uAlpha * (0.65 + 0.35 * uProgress);
  if (alpha < 0.005) discard;
  vec3 color = mix(vec3(0.015, 0.01, 0.035), uColor, ring * 0.7 + field * 0.45);
  gl_FragColor = vec4(color, clamp(alpha, 0.0, 0.9));
}
`;
