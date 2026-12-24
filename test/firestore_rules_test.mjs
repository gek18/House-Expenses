// Run with:
// firebase emulators:exec --config firebase.legacy.json --only firestore --project demo-house "node --test test/firestore_rules_test.mjs"
import assert from 'node:assert/strict';
import { before, test } from 'node:test';

const root = 'projects/demo-house/databases/(default)/documents';
const url = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/${root}`;
const CODE = 'ABCD2345';

// The emulator accepts unsigned tokens.
function headers(uid) {
  if (!uid) return {};
  const part = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  const claims = {
    email_verified: uid !== 'unverified',
    sub: uid, user_id: uid, iat: now, auth_time: uid === 'stale' ? now - 600 : now, exp: now + 3600,
    iss: 'https://securetoken.google.com/demo-house', aud: 'demo-house',
  };
  return { Authorization: `Bearer ${part({ alg: 'none', typ: 'JWT' })}.${part(claims)}.` };
}

const read = async (uid, path) => (await fetch(`${url}/${path}`, { headers: headers(uid) })).status;

async function commit(uid, ...writes) {
  const response = await fetch(`${url}:commit`, {
    method: 'POST',
    headers: { ...headers(uid), 'Content-Type': 'application/json' },
    body: JSON.stringify({ writes }),
  });
  return response.status;
}
const set = (path, data) => ({
  update: {
    name: `${root}/${path}`,
    fields: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, { stringValue: v }])),
  },
});
const remove = (path) => ({ delete: `${root}/${path}` });

const create = (uid, house, code) => [
  set(`houses/${house}`, { name: 'House', inviteCode: code, currency: 'TRY' }),
  set(`invites/${code}`, { houseId: house }),
  ...join(uid, house, code),
];
const join = (uid, house, code) => [
  set(`houses/${house}/members/${uid}`, { name: uid, inviteCode: code }),
  set(`users/${uid}`, { houseId: house }),
];

before(async () => assert.equal(await commit('ali', ...create('ali', 'h1', CODE)), 200));

test('unverified email cannot access invitations or join', async () => {
  assert.equal(await read('unverified', `invites/${CODE}`), 403);
  assert.equal(await commit('unverified', ...join('unverified', 'h1', CODE)), 403);
});

test('cleanup requests require recent authentication and cannot target others', async () => {
  const request = uid => ({
    ...set(`accountCleanup/${uid}`, {}),
    updateTransforms: ['requestedAt', 'nextCheckAt'].map(fieldPath => ({
      fieldPath, setToServerValue: 'REQUEST_TIME',
    })),
  });
  assert.equal(await commit('stale', request('stale')), 403);
  assert.equal(await commit('ali', request('unverified')), 403);
  assert.equal(await commit('unverified', request('unverified')), 200);
  assert.equal(await read('ali', 'accountCleanup/unverified'), 403);
  assert.equal(await commit('ali', remove('accountCleanup/unverified')), 403);
  assert.equal(await commit('ali', set('deletedSessions/ali', {})), 403);
});

test('a housemate joins with the code and then sees the house', async () => {
  assert.equal(await read('sami', 'houses/h1'), 403);
  assert.equal(await read('sami', `invites/${CODE}`), 200);
  assert.equal(await commit('sami', ...join('sami', 'h1', CODE)), 200);
  assert.equal(await read('sami', 'houses/h1'), 200);
  assert.equal(await read('sami', 'houses/h1/members'), 200);
  assert.equal(await read('sami', 'users/sami'), 200);
});

test('an outsider sees nothing', async () => {
  for (const path of ['houses', 'houses/h1', 'houses/h1/members', 'houses/h1/members/ali', 'users/ali', 'invites']) {
    assert.equal(await read('eve', path), 403, path);
    assert.equal(await read(null, path), 403, `${path} signed out`);
  }
  assert.equal(await read(null, `invites/${CODE}`), 403);
});

test('nobody joins without the right code', async () => {
  assert.equal(await commit('eve', ...join('eve', 'h1', 'WWWW2222')), 403);
  assert.equal(await commit('eve', set('users/eve', { houseId: 'h1' })), 403);
  // Making a new code for an existing house must not open it.
  assert.equal(
    await commit('eve', set('invites/WWWW2222', { houseId: 'h1' }), ...join('eve', 'h1', 'WWWW2222')), 403);
  assert.equal(await commit('eve', ...create('eve', 'h1', 'WWWW2222')), 403);
});

test('nobody acts for someone else', async () => {
  assert.equal(await commit('eve', ...join('victim', 'h1', CODE)), 403);
  assert.equal(await commit('eve', remove('houses/h1/members/ali')), 403);
  assert.equal(await commit('eve', remove('users/ali')), 403);
  assert.equal(await commit('eve', ...create('eve', 'h2', CODE)), 403);
});

test('leaving removes access', async () => {
  assert.equal(await commit('omar', ...join('omar', 'h1', CODE)), 200);
  assert.equal(await commit('omar', remove('houses/h1/members/omar'), remove('users/omar')), 200);
  assert.equal(await read('omar', 'houses/h1'), 403);
});

test('both membership records must be created and removed together', async () => {
  const writes = join('rita', 'h1', CODE);
  for (const write of writes) assert.equal(await commit('rita', write), 403);
  assert.equal(await commit('rita', ...writes), 200);
  for (const path of ['users/rita', 'houses/h1/members/rita']) {
    assert.equal(await commit('rita', remove(path)), 403);
  }
  assert.equal(await read('rita', 'houses/h1'), 200);
});

test('a second house requires leaving the first even with a valid code', async () => {
  const code = 'BBBB2222';
  assert.equal(await commit('ben', ...create('ben', 'h2', code)), 200);
  assert.equal(await commit('ben', ...create('ben', 'h3', 'CCCC3333')), 403);
  assert.equal(await commit('ben', ...join('ben', 'h1', CODE)), 403);
  assert.equal(await commit('ben', join('ben', 'h1', CODE)[0]), 403);
  assert.equal(await read('ben', 'houses/h1'), 403);
  assert.equal(await read('ben', 'houses/h2'), 200);
  assert.equal(await commit('ben', remove('users/ben'), remove('houses/h2/members/ben')), 200);
  assert.equal(await commit('ben', ...join('ben', 'h1', CODE)), 200);
  assert.equal(await read('ben', 'houses/h2/members'), 403);
});

test('competing requests cannot create two memberships', async () => {
  const results = await Promise.all(['h4', 'h5'].map((id, i) =>
    commit('zoe', ...create('zoe', id, ['DDDD4444', 'EEEE5555'][i]))));
  assert.deepEqual(results.sort(), [200, 403]);
  const access = await Promise.all(['h4', 'h5'].map(id => read('zoe', 'houses/' + id)));
  assert.deepEqual(access.sort(), [200, 403]);
});

test('rejects anonymous writes, blank names and unexpected fields', async () => {
  assert.equal(await commit(null, ...join('anon', 'h1', CODE)), 403);
  for (const data of [{ name: '   ' }, { name: 'x'.repeat(41) }, { role: 'admin' }]) {
    assert.equal(await commit('max',
      set('houses/h1/members/max', { name: 'max', inviteCode: CODE, ...data }),
      set('users/max', { houseId: 'h1' })), 403);
  }
});

test('accepts the new Syrian pound for a new house', async () => {
  const writes = create('syr', 'hs', 'SYRP2222');
  writes[0].update.fields.currency.stringValue = 'SYP';
  assert.equal(await commit('syr', ...writes), 200);
});

test('house currency must be supported and cannot be replaced', async () => {
  const writes = create('lee', 'hx', 'MMMM7777');
  writes[0].update.fields.currency.stringValue = 'XYZ';
  assert.equal(await commit('lee', ...writes), 403);
  writes[0].update.fields.currency.stringValue = 'KWD';
  assert.equal(await commit('lee', ...writes), 200);
  assert.equal(await commit('lee', set('houses/hx', {
    name: 'House', inviteCode: 'MMMM7777', currency: 'USD',
  })), 403);
});

const ids = values => ({ arrayValue: { values: values.map(stringValue => ({ stringValue })) } });
const roster = (...people) => ({
  update: { name: root + '/houses/h1', fields: { expenseMembers: ids(people) } },
  updateMask: { fieldPaths: ['expenseMembers'] },
});
const billPath = 'houses/h1/expenses/meal';
function bill(payerId, participants, amount = 1005) {
  const write = set(billPath, { payerId, description: 'Lunch' });
  Object.assign(write.update.fields, {
    amount: { integerValue: String(amount) },
    day: { timestampValue: '2025-01-02T00:00:00Z' },
    participants: ids(participants),
  });
  return write;
}

test('only the recorder can change a bill, and only current members can be added', async () => {
  assert.equal(await commit('mia', ...join('mia', 'h1', CODE)), 200);
  assert.equal(await commit('ali', roster('eve')), 403);
  assert.equal(await commit('ali', roster('ali')), 200);
  assert.equal(await commit('ali', roster('ali','mia')), 200);
  assert.equal(await commit('ali', bill('mia', ['ali'])), 403);
  for (const people of [[], ['ali','ali'], ['eve']]) {
    assert.equal(await commit('ali', bill('ali', people)), 403);
  }
  assert.equal(await commit('ali', bill('ali', ['mia'], 0)), 403);
  assert.equal(await commit('ali', bill('ali', ['mia'])), 200);
  assert.equal(await read('mia', billPath), 200);
  assert.equal(await read('eve', billPath), 403);
  assert.equal(await commit('mia', bill('mia', ['ali'])), 403);
  assert.equal(await commit('mia', bill('ali', ['ali'])), 403);
  assert.equal(await commit('mia', remove(billPath)), 403);
  assert.equal(await commit('ali', bill('mia', ['mia'])), 403);
  const leave = [remove('houses/h1/members/mia'), remove('users/mia')];
  assert.equal(await commit('mia', ...leave), 403);
  assert.equal(await commit('mia', roster('ali'), ...leave), 200);
  assert.equal(await read('mia', billPath), 403);
  assert.equal(await commit('ali', bill('ali', ['mia'], 2350)), 200);
  assert.equal(await commit('ali', remove(billPath)), 200);
  assert.equal(await commit('ali', bill('ali', ['mia'])), 403);
});
