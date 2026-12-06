import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import test from 'node:test';

function fixture(t, response) {
  const parent = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(parent, 'moonjmes-numeric-tests-'));
  t.after(() => {
    const resolved = fs.realpathSync(root);
    assert.equal(path.dirname(resolved), parent);
    assert.ok(path.basename(resolved).startsWith('moonjmes-numeric-tests-'));
    fs.rmSync(resolved, {recursive: true, force: true});
  });
  const project = path.resolve(import.meta.dirname, '..');
  for (const file of ['scripts/numeric-properties.mjs', 'scripts/lib/numeric-cases.mjs', 'scripts/lib/write-json.mjs']) {
    const destination = path.join(root, file);
    fs.mkdirSync(path.dirname(destination), {recursive: true});
    fs.copyFileSync(path.join(project, file), destination);
  }
  const cli = path.join(root, 'fake CLI.mjs');
  fs.writeFileSync(cli, response);
  const build = path.join(root, '_build');
  fs.mkdirSync(build);
  fs.writeFileSync(path.join(build, 'numeric-debug-summary.json'), '{"status":"passed","stale":true}');
  const result = spawnSync(process.execPath, ['scripts/numeric-properties.mjs'], {
    cwd: root, encoding: 'utf8', timeout: 15000,
    env: {...process.env, JMES_CLI_PATH: cli, GITHUB_SHA: ''},
  });
  assert.ifError(result.error);
  assert.notEqual(result.status, 0, 'An incorrect CLI must not pass numerical verification');
  const report = JSON.parse(fs.readFileSync(path.join(build, 'numeric-debug-summary.json'), 'utf8'));
  assert.equal(report.status, 'failed');
  assert.equal(report.stale, undefined);
  assert.equal(report.queries, 0);
  assert.match(result.stdout, /NUMERIC_SUMMARY /);
  assert.ok(report.failure);
  const failure = JSON.parse(fs.readFileSync(path.join(root, report.failure), 'utf8'));
  assert.ok(failure.cases.length > 0);
  assert.equal(failure.cases[0].entry, 'string-valid');
  return report;
}

test('numerical verification rejects a wrong binary64 result and replaces stale success', t => {
  const report = fixture(t, [
    "import fs from 'node:fs';",
    "const requests=JSON.parse(fs.readFileSync(0,'utf8'));",
    "console.log(JSON.stringify(requests.map((_,i)=>({ok:true,result:i===0?17:i===requests.length-1?23:42}))));",
  ].join('\n'));
  assert.match(report.error, /zero-0 string-valid/);
});

test('numerical verification rejects missing batch replies', t => {
  const report = fixture(t, "import fs from 'node:fs'; fs.readFileSync(0,'utf8'); console.log('[]');\n");
  assert.match(report.error, /Missing numeric responses/);
});

test('numerical verification rejects invalid response JSON', t => {
  const report = fixture(t, "import fs from 'node:fs'; fs.readFileSync(0,'utf8'); console.log('{broken');\n");
  assert.match(report.error, /JSON|property name/i);
});
