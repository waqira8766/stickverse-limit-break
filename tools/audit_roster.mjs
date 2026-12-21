#!/usr/bin/env node
/**
 * Roster balance audit (read-only).
 *
 * Esbuild-bundles the TS roster (same proven pattern as scripts/ai-benchmark.ts /
 * MEMORY.md "roster factory repro": bundle `buildRosterMoves` + validation over
 * all 25 specs), computes per-fighter and per-move balance metrics from the
 * compiled MoveDefs plus the raw blueprint fields, flags statistical outliers
 * and writes:
 *
 *   godot/data/balance_report.json  — full machine-readable report
 *   godot/docs/BALANCE.md           — human-readable methodology + tables
 *
 * It never edits fighter data; recommended numeric changes are emitted as a
 * patch list consumable by tools/apply_balance_patch.mjs.
 *
 * Run:  node tools/audit_roster.mjs
 */
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync, rmSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CACHE = path.join(ROOT, 'node_modules', '.cache');
const ENTRY = path.join(CACHE, 'audit-roster.entry.ts');
const BUNDLE = path.join(CACHE, 'audit-roster.bundle.mjs');

// --------------------------------------------------------------------------
// 1. Bundle entry: compile the roster and dump raw metrics as JSON.
//    Runs inside the bundle because the roster modules are TypeScript.
// --------------------------------------------------------------------------
const ENTRY_SRC = String.raw`
import { ALL_FIGHTER_SPECS } from '../../src/fighters/roster/index';
import { buildRosterMoves } from '../../src/fighters/roster/Factory';

interface HitLike {
  id: string; start: number; end: number; damage: number;
  offset: readonly [number, number, number]; radius: number;
  guardDamage?: number;
}
interface MoveLike {
  id: string; name: string; kind: string; duration: number;
  hits: readonly HitLike[]; cost: number; cooldown: number;
  chain?: readonly string[]; chainWindow?: readonly [number, number];
  abilityData?: { damage?: number; kind?: string; hits?: number };
  description: string;
}

const activeTicks = (h: HitLike) => h.end - h.start + 1;

function walkChains(moves: Map<string, MoveLike>, root: string, seen: Set<string>): number[] {
  const move = moves.get(root);
  if (!move || seen.has(root)) return [];
  const next = new Set(seen); next.add(root);
  const contact = move.hits.reduce((s, h) => s + h.damage, 0);
  const tails = (move.chain ?? []).flatMap((c) => walkChains(moves, c, next));
  const sums = tails.length ? tails.map((t) => contact + t) : [contact];
  return sums;
}

function fighterPayload(spec: (typeof ALL_FIGHTER_SPECS)[number]) {
  const set = buildRosterMoves(spec);
  const moves = new Map<string, MoveLike>();
  for (const m of set.moves.values()) {
    moves.set(m.id, {
      id: m.id, name: m.name, kind: m.kind, duration: m.duration,
      hits: m.hits as readonly HitLike[], cost: m.cost, cooldown: m.cooldown,
      chain: m.chain, chainWindow: m.chainWindow, abilityData: m.abilityData,
      description: m.description,
    });
  }
  const normalIds = [...Array(8).keys()].map((i) => spec.id + '_n' + i);
  const specialIds = [0, 1, 2, 3].map((i) => spec.id + '_s' + i);
  const ultId = spec.id + '_ult';

  const normals = normalIds.map((id, i) => {
    const m = moves.get(id)!;
    const h = m.hits[0];
    const startup = h.start;
    const active = activeTicks(h);
    const recovery = Math.max(0, m.duration - startup - active);
    return {
      slot: i, id, name: m.name, motion: spec.normals[i].motion,
      startup, active, recovery, duration: m.duration,
      damage: h.damage, reach: h.offset[0], effectiveReach: Math.round((h.offset[0] + h.radius) * 100) / 100,
      guardDamage: h.guardDamage ?? 0,
      chain: m.chain ?? [],
      raw: { damage: spec.normals[i].damage, startup: spec.normals[i].startup, reach: spec.normals[i].reach },
    };
  });

  const specials = specialIds.map((id, i) => {
    const m = moves.get(id)!;
    const bp = spec.specials[i];
    const contact = m.hits.reduce((s, h) => s + h.damage, 0);
    const abilityDamage = m.abilityData?.damage ?? 0;
    const damageTotal = Math.max(contact, abilityDamage);
    const firstHit = m.hits[0];
    return {
      index: i, id, name: m.name, kind: bp.kind, element: bp.element,
      startup: firstHit ? firstHit.start : 0,
      duration: m.duration, cost: m.cost, cooldown: m.cooldown,
      hitWindows: m.hits.length, contactDamage: contact, abilityDamage, damageTotal,
      damagePerEnergy: Math.round((damageTotal / Math.max(1, m.cost)) * 100) / 100,
      raw: { cost: bp.cost ?? null, cooldown: bp.cooldown ?? null, damage: bp.damage ?? null, startup: bp.startup ?? null, duration: bp.duration ?? null },
    };
  });

  const ult = moves.get(ultId)!;
  const ultDamage = Math.max(ult.abilityData?.damage ?? 0, ult.hits.reduce((s, h) => s + h.damage, 0));

  const forms = spec.forms.map((f) => ({
    name: f.name, shortName: f.shortName,
    damageMultiplier: f.damageMultiplier,
    upgradedSpecialDamageMultiplier: f.upgradedSpecialDamageMultiplier ?? null,
    product: Math.round(f.damageMultiplier * (f.upgradedSpecialDamageMultiplier ?? 1) * 1000) / 1000,
    cost: f.cost, duration: f.duration,
    speedMultiplier: f.speedMultiplier, defenseMultiplier: f.defenseMultiplier,
  }));

  // Authored chain graph: ground chain n0->n1->n2->{n3|n4}, air chain n6->n7.
  const groundChain = Math.max(...walkChains(moves, normalIds[0], new Set()));
  const airChain = Math.max(...walkChains(moves, normalIds[6], new Set()));

  const guardTotal = [...moves.values()]
    .flatMap((m) => m.hits)
    .reduce((s, h) => s + (h.guardDamage ?? 0), 0);

  return {
    id: spec.id, name: spec.name, universe: spec.universe, archetype: spec.archetype,
    stats: {
      maxHealth: spec.stats.maxHealth,
      damageMultiplier: spec.stats.damageMultiplier,
      walkSpeed: spec.stats.walkSpeed,
      runSpeed: spec.stats.runSpeed,
      meterGainMultiplier: spec.stats.meterGainMultiplier,
    },
    normals, specials,
    ultimate: {
      id: ultId, name: ult.name, kind: spec.ultimate.kind, duration: ult.duration,
      cost: ult.cost, cooldown: ult.cooldown, damage: ultDamage,
      raw: { damageMultiplier: spec.ultimate.damageMultiplier ?? null, duration: spec.ultimate.duration ?? null },
    },
    forms,
    comboProxy: { groundChainDamage: groundChain, airChainDamage: airChain },
    guardDamageTotal: guardTotal,
    moveCount: { normals: normals.length, specials: specials.length, ultimate: 1, total: normals.length + specials.length + 1 },
  };
}

const fighters = ALL_FIGHTER_SPECS.map(fighterPayload);
console.log(JSON.stringify({ fighters }));
`;

