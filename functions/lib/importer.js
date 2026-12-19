// Link import: fetch the page, read the recipe, and (when a recipe id is
// given) save the site's photo to Cloud Storage the same way the app does.

import { randomUUID } from 'node:crypto';
import { getDownloadURL } from 'firebase-admin/storage';
import sharp from 'sharp';
import { extractRecipe } from './parse.js';
import { ImportError, safeFetch } from './fetch.js';

/**
 * Downloads [imageUrl] and stores a ~1600 px photo and a ~480 px thumbnail
 * under households/{hid}/recipes/{rid}/, like the app's own uploads.
 * Returns null if the image can't be used; a recipe without a photo is fine.
 */
export async function savePhoto(bucket, imageUrl, householdId, recipeId) {
  try {
    const { body } = await safeFetch(imageUrl, { maxBytes: 15_000_000, accept: 'image/*' });
    const base = sharp(body, { failOn: 'none' }).rotate();
    const full = await base.clone()
      .resize({ width: 1600, height: 1600, fit: 'inside', withoutEnlargement: true })
      .jpeg({ quality: 82, mozjpeg: true })
      .toBuffer();
    const thumb = await base.clone()
      .resize({ width: 480, height: 480, fit: 'inside', withoutEnlargement: true })
      .jpeg({ quality: 75, mozjpeg: true })
      .toBuffer();

    const folder = `households/${householdId}/recipes/${recipeId}`;
    const name = String(Date.now());
    const files = {
      photo: bucket.file(`${folder}/${name}.jpg`),
      thumb: bucket.file(`${folder}/${name}_thumb.jpg`),
    };
    const options = () => ({
      resumable: false,
      metadata: {
        contentType: 'image/jpeg',
        cacheControl: 'public, max-age=31536000',
        // A download token, so getDownloadURL works like the app's uploads.
        metadata: { firebaseStorageDownloadTokens: randomUUID() },
      },
    });
    await Promise.all([
      files.photo.save(full, options()),
      files.thumb.save(thumb, options()),
    ]);
    const [photoUrl, thumbUrl] = await Promise.all([
      getDownloadURL(files.photo),
      getDownloadURL(files.thumb),
    ]);
    return {
      photoPath: files.photo.name,
      thumbPath: files.thumb.name,
      photoUrl,
      thumbUrl,
    };
  } catch (e) {
    console.warn('photo skipped', imageUrl, e?.message ?? e);
    return null;
  }
}

/**
 * Reads the recipe out of [html] from [pageUrl]; [savedUrl] is the link
 * kept on the recipe. With [photo] set, also saves its picture.
 */
export async function importFromHtml(html, pageUrl, { photo, savedUrl } = {}) {
  const recipe = extractRecipe(html, pageUrl);
  if (!recipe) {
    throw new ImportError(
      'no-recipe',
      "Couldn't find a recipe on that page. You can copy the ingredients and steps in by hand.",
    );
  }
  // Keep the link the person saved, not where it redirected to.
  recipe.sourceUrl = String(savedUrl ?? pageUrl).trim();

  let saved = null;
  if (photo && recipe.imageUrl) {
    saved = await savePhoto(photo.bucket, recipe.imageUrl, photo.householdId, photo.recipeId);
  }
  return { ...recipe, photo: saved };
}

/**
 * Imports the recipe at [url]. With [photo] set, also saves its picture.
 * Throws ImportError with a friendly message when it can't.
 */
export async function importFromUrl(url, { photo } = {}) {
  const page = await safeFetch(url);
  if (page.contentType && !/html|xml|text\/plain/i.test(page.contentType)) {
    throw new ImportError('no-recipe', "That link isn't a web page.");
  }
  return importFromHtml(page.body.toString('utf8'), page.url, { photo, savedUrl: url });
}
