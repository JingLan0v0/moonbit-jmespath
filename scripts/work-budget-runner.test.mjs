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
    "function reverseMembers(value) {",
    " if(Array.isArray(value)) return value.map(reverseMembers);",
    " if(value !== null && typeof value === 'object') return Object.fromEntries(Object.entries(value).reverse().map(([key,item])=>[key,reverseMembers(item)]));",
    " return value;",
    "}",
    "const replies = x.requests.map(r => {",
    " if (r.expression === '@') return {ok:true,result:r.data};",
    " const e=probe(r.expression,r.data,x.budget).expected;",
    " if(process.env.BUDGET_TEST_WRONG_RESULT) return {ok:true,result:'wrong'};",
    " if(Object.hasOwn(e,'result') && process.env.BUDGET_TEST_REORDER_RESULT) return {ok:true,result:reverseMembers(e.result)};",
    " if(Object.hasOwn(e,'result') && process.env.BUDGET_TEST_BOOLEANIZE_RESULT) return {ok:true,result:Boolean(e.result)};",
    " return Object.hasOwn(e,'result') ? {ok:true,result:e.result} : {ok:false,error:{code:e.code,message:e.code==='limit_exceeded'?'evaluation exceeds max_steps':'invalid type',offset:0}};",
    "});",
    "if(process.env.BUDGET_TEST_OUTPUT_LIMIT && Buffer.byteLength(JSON.stringify(replies,null,2)) > 1024*1024) {",
    " process.stderr.write('fake pretty response exceeds 1 MiB\\n'); process.exit(2);",
    "}",
    "console.log(JSON.stringify(replies));",
  ].join('\n'));
  const input = path.join(root, 'input.json');
  fs.writeFileSync(input, JSON.stringify({cases: [{expression:'a == b', data:{a:[1,2],b:[1,2]}, budget:6, expected:{result:false}}]}));
  return {root, input};
}
function run(root, input, extra = {}, timeout = 15000) {
  const child = spawnSync(process.execPath, ['scripts/work-budget-properties.mjs', '--replay', input], {
    cwd: root, encoding: 'utf8', timeout,
    env: {...process.env, JMES_WORK_BUDGET_PATH:path.join(root,'fake.mjs'),
      BUDGET_TEST_WRONG_RESULT:'', BUDGET_TEST_BAD_PROTOCOL:'',
      BUDGET_TEST_REORDER_RESULT:'', BUDGET_TEST_BOOLEANIZE_RESULT:'',
      BUDGET_TEST_OUTPUT_LIMIT:'', ...extra},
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

test('replay recomputes composed results and compares JSON structures independent of member order', t => {
  const {root,input} = fixture(t);
  const nested = Object.fromEntries([
    ['__proto__', {safe: true}],
    ['月😀', [0, false, {x: 1, y: 2}]],
    ['items', []],
  ]);
  fs.writeFileSync(input, JSON.stringify({cases: [
    {expression: 'a || b', data: {a: 0, b: false}, budget: 2, expected: {result: false}},
    {expression: 'a && b', data: {a: [1], b: nested}, budget: 3, expected: {code: 'invalid_type'}},
    {expression: 'a | (a || b)', data: {a: {a: [], b: [nested]}, b: 'wrong-root'}, budget: 5, expected: {result: null}},
  ]}));
  const {child,reports} = run(root,input,{BUDGET_TEST_REORDER_RESULT:'1'});
  assert.equal(child.status,0,child.stderr);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'passed');
  assert.equal(report.queries,3);
  assert.equal(report.recoveryChecks,6);
  assert.equal(report.replay,input);
});

test('a logical zero coerced to boolean is a semantic failure and replays correctly', t => {
  const {root,input} = fixture(t);
  fs.writeFileSync(input, JSON.stringify({cases: [
    {expression:'a || b', data:{a:0,b:'fallback'}, budget:2, required:99, expected:{result:false}},
  ]}));
  const failed = run(root,input,{BUDGET_TEST_BOOLEANIZE_RESULT:'1'});
  assert.equal(failed.child.status,1);
  const report = JSON.parse(fs.readFileSync(failed.reports[0],'utf8'));
  assert.equal(report.status,'failed');
  const saved = JSON.parse(fs.readFileSync(report.failure,'utf8')).cases;
  assert.equal(saved.length,1);
  assert.equal(saved[0].required,2);
  assert.deepEqual(saved[0].expected,{result:0});
  const replayed = run(root,report.failure);
  assert.equal(replayed.child.status,0,replayed.child.stderr);
  assert.equal(JSON.parse(fs.readFileSync(failed.reports[0],'utf8')).status,'failed');
  assert.ok(replayed.reports.some(p=>JSON.parse(fs.readFileSync(p,'utf8')).status==='passed'));
});

test('replay distinguishes work exhaustion before an entered invalid-type call', t => {
  const {root,input} = fixture(t);
  fs.writeFileSync(input, JSON.stringify({cases: [
    {expression:'a && contains(a,b)',data:{a:0,b:[]},budget:4,expected:{code:'invalid_type'}},
    {expression:'a && contains(a,b)',data:{a:0,b:[]},budget:5,expected:{result:true}},
  ]}));
  const {child,reports} = run(root,input);
  assert.equal(child.status,0,child.stderr);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'passed');
  assert.equal(report.queries,2);
  assert.equal(report.recoveryChecks,4);
});

test('replay rejects unmodeled extra input before producing a passing report', t => {
  const {root,input} = fixture(t);
  let extra = null;
  for (let depth=0; depth<257; depth++) extra=[extra];
  fs.writeFileSync(input, JSON.stringify({cases: [
    {expression:'a == b',data:{a:1,b:1,extra},budget:4,expected:{result:true}},
  ]}));
  const {child,reports} = run(root,input);
  assert.equal(child.status,1);
  assert.equal(reports.length,1);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'failed');
  assert.equal(report.passed,0);
  assert.equal(report.queries,undefined);
  assert.equal(report.recoveryChecks,0);
  assert.equal(report.failure,null);
});

