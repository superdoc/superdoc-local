import { SuperDoc } from 'superdoc';
import { unzipSync } from 'fflate';
import 'superdoc/style.css';
import './editor.css';
import { mountReview } from './review.js';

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

function applyLayout() {
  // The custom review surface always owns review. Never remount built-in bubbles.
  if (editor?.ui?.zoom?.getSnapshot().mode === 'fit-width') editor.ui.zoom.setMode('fit-width');
}
new ResizeObserver(() => {
  document.documentElement.style.setProperty('--tools-height', tools.offsetHeight + 'px');
}).observe(tools);

globalThis.localEditor = {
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
      editor = new SuperDoc({
        selector: '#document',
        document: new File([bytes], name, { type: mime }),
        documentMode: 'editing',
        ui: {
          comments: false,
          toolbar: {
            container: '#toolbar',
            responsiveTo: 'container',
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
        user: { name: 'Local reviewer' },
        async onReady() {
          try {
            await waitForPaint();
            documentHandle = editor.ui.document;
            applyLayout();
            editor.ui.zoom.setMode('fit-width');
            tools.hidden = false;
            reviewPanel = mountReview(editor.ui, applyLayout, present => send({ type: 'reviewDraft', present }));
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
      return { continuousScroll, scrollChecks: { comments: commentScrolling, changes: changeScrolling }, scrollScriptMs, stayed, opened: available, bubbles, stableComposer, draftRetained, composerReachable, contained, mounted,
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
      reviewPanel.show(); await sleep(100);
      document.querySelector('#review-list .review-card').click(); await sleep(50);
      const input = document.querySelector('#reply-text'); input.value = 'Keep this text after a refused reply';
      input.dispatchEvent(new Event('input', { bubbles: true }));
      const form = document.querySelector('#reply-form'); form.requestSubmit(); form.requestSubmit();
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
      const match = await editor.activeEditor.doc.query.match({ select: { type: 'text', pattern: 'Harbour trail restoration' }, require: 'exactlyOne' });
      const result = await editor.ui.selection.applyAndWait(match.items[0].target);
      if (!(result.ok ?? result.success)) throw new Error('Selection could not be applied.');
      reviewPanel.show(); await sleep(100);
      document.querySelector('#review-new').click();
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
