import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {parseOptions, verifyRegistryConsumer} from './verify-registry-consumer.mjs';

const project = path.resolve(import.meta.dirname, '..');
const python = process.env.PYTHON_BIN || 'python';
const version = '0.2.0';
const markers = 'REGISTRY_CONSUMER_VERSION ' + version + '\nREGISTRY_CONSUMER_OK\n';

function run(command, args, options = {}) {
  const result = spawnSync(command, args, {encoding: 'utf8', timeout: 30_000,
    env: {...process.env, PYTHONDONTWRITEBYTECODE: '1'}, shell: false, ...options});
  if (result.error) throw result.error;
  assert.equal(result.status, 0, (result.stderr || result.stdout || '').slice(-2000));
  return result.stdout;
}

function makeFixture(t) {
  const parent = fs.realpathSync(os.tmpdir());
  const temporary = fs.mkdtempSync(path.join(parent, 'moonjmes-registry-tests-'));
  t.after(() => {
    const resolved = fs.realpathSync(temporary);
    assert.equal(path.dirname(resolved), parent);
    assert.ok(path.basename(resolved).startsWith('moonjmes-registry-tests-'));
    fs.rmSync(resolved, {recursive: true, force: true});
  });
  const root = path.join(temporary, 'project with spaces');
  fs.mkdirSync(root);
  const files = {
    'moon.mod': 'name = "JingLan0v0/jmespath"\nversion = "' + version + '"\n',
    'README.md': 'A small registry-consumer fixture.\n',
    'test_support/registry_consumer/main.mbt': '// Public API fixture from the release source.\n',
    'test_support/registry_consumer/moon.pkg': 'pkgtype(kind: "executable")\n',
    '.gitignore': '_build/\n',
  };
  for (const [name, content] of Object.entries(files)) {
    const destination = path.join(root, name);
    fs.mkdirSync(path.dirname(destination), {recursive: true});
    fs.writeFileSync(destination, content);
  }
  for (const name of ['verify-package.py', 'package_audit.py']) {
    const destination = path.join(root, 'scripts', name);
    fs.mkdirSync(path.dirname(destination), {recursive: true});
    fs.copyFileSync(path.join(project, 'scripts', name), destination);
  }
  for (const args of [
    ['init', '--quiet'],
    ['-c', 'core.autocrlf=false', 'add', '--all'],
    ['-c', 'user.name=Registry Consumer Test', '-c', 'user.email=registry@example.invalid',
      '-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'fixture'],
  ]) run('git', args, {cwd: root});
  const source = run('git', ['rev-parse', 'HEAD'], {cwd: root}).trim();
  const archive = path.join(root, '_build', 'publish', 'JingLan0v0-jmespath-' + version + '.zip');
  run(python, ['-c', [
    'from pathlib import Path',
    'import subprocess, sys, zipfile',
    'archive=Path(sys.argv[1])',
    'archive.parent.mkdir(parents=True,exist_ok=True)',
    'names=subprocess.check_output(["git","ls-tree","-r","--name-only","-z","HEAD"]).split(b"\\0")',
    'with zipfile.ZipFile(archive,"w",zipfile.ZIP_DEFLATED) as package:',
    ' for raw in names:',
    '  if not raw: continue',
    '  name=raw.decode("utf-8")',
    '  if any(part.startswith(".") for part in name.split("/")): continue',
    '  package.writestr(name,subprocess.check_output(["git","show","HEAD:"+name]))',
  ].join('\n'), archive], {cwd: root});
  return {root, source, archive,
    moon: path.join(root, 'fake tools', 'moon executable'),
    python: path.join(root, 'fake tools', 'python executable')};
}

function fakeTools(fixture, {download = true, alterInstalled = false, releaseOutput = markers} = {}) {
  const calls = [];
  function invoke(executable, args, options) {
    calls.push({executable, args: [...args], cwd: options.cwd, shell: options.shell});
    assert.equal(options.shell, false);
    assert.ok(!args.includes('publish') && !args.includes('login'));
    if (executable === fixture.python) return spawnSync(python, args, options);
    if (executable !== fixture.moon) return spawnSync(executable, args, options);
    const ok = stdout => ({status: 0, stdout, stderr: ''});
    if (args[0] === 'add') {
      assert.deepEqual(args, ['add', 'JingLan0v0/jmespath@' + version]);
      const manifest = path.join(options.cwd, 'moon.mod');
      assert.doesNotMatch(fs.readFileSync(manifest, 'utf8'), /^import\b/m);
      assert.equal(fs.existsSync(path.join(options.cwd, '.mooncakes')), false);
      fs.appendFileSync(manifest, '\nimport {\n  "JingLan0v0/jmespath@' + version + '",\n}\n');
      return ok('dependency declared\n');
    }
    if (args[0] === 'check') {
      assert.deepEqual(args, ['check', '--target', 'js', '--deny-warn']);
      assert.match(fs.readFileSync(path.join(options.cwd, 'moon.mod'), 'utf8'), /jmespath@0\.2\.0/);
      if (download) {
        const installed = path.join(options.cwd, '.mooncakes', 'JingLan0v0', 'jmespath');
        run(python, ['-c', 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])',
          fixture.archive, installed], {cwd: options.cwd});
        if (alterInstalled) fs.appendFileSync(path.join(installed, 'README.md'), 'unexpected installed bytes\n');
      }
      return ok('consumer checked\n');
    }
    if (args[0] === 'run') {
      assert.deepEqual(args.slice(0, 4), ['run', '.', '--target', 'js']);
      return ok(args.includes('--release') ? releaseOutput : markers);
    }
    assert.fail('Unexpected MoonBit command: ' + args.join(' '));
  }
  return {calls, invoke};
}

