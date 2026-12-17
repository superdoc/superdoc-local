// Application-owned review UI. Document identity, selection and mutations stay
// on the pinned public v2 controllers. No document DOM/mark introspection.
const PAGE_SIZE = 50;
const idOf = item => item.id ?? item.commentId;
const targetOf = item => ({ id: idOf(item), ...(item.address?.story ? { story: item.address.story } : {}) });
const keyOf = item => JSON.stringify([idOf(item), item.address?.story ?? null]);
const textOf = item => item.listLabel || item.formattingDeltaSummary ||
  (item.deletedText && item.insertedText ? `${item.deletedText} → ${item.insertedText}` : item.insertedText || item.deletedText || item.text || item.excerpt || 'Review item');
const succeeded = result => result === true || result?.success === true || result?.ok === true;
const reviewDate = value => value && !Number.isNaN(new Date(value).getTime())
  ? new Date(value).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '';

export function mountReview(ui, layoutChanged, draftChanged = () => {}) {
  const $ = selector => document.querySelector(selector);
  const toggle = $('#review-toggle'), panel = $('#review'), list = $('#review-list');
  const status = $('#review-status'), done = $('#review-done'), composer = $('#reply-text');
  const form = $('#reply-form'), post = $('#reply-post'), cancel = $('#reply-cancel');
  const tabs = [...panel.querySelectorAll('[role="tab"]')];
  const previous = $('#review-previous'), next = $('#review-next');
  const pageBack = $('#review-page-back'), pageNext = $('#review-page-next');
  const paging = $('#review-paging');
  const start = $('#review-new'), pageLabel = $('#review-page-label');
  const drafts = new Map(), rows = new Map(), disposers = [];
  let threads, changes, tab = 'comments', page = 0, selected = null;
  let pending = false, disposed = false, scheduled = false, capture = null, composerKey = null;
  let activeComments = null, activeChange = null, selection = null;
  let focusAfterDecision = null;
  let feedbackKind = null;
  let navigationID = 0;
  const listen = (node, event, fn, options) => {
    node.addEventListener(event, fn, options);
    disposers.push(() => node.removeEventListener(event, fn, options));
  };
  // Row listeners are owned by their row and collected when a page is evicted.
  const rowButton = (label, fn, className = '') => {
    const b = document.createElement('button'); b.type = 'button'; b.textContent = label; b.className = className;
    b.addEventListener('click', fn); return b;
  };
  const roots = () => (threads?.items ?? []).filter(t => !t.parentCommentId && !t.isInternal && !t.trackedChange);
  const items = () => tab === 'comments' ? roots() : changes?.items ?? [];
  const note = (message, kind = 'error') => { if (!disposed) { feedbackKind = kind; status.textContent = message; } };
  const clearCompletedFeedback = () => { if (feedbackKind === 'success') note('', null); };
  const publishDrafts = () => draftChanged([...drafts.values()].some(value => value.trim().length > 0));
  function saveDraft() {
    if (composerKey !== null) {
      if (composer.value) drafts.set(composerKey, composer.value); else drafts.delete(composerKey);
      publishDrafts();
    }
  }
  function open(opened, focus = false) {
    panel.hidden = !opened;
    toggle.setAttribute('aria-expanded', String(opened));
    $('#workspace').classList.toggle('review-open', opened);
    layoutChanged();
    if (opened) render();
    if (focus) (opened ? done : toggle).focus({ preventScroll: true });
  }
  function chooseTab(value) {
    if (pending) return;
    clearCompletedFeedback();
    saveDraft(); tab = value; page = 0; selected = null; capture = null; render();
  }
  function select(item, kind = tab, reveal = false) {
    if (kind !== tab || keyOf(item) !== selected) clearCompletedFeedback();
    saveDraft(); capture = null; tab = kind; selected = keyOf(item);
    const index = items().findIndex(x => keyOf(x) === selected);
    if (index >= 0) page = Math.floor(index / PAGE_SIZE);
    open(true); render();
    if (reveal) void show(item, kind);
  }
  async function show(item, kind) {
    const requestID = ++navigationID;
    const handle = kind === 'comments' ? ui.comments : ui.trackChanges;
    const target = kind === 'comments' ? idOf(item) : targetOf(item);
    try {
      if (!handle.setActive(target)) throw new Error('This review item is no longer available.');
      const result = await handle.scrollTo(target);
      if (!disposed && requestID === navigationID && !succeeded(result)) note(result?.reason || 'Could not show this passage. Try again.');
    } catch { if (requestID === navigationID) note('Could not show this passage. It may have changed.'); }
  }
  async function mutate(operation, success, after) {
    if (pending || disposed) return false;
    pending = true; note('Working…', 'pending'); render();
    try {
      const result = await operation();
      if (disposed) return false;
      if (!succeeded(result)) { note(result?.failure?.message || result?.reason || 'This action is unavailable. Your edits are still open.'); return false; }
      after?.(); note(success, 'success'); return true;
    } catch { note('Could not complete this action. Your text is still available. Try again.'); return false; }
    finally { pending = false; if (!disposed) render(); }
  }
  async function decide(item, action) {
    if (pending) return;
    const oldItems = items(), index = oldItems.findIndex(t => keyOf(t) === keyOf(item));
    const neighbor = oldItems[index + 1] ?? oldItems[index - 1];
    await mutate(() => ui.trackChanges[action + 'Async'](targetOf(item)), action === 'accept' ? 'Change accepted.' : 'Change rejected.', () => {
      focusAfterDecision = neighbor ? keyOf(neighbor) : 'heading';
      if (neighbor) { selected = keyOf(neighbor); page = Math.floor(Math.max(0, index === oldItems.length - 1 ? index - 1 : index) / PAGE_SIZE); }
    });
  }
  function updateComposer() {
    const current = tab === 'comments' ? roots().find(t => keyOf(t) === selected) : null;
    const nextKey = capture ? 'new' : current ? idOf(current) : null;
    if (composerKey !== nextKey) {
      saveDraft(); composerKey = nextKey; composer.value = drafts.get(nextKey) ?? '';
    }
    form.hidden = nextKey === null;
    $('#reply-label').textContent = capture ? 'New comment' : 'Reply to thread';
    post.textContent = capture ? 'Add comment' : 'Reply';
    composer.disabled = pending;
    post.disabled = pending || !composer.value.trim(); cancel.disabled = pending;
  }
  function updateRow(entry, item) {
    const kind = tab, identity = keyOf(item);
    entry.item = item; entry.root.dataset.reviewKey = keyOf(item);
    const author = item.creatorName || item.author || 'Reviewer';
    const time = item.createdTime ?? item.date;
    const date = reviewDate(time);
    entry.meta.textContent = [author, date, item.status === 'resolved' ? 'Resolved' : ''].filter(Boolean).join(' · ');
    const summary = textOf(item).replace(/\s+/g, ' ').trim();
    entry.show.textContent = summary.length > 260 ? summary.slice(0, 260) + '…' : summary;
    entry.show.title = summary;
    entry.show.setAttribute('aria-label', 'Show in document: ' + summary);
    entry.root.classList.toggle('is-active', identity === selected);
    if (identity === selected) entry.show.setAttribute('aria-current', 'true'); else entry.show.removeAttribute('aria-current');
    for (const b of entry.root.querySelectorAll('button')) b.disabled = pending || (kind === 'changes' && ui.document.getSnapshot().mode === 'viewing');
    if (kind === 'comments') {
      entry.resolve.textContent = item.status === 'resolved' ? 'Reopen' : 'Resolve';
      const replies = (threads?.items ?? []).filter(t => t.parentCommentId && (t.rootCommentId === idOf(item) || t.parentCommentId === idOf(item)));
      const signature = JSON.stringify([identity === selected, replies.map(r => [idOf(r), r.text, r.creatorName, r.createdTime, r.date])]);
      if (signature !== entry.replySignature) {
        entry.replySignature = signature; entry.replies.replaceChildren();
        if (identity === selected) for (const reply of replies) {
          const li = document.createElement('li'), meta = document.createElement('div'), name = document.createElement('strong'), body = document.createElement('p');
          meta.className = 'review-meta';
          name.textContent = reply.creatorName || 'Reviewer'; body.textContent = reply.text || '';
          meta.append(name);
          const created = reply.createdTime ?? reply.date, label = reviewDate(created);
          if (label) {
            const time = document.createElement('time');
            time.dateTime = new Date(created).toISOString(); time.textContent = ' · ' + label;
            meta.append(time);
          }
          li.append(meta, body); entry.replies.append(li);
        }
      }
    }
  }
  function makeRow(item) {
    const root = document.createElement('article'), meta = document.createElement('div');
    root.className = 'review-item'; meta.className = 'review-meta';
    const entry = { root, meta, item };
    const showButton = rowButton('', () => select(entry.item, tab, true), 'review-card');
    const actions = document.createElement('div'); actions.className = 'revision-actions';
    entry.show = showButton;
    root.append(meta, showButton, actions);
    if (tab === 'changes') {
      for (const action of ['accept', 'reject']) {
        const b = rowButton(action === 'accept' ? 'Accept' : 'Reject', () => void decide(entry.item, action));
        b.setAttribute('aria-label', `${action === 'accept' ? 'Accept' : 'Reject'} change`);
        actions.append(b);
      }
    } else {
      entry.resolve = rowButton('Resolve', () => void mutate(() => entry.item.status === 'resolved' ? ui.comments.reopen(idOf(entry.item)) : ui.comments.resolve(idOf(entry.item)), entry.item.status === 'resolved' ? 'Thread reopened.' : 'Thread resolved.'));
      actions.append(entry.resolve);
      entry.replies = document.createElement('ol'); entry.replies.className = 'review-replies'; root.append(entry.replies);
    }
    return entry;
  }
  function render() {
    if (disposed) return;
    panel.setAttribute('aria-busy', String(pending));
    for (const t of tabs) {
      const active = t.dataset.reviewTab === tab;
      t.disabled = pending;
      t.setAttribute('aria-selected', String(active)); t.tabIndex = active ? 0 : -1;
      const snapshot = t.dataset.reviewTab === 'comments' ? threads : changes;
      const count = t.dataset.reviewTab === 'comments' ? roots().length : snapshot?.total ?? 0;
      t.textContent = (t.dataset.reviewTab === 'comments' ? 'Comments' : 'Changes') + (snapshot?.listStatus === 'ready' ? ` (${count})` : ' (…)');
    }
    $('#review-content').setAttribute('aria-labelledby', tab === 'comments' ? 'comments-tab' : 'changes-tab');
    const data = items(), snapshot = tab === 'comments' ? threads : changes;
    const pages = Math.max(1, Math.ceil(data.length / PAGE_SIZE)); page = Math.max(0, Math.min(page, pages - 1));
    const wanted = data.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE), keep = new Set(wanted.map(t => tab + keyOf(t)));
    for (const [key, row] of rows) if (!keep.has(key)) { row.root.remove(); rows.delete(key); }
    let cursor = list.firstElementChild;
    for (const item of wanted) {
      const key = tab + keyOf(item), row = rows.get(key) ?? makeRow(item); rows.set(key, row); updateRow(row, item);
      if (row.root !== cursor) list.insertBefore(row.root, cursor); else cursor = cursor.nextElementSibling;
    }
    const phase = snapshot?.listStatus;
    $('#review-loading').textContent = phase === 'error' ? 'Could not load review items. Reopen this document to retry.' : phase !== 'ready' ? (data.length ? 'Updating review items…' : 'Loading review items…') : !data.length ? (tab === 'comments' ? 'No comments.' : 'No pending changes.') : '';
    const category = tab === 'comments' ? 'comments' : 'changes';
    const pagingHadFocus = paging.contains(document.activeElement);
    paging.hidden = pages <= 1;
    paging.setAttribute('aria-label', tab === 'comments' ? 'Comment list navigation' : 'Tracked change list navigation');
    pageBack.textContent = `Previous ${category}`;
    pageNext.textContent = `More ${category}`;
    pageLabel.textContent = data.length ? `${page * PAGE_SIZE + 1}–${Math.min((page + 1) * PAGE_SIZE, data.length)} of ${data.length}${phase === 'ready' ? '' : ' loaded'} ${category}` : '';
    pageBack.disabled = pending || page === 0; pageNext.disabled = pending || page === pages - 1;
    if (paging.hidden && pagingHadFocus && !panel.hidden) (list.querySelector('.review-card') ?? done).focus({ preventScroll: true });
    previous.disabled = next.disabled = pending || tab !== 'changes' || phase !== 'ready' || !data.length;
    previous.hidden = next.hidden = tab !== 'changes';
    start.disabled = pending || (!capture && (!selection || selection.empty));
    $('#review-selection-note').textContent = start.disabled && !pending ? 'Select document text to add a comment.' : '';
    updateComposer();
    if (focusAfterDecision && phase === 'ready') {
      const row = rows.get('changes' + focusAfterDecision);
      if (row || focusAfterDecision === 'heading') {
        (row?.show ?? done).focus({ preventScroll: true }); row?.root.scrollIntoView({ block: 'nearest' }); focusAfterDecision = null;
      }
    }
  }
  function schedule() { if (!scheduled && !disposed) { scheduled = true; queueMicrotask(() => { scheduled = false; render(); }); } }
  function observeActive(kind, snapshot) {
    const active = snapshot.activeId;
    const old = kind === 'comments' ? activeComments : activeChange;
    if (kind === 'comments') activeComments = active; else activeChange = active;
    if (active && active !== old && !pending && !capture && !panel.contains(document.activeElement)) {
      const item = (kind === 'comments' ? roots() : changes?.items ?? []).find(t => idOf(t) === active);
      if (item) select(item, kind);
    }
  }
  disposers.push(ui.comments.observe(snapshot => { threads = snapshot; observeActive('comments', snapshot); schedule(); }));
  disposers.push(ui.trackChanges.observe(snapshot => { changes = snapshot; observeActive('changes', snapshot); schedule(); }));
  disposers.push(ui.document.observe(schedule));
  disposers.push(ui.selection.observe(snapshot => { selection = snapshot; schedule(); }));
  // A repeat click on the same mark must reopen the panel even when activeId
  // did not change. Use controller hit testing/state, never document mark DOM.
  listen($('#document'), 'pointerup', event => {
    if (pending) return;
    const hit = ui.trackChanges.getAt({ x: event.clientX, y: event.clientY });
    if (hit) {
      const item = hit.item;
      if (item) select(item, 'changes');
    } else {
      const current = ui.comments.getSnapshot();
      const item = roots().find(t => current.activeIds.includes(idOf(t)));
      if (item) select(item, 'comments');
    }
  });
  listen(toggle, 'click', () => open(panel.hidden, true));
  listen(done, 'click', () => open(false, true));
  listen(panel, 'keydown', event => {
    if (event.key === 'Escape') { event.preventDefault(); open(false, true); }
    if (event.target.getAttribute('role') === 'tab' && ['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(event.key)) {
      event.preventDefault(); const value = event.key === 'Home' ? 'comments' : event.key === 'End' ? 'changes' : tab === 'comments' ? 'changes' : 'comments';
      chooseTab(value); tabs.find(t => t.dataset.reviewTab === value).focus();
    }
  });
  for (const t of tabs) listen(t, 'click', () => chooseTab(t.dataset.reviewTab));
  for (const [b, step] of [[pageBack, -1], [pageNext, 1]]) listen(b, 'click', () => { page += step; render(); list.scrollTop = 0; });
  for (const [b, method] of [[previous, 'navigatePrevious'], [next, 'navigateNext']]) listen(b, 'click', async () => {
    if (pending) return;
    try {
      const result = await ui.trackChanges[method]();
      if (disposed) return;
      if (!succeeded(result)) { note('Could not show another change.'); return; }
      const current = ui.trackChanges.getSnapshot().activeId;
      const item = changes?.items.find(t => idOf(t) === current); if (item) select(item, 'changes');
    } catch { note('Could not navigate. Try again.'); }
  });
  // Capture before the button moves focus away from document selection.
  const takeCapture = () => { capture = ui.selection.capture(); };
  listen(start, 'pointerdown', takeCapture);
  listen(start, 'click', () => {
    saveDraft(); capture ??= ui.selection.capture();
    if (!capture || capture.empty) { capture = null; note('Select text in the document first.'); return; }
    tab = 'comments'; selected = null; open(true); render(); composer.focus();
  });
  listen(composer, 'input', () => { saveDraft(); post.disabled = pending || !composer.value.trim(); });
  listen(cancel, 'click', () => { drafts.delete(composerKey); composer.value = ''; capture = null; publishDrafts(); render(); });
  listen(form, 'submit', async event => {
    event.preventDefault(); if (pending || !composer.value.trim()) return;
    const text = composer.value, draftKey = composerKey, captured = capture;
    const ok = await mutate(() => captured ? ui.comments.createFromCapture(captured, { text }) : ui.comments.reply(draftKey, { text }), captured ? 'Comment added.' : 'Reply added.', () => {
      drafts.delete(draftKey); composer.value = ''; capture = null; publishDrafts();
    });
    if (ok && !disposed) composer.focus({ preventScroll: true });
  });
  render();
  return {
    show() { open(true, true); },
    discardDrafts() { drafts.clear(); composer.value = ''; capture = null; publishDrafts(); render(); },
    dispose() { disposed = true; disposers.forEach(fn => fn()); drafts.clear(); rows.clear(); draftChanged(false); panel.hidden = true; toggle.setAttribute('aria-expanded', 'false'); $('#workspace').classList.remove('review-open'); list.replaceChildren(); },
  };
}
