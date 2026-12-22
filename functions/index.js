// Cloud Functions for Caitlyn's Cookbook.
//
// importRecipe: reads a recipe from a web page for the app's link import.
// Called with { url, householdId?, recipeId? }. With both ids the site's
// photo is saved to the household's storage folder for that recipe.
//
// joinHousehold { code }, leaveHousehold {}, removeMember { uid }: change
// who is in a household, which the security rules never let the app do.
//
// createShare { recipeId }, stopShare { recipeId }, saveShare { shareId }:
// share links (https://caitlyns-cookbook.web.app/r/<id>).
//
// deleteAccount {}: deletes the caller's account and their data.

import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { ImportError } from './lib/fetch.js';
import { importFromHtml, importFromUrl } from './lib/importer.js';
import * as households from './lib/households.js';
import * as shares from './lib/shares.js';
import { deleteAccount as deleteAccountData } from './lib/account.js';

initializeApp();

const ID = /^[A-Za-z0-9_-]{1,64}$/;

/** Checks the ids and membership; returns where the photo should go. */
async function photoTarget(uid, householdId, recipeId) {
  if (householdId == null && recipeId == null) return undefined;
  if (!ID.test(String(householdId)) || !ID.test(String(recipeId))) {
    throw new HttpsError('invalid-argument', 'Bad recipe id.');
  }
  const household = await getFirestore().doc(`households/${householdId}`).get();
  const members = household.get('memberUids') ?? [];
  if (!household.exists || !members.includes(uid)) {
    throw new HttpsError('permission-denied', "You don't have access to this.");
  }
  return { bucket: getStorage().bucket(), householdId, recipeId };
}

async function runImport(label, url, work) {
  try {
    return await work();
  } catch (e) {
    if (e instanceof HttpsError) throw e;
    if (e instanceof ImportError) {
      // failed-precondition carries the message through to the app.
      throw new HttpsError('failed-precondition', e.message, { code: e.code });
    }
    console.error(`${label} failed`, url, e);
    throw new HttpsError('internal', "Couldn't import that page. Please try again.");
  }
}

const importOptions = { region: 'us-central1', memory: '512MiB', timeoutSeconds: 60, maxInstances: 5 };

export const importRecipe = onCall(importOptions, async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const { url, householdId, recipeId } = request.data ?? {};
  if (typeof url !== 'string' || url.length > 2000) {
    throw new HttpsError('invalid-argument', 'Paste a link to a recipe.');
  }
  const photo = await photoTarget(uid, householdId, recipeId);
  return runImport('import', url, () => importFromUrl(url, { photo }));
});

// The same, for a page the person opened in the app's own browser: the app
// sends the recipe parts of the page (data blocks and meta tags), so sites
// that refuse servers still work.
export const importRecipeHtml = onCall(importOptions, async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const { url, savedUrl, html, householdId, recipeId } = request.data ?? {};
  if (typeof url !== 'string' || url.length > 2000 || !/^https?:\/\//i.test(url)) {
    throw new HttpsError('invalid-argument', 'Missing page address.');
  }
  if (typeof html !== 'string' || !html || html.length > 3_000_000) {
    throw new HttpsError('invalid-argument', 'That page is too large to import.');
  }
  const photo = await photoTarget(uid, householdId, recipeId);
  return runImport('html import', url, () =>
    importFromHtml(html, url, { photo, savedUrl: typeof savedUrl === 'string' ? savedUrl : url }));
});

const householdOptions = { region: 'us-central1', maxInstances: 5 };

function signedIn(request) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Please sign in first.');
  return uid;
}

export const joinHousehold = onCall(householdOptions, (request) =>
  households.joinHousehold(signedIn(request), request.auth.token, request.data?.code));

export const leaveHousehold = onCall(householdOptions, (request) =>
  households.leaveHousehold(signedIn(request), request.auth.token));

export const removeMember = onCall(householdOptions, (request) =>
  households.removeMember(signedIn(request), request.data?.uid));

export const createShare = onCall(householdOptions, (request) =>
  shares.createShare(signedIn(request), request.auth.token, request.data?.recipeId));

export const stopShare = onCall(householdOptions, (request) =>
  shares.stopShare(signedIn(request), request.data?.recipeId));

export const saveShare = onCall(householdOptions, (request) =>
  shares.saveShare(signedIn(request), request.data?.shareId));

// The app asks for the password again before calling this.
export const deleteAccount = onCall(
  { region: 'us-central1', maxInstances: 2, timeoutSeconds: 300 },
  (request) => deleteAccountData(signedIn(request)),
);
