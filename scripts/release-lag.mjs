import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

export const title = 'Publish a Mac release with the current SuperDoc editor';

export function publishedTag(appcast) {
  const releases = [...appcast.matchAll(/<item>.*?<\/item>/gs)].map(([item]) => ({
    build: Number(item.match(/<sparkle:version>(\d+)<\/sparkle:version>/)?.[1]),
    tag: item.match(/\/releases\/download\/([^/"]+)\//)?.[1],
  }));
  if (!releases.length || releases.some(({ build, tag }) => !build || !tag)) {
    throw new Error('The update feed has an entry without a build number or release tag.');
  }
  return releases.reduce((latest, release) => release.build > latest.build ? release : latest).tag;
}

export function plan({ tag, published, pinned, issues }) {
  const issue = issues.filter(item => item.title === title).sort((a, b) => b.number - a.number)[0];
  if (published === pinned) return issue?.state === 'open' ? { action: 'close', number: issue.number } : null;
  const body = [
    `The update feed offers ${tag} with SuperDoc ${published}. \`main\` has SuperDoc ${pinned}, which passed the native Mac checks.`,
    'People who installed the app get the newer editor only after a signed release. Follow the [release steps](https://github.com/superdoc/superdoc-local/blob/main/updates/README.md).',
    'The stable SuperDoc workflow updates this issue and closes it when the feed catches up. If you close it, it stays closed until either version changes.',
  ].join('\n\n');
  if (issue?.body === body) return null;
  return issue?.state === 'open' ? { action: 'edit', number: issue.number, body } : { action: 'create', body };
}

if (import.meta.main) {
  const run = (command, ...args) => execFileSync(command, args, { encoding: 'utf8' });
  const editorVersion = manifest => JSON.parse(manifest).dependencies.superdoc;
  const tag = publishedTag(readFileSync(new URL('../updates/appcast.xml', import.meta.url), 'utf8'));
  const published = editorVersion(run('git', 'show', `refs/tags/${tag}:package.json`));
  const pinned = editorVersion(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  const issues = run('gh', 'api', '--paginate',
    `repos/${process.env.GITHUB_REPOSITORY}/issues?state=all&creator=github-actions%5Bbot%5D&per_page=100`,
    '--jq', '.[] | select(.pull_request == null) | {number, title, state, body} | tojson',
  ).split('\n').filter(Boolean).map(line => JSON.parse(line));
  const step = plan({ tag, published, pinned, issues });
  console.log(`Published ${tag}: SuperDoc ${published}. main: SuperDoc ${pinned}. Issue: ${step?.action ?? 'unchanged'}.`);
  if (process.argv.includes('--dry-run')) {
    if (step?.body) console.log(step.body);
  } else if (step) {
    const target = step.action === 'create' ? ['--title', title] : [String(step.number)];
    run('gh', 'issue', step.action, ...target, ...(step.body ? ['--body', step.body] : []));
  }
}
