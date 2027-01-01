import * as core from './core.js';
import * as store from './store.js';

const LOCK_AFTER_AWAY = 60_000;
const LOCK_AFTER_IDLE = 180_000;

const root = document.getElementById('app');
const cover = document.getElementById('cover');

let vault = null;     // The encrypted record, exactly as saved.
let key = null;       // Opens the record. In memory only while unlocked.
let book = null;      // The readable records. In memory only while unlocked.
let screen = { tab: 'students', studentID: null };
let filter = { batchID: '', placeID: '' };
let search = '';
let payments = { periodID: '', unpaid: false };
let lastTouch = Date.now();
let hiddenAt = 0;

// ---------- Small helpers ----------

/** Builds HTML. Every value is escaped unless it is itself built with `html`. */
class Safe { constructor(text) { this.text = text; } }
const escape = (value) => String(value).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const plain = (value) => (Array.isArray(value) ? value.map(plain).join('') : value instanceof Safe ? value.text : value === false || value == null ? '' : escape(value));
const html = (parts, ...values) => new Safe(parts.reduce((out, part, i) => out + plain(values[i - 1]) + part));
const put = (element, content) => { element.innerHTML = plain(content); };

const ICONS = {
  plus: '<path d="M12 5v14M5 12h14"/>', check: '<path d="m5 12.5 4.5 4.5L19 7.5"/>', right: '<path d="m9 5 7 7-7 7"/>', left: '<path d="m15 5-7 7 7 7"/>',
  down: '<path d="m5 9 7 7 7-7"/>', find: '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
  students: '<circle cx="9" cy="8" r="3.6"/><path d="M2.5 19.5c.5-4 3-6 6.5-6s6 2 6.5 6M16 4.800a3.5 3.5 0 0 1 0 6.600M18 14c2 .8 3.2 2.6 3.5 5.5"/>',
  batches: '<rect x="4" y="10" width="16" height="10" rx="2.5"/><path d="M6 6.500h12M8 3.500h8"/>',
  payments: '<circle cx="12" cy="12" r="9"/><path d="m8 12.5 2.8 2.800L16 9.5"/>',
  settings: '<path d="M4 7h9M19 7h1M4 17h1M11 17h9"/><circle cx="16" cy="7" r="2.8"/><circle cx="8" cy="17" r="2.8"/>',
  copy: '<rect x="8.5" y="8.5" width="11.5" height="12" rx="2.5"/><path d="M15.5 5.500A2.5 2.5 0 0 0 13 3.500H6.500A2.5 2.5 0 0 0 4 6v8a2.5 2.5 0 0 0 1.5 2.3"/>',
  share: '<path d="M12 15V3.500M8 7l4-3.800L16 7M8 10.500H6.500A1.5 1.5 0 0 0 5 12v7.500A1.5 1.5 0 0 0 6.5 21h11a1.5 1.5 0 0 0 1.5-1.500V12a1.5 1.5 0 0 0-1.5-1.500H16"/>',
  back: '<path d="M9 5h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H9l-6-7zM12 9.500l5 5M17 9.500l-5 5"/>', minus: '<circle cx="12" cy="12" r="9"/><path d="M8 12h8"/>',
  face: '<path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2M9 9.500v1M15 9.500v1M12 9.500v3.500h-.8M9 15.500c1.8 1.3 4.2 1.3 6 0"/>',
  add: '<rect x="4" y="4" width="16" height="16" rx="4"/><path d="M12 8.500v7M8.5 12h7"/>', more: '<circle cx="5.5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="18.5" cy="12" r="1"/>',
};
const icon = (name) => new Safe(`<svg viewBox="0 0 24 24" aria-hidden="true">${ICONS[name]}</svg>`);
const day = (time) => new Date(time).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
const count = (n, word) => `${n} ${word}${n === 1 ? '' : 's'}`;
const message = (error) => (error instanceof core.AppError ? error.message
  : error?.name === 'QuotaExceededError' ? 'The change could not be saved, so nothing was changed. Free some storage on this phone and try again.'
    : 'The change could not be saved, so nothing was changed. Close the app, open it again, and try once more.');

// ---------- Saving ----------

let queue = Promise.resolve();
/** Applies one change to a copy, saves it, and only then shows it. Changes run strictly one at a time. */
function change(work) {
  const job = queue.then(async () => {
    if (!key) throw new core.AppError('The app is locked. Enter your PIN and try again.');
    const next = structuredClone(book);
    const result = work(next);
    await persist({ ...vault, box: await core.sealBook(key, next) });
    if (key) book = next;
    return result;
  });
  queue = job.catch(() => {});
  return job;
}

async function persist(next) {
  const revision = vault?.revision ?? 0;
  try {
    await store.save(next, revision);
  } catch (error) {
    if (error instanceof store.Conflict) { location.reload(); }
    throw error;
  }
  vault = { ...next, revision: revision + 1 };
}

/** Runs something the person asked for and explains it plainly if it fails. */
async function attempt(work) {
  try { await work(); return true; } catch (error) { await ask({ title: "That didn't work", text: message(error), yes: 'OK', no: null }); return false; }
}

// ---------- Questions and sheets ----------

