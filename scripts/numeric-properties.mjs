import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {buildNumericCases} from './lib/numeric-cases.mjs';
import {writeJsonAtomically} from './lib/write-json.mjs';

const root = path.resolve(import.meta.dirname, '..');
let mode = 'debug', argumentError;
for (const argument of process.argv.slice(2)) {
  if (argument === '--release' && mode === 'debug') mode = 'release';
  else argumentError = new Error('Usage: node scripts/numeric-properties.mjs [--release]');
}
const cli = process.env.JMES_CLI_PATH || path.join(root, '_build/js', mode, 'build/cmd/main/main.js');
const build = path.join(root, '_build');
const reportPath = path.join(build, 'numeric-' + mode + '-summary.json');
const failurePath = path.join(build, 'numeric-' + mode + '-failure.json');
const cap = 1024 * 1024;
const report = {schemaVersion: 1, status: 'running', mode, startedAt: new Date().toISOString(),
  cli: path.relative(root, cli), ciCommit: process.env.GITHUB_SHA || null,
  queries: 0, batches: 0, recoveryChecks: 0, rawInvalidProcesses: 0,
  inputBytes: 0, maxInputBytes: 0,
  outcomes: {finite: 0, zero: 0, invalidValue: 0, convertedNull: 0, invalidJson: 0}};
let active = [];
function save() { writeJsonAtomically(reportPath, report); }
function invoke(args, input) {
  const bytes = Buffer.byteLength(input);
  assert.ok(bytes <= cap, 'Numeric request exceeds 1 MiB input bound');
  report.inputBytes += bytes; report.maxInputBytes = Math.max(report.maxInputBytes, bytes);
  const result = spawnSync(process.execPath, ['--max-old-space-size=192', cli, ...args], {
    cwd: root, input, encoding: 'utf8', timeout: 15000, maxBuffer: 4 * 1024 * 1024,
  });
  assert.ifError(result.error);
  return result;
}
function passed(c, entry) {
  report.queries++;
  const outcome = entry === 'raw-invalid' ? 'invalidJson' : entry === 'string-invalid' ? 'convertedNull' :
    !c.expected.ok ? 'invalidValue' : c.expected.result === 0 ? 'zero' : 'finite';
  report.outcomes[outcome]++;
}
function check(actual, expected, id) {
  if (expected.ok) {
    // Compare binary64 exactly, treating both zero signs as the same JSON value.
    const normalized = {...actual, result: actual.result === 0 ? 0 : actual.result};
    assert.deepEqual(normalized, expected, id);
  } else {
    assert.equal(actual.ok, false, id);
    assert.equal(actual.error?.code, expected.code, id);
  }
}
function runBatches(cases, entry) {
  const raw = entry === 'raw-valid';
  const before = JSON.stringify({expression: 'to_number(@)', data: '17'});
  const after = JSON.stringify({expression: 'to_number(@)', data: '23'});
  let chunk = [], requests = [], bytes = Buffer.byteLength('[' + before + ',' + after + ']');
  function flush() {
    if (!chunk.length) return;
    active = chunk.map(c => ({...c, entry}));
    const payload = '[' + [before, ...requests, after].join(',') + ']';
    const result = invoke(['--batch', '--compact', '-'], payload);
    assert.equal(result.status, 0, (result.stderr || '').slice(0, 1200));
    assert.equal(result.stderr, '');
    const got = JSON.parse(result.stdout);
    assert.ok(Array.isArray(got), 'Numeric response must be an array');
    assert.equal(got.length, chunk.length + 2, 'Missing numeric responses');
    assert.deepEqual(got[0], {ok: true, result: 17});
    assert.deepEqual(got.at(-1), {ok: true, result: 23});
    report.batches++; report.recoveryChecks += 2;
    for (let i = 0; i < chunk.length; i++) {
      active = [{...chunk[i], entry}];
      check(got[i + 1], chunk[i].expected, chunk[i].id + ' ' + entry);
      passed(chunk[i], entry);
    }
    chunk = []; requests = [];
    bytes = Buffer.byteLength('[' + before + ',' + after + ']');
    save();
  }
  for (const c of cases) {
    const request = raw ? '{"expression":"to_number(@)","data":' + c.text + '}' :
      JSON.stringify({expression: 'to_number(@)', data: c.text});
    const size = Buffer.byteLength(request) + 1;
    assert.ok(size + Buffer.byteLength('[' + before + ',' + after + ']') <= cap);
    if (chunk.length && (chunk.length >= 64 || bytes + size > cap)) flush();
    chunk.push(c); requests.push(request); bytes += size;
  }
  flush();
}

fs.mkdirSync(build, {recursive: true});
fs.rmSync(failurePath, {force: true});
save();
try {
  if (argumentError) throw argumentError;
  const corpus = buildNumericCases();
  Object.assign(report, {seed: corpus.seed, corpusHash: corpus.corpusHash,
    families: corpus.families, validTexts: corpus.valid.length, invalidTexts: corpus.invalid.length,
    plannedQueries: (corpus.valid.length + corpus.invalid.length) * 2,
    textBytes: corpus.textBytes, maxTextUnits: corpus.maxTextUnits});
  const info = fs.statSync(cli);
  assert.ok(info.isFile() && info.size > 0, 'Missing numeric CLI artifact');
  report.cliSha256 = createHash('sha256').update(fs.readFileSync(cli)).digest('hex');
  save();
  runBatches(corpus.valid, 'string-valid');
  runBatches(corpus.valid, 'raw-valid');
  runBatches(corpus.invalid, 'string-invalid');
  for (const c of corpus.invalid) {
    active = [{...c, entry: 'raw-invalid', expected: {ok: false, code: 'invalid_json'}}];
    const result = invoke(['--compact', 'to_number(@)', '-'], c.text);
    assert.equal(result.status, 2, c.id + ' raw invalid syntax');
    assert.equal(result.stdout, '', 'Invalid raw JSON must not produce a partial result');
    assert.match(result.stderr, /^moon-jmes: invalid_json at [0-9]+: [^\r\n]*\r?\n$/);
    report.rawInvalidProcesses++; passed(c, 'raw-invalid'); save();
  }
  assert.equal(report.queries, report.plannedQueries);
  assert.deepEqual(report.outcomes, corpus.outcomes);
  assert.equal(report.recoveryChecks, report.batches * 2);
  report.status = 'passed';
} catch (error) {
  report.status = 'failed'; report.error = String(error.message).slice(0, 1200);
  if (active.length) {
    writeJsonAtomically(failurePath, {schemaVersion: 1, mode, seed: report.seed || null,
      corpusHash: report.corpusHash || null, cases: active});
    report.failure = path.relative(root, failurePath);
  }
  console.error('FAIL numeric ' + mode + ': ' + report.error);
  process.exitCode = 1;
} finally {
  report.finishedAt = new Date().toISOString(); save();
}
console.log('NUMERIC_SUMMARY ' + JSON.stringify(report));
