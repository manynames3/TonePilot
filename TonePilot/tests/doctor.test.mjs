// Exercise the same doctor --live report decoded by the Mac app. Only system
// discovery is stubbed. The real MCP client talks to the child over stdio.
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {mkdirSync, mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {execFileSync} from 'node:child_process';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {setup} from './helpers.mjs';

function diagnose({bundle, listening = true, reply = {pong: true}, live = true, bridge, other = {}, stale = false} = {}) {
  const x = setup({bridge, extra: {pingReply: reply}});
  try {
    const folder = join(x.temp, bundle === 'default' ? 'Library/Application Support/Adobe/Lightroom/Modules' : 'Downloads', 'LightroomMCP.lrplugin');
    if (bundle) {
      mkdirSync(folder, {recursive: true});
      writeFileSync(join(folder, 'Info.lua'), 'VERSION = { major=0, minor=27, revision=0 }');
    }
    if (stale) writeFileSync(x.env.TONEPILOT_BRIDGE_FILE, JSON.stringify({requestPort: 1, responsePort: 2}));
    const host = join(x.temp, 'host.mjs');
    writeFileSync(host, `
      import cp from 'node:child_process';
      import {syncBuiltinESMExports} from 'node:module';
      const run = cp.spawnSync;
      cp.spawnSync = (cmd, ...rest) => {
        if (cmd === '/usr/bin/mdfind') return {stdout: '/Applications/Lightroom Classic.app'};
        if (cmd === '/usr/bin/pgrep') return {status: 0};
        if (cmd === '/usr/sbin/lsof') return {stdout: ${JSON.stringify(listening ? 'LISTEN' : '')}};
        return run(cmd, ...rest);
      };
      syncBuiltinESMExports();
    `);
    const result = x.run(['--mode', 'doctor', ...(live ? ['--live'] : [])], {
      HOME: x.temp, NODE_OPTIONS: '--import=' + pathToFileURL(host), TONEPILOT_AI_PROVIDER: 'codex',
      TONEPILOT_MCP_SERVER: x.env.TONEPILOT_NPX, TONEPILOT_RECORD_DOCTOR: '1', ...other
    });
    assert.equal(result.status, 0, result.stderr);
    const report = result.complete;
    const checks = Object.fromEntries(report.checks.map(c => [c.id, c]));
    assert.deepEqual(x.get().selectionCalls ?? [], [], 'Setup never reads the current selection');
    assert.deepEqual(x.get().writes, []);
    assert.equal(report.ready, report.checks.every(c => c.severity !== 'required' || c.ok));
    return {report, checks, calls: x.get().doctorCalls ?? []};
  } finally { x.cleanup(); }
}

test('custom location, valid MCP pong completes Setup without inspecting any photos', () => {
  const {report, checks, calls} = diagnose({bundle: 'custom'});
  assert.equal(report.ready, true);
  assert.ok(checks.plugin.ok && checks['live-bridge'].ok && checks['bridge-tools'].ok);
  assert.deepEqual(calls, [{name: 'ping', arguments: {}}]);
  assert.equal(checks['plugin-version'].severity, 'recommended');
  assert.match(checks['plugin-version'].detail, /version.*unknown/i);
  assert.doesNotMatch(JSON.stringify(report), /not installed|downgrade|install plug-in version/i);
});

test('a detected default copy and stopped server are distinct from an unconfirmed installation', () => {
  const found = diagnose({bundle: 'default', listening: false, reply: null});
  assert.ok(found.checks.plugin.ok);
  assert.match(found.checks.plugin.detail, /0\.27\.0/);
  assert.match(found.checks['live-bridge'].detail, /server.*off|not listening/i);
  assert.match(found.checks['live-bridge'].fix, /Start Server/);
  assert.equal(found.report.ready, false);
  const missing = diagnose({listening: false, reply: null});
  assert.equal(missing.checks.plugin.ok, false);
  assert.match(missing.checks.plugin.detail, /unconfirmed/i);
  assert.equal(missing.report.ready, false);
});

test('open ports, successful bridge initialization and tool discovery cannot replace a valid pong', () => {
  for (const reply of [null, {}, {pong: 'true'}, {pong: false}, {pong: true, error: 'unauthorized'}]) {
    const {report, checks} = diagnose({bundle: 'default', reply, stale: true});
    assert.equal(report.ready, false);
    assert.equal(checks['live-bridge'].ok, false);
    assert.match(checks['live-bridge'].detail, /port.*(failed|invalid|answer)/i);
  }
});

test('offline discovery never opens a connection or treats a listener as proof', () => {
  const {report, checks, calls} = diagnose({bundle: 'default', live: false});
  assert.equal(report.ready, false);
  assert.ok(checks.plugin.ok);
  assert.deepEqual(calls, []);
  assert.notEqual(checks['live-bridge']?.ok, true);
});

test('a newer plug-in can connect without claiming editing support or requiring a downgrade', () => {
  const {report, checks} = diagnose({listening: false, reply: {pong: true, pluginVersion: '0.27.0'}});
  assert.ok(report.ready && checks.plugin.ok);
  assert.match(checks.plugin.detail, /0\.27\.0/);
  assert.equal(checks['plugin-version'].ok, false);
  assert.match(checks['plugin-version'].fix, /Develop settings/);
  assert.doesNotMatch(JSON.stringify(report), /downgrade|install plug-in version/i);
});

test('TonePilot’s own authenticated hello is independent of MCP installation', () => {
  const {report, checks, calls} = diagnose({bridge: 'tonepilot', listening: false});
  assert.ok(report.ready && checks['tonepilot-plugin'].ok && checks['live-bridge'].ok);
  assert.match(checks['live-bridge'].detail, /TonePilot plug-in/);
  assert.deepEqual(calls, []);
  assert.ok(!checks.plugin && !checks['plugin-version']);
});

test('a connection cannot certify tools that the bridge does not advertise', () => {
  for (const name of ['get_selected_photos', 'get_photo_metadata', 'get_photo_preview', 'set_develop_settings']) {
    const {checks, report, calls} = diagnose({other: {TONEPILOT_MOCK_MISSING_TOOL: name}});
    assert.ok(checks['live-bridge'].ok && checks.plugin.ok);
    assert.equal(checks['bridge-tools'].ok, false);
    assert.equal(report.ready, false);
    assert.deepEqual(calls, [{name: 'ping', arguments: {}}]);
  }
});

test('a stale default copy cannot identify the active plug-in or override a working fallback', () => {
  const {checks, report} = diagnose({bundle: 'default', stale: true, other: {TONEPILOT_MOCK_BRIDGE_VERSION: '0.27.0'}});
  assert.ok(report.ready && checks.plugin.ok && !checks['tonepilot-plugin'].ok);
  assert.match(checks['plugin-version'].detail, /version.*unknown/i);
  assert.doesNotMatch(checks.plugin.detail, /0\.27\.0/);
});

test('a successful ping does not clear independent setup failures', () => {
  const {checks, report} = diagnose({other: {TONEPILOT_CODEX: '/nonexistent/mock-codex'}});
  assert.ok(checks['live-bridge'].ok && !checks.codex.ok);
  assert.equal(report.ready, false);
});

test('Swift Setup displays the live doctor results and keeps editing compatibility visible',
  {skip: process.platform !== 'darwin'}, () => {
    const dir = mkdtempSync(join(tmpdir(), 'tonepilot-setup-'));
    try {
      const files = [{bundle: 'custom'}, {bundle: 'default', listening: false, reply: null},
        {listening: false, reply: null}, {reply: {pong: false}}].map((options, i) => {
        const file = join(dir, i + '.json');
        writeFileSync(file, JSON.stringify(diagnose(options).report));
        return file;
      });
      const executable = join(dir, 'setup-test');
      execFileSync('swiftc', ['-swift-version', '5', ...['Models', 'Engine', 'AIService', 'Components', 'AppModel']
        .map(file => 'Source/' + file + '.swift'), 'tests/setup-status.swift', '-o', executable],
        {cwd: new URL('../', import.meta.url)});
      execFileSync(executable, files, {env: {...process.env, HOME: dir, CFFIXED_USER_HOME: dir}});
    } finally { rmSync(dir, {recursive: true, force: true}); }
  });