/** Resolves to true or the typed text; false if cancelled. */
function ask({ title, text, yes, no = 'Cancel', danger = false, value }) {
  const box = document.createElement('dialog');
  box.className = 'ask';
  put(box, html`<form method="dialog"><h2>${title}</h2><p>${text}</p>
    ${value !== undefined && html`<input class="input" name="value" value="${value}" aria-label="${title}" autocomplete="off" maxlength="60">`}
    <div class="buttons">${no && html`<button type="button" data-no>${no}</button>`}<button class="yes ${danger ? 'danger' : ''}" value="yes">${yes}</button></div></form>`);
  document.body.append(box);
  return new Promise((resolve) => {
    box.querySelector('[data-no]')?.addEventListener('click', () => box.close(''));
    box.addEventListener('close', () => {
      const typed = box.querySelector('input')?.value;
      box.remove();
      resolve(box.returnValue === 'yes' ? (value !== undefined ? typed : true) : false);
    });
    box.showModal();
  });
}

/** Opens a sheet. `build(sheet)` fills it and can be called again to redraw. */
function openSheet(build, { fit = false, onClose } = {}) {
  const element = document.createElement('dialog');
  element.className = `sheet ${fit ? 'fit' : ''}`;
  document.body.append(element);
  const sheet = { element, busy: false, close: () => element.close(), draw: () => build(sheet) };
  element.addEventListener('cancel', (event) => { if (sheet.busy) event.preventDefault(); });
  element.addEventListener('click', (event) => {
    if (event.target.closest('[data-close]') && !sheet.busy) sheet.close();
  });
  element.addEventListener('close', () => { element.remove(); onClose?.(); });
  sheet.draw();
  element.showModal();
  return sheet;
}
const sheetTop = (title, { close = 'Cancel', action } = {}) => html`<div class="top">
  <button class="pill" data-close>${close}</button><div class="title">${title}</div>
  ${action ? html`<button class="pill" form="form">${action}</button>` : html`<span class="pill">${close}</span>`}</div>`;
const on = (element, selector, work) => element.querySelectorAll(selector).forEach((item) => item.addEventListener('click', () => work(item.dataset, item)));
const onSubmit = (sheet, work) => sheet.element.querySelector('#form').addEventListener('submit', async (event) => {
  event.preventDefault();
  if (sheet.busy) return;
  sheet.busy = true;
  const done = await attempt(() => work(new FormData(event.target)));
  sheet.busy = false;
  if (done) { sheet.close(); draw(); }
});

// ---------- Screens ----------

const TABS = [['students', 'Students'], ['batches', 'Batches'], ['payments', 'Payments'], ['settings', 'Settings']];

function draw() {
  if (!book) return;
  const views = { students: screen.studentID ? drawStudent : drawStudents, batches: drawBatches, payments: drawPayments, settings: drawSettings };
  put(root, html`<main></main><nav aria-label="Sections">${TABS.map(([id, name]) =>
    html`<button data-tab="${id}" ${screen.tab === id && new Safe('aria-current="page"')}>${icon(id)}${name}</button>`)}</nav>`);
  on(root, '[data-tab]', ({ tab }) => go({ tab, studentID: null }));
  views[screen.tab](root.querySelector('main'));
}

function go(next) {
  const wasStudent = screen.studentID;
  screen = next;
  if (next.studentID && !wasStudent) history.pushState({ student: true }, '');
  else if (!next.studentID && wasStudent && history.state?.student) history.back();
  draw();
  scrollTo(0, 0);
}
addEventListener('popstate', () => {
  if (screen.studentID) { screen = { ...screen, studentID: null }; draw(); }
});

const emptyView = (name, title, text, button) => html`<div class="empty">${icon(name)}<h2>${title}</h2><p>${text}</p>
  ${button && html`<button class="main fit" data-new>${button}</button>`}</div>`;
const select = (label, value, options, all) => html`<label class="filter ${value ? 'on' : ''}"><select aria-label="${label}">
  <option value="">${all}</option>${options.map((o) => html`<option value="${o.id}" ${o.id === value && new Safe('selected')}>${o.name}</option>`)}</select>${icon('down')}</label>`;

function drawStudents(main) {
  if (!book.batches.some((b) => b.id === filter.batchID)) filter = { batchID: '', placeID: '' };
  if (!book.places.some((p) => p.id === filter.placeID)) filter.placeID = '';
  const hasBatches = book.batches.length > 0;
  put(main, html`<div class="top"><span></span><button class="round" data-new aria-label="Add student" ${!hasBatches && new Safe('disabled')}>${icon('plus')}</button></div>
    <h1>Students</h1>
    ${book.students.length > 0 && html`<label class="search">${icon('find')}<input type="search" placeholder="Search by name" aria-label="Search by name" value="${search}" autocomplete="off" enterkeyhint="search"></label>
      <div class="filters">${select('Batch', filter.batchID, core.batchesOf(book), 'All batches')}
      ${filter.batchID && select('Class place', filter.placeID, core.placesOf(book, filter.batchID), 'All places')}</div>`}
    <div id="list"></div>`);
  const list = main.querySelector('#list');
  drawStudentList(list);
  on(main, '.top [data-new]', () => studentForm());
  main.querySelector('.search input')?.addEventListener('input', (event) => { search = event.target.value; drawStudentList(list); });
  const [batch, place] = main.querySelectorAll('.filter select');
  batch?.addEventListener('change', () => { filter = { batchID: batch.value, placeID: '' }; draw(); });
  place?.addEventListener('change', () => { filter.placeID = place.value; draw(); });
}

