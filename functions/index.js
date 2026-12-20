'use strict';

const {randomBytes, createHmac} = require('node:crypto');
const functions = require('firebase-functions/v1');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore, FieldValue, Timestamp} = require('firebase-admin/firestore');

initializeApp();
const db = getFirestore();

// Keep the same per-house alias across retries, including concurrent deliveries.
// Remove the seed after cleanup. TTL retires the old-session block.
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

exports.cleanDeletedAccount = functions.region('europe-west3')
  .runWith({failurePolicy: true, timeoutSeconds: 540})
  .auth.user().onDelete(async user => {
    if (process.env.FUNCTIONS_EMULATOR && !process.env.FIRESTORE_EMULATOR_HOST) {
      throw new Error('Local account cleanup requires the Firestore emulator');
    }
    const uid = user.uid;
    const block = db.collection('deletedSessions').doc(uid);
    const seed = await detach(uid, block);
    if (!seed) return;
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
    await block.set({
      complete: true,
      expiresAt: Timestamp.fromMillis(Date.now() + 2 * 60 * 60 * 1000),
    });
  });
