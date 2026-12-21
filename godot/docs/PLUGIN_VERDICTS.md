# Godot 4.8 Rebuild — Plugin and Repository Verdicts

Verdicts are per repository, not per file: a REFERENCE ONLY row can still yield
a technique (recorded in `REPO_EVAL.md` §A). Licenses and activity checked
**2026-12-21**. Shipped code accepts MIT/Apache/CC0/CC-BY/OFL only; no GPL.

## A. Engine, Rigging, Destruction

| Repo | License | Target | Verdict | Why | Integration path |
| --- | --- | --- | --- | --- | --- |
| NoisyChain/Sakuga-Engine | MIT | 4.7 .NET (C#, net8), 2D | REFERENCE ONLY | Engine-as-template, not an addon; C# toolchain and 2D-only rules do not fit | Read `AnimationViewer.cs`, `FrameDataEvent.cs`, `SakugaProrations.cs`; copy no files |
| aminRX/shoto-fighter-godot | MIT code; art CC BY-NC | 4.4+ (tested 4.7.1), 2D | REFERENCE ONLY | Combat already ported; pixel 2D; Kung Fu Man sprites non-commercial | Test-taxonomy review for W22; never copy `assets/kfm` |
| Frisciaman/GodotFightingGame | MIT (blast-harbour) | 4.2–4.4 era, 2D | REJECT | One-commit re-upload/mirror of a 2024 demo with committed binaries | None; use upstream rollback repos if netcode is scheduled |
| VAST-AI-Research/UniRig | MIT (code and weights) | No Godot target (Python/PyTorch) | REFERENCE ONLY | Offline GPU auto-rigger; our rigs are code-defined, unskinned | Only if importing a skinned GLB; Blender retarget to the 28-bone contract |
| Bonbon-izo/rosalie-blackwood-character | MIT (incl. WiggleBone) | 4.7+ Forward Plus | ADAPT | Wrong art/renderer, but WiggleBone fills hair/sash secondary motion | Vendor runtime modifier to `godot/third_party/wigglebone/`; no editor plugin |
| seadaemon/Destronoi | MIT | 4.2.x (beta) | ADAPT | VST fracture fits W18 debris; plugin is `@tool` and non-deterministic | Port algorithm to `godot/scripts/physics_k/fracture_vst.gd`, seeded, pre-baked |
| Sods2/godot-mcp | MIT | 4.3–4.7 (not 4.8) | ADAPT | Useful dev MCP, but writes `.tscn`/`project.godot` and registers an autoload | Dev-only, read-only/validation tools; W22 owns evidence tooling |

**Vendored so far:** none. `godot/third_party/` is reserved for approved
MIT/Apache code lifts that keep their upstream `LICENSE` and an
`ATTRIBUTION_GODOT.md` row.

Section B (presentation, audio, remaining tooling) is W20's; this file only
claims section A.

## B. Presentation, Audio, Tools

Checked **2026-12-21** against Godot **4.8.stable** (released 2026-12-10), GL
Compatibility renderer, shipping to **web + Android + Linux**. Details, evidence
and integration notes live in `REPO_EVAL.md` §B.

| Repo | License | Target | Verdict | Why | Integration path |
| --- | --- | --- | --- | --- | --- |
| AzPepoze/godot-vrm | MIT (VRM samples separate) | 4.3+; spring-bone native linux/win/mac only | REFERENCE ONLY | MToon shader worth mining; no web/Android binaries, and we ship no VRM avatars | Read `addons/mtoon` shader math for W8; vendor nothing |
| hiinaspace/liltoon-godot | MIT | 4.6+, Vulkan Mobile only (alpha) | REFERENCE ONLY | One renderer we do not use; Unity `.mat` import assumes assets we cannot ship | Shader technique only; no `addons/liltoon_godot` |
| ramokz/phantom-camera | MIT | 4.4+; 4.8-beta load bug fixed in 0.12 | REFERENCE ONLY | Best-in-class, but delta damping breaks W17's tested tick-driven `FightCamera` | Fallback `addons/phantom_camera` (0.12.1.1) only if a free-roam camera is scheduled |
| effekseer/EffekseerForGodot4 | MIT runtime | GDExtension built to 4.2; web/Android present | REJECT | Binary `.efk` authored assets, native deps, open 4.7 shadow bug; W8 VFX is procedural | None |
| limbonaut/limboai | MIT | **4.8 only** (v1.9.0, 2026-12-12) | REFERENCE ONLY | Native ABI pinned to 4.8; W9's deterministic AI is already ported and contract says do not redesign | BT architecture only; `addons/limboai` with manual tick only if AI outgrows profiles |
| Wesley-Source/versatile-mobile-joystick | MIT | 4.x, v0.8, last push 2025-10 | REFERENCE ONLY | One stick, no buttons; duplicates W15 `touch_source`/`touch_controls`; untested on 4.7/4.8 | Mine dynamic-origin/deadzone feel; no addon |
| GitLab widgitgaming/godot/resonate | MIT (demo audio excluded) | 4.3+, tag 2.4.1 (Jan 2026), stale | ADAPT | Pooled 1D/2D/3D players + polyphony is real boilerplate; music stems do not fit procedural score | `godot/addons/resonate` sound pool only; patch `version="2.4.1-sv1"`; orchestrator adds `SvcSound` autoload |
| Northforge-Interactive/adaptive-music-godot | MIT | 4.x, v0.1.1 (Jul 2026) | REFERENCE ONLY | Needs pre-rendered tempo-locked stems; our score is procedural | Borrow bar-quantised transition bookkeeping in W14 |
| nathanhoad/godot_dialogue_manager | MIT | 4.6+; 4.8 update merged 2026-12-19 | REFERENCE ONLY | No branching dialogue in scope; static strings already flow through W10/W11 JSON | Revisit only for a story/tutorial script |
| FFmpeg 6.1.1 (installed) | GPL-3.0 binary (`--enable-gpl`, x264/x265) | System tool, not a Godot addon | ADOPT | Only step that yields reviewable MP4/WebM from Movie Maker AVI; already used by W22 | Keep in `tools_evidence/`; never ship or link; pin in evidence manifest |

**Counts:** 1 ADOPT, 1 ADAPT, 7 REFERENCE ONLY, 1 REJECT. The only addon touching
shipped code is Resonate, behind one orchestrator-owned autoload.