function drawStudentList(list) {
  const period = core.currentPeriod(book);
  const paid = core.paidMap(book, period.id);
  const inClass = core.studentsOf(book).filter((s) => (!filter.batchID || s.batchID === filter.batchID) && (!filter.placeID || s.placeID === filter.placeID));
  const shown = inClass.filter((s) => core.matches(s, search));
  if (!book.batches.length) put(list, emptyView('batches', 'Create your first batch', 'Add a batch and its class places. Then you can add students.', 'New batch'));
  else if (!book.students.length) put(list, emptyView('students', 'No students yet', 'Add your first student to this list.', 'New student'));
  else if (!shown.length) put(list, emptyView('find', 'No students found', inClass.length ? 'Check the spelling, or clear the search.' : 'There are no students in this class.'));
  else {
    put(list, html`<h2 class="head">${period.name}, ${inClass.filter((s) => paid.has(s.id)).length} of ${inClass.length} paid</h2>
      <div class="card">${shown.map((s) => html`<div class="student">
        <button class="tick ${paid.has(s.id) ? 'on' : ''}" data-tick="${s.id}" aria-label="${paid.has(s.id) ? `Show receipt for ${s.fullName}` : `Mark ${s.fullName} as paid`}"><i>${paid.has(s.id) && icon('check')}</i></button>
        <button class="open" data-open="${s.id}"><span class="grow"><span class="strong">${s.fullName}</span><br><span class="small">${core.classOf(book, s)}</span></span>
        <span class="badge ${paid.has(s.id) ? 'on' : ''}">${paid.has(s.id) ? 'Paid' : 'Unpaid'}</span><span class="chev">${icon('right')}</span></button></div>`)}</div>`);
  }
  on(list, '[data-new]', () => (book.batches.length ? studentForm() : batchForm()));
  on(list, '[data-open]', ({ open }) => go({ tab: 'students', studentID: open }));
  on(list, '[data-tick]', ({ tick }) => tickStudent(tick, period.id));
}

/** One tap: saved first, then the receipt is shown. */
let ticking = false;
async function tickStudent(studentID, periodID) {
  if (ticking) return; // The second tap of a double tap.
  const existing = core.paidMap(book, periodID).get(studentID);
  if (existing) { receipt(existing.id); return; }
  ticking = true;
  await attempt(async () => {
    const payment = await change((next) => core.markPaid(next, studentID, periodID));
    draw();
    receipt(payment.id);
  });
  ticking = false;
}

function drawStudent(main) {
  const student = book.students.find((s) => s.id === screen.studentID);
  if (!student) { go({ tab: 'students', studentID: null }); return; }
  const receipts = book.payments.filter((p) => p.studentID === student.id && !p.undoneAt).sort((a, b) => b.paidAt - a.paidAt);
  const info = [['Name', student.fullName], ['Student ID', core.studentCode(student.number)], ['Phone', student.phone],
    ['Batch', core.nameOf(book.batches, student.batchID)], ['Class place', core.nameOf(book.places, student.placeID)]];
  put(main, html`<div class="top"><button class="round" data-back aria-label="Back to students">${icon('left')}</button>
    <div class="title">${student.fullName}</div><button class="pill" data-edit>Edit</button></div><br>
    <div class="card">${info.filter(([, value]) => value).map(([name, value]) => html`<div class="row"><span>${name}</span><span class="grow soft" dir="auto">${value}</span></div>`)}</div>
    <h2 class="head">Receipts</h2><div class="card">${receipts.length ? receipts.map((p) => receiptRow(p, p.periodName)) : html`<div class="row soft">No payments yet.</div>`}</div>`);
  main.querySelectorAll('.row .grow.soft').forEach((item) => { item.style.textAlign = 'right'; });
  on(main, '[data-back]', () => go({ tab: 'students', studentID: null }));
  on(main, '[data-edit]', () => studentForm(student));
  on(main, '[data-receipt]', (data) => receipt(data.receipt));
}

const receiptRow = (payment, title) => html`<button class="row" data-receipt="${payment.id}"><span class="grow"><span class="strong">${title}</span><br>
  <span class="small">${day(payment.paidAt)}</span></span><span class="mono small">${core.showCode(payment.code)}</span></button>`;

function drawBatches(main) {
  put(main, html`<div class="top"><span></span><button class="round" data-new aria-label="Add batch">${icon('plus')}</button></div><h1>Batches</h1>
    ${book.batches.length ? core.batchesOf(book).map((batch) => html`<div class="card">
      <button class="row" data-edit="${batch.id}" aria-label="Edit ${batch.name}"><h2 class="grow strong">${batch.name}</h2><span class="link">Edit</span></button>
      ${core.placesOf(book, batch.id).map((place) => html`<button class="row" data-place="${place.id}" data-batch="${batch.id}"><span class="grow">${place.name}</span>
        <span class="small">${count(book.students.filter((s) => s.placeID === place.id).length, 'student')}</span><span class="chev">${icon('right')}</span></button>`)}</div>`)
    : emptyView('batches', 'No batches yet', 'For example, 2027 Theory with the places Panala, Kuliyapitiya and Narammala.', 'New batch')}`);
  on(main, '[data-new]', () => batchForm());
  on(main, '[data-edit]', ({ edit }) => batchForm(book.batches.find((b) => b.id === edit)));
  on(main, '[data-place]', ({ place, batch }) => { filter = { batchID: batch, placeID: place }; search = ''; go({ tab: 'students', studentID: null }); });
}

