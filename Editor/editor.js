import { SuperDoc } from 'superdoc';
import { unzipSync } from 'fflate';
import 'superdoc/style.css';
import './editor.css';
import { mountReview } from './review.js';
import palettes from './palettes.json';

const workers = globalThis.packagedWorkers;
delete globalThis.packagedWorkers;
const workerUrls = new Map();
const BrowserWorker = globalThis.Worker;
globalThis.Worker = class extends BrowserWorker {
  constructor(url, options) {
    const name = new URL(url, 'https://assets.invalid/').pathname.split('/').pop();
    if (!Object.hasOwn(workers, name)) throw new Error('Worker asset is unavailable.');
    if (!workerUrls.has(name)) {
      workerUrls.set(name, URL.createObjectURL(new Blob([workers[name]], { type: 'text/javascript' })));
    }
    super(workerUrls.get(name), options);
  }
};

const tools = document.querySelector('#tools');
const toolbar = document.querySelector('#toolbar');
const systemAppearance = matchMedia('(prefers-color-scheme: dark)');
let appearance = 'system', accent = 'neutral';

function applyPalette() {
  const dark = appearance === 'dark' || (appearance === 'system' && systemAppearance.matches);
  const mode = dark ? 'dark' : 'light';
  const root = document.documentElement;
  const { neutral, pine, ...colors } = palettes[mode];
  for (const [key, value] of Object.entries({ ...colors, ...(accent === 'pine' ? pine : neutral) })) {
    root.style.setProperty('--' + key.replace(/[A-Z]/g, match => '-' + match.toLowerCase()), value);
  }
  root.dataset.appearance = mode;
  root.dataset.accent = accent;
}
systemAppearance.addEventListener('change', applyPalette);
applyPalette();

// A mixed or unavailable font value should name the field, never imply a font.
new MutationObserver(() => {
  for (const [name, label] of [['fontFamily', 'Font'], ['fontSize', 'pt']]) {
    const field = toolbar.querySelector(`input[data-item="btn-${name}-input"]`);
    if (field && !field.placeholder) field.placeholder = label;
  }
}).observe(toolbar, { childList: true, subtree: true });

// Give the SDK first use of the event, then suppress WebKit's Reload menu
// throughout the editor, including its toolbar and review chrome.
window.addEventListener('contextmenu', event => event.preventDefault());
const mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const send = message => globalThis.webkit?.messageHandlers?.localEditor?.postMessage(message);
let editor;
let documentHandle;
let removeObserver;
let reviewPanel;
let removeCommentObserver;
let commentFingerprint = null;
let commentRevision = 0;
let cleanCommentRevision = 0;
let reviewerName = '';
let reviewerRequest = null;

const reviewerUser = () => ({ name: reviewerName || 'Local reviewer' });

// The native host owns the saved name. It answers every request through
// setReviewer, with an empty name when the user cancels.
function askReviewer() {
  if (!reviewerRequest) {
    reviewerRequest = Promise.withResolvers();
    send({ type: 'reviewerName' });
  }
  return reviewerRequest.promise;
}

// A new name reaches the engine asynchronously. setUser queues behind any
// switch in progress, so work that follows is saved under the current name.
async function identifyReviewer() {
  if (!reviewerName && !await askReviewer()) return false;
  await editor.setUser(reviewerUser());
  return true;
}

// Suggesting mode writes the author into each change, so name the author first.
function requireReviewerForSuggesting() {
  let previousMode = 'editing';
  editor.on('document-mode-change', async ({ documentMode }) => {
    if (documentMode !== 'suggesting' || reviewerName) {
      previousMode = documentMode;
      return;
    }
    // Let the other listeners see this change before reverting it.
    await Promise.resolve();
    editor.setDocumentMode(previousMode);
    if (await identifyReviewer().catch(() => false)) editor.setDocumentMode('suggesting');
  });
}

function effectiveDirty() {
  return documentHandle.getSnapshot().dirty || commentRevision !== cleanCommentRevision;
}

function publishDirty() {
  send({ type: 'dirty', dirty: effectiveDirty() });
}

