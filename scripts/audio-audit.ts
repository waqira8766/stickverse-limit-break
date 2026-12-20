/**
 * Static SFX ID audit script.
 * Scans all emitted SFX IDs against the SfxLibrary and reports coverage.
 * Run with: ESBUILD_BINARY_PATH=/tmp/opencode/esbuild npx tsx scripts/audio-audit.ts
 */

import { SFX_LIBRARY, ALIASES, SFX_IDS, isKnownSfxId } from '../src/audio/SfxLibrary';

// All SFX IDs emitted by Battle, FighterSim, AbilitySystem, and Cinematics
// This list is manually maintained based on grep results from the codebase
const EMITTED_SFX_IDS: readonly string[] = Object.freeze([
  // From Battle.ts - fighter events
  'jump',
  'jump_double',
  'dash',
  'dash_air',
  'land',
  'swing',
  'swing_heavy',
  'transform',
  'charge_start',
  'guard_up',
  'guard_break',
  'denied',
  'body_fall',
  'counter',
  'parry',
  'block',
  
  // From Battle.ts - hit resolution
  'hit_light',
  'hit_heavy',
  'hit_energy',
  'hit_slam',
  'hit_void',
  
  // From Battle.ts - announcements
  'ko_call',
  'fight_call',
  'combo_accent',
  
  // From AbilitySystem.ts - special abilities
  'beam_fire',
  'void_release',
  'void_zone',
  'void_burst',
  'teleport',
  'jump_heavy',
  'slam',
  'rush_start',
  'swing_heavy',
  'barrier',
  'clash',
  'swing_light',
  
  // From Cinematics.ts - ultimate
  'ultimate_start',
  'ultimate_finish',
  'cinematic_hit',
  
  // From AudioEngine.ts - charge management
  'charge_stop',
  'charge_end',
  'charge_tick',
  
  // Form/awakening layers (new additions for Task 2)
  'form_loop',
  'form_end',
  'transform_loop',
  'transform_end',
  'ultimate_charge',
  
  // Additional aliases used in code
  'ko',
]);

interface AuditResult {
  id: string;
  status: 'direct' | 'alias' | 'missing' | 'fallback';
  resolvedTo?: string;
  family?: string;
}

function auditSfxId(id: string): AuditResult {
  const normalized = id.trim().toLowerCase();
  
  // Check if it's a direct library entry
  if (SFX_LIBRARY[normalized]) {
    return {
      id,
      status: 'direct',
      resolvedTo: normalized,
      family: SFX_LIBRARY[normalized].family,
    };
  }
  
  // Check if it's an alias
  if (ALIASES[normalized]) {
    const target = ALIASES[normalized];
    if (SFX_LIBRARY[target]) {
      return {
        id,
        status: 'alias',
        resolvedTo: target,
        family: SFX_LIBRARY[target].family,
      };
    }
  }
  
  // Check special cases
  if (normalized === 'charge_stop' || normalized === 'charge_end') {
    return {
      id,
      status: 'fallback',
      resolvedTo: 'charge_stop',
      family: 'fallback',
    };
  }
  
  // Check if it's known via isKnownSfxId
  if (isKnownSfxId(id)) {
    return {
      id,
      status: 'alias',
      resolvedTo: 'unknown (known via isKnownSfxId)',
    };
  }
  
  return {
    id,
    status: 'missing',
  };
}

function runAudit(): void {
  console.log('=== SFX Coverage Audit ===\n');
  
  const results: AuditResult[] = [];
  const missing: string[] = [];
  const byStatus: Record<string, AuditResult[]> = {
    direct: [],
    alias: [],
    missing: [],
    fallback: [],
  };
  
  for (const id of EMITTED_SFX_IDS) {
    const result = auditSfxId(id);
    results.push(result);
    byStatus[result.status].push(result);
    if (result.status === 'missing') {
      missing.push(id);
    }
  }
  
  // Print coverage table
  console.log('Coverage Summary:');
  console.log(`  Total emitted IDs: ${EMITTED_SFX_IDS.length}`);
  console.log(`  Direct matches: ${byStatus.direct.length}`);
  console.log(`  Alias matches: ${byStatus.alias.length}`);
  console.log(`  Fallback matches: ${byStatus.fallback.length}`);
  console.log(`  Missing: ${byStatus.missing.length}`);
  console.log(`  Coverage: ${((byStatus.direct.length + byStatus.alias.length + byStatus.fallback.length) / EMITTED_SFX_IDS.length * 100).toFixed(1)}%\n`);
  
  // Print detailed results
  console.log('=== Detailed Results ===\n');
  
  console.log('Direct matches:');
  for (const r of byStatus.direct.sort((a, b) => a.id.localeCompare(b.id))) {
    console.log(`  ✓ ${r.id} -> ${r.family} family`);
  }
  
  console.log('\nAlias matches:');
  for (const r of byStatus.alias.sort((a, b) => a.id.localeCompare(b.id))) {
    console.log(`  → ${r.id} -> ${r.resolvedTo} (${r.family ?? 'unknown'} family)`);
  }
  
  console.log('\nFallback matches:');
  for (const r of byStatus.fallback.sort((a, b) => a.id.localeCompare(b.id))) {
    console.log(`  ⚠ ${r.id} -> ${r.resolvedTo} (fallback)`);
  }
  
  if (missing.length > 0) {
    console.log('\n❌ MISSING SFX IDs (need to be added):');
    for (const id of missing.sort()) {
      console.log(`  ✗ ${id}`);
    }
    console.log('\nFATAL: Missing SFX IDs detected!');
    process.exit(1);
  } else {
    console.log('\n✅ All SFX IDs are covered!');
    process.exit(0);
  }
}

// Run the audit
runAudit();