function drawPayments(main) {
  const periods = core.periodsNewestFirst(book);
  const period = periods.find((p) => p.id === payments.periodID) ?? periods[0];
  const paid = core.paidMap(book, period.id);
  const receipts = core.receiptsIn(book, period.id);
  const unpaid = core.studentsIn(book, period).filter((s) => !paid.has(s.id));
  const canRemove = periods.length > 1 && period === periods[0] && !book.payments.some((p) => p.periodID === period.id);
  put(main, html`<div class="top"></div><h1>Payments</h1>
    <div class="card"><label class="row"><span>Period</span>${periods.length > 1
      ? html`<select id="period">${periods.map((p) => html`<option value="${p.id}" ${p === period && new Safe('selected')}>${p.name}</option>`)}</select>`
      : html`<span class="grow soft" id="only">${period.name}</span>`}</label>
      <div class="figures"><div><span class="soft">Paid</span><b class="good">${receipts.length}</b></div><div><span class="soft">Unpaid</span><b class="danger">${unpaid.length}</b></div></div></div>
    <div class="card"><button class="row link" data-start>Start new period</button>
      ${canRemove && html`<button class="row danger" data-remove>Remove ${period.name}</button>`}</div>
    <div class="switch"><button data-show="" aria-pressed="${String(!payments.unpaid)}">Paid</button><button data-show="1" aria-pressed="${String(payments.unpaid)}">Unpaid</button></div>
    <div class="card">${payments.unpaid
      ? (unpaid.length ? unpaid.map((s) => html`<button class="student" data-tick="${s.id}" aria-label="Mark ${s.fullName} as paid"><span class="tick"><i></i></span>
        <span class="grow"><span class="strong">${s.fullName}</span><br><span class="small">${core.classOf(book, s)}</span></span></button>`) : html`<div class="row soft">Nobody is unpaid.</div>`)
      : (receipts.length ? receipts.map((p) => receiptRow(p, p.studentName)) : html`<div class="row soft">No payments yet.</div>`)}</div>`);
  main.querySelector('#only')?.style.setProperty('text-align', 'right');
  main.querySelectorAll('button.student').forEach((item) => { item.style.width = '100%'; });
  main.querySelector('#period')?.addEventListener('change', (event) => { payments.periodID = event.target.value; draw(); });
  on(main, '[data-show]', ({ show }) => { payments.unpaid = Boolean(show); draw(); });
  on(main, '[data-tick]', ({ tick }) => tickStudent(tick, period.id));
  on(main, '[data-receipt]', (data) => receipt(data.receipt));
  on(main, '[data-start]', async () => {
    const name = await ask({ title: 'Start a new payment period', text: 'Every student becomes unpaid for the new period. All earlier receipts are kept.', yes: 'Start', value: core.suggestPeriodName(book) });
    if (name === false) return;
    if (await attempt(() => change((next) => core.startPeriod(next, name)))) { payments.periodID = ''; draw(); }
  });
  on(main, '[data-remove]', async () => {
    if (!await ask({ title: `Remove ${period.name}?`, text: 'No payments were recorded in it. The app goes back to the period before.', yes: 'Remove', danger: true })) return;
    if (await attempt(() => change((next) => core.removePeriod(next, period.id)))) { payments.periodID = ''; draw(); }
  });
}

function drawSettings(main) {
  put(main, html`<div class="top"></div><h1>Settings</h1><h2 class="head">Security</h2>
    <div class="card"><div class="row" id="face" hidden><span class="grow">Unlock with Face ID</span><button class="toggle" role="switch" aria-checked="${String(Boolean(vault.face))}" aria-label="Unlock with Face ID"></button></div>
      <button class="row link" data-pin>Change PIN</button><button class="row link" data-lock>Lock now</button></div>
    <h2 class="head">Backup</h2><div class="card"><button class="row link" data-backup>Create backup</button><button class="row link" data-restore>Restore backup</button></div>
    <p class="note">Last backup: ${vault.backedUpAt ? day(vault.backedUpAt) : 'never'}. Your records are only on this phone. Deleting ClassLedger from the Home Screen, or clearing website data in Safari, deletes them. Make a backup every week and keep it somewhere else.</p>
    <input type="file" id="file" hidden>`);
  faceIsPossible().then((possible) => { const row = main.querySelector('#face'); if (row && (possible || vault.face)) row.hidden = false; });
  on(main, '.toggle', () => toggleFace());
  on(main, '[data-pin]', () => confirmPIN('Enter your current PIN', () => newPINSheet()));
  on(main, '[data-lock]', () => lock());
  on(main, '[data-backup]', () => backupSheet());
  const file = main.querySelector('#file');
  on(main, '[data-restore]', () => file.click());
  file.addEventListener('change', () => { if (file.files[0]) restoreSheet(file.files[0]); file.value = ''; });
}

// ---------- Forms ----------