function verify(fixture, tools, extra = {}) {
  return verifyRegistryConsumer({root: fixture.root, moon: fixture.moon,
    python: fixture.python, ...extra}, tools.invoke);
}

function readReceipt(report) {
  return JSON.parse(fs.readFileSync(report.receipt, 'utf8'));
}

function assertFailedBeforeRun(report, tools, reason) {
  assert.equal(report.status, 'failed');
  assert.match(report.error, reason);
  assert.equal(readReceipt(report).status, 'failed');
  assert.deepEqual(report.modes, []);
  assert.equal(tools.calls.some(call => call.args[0] === 'run'), false);
}

test('registry consumer options reject unknown, repeated, and incomplete arguments', () => {
  const sha = 'a'.repeat(40);
  assert.deepEqual(parseOptions([]), {});
  assert.deepEqual(parseOptions(['--archive', 'package with spaces.zip', '--source', sha]),
    {archive: 'package with spaces.zip', source: sha});
  for (const args of [
    ['--version', version], ['--source'], ['--archive', '--source', sha],
    ['--source', sha, '--source', sha], ['--archive', 'one.zip', '--archive', 'two.zip'],
  ]) assert.throws(() => parseOptions(args), /Usage:/);
});

test('a check downloads exact bytes after add, and each successful run retains its own evidence', {timeout: 60_000}, t => {
  const fixture = makeFixture(t);
  const firstTools = fakeTools(fixture);
  const first = verify(fixture, firstTools);
  assert.equal(first.status, 'passed', first.error);
  assert.deepEqual(first.modes, ['debug', 'release']);
  assert.deepEqual(first.toolSource, {sha: fixture.source, dirty: false});
  assert.equal(first.source, fixture.source);
  assert.equal(first.version, version);
  assert.equal(first.archive.path, fixture.archive);
  assert.match(first.archive.sha256, /^[a-f0-9]{64}$/);
  assert.equal(readReceipt(first).status, 'passed');
  const checkIndex = firstTools.calls.findIndex(call => call.executable === fixture.moon && call.args[0] === 'check');
  const installedIndex = firstTools.calls.findIndex(call => call.executable === fixture.python && call.args.includes('--installed'));
  assert.ok(checkIndex >= 0 && installedIndex > checkIndex);
  assert.ok(firstTools.calls.some(call => call.executable === fixture.moon));
  assert.ok(firstTools.calls.some(call => call.executable === fixture.python));
  assert.ok(fixture.moon.includes(' ') && fixture.python.includes(' '));
  for (const name of ['main.mbt', 'moon.pkg']) {
    const copied = fs.readFileSync(path.join(first.consumer, name));
    assert.equal(createHash('sha256').update(copied).digest('hex'), first.fixtures[name]);
  }
  const retained = fs.readFileSync(first.receipt, 'utf8');
  const second = verify(fixture, fakeTools(fixture), {archive: fixture.archive, source: fixture.source});
  assert.equal(second.status, 'passed', second.error);
  assert.notEqual(second.directory, first.directory);
  assert.notEqual(second.receipt, first.receipt);
  assert.equal(fs.readFileSync(first.receipt, 'utf8'), retained);
  assert.ok(fs.readFileSync(first.log, 'utf8').includes('REGISTRY_CONSUMER_OK'));
});

