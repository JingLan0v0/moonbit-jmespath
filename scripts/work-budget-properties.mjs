import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {buildCases, probe} from './lib/work-budget-model.mjs';
import {propertyArtifactPaths} from './lib/property-artifacts.mjs';
import {writeJsonAtomically} from './lib/write-json.mjs';

const root = path.resolve(import.meta.dirname, '..');
const args = process.argv.slice(2);
let mode = 'debug', replay;
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--release' && mode === 'debug') mode = 'release';
  else if (args[i] === '--replay' && !replay && args[i + 1]) replay = path.resolve(args[++i]);
  else throw new Error('Usage: node scripts/work-budget-properties.mjs [--release] [--replay FILE]');
}
const harness = process.env.JMES_WORK_BUDGET_PATH || path.join(root, '_build/js', mode, 'build/test_support/work_budget/work_budget.js');
const {report, failure} = propertyArtifactPaths(root, 'work-budget', mode, replay);
fs.rmSync(report, {force: true});
let corpus, selected, corpusHash = null, active = [], passed = 0, batches = 0, recoveryChecks = 0;
// Isolate work-budget checks from the independent input/output shape limits.
// This is a conservative harness bound, not the library's size algorithm.
function responseWeight(value, depth = 1) {
  let weight = 64 + 8 * depth;
  if (typeof value === 'string') return weight + 6 * value.length;
  if (Array.isArray(value)) {
    for (const child of value) weight += responseWeight(child, depth + 1);
  } else if (value !== null && typeof value === 'object') {
    for (const key of Object.keys(value)) weight += 8 + 6 * key.length + responseWeight(value[key], depth + 1);
  }
  return weight;
}
function* chunks(cases) {
  const cap = 1024 * 1024, reserve = 4096;
  let chunk = [], inputBytes = reserve, responseUnits = reserve;
  for (const c of cases) {
    active = [c];
    const bytes = Buffer.byteLength(JSON.stringify({expression: c.expression, data: c.data})) + 1;
    const units = Object.hasOwn(c.expected, 'result') ?
      responseWeight({ok: true, result: c.expected.result}) : 1024;
    assert.ok(bytes <= cap - reserve, 'One budget request exceeds harness input bounds');
    assert.ok(units <= cap - reserve, 'One budget result exceeds harness output bounds');
    if (chunk.length && (chunk.length >= 200 || inputBytes + bytes > cap || responseUnits + units > cap)) {
      yield chunk;
      chunk = []; inputBytes = reserve; responseUnits = reserve;
    }
    chunk.push(c); inputBytes += bytes; responseUnits += units;
  }
  if (chunk.length) yield chunk;
}
try {
  fs.rmSync(failure, {force: true});
  corpus = buildCases();
  selected = corpus.probes;
  if (replay) {
    const stat = fs.statSync(replay);
    assert.ok(stat.size <= 8 * 1024 * 1024, 'Replay exceeds 8 MiB');
    const input = JSON.parse(fs.readFileSync(replay, 'utf8')).cases;
    assert.ok(Array.isArray(input) && input.length > 0 && input.length <= corpus.probes.length);
    selected = input.map(c => probe(c.expression, c.data, c.budget, c.label));
  }
  fs.rmSync(failure, {force: true});
  corpusHash = createHash('sha256').update(JSON.stringify(selected)).digest('hex');
  const groups = new Map();
  for (const c of selected) {
    if (!groups.has(c.budget)) groups.set(c.budget, []);
    groups.get(c.budget).push(c);
  }
  for (const [budget, cases] of groups) {
    for (const batch of chunks(cases)) {
      active = batch;
      const before = {expression: '@', data: 'budget-before'};
      const after = {expression: '@', data: 'budget-after'};
      const input = JSON.stringify({budget, requests: [before, ...active.map(({expression, data}) => ({expression, data})), after]});
      assert.ok(Buffer.byteLength(input) <= 1024 * 1024);
      const result = spawnSync(process.execPath, ['--max-old-space-size=192', harness], {
        cwd: root, input, encoding: 'utf8', timeout: 15000, maxBuffer: 4 * 1024 * 1024,
      });
      assert.ifError(result.error);
      assert.equal(result.status, 0, (result.stderr || '').slice(0, 1200));
      assert.equal(result.stderr, '');
      const got = JSON.parse(result.stdout);
      const chunk = active;
      assert.equal(got.length, chunk.length + 2);
      assert.deepEqual(got[0], {ok: true, result: 'budget-before'});
      assert.deepEqual(got.at(-1), {ok: true, result: 'budget-after'});
      recoveryChecks += 2;
      batches++;
      for (let i = 0; i < chunk.length; i++) {
        active = [chunk[i]];
        const actual = got[i + 1], expected = chunk[i].expected;
        if (Object.hasOwn(expected, 'result')) assert.deepEqual(actual, {ok: true, result: expected.result}, chunk[i].label);
        else {
          assert.equal(actual.ok, false, chunk[i].label);
          assert.equal(actual.error.code, expected.code);
          if (expected.code === 'limit_exceeded') assert.equal(actual.error.message, 'evaluation exceeds max_steps');
        }
        passed++;
      }
    }
  }
  const counts = {queries: passed, scenarios: replay ? null : corpus.scenarios,
    generatedScenarios: replay ? null : corpus.generatedScenarios, normativeScenarios: replay ? null : corpus.normativeScenarios,
    seed: corpus.seed, corpusHash, baseCorpusHash: corpus.corpusHash, batches, recoveryChecks,
    coverage: replay ? null : corpus.coverage};
  writeJsonAtomically(report, {status: 'passed', mode, ...counts, replay: replay || null,
    harness: path.relative(root, harness), ciCommit: process.env.GITHUB_SHA || null});
  console.log('PASS work-budget ' + mode + ': ' + passed + ' boundary queries');
  console.log('WORK_BUDGET_SUMMARY ' + JSON.stringify(counts));
} catch (error) {
  if (active.length) writeJsonAtomically(failure, {schemaVersion: 1, mode, seed: corpus?.seed ?? null, baseCorpusHash: corpus?.corpusHash ?? null, corpusHash, cases: active});
  writeJsonAtomically(report, {status: 'failed', mode, passed, batches, recoveryChecks,
    baseCorpusHash: corpus?.corpusHash ?? null, corpusHash,
    failure: active.length ? failure : null, replay: replay || null, error: String(error.message).slice(0, 1200)});
  console.error('FAIL work-budget ' + mode + ': ' + String(error.message).slice(0, 1200));
  process.exitCode = 1;
}
