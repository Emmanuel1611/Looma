// Security rules tests for Looma. Run with `npm test` in this folder
// (starts the Firestore emulator via firebase-tools).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  arrayUnion,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  collection,
  query,
  where,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

let env;

const ALICE = 'alice';
const BOB = 'bob';
const EVE = 'eve';
const SPACE = 'space1';
const CODE = '123456';

const db = (uid) => env.authenticatedContext(uid).firestore();
const inHours = (h) => Timestamp.fromMillis(Date.now() + h * 3600 * 1000);

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-looma',
    firestore: {
      rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => env?.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
});

// Seeds docs with rules disabled.
async function seed(fn) {
  await env.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
}

async function seedUsers() {
  await seed(async (f) => {
    for (const u of [ALICE, BOB, EVE]) {
      await setDoc(doc(f, 'users', u), {
        displayName: u, email: `${u}@x.test`, photoUrl: null, spaceId: null,
        createdAt: Timestamp.now(),
      });
    }
  });
}

async function seedPendingSpace({ expiresAt = inHours(24) } = {}) {
  await seedUsers();
  await seed(async (f) => {
    await setDoc(doc(f, 'spaces', SPACE), {
      memberIds: [ALICE], createdBy: ALICE, createdAt: Timestamp.now(),
      status: 'pending', inviteCode: CODE, inviteExpiresAt: expiresAt,
    });
    await setDoc(doc(f, 'inviteCodes', CODE), {
      spaceId: SPACE, createdBy: ALICE, createdAt: Timestamp.now(), expiresAt,
    });
    await updateDoc(doc(f, 'users', ALICE), { spaceId: SPACE });
  });
}

async function seedActiveSpace() {
  await seedUsers();
  await seed(async (f) => {
    await setDoc(doc(f, 'spaces', SPACE), {
      memberIds: [ALICE, BOB], createdBy: ALICE, createdAt: Timestamp.now(),
      status: 'active', inviteCode: null, pairedAt: Timestamp.now(),
    });
    await updateDoc(doc(f, 'users', ALICE), { spaceId: SPACE });
    await updateDoc(doc(f, 'users', BOB), { spaceId: SPACE });
  });
}

// Mirrors FirestoreSpaceRepository.joinWithCode in the Dart app.
async function join(uid, code) {
  const f = db(uid);
  return runTransaction(f, async (tx) => {
    const inviteRef = doc(f, 'inviteCodes', code);
    const invite = await tx.get(inviteRef);
    if (!invite.exists()) throw new Error('invalid code');
    const spaceId = invite.data().spaceId;
    tx.update(doc(f, 'spaces', spaceId), {
      memberIds: arrayUnion(uid), status: 'active', inviteCode: null,
      inviteExpiresAt: null, pairedAt: serverTimestamp(),
    });
    tx.delete(inviteRef);
    tx.update(doc(f, 'users', uid), { spaceId, updatedAt: serverTimestamp() });
  });
}