test('successful add and check without an installed dependency cannot execute a consumer', {timeout: 30_000}, t => {
  const fixture = makeFixture(t);
  const tools = fakeTools(fixture, {download: false});
  assertFailedBeforeRun(verify(fixture, tools), tools, /audit installed bytes failed/);
  assert.equal(tools.calls.filter(call => call.executable === fixture.moon).length, 2);
});

test('an installed byte difference fails the independent audit before either build mode', {timeout: 30_000}, t => {
  const fixture = makeFixture(t);
  const tools = fakeTools(fixture, {alterInstalled: true});
  assertFailedBeforeRun(verify(fixture, tools), tools, /Installed file differs from archive: README\.md/);
});

test('wrong, repeated, or incomplete release success markers create failed independent receipts', {timeout: 60_000}, t => {
  const fixture = makeFixture(t);
  const good = verify(fixture, fakeTools(fixture));
  assert.equal(good.status, 'passed', good.error);
  const retained = fs.readFileSync(good.receipt, 'utf8');
  const receipts = new Set([good.receipt]);
  for (const releaseOutput of [
    'REGISTRY_CONSUMER_VERSION 0.1.0\nREGISTRY_CONSUMER_OK\n',
    'REGISTRY_CONSUMER_VERSION ' + version + '\n' + markers,
    'REGISTRY_CONSUMER_VERSION ' + version + '\n',
  ]) {
    const failed = verify(fixture, fakeTools(fixture, {releaseOutput}));
    assert.equal(failed.status, 'failed');
    assert.match(failed.error, /Wrong or ambiguous consumer success\/version markers/);
    assert.deepEqual(failed.modes, ['debug']);
    assert.equal(readReceipt(failed).status, 'failed');
    assert.equal(receipts.has(failed.receipt), false);
    receipts.add(failed.receipt);
    assert.equal(fs.readFileSync(good.receipt, 'utf8'), retained);
  }
});

test('invalid or nonexistent full source revisions fail before any MoonBit command', {timeout: 30_000}, t => {
  const fixture = makeFixture(t);
  for (const source of ['HEAD', '--help', '0'.repeat(40)]) {
    const tools = fakeTools(fixture);
    const failed = verify(fixture, tools, {source});
    assert.equal(failed.status, 'failed');
    assert.equal(readReceipt(failed).status, 'failed');
    assert.deepEqual(failed.modes, []);
    assert.equal(tools.calls.some(call => call.executable === fixture.moon), false);
    assert.match(failed.error, /full Git commit SHA|audit release archive failed/);
  }
});

test('consumer fixtures and version come from the audited source rather than edited checkout files', {timeout: 30_000}, t => {
  const fixture = makeFixture(t);
  const main = path.join(fixture.root, 'test_support/registry_consumer/main.mbt');
  const original = fs.readFileSync(main);
  fs.writeFileSync(main, '// Changed checkout fixture must not be copied.\n');
  fs.writeFileSync(path.join(fixture.root, 'moon.mod'), 'name = "other/module"\nversion = "9.9.9"\n');
  const result = verify(fixture, fakeTools(fixture), {source: fixture.source});
  assert.equal(result.status, 'passed', result.error);
  assert.equal(result.version, version);
  assert.equal(result.toolSource.dirty, true);
  assert.deepEqual(fs.readFileSync(path.join(result.consumer, 'main.mbt')), original);
  assert.equal(result.fixtures['main.mbt'], createHash('sha256').update(original).digest('hex'));
});
