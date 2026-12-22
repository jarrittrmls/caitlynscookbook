// Deleting an account: everything that is only this person's goes, and
// they're taken out of a shared household. Apple requires apps that let
// people create accounts to let them delete them in the app too.

import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { removeFrom } from './households.js';

async function deleteWhere(query, onEach) {
  const snap = await query.get();
  for (const d of snap.docs) {
    if (onEach) await onEach(d);
    await d.ref.delete();
  }
  return snap.size;
}

/**
 * Deletes [uid]'s account:
 * - alone in their household: the household with its recipes, plan, list
 *   and photos;
 * - sharing a household: they leave it, and everything stays with the others;
 * - their share links (with the photo copies), open invites, profile, and
 *   finally the sign-in itself.
 * Recipes other people saved from this person's links are theirs and stay.
 */
export async function deleteAccount(uid) {
  const db = getFirestore();
  const bucket = getStorage().bucket();
  const userRef = db.doc(`users/${uid}`);
  const user = await userRef.get();
  const hid = user.get('householdId');

  if (hid) {
    const householdRef = db.doc(`households/${hid}`);
    const alone = await db.runTransaction(async (tx) => {
      const household = await tx.get(householdRef);
      const members = household.get('memberUids') ?? [];
      if (!household.exists || !members.includes(uid)) return false;
      if (members.length === 1) return true;
      removeFrom(tx, household, uid);
      return false;
    });
    if (alone) {
      await bucket.deleteFiles({ prefix: `households/${hid}/` }).catch(() => {});
      await deleteWhere(db.collection('shares').where('householdId', '==', hid), (d) =>
        bucket.deleteFiles({ prefix: `shares/${d.id}/` }).catch(() => {}));
      await db.recursiveDelete(householdRef);
    }
  }

  await deleteWhere(db.collection('shares').where('sharedByUid', '==', uid), (d) =>
    bucket.deleteFiles({ prefix: `shares/${d.id}/` }).catch(() => {}));
  await deleteWhere(db.collection('householdInvites').where('createdBy', '==', uid));
  await db.recursiveDelete(userRef);

  try {
    await getAuth().deleteUser(uid);
  } catch (e) {
    if (e?.code !== 'auth/user-not-found') throw e;
  }
  return { deleted: true };
}