async function currentVersion() {
  // The pinned engine's document token does not cover comment-only mutations.
  // Wait for the public comment directory, then include our comment revision.
  const comments = editor.ui.comments;
  if (comments.getSnapshot().listStatus !== 'ready') {
    await new Promise((resolve, reject) => {
      let stop = () => {};
      const timeout = setTimeout(() => { stop(); reject(new Error('Comments are still updating. Try saving again.')); }, 5000);
      stop = comments.observe(snapshot => {
        if (snapshot.listStatus === 'error') {
          queueMicrotask(() => { clearTimeout(timeout); stop(); reject(new Error('Comments could not be checked. Try saving again.')); });
        } else if (snapshot.listStatus === 'ready') {
          queueMicrotask(() => { clearTimeout(timeout); stop(); resolve(); });
        }
      });
    });
  }
  const documentVersion = documentHandle.getVersion();
  if (!documentVersion) throw new Error('The document is still opening.');
  return JSON.stringify([documentVersion, commentRevision]);
}

async function waitForPaint() {
  // Let the requested zoom/layout enqueue its render before reading health.
  // Candidate WebViews are hidden until ready, so animation frames may pause.
  await new Promise(resolve => setTimeout(resolve, 80));
  const deadline = performance.now() + 20000;
  while (performance.now() < deadline) {
    const health = editor.activeEditor?.rendering?.getSnapshot();
    if (health?.status === 'current') return;
    if (health?.status === 'failed') throw new Error('The document could not finish rendering. Try opening it again.');
    await new Promise(resolve => setTimeout(resolve, 80));
  }
  throw new Error('The document is taking too long to render. Try opening it again.' + (__EDITOR_PROOF__ ? JSON.stringify(editor.activeEditor?.rendering?.getSnapshot()) : ''));
}

function validatePackage(bytes) {
  let expanded = 0;
  let entries;
  try {
    entries = unzipSync(bytes, {
      filter({ name, originalSize }) {
        expanded += originalSize;
        if (expanded > 200 * 1024 * 1024) throw new Error('Expanded size limit');
        return name === '[Content_Types].xml' || name === 'word/document.xml';
      },
    });
  } catch {
    throw new Error(expanded > 200 * 1024 * 1024
      ? 'This Word file expands beyond the supported size.'
      : 'This Word file could not be read. It may be damaged or incomplete. Try another copy.');
  }
  if (!entries['[Content_Types].xml']?.length || !entries['word/document.xml']?.length) {
    throw new Error('The file does not contain a supported Word document.');
  }
}

function encode(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result.split(',')[1]);
    reader.onerror = () => reject(new Error('Could not read the saved Word file.'));
    reader.readAsDataURL(blob);
  });
}

async function embedLocalImage(file) {
  if (file.size === 0 || file.size > 40 * 1024 * 1024) throw new Error('Invalid image size.');
  const bytes = new Uint8Array(await file.slice(0, 8).arrayBuffer());
  const png = [137, 80, 78, 71, 13, 10, 26, 10].every((byte, index) => bytes[index] === byte);
  const jpeg = bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255;
  if (!png && !jpeg) throw new Error('Unsupported image format.');
  const src = `data:image/${png ? 'png' : 'jpeg'};base64,${await encode(file)}`;
  const image = new Image();
  image.src = src;
  await image.decode();
  return src;
}

let layoutRequest = 0;
function applyLayout(change) {
  const current = editor;
  const fit = current?.ui?.zoom?.getSnapshot().mode === 'fit-width';
  const request = ++layoutRequest;
  // Capture visual page geometry only. Document targets remain controller-owned.
  const y = tools.offsetHeight + Math.min(160, innerHeight / 3);
  const pages = document.querySelectorAll('#document [data-page-index]');
  let anchor;
  if (fit && change && scrollY > 0) {
    for (const page of pages) {
      const rect = page.getBoundingClientRect();
      if (rect.height > 0 && rect.top <= y && rect.bottom > y) {
        anchor = { index: page.dataset.pageIndex, fraction: (y - rect.top) / rect.height };
        break;
      }
    }
  }
  change?.();
  if (!fit) return;
  current.ui.zoom.setMode('fit-width');
  if (!anchor) return;
  const cancel = () => { if (request === layoutRequest) layoutRequest++; };
  const options = { capture: true, once: true };
  addEventListener('wheel', cancel, options);
  addEventListener('keydown', cancel, options);
  // Restore after the first settled paint, unless the user has navigated again.
  void waitForPaint().then(() => {
    if (editor !== current || layoutRequest !== request) return;
    const page = [...document.querySelectorAll('#document [data-page-index]')]
      .find(node => node.dataset.pageIndex === anchor.index && node.getBoundingClientRect().height > 0);
    if (!page) return;
    const rect = page.getBoundingClientRect();
    scrollBy({ top: rect.top + rect.height * anchor.fraction - y, behavior: 'instant' });
  }).catch(() => {}).finally(() => {
    removeEventListener('wheel', cancel, options);
    removeEventListener('keydown', cancel, options);
  });
}
let toolbarMeasurement = 0;
new ResizeObserver(() => {
  cancelAnimationFrame(toolbarMeasurement);
  toolbarMeasurement = requestAnimationFrame(() => {
    const root = document.documentElement;
    const height = `${tools.offsetHeight}px`;
    if (root.style.getPropertyValue('--tools-height') !== height) {
      root.style.setProperty('--tools-height', height);
    }
  });
}).observe(tools);

