import { build } from 'esbuild';
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';

const require = createRequire(import.meta.url);
const proof = process.argv.includes('--proof');
const output = proof ? 'build/proof-editor' : 'build/editor';
const engine = createRequire(require.resolve('superdoc')).resolve('@superdoc/docx-engine/package.json');
const { version: editorSDK } = JSON.parse(await readFile(new URL('../node_modules/superdoc/package.json', import.meta.url), 'utf8'));
const { version: docxEngine } = JSON.parse(await readFile(engine, 'utf8'));
if (!editorSDK || !docxEngine) throw new Error('Bundled editor version metadata is missing.');
const workerDirectory = join(dirname(engine), 'dist/assets');
const workers = {};
for (const name of await readdir(workerDirectory)) {
  if (/worker.*\.js$/.test(name)) workers[name] = await readFile(join(workerDirectory, name), 'utf8');
}
if (Object.keys(workers).length === 0) throw new Error('Pinned engine worker assets are missing.');

const result = await build({
  entryPoints: ['Editor/editor.js'],
  outdir: output,
  bundle: true,
  write: false,
  format: 'iife',
  platform: 'browser',
  target: ['safari18', 'chrome120'],
  conditions: ['browser', 'import'],
  define: { __EDITOR_PROOF__: JSON.stringify(proof), 'import.meta.url': 'document.baseURI', 'process.env.NODE_ENV': '"production"', global: 'globalThis' },
  loader: Object.fromEntries(['woff','woff2','ttf','otf','svg','png','webp','wasm'].map(ext => ['.' + ext, 'dataurl'])),
  minify: true,
  legalComments: 'inline',
});
const escapeScript = value => value.replace(/<\/script/gi, '<\\/script');
const script = result.outputFiles.find(file => file.path.endsWith('.js')).text;
const css = result.outputFiles.find(file => file.path.endsWith('.css')).text;
const proofErrors = proof ? `
addEventListener('error', event => webkit.messageHandlers.localEditor.postMessage({type:'error', message:'Proof script: ' + event.message}));
addEventListener('unhandledrejection', event => webkit.messageHandlers.localEditor.postMessage({type:'error', message:'Proof rejection: ' + String(event.reason?.message || event.reason)}));
` : '';
const template = await readFile('Editor/index.html', 'utf8');
await mkdir(output, { recursive: true });
await writeFile(join(output, 'editor.html'), template
  .replace('<!--styles-->', () => '<style>' + css.replace(/<\/style/gi, '<\\/style') + '</style>')
  .replace('<!--script-->', () => '<script>' + escapeScript(proofErrors + 'globalThis.packagedWorkers=' + JSON.stringify(workers) + ';' + script) + '</script>'));
await writeFile(join(output, 'editor-versions.json'), JSON.stringify({ editorSDK, docxEngine }) + '\n');
console.log('Built the offline editor and ' + Object.keys(workers).length + ' local worker assets.');