test('replay preserves logical JSON zero after negative-zero transport normalization', t => {
  const {root,input} = fixture(t);
  // Keep literal -0 in the replay bytes so JSON.parse exposes it to the model.
  fs.writeFileSync(input,
    '{"cases":[' +
    '{"expression":"a || b","data":{"a":-0,"b":"fallback"},"budget":2,"expected":{"result":false}},' +
    '{"expression":"a && b","data":{"a":-0,"b":{"x":[-0]}},"budget":3,"expected":{"result":"wrong"}}' +
    ']}');
  const {child,reports} = run(root,input);
  assert.equal(child.status,0,child.stderr);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'passed');
  assert.equal(report.queries,2);
  assert.equal(report.recoveryChecks,4);
});

test('replay splits deep successful results before the response allowance is exhausted', t => {
  const {root,input} = fixture(t);
  let a = 0, b = 1;
  for (let depth=0; depth<128; depth++) {
    a=[a];
    b=[b];
  }
  const data = {a,b};
  const cases = Array.from({length:200}, () => ({
    expression:'@',data,budget:1,expected:{result:'forged'},
  }));
  const replayText = JSON.stringify({cases});
  // Input bytes fit a single request chunk, while 200 indented results exceed
  // the library's successful-response allowance. Only output-aware splitting helps.
  assert.ok(Buffer.byteLength(replayText) < 1024*1024);
  const unsplitReplies = cases.map(() => ({ok:true,result:data}));
  assert.ok(Buffer.byteLength(JSON.stringify(unsplitReplies,null,2)) > 8*1024*1024);
  fs.writeFileSync(input,replayText);
  const {child,reports} = run(root,input,{BUDGET_TEST_OUTPUT_LIMIT:'1'},45000);
  assert.equal(child.status,0,child.stderr);
  const report = JSON.parse(fs.readFileSync(reports[0],'utf8'));
  assert.equal(report.status,'passed');
  assert.equal(report.queries,200);
  assert.ok(report.batches > 1);
  assert.equal(report.recoveryChecks,2*report.batches);
});