describe('users', () => {
  test('can create own profile only', async () => {
    const profile = { displayName: 'A', email: 'a@x', photoUrl: null, spaceId: null, createdAt: serverTimestamp() };
    await assertSucceeds(setDoc(doc(db(ALICE), 'users', ALICE), profile));
    await assertFails(setDoc(doc(db(ALICE), 'users', BOB), profile));
  });

  test('cannot self-assign a space they are not in', async () => {
    await seedActiveSpace();
    await assertFails(updateDoc(doc(db(EVE), 'users', EVE), { spaceId: SPACE }));
  });

  test('partner can read, stranger cannot', async () => {
    await seedActiveSpace();
    await assertSucceeds(getDoc(doc(db(ALICE), 'users', BOB)));
    await assertSucceeds(getDoc(doc(db(BOB), 'users', BOB)));
    await assertFails(getDoc(doc(db(EVE), 'users', ALICE)));
    await assertFails(getDocs(collection(db(ALICE), 'users')));
  });

  test('can set a small profile photo on own profile only', async () => {
    await seedActiveSpace();
    const small = 'A'.repeat(20000);
    await assertSucceeds(updateDoc(doc(db(ALICE), 'users', ALICE), { photoData: small, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(db(ALICE), 'users', ALICE), { photoData: 'A'.repeat(60001) }));
    await assertFails(updateDoc(doc(db(ALICE), 'users', ALICE), { photoData: 42 }));
    await assertFails(updateDoc(doc(db(BOB), 'users', ALICE), { photoData: small }));
    await assertSucceeds(updateDoc(doc(db(ALICE), 'users', ALICE), { photoData: deleteField() }));
  });
});

describe('pairing', () => {
  test('creator opens a pending space with an invite in one batch', async () => {
    await seedUsers();
    const f = db(ALICE);
    const b = writeBatch(f);
    b.set(doc(f, 'spaces', SPACE), {
      memberIds: [ALICE], createdBy: ALICE, createdAt: serverTimestamp(),
      status: 'pending', inviteCode: CODE, inviteExpiresAt: inHours(24),
    });
    b.set(doc(f, 'inviteCodes', CODE), {
      spaceId: SPACE, createdBy: ALICE, createdAt: serverTimestamp(), expiresAt: inHours(24),
    });
    b.update(doc(f, 'users', ALICE), { spaceId: SPACE, updatedAt: serverTimestamp() });
    await assertSucceeds(b.commit());
  });

  test('invite expiry is capped at ~24h', async () => {
    await seedUsers();
    const f = db(ALICE);
    const b = writeBatch(f);
    b.set(doc(f, 'spaces', SPACE), {
      memberIds: [ALICE], createdBy: ALICE, createdAt: serverTimestamp(),
      status: 'pending', inviteCode: CODE, inviteExpiresAt: inHours(24 * 30),
    });
    b.set(doc(f, 'inviteCodes', CODE), {
      spaceId: SPACE, createdBy: ALICE, createdAt: serverTimestamp(), expiresAt: inHours(24 * 30),
    });
    await assertFails(b.commit());
  });

  test('cannot create a space that already includes someone else', async () => {
    await seedUsers();
    const f = db(ALICE);
    const b = writeBatch(f);
    b.set(doc(f, 'spaces', SPACE), {
      memberIds: [ALICE, BOB], createdBy: ALICE, createdAt: serverTimestamp(),
      status: 'pending', inviteCode: CODE, inviteExpiresAt: inHours(24),
    });
    b.set(doc(f, 'inviteCodes', CODE), {
      spaceId: SPACE, createdBy: ALICE, createdAt: serverTimestamp(), expiresAt: inHours(24),
    });
    await assertFails(b.commit());
  });

  test('joiner with the code pairs in a transaction', async () => {
    await seedPendingSpace();
    await assertSucceeds(join(BOB, CODE));
    await assertSucceeds(getDoc(doc(db(BOB), 'spaces', SPACE)));
    await assertSucceeds(getDoc(doc(db(BOB), 'users', ALICE)));
  });

  test('a third person cannot join a full space', async () => {
    await seedPendingSpace();
    await join(BOB, CODE);
    // The invite is gone, so the client transaction stops early...
    await assert.rejects(join(EVE, CODE), /invalid code/);
    // ...and a hand-crafted write is denied by the rules too.
    await assertFails(updateDoc(doc(db(EVE), 'spaces', SPACE), {
      memberIds: [ALICE, BOB, EVE], status: 'active', inviteCode: null,
      inviteExpiresAt: null, pairedAt: serverTimestamp(),
    }));
  });

  test('expired code is rejected', async () => {
    await seedPendingSpace({ expiresAt: Timestamp.fromMillis(Date.now() - 1000) });
    await assertFails(join(BOB, CODE));
  });

  test('joining without consuming the invite is rejected', async () => {
    await seedPendingSpace();
    const f = db(BOB);
    await assertFails(updateDoc(doc(f, 'spaces', SPACE), {
      memberIds: arrayUnion(BOB), status: 'active', inviteCode: null,
      inviteExpiresAt: null, pairedAt: serverTimestamp(),
    }));
  });

  test('invite codes cannot be listed', async () => {
    await seedPendingSpace();
    await assertFails(getDocs(collection(db(EVE), 'inviteCodes')));
    await assertSucceeds(getDoc(doc(db(EVE), 'inviteCodes', CODE)));
  });

  test('member can leave; stranger cannot remove them', async () => {
    await seedActiveSpace();
    await assertFails(updateDoc(doc(db(EVE), 'spaces', SPACE), {
      memberIds: [ALICE], status: 'ended', endedAt: serverTimestamp(),
    }));
    await assertSucceeds(updateDoc(doc(db(BOB), 'spaces', SPACE), {
      memberIds: [ALICE], status: 'ended', endedAt: serverTimestamp(),
    }));
    await assertFails(getDoc(doc(db(BOB), 'spaces', SPACE)));
  });
});

describe('space data isolation', () => {
  test('members read spaces they are in via array-contains query', async () => {
    await seedActiveSpace();
    const f = db(ALICE);
    await assertSucceeds(getDocs(query(collection(f, 'spaces'), where('memberIds', 'array-contains', ALICE))));
    await assertFails(getDocs(collection(f, 'spaces')));
  });

  test('live location: write own doc only, partner reads, stranger blocked', async () => {
    await seedActiveSpace();
    const loc = { lat: 1, lng: 2, accuracy: 5, speed: 0, heading: 0, batteryLevel: 80, isCharging: false, profile: 'high', updatedAt: serverTimestamp() };
    await assertSucceeds(setDoc(doc(db(ALICE), `spaces/${SPACE}/liveLocations/${ALICE}`), loc));
    await assertFails(setDoc(doc(db(ALICE), `spaces/${SPACE}/liveLocations/${BOB}`), loc));
    await assertSucceeds(getDoc(doc(db(BOB), `spaces/${SPACE}/liveLocations/${ALICE}`)));
    await assertFails(getDoc(doc(db(EVE), `spaces/${SPACE}/liveLocations/${ALICE}`)));
    await assertFails(setDoc(doc(db(ALICE), `spaces/${SPACE}/liveLocations/${ALICE}`), { ...loc, lat: 200 }));
  });

  test('location history is append-only and owner-stamped', async () => {
    await seedActiveSpace();
    const ref = doc(db(ALICE), `spaces/${SPACE}/locationHistory/p1`);
    const point = { uid: ALICE, lat: 1, lng: 2, accuracy: 5, speed: 1, batteryLevel: 50, recordedAt: Timestamp.now(), createdAt: serverTimestamp(), expireAt: inHours(24 * 30) };
    await assertSucceeds(setDoc(ref, point));
    await assertFails(updateDoc(ref, { lat: 3 }));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/locationHistory/p2`), point));
    await assertFails(deleteDoc(doc(db(BOB), `spaces/${SPACE}/locationHistory/p1`)));
  });

  test('places: valid geofence by members only', async () => {
    await seedActiveSpace();
    const place = { name: 'Home', lat: 1, lng: 2, radiusMeters: 150, createdBy: BOB, createdAt: serverTimestamp() };
    await assertSucceeds(setDoc(doc(db(BOB), `spaces/${SPACE}/places/home`), place));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/places/tiny`), { ...place, radiusMeters: 5 }));
    await assertFails(setDoc(doc(db(EVE), `spaces/${SPACE}/places/x`), { ...place, createdBy: EVE }));
    await assertFails(getDocs(collection(db(EVE), `spaces/${SPACE}/places`)));
  });

  test('check-ins: author stamps, partner acknowledges once', async () => {
    await seedActiveSpace();
    const ref = doc(db(ALICE), `spaces/${SPACE}/checkIns/c1`);
    await assertSucceeds(setDoc(ref, {
      uid: ALICE, type: 'manual', message: 'At the gym', placeId: null, placeName: null,
      lat: 1, lng: 2, batteryLevel: 70, createdAt: serverTimestamp(),
      acknowledgedAt: null, acknowledgedBy: null,
    }));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/checkIns/c2`), {
      uid: ALICE, type: 'manual', createdAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(ref, { acknowledgedAt: serverTimestamp(), acknowledgedBy: ALICE }));
    const bobRef = doc(db(BOB), `spaces/${SPACE}/checkIns/c1`);
    await assertSucceeds(updateDoc(bobRef, { acknowledgedAt: serverTimestamp(), acknowledgedBy: BOB }));
    await assertFails(updateDoc(bobRef, { acknowledgedAt: serverTimestamp(), acknowledgedBy: BOB }));
    await assertFails(updateDoc(bobRef, { message: 'edited' }));
  });

  test('check-ins: safety alert types are accepted, unknown types are not', async () => {
    await seedActiveSpace();
    const base = {
      uid: ALICE, message: null, placeId: null, placeName: null,
      lat: 1, lng: 2, batteryLevel: 12, createdAt: serverTimestamp(),
      acknowledgedAt: null, acknowledgedBy: null,
    };
    for (const type of ['sos', 'lowBattery', 'sharingStopped', 'locationOff']) {
      await assertSucceeds(setDoc(doc(db(ALICE), `spaces/${SPACE}/checkIns/${type}`), { ...base, type }));
    }
    await assertFails(setDoc(doc(db(ALICE), `spaces/${SPACE}/checkIns/x`), { ...base, type: 'panic' }));
    await assertFails(setDoc(doc(db(EVE), `spaces/${SPACE}/checkIns/y`), { ...base, uid: EVE, type: 'sos' }));
    // The partner can acknowledge an SOS ("I'm on it").
    await assertSucceeds(updateDoc(doc(db(BOB), `spaces/${SPACE}/checkIns/sos`), {
      acknowledgedAt: serverTimestamp(), acknowledgedBy: BOB,
    }));
  });

  test('trips: owner shares and updates their own trip, partner only reads', async () => {
    await seedActiveSpace();
    const trip = {
      destName: 'Home', destLat: 1, destLng: 2, arriveRadius: 150, destPlaceId: 'home',
      status: 'active', startedAt: serverTimestamp(), etaAt: null, remainingMeters: 4200,
      updatedAt: serverTimestamp(), endedAt: null,
    };
    const mine = doc(db(ALICE), `spaces/${SPACE}/trips/${ALICE}`);
    await assertSucceeds(setDoc(mine, trip));
    await assertSucceeds(updateDoc(mine, { remainingMeters: 3000, updatedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(mine, {
      status: 'arrived', updatedAt: serverTimestamp(), endedAt: serverTimestamp(),
    }));
    await assertSucceeds(getDoc(doc(db(BOB), `spaces/${SPACE}/trips/${ALICE}`)));
    // Not someone else's trip, not invalid data, not from outside.
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/trips/${ALICE}`), trip));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/trips/${BOB}`), { ...trip, arriveRadius: 5 }));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/trips/${BOB}`), { ...trip, status: 'teleported' }));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/trips/${BOB}`), { ...trip, extra: true }));
    await assertFails(getDoc(doc(db(EVE), `spaces/${SPACE}/trips/${ALICE}`)));
    // Trip check-ins are accepted.
    await assertSucceeds(setDoc(doc(db(ALICE), `spaces/${SPACE}/checkIns/t1`), {
      uid: ALICE, type: 'tripStarted', message: 'About 20 min', placeId: 'home', placeName: 'Home',
      lat: 1, lng: 2, batteryLevel: 50, createdAt: serverTimestamp(),
      acknowledgedAt: null, acknowledgedBy: null,
    }));
  });

  test('pauses: owner pauses (max 24 h) and resumes, partner only reads', async () => {
    await seedActiveSpace();
    const mine = doc(db(ALICE), `spaces/${SPACE}/pauses/${ALICE}`);
    await assertSucceeds(setDoc(mine, { pausedAt: serverTimestamp(), until: inHours(1) }));
    await assertSucceeds(setDoc(mine, { pausedAt: serverTimestamp(), until: null }));
    await assertFails(setDoc(mine, { pausedAt: serverTimestamp(), until: inHours(30) }));
    await assertFails(setDoc(mine, { pausedAt: serverTimestamp(), until: inHours(-1) }));
    await assertFails(setDoc(mine, { pausedAt: serverTimestamp(), until: null, lat: 1 }));
    await assertSucceeds(getDoc(doc(db(BOB), `spaces/${SPACE}/pauses/${ALICE}`)));
    await assertFails(setDoc(doc(db(BOB), `spaces/${SPACE}/pauses/${ALICE}`), { pausedAt: serverTimestamp(), until: null }));
    await assertFails(deleteDoc(doc(db(BOB), `spaces/${SPACE}/pauses/${ALICE}`)));
    await assertFails(getDoc(doc(db(EVE), `spaces/${SPACE}/pauses/${ALICE}`)));
    await assertSucceeds(deleteDoc(mine));
    await assertSucceeds(setDoc(doc(db(ALICE), `spaces/${SPACE}/checkIns/q1`), {
      uid: ALICE, type: 'quickMessage', message: 'On my way', placeId: null, placeName: null,
      lat: null, lng: null, batteryLevel: null, createdAt: serverTimestamp(),
      acknowledgedAt: null, acknowledgedBy: null,
    }));
    await assertSucceeds(setDoc(doc(db(ALICE), `spaces/${SPACE}/checkIns/p1`), {
      uid: ALICE, type: 'sharingPaused', message: 'For 1 hour', placeId: null, placeName: null,
      lat: null, lng: null, batteryLevel: 50, createdAt: serverTimestamp(),
      acknowledgedAt: null, acknowledgedBy: null,
    }));
  });

  test('pending space cannot receive location writes', async () => {
    await seedPendingSpace();
    await assertFails(setDoc(doc(db(ALICE), `spaces/${SPACE}/liveLocations/${ALICE}`), {
      lat: 1, lng: 2, updatedAt: serverTimestamp(),
    }));
  });
});
