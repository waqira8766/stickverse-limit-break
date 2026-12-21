#!/usr/bin/env node
/**
 * apply_balance_patch.mjs — PREVIEW-ONLY patch printer for roster balance fixes.
 *
 * Takes a JSON patch list and prints a unified diff against the
 * src/fighters/roster/universes/*.ts source files. It NEVER writes, edits or
 * moves any file — the orchestrator reviews the diff and applies it itself.
 *
 * Usage:
 *   node tools/apply_balance_patch.mjs patch.json
 *   cat patch.json | node tools/apply_balance_patch.mjs
 *
 * Patch format (as emitted in godot/data/balance_report.json -> recommendations):
 * {
 *   "patches": [
 *     { "fighter": "goku", "field": "normals[3].damage", "value": 70 },
 *     { "fighter": "frieza", "field": "ultimate.damageMultiplier", "value": 0.42 },
 *     { "fighter": "broly", "field": "forms[name=\"Legendary\"].damageMultiplier", "value": 1.15 },
 *     { "fighter": "zoro", "field": "specials[1].cooldown", "value": 320 }
 *   ]
 * }
 *
 * Supported field paths (single-level index/name between two numeric keys):
 *   normals[i].<key> | specials[i].<key> | forms[i].<key> |
 *   forms[name="X"].<key> | ultimate.<key> | stats.<key>
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const UNIVERSES = path.join(ROOT, 'src', 'fighters', 'roster', 'universes');

const FIELD_RE = /^(\w+)(?:\[(\d+)\]|\[name="([^"]+)"\])?\.?(\w*)$/;

/** Parse `key: number` out of an object-literal text (first match). */
function setNumericField(objectText, key, value) {
  const re = new RegExp(`(\\b${key}\\s*:\\s*)(-?\\d+(?:\\.\\d+)?)`);
  const m = objectText.match(re);
  if (!m) return null;
  return {
    text: objectText.slice(0, m.index) + m[1] + String(value) + objectText.slice(m.index + m[0].length),
    oldValue: m[2],
  };
}

/** Extract the text of the `idx`-th top-level object inside a `key: [ ... ]` array,
 *  or the object whose `name:` matches, within a container object's text. */
function extractSubObject(containerText, arrayKey, selector) {
  const arrStart = containerText.search(new RegExp(`\\b${arrayKey}\\s*:\\s*\\[`));
  if (arrStart < 0) return null;
  let i = containerText.indexOf('[', arrStart) + 1; // start inside the array literal
  let depth = 0;
  let objStart = -1;
  let objDepth = 0;
  let index = -1;
  for (; i < containerText.length; i++) {
    const ch = containerText[i];
    if (ch === '{') {
      if (depth === 0) { index += 1; objStart = i; objDepth = 1; }
      else objDepth += 1;
      depth += 1;
    } else if (ch === '}') {
      depth -= 1;
      objDepth -= 1;
      if (objDepth === 0) {
        const objText = containerText.slice(objStart, i + 1);
        const match =
          selector.kind === 'index' ? index === selector.index :
          selector.kind === 'name' ? new RegExp(`\\bname\\s*:\\s*['"\`]${selector.name}['"\`]`).test(objText) :
          false;
        if (match) return objText;
      }
    } else if (ch === '[' && depth === 0 && objDepth === 0) {
      break; // end of this array's top level (nested arrays unsupported)
    } else if (ch === ']' && depth === 0 && objStart < 0) {
      break;
    }
  }
  return null;
}

/** Extract the object text following `key: {` inside a container (e.g. ultimate: {...}). */
function extractNamedObject(containerText, key) {
  const m = containerText.match(new RegExp(`\\b${key}\\s*:\\s*\\{`));
  if (!m) return null;
  const start = m.index + m[0].length - 1; // at '{'
  let depth = 0;
  for (let i = start; i < containerText.length; i++) {
    if (containerText[i] === '{') depth += 1;
    else if (containerText[i] === '}') {
      depth -= 1;
      if (depth === 0) return containerText.slice(start, i + 1);
    }
  }
  return null;
}

/** Split fighter spec object into lines and locate the object for a fighter id. */
function extractFighterObject(fileText, fighterId) {
  const idLine = fileText.search(new RegExp(`\\bid:\\s*['"\`]${fighterId}['"\`]`));
  if (idLine < 0) return null;
  // Walk back to the opening brace of this object literal.
  const open = fileText.lastIndexOf('{', idLine);
  let depth = 0;
  for (let i = open; i < fileText.length; i++) {
    if (fileText[i] === '{') depth += 1;
    else if (fileText[i] === '}') {
      depth -= 1;
      if (depth === 0) return { start: open, end: i + 1, text: fileText.slice(open, i + 1) };
    }
  }
  return null;
}

/** Apply one patch to a fighter object text. Returns {text, oldValue} or throws. */
function applyField(objText, fieldPath, value) {
  const m = fieldPath.match(FIELD_RE);
  if (!m) throw new Error(`unsupported field path: ${fieldPath}`);
  const [, container, indexStr, nameSel, leaf] = m;

  if (!indexStr && !nameSel) {
    // ultimate.x / stats.x — direct sub-object
    if (container === 'ultimate' || container === 'stats' || container === 'unlock') {
      const sub = extractNamedObject(objText, container);
      if (!sub) throw new Error(`sub-object ${container} not found`);
      const patched = setNumericField(sub, leaf, value);
      if (!patched) throw new Error(`field ${leaf} not found in ${container}`);
      return { text: objText.replace(sub, patched.text), oldValue: patched.oldValue };
    }
    const patched = setNumericField(objText, container, value);
    if (!patched) throw new Error(`field ${container} not found`);
    return patched;
  }

  const selector = indexStr !== undefined && indexStr !== ''
    ? { kind: 'index', index: Number(indexStr) }
    : { kind: 'name', name: nameSel };
  const sub = extractSubObject(objText, container, selector);
  if (!sub) throw new Error(`${container}[${JSON.stringify(selector)}] not found`);
  const patched = setNumericField(sub, leaf, value);
  if (!patched) throw new Error(`field ${leaf} not found in ${container}${fieldPath}`);
  return { text: objText.replace(sub, patched.text), oldValue: patched.oldValue };
}

