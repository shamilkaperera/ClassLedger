// Rules and encryption. No page code here, so all of it can be tested on its own.

export class AppError extends Error {}
const fail = (message) => { throw new AppError(message); };

export const clean = (text) => String(text ?? '').trim().replace(/\s+/g, ' ');
export const fold = (text) => clean(text).normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
const same = (a, b) => clean(a).normalize('NFC').toLowerCase() === clean(b).normalize('NFC').toLowerCase();
const byName = (key) => (a, b) => a[key].localeCompare(b[key], undefined, { numeric: true, sensitivity: 'base' });
const newID = () => crypto.randomUUID().toUpperCase();

// ---------- Receipt codes ----------

// 32 characters, without 0, O, 1 and I. 256 divides evenly by 32, so none is favoured.
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const randomCode = () => Array.from(crypto.getRandomValues(new Uint8Array(8)), (b) => ALPHABET[b % 32]).join('');
export const isCode = (code) => typeof code === 'string' && /^[A-HJ-NP-Z2-9]{8}$/.test(code);
export const showCode = (code) => `${code.slice(0, 4)}-${code.slice(4)}`;
export const studentCode = (number) => `CL-${String(number).padStart(4, '0')}`;

// ---------- Records ----------

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
export const monthTitle = (time) => { const d = new Date(time); return `${MONTHS[d.getMonth()]} ${d.getFullYear()}`; };

export const emptyBook = (now = Date.now()) => ({
  batches: [], places: [], students: [], payments: [],
  periods: [{ id: newID(), name: monthTitle(now), startedAt: now }],
});

export const currentPeriod = (book) => book.periods.reduce((a, b) => (b.startedAt >= a.startedAt ? b : a));
export const periodsNewestFirst = (book) => [...book.periods].sort((a, b) => b.startedAt - a.startedAt);
export const batchesOf = (book) => [...book.batches].sort(byName('name'));
export const placesOf = (book, batchID) => book.places.filter((p) => p.batchID === batchID).sort(byName('name'));
export const studentsOf = (book) => [...book.students].sort(byName('fullName'));
export const nameOf = (list, id) => list.find((item) => item.id === id)?.name ?? '';
export const classOf = (book, student) => `${nameOf(book.batches, student.batchID)}, ${nameOf(book.places, student.placeID)}`;
export const receiptsIn = (book, periodID) => book.payments.filter((p) => p.periodID === periodID && !p.undoneAt).sort((a, b) => b.paidAt - a.paidAt);
export const paidMap = (book, periodID) => new Map(receiptsIn(book, periodID).map((p) => [p.studentID, p]));

/** Students added after a period had ended did not owe anything in it. */
export function studentsIn(book, period) {
  const later = book.periods.filter((p) => p.startedAt > period.startedAt).map((p) => p.startedAt);
  const end = later.length ? Math.min(...later) : Infinity;
  return studentsOf(book).filter((s) => s.createdAt < end);
}

export function matches(student, query) {
  const text = fold(query);
  if (!text) return true;
  if (text.split(' ').every((word) => fold(student.fullName).includes(word))) return true;
  if (studentCode(student.number).toLowerCase().includes(text)) return true;
  if (!/^[\d+\-() .]+$/.test(text)) return false;
  const digits = text.replace(/\D/g, '').replace(/^0/, '');
  return digits.length >= 3 && student.phone.replace(/\D/g, '').includes(digits);
}

export const shareText = (payment) =>
  `Payment received\n${payment.studentName}\n${payment.periodName}\nReceipt code: ${showCode(payment.code)}`;

// Each rule below checks everything first and then changes the book it is given. The page gives it
// a copy, and keeps that copy only once it has been saved.

