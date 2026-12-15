// First-run and support diagnostics. Read-only: nothing here changes Lightroom,
// the plug-in, Codex, AWS or the user's files, and no secret is ever printed.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {childEnv} from './secrets.mjs';
import {connectLightroom, TESTED_BRIDGE_VERSION} from './lightroom.mjs';
import {bridgeFile} from './tonepilot-bridge.mjs';
import {PROVIDERS} from './ai.mjs';

const home = os.homedir();
const run = (cmd, args, timeout = 8000) => spawnSync(cmd, args, {encoding: 'utf8', timeout, env: childEnv()});
const PLUGIN = path.join(home, 'Library/Application Support/Adobe/Lightroom/Modules/LightroomMCP.lrplugin');

function lightroomApp() {
  const found = run('/usr/bin/mdfind', ["kMDItemCFBundleIdentifier == 'com.adobe.LightroomClassicCC7'"]).stdout?.split('\n').find(Boolean);
  if (found) return found;
  const fallback = '/Applications/Adobe Lightroom Classic/Adobe Lightroom Classic.app';
  return fs.existsSync(fallback) ? fallback : null;
}

export function pluginVersion(dir = PLUGIN) {
  try {
    const info = fs.readFileSync(path.join(dir, 'Info.lua'), 'utf8');
    const m = info.match(/VERSION\s*=\s*\{\s*major\s*=\s*(\d+)\s*,\s*minor\s*=\s*(\d+)\s*,\s*revision\s*=\s*(\d+)/);
    return m ? m[1] + '.' + m[2] + '.' + m[3] : 'unknown';
  } catch { return null; }
}

function bridgeServer() {
  if (process.env.TONEPILOT_MCP_SERVER && fs.existsSync(process.env.TONEPILOT_MCP_SERVER)) return {where: 'bundled', ok: true};
  const cache = path.join(home, '.npm/_npx');
  try {
    for (const d of fs.readdirSync(cache)) {
      const pkg = path.join(cache, d, 'node_modules/@mskalski/lightroom-mcp/package.json');
      try { if (JSON.parse(fs.readFileSync(pkg, 'utf8')).version === TESTED_BRIDGE_VERSION) return {where: 'npm cache', ok: true}; } catch { /* next */ }
    }
  } catch { /* no cache */ }
  return {where: 'download on first use', ok: false};
}

function check(id, ok, title, detail, fix = null, severity = 'required') { return {id, ok: !!ok, severity, title, detail, fix}; }

// AWS profile names in the shared credentials and config files (never their contents).
function awsProfiles(env) {
  const names = new Set();
  for (const [file, config] of [[env.AWS_SHARED_CREDENTIALS_FILE || path.join(home, '.aws/credentials'), false],
    [env.AWS_CONFIG_FILE || path.join(home, '.aws/config'), true]]) {
    let text = '';
    try { text = fs.readFileSync(file, 'utf8'); } catch { continue; }
    for (const [, section] of text.matchAll(/^\s*\[\s*([^\]]+?)\s*\]/gm)) {
      if (!config || section === 'default') names.add(section);
      else if (section.startsWith('profile ')) names.add(section.slice(8).trim());
    }
  }
  return names;
}

// Where Bedrock credentials will come from, in the SDK's order. Names the source only.
function bedrockSource(env) {
  const profiles = awsProfiles(env);
  if (env.TONEPILOT_AWS_PROFILE) {
    const p = env.TONEPILOT_AWS_PROFILE;
    return profiles.has(p) ? {ok: true, detail: 'AWS profile “' + p + '” (~/.aws)'}
      : {ok: false, detail: 'AWS profile “' + p + '” not found in ~/.aws',
        fix: 'Create it with “aws configure --profile ' + p + '”, or clear the profile in Setup.'};
  }
  if (env.AWS_BEARER_TOKEN_BEDROCK) return {ok: true, detail: 'Bedrock API key'};
  if (env.AWS_ACCESS_KEY_ID && env.AWS_SECRET_ACCESS_KEY) return {ok: true, detail: 'AWS access keys from the environment'};
  const p = env.AWS_PROFILE || 'default';
  if (profiles.has(p)) return {ok: true, detail: 'AWS profile “' + p + '” (~/.aws)'};
  return {ok: false, detail: 'No AWS credentials found', fix: 'Add a Bedrock API key in Setup, or sign in with the AWS CLI (“aws configure” or “aws sso login”).'};
}

