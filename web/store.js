// Saves one encrypted record in the browser's own database on this device.
let opening;
const open = () => (opening ??= new Promise((resolve, reject) => {
  const request = indexedDB.open('ClassLedger', 1);
  request.onupgradeneeded = () => request.result.createObjectStore('vault');
  request.onsuccess = () => {
    // If the system closes the database, the next call opens it again.
    request.result.onclose = () => { opening = undefined; };
    resolve(request.result);
  };
  request.onerror = () => { opening = undefined; reject(request.error); };
}));

async function run(mode, work) {
  const database = await open();
  return new Promise((resolve, reject) => {
    let transaction;
    try { transaction = database.transaction('vault', mode, { durability: 'strict' }); } catch (error) { opening = undefined; reject(error); return; }
    const result = work(transaction.objectStore('vault'), transaction);
    // Resolved only once everything is safely written.
    transaction.oncomplete = () => resolve(result?.result);
    transaction.onabort = transaction.onerror = () => reject(transaction.conflict ?? transaction.error ?? new Error('aborted'));
  });
}

export const load = () => run('readonly', (store) => store.get('main'));
export const loadAttempts = async () => (await run('readonly', (store) => store.get('attempts'))) ?? { failures: 0, until: 0 };
export const saveAttempts = (attempts) => run('readwrite', (store) => store.put(attempts, 'attempts'));

export class Conflict extends Error {}
/** Writes `next` only if nobody else has saved since `revision`, so two open windows can't overwrite each other. */
export const save = (next, revision) => run('readwrite', (store, transaction) => {
  const current = store.get('main');
  current.onsuccess = () => {
    if ((current.result?.revision ?? 0) !== revision) { transaction.conflict = new Conflict(); transaction.abort(); return; }
    store.put({ ...next, revision: revision + 1 }, 'main');
  };
});