export function saveBatch(book, { id, name, places }, now = Date.now()) {
  name = clean(name) || fail('Enter a batch name.');
  if (book.batches.some((b) => b.id !== id && same(b.name, name))) fail('There is already a batch with this name.');
  const wanted = places.map((p) => ({ id: p.id, name: clean(p.name) })).filter((p) => p.name);
  if (!wanted.length) fail('Add at least one class place.');
  if (wanted.some((p, i) => wanted.some((q, j) => j < i && same(p.name, q.name)))) fail('Each class place in a batch needs a different name.');

  for (const place of book.places.filter((p) => p.batchID === id && !wanted.some((w) => w.id === p.id))) {
    if (book.students.some((s) => s.placeID === place.id)) fail(`${place.name} still has students. Move or delete them first.`);
  }
  let batch = book.batches.find((b) => b.id === id);
  if (!batch) book.batches.push(batch = { id: newID(), name, createdAt: now });
  batch.name = name;
  const old = book.places.filter((p) => p.batchID === batch.id);
  book.places = book.places.filter((p) => p.batchID !== batch.id).concat(wanted.map((w) => ({
    id: old.find((p) => p.id === w.id)?.id ?? newID(), batchID: batch.id, name: w.name,
    createdAt: old.find((p) => p.id === w.id)?.createdAt ?? now,
  })));
  return batch;
}

export function deleteBatch(book, id) {
  const count = book.students.filter((s) => s.batchID === id).length;
  if (count) fail(`This batch still has ${count} ${count === 1 ? 'student' : 'students'}. Move or delete them first.`);
  book.batches = book.batches.filter((b) => b.id !== id);
  book.places = book.places.filter((p) => p.batchID !== id);
}

export function saveStudent(book, { id, fullName, phone, batchID, placeID }, now = Date.now()) {
  fullName = clean(fullName) || fail('Enter a student name.');
  phone = clean(phone);
  const digits = phone.replace(/\D/g, '').length;
  if (phone && (!/^[\d+\-() .]+$/.test(phone) || digits < 7 || digits > 15)) fail('Enter a phone number with 7 to 15 digits, or leave it empty.');
  if (!book.places.some((p) => p.id === placeID && p.batchID === batchID)) fail('Choose a batch and a class place.');
  let student = book.students.find((s) => s.id === id);
  if (!student) {
    // Receipts are included so a deleted student's ID is not given to someone else.
    const used = [0, ...book.students.map((s) => s.number), ...book.payments.map((p) => p.studentNumber)];
    book.students.push(student = { id: newID(), number: Math.max(...used) + 1, createdAt: now });
  }
  return Object.assign(student, { fullName, phone, batchID, placeID });
}

export function deleteStudent(book, id) { book.students = book.students.filter((s) => s.id !== id); }

export function markPaid(book, studentID, periodID, now = Date.now(), makeCode = randomCode) {
  const student = book.students.find((s) => s.id === studentID) ?? fail('This student could not be found.');
  const period = book.periods.find((p) => p.id === periodID) ?? fail('This payment period could not be found.');
  if (book.payments.some((p) => p.studentID === studentID && p.periodID === periodID && !p.undoneAt)) {
    fail('This student is already marked as paid for this period.');
  }
  // Undone payments count too: a code is never used twice.
  const used = new Set(book.payments.map((p) => p.code));
  let code = makeCode();
  for (let tries = 1; used.has(code); tries += 1) {
    if (tries >= 50) fail('A receipt code could not be created. Nothing was saved. Try again.');
    code = makeCode();
  }
  const payment = {
    id: newID(), code, studentID, studentNumber: student.number, studentName: student.fullName,
    classText: classOf(book, student), periodID, periodName: period.name, paidAt: now,
  };
  book.payments.push(payment);
  return payment;
}

export function undoPayment(book, id, now = Date.now()) {
  const payment = book.payments.find((p) => p.id === id);
  if (!payment || payment.undoneAt) fail('This payment has already been undone.');
  payment.undoneAt = now;
}

export function suggestPeriodName(book, now = Date.now()) {
  const date = new Date(now);
  for (let offset = 0; offset < 120; offset += 1) {
    const title = monthTitle(new Date(date.getFullYear(), date.getMonth() + offset, 1));
    if (!book.periods.some((p) => same(p.name, title))) return title;
  }
  return '';
}

export function startPeriod(book, name, now = Date.now()) {
  name = clean(name) || fail('Enter a period name.');
  if (book.periods.some((p) => same(p.name, name))) fail('There is already a payment period with this name.');
  // Always the newest, even if the phone's clock was set back.
  const startedAt = Math.max(now, currentPeriod(book).startedAt + 1);
  book.periods.push({ id: newID(), name, startedAt });
}