// Only the selected provider is checked, so only its checks are required.
async function aiChecks(env, live) {
  const name = env.TONEPILOT_AI_PROVIDER || 'codex';
  if (name === 'codex') {
    const codex = env.TONEPILOT_CODEX || path.join(home, '.local/bin/codex');
    const codexOk = fs.existsSync(codex);
    const out = [check('codex', codexOk, 'Codex CLI (AI assessment)', codexOk ? 'Installed' : 'Not found',
      codexOk ? null : 'Install the Codex CLI and sign in.')];
    if (codexOk) {
      const status = run(codex, ['login', 'status'], 15000);
      const signedIn = status.status === 0 && /logged in/i.test((status.stdout || '') + (status.stderr || ''));
      out.push(check('codex-auth', signedIn, 'AI service signed in', signedIn ? 'Signed in' : 'Not signed in',
        signedIn ? null : 'Run “codex login” once in Terminal.'));
    }
    return out;
  }
  if (!PROVIDERS.includes(name)) return [check('ai-provider', false, 'AI service', 'Unknown service “' + name + '”', 'Choose an AI service in Setup.')];
  // OpenAI Decisions API: the key, and with --live one tiny text-only question.
  if (name === 'openai') {
    const key = env.OPENAI_API_KEY || '';
    const out = [check('ai-credentials', !!key, 'OpenAI API key', key ? 'Saved, ending in ' + key.slice(-4) : 'Not set', key ? null : 'Add your OpenAI API key in Setup.')];
    if (live && key) {
      let ok = false, detail;
      try {
        const {decisionsProvider, DECISIONS_MODEL} = await import('./decisions.mjs');
        const started = Date.now();
        await decisionsProvider(env).call({model: DECISIONS_MODEL, input: 'The sky is blue.',
          questions: [{type: 'predicate', name: 'ok', instructions: 'The statement is true.'}]}, {timeoutMs: 20000});
        ok = true; detail = DECISIONS_MODEL + ' answered in ' + (Date.now() - started) + ' ms';
      } catch (e) { detail = String(e?.message || e).slice(0, 200); }
      out.push(check('ai-live', ok, 'AI service answered', detail, ok ? null : 'Check the API key and that your OpenAI account has API credit.'));
    }
    return out;
  }
  // TonePilot Cloud holds the model credentials; here only its address and the license
  // (whose expiry is readable without the signing secret) are checked. No model call.
  if (name === 'cloud') {
    let url = null;
    try { url = new URL(env.TONEPILOT_CLOUD_URL || ''); } catch { /* not set or not a URL */ }
    const local = url && url.protocol === 'http:' && ['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname);
    const urlOk = !!url && (url.protocol === 'https:' || local);
    const [version, id, expires] = (env.TONEPILOT_LICENSE || '').split('.');
    const days = Math.floor((Number(expires) * 1000 - Date.now()) / 86400000);
    const licenseOk = version === 'tp1' && !!id && Number.isFinite(days) && days >= 0;
    return [check('cloud-url', urlOk, 'TonePilot Cloud address', url ? url.host : 'Not set', urlOk ? null : 'TonePilot Cloud needs an https address.'),
      check('cloud-license', licenseOk, 'TonePilot license', licenseOk ? 'Valid for ' + days + ' more days' : version === 'tp1' && id ? 'Expired' : 'Not set or not readable',
        licenseOk ? null : 'Renew or re-enter your TonePilot license.')];
  }

  const out = [];
  if (name === 'bedrock') {
    const source = bedrockSource(env);
    out.push(check('ai-credentials', source.ok, 'Amazon Bedrock access', source.detail, source.fix));
    const region = env.TONEPILOT_AWS_REGION || env.AWS_REGION || 'us-east-1';
    const regionOk = /^[a-z]{2}(-gov)?-[a-z]+-\d+$/.test(region);
    out.push(check('ai-region', regionOk, 'AWS region', region, regionOk ? null : 'Enter an AWS region such as us-east-1 in Setup.'));
  } else {
    const key = env.ANTHROPIC_API_KEY || '';
    out.push(check('ai-credentials', !!key, 'Anthropic API key', key ? 'Saved, ending in ' + key.slice(-4) : 'Not set',
      key ? null : 'Add your Anthropic API key in Setup.'));
  }
  // One tiny text-only call through the same client the assessment uses.
  if (live && out.every(c => c.ok)) {
    let ok = false, detail;
    try {
      const r = await (await import('./claude.mjs')).pingClaude(name, env);
      ok = true;
      detail = r.model + ' answered in ' + r.ms + ' ms';
    } catch (e) { detail = String(e?.message || e).slice(0, 200); }
    out.push(check('ai-live', ok, 'AI service answered', detail, ok ? null : name === 'bedrock'
      ? 'Check the credentials and region, and that this AWS account has access to the model in Bedrock.'
      : 'Check the API key and that your Anthropic account can use the model.'));
  }
  return out;
}

// MCP initialization and tools/list end at the Node bridge. A tools/call ping
// goes through that bridge to Lightroom's Lua handler. Never ask for a photo.
async function probeLightroom() {
  let client;
  try {
    client = await connectLightroom({timeout: 8000, connectTimeout: 3000});
    if (client.kind === 'tonepilot') {
      // connect() already authenticated hello and requested writable_keys.
      return client.serverInfo?.version && client.serverInfo.lightroom && client.writableKeys?.size
        ? {kind: client.kind, writableKeys: client.writableKeys} : null;
    }
    const reply = await client.tool('ping', {});
    if (reply?.pong !== true || reply.error != null) return null;
    // The MCP server's reported version belongs to the local Node bridge.
    // Neither it nor an Info.lua on disk identifies the active Lightroom plug-in.
    const version = typeof reply.pluginVersion === 'string' && /^\d+\.\d+\.\d+$/.test(reply.pluginVersion)
      ? reply.pluginVersion : null;
    return {kind: client.kind, version, tools: client.tools, writableKeys: client.writableKeys};
  } catch {
    // Never pass arbitrary server output, paths or tokens into the report.
    return null;
  } finally { await client?.close(); }
}

function listening(port) {
  return /LISTEN/.test(run('/usr/sbin/lsof', ['-nP', '-iTCP:' + port, '-sTCP:LISTEN']).stdout || '');
}

function lightroomChecks(live, connection) {
  const checks = [];
  const app = connection ? 'Confirmed by the live connection' : lightroomApp();
  const running = !!connection || run('/usr/bin/pgrep', ['-x', 'Adobe Lightroom Classic']).status === 0;
  checks.push(check('lightroom-installed', app || running, 'Lightroom Classic installed', app || (running ? 'Running' : 'Not found'),
    app || running ? null : 'Install Adobe Lightroom Classic.'));
  checks.push(check('lightroom-running', running, 'Lightroom Classic running', running ? 'Running' : 'Not running',
    running ? null : 'Open Lightroom Classic with the catalog you want to edit.'));

  const own = connection?.kind === 'tonepilot';
  if (own || fs.existsSync(bridgeFile())) {
    checks.push(check('tonepilot-plugin', own, 'TonePilot Lightroom plug-in',
      own ? 'Connected' : live ? 'No verified reply' : 'Connection not checked',
      own ? null : 'Lightroom MCP can connect independently.', 'recommended'));
  }
  if (own) {
    checks.push(check('live-bridge', true, 'Live Lightroom connection', 'TonePilot plug-in connected'));
  } else if (connection) {
    const {version, tools} = connection;
    checks.push(check('plugin', true, 'Lightroom MCP plug-in', version ? 'Connected · ' + version : 'Connected'));
    checks.push(check('live-bridge', true, 'Live Lightroom connection', 'Lightroom MCP answered'));
    const required = new Map([['get_selected_photos', 'selection'], ['get_photo_metadata', 'metadata'],
      ['get_photo_preview', 'previews'], ['set_develop_settings', 'Develop settings']]);
    const missing = [...required].filter(([name]) => !tools?.has(name)).map(([, label]) => label);
    checks.push(check('bridge-tools', !missing.length, 'Bridge operations',
      !missing.length ? 'Selection, metadata, previews and Develop controls advertised' : 'Could not confirm ' + missing.join(', '),
      !missing.length ? null : 'Check that TonePilot’s bundled bridge is available and try again.'));
    const tested = version === TESTED_BRIDGE_VERSION;
    checks.push(check('plugin-version', tested, 'Editing compatibility',
      tested ? 'Previously tested with Lightroom MCP ' + version
        : (version ? 'Lightroom MCP ' + version : 'Active plug-in version unknown') + ' · editing unverified',
      tested ? null : 'Tested with Lightroom MCP ' + TESTED_BRIDGE_VERSION + '. With 0.27.0, the current bridge can’t read the Develop settings needed for analysis and editing.', 'recommended'));
  } else {
    const version = pluginVersion();
    const open = [process.env.LIGHTROOM_MCP_REQUEST_PORT || 58763, process.env.LIGHTROOM_MCP_RESPONSE_PORT || 58764].some(listening);
    const start = 'In Lightroom, open File → Plug-in Manager → Lightroom MCP and click Start Server.';
    checks.push(check('plugin', version, 'Lightroom MCP plug-in',
      version ? 'Detected in Modules' + (version === 'unknown' ? '' : ' · ' + version) : 'Installation unconfirmed',
      version ? null : 'Check that Lightroom MCP is enabled in Plug-in Manager. Custom folders work too.'));
    if (!live) {
      checks.push(check('plugin-server', false, 'Lightroom MCP connection',
        open ? 'Port listening · connection unverified' : 'No listener detected',
        'Run the live setup check to confirm the connection.'));
    } else {
      checks.push(check('live-bridge', false, 'Live Lightroom connection',
        open ? 'Port open · plug-in check failed' :
          version ? 'Plug-in detected · server is off or unreachable' : 'No plug-in response',
        open ? 'Restart the Lightroom MCP server in Plug-in Manager, then check again.' : start));
    }
  }
  if (connection) {
    const relative = !!connection.writableKeys?.has('IncrementalTemperature') && !!connection.writableKeys?.has('IncrementalTint');
    checks.push(check('relative-wb', relative, 'White balance on JPEG, HEIC and TIFF',
      relative ? 'Bridge advertises relative temperature and tint' : 'Relative white balance unavailable',
      relative ? null : 'Use RAW files for white balance with this bridge.', 'recommended'));
  }
  return checks;
}

export async function runDoctor({live = false} = {}) {
  const checks = [];
  const major = Number(process.versions.node.split('.')[0]);
  const bundled = process.execPath.endsWith('.app/Contents/Helpers/node');
  checks.push(check('node', major >= 18, 'Node.js runtime', 'Node ' + process.versions.node + (bundled ? ' (bundled)' : ' (system)'),
    major >= 18 ? null : bundled ? 'Reinstall TonePilot.' : 'Install Node.js 18 or newer, or use a build that bundles Node.'));

  const connection = live ? await probeLightroom() : null;
  checks.push(...lightroomChecks(live, connection));
  const server = bridgeServer();
  checks.push(check('bridge-server', server.ok, 'Bridge server ' + TESTED_BRIDGE_VERSION, server.where,
    server.ok ? null : 'Connect to the internet once so the pinned bridge can be downloaded, or use a bundled build.', 'recommended'));

  checks.push(...await aiChecks(process.env, live));

  const analyzer = process.env.TONEPILOT_ANALYZER;
  const st = analyzer && fs.existsSync(analyzer) ? run(analyzer, ['--selftest'], 20000) : null;
  checks.push(check('analyzer', st?.status === 0, 'On-device measurements', st?.status === 0 ? 'Self-test passed' : analyzer ? 'Self-test failed' : 'Not bundled',
    st?.status === 0 ? null : 'Rebuild TonePilot; without measurements TonePilot falls back to per-photo AI judgments.', 'recommended'));

  const runs = process.env.TONEPILOT_RUNS_DIR;
  let writable = false;
  try { fs.mkdirSync(runs, {recursive: true, mode: 0o700}); fs.accessSync(runs, fs.constants.W_OK); writable = true; } catch { /* reported below */ }
  checks.push(check('storage', writable, 'Session records', writable ? 'Private folder ready' : 'Not writable',
    writable ? null : 'Check permissions on ~/Library/Application Support/TonePilot.'));

  const ready = checks.filter(c => c.severity === 'required').every(c => c.ok);
  return {ready, checks};
}