globalThis.localEditor = {
  applyAppearance(mode, highlight) {
    appearance = ['light', 'dark'].includes(mode) ? mode : 'system';
    accent = highlight === 'pine' ? 'pine' : 'neutral';
    applyPalette();
  },
  async setReviewer(name) {
    try {
      reviewerName = name;
      // Before onReady the editor cannot switch users. onReady applies the name.
      if (documentHandle) await editor.setUser(reviewerUser());
    } finally {
      reviewerRequest?.resolve(Boolean(reviewerName));
      reviewerRequest = null;
    }
  },
  showReview() { reviewPanel?.show(); },
  discardReviewDrafts() { reviewPanel?.discardDrafts(); },
  toggleReview() { document.querySelector('#review-toggle').click(); },
  open(base64, name) {
    try {
      const bytes = Uint8Array.fromBase64 ? Uint8Array.fromBase64(base64) : Uint8Array.from(atob(base64), char => char.charCodeAt(0));
      validatePackage(bytes);
      removeObserver?.();
      removeCommentObserver?.();
      commentFingerprint = null;
      commentRevision = cleanCommentRevision = 0;
      reviewPanel?.dispose();
      editor?.destroy();
      let menuSelection = null;
      editor = new SuperDoc({
        selector: '#document',
        document: new File([bytes], name, { type: mime }),
        documentMode: 'editing',
        handleImageUpload(file) {
          send({ type: 'imageImporting' });
          return embedLocalImage(file);
        },
        ui: {
          comments: false,
          contextMenu: {
            openOnSlash: false,
            menuProvider(context) {
              menuSelection = context.hasSelection && context.isEditable ? editor.ui.selection.capture() : null;
              return null;
            },
            sections: [{ id: 'local-review', items: [{
              id: 'local-add-comment', label: 'Add Comment', icon: 'comment',
              showWhen: context => context.hasSelection && context.isEditable,
              onSelect: () => reviewPanel?.startComment(menuSelection),
            }] }],
          },
          toolbar: {
            container: '#toolbar',
            responsiveTo: 'container',
            overflow: 'menu',
            items: {
              left: ['undo', 'redo', 'zoom'],
              center: ['font-family', 'font-size', 'bold', 'italic', 'underline', 'text-color',
                'link', 'image', 'table', 'text-align', 'bullet-list', 'numbered-list'],
              right: ['document-mode'],
            },
          },
        },
        translations: { en: { 'comments.replyPrompt': 'Reply…' } },
        telemetry: { enabled: false },
        user: reviewerUser(),
        async onReady() {
          try {
            await waitForPaint();
            documentHandle = editor.ui.document;
            await editor.setUser(reviewerUser());
            requireReviewerForSuggesting();
            applyLayout();
            editor.ui.zoom.setMode('fit-width');
            tools.hidden = false;
            reviewPanel = mountReview(editor.ui, applyLayout, present => send({ type: 'reviewDraft', present }), identifyReviewer);
            removeObserver = documentHandle.observe(publishDirty);
            removeCommentObserver = editor.ui.comments.observe(snapshot => {
              if (snapshot.listStatus !== 'ready') return;
              const next = JSON.stringify(snapshot.items);
              if (commentFingerprint !== null && next !== commentFingerprint) {
                commentRevision += 1;
                publishDirty();
              }
              commentFingerprint = next;
            });
            await waitForPaint();
            send({ type: 'ready' });
          } catch (error) {
            send({ type: 'error', message: error.message || 'The document could not finish opening.' });
          }
        },
        onException(event) {
          if (event?.itemName === 'image') {
            send({ type: 'imageError' });
            return;
          }
          const debug = __EDITOR_PROOF__ ? [String(event?.error), event?.error?.stack, event?.code, event?.message].filter(Boolean).join(' | ') : '';
          send({ type: 'error', message: 'SuperDoc could not open or render this document. ' + debug });
        },
      });
    } catch (error) {
      send({ type: 'error', message: error instanceof Error ? error.message : 'This Word file could not be opened.' });
    }
  },
  version: currentVersion,
  async snapshot() {
    const version = await currentVersion();
    if (!version) throw new Error('The document is still opening.');
    const blob = await editor.export({
      triggerDownload: false,
      policies: { trackedChanges: 'review-preserving', comments: 'preserve', contentControls: 'preserve' },
    });
    if (!(blob instanceof Blob) || blob.size > 40 * 1024 * 1024) throw new Error('Export exceeded the supported size.');
    validatePackage(new Uint8Array(await blob.arrayBuffer()));
    return { data: await encode(blob), version };
  },
  async confirm(version) {
    if (version !== await currentVersion()) return false;
    const [documentVersion, comments] = JSON.parse(version);
    const previous = cleanCommentRevision;
    cleanCommentRevision = comments;
    const clean = documentHandle.markClean(documentVersion).ok;
    if (!clean) cleanCommentRevision = previous;
    publishDirty();
    return clean;
  },
};
if (__EDITOR_PROOF__) {
  const ready = handle => new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      stop();
      reject(new Error('Review directory did not load.'));
    }, 5000);
    const stop = handle.observe(snapshot => {
      if (snapshot.listStatus !== 'ready') return;
      queueMicrotask(() => { clearTimeout(timeout); stop(); resolve(snapshot.items); });
    });
  });
  const violations = [];
  addEventListener('securitypolicyviolation', event => violations.push({ directive: event.effectiveDirective, blocked: event.blockedURI }));
  globalThis.localProof = {
    async imageInput() {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 24;
      const context = canvas.getContext('2d');
      context.fillStyle = '#245544';
      context.fillRect(0, 0, 24, 24);
      const formats = ['png', 'jpeg'];
      for (const format of formats) {
        const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/' + format));
        if (!blob) throw new Error('Synthetic image could not be generated.');
        const uri = await embedLocalImage(new File([blob], 'fixture.' + format, { type: blob.type }));
        if (!uri.startsWith('data:image/' + format + ';base64,')) throw new Error('Image was not embedded locally.');
      }
      try {
        await embedLocalImage(new File(['not an image'], 'invalid.png', { type: 'image/png' }));
      } catch {
        return { validated: true };
      }
      throw new Error('Image validation accepted a damaged file.');
    },
    async captureReview() {
      await Promise.all([ready(editor.ui.comments), ready(editor.ui.trackChanges)]);
      localEditor.showReview();
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      return { open: !document.querySelector('#review').hidden };
    },
    async customReview(zoom = 100) {
      const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
      editor.ui.zoom.set(zoom);
      const comments = await ready(editor.ui.comments), revisions = await ready(editor.ui.trackChanges);
      const root = comments.find(t => !t.parentCommentId && !t.isInternal && !t.trackedChange);
      const toggle = document.querySelector('#review-toggle'), panel = document.querySelector('#review');
      const click = selector => { const node = document.querySelector(selector); if (!node) throw new Error('Missing control ' + selector); node.click(); };
      const checkScrolling = async (category, values) => {
        const count = values.length, checks = {};
        const viewport = document.querySelector('#review-content'), list = document.querySelector('#review-list');
        const rows = () => [...list.querySelectorAll('.review-item')];
        const bounded = () => rows().length <= 50 && !document.querySelector('#review-paging');
        viewport.scrollTop = 0; await sleep(80);
        checks.boundedAtStart = bounded();
        if (count > 50) {
          viewport.scrollTop = viewport.scrollHeight / 2; await sleep(100);
          const rect = viewport.getBoundingClientRect();
          const visible = rows().filter(row => { const r = row.getBoundingClientRect(); return r.bottom > rect.top && r.top < rect.bottom; });
          // The comment fixture has 61 roots; its middle is near item 30,
          // while the revision directory contains thousands of entries.
          checks.middle = bounded() && visible.some(row => Number(row.dataset.index) >= Math.floor(count / 4))
            && visible.some(row => Number(row.dataset.index) <= Math.ceil(count * 3 / 4));
          checks.noOverlap = visible.every((row, i) => !i || row.getBoundingClientRect().top >= visible[i - 1].getBoundingClientRect().bottom - 1);
          viewport.scrollTop = viewport.scrollHeight; await sleep(160);
          const last = list.querySelector(`[data-index="${count - 1}"] .review-card`);
          checks.end = bounded() && !!last && last.closest('.review-item').getAttribute('aria-setsize') === String(count);
          last?.focus();
          last?.dispatchEvent(new KeyboardEvent('keydown', { key: 'Home', bubbles: true })); await sleep(100);
          checks.home = document.activeElement?.closest('.review-item')?.dataset.index === '0';
          document.activeElement?.dispatchEvent(new KeyboardEvent('keydown', { key: 'End', bubbles: true })); await sleep(100);
          checks.endKey = document.activeElement?.closest('.review-item')?.dataset.index === String(count - 1);
          document.activeElement?.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', shiftKey: true, bubbles: true })); await sleep(80);
          checks.reverseTab = document.activeElement?.closest('.review-item')?.dataset.index === String(count - 2);
          document.activeElement?.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true })); await sleep(80);
          checks.forwardTab = document.activeElement?.closest('.review-item')?.dataset.index === String(count - 1);
          const focused = document.activeElement;
          viewport.scrollTop = 0; await sleep(100);
          checks.preservedFocus = bounded() && document.activeElement === focused && focused.isConnected;
          toggle.focus();
          const item = values.at(-1), handle = category === 'comments' ? editor.ui.comments : editor.ui.trackChanges;
          const target = category === 'comments' ? item.id : { id: item.id, ...(item.address?.story ? { story: item.address.story } : {}) };
          handle.setActive(target); await handle.scrollTo(target); await sleep(160);
          const revealed = list.querySelector(`[data-index="${count - 1}"]`), bounds = viewport.getBoundingClientRect();
          checks.documentSelection = !!revealed && revealed.getBoundingClientRect().top < bounds.bottom && revealed.getBoundingClientRect().bottom > bounds.top;
        }
        document.querySelector('#review-done').focus();
        viewport.scrollTop = 0; await sleep(80);
        return { ok: Object.values(checks).every(Boolean), checks };
      };
      if (panel.hidden) toggle.click();
      click('#comments-tab');
      const scroller = document.scrollingElement;
      const initialScroll = { left: scrollX, top: scrollY, behavior: 'instant' };
      const pageScrollStyle = getComputedStyle(scroller);
      const reviewScrollStyle = getComputedStyle(document.querySelector('#review-content'));
      const boundariesContained = pageScrollStyle.overscrollBehaviorX === 'none'
        && pageScrollStyle.overscrollBehaviorY === 'none'
        && reviewScrollStyle.overscrollBehaviorX === 'none'
        && reviewScrollStyle.overscrollBehaviorY === 'contain';
      const chromeIsFixed = () => {
        const toolbar = tools.getBoundingClientRect();
        const review = panel.getBoundingClientRect();
        return Math.abs(toolbar.top) < 1 && Math.abs(toolbar.left) < 1
          && Math.abs(toolbar.right - scroller.clientWidth) < 1
          && Math.abs(review.top - toolbar.bottom) < 1
          && Math.abs(review.right - toolbar.right) < 1;
      };
      const initialAlignment = chromeIsFixed();
      scrollTo({ left: scroller.scrollWidth, top: scroller.scrollHeight, behavior: 'instant' });
      const toolbarAnchored = boundariesContained && initialAlignment && chromeIsFixed();
      scrollTo(initialScroll);
      const commentScrolling = await checkScrolling('comments', comments.filter(t => !t.parentCommentId && !t.isInternal && !t.trackedChange));
      const before = scrollY;
      if (root) { editor.ui.comments.setActive(root.id); await editor.ui.comments.scrollTo(root.id); }
      await sleep(250);
      const thread = document.querySelector('#review-list .review-card');
      thread?.click(); await sleep(250);
      const input = document.querySelector('#reply-text');
      const available = !document.querySelector('#reply-form').hidden;
      input.focus(); input.value = 'Unsubmitted synthetic reply'; input.dispatchEvent(new Event('input', { bubbles: true }));
      const focused = document.activeElement;
      // Live controller refreshes must not replace the composer or focused row.
      editor.ui.comments.setActive(root?.id); await sleep(60);
      const stableComposer = focused === document.activeElement && input.isConnected;
      const viewport = document.querySelector('#review-content');
      viewport.scrollTop = viewport.scrollHeight; await sleep(80);
      const draftWhileScrolling = input.value === 'Unsubmitted synthetic reply' && document.activeElement === input;
      const existingZoom = editor.ui.zoom.getSnapshot();
      const existingPalette = [appearance, accent];
      const currentTop = viewport.scrollTop;
      input.setSelectionRange(3, 12);
      const renderedPalette = () => ({
        chrome: getComputedStyle(tools).backgroundColor,
        panel: getComputedStyle(panel).backgroundColor,
        review: getComputedStyle(toggle).color,
        page: getComputedStyle(document.querySelector('#document')).getPropertyValue('--sd-layout-page-bg'),
      });
      const paletteVisible = ['light', 'dark'].every(mode => {
        localEditor.applyAppearance(mode, 'neutral');
        const neutral = renderedPalette();
        localEditor.applyAppearance(mode, 'pine');
        const pine = renderedPalette();
        return pine.chrome !== neutral.chrome && pine.panel !== neutral.panel && pine.review !== neutral.review
          && pine.page === neutral.page;
      });
      localEditor.applyAppearance('dark', 'pine');
      const themeRetained = document.documentElement.dataset.appearance === 'dark'
        && document.documentElement.dataset.accent === 'pine'
        && document.activeElement === input && input.value === 'Unsubmitted synthetic reply'
        && input.selectionStart === 3 && input.selectionEnd === 12 && viewport.scrollTop === currentTop
        && JSON.stringify(editor.ui.zoom.getSnapshot()) === JSON.stringify(existingZoom);
      localEditor.applyAppearance(...existingPalette);
      viewport.scrollTop = 0; await sleep(80);
      click('#review-done'); toggle.click();
      click('#changes-tab'); click('#comments-tab');
      document.querySelector('#review-list .review-card')?.click(); await sleep(100);
      const draftRetained = draftWhileScrolling && input.value === 'Unsubmitted synthetic reply';
      const rect = input.getBoundingClientRect(), header = document.querySelector('#review-header').getBoundingClientRect();
      const composerReachable = available && rect.top >= header.bottom && rect.bottom <= innerHeight;
      click('#reply-cancel');
      click('#changes-tab'); await sleep(40);
      const labels = [...panel.querySelectorAll('.review-card')].map(n => n.textContent);
      const actionRects = [...panel.querySelectorAll('.revision-actions button')].map(n => n.getBoundingClientRect());
      const boundary = panel.getBoundingClientRect();
      const contained = actionRects.filter(r => r.width > 0).every(r => r.left >= boundary.left && r.right <= boundary.right);
      const mounted = panel.querySelectorAll('.review-item').length;
      const tick = performance.now();
      const changeScrolling = await checkScrolling('changes', revisions);
      const continuousScroll = commentScrolling.ok && changeScrolling.ok;
      const scrollScriptMs = performance.now() - tick;
      const stayed = !panel.hidden;

      const bubbles = document.querySelectorAll('.floating-comment, .superdoc__right-sidebar').length;
      click('#review-done');
      return { continuousScroll, scrollChecks: { comments: commentScrolling, changes: changeScrolling }, scrollScriptMs, stayed, opened: available, bubbles, stableComposer, draftRetained, themeRetained, paletteVisible, toolbarAnchored, composerReachable, contained, mounted,
        comments: comments.length, revisions: revisions.length, labels, closed: panel.hidden && document.activeElement === toggle,
        headerReachable: header.top >= document.querySelector('#tools').getBoundingClientRect().bottom - 1,
        panelStayedOpen: toggle.getAttribute('aria-expanded') === 'false', before };
    },
    async storyDecision() {
      const revisions = await ready(editor.ui.trackChanges);
      const header = revisions.find(item => item.insertedText?.includes('Synthetic header revision'));
      if (!header) throw new Error('Synthetic header revision missing.');
      const result = await editor.ui.trackChanges.acceptAsync({ id: header.id, story: header.address.story });
      if (!result.success) throw new Error('Story-qualified decision failed.');
      return { accepted: true };
    },
    async reviewFailures() {
      const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
      let calls = 0, release;
      reviewPanel.dispose();
      const comments = new Proxy(editor.ui.comments, { get(target, property) {
        if (property === 'reply') return () => { calls++; return new Promise(resolve => { release = resolve; }); };
        return Reflect.get(target, property);
      }});
      reviewPanel = mountReview({ ...editor.ui, comments }, applyLayout);
      reviewPanel.show();
      const firstCard = () => document.querySelector('#review-list .review-card');
      for (let i = 0; i < 75 && !firstCard(); i++) await sleep(40);
      const card = firstCard();
      if (!card) throw new Error('Refused-reply proof could not find the mounted review row.');
      card.click();
      const input = document.querySelector('#reply-text');
      const form = document.querySelector('#reply-form');
      for (let i = 0; i < 75 && form.hidden; i++) await sleep(40);
      if (form.hidden) throw new Error('Refused-reply proof could not open the composer.');
      input.value = 'Keep this text after a refused reply';
      input.dispatchEvent(new Event('input', { bubbles: true }));
      form.requestSubmit(); form.requestSubmit();
      const pending = document.querySelector('#reply-post').disabled && document.querySelector('#review-status').textContent === 'Working…';
      release({ success: false, failure: { message: 'Synthetic refused reply' } }); await sleep(60);
      const retained = input.value === 'Keep this text after a refused reply' && document.querySelector('#review-status').textContent === 'Synthetic refused reply';
      form.requestSubmit(); reviewPanel.dispose();
      reviewPanel = mountReview(editor.ui, applyLayout); reviewPanel.show();
      const before = document.querySelector('#review-status').textContent;
      release({ success: false, failure: { message: 'Late obsolete error' } }); await sleep(60);
      const isolated = document.querySelector('#review-status').textContent === before;
      reviewPanel.discardDrafts();
      return { pending, retained, serialized: calls === 2, isolated };
    },
    async createResolve() {
      const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
      const chromeContextMenu = new MouseEvent('contextmenu', { bubbles: true, cancelable: true, button: 2 });
      tools.dispatchEvent(chromeContextMenu);
      if (!chromeContextMenu.defaultPrevented) throw new Error('Editor chrome exposed the browser context menu.');
      const match = await editor.activeEditor.doc.query.match({ select: { type: 'text', pattern: 'Harbour trail restoration' }, require: 'exactlyOne' });
      const result = await editor.ui.selection.applyAndWait(match.items[0].target);
      if (!(result.ok ?? result.success)) throw new Error('Selection could not be applied.');
      const menu = editor.ui.contextMenu.open();
      if (!menu.ok) throw new Error('The context menu did not open: ' + menu.reason);
      const contextAction = () => [...document.querySelectorAll('button, [role="menuitem"]')]
        .find(button => !button.closest('#review') && button.textContent.trim() === 'Add Comment');
      for (let i = 0; i < 35 && !contextAction(); i++) await sleep(40);
      const addComment = contextAction();
      if (!addComment) throw new Error('The context menu did not offer Add Comment.');
      addComment.click();
      const input = document.querySelector('#reply-text'); input.value = 'Synthetic new selection comment'; input.dispatchEvent(new Event('input', { bubbles: true }));
      document.querySelector('#reply-form').requestSubmit();
      for (let i = 0; i < 100 && document.querySelector('#review-status').textContent !== 'Comment added.'; i++) await sleep(40);
      const created = document.querySelector('#review-status').textContent === 'Comment added.';
      const items = await ready(editor.ui.comments), thread = items.find(t => t.text === 'Synthetic new selection comment');
      if (!created || !thread) throw new Error('Custom selection comment was not created.');
      const a = await editor.ui.comments.resolve(thread.id), b = await editor.ui.comments.reopen(thread.id);
      return { created, resolved: a.success, reopened: b.success };
    },
    async commentOnly() {
      const earlier = await currentVersion();
      const [thread] = await ready(editor.ui.comments);
      const reply = await editor.ui.comments.reply(thread.id, { text: 'Comment-only edit proof.' });
      const later = await currentVersion();
      const refusesEarlier = !await localEditor.confirm(earlier);
      return { success: reply.success, changed: earlier !== later, dirty: effectiveDirty(), refusesEarlier };
    },
    async submitReply(text) {
      await ready(editor.ui.comments);
      localEditor.showReview();
      document.querySelector('#comments-tab').click();
      const card = () => document.querySelector('#review-list .review-card');
      for (let i = 0; i < 75 && !card(); i++) await new Promise(resolve => setTimeout(resolve, 40));
      card().click();
      const input = document.querySelector('#reply-text');
      input.value = text;
      input.dispatchEvent(new Event('input', { bubbles: true }));
      document.querySelector('#reply-form').requestSubmit();
    },
    reviewState() {
      return {
        mode: documentHandle.getSnapshot().mode,
        status: document.querySelector('#review-status').textContent,
        draft: document.querySelector('#reply-text').value,
        reviewer: reviewerName,
        focus: document.activeElement.id,
      };
    },
    suggest() { editor.setDocumentMode('suggesting'); },
    async resolveFirstThread() {
      const [thread] = await ready(editor.ui.comments);
      const result = await editor.ui.comments.resolve(thread.id);
      if (!result.success) throw new Error('The thread could not be resolved.');
      await editor.ui.comments.reopen(thread.id);
    },
    async insertSuggestion(value) {
      const receipt = await editor.activeEditor.doc.insert({ value }, { changeMode: 'tracked' });
      if (!receipt.success) throw new Error('The tracked insertion failed: ' + JSON.stringify(receipt));
    },
    async inspect() {
      return {
        comments: (await ready(editor.ui.comments)).length,
        revisions: (await ready(editor.ui.trackChanges)).length,
        violations,
      };
    },
    layout() {
      const button = document.querySelector('#review-toggle').getBoundingClientRect();
      const overlap = [...document.querySelectorAll('#toolbar button, #toolbar input')].some(control => {
        const rect = control.getBoundingClientRect();
        return rect.width > 0 && rect.height > 0 && rect.right > button.left && rect.left < button.right
          && rect.bottom > button.top && rect.top < button.bottom;
      });
      return { width: innerWidth, dark: matchMedia('(prefers-color-scheme: dark)').matches,
        reviewVisible: button.left >= 0 && button.right <= innerWidth, overlap };
    },
    async review() {
      const comments = editor.ui.comments, changes = editor.ui.trackChanges;
      const [thread] = await ready(comments), revisions = await ready(changes);
      if (!thread || revisions.length < 3) throw new Error('Fixture review content missing.');
      const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
      const waitStatus = async expected => {
        for (let i = 0; i < 150; i++) {
          if (document.querySelector('#review-status').textContent === expected) return { success: true };
          await sleep(40);
        }
        throw new Error('UI operation did not finish: ' + document.querySelector('#review-status').textContent);
      };
      reviewPanel.show();
      document.querySelector('#changes-tab').click();
      const find = item => [...document.querySelectorAll('.review-item')].find(n => JSON.parse(n.dataset.reviewKey)[0] === item.id);
      const waitRow = async item => {
        for (let i = 0; i < 50; i++) {
          const row = item ? find(item) : document.querySelector('#review-list .review-item');
          if (row) return row;
          await sleep(40);
        }
        throw new Error('Review row did not appear after the viewport was measured.');
      };
      (await waitRow(revisions[0])).querySelector('.review-card').click();
      (await waitRow(revisions[0])).querySelector('[aria-label="Accept change"]').click();
      const accepted = await waitStatus('Change accepted.');
      const earlierVersion = await currentVersion();
      document.querySelector('#comments-tab').click();
      if (document.querySelector('#review-status').textContent || !document.querySelector('#review-next').hidden) throw new Error('Comments retained a stale success or irrelevant change navigation.');
      (await waitRow()).querySelector('.review-card').click(); await sleep(100);
      const input = document.querySelector('#reply-text');
      input.value = 'Confirmed at the north gate.'; input.dispatchEvent(new Event('input', { bubbles: true }));
      document.querySelector('#reply-form').requestSubmit();
      const reply = await waitStatus('Reply added.');
      const replyTime = document.querySelector('.review-replies time');
      if (!replyTime?.dateTime || getComputedStyle(document.querySelector('.review-replies')).listStyleType !== 'none') throw new Error('Reply metadata or conversation layout is incomplete.');
      const laterVersion = await currentVersion();
      const staleClean = await localEditor.confirm(earlierVersion);
      document.querySelector('#changes-tab').click();
      const last = revisions.find(item => item.id !== revisions[0].id && item.id !== revisions[1].id);
      (await waitRow(last)).querySelector('.review-card').click();
      (await waitRow(last)).querySelector('[aria-label="Reject change"]').click();
      const rejected = await waitStatus('Change rejected.');
      return { reply, accepted, rejected, laterReplyVersionChanged: earlierVersion !== laterVersion, staleSaveRefused: !staleClean };
    },
    async checkBlockedNetwork() {
      try { await fetch('https://network-probe.invalid/'); } catch {}
      await new Promise(resolve => setTimeout(resolve, 80));
      return violations;
    },
  };
}
send({ type: 'booted' });