export function removePeriod(book, id) {
  if (book.periods.length < 2 || book.payments.some((p) => p.periodID === id)) fail("This period already has payments, so it can't be removed.");
  book.periods = book.periods.filter((p) => p.id !== id);
}

// ---------- PIN ----------

export function checkPIN(pin) {
  if (!/^\d{6}$/.test(pin)) fail('The PIN must be exactly six digits.');
  const steps = new Set([...pin].slice(1).map((d, i) => Number(d) - Number(pin[i])));
  if (steps.size === 1 && [0, 1, -1].includes([...steps][0])) fail('This PIN is too easy to guess. Avoid repeated or consecutive digits.');
}

/** Seconds to wait after this many wrong PINs in a row. */
export const waitAfter = (failures) => (failures < 5 ? 0 : [30, 60, 300, 900][failures - 5] ?? 3600);

// ---------- Encryption ----------

const PIN_ROUNDS = 600_000;
const utf8 = new TextEncoder();
const random = (length) => crypto.getRandomValues(new Uint8Array(length));
const aes = (bytes, uses) => crypto.subtle.importKey('raw', bytes, 'AES-GCM', false, uses);

async function stretch(secret, salt, iterations) {
  const base = await crypto.subtle.importKey('raw', utf8.encode(secret.normalize('NFC')), 'PBKDF2', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, base, 256));
}

async function seal(keyBytes, data) {
  const iv = random(12);
  return { iv, data: new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await aes(keyBytes, ['encrypt']), data)) };
}
const unseal = async (keyBytes, box) =>
  new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: box.iv }, await aes(keyBytes, ['decrypt']), box.data));

// Records are encrypted with a random key. That key is stored only in wrapped form, once under the
// PIN and, if it is turned on, once under Face ID. So the lock is real, not just a screen.
export const newVaultKey = () => random(32);
export async function wrapWithPIN(key, pin, iterations = PIN_ROUNDS) {
  const salt = random(16);
  return { salt, iterations, ...(await seal(await stretch(pin, salt, iterations), key)) };
}
export async function unwrapWithPIN(wrapped, pin) {
  try { return await unseal(await stretch(pin, wrapped.salt, wrapped.iterations), wrapped); } catch { return null; }
}
async function secretKey(secret) {
  const base = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt: new Uint8Array(32), info: utf8.encode('ClassLedger unlock') }, base, 256));
}
export const wrapWithSecret = async (key, secret) => seal(await secretKey(secret), key);
export async function unwrapWithSecret(wrapped, secret) {
  try { return await unseal(await secretKey(secret), wrapped); } catch { return null; }
}
export const sealBook = (key, book) => seal(key, utf8.encode(JSON.stringify(book)));
export const openBook = async (key, box) => JSON.parse(new TextDecoder().decode(await unseal(key, box)));

// ---------- Backup files ----------

// The same file format as the iPhone app, so a backup from either one opens in the other:
// "CLBK", version, PBKDF2 rounds (4 bytes), salt (16 bytes), then nonce, AES-256-GCM data and tag.
const HEADER = 25;
const APPLE_EPOCH = 978_307_200_000;
const toApple = (time) => (time - APPLE_EPOCH) / 1000;
const fromApple = (seconds) => Math.round(seconds * 1000 + APPLE_EPOCH);
const DATE_FIELDS = ['createdAt', 'startedAt', 'paidAt', 'undoneAt'];
const TABLES = ['batches', 'places', 'students', 'periods', 'payments'];
const mapDates = (record, convert) => Object.fromEntries(Object.entries(record)
  .filter(([, value]) => value !== null && value !== undefined)
  .map(([key, value]) => [key, DATE_FIELDS.includes(key) ? convert(value) : value]));