function studentForm(student) {
  const only = core.batchesOf(book);
  const draft = student ? { ...student } : { fullName: '', phone: '', batchID: filter.batchID || (only.length === 1 ? only[0].id : ''), placeID: filter.placeID };
  const keep = (sheet) => { for (const name of ['fullName', 'phone']) draft[name] = sheet.element.querySelector(`[name=${name}]`).value; };
  openSheet((sheet) => {
    const places = core.placesOf(book, draft.batchID);
    if (!places.some((p) => p.id === draft.placeID)) draft.placeID = places.length === 1 ? places[0].id : '';
    const options = (list, value) => html`<option value="">Choose</option>${list.map((o) => html`<option value="${o.id}" ${o.id === value && new Safe('selected')}>${o.name}</option>`)}`;
    put(sheet.element, html`${sheetTop(student ? 'Edit student' : 'New student', { action: 'Save' })}<form id="form">
      <div class="card"><div class="row"><input class="input" name="fullName" value="${draft.fullName}" placeholder="Full name" aria-label="Full name" autocomplete="off" autocapitalize="words" maxlength="80"></div>
        <div class="row"><input class="input" name="phone" value="${draft.phone}" type="tel" placeholder="Phone number (optional)" aria-label="Phone number" autocomplete="off" maxlength="25"></div></div>
      <div class="card"><label class="row"><span>Batch</span><select name="batchID">${options(only, draft.batchID)}</select></label>
        ${draft.batchID && html`<label class="row"><span>Class place</span><select name="placeID">${options(places, draft.placeID)}</select></label>`}</div>
      ${student && html`<p class="note">To move the student, choose another batch or class place.</p><br><div class="card"><button type="button" class="row danger" data-delete>Delete student</button></div>`}</form>`);
    const [batch, place] = sheet.element.querySelectorAll('select');
    batch.addEventListener('change', () => { keep(sheet); draft.batchID = batch.value; sheet.draw(); });
    place?.addEventListener('change', () => { draft.placeID = place.value; });
    onSubmit(sheet, async () => { keep(sheet); await change((next) => core.saveStudent(next, draft)); });
    on(sheet.element, '[data-delete]', async () => {
      if (!await ask({ title: `Delete ${student.fullName}?`, text: "This can't be undone. Past receipts are kept under Payments.", yes: 'Delete', danger: true })) return;
      if (await attempt(() => change((next) => core.deleteStudent(next, student.id)))) { sheet.close(); go({ tab: 'students', studentID: null }); }
    });
  });
}

function batchForm(batch) {
  let name = batch?.name ?? '';
  let places = batch ? core.placesOf(book, batch.id).map((p) => ({ id: p.id, name: p.name })) : [{ name: '' }];
  const keep = (sheet) => { name = sheet.element.querySelector('[name=name]').value; sheet.element.querySelectorAll('[name=place]').forEach((input, i) => { places[i].name = input.value; }); };
  openSheet((sheet) => {
    put(sheet.element, html`${sheetTop(batch ? 'Edit batch' : 'New batch', { action: 'Save' })}<form id="form">
      <div class="card"><div class="row"><input class="input" name="name" value="${name}" placeholder="Batch name" aria-label="Batch name" autocomplete="off" autocapitalize="words" maxlength="60"></div></div>
      <h2 class="head">Class places</h2><div class="card">${places.map((place, i) => html`<div class="row"><input class="input" name="place" value="${place.name}" placeholder="Place name" aria-label="Place name ${i + 1}" autocomplete="off" autocapitalize="words" maxlength="60">
        ${places.length > 1 && html`<button type="button" class="danger" data-minus="${i}" aria-label="Remove ${place.name || 'place'}">${icon('minus')}</button>`}</div>`)}
        <button type="button" class="row link" data-plus>Add place</button></div>
      ${batch && html`<br><div class="card"><button type="button" class="row danger" data-delete>Delete batch</button></div>`}</form>`);
    sheet.element.querySelectorAll('[data-minus]').forEach((item) => { item.style.fontSize = '24px'; });
    on(sheet.element, '[data-plus]', () => { keep(sheet); places.push({ name: '' }); sheet.draw(); [...sheet.element.querySelectorAll('[name=place]')].at(-1).focus(); });
    on(sheet.element, '[data-minus]', ({ minus }) => { keep(sheet); places.splice(Number(minus), 1); sheet.draw(); });
    onSubmit(sheet, async () => { keep(sheet); await change((next) => core.saveBatch(next, { id: batch?.id, name, places })); });
    on(sheet.element, '[data-delete]', async () => {
      if (!await ask({ title: `Delete ${batch.name}?`, text: 'A batch can be deleted only when it has no students.', yes: 'Delete', danger: true })) return;
      if (await attempt(() => change((next) => core.deleteBatch(next, batch.id)))) { sheet.close(); draw(); }
    });
  });
}

function receipt(id) {
  const payment = book.payments.find((p) => p.id === id);
  const code = core.showCode(payment.code);
  const sheet = openSheet(({ element }) => put(element, html`${sheetTop('', { close: 'Done' })}<div class="receipt">
    <div class="big">${icon('check')}</div><h2>${payment.studentName}</h2><p class="soft">Paid for ${payment.periodName}</p>
    <div class="code"><span class="small">Receipt code</span><b class="mono">${code}</b><span class="small">${day(payment.paidAt)}</span></div>
    <div class="pair"><button class="main second" data-copy>${icon('copy')}<span>Copy</span></button><button class="main" data-share>${icon('share')}<span>Share</span></button></div>
    <button class="undo danger" data-undo>Marked by mistake? Undo</button></div>`), { fit: true });
  on(sheet.element, '[data-copy]', async (_, item) => {
    try { await navigator.clipboard.writeText(code); put(item, html`${icon('check')}<span>Copied</span>`); } catch { attempt(() => { throw new core.AppError(`The code could not be copied. Press and hold ${code} to copy it.`); }); }
  });
  on(sheet.element, '[data-share]', async () => {
    const text = core.shareText(payment);
    if (!navigator.share) { open(`https://wa.me/?text=${encodeURIComponent(text)}`, '_blank', 'noopener'); return; }
    try { await navigator.share({ text }); } catch (error) { if (error.name !== 'AbortError') attempt(() => { throw new core.AppError('Sharing did not open. Use Copy instead.'); }); }
  });
  on(sheet.element, '[data-undo]', async () => {
    if (!await ask({ title: `Mark ${payment.studentName} as unpaid?`, text: `Receipt code ${code} will no longer be valid.`, yes: 'Mark as unpaid', danger: true })) return;
    if (await attempt(() => change((next) => core.undoPayment(next, id)))) { sheet.close(); draw(); }
  });
}