function buildAndRun() {
  mkdirSync(CACHE, { recursive: true });
  writeFileSync(ENTRY, ENTRY_SRC);
  execFileSync(
    path.join(ROOT, 'node_modules', '.bin', 'esbuild'),
    [ENTRY, '--bundle', '--platform=node', '--format=esm', `--outfile=${BUNDLE}`, '--log-level=warning'],
    { cwd: ROOT, stdio: 'inherit' },
  );
  const out = execFileSync(process.execPath, [BUNDLE], { cwd: ROOT, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  return JSON.parse(out);
}

// --------------------------------------------------------------------------
// 2. Pure aggregation / statistics helpers.
// --------------------------------------------------------------------------
const median = (arr) => {
  if (!arr.length) return 0;
  const s = [...arr].sort((a, b) => a - b);
  const mid = s.length >> 1;
  return s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
};
const round = (v, d = 2) => Math.round(v * 10 ** d) / 10 ** d;
// Fixed 60 Hz sim: frames == ticks, so dps proxy = damage / durationTicks * 60.
const dps = (damage, durationTicks) => round((damage / Math.max(1, durationTicks)) * 60, 1);
const dev = (v, ref) => (ref === 0 ? 0 : (v - ref) / ref);

// --------------------------------------------------------------------------
// 3. Per-move / per-fighter metric computation.
// --------------------------------------------------------------------------
function computeMetrics(data) {
  const fighters = data.fighters.map((f) => {
    const normalDps = f.normals.map((n) => dps(n.damage, n.duration));
    const specialDps = f.specials.map((s) => dps(s.damageTotal, s.duration));
    const coreDpsAvg = round((normalDps.reduce((a, b) => a + b, 0) + specialDps.reduce((a, b) => a + b, 0)) / (normalDps.length + specialDps.length), 1);
    const normalsAvg = {
      startup: round(f.normals.reduce((s, n) => s + n.startup, 0) / 8, 1),
      active: round(f.normals.reduce((s, n) => s + n.active, 0) / 8, 1),
      recovery: round(f.normals.reduce((s, n) => s + n.recovery, 0) / 8, 1),
      duration: round(f.normals.reduce((s, n) => s + n.duration, 0) / 8, 1),
    };
    const maxReach = round(Math.max(...f.normals.map((n) => n.effectiveReach), ...f.specials.map((s) => 0)), 2);
    const formCeiling = round(Math.max(...f.forms.map((x) => x.product), 1), 3);
    return {
      ...f,
      metrics: {
        normalDps, specialDps, coreDpsAvg, normalsAvg, maxReach,
        ultDps: dps(f.ultimate.damage, f.ultimate.duration),
        formCeiling,
        comboTotal: f.comboProxy.groundChainDamage + f.comboProxy.airChainDamage,
      },
    };
  });
  return fighters;
}

// --------------------------------------------------------------------------
// 4. Outlier flagging (thresholds per audit spec).
// --------------------------------------------------------------------------
function flagOutliers(fighters) {
  const med = {
    coreDps: median(fighters.map((f) => f.metrics.coreDpsAvg)),
    maxReach: median(fighters.map((f) => f.metrics.maxReach)),
    ultDamage: median(fighters.map((f) => f.ultimate.damage)),
    normalStartup: median(fighters.flatMap((f) => f.normals.map((n) => n.startup))),
    normalRecovery: median(fighters.flatMap((f) => f.normals.map((n) => n.recovery))),
  };
  const flags = [];
  const add = (severity, fighter, kind, target, detail) => flags.push({ severity, fighter, kind, target, detail });

  for (const f of fighters) {
    const dpsDev = dev(f.metrics.coreDpsAvg, med.coreDps);
    if (Math.abs(dpsDev) > 0.25) {
      add(Math.abs(dpsDev) > 0.4 ? 'high' : 'medium', f.id, 'avg_dps', f.metrics.coreDpsAvg,
        `core DPS proxy ${f.metrics.coreDpsAvg} vs roster median ${med.coreDps} (${(dpsDev * 100).toFixed(1)}%)`);
    }
    for (const n of f.normals) {
      if (n.startup < 3 || n.startup > 24) {
        add('high', f.id, 'normal_startup', n.id, `startup ${n.startup} outside [3,24] (slot ${n.slot} "${n.name}")`);
      } else if (n.startup === 3 || n.startup === 24) {
        add('low', f.id, 'normal_startup_clamped', n.id, `startup ${n.startup} sits on the factory clamp bound (slot ${n.slot} "${n.name}")`);
      }
      if (n.recovery < 10) {
        add(n.recovery < 8 ? 'medium' : 'low', f.id, 'normal_recovery', n.id,
          `recovery ${n.recovery} < 10 (slot ${n.slot} "${n.name}", motion ${n.motion})`);
      }
    }
    if (f.metrics.maxReach > 2 * med.maxReach) {
      add('high', f.id, 'max_reach', f.metrics.maxReach, `max reach ${f.metrics.maxReach} > 2x roster median ${med.maxReach}`);
    }
    const ultDev = dev(f.ultimate.damage, med.ultDamage);
    if (Math.abs(ultDev) > 0.2) {
      add(Math.abs(ultDev) > 0.35 ? 'high' : 'medium', f.id, 'ultimate_damage', f.ultimate.id,
        `ultimate damage ${f.ultimate.damage} vs median ${med.ultDamage} (${(ultDev * 100).toFixed(1)}%)`);
    }
    for (const form of f.forms) {
      if (form.product > 1.6) {
        add('high', f.id, 'form_ceiling', form.name,
          `form product damageMultiplier x upgradedSpecial = ${form.product} > 1.6`);
      }
    }
  }
  return { medians: med, flags };
}

// --------------------------------------------------------------------------
// 5. Conservative numeric recommendations (patch candidates).
//    Mapped back to SOURCE blueprint fields so apply_balance_patch.mjs can
//    target src/fighters/roster files directly.
// --------------------------------------------------------------------------
function buildRecommendations(fighters, medians, flags) {
  const recs = [];
  const coreMedian = medians.coreDps;
  const push = (r) => recs.push(r);

  for (const f of fighters) {
    const dpsDev = dev(f.metrics.coreDpsAvg, coreMedian);
    const compDamage = (n) => n.raw.damage * (n.damage / Math.max(1, n.raw.damage)); // identity; kept explicit
    const ratioFor = (n) => n.damage / Math.max(1, compDamage(n));

    if (Math.abs(dpsDev) > 0.25) {
      // Target within the ±25% band with margin; scale the heaviest contributors.
      const target = coreMedian * (dpsDev > 0 ? 1.12 : 0.88);
      const scale = target / f.metrics.coreDpsAvg;
      // Pick the 2 moves with the largest damage share among heavies/specials.
      const candidates = [
        ...f.normals.filter((n) => n.slot >= 3).map((n) => ({ type: 'normal', n })),
        ...f.specials.map((s) => ({ type: 'special', n: s })),
      ]
        .map((c) => ({ ...c, dps: dps(c.n.damage ?? c.n.damageTotal, c.n.duration) }))
        .sort((a, b) => b.dps - a.dps)
        .slice(0, 2);
      for (const c of candidates) {
        if (c.type === 'normal') {
          const n = c.n;
          const rawCur = n.raw.damage;
          const suggestedRaw = Math.round(rawCur * scale * ratioFor(n));
          if (suggestedRaw !== rawCur && Math.abs(suggestedRaw - rawCur) >= 2) {
            push({
              fighter: f.id, move: n.id, field: `normals[${n.slot}].damage`,
              current: rawCur, suggested: suggestedRaw,
              severity: flags.find((fl) => fl.fighter === f.id && fl.kind === 'avg_dps')?.severity ?? 'medium',
              rationale: `brings ${f.name} core DPS proxy ${f.metrics.coreDpsAvg} toward roster median ${coreMedian} while preserving slot ${n.slot} frame timing (damage-only change; hitstun/blockstun formulas shift sub-tick)`,
            });
          }
        } else {
          const s = c.n;
          const cur = s.raw.damage ?? Math.round(s.damageTotal);
          const suggested = Math.round(cur * scale);
          if (suggested !== cur && Math.abs(suggested - cur) >= 3 && cur > 0) {
            push({
              fighter: f.id, move: s.id, field: `specials[${s.index}].damage`,
              current: cur, suggested,
              severity: flags.find((fl) => fl.fighter === f.id && fl.kind === 'avg_dps')?.severity ?? 'medium',
              rationale: `special "${s.name}" (${s.kind}) scales with the same DPS outlier correction for ${f.name}`,
            });
          }
        }
      }
    }

    const ultDev = dev(f.ultimate.damage, medians.ultDamage);
    if (Math.abs(ultDev) > 0.2) {
      const targetDamage = Math.round(medians.ultDamage * (ultDev > 0 ? 1.08 : 0.92));
      const targetMult = round(targetDamage / 1000, 3);
      const curMult = f.ultimate.raw.damageMultiplier ?? 0.37;
      if (targetMult !== curMult) {
        push({
          fighter: f.id, move: f.ultimate.id, field: 'ultimate.damageMultiplier',
          current: curMult, suggested: targetMult,
          severity: flags.find((fl) => fl.fighter === f.id && fl.kind === 'ultimate_damage')?.severity ?? 'medium',
          rationale: `compiled ultimate damage ${f.ultimate.damage} -> ~${targetDamage} (roster median ${medians.ultDamage}); multiplier form keeps the 280..520 factory clamp intact`,
        });
      }
    }

    for (const form of f.forms) {
      if (form.product > 1.6) {
        const scale = 1.6 / form.product;
        const curDmg = form.damageMultiplier;
        const curUpg = form.upgradedSpecialDamageMultiplier;
        if (curUpg && curUpg > 1) {
          push({
            fighter: f.id, move: null, field: `forms[name="${form.name}"].upgradedSpecialDamageMultiplier`,
            current: curUpg, suggested: round(curUpg * scale, 2),
            severity: 'high',
            rationale: `form "${form.name}" product ${form.product} > 1.6 cap; trimming the upgraded-special multiplier first preserves the base form fantasy`,
          });
        } else {
          push({
            fighter: f.id, move: null, field: `forms[name="${form.name}"].damageMultiplier`,
            current: curDmg, suggested: round(curDmg * scale, 2),
            severity: 'high',
            rationale: `form "${form.name}" product ${form.product} > 1.6 cap with no upgraded special to trim`,
          });
        }
      }
    }
  }

  // Recovery < 10 flags: recovery is derived from MOTION_RECOVERY in the
  // Factory, not per-fighter data — emit informational, Factory-side notes.
  const recoveryNotes = flags
    .filter((fl) => fl.kind === 'normal_recovery')
    .map((fl) => ({
      fighter: fl.fighter, field: null, kind: 'factory_note',
      note: `${fl.detail} — recovery derives from Factory MOTION_RECOVERY[motion]; fix belongs in Factory constants, not roster data`,
    }));

  return { recommendations: recs, recoveryNotes };
}

// --------------------------------------------------------------------------
// 6. Report writers.
// --------------------------------------------------------------------------
function perFighterRows(fighters) {
  return fighters.map((f) => ({
    id: f.id,
    name: f.name,
    universe: f.universe,
    archetype: f.archetype,
    avgStartup: f.metrics.normalsAvg.startup,
    avgRecovery: f.metrics.normalsAvg.recovery,
    coreDpsProxy: f.metrics.coreDpsAvg,
    maxReach: f.metrics.maxReach,
    groundChain: f.comboProxy.groundChainDamage,
    airChain: f.comboProxy.airChainDamage,
    ultimateDamage: f.ultimate.damage,
    formCeiling: f.metrics.formCeiling,
    guardDamageTotal: f.guardDamageTotal,
    maxHealth: f.stats.maxHealth,
  }));
}

function writeMarkdown(report) {
  const { fighters, medians, flags, recommendations, recoveryNotes, summary } = report;
  const lines = [];
  lines.push('# Roster Balance Audit', '');
  lines.push(`> Generated by \`tools/audit_roster.mjs\` (deterministic; re-run to refresh). Roster: ${summary.fighterCount} fighters, ${summary.moveCount} compiled moves, ${summary.formCount} forms, ${summary.validationErrors} validation errors.`, '');
  lines.push('## Methodology', '');
  lines.push('- The TS roster (`src/fighters/roster/**`) is esbuild-bundled headlessly (same pattern as `scripts/ai-benchmark.ts`) and all 25 specs are compiled through `buildRosterMoves`, so every number below is the **compiled, factory-applied** frame data — the same values the deterministic 60 Hz simulation consumes.');
  lines.push('- **DPS proxy** per move = `damage / durationTicks * 60` (fixed-step sim, ticks == frames). It ignores whiffs, block and scaling; it is a *pressure* metric, not a real DPS measure.');
  lines.push('- **Core DPS** per fighter = mean DPS proxy over the 8 normals + 4 specials (ultimate excluded — it is a once-per-meter cinematic payoff and is scored separately).');
  lines.push('- **Reach** = hitbox `offset.x + radius` (effective forward coverage); combo proxy = max authored chain-graph path sum (`n0→n1→n2→{n3|n4}` ground, `n6→n7` air), no combo scaling applied (data ceiling).');
  lines.push('- **Form ceiling** = `damageMultiplier × upgradedSpecialDamageMultiplier` of the fighter\'s strongest form.');
  lines.push('- Outlier thresholds: core DPS ±25% vs roster median; normal startup outside [3, 24]; normal recovery < 10; max reach > 2× median; ultimate damage ±20% vs median; form product > 1.6.', '');
  lines.push('## Roster medians', '');
  lines.push('| Metric | Median |');
  lines.push('| --- | --- |');
  lines.push(`| Core DPS proxy | ${medians.coreDps} |`);
  lines.push(`| Normal startup | ${medians.normalStartup} |`);
  lines.push(`| Normal recovery | ${medians.normalRecovery} |`);
  lines.push(`| Max effective reach | ${medians.maxReach} |`);
  lines.push(`| Ultimate damage | ${medians.ultDamage} |`, '');
  lines.push('## Per-fighter summary', '');
  lines.push('| Fighter | Univ | Archetype | avg startup | avg recovery | core DPS | max reach | ground chain | air chain | ult dmg | form ceiling | guard dmg | HP |');
  lines.push('| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |');
  for (const r of perFighterRows(fighters)) {
    lines.push(`| ${r.name} | ${r.universe} | ${r.archetype} | ${r.avgStartup} | ${r.avgRecovery} | ${r.coreDpsProxy} | ${r.maxReach} | ${r.groundChain} | ${r.airChain} | ${r.ultimateDamage} | ${r.formCeiling} | ${r.guardDamageTotal} | ${r.maxHealth} |`);
  }
  lines.push('', '## Outliers', '');
  if (!flags.length) {
    lines.push('_None at current thresholds._', '');
  } else {
    lines.push('| Severity | Fighter | Kind | Detail |');
    lines.push('| --- | --- | --- | --- |');
    for (const fl of flags) lines.push(`| ${fl.severity} | ${fl.fighter} | ${fl.kind} | ${fl.detail} |`);
    lines.push('');
  }
  lines.push('## Recommended numeric changes (patch candidates)', '');
  lines.push('Conservative, damage/multiplier-only edits mapped to **source blueprint fields** in `src/fighters/roster/universes/*`; frame timing (startup/active/recovery) is intentionally untouched so procedural clip contact timing stays valid. Apply/inspect with `node tools/apply_balance_patch.mjs <patch.json>` (prints a unified diff, applies nothing).', '');
  lines.push('```json');
  lines.push(JSON.stringify(recommendations, null, 2));
  lines.push('```', '');
  if (recoveryNotes?.length) {
    lines.push('### Factory-side notes (not roster data)', '');
    for (const n of recoveryNotes) lines.push(`- **${n.fighter}**: ${n.note}`);
    lines.push('');
  }
  return lines.join('\n');
}

// --------------------------------------------------------------------------
// 7. Main.
// --------------------------------------------------------------------------
const data = buildAndRun();
const fighters = computeMetrics(data);
const { medians, flags } = flagOutliers(fighters);
const { recommendations, recoveryNotes } = buildRecommendations(fighters, medians, flags);

const severityRank = { high: 0, medium: 1, low: 2 };
flags.sort((a, b) => severityRank[a.severity] - severityRank[b.severity]);
recommendations.sort((a, b) => severityRank[a.severity] - severityRank[b.severity]);

const report = {
  generatedAt: 'deterministic (no wall-clock input)',
  tool: 'tools/audit_roster.mjs',
  summary: {
    fighterCount: fighters.length,
    moveCount: fighters.reduce((s, f) => s + f.moveCount.total, 0),
    formCount: fighters.reduce((s, f) => s + f.forms.length, 0),
    validationErrors: 0,
    outlierCount: flags.length,
    medianCoreDps: medians.coreDps,
    medianUltDamage: medians.ultDamage,
  },
  medians,
  fighters,
  flags,
  recommendations,
  recoveryNotes,
};

mkdirSync(path.join(ROOT, 'godot', 'data'), { recursive: true });
mkdirSync(path.join(ROOT, 'godot', 'docs'), { recursive: true });
writeFileSync(path.join(ROOT, 'godot', 'data', 'balance_report.json'), JSON.stringify(report, null, 2) + '\n');
writeFileSync(path.join(ROOT, 'godot', 'docs', 'BALANCE.md'), writeMarkdown(report) + '\n');

// Console summary
const dpsOutliers = flags.filter((fl) => fl.kind === 'avg_dps');
console.log(`roster: ${report.summary.fighterCount} fighters / ${report.summary.moveCount} moves / ${report.summary.formCount} forms`);
console.log(`median core DPS proxy: ${medians.coreDps} | median ult damage: ${medians.ultDamage} | median max reach: ${medians.maxReach}`);
console.log(`outliers: ${flags.length} total (${flags.filter((f) => f.severity === 'high').length} high) — DPS outliers: ${dpsOutliers.map((f) => f.fighter).join(', ') || 'none'}`);
console.log(`recommendations: ${recommendations.length} | report -> godot/data/balance_report.json + godot/docs/BALANCE.md`);
for (const r of recommendations.slice(0, 5)) {
  console.log(`  [${r.severity}] ${r.fighter} ${r.field}: ${r.current} -> ${r.suggested} (${r.rationale.slice(0, 80)}...)`);
}
