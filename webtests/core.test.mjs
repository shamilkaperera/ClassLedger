import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import * as c from '../web/core.js';

const t = (y, m, d) => new Date(y, m - 1, d, 12).getTime();
const jan = t(2027, 1, 10);
function setup() {
  const book = c.emptyBook(jan);
  const batch = c.saveBatch(book, { name: '2027 Theory', places: [{ name: 'Panala' }, { name: 'Kuliyapitiya' }] }, jan);
  const places = c.placesOf(book, batch.id);
  const add = (fullName, place = places[1], phone = '') => c.saveStudent(book, { fullName, phone, batchID: place.batchID, placeID: place.id }, jan);
  return { book, batch, places, add, period: c.currentPeriod(book) };
}
const throws = (work, text) => assert.throws(work, (e) => e instanceof c.AppError && e.message.includes(text));

test('batches and places', () => {
  const { book, batch, places, add } = setup();
  throws(() => c.saveBatch(book, { name: ' 2027 theory ', places: [{ name: 'A' }] }), 'already a batch');
  throws(() => c.saveBatch(book, { name: 'New', places: [{ name: ' ' }] }), 'at least one');
  throws(() => c.saveBatch(book, { name: 'New', places: [{ name: 'A' }, { name: 'a' }] }), 'different name');
  const student = add('Nimal', places[1]);
  throws(() => c.deleteBatch(book, batch.id), 'still has 1 student.');
  throws(() => c.saveBatch(book, { id: batch.id, name: 'X', places: [places[0]] }), 'Panala still has');
  c.saveBatch(book, { id: batch.id, name: 'Revision', places: [{ id: places[1].id, name: 'Panala Town' }, { name: 'Narammala' }] });
  assert.equal(c.classOf(book, student), 'Revision, Panala Town');
  c.deleteStudent(book, student.id);
  c.deleteBatch(book, batch.id);
  assert.equal(book.places.length + book.batches.length, 0);
});

test('students', () => {
  const { book, batch, places, add } = setup();
  throws(() => add(' '), 'student name');
  throws(() => add('A', places[0], '12x'), 'phone number');
  throws(() => c.saveStudent(book, { fullName: 'A', batchID: batch.id, placeID: '' }), 'Choose a batch');
  const a = add('Nimal  Perera', places[0], '+94 77 123 4567');
  assert.equal(a.fullName, 'Nimal Perera');
  assert.equal(c.studentCode(add('Kamal').number), 'CL-0002');
  for (const q of ['', 'nimal', 'PERERA nim', 'cl-0001', '0771234567', '077 123']) assert.ok(c.matches(a, q), q);
  for (const q of ['kamal', '0719999999', 'nimal silva']) assert.ok(!c.matches(a, q), q);
});

test('a student is paid once per period, and a code is never reused', () => {
  const { book, add, period } = setup();
  const s = add('Nimal');
  const codes = ['AAAABBBB', 'AAAABBBB', 'CCCCDDDD'];
  const first = c.markPaid(book, s.id, period.id, jan, () => codes.shift());
  throws(() => c.markPaid(book, s.id, period.id), 'already marked');
  c.undoPayment(book, first.id);
  throws(() => c.undoPayment(book, first.id), 'already been undone');
  assert.equal(c.markPaid(book, s.id, period.id, jan, () => codes.shift()).code, 'CCCCDDDD');
  assert.equal(book.payments.length, 2);
  const seen = new Set(Array.from({ length: 5000 }, c.randomCode));
  assert.equal(seen.size, 5000);
  assert.ok([...seen].every(c.isCode));
});

test('a new period resets status and keeps history', () => {
  const { book, add, period } = setup();
  const s = add('Nimal');
  c.markPaid(book, s.id, period.id, jan);
  assert.equal(c.suggestPeriodName(book, t(2027, 1, 31)), 'February 2027');
  c.startPeriod(book, 'February 2027', t(2027, 2, 1));
  const feb = c.currentPeriod(book);
  assert.equal(c.paidMap(book, feb.id).size, 0);
  assert.equal(c.paidMap(book, period.id).size, 1);
  c.saveStudent(book, { fullName: 'Late', phone: '', batchID: s.batchID, placeID: s.placeID }, t(2027, 2, 5));
  assert.equal(c.studentsIn(book, period).length, 1);
  assert.equal(c.studentsIn(book, feb).length, 2);
  throws(() => c.removePeriod(book, period.id), 'already has payments');
  c.removePeriod(book, feb.id);
  assert.equal(c.currentPeriod(book).id, period.id);
});