/** Minimal LCS line diff producing a unified-diff-formatted string. */
function unifiedDiff(filename, oldText, newText, context = 3) {
  const a = oldText.split('\n');
  const b = newText.split('\n');
  // LCS table (files are small spec literals; worst ~800 lines is fine)
  const n = a.length, m2 = b.length;
  const dp = Array.from({ length: n + 1 }, () => new Uint16Array(m2 + 1));
  for (let i = n - 1; i >= 0; i--)
    for (let j = m2 - 1; j >= 0; j--)
      dp[i][j] = a[i] === b[j] ? dp[i + 1][j + 1] + 1 : Math.max(dp[i + 1][j], dp[i][j + 1]);
  const ops = [];
  let i = 0, j = 0;
  while (i < n && j < m2) {
    if (a[i] === b[j]) { ops.push([' ', a[i]]); i++; j++; }
    else if (dp[i + 1][j] >= dp[i][j + 1]) { ops.push(['-', a[i]]); i++; }
    else { ops.push(['+', b[j]]); j++; }
  }
  while (i < n) ops.push(['-', a[i++]]);
  while (j < m2) ops.push(['+', b[j++]]);

  // Build hunks with context
  const changed = ops.map((o, k) => (o[0] === ' ' ? -1 : k)).filter((k) => k >= 0);
  if (!changed.length) return '';
  const hunks = [];
  let start = 0;
  for (let c = 1; c <= changed.length; c++) {
    if (c === changed.length || changed[c] - changed[c - 1] > context * 2) {
      hunks.push([changed[start], changed[c - 1]]);
      start = c;
    }
  }
  let out = `--- a/${filename}\n+++ b/${filename}\n`;
  let aLine = 1, bLine = 1;
  let pos = 0;
  for (const [hStart, hEnd] of hunks) {
    const from = Math.max(0, hStart - context);
    const to = Math.min(ops.length, hEnd + context + 1);
    let aCount = 0, bCount = 0;
    for (let k = from; k < to; k++) { if (ops[k][0] !== '+') aCount++; if (ops[k][0] !== '-') bCount++; }
    const aStart = aLine + ops.slice(pos, from).filter((o) => o[0] !== '+').length;
    const bStart = bLine + ops.slice(pos, from).filter((o) => o[0] !== '-').length;
    out += `@@ -${aStart},${aCount} +${bStart},${bCount} @@\n`;
    for (let k = from; k < to; k++) {
      out += ops[k][0] + ops[k][1] + '\n';
      if (ops[k][0] !== '+') aLine++;
      if (ops[k][0] !== '-') bLine++;
    }
    pos = to;
  }
  return out;
}

// ---------------------------------------------------------------- main
function loadPatch() {
  const arg = process.argv[2];
  if (arg && arg !== '-') return JSON.parse(readFileSync(arg, 'utf8'));
  return JSON.parse(readFileSync(0, 'utf8')); // stdin
}

const input = loadPatch();
const patches = input.patches ?? (Array.isArray(input) ? input : null);
if (!patches) {
  console.error('patch JSON must be { "patches": [ { fighter, field, value } ] } or a bare array');
  process.exit(2);
}

import { readdirSync } from 'node:fs';
const files = readdirSync(UNIVERSES).filter((f) => f.endsWith('.ts')).sort();
const texts = new Map(files.map((f) => [f, readFileSync(path.join(UNIVERSES, f), 'utf8')]));

let failures = 0;
let diffCount = 0;
const nextTexts = new Map(texts); // staged, in-memory only

for (const p of patches) {
  const { fighter, field, value } = p;
  if (!fighter || !field || value === undefined) {
    console.error(`SKIP malformed patch: ${JSON.stringify(p)}`);
    failures++;
    continue;
  }
  const file = files.find((f) => new RegExp(`\\bid:\\s*['"\`]${fighter}['"\`]`).test(texts.get(f)));
  if (!file) {
    console.error(`SKIP fighter not found: ${fighter}`);
    failures++;
    continue;
  }
  const original = nextTexts.get(file);
  const obj = extractFighterObject(original, fighter);
  if (!obj) {
    console.error(`SKIP could not bracket spec object for ${fighter} in ${file}`);
    failures++;
    continue;
  }
  try {
    const { text: newObj, oldValue } = applyField(obj.text, field, value);
    const updated = original.slice(0, obj.start) + newObj + original.slice(obj.end);
    const d = unifiedDiff(`src/fighters/roster/universes/${file}`, original, updated);
    if (d) { console.log(d); diffCount++; }
    console.log(`# ${fighter} ${field}: ${oldValue} -> ${value} (preview only, nothing written)`);
    nextTexts.set(file, updated);
  } catch (err) {
    console.error(`SKIP ${fighter} ${field}: ${err.message}`);
    failures++;
  }
}

console.error(`\n${diffCount} diff(s) printed, ${failures} skipped. READ-ONLY: no files were modified.`);
if (failures) process.exit(1);
