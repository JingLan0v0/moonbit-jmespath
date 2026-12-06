import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import test from 'node:test';

function fixture(t) {
  const base = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(base, 'moonjmes-budget-tools-'));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(root)), base);
    assert.ok(path.basename(root).startsWith('moonjmes-budget-tools-'));
    fs.rmSync(root, {recursive: true, force: true});
  });
  const source = path.resolve(import.meta.dirname, '..');
  for (const name of ['scripts/work-budget-properties.mjs', 'scripts/lib/work-budget-model.mjs',
    'scripts/lib/property-artifacts.mjs', 'scripts/lib/write-json.mjs']) {
    const file = path.join(root, name);
    fs.mkdirSync(path.dirname(file), {recursive: true});
    fs.copyFileSync(path.join(source, name), file);
  }
  fs.writeFileSync(path.join(root, 'fake.mjs'), [
    "import fs from 'node:fs';",
    "import {probe} from './scripts/lib/work-budget-model.mjs';",
    "const x = JSON.parse(fs.readFileSync(0, 'utf8'));",
    "if (process.env.BUDGET_TEST_BAD_PROTOCOL) { console.log('[]'); process.exit(0); }",
    "console.log(JSON.stringify(x.requests.map(r => {",
    " if (r.expression === '@') return {ok:true,result:r.data};",
    " const e=probe(r.expression,r.data,x.budget).expected;",
    " if(process.env.BUDGET_TEST_WRONG_RESULT) return {ok:true,result:'wrong'};",
    " return Object.hasOwn(e,'result') ? {ok:true,result:e.result} : {ok:false,error:{code:e.code,message:e.code==='limit_exceeded'?'evaluation exceeds max_steps':'invalid type',offset:0}};",
    "})));",
  ].join('\n'));
  const input = path.join(root, 'input.json');
  fs.writeFileSync(input, JSON.stringify({cases: [{expression:'a == b', data:{a:[1,2],b:[1,2]}, budget:6, expected:{result:false}}]}));
  return {root, input};
}
function run(root, input, extra = {}) {
  const child = spawnSync(process.execPath, ['scripts/work-budget-properties.mjs', '--replay', input], {
    cwd: root, encoding: 'utf8', timeout: 15000,
    env: {...process.env, JMES_WORK_BUDGET_PATH:path.join(root,'fake.mjs'),
      BUDGET_TEST_WRONG_RESULT:'', BUDGET_TEST_BAD_PROTOCOL:'', ...extra},
  });
  if (child.error) throw child.error;
  const dirs = fs.readdirSync(path.join(root,'_build/replays')).map(n => path.join(root,'_build/replays',n));
  const reports = dirs.map(d => path.join(d,'work-budget-debug-summary.json')).filter(p=>fs.existsSync(p));
  return {child, reports};
}
test('replay recomputes expectations and leaves full-run evidence intact', t => {
  const {root,input} = fixture(t);
  fs.mkdirSync(path.join(root,'_build'));
  const original = path.join(root,'_build/work-budget-debug-summary.json');
  fs.writeFileSync(original,'{"original":true}');
  const {child,reports} = run(root,input);
  assert.equal(child.status,0,child.stderr);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'passed');
  assert.equal(report.queries,1);
  assert.equal(report.recoveryChecks,2);
  assert.notEqual(report.corpusHash,report.baseCorpusHash);
  assert.equal(fs.readFileSync(original,'utf8'),'{"original":true}');
});
test('a semantic failure writes a case that can be replayed into a new report', t => {
  const {root,input} = fixture(t);
  const failed = run(root,input,{BUDGET_TEST_WRONG_RESULT:'1'});
  assert.equal(failed.child.status,1);
  const original = JSON.parse(fs.readFileSync(failed.reports[0],'utf8'));
  assert.equal(original.status,'failed');
  const cases = JSON.parse(fs.readFileSync(original.failure,'utf8')).cases;
  assert.equal(cases.length,1);
  assert.equal(cases[0].budget,6);
  const replayed = run(root,original.failure);
  assert.equal(replayed.child.status,0,replayed.child.stderr);
  assert.equal(replayed.reports.length,2);
  assert.equal(JSON.parse(fs.readFileSync(failed.reports[0],'utf8')).status,'failed');
  assert.ok(replayed.reports.some(p=>JSON.parse(fs.readFileSync(p,'utf8')).status==='passed'));
});
test('a malformed harness response fails closed and records the active cases', t => {
  const {root,input} = fixture(t);
  const {child,reports} = run(root,input,{BUDGET_TEST_BAD_PROTOCOL:'1'});
  assert.equal(child.status,1);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'failed');
  assert.equal(report.queries,undefined);
  assert.equal(report.passed,0);
  assert.equal(report.recoveryChecks,0);
  assert.equal(JSON.parse(fs.readFileSync(report.failure,'utf8')).cases.length,1);
});
