import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

function stableVersion(value) {
  if (typeof value !== 'string' || !/^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.test(value)) {
    throw new Error('Expected a stable SuperDoc version in major.minor.patch form.');
  }
  return value.split('.').map(BigInt);
}

export function proposedVersion(pinned, latest) {
  const current = stableVersion(pinned);
  const promoted = stableVersion(latest);
  const changed = promoted.findIndex((part, index) => part !== current[index]);
  return changed >= 0 && promoted[changed] > current[changed] ? latest : null;
}

function readJSON(name) {
  return JSON.parse(readFileSync(new URL(`../${name}`, import.meta.url), 'utf8'));
}

if (import.meta.main) {
  const pinned = readJSON('package.json').dependencies.superdoc;
  const packages = readJSON('package-lock.json').packages;
  stableVersion(pinned);
  if (packages[''].dependencies.superdoc !== pinned || packages['node_modules/superdoc'].version !== pinned) {
    throw new Error('The SuperDoc pin and lockfile disagree.');
  }
  if (process.argv.length === 2) {
    const latest = JSON.parse(execFileSync('npm', [
      'view', 'superdoc', 'dist-tags.latest', '--json', '--registry=https://registry.npmjs.org',
      '--fetch-retries=1', '--fetch-timeout=15000',
    ], { encoding: 'utf8' }));
    const update = proposedVersion(pinned, latest);
    if (update) console.log(update);
  } else if (process.argv.length !== 3 || process.argv[2] !== '--check-pin') {
    throw new Error('Usage: node scripts/stable-superdoc.mjs [--check-pin]');
  }
}