// ---------- Backup ----------

const fileName = (time) => { const d = new Date(time - new Date(time).getTimezoneOffset() * 60_000).toISOString(); return `ClassLedger ${d.slice(0, 10)} ${d.slice(11, 19).replaceAll(':', '')}.classledger`; };

function backupSheet() {
  let file = null;
  openSheet((sheet) => {
    put(sheet.element, file ? html`${sheetTop('Create backup', { close: 'Done' })}<div class="card"><div class="row good">${icon('check')}<span>Backup created and checked</span></div></div><br>
        <button class="main" data-save>${icon('share')}<span>Save the file</span></button><p class="note">Choose Save to Files, or send it to yourself. The backup is not kept until you save it.</p>`
      : html`${sheetTop('Create backup')}<form id="form"><div class="card"><div class="row"><input class="input" name="a" type="password" placeholder="Password, 8 characters or more" aria-label="Backup password" autocomplete="new-password"></div>
        <div class="row"><input class="input" name="b" type="password" placeholder="Repeat the password" aria-label="Repeat the password" autocomplete="new-password"></div></div>
        <p class="note">You need this password to restore. Without it nobody can open the backup, including you.</p><br><button class="main">Create</button></form>`);
    sheet.element.querySelector('#form')?.addEventListener('submit', async (event) => {
      event.preventDefault();
      if (sheet.busy) return;
      const data = new FormData(event.target);
      sheet.busy = true;
      const button = sheet.element.querySelector('.main');
      button.disabled = true;
      button.textContent = 'Creating';
      await attempt(async () => {
        if (data.get('a') !== data.get('b')) throw new core.AppError("The passwords don't match.");
        const now = Date.now();
        file = new File([await core.makeBackup(book, data.get('a'), now)], fileName(now), { type: 'application/octet-stream' });
      });
      sheet.busy = false;
      if (file) sheet.draw(); else { button.disabled = false; button.textContent = 'Create'; }
    });
    on(sheet.element, '[data-save]', async () => {
      try {
        if (navigator.canShare?.({ files: [file] })) await navigator.share({ files: [file] });
        else {
          const link = Object.assign(document.createElement('a'), { href: URL.createObjectURL(file), download: file.name });
          link.click();
          setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
        }
      } catch (error) {
        if (error.name !== 'AbortError') attempt(() => { throw new core.AppError('The file could not be saved. Try again.'); });
        return;
      }
      await attempt(() => inQueue(() => persist({ ...vault, backedUpAt: Date.now() })));
      draw();
    });
  });
}
const inQueue = (work) => { const job = queue.then(work); queue = job.catch(() => {}); return job; };

function restoreSheet(source) {
  let found = null;
  openSheet((sheet) => {
    put(sheet.element, found ? html`${sheetTop('Restore backup')}<h2 class="head">In this backup</h2><div class="card">
        ${[['Made on', day(found.madeAt)], ['Students', found.book.students.length], ['Batches', found.book.batches.length], ['Payments', found.book.payments.filter((p) => !p.undoneAt).length]]
    .map(([name, value]) => html`<div class="row"><span class="grow">${name}</span><span class="soft">${value}</span></div>`)}</div>
        <p class="note">The file passed its check. Restoring replaces everything now in the app.</p><br><button class="main" data-go>Restore</button>`
      : html`${sheetTop('Restore backup')}<form id="form"><div class="card"><div class="row"><input class="input" name="a" type="password" placeholder="Backup password" aria-label="Backup password" autocomplete="off"></div></div>
        <p class="note">Nothing changes until you confirm on the next screen.</p><br><button class="main">Open backup</button></form>`);
    sheet.element.querySelector('#form')?.addEventListener('submit', async (event) => {
      event.preventDefault();
      if (sheet.busy) return;
      sheet.busy = true;
      const button = sheet.element.querySelector('.main');
      button.disabled = true;
      const password = new FormData(event.target).get('a');
      await attempt(async () => {
        if (source.size > 50_000_000) throw new core.AppError('This file is too large to be a ClassLedger backup.');
        found = await core.openBackup(await source.arrayBuffer(), password);
      });
      sheet.busy = false;
      if (found) sheet.draw(); else button.disabled = false;
    });
    on(sheet.element, '[data-go]', async () => {
      const now = `${count(book.students.length, 'student')} and ${count(book.payments.filter((p) => !p.undoneAt).length, 'payment')}`;
      if (!await ask({ title: 'Replace everything?', text: `${now} now in the app will be replaced by the backup. This can't be undone.`, yes: 'Replace', danger: true })) return;
      confirmPIN('Enter your PIN to restore', async () => {
        if (!await attempt(() => change((next) => { Object.assign(next, structuredClone(found.book)); }))) return;
        sheet.close();
        draw();
        ask({ title: 'Backup restored', text: 'Your records are back.', yes: 'OK', no: null });
      });
    });
  });
}

// ---------- PIN and locking ----------

