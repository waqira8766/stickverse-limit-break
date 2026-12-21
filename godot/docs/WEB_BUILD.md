# Web Build — Stickverse: Limit Break (W56)

How the Godot 4.8 web export is produced, optimized and served.

## Pipeline

```
tools_build/build_web.sh        # W23: godot --export-release "Web" -> builds/web/ + serve check
tools_build/web_optimize.sh     # W56: delegates the export, then:
                                #   1. gzip -9 + brotli -11 on .wasm/.pck/.js/worklets
                                #   2. idempotent focus patch on the generated index.html
                                #   3. writes web/.htaccess + web/headers.conf
                                #   4. prints size table + deploy checklist
```

Run `tools_build/web_optimize.sh` (add `--no-export` to only re-compress existing
artifacts). It never edits `export_presets.cfg` (W23 owns it) and never deploys.

## Current export preset (read-only observation)

`Web` preset: `export_path=builds/web/index.html`, GL Compatibility renderer,
**`variant/thread_support=false` (single-threaded)**, extensions support off,
desktop VRAM texture compression on, canvas resize policy = adaptive.

## Compression strategy

The export itself is uncompressed. `web_optimize.sh` writes `.gz` and `.br`
sidecars next to each artifact so hosts can serve them with
`Content-Encoding: gzip` / `br` instead of compressing per-request.
Measured (2026-12-21, real numbers from the script):

| file              | original    | gzip -9     | brotli -11  | brotli % |
|-------------------|-------------|-------------|-------------|----------|
| index.wasm        | 32,012,415  | 9,550,079   | 6,810,862   | 21%      |
| index.pck         | 3,908,256   | 2,865,556   | 2,776,719   | 71%      |
| index.js          | 282,807     | 69,827      | 61,102      | 21%      |
| audio worklets    | 10,266      | 3,393       | 2,694       | ~26%     |
| **total (core)**  | **36,213,744** | **12,488,855** | **9,651,377** | **26%** |

Brotli-11 over the wire is ~9.7 MB total. The wasm dominates; the pck is already
dense (compressed resources) and barely improves further.

### Size budget targets (wire size, brotli)

- Now: ~9.7 MB total (wasm 6.8 MB + pck 2.8 MB).
- Near-term target: **< 12 MB total**, wasm < 8 MB — met.
- Mobile-friendly stretch goal: **< 6 MB**; would need wasm stripping
  (fewer modules in the template, e.g. dropping physics features not used on
  web) or splitting the pck. Not currently possible without a custom template.

## index.html wrapper

The Godot-generated page already provides canvas, splash and progress UI.
`web_optimize.sh` **patches** it (never regenerates): an idempotent
`data-w56-focus-patch` script block adds `tabindex` + click-to-focus so the game
receives keyboard input after one click. Re-running the optimizer is safe.

## Required HTTP headers

Browsers refuse to stream wasm served with the wrong MIME type:

- `.wasm` → `application/wasm` (**required**)
- `.js` → `application/javascript`
- `.pck` → `application/octet-stream`
- Precompressed sidecars → matching `Content-Encoding` (`br` / `gzip`)

Cross-origin headers:

- `Cross-Origin-Opener-Policy: same-origin` +
  `Cross-Origin-Embedder-Policy: require-corp` are **required only for
  threaded builds** (SharedArrayBuffer). The current export is single-threaded,
  so they are optional — but they are shipped anyway (harmless, future-proof).

Config files live in `web/.htaccess` (Apache) and `web/headers.conf` (nginx).

## Single-threaded vs threaded

| | single-threaded (current) | threaded |
|---|---|---|
| GitHub Pages | ✅ works — no custom headers possible | ❌ blocked, Pages cannot set COOP/COEP |
| Performance | physics/engine on one thread | workers + SharedArrayBuffer, faster frame pacing |
| Browser support | everything with WebGL2 | needs cross-origin isolation |

**GitHub Pages cannot set COOP/COEP, so the export must stay
`variant/thread_support=false` to deploy there.** Any real host (Apache/nginx/CDN)
can enable threads later by flipping the preset option (W23's call — request it
via the orchestrator) and keeping the shipped headers.

## No-auto-deploy rule

Nothing in this pipeline uploads, publishes or pushes anywhere. Deploying is a
human-approved manual step (AGENTS.md). The script only prints a checklist.

## WebGL2 / renderer risk notes

- Renderer is already `gl_compatibility` (mobile + desktop) — WebGL2-friendly.
- No `gdextension` / extension support in the web preset
  (`variant/extensions_support=false`); Jolt physics is built into Godot 4.8, so
  it is fine on web.
- `grep thread|gdextension project.godot` returns no hits — no project-level
  threading or GDExtension features that would break WebGL2.
- Minor risks, not blockers: MSAA 3D enabled (cost on weak GPUs, supported by
  WebGL2); `textures/vram_compression/import_etc2_astc=true` alongside
  desktop-only compression in the preset is fine (runtime picks per GPU).
- Audio uses Godot's audio worklets — supported in all modern browsers; the
  export ships the worklet JS files and they are included in compression.
