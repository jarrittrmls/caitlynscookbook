// Share links: a copy of a recipe anyone signed in can open by its link,
// and save into their own household. Only these functions write shares.

import { randomBytes, randomUUID } from 'node:crypto';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getDownloadURL, getStorage } from 'firebase-admin/storage';
import { HttpsError } from 'firebase-functions/v2/https';

export const LINK_BASE = 'https://caitlyns-cookbook.web.app/r/';

const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
const SHARE_ID = /^[A-Za-z0-9]{12}$/;
const ID = /^[A-Za-z0-9_-]{1,64}$/;

/** 12 random characters (about 70 bits): links can't be guessed. */
export function newShareId() {
  const bytes = randomBytes(12);
  return Array.from(bytes, (b) => ALPHABET[b % ALPHABET.length]).join('');
}

/** The recipe fields a share carries. Household things (collections,
 * favorite, notes, cooking history) stay behind. */
export function shareableFields(recipe) {
  const keep = [
    'title', 'description', 'sourceUrl', 'sourceName', 'servings',
    'prepMinutes', 'cookMinutes', 'ingredients', 'steps', 'tags',
    'dietary', 'difficulty', 'cost',
  ];
  const out = {};
  for (const k of keep) if (recipe[k] !== undefined && recipe[k] !== null) out[k] = recipe[k];
  return out;
}

const fail = (message) => new HttpsError('failed-precondition', message);

async function memberHousehold(db, uid) {
  const user = await db.doc(`users/${uid}`).get();
  const hid = user.get('householdId');
  const household = hid ? await db.doc(`households/${hid}`).get() : null;
  if (!household?.exists || !(household.get('memberUids') ?? []).includes(uid)) {
    throw new HttpsError('permission-denied', "You don't have access to this.");
  }
  return { hid, household, user };
}

/** Copies a photo file in Storage and gives the copy its own download link. */
async function copyPhoto(bucket, fromPath, toPath) {
  if (!fromPath) return null;
  try {
    const dest = bucket.file(toPath);
    await bucket.file(fromPath).copy(dest);
    await dest.setMetadata({
      cacheControl: 'public, max-age=31536000',
      metadata: { firebaseStorageDownloadTokens: randomUUID() },
    });
    return { path: toPath, url: await getDownloadURL(dest) };
  } catch (e) {
    console.warn('photo copy skipped', fromPath, e?.message ?? e);
    return null;
  }
}

async function copyPhotos(bucket, data, folder) {
  const stamp = Date.now();
  const [photo, thumb] = await Promise.all([
    copyPhoto(bucket, data.photoPath, `${folder}/${stamp}.jpg`),
    copyPhoto(bucket, data.thumbPath, `${folder}/${stamp}_thumb.jpg`),
  ]);
  return {
    ...(photo ? { photoPath: photo.path, photoUrl: photo.url } : {}),
    ...(thumb ? { thumbPath: thumb.path, thumbUrl: thumb.url } : {}),
  };
}

/**
 * Makes (or reuses) the share link for one of the caller's recipes.
 * The share is a copy taken now: later edits to the recipe don't change it.
 */
export async function createShare(uid, token, recipeId) {
  if (!ID.test(String(recipeId))) throw new HttpsError('invalid-argument', 'Bad recipe id.');
  const db = getFirestore();
  const { hid, household } = await memberHousehold(db, uid);
  const recipeRef = db.doc(`households/${hid}/recipes/${recipeId}`);
  const recipe = await recipeRef.get();
  if (!recipe.exists) throw fail('That recipe no longer exists.');

  const existing = recipe.get('shareId');
  if (existing && (await db.doc(`shares/${existing}`).get()).exists) {
    return { shareId: existing, url: LINK_BASE + existing };
  }

  const data = recipe.data();
  if (!(data.ingredients?.length) && !(data.steps?.length)) {
    throw fail('Add the ingredients or steps before sharing this recipe.');
  }
  const shareId = newShareId();
  const photos = await copyPhotos(getStorage().bucket(), data, `shares/${shareId}`);
  const sharedByName = household.get(`memberNames.${uid}`) || token?.name || 'Someone';
  await db.doc(`shares/${shareId}`).set({
    recipe: { ...shareableFields(data), ...photos },
    sharedByUid: uid,
    sharedByName,
    householdId: hid,
    recipeId,
    createdAt: FieldValue.serverTimestamp(),
  });
  await recipeRef.update({ shareId });
  return { shareId, url: LINK_BASE + shareId };
}

/** Turns a recipe's link off: anyone opening it is told it's no longer shared. */
export async function stopShare(uid, recipeId) {
  if (!ID.test(String(recipeId))) throw new HttpsError('invalid-argument', 'Bad recipe id.');
  const db = getFirestore();
  const { hid } = await memberHousehold(db, uid);
  const recipeRef = db.doc(`households/${hid}/recipes/${recipeId}`);
  const recipe = await recipeRef.get();
  const shareId = recipe.get('shareId');
  if (shareId) {
    const share = await db.doc(`shares/${shareId}`).get();
    if (share.exists && share.get('householdId') === hid) {
      await getStorage().bucket().deleteFiles({ prefix: `shares/${shareId}/` }).catch(() => {});
      await share.ref.delete();
    }
  }
  if (recipe.exists) await recipeRef.update({ shareId: FieldValue.delete() });
  return { stopped: true };
}

/**
 * Saves a shared recipe into the caller's household, photo included.
 * Saving the same link twice returns the copy made the first time.
 */
export async function saveShare(uid, shareId) {
  if (!SHARE_ID.test(String(shareId))) throw new HttpsError('invalid-argument', 'That link looks broken.');
  const db = getFirestore();
  const { hid } = await memberHousehold(db, uid);
  const share = await db.doc(`shares/${shareId}`).get();
  if (!share.exists) throw fail('This recipe is no longer shared.');

  const recipes = db.collection(`households/${hid}/recipes`);
  const already = await recipes.where('sharedFrom.shareId', '==', shareId).limit(1).get();
  if (!already.empty) return { recipeId: already.docs[0].id, alreadySaved: true };
  if (share.get('householdId') === hid) {
    return { recipeId: share.get('recipeId'), alreadySaved: true, ownRecipe: true };
  }

  const ref = recipes.doc();
  const shared = share.get('recipe') ?? {};
  const photos = await copyPhotos(getStorage().bucket(), shared, `households/${hid}/recipes/${ref.id}`);
  const { photoPath, thumbPath, photoUrl, thumbUrl, ...rest } = shared;
  await ref.set({
    ...rest,
    ...photos,
    collectionIds: [],
    favorite: false,
    timesCooked: 0,
    createdBy: uid,
    sharedFrom: {
      uid: share.get('sharedByUid'),
      name: share.get('sharedByName'),
      shareId,
    },
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  return { recipeId: ref.id, alreadySaved: false };
}
