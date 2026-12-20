'use strict';

const {randomBytes, createHmac} = require('node:crypto');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore, FieldValue, Timestamp} = require('firebase-admin/firestore');
const {setTimeout: delay} = require('node:timers/promises');

const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const dbHost = process.env.FIRESTORE_EMULATOR_HOST;
if (authHost || dbHost) {
  if (authHost !== '127.0.0.1:9099' || dbHost !== '127.0.0.1:8180') {
    throw new Error('Use both local emulators together on ports 9099 and 8180.');
  }
}
initializeApp({projectId: 'house-expenses-app'});
const db = getFirestore();
const auth = getAuth();
const queue = db.collection('accountCleanup');
const blocks = db.collection('deletedSessions');
const hour = 3600000;

// Keep the same per-house alias across retries, including concurrent deliveries.
// Remove the seed after cleanup. Retire the old-session block separately.
async function detach(uid, block) {
  const profile = db.collection('users').doc(uid);
  return db.runTransaction(async tx => {
    const status = await tx.get(block);
    if (status.get('complete')) return null;
    const seed = status.get('seed') || randomBytes(32).toString('hex');
    const houseId = (await tx.get(profile)).get('houseId');
    if (houseId) {
      const house = db.collection('houses').doc(houseId);
      if ((await tx.get(house)).exists) {
        tx.update(house, {expenseMembers: FieldValue.arrayRemove(uid)});
      }
      tx.delete(house.collection('members').doc(uid));
      tx.delete(profile);
    }
    tx.set(block, {seed, complete: false});
    return seed;
  });
}

async function scrub(ref, uid, seed) {
  const house = ref.parent.parent;
  if (!house || house.parent.path !== 'houses') return;
  const alias = 'former:' + createHmac('sha256', seed)
    .update(house.id).digest('hex').slice(0, 32);
  await db.runTransaction(async tx => {
    const doc = await tx.get(ref);
    if (!doc.exists) return;
    const {payerId, participants} = doc.data();
    if (payerId !== uid && !participants.includes(uid)) return;
    if (payerId === uid && participants.every(id => id === uid)) {
      tx.delete(ref);
      return;
    }
    const patch = {};
    if (payerId === uid) {
      patch.payerId = alias;
      patch.description = 'مصروف ساكن سابق';
    }
    if (participants.includes(uid)) {
      // The first IDs get the indivisible units. Never re-sort after replacing.
      const ordered = [...participants];
      if (!ordered.some(id => id.startsWith('former:'))) ordered.sort();
      patch.participants = ordered.map(id => id === uid ? alias : id);
    }
    tx.update(ref, patch);
  });
}

async function processRequest(request) {
  const uid = request.id;
  // Never infer deletion from an expired token, disabled account, missing
  // profile, permission failure, or network error. Never delete Auth users.
  try {
    await auth.getUser(uid);
    // An interrupted or failed deletion leaves the profile intact. Do not
    // discard a newer attempt even if it arrives during this lookup.
    const age = request.readTime.toMillis() - request.get('requestedAt').toMillis();
    if (age > 24 * hour) {
      await request.ref.delete({lastUpdateTime: request.updateTime});
    } else {
      const backoff = age < 60000 ? 5000 : Math.min(age, hour);
      await request.ref.update({
        nextCheckAt: Timestamp.fromMillis(request.readTime.toMillis() + backoff),
      }, {lastUpdateTime: request.updateTime});
    }
    return;
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
  }
  const block = blocks.doc(uid);
  const seed = await detach(uid, block);
  if (seed) {
    // Include previous houses. Each successful update leaves its query, so
    // a retry after a timeout resumes with only outstanding documents.
    for (const [field, op] of [['payerId', '=='], ['participants', 'array-contains']]) {
      const query = db.collectionGroup('expenses').where(field, op, uid).limit(40);
      let cursor;
      for (;;) {
        const page = await (cursor ? query.startAfter(cursor) : query).get();
        if (page.empty) break;
        for (let i = 0; i < page.size; i += 8) {
          await Promise.all(page.docs.slice(i, i + 8)
            .map(doc => scrub(doc.ref, uid, seed)));
        }
        cursor = page.docs[page.size - 1];
      }
    }
    const batch = db.batch();
    batch.set(block, {
      complete: true,
      expiresAt: Timestamp.fromMillis(Date.now() + 2 * hour),
    });
    batch.delete(request.ref);
    await batch.commit();
  }
}

function report(error) {
  // SDK messages can include document paths or credentials.
  console.error('Cleanup incomplete:', error.code ?? 'unexpected error');
}

async function sweep() {
  let failed = false;
  const requests = await queue.where('nextCheckAt', '<=', Timestamp.now()).get();
  for (const request of requests.docs) {
    try {
      await processRequest(request);
    } catch (error) {
      failed = true;
      report(error);
    }
  }
  const expired = await blocks.where('expiresAt', '<=', Timestamp.now()).limit(200).get();
  if (!expired.empty) {
    const batch = db.batch();
    for (const doc of expired.docs) {
      if (doc.get('complete')) batch.delete(doc.ref, {lastUpdateTime: doc.updateTime});
    }
    await batch.commit();
  }
  return !failed;
}

async function main() {
  const mode = process.argv[2];
  if (!['--once', '--watch'].includes(mode)) throw new Error('Specify a run mode');
  if (!dbHost && (mode !== '--once' || !process.argv.includes('--production') ||
      process.env.GITHUB_ACTIONS !== 'true' || process.env.GITHUB_EVENT_NAME !== 'schedule')) {
    throw new Error('Production requires the scheduled GitHub workflow');
  }
  console.info('house-expenses-app cleanup', dbHost ? 'local' : 'production', mode);
  do {
    const ok = await sweep().catch(error => {
      report(error);
      return false;
    });
    if (mode === '--once') {
      if (!ok) process.exitCode = 1;
      return;
    }
    await delay(ok ? 2000 : 300000);
  } while (true);
}

main().catch(error => {
  console.error('Check the local emulators or weekly workflow configuration.');
  report(error);
  process.exitCode = 1;
});
