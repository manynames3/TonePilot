// Run in build.sh's temporary SDK directory. No package installation on the user's Mac.
import {build} from 'esbuild';
import {isBuiltin} from 'node:module';
import {readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';

const out = process.argv[2];
const {metafile} = await build({
  entryPoints: ['claude.mjs'], outfile: join(out, 'claude.mjs'),
  bundle: true, platform: 'node', target: 'node18', format: 'esm', metafile: true,
  // Some AWS modules use CommonJS require for built-in Node modules.
  banner: {js: 'import {createRequire} from "node:module"; const require = createRequire(import.meta.url);'}
});
for (const output of Object.values(metafile.outputs)) {
  for (const dep of output.imports) {
    if (!isBuiltin(dep.path)) throw new Error('Unbundled SDK dependency: ' + dep.path);
  }
}

// Preserve license and notice texts from the pinned runtime packages.
const {packages} = JSON.parse(readFileSync('package-lock.json', 'utf8'));
const notices = [];
for (const [dir, pkg] of Object.entries(packages)) {
  if (!dir || pkg.dev) continue;
  for (const name of readdirSync(dir).filter(n => /^(licen[cs]e|notice)(\..*)?$/i.test(n))) {
    notices.push(dir.split('node_modules/').pop() + '@' + pkg.version + '\n' + readFileSync(join(dir, name), 'utf8'));
  }
}
writeFileSync(join(out, 'Third-Party Notices.txt'), notices.join('\n\n'));