export async function makeBackup(book, password, now = Date.now(), iterations = PIN_ROUNDS) {
  if (password.length < 8) fail('Use a backup password of at least 8 characters.');
  const payload = { schema: 1, createdAt: toApple(now) };
  for (const table of TABLES) payload[table] = book[table].map((record) => mapDates(record, toApple));
  const header = new Uint8Array(HEADER);
  header.set(utf8.encode('CLBK'));
  header[4] = 1;
  new DataView(header.buffer).setUint32(5, iterations);
  header.set(random(16), 9);
  const iv = random(12);
  const key = await aes(await stretch(password, header.slice(9), iterations), ['encrypt']);
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: header }, key, utf8.encode(JSON.stringify(payload))));
  const file = new Uint8Array(HEADER + 12 + sealed.length);
  file.set(header);
  file.set(iv, HEADER);
  file.set(sealed, HEADER + 12);
  // Read it back before anyone relies on it.
  await openBackup(file, password);
  return file;
}

export async function openBackup(bytes, password) {
  const file = new Uint8Array(bytes);
  if (file.length <= HEADER + 28 || new TextDecoder().decode(file.slice(0, 4)) !== 'CLBK') fail('This file is not a ClassLedger backup.');
  if (file[4] !== 1) fail('This backup was made by a newer version of ClassLedger.');
  const iterations = new DataView(file.buffer).getUint32(5);
  const wrong = 'The backup could not be opened. Either the password is wrong or the file is damaged. Nothing was changed.';
  if (iterations < 1000 || iterations > 5_000_000) fail(wrong);
  let payload;
  try {
    const key = await aes(await stretch(password, file.slice(9, HEADER), iterations), ['decrypt']);
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: file.slice(HEADER, HEADER + 12), additionalData: file.slice(0, HEADER) }, key, file.slice(HEADER + 12));
    payload = JSON.parse(new TextDecoder().decode(plain));
  } catch { fail(wrong); }
  if (!(payload.schema <= 1)) fail('This backup was made by a newer version of ClassLedger.');
  const book = {};
  for (const table of TABLES) {
    if (!Array.isArray(payload[table])) fail('The backup failed its check, so nothing was changed.');
    book[table] = payload[table].map((record) => mapDates(record, fromApple));
  }
  validate(book);
  return { madeAt: fromApple(payload.createdAt), book };
}

/** Every record must be well formed and every link must point at something in the same file. */
export function validate(book) {
  const check = (ok, problem) => { if (!ok) fail(`The backup failed its check, so nothing was changed. ${problem}`); };
  const unique = (values) => new Set(values).size === values.length;
  const text = (...values) => values.every((v) => typeof v === 'string');
  const time = (...values) => values.every(Number.isFinite);
  const batchIDs = new Set(book.batches.map((b) => b.id));
  const placeBatch = new Map(book.places.map((p) => [p.id, p.batchID]));
  const periodIDs = new Set(book.periods.map((p) => p.id));
  for (const table of TABLES) check(unique(book[table].map((r) => r.id)) && book[table].every((r) => text(r.id)), 'It contains repeated records.');
  check(book.periods.length > 0 && book.periods.every((p) => text(p.name) && time(p.startedAt)), 'It has no valid payment period.');
  check(book.batches.every((b) => text(b.name) && time(b.createdAt)), 'A batch is incomplete.');
  check(book.places.every((p) => batchIDs.has(p.batchID) && text(p.name) && time(p.createdAt)), 'A class place has no batch.');
  check(book.students.every((s) => text(s.fullName, s.phone) && clean(s.fullName) && Number.isInteger(s.number) && time(s.createdAt)
    && placeBatch.has(s.placeID) && placeBatch.get(s.placeID) === s.batchID), 'A student record is incomplete.');
  check(unique(book.students.map((s) => s.number)), 'Two students share an ID.');
  check(book.payments.every((p) => periodIDs.has(p.periodID) && isCode(p.code) && text(p.studentID, p.studentName, p.classText, p.periodName)
    && Number.isInteger(p.studentNumber) && time(p.paidAt)), 'A payment record is invalid.');
  check(unique(book.payments.map((p) => p.code)), 'Two payments share a receipt code.');
  check(unique(book.payments.filter((p) => !p.undoneAt).map((p) => `${p.studentID} ${p.periodID}`)), 'A student is marked paid twice for one period.');
}
