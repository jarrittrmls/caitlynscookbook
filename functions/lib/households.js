// Joining, leaving and removing people from a household. These run on the
// server because the rules never let the app change who is in a household
// itself: that's what keeps someone from adding themselves to yours.

import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';

const CODE = /^[A-Z0-9]{6}$/;

/** "abc-123 " → "ABC123". People type codes in all sorts of ways. */
export function normalizeCode(raw) {
  return String(raw ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
}

const fail = (message) => new HttpsError('failed-precondition', message);

/**
 * Takes [uid] out of the household [snap] inside transaction [tx]: drops
 * their name, and hands ownership to someone else if they owned it.
 * Returns how many people are left.
 */
export function removeFrom(tx, snap, uid) {
  const members = (snap.get('memberUids') ?? []).filter((m) => m !== uid);
  const update = {
    memberUids: members,
    [`memberNames.${uid}`]: FieldValue.delete(),
  };
  if (snap.get('ownerUid') === uid && members.length) update.ownerUid = members[0];
  tx.update(snap.ref, update);
  return members.length;
}

/** A new household of one, for someone who leaves or is removed. */
function newHouseholdFor(tx, db, uid, name) {
  const ref = db.collection('households').doc();
  tx.set(ref, {
    name: 'My kitchen',
    ownerUid: uid,
    memberUids: [uid],
    memberNames: { [uid]: name },
    weekStartsOn: 1, // Monday
    mealTypes: ['breakfast', 'lunch', 'dinner', 'snack'],
    createdAt: FieldValue.serverTimestamp(),
  });
  tx.set(db.doc(`users/${uid}`), { householdId: ref.id }, { merge: true });
  return ref.id;
}

async function displayName(db, uid, token) {
  const user = await db.doc(`users/${uid}`).get();
  return user.get('displayName') || token?.name || token?.email?.split('@')[0] || 'Member';
}

/** Copies recipes and collections from one household to another. */
async function copyRecipes(db, fromId, toId) {
  let copied = 0;
  for (const sub of ['recipes', 'collections']) {
    const snap = await db.collection(`households/${fromId}/${sub}`).get();
    const writer = db.bulkWriter();
    for (const d of snap.docs) {
      // create() never overwrites: an id already in the new household wins.
      writer.create(db.doc(`households/${toId}/${sub}/${d.id}`), d.data()).catch(() => {});
      if (sub === 'recipes') copied++;
    }
    await writer.close();
  }
  return copied;
}

/**
 * Redeems an invite code. If the person was alone in their old household,
 * their recipes and collections come with them and the old household is
 * deleted; their plan and shopping list don't come along. If others were
 * in it, they just leave it, and everything stays with those people.
 */
export async function joinHousehold(uid, token, rawCode) {
  const db = getFirestore();
  const code = normalizeCode(rawCode);
  if (!CODE.test(code)) throw fail('Invite codes are 6 letters and numbers.');
  const name = await displayName(db, uid, token);

  const result = await db.runTransaction(async (tx) => {
    const invite = await tx.get(db.doc(`householdInvites/${code}`));
    if (!invite.exists) throw fail("That code doesn't match an invite. Check it and try again.");
    if (invite.get('usedBy')) throw fail('That invite has already been used. Ask for a new code.');
    const expires = invite.get('expiresAt')?.toDate?.();
    if (!expires || expires < new Date()) throw fail('That invite has expired. Ask for a new code.');

    const targetId = invite.get('householdId');
    const target = await tx.get(db.doc(`households/${targetId}`));
    if (!target.exists) throw fail('That household no longer exists.');
    if ((target.get('memberUids') ?? []).includes(uid)) {
      throw fail("You're already in this household.");
    }
    if ((target.get('memberUids') ?? []).length >= 12) throw fail('That household is full.');

    const user = await tx.get(db.doc(`users/${uid}`));
    const oldId = user.get('householdId');
    const old = oldId ? await tx.get(db.doc(`households/${oldId}`)) : null;
    let moveFrom = null;
    if (old?.exists && (old.get('memberUids') ?? []).includes(uid)) {
      const othersLeft = (old.get('memberUids') ?? []).length - 1;
      if (othersLeft > 0) removeFrom(tx, old, uid);
      else moveFrom = oldId; // copied, then deleted, after this transaction
    }

    tx.update(target.ref, {
      memberUids: FieldValue.arrayUnion(uid),
      [`memberNames.${uid}`]: name,
    });
    tx.set(user.ref, { householdId: targetId }, { merge: true });
    tx.update(invite.ref, { usedBy: uid, usedAt: FieldValue.serverTimestamp() });
    return { householdId: targetId, householdName: target.get('name') ?? 'Our kitchen', moveFrom };
  });

  let recipesMoved = 0;
  if (result.moveFrom) {
    recipesMoved = await copyRecipes(db, result.moveFrom, result.householdId);
    // Only after the copy worked. Photos stay in storage under the old path;
    // their links keep working.
    await db.recursiveDelete(db.doc(`households/${result.moveFrom}`));
  }
  return { householdId: result.householdId, householdName: result.householdName, recipesMoved };
}

/** Leaves the current household for a new one of your own. */
export async function leaveHousehold(uid, token) {
  const db = getFirestore();
  const name = await displayName(db, uid, token);
  return db.runTransaction(async (tx) => {
    const user = await tx.get(db.doc(`users/${uid}`));
    const hid = user.get('householdId');
    const household = hid ? await tx.get(db.doc(`households/${hid}`)) : null;
    if (!household?.exists || !(household.get('memberUids') ?? []).includes(uid)) {
      throw fail("You're not in a shared household.");
    }
    if ((household.get('memberUids') ?? []).length < 2) {
      throw fail("You're the only one in this household, so there's nothing to leave.");
    }
    removeFrom(tx, household, uid);
    return { householdId: newHouseholdFor(tx, db, uid, name) };
  });
}

/** The owner takes someone else out of the household. */
export async function removeMember(uid, memberUid) {
  const db = getFirestore();
  if (typeof memberUid !== 'string' || !memberUid || memberUid === uid) {
    throw new HttpsError('invalid-argument', 'Choose someone else to remove.');
  }
  const memberName = await displayName(db, memberUid);
  return db.runTransaction(async (tx) => {
    const user = await tx.get(db.doc(`users/${uid}`));
    const hid = user.get('householdId');
    const household = hid ? await tx.get(db.doc(`households/${hid}`)) : null;
    if (!household?.exists || household.get('ownerUid') !== uid) {
      throw new HttpsError('permission-denied', 'Only the person who owns the household can remove people.');
    }
    if (!(household.get('memberUids') ?? []).includes(memberUid)) {
      throw fail("They're not in this household any more.");
    }
    removeFrom(tx, household, memberUid);
    newHouseholdFor(tx, db, memberUid, memberName);
    return { removed: memberUid };
  });
}