test('deleting a student keeps receipts and retires the ID', () => {
  const { book, add, period } = setup();
  const s = add('Nimal');
  c.markPaid(book, s.id, period.id);
  c.deleteStudent(book, s.id);
  assert.equal(c.receiptsIn(book, period.id)[0].studentName, 'Nimal');
  assert.equal(add('Kamal').number, 2);
});

test('PIN rules and wrapping', async () => {
  for (const pin of ['111111', '123456', '654321']) throws(() => c.checkPIN(pin), 'too easy');
  for (const pin of ['12345', '12a456', '']) throws(() => c.checkPIN(pin), 'exactly six');
  c.checkPIN('493817');
  assert.deepEqual([4, 5, 6, 7, 8, 9, 20].map(c.waitAfter), [0, 30, 60, 300, 900, 3600, 3600]);
  const key = c.newVaultKey();
  const wrapped = await c.wrapWithPIN(key, '493817', 1000);
  assert.deepEqual(await c.unwrapWithPIN(wrapped, '493817'), key);
  assert.equal(await c.unwrapWithPIN(wrapped, '493818'), null);
  const face = await c.wrapWithSecret(key, new Uint8Array(32).fill(7));
  assert.deepEqual(await c.unwrapWithSecret(face, new Uint8Array(32).fill(7)), key);
  assert.equal(await c.unwrapWithSecret(face, new Uint8Array(32).fill(8)), null);
  const box = await c.sealBook(key, { name: 'Nimal' });
  assert.ok(!Buffer.from(box.data).includes('Nimal'));
  assert.deepEqual(await c.openBook(key, box), { name: 'Nimal' });
});

test('backup', async () => {
  const { book, add, period } = setup();
  const s = add('නිමල් Perera');
  c.undoPayment(book, c.markPaid(book, s.id, period.id, jan).id, jan + 5);
  c.markPaid(book, s.id, period.id, jan + 10);
  await assert.rejects(c.makeBackup(book, 'short'), c.AppError);
  const file = await c.makeBackup(book, 'correct horse', jan, 1000);
  assert.ok(!Buffer.from(file).includes('Perera'));
  const opened = await c.openBackup(file, 'correct horse');
  assert.equal(opened.madeAt, jan);
  assert.deepEqual(opened.book, { batches: book.batches, places: book.places, students: book.students, periods: book.periods, payments: book.payments });
  await assert.rejects(c.openBackup(file, 'wrong horse'), /password is wrong/);
  await assert.rejects(c.openBackup(new Uint8Array(200), 'x'), /not a ClassLedger/);
  for (const i of [0, 4, 10, 30, 60, file.length - 1]) {
    const bad = file.slice(); bad[i] ^= 1;
    await assert.rejects(c.openBackup(bad, 'correct horse'), c.AppError, `byte ${i}`);
  }
  const twice = structuredClone(book);
  twice.payments.push({ ...twice.payments[1], id: 'x', code: 'ABCDEFGH' });
  throws(() => c.validate(twice), 'paid twice');
  throws(() => c.validate({ ...structuredClone(book), batches: [] }), 'no batch');
});

// Run with files exchanged with the iPhone app's own code.
test('files pass between the iPhone app and the web app', { skip: !process.env.SWAP }, async () => {
  const { book, add, period } = setup();
  c.markPaid(book, add('From web').id, period.id, jan);
  writeFileSync(`${process.env.SWAP}/web.classledger`, await c.makeBackup(book, 'correct horse', jan));
  const other = `${process.env.SWAP}/iphone.classledger`;
  if (existsSync(other)) {
    const opened = await c.openBackup(readFileSync(other), 'correct horse');
    assert.equal(opened.book.students[0].fullName, 'From iPhone');
    assert.ok(Math.abs(opened.madeAt - Date.now()) < 3_600_000);
  }
});
