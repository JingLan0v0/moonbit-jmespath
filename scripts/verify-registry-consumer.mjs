import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {pathToFileURL} from 'node:url';
import {writeJsonAtomically} from './lib/write-json.mjs';

function inside(parent, child) {
  const relative = path.relative(parent, child);
  return relative !== '' && !relative.startsWith('..' + path.sep) &&
    relative !== '..' && !path.isAbsolute(relative);
}
function ensureDirectory(root, relative) {
  let current = root;
  for (const part of relative.split('/')) {
    current = path.join(current, part);
    const info = fs.lstatSync(current, {throwIfNoEntry: false});
    if (info) assert.ok(info.isDirectory() && !info.isSymbolicLink(), 'Output parent must be a real directory');
    else fs.mkdirSync(current);
  }
  return current;
}
function regularFile(filename) {
  const info = fs.lstatSync(filename);
  assert.ok(info.isFile() && !info.isSymbolicLink(), 'Expected a regular fixture file');
  return fs.readFileSync(filename);
}

export function verifyRegistryConsumer(options = {}, invoke = spawnSync) {
  const root = fs.realpathSync(options.root || path.resolve(import.meta.dirname, '..'));
  const base = ensureDirectory(root, '_build/registry-consumers');
  const directory = fs.mkdtempSync(path.join(base, 'run-'));
  const receiptPath = path.join(directory, 'summary.json');
  const log = path.join(directory, 'commands.log');
  const report = {schemaVersion: 1, status: 'running', startedAt: new Date().toISOString(),
    source: null, toolSource: null, version: null, directory, log, steps: [], modes: []};
  const save = () => writeJsonAtomically(receiptPath, report);
  const python = options.python || process.env.PYTHON_BIN || 'python';
  const moon = options.moon || process.env.MOON_BIN || 'moon';
  const environment = {...process.env, PYTHONDONTWRITEBYTECODE: '1'};
  function command(label, executable, args, cwd = root) {
    const step = {label, status: 'running'};
    report.steps.push(step); save();
    const result = invoke(executable, args, {cwd, env: environment, encoding: 'utf8',
      input: '', timeout: 240000, maxBuffer: 8 * 1024 * 1024, shell: false});
    fs.appendFileSync(log, '\n' + label + '\n' + (result.stdout || '') + (result.stderr || ''));
    if (result.error || result.status !== 0) {
      step.status = 'failed';
      throw new Error(label + ' failed: ' +
        (result.error?.message || result.stderr || result.stdout || String(result.status)).slice(-1200));
    }
    step.status = 'passed'; save();
    return result.stdout || '';
  }
  function readAudit(filename, installed = false) {
    const record = JSON.parse(fs.readFileSync(filename, 'utf8'));
    assert.equal(record.schemaVersion, 1);
    assert.equal(record.status, 'passed', 'Archive audit did not pass');
    assert.equal(record.source, report.source, 'Archive source changed');
    assert.equal(record.name, 'JingLan0v0/jmespath', 'Fixture supports this project module only');
    assert.ok(typeof record.version === 'string' && /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.test(record.version));
    assert.match(record.sha256, /^[a-f0-9]{64}$/);
    assert.ok(Number.isSafeInteger(record.files) && record.files > 0);
    assert.ok(typeof record.archive === 'string' && path.isAbsolute(record.archive));
    if (installed) {
      assert.equal(record.sha256, report.archive.sha256, 'Archive changed during consumer verification');
      assert.equal(record.version, report.version, 'Installed version differs from release');
      assert.equal(record.files, report.archive.files, 'Installed file count differs from release');
      assert.equal(path.resolve(record.installed), path.resolve(report.installed));
    } else {
      assert.ok(typeof record.extracted === 'string' && inside(path.join(root, '_build'), fs.realpathSync(record.extracted)));
    }
    return record;
  }
  try {
    save();
    const sha = command('tool checkout', 'git', ['rev-parse', 'HEAD']).trim();
    assert.match(sha, /^[a-f0-9]{40}$/);
    const dirty = command('tool working tree', 'git', ['status', '--porcelain', '--untracked-files=normal']).trim() !== '';
    report.toolSource = {sha, dirty};
    report.source = options.source || sha;
    assert.match(report.source, /^[a-f0-9]{40}$/, 'Use a full Git commit SHA');
    const auditPath = path.join(directory, 'package-audit.json');
    const auditArgs = ['scripts/verify-package.py', '--source', report.source, '--receipt', auditPath];
    if (options.archive) auditArgs.push('--archive', path.resolve(root, options.archive));
    command('audit release archive', python, auditArgs);
    const archive = readAudit(auditPath);
    report.name = archive.name; report.version = archive.version;
    report.archive = {path: archive.archive, sha256: archive.sha256, files: archive.files, receipt: auditPath};
    report.consumer = path.join(directory, 'consumer');
    fs.mkdirSync(report.consumer);
    report.fixtures = {};
    const fixtures = path.join(archive.extracted, 'test_support/registry_consumer');
    assert.ok(inside(fs.realpathSync(archive.extracted), fs.realpathSync(fixtures)), 'Fixture escaped extraction');
    for (const name of ['main.mbt', 'moon.pkg']) {
      const contents = regularFile(path.join(fixtures, name));
      fs.writeFileSync(path.join(report.consumer, name), contents);
      report.fixtures[name] = createHash('sha256').update(contents).digest('hex');
    }
    // Begin without a dependency declaration: add alone may otherwise do nothing.
    fs.writeFileSync(path.join(report.consumer, 'moon.mod'),
      'name = "local/moonjmes_registry_consumer"\nversion = "0.0.0"\npreferred_target = "js"\nsupported_targets = "js"\n');
    command('declare exact registry version', moon, ['add', archive.name + '@' + archive.version], report.consumer);
    // This step resolves/downloads the declared dependency. An add receipt alone
    // is not evidence that registry source is present.
    command('resolve and check consumer', moon, ['check', '--target', 'js', '--deny-warn'], report.consumer);
    report.installed = path.join(report.consumer, '.mooncakes', ...archive.name.split('/'));
    const installedAudit = path.join(directory, 'installed-audit.json');
    command('audit installed bytes', python, ['scripts/verify-package.py',
      '--source', report.source, '--archive', archive.archive, '--installed', report.installed,
      '--receipt', installedAudit]);
    readAudit(installedAudit, true);
    report.installedAudit = installedAudit;
    const manifest = regularFile(path.join(report.installed, 'moon.mod')).toString('utf8');
    const versions = [...manifest.matchAll(/^version\s*=\s*"([^"]+)"\s*$/gm)];
    assert.equal(versions.length, 1, 'Installed dependency manifest must declare one version');
    assert.equal(versions[0][1], report.version, 'Wrong installed dependency version');
    for (const mode of ['debug', 'release']) {
      const output = command('public API ' + mode, moon,
        ['run', '.', '--target', 'js', ...(mode === 'release' ? ['--release'] : [])], report.consumer);
      const lines = output.trim().split(/\r?\n/);
      assert.deepEqual(lines, ['REGISTRY_CONSUMER_VERSION ' + report.version, 'REGISTRY_CONSUMER_OK'],
        'Wrong or ambiguous consumer success/version markers');
      report.modes.push(mode); save();
    }
    report.status = 'passed';
  } catch (error) {
    report.status = 'failed';
    report.error = String(error.message).slice(0, 1600);
    const running = report.steps.find(step => step.status === 'running');
    if (running) running.status = 'failed';
    else if (!report.steps.some(step => step.status === 'failed')) report.steps.push({label: 'validate evidence', status: 'failed'});
  } finally {
    report.finishedAt = new Date().toISOString(); save();
  }
  return {...report, receipt: receiptPath};
}

export function parseOptions(args) {
  const options = {};
  for (let i = 0; i < args.length; i++) {
    const key = {'--archive': 'archive', '--source': 'source'}[args[i]];
    assert.ok(key && !Object.hasOwn(options, key) && args[i + 1] && !args[i + 1].startsWith('--'),
      'Usage: node scripts/verify-registry-consumer.mjs [--archive ZIP] [--source FULL_SHA]');
    options[key] = args[++i];
  }
  return options;
}
if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try {
    const result = verifyRegistryConsumer(parseOptions(process.argv.slice(2)));
    console.log('REGISTRY_CONSUMER_SUMMARY ' + JSON.stringify(result));
    if (result.status !== 'passed') process.exitCode = 1;
  } catch (error) {
    console.error('Registry consumer setup failed: ' + String(error.message).slice(0, 1200));
    process.exitCode = 1;
  }
}
