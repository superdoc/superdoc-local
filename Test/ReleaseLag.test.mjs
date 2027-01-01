import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { plan, publishedTag, title } from '../scripts/release-lag.mjs';

const entry = (build, tag) => `<item><sparkle:version>${build}</sparkle:version>
  <enclosure url="https://github.com/superdoc/superdoc-local/releases/download/${tag}/SuperDoc-Local-mac.zip"/></item>`;

test('reads the release with the highest build from the update feed', () => {
  assert.equal(publishedTag(entry(9, 'v0.2.0') + entry(22, 'v0.2.9') + entry(21, 'v0.2.8')), 'v0.2.9');
  assert.match(publishedTag(readFileSync(new URL('../updates/appcast.xml', import.meta.url), 'utf8')), /^v\d+\.\d+\.\d+$/);
  assert.throws(() => publishedTag('<channel></channel>'), /update feed/);
  assert.throws(() => publishedTag(entry(22, 'v0.2.9') + '<item></item>'), /update feed/);
});

test('keeps one issue open while the published editor is behind main', () => {
  const behind = { tag: 'v0.2.9', published: '2.41.1', pinned: '2.43.0' };
  const created = plan({ ...behind, issues: [{ number: 3, title: 'Something else', state: 'open', body: '' }] });
  assert.equal(created.action, 'create');
  assert.match(created.body, /v0\.2\.9 with SuperDoc 2\.41\.1.*SuperDoc 2\.43\.0/);

  const open = { number: 30, title, state: 'open', body: created.body };
  assert.equal(plan({ ...behind, issues: [open] }), null);
  const edited = plan({ ...behind, pinned: '2.44.0', issues: [open] });
  assert.deepEqual([edited.action, edited.number], ['edit', 30]);
  assert.match(edited.body, /2\.44\.0/);
});

test('closes the issue after a release and respects one a person closed', () => {
  const behind = { tag: 'v0.2.9', published: '2.41.1', pinned: '2.44.0' };
  const { body } = plan({ ...behind, issues: [] });
  const open = { number: 30, title, state: 'open', body };
  const closed = { ...open, state: 'closed' };
  const current = { tag: 'v0.3.0', published: '2.44.0', pinned: '2.44.0' };
  assert.deepEqual(plan({ ...current, issues: [open] }), { action: 'close', number: 30 });
  assert.equal(plan({ ...current, issues: [closed] }), null);
  assert.equal(plan({ ...behind, issues: [closed] }), null);
  assert.equal(plan({ ...behind, pinned: '2.45.0', issues: [closed] }).action, 'create');
  const older = { ...closed, number: 12, body: 'An earlier release' };
  for (const issues of [[open, older], [older, open]]) assert.equal(plan({ ...behind, issues }), null);
});