/** Draws the keypad into `element`. `submit(pin)` returns text to show as a problem, or nothing. */
function pinPad(element, { title, text, submit, face }) {
  let pin = '';
  let problem = '';
  let busy = false;
  let waitUntil = 0;
  let timer;
  put(element, html`<div class="pin"><img class="mark" src="icon-180.png" alt=""><h1>${title}</h1><p role="status"></p><div class="dots">${Array.from({ length: 6 }, () => html`<i></i>`)}</div>
    <div class="keys">${[1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => html`<button data-key="${n}">${n}</button>`)}
    ${face ? html`<button class="plain link" data-face aria-label="Use Face ID">${icon('face')}</button>` : html`<span></span>`}<button data-key="0">0</button><button class="plain" data-key="back" aria-label="Delete">${icon('back')}</button></div></div>`);
  const status = element.querySelector('p');
  const show = () => {
    status.textContent = problem || text;
    status.className = problem ? 'danger' : '';
    element.querySelectorAll('.dots i').forEach((dot, i) => dot.classList.toggle('on', i < pin.length));
    element.querySelectorAll('.keys button:not([data-face])').forEach((item) => { item.disabled = busy || waitUntil > Date.now(); });
  };
  const wait = (until) => {
    clearInterval(timer);
    waitUntil = until;
    const step = () => {
      const left = Math.ceil((waitUntil - Date.now()) / 1000);
      problem = left > 0 ? `Too many wrong tries. Wait ${left >= 60 ? `${Math.floor(left / 60)} min ${left % 60} s` : `${left} s`}.` : '';
      if (left <= 0) clearInterval(timer);
      show();
    };
    timer = setInterval(step, 500);
    step();
  };
  const press = async (value) => {
    if (busy || waitUntil > Date.now()) return;
    if (value === 'back') pin = pin.slice(0, -1); else if (pin.length < 6) pin += value;
    show();
    if (pin.length < 6 || value === 'back') return;
    busy = true;
    show();
    const entered = pin;
    try { problem = (await submit(entered, { wait, retitle: (next) => { text = next; } })) ?? ''; } catch (error) { problem = message(error); }
    pin = '';
    busy = false;
    if (waitUntil > Date.now()) wait(waitUntil); else show();
  };
  const typed = (event) => {
    if (!element.isConnected || !element.querySelector('.pin')) { removeEventListener('keydown', typed); return; }
    if (/^\d$/.test(event.key)) press(event.key); else if (event.key === 'Backspace') press('back');
  };
  addEventListener('keydown', typed);
  on(element, '[data-key]', (data) => press(data.key));
  on(element, '[data-face]', () => face());
  show();
  return { wait };
}

/** Returns the vault key if the PIN is right. Counts wrong tries, including across restarts. */
async function tryPIN(pin, { wait }) {
  const attempts = await store.loadAttempts();
  if (attempts.until > Date.now()) { wait(attempts.until); return null; }
  // Counted before checking, so closing the app mid-check doesn't give a free guess.
  const failures = attempts.failures + 1;
  const until = Date.now() + core.waitAfter(failures) * 1000;
  await store.saveAttempts({ failures, until: core.waitAfter(failures) ? until : 0 });
  const opened = await core.unwrapWithPIN(vault.pin, pin);
  if (opened) { await store.saveAttempts({ failures: 0, until: 0 }); return opened; }
  if (core.waitAfter(failures)) wait(until);
  return null;
}

async function unlockWith(opened) {
  book = await core.openBook(opened, vault.box);
  key = opened;
  lastTouch = Date.now();
  draw();
}

function showLock({ tryFace = true } = {}) {
  root.replaceChildren();
  const useFace = async () => { const opened = await faceKey(); if (opened && !key) await attempt(() => unlockWith(opened)); };
  const pad = pinPad(root, {
    title: 'ClassLedger', text: 'Enter your PIN', face: vault.face && useFace,
    submit: async (pin, tools) => {
      const opened = await tryPIN(pin, tools);
      if (!opened) return 'Wrong PIN. Try again.';
      await unlockWith(opened);
      return '';
    },
  });
  store.loadAttempts().then(({ until }) => { if (until > Date.now() && !key) pad.wait(until); });
  if (vault.face && tryFace && document.visibilityState === 'visible') useFace();
}

function lock() {
  if (!key) return;
  key = null;
  book = null;
  document.querySelectorAll('dialog').forEach((item) => { item.close(''); item.remove(); });
  if (history.state?.student) history.back();
  screen = { tab: 'students', studentID: null };
  search = '';
  showLock({ tryFace: false });
}

function confirmPIN(text, then) {
  const sheet = openSheet(({ element }) => {
    put(element, html`${sheetTop('')}<div></div>`);
    pinPad(element.lastElementChild, { title: "Confirm it's you", text, submit: async (pin, tools) => {
      if (!await tryPIN(pin, tools)) return 'Wrong PIN. Try again.';
      sheet.close();
      then();
      return '';
    } });
  });
}

/** Asks for a new PIN twice. */
function newPIN(element, title, text, done) {
  let first = '';
  pinPad(element, { title, text, submit: async (pin, { retitle }) => {
    if (!first) {
      core.checkPIN(pin);
      first = pin;
      retitle('Enter the same PIN again to confirm it.');
      return '';
    }
    const matched = first === pin;
    first = '';
    retitle(text);
    if (!matched) return "The PINs didn't match. Start again.";
    await done(pin);
    return '';
  } });
}

function newPINSheet() {
  const sheet = openSheet(({ element }) => {
    put(element, html`${sheetTop('')}<div></div>`);
    newPIN(element.lastElementChild, 'New PIN', "Choose six digits. It can't be recovered, so keep it somewhere safe.", async (pin) => {
      const wrapped = await core.wrapWithPIN(key, pin);
      await inQueue(() => persist({ ...vault, pin: wrapped }));
      sheet.close();
      ask({ title: 'PIN changed', text: 'Use the new PIN from now on.', yes: 'OK', no: null });
    });
  });
}

