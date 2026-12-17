import assert from 'node:assert/strict';
import test from 'node:test';
import { proposedVersion } from '../scripts/stable-superdoc.mjs';

test('selects only an upgrade to the promoted stable pin', () => {
  assert.equal(proposedVersion('2.41.9', '2.41.10'), '2.41.10');
  assert.equal(proposedVersion('2.41.1', '2.41.1'), null);
  assert.equal(proposedVersion('2.41.1', '2.41.0'), null);
});

test('refuses prereleases, missing registry tags and floating source pins', () => {
  for (const latest of ['2.42.0-rc.1', '2.42.0+staging', undefined]) {
    assert.throws(() => proposedVersion('2.41.1', latest), /Expected a stable/);
  }
  assert.throws(() => proposedVersion('^2.41.1', '2.42.0'), /Expected a stable/);
});