function setup() {
  newPIN(root, 'Welcome to ClassLedger', "Choose a six-digit PIN. It can't be recovered, so keep it somewhere safe.", async (pin) => {
    const made = core.newVaultKey();
    const first = core.emptyBook();
    await persist({ version: 1, pin: await core.wrapWithPIN(made, pin), box: await core.sealBook(made, first) });
    navigator.storage?.persist?.();
    await unlockWith(made);
  });
}

// ---------- Face ID ----------

// Uses a passkey on this phone. The passkey gives back a secret only after Face ID succeeds, and that
// secret is what unwraps the records. Nothing is sent anywhere.
const faceIsPossible = async () => {
  try {
    if (!await window.PublicKeyCredential?.isUserVerifyingPlatformAuthenticatorAvailable()) return false;
    const can = await PublicKeyCredential.getClientCapabilities?.();
    return can ? can['extension:prf'] !== false : true;
  } catch { return false; }
};
const FACE_INPUT = new TextEncoder().encode('ClassLedger vault');

async function askFace(id) {
  const result = await navigator.credentials.get({ publicKey: {
    challenge: crypto.getRandomValues(new Uint8Array(32)), userVerification: 'required', timeout: 60_000,
    allowCredentials: [{ type: 'public-key', id, transports: ['internal'] }], extensions: { prf: { eval: { first: FACE_INPUT } } },
  } });
  const secret = result.getClientExtensionResults().prf?.results?.first;
  return secret ? new Uint8Array(secret) : null;
}

let askingFace = false;
async function faceKey() {
  if (askingFace || !vault.face) return null;
  askingFace = true;
  try {
    const secret = await askFace(vault.face.id);
    return secret && await core.unwrapWithSecret(vault.face, secret);
  } catch { return null; } finally { askingFace = false; }
}

async function toggleFace() {
  if (vault.face) {
    await attempt(() => inQueue(() => { const { face, ...rest } = vault; return persist(rest); }));
    draw();
    return;
  }
  try {
    const made = await navigator.credentials.create({ publicKey: {
      challenge: crypto.getRandomValues(new Uint8Array(32)), rp: { name: 'ClassLedger' },
      user: { id: crypto.getRandomValues(new Uint8Array(16)), name: 'ClassLedger', displayName: 'ClassLedger' },
      pubKeyCredParams: [{ type: 'public-key', alg: -7 }, { type: 'public-key', alg: -257 }], timeout: 60_000,
      authenticatorSelection: { authenticatorAttachment: 'platform', userVerification: 'required', residentKey: 'preferred' },
      extensions: { prf: { eval: { first: FACE_INPUT } } },
    } });
    const id = new Uint8Array(made.rawId);
    const given = made.getClientExtensionResults().prf?.results?.first;
    const secret = given ? new Uint8Array(given) : await askFace(id);
    if (!secret) throw new core.AppError('This phone is too old to unlock ClassLedger with Face ID. Keep using your PIN.');
    const wrapped = await core.wrapWithSecret(key, secret);
    await inQueue(() => persist({ ...vault, face: { id, ...wrapped } }));
  } catch (error) {
    if (error instanceof core.AppError) await attempt(() => { throw error; });
    else await attempt(() => { throw new core.AppError('Face ID was not turned on.'); });
  }
  draw();
}

// ---------- Locking by itself ----------

document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'hidden') {
    hiddenAt = Date.now();
    // Hides the records in the app switcher. A dialog sits above everything else, so they are hidden too.
    if (key) { cover.hidden = false; document.querySelectorAll('dialog').forEach((item) => { item.style.visibility = 'hidden'; }); }
  } else {
    if (key && Date.now() - hiddenAt >= LOCK_AFTER_AWAY) lock();
    lastTouch = Date.now();
    cover.hidden = true;
    document.querySelectorAll('dialog').forEach((item) => { item.style.visibility = ''; });
  }
});
for (const name of ['pointerdown', 'keydown', 'scroll']) addEventListener(name, () => { lastTouch = Date.now(); }, { capture: true, passive: true });
setInterval(() => { if (key && document.visibilityState === 'visible' && Date.now() - lastTouch >= LOCK_AFTER_IDLE) lock(); }, 5_000);

// ---------- Start ----------

const isApple = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const isInstalled = navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;

/** On an iPhone the records must live in the Home Screen app: Safari clears ordinary websites after a week. */
function showInstall() {
  put(root, html`<div class="install"><header><img class="mark" src="icon-180.png" alt=""><h1>Install ClassLedger</h1><p>Free, and works without internet.</p></header>
    <ol class="card"><li><b class="n">1</b><span>Tap ${icon('share')} <strong>Share</strong> in Safari. If you don't see it, tap ${icon('more')} first.</span></li>
      <li><b class="n">2</b><span>Scroll down and tap ${icon('add')} <strong>Add to Home Screen</strong>.</span></li>
      <li><b class="n">3</b><span>Keep <strong>Open as Web App</strong> on if you see it, then tap <strong>Add</strong>.</span></li>
      <li><b class="n">4</b><span>Open <strong>ClassLedger</strong> from your Home Screen once while you have internet.</span></li></ol>
    <p class="note">If you opened this link inside WhatsApp or another app, open it in Safari first.</p></div>`);
}

async function start() {
  navigator.serviceWorker?.register('sw.js').catch(() => {});
  if (isApple && !isInstalled) { showInstall(); return; }
  try {
    vault = await store.load();
  } catch {
    put(root, html`<div class="empty">${icon('batches')}<h2>Records could not be opened</h2><p>Nothing was changed. Close the app, open it again, and turn off Private Browsing if it is on.</p></div>`);
    return;
  }
  if (vault) { navigator.storage?.persist?.(); showLock(); } else setup();
}
start();
