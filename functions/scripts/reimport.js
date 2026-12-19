#!/usr/bin/env node
// Imports the old link-only recipes (a title and a link, nothing else) from
// their websites: ingredients, steps, servings, times and the photo.
//
//   node scripts/reimport.js --key ../tools/migrate/service-account.json
//                              dry run: reads each website, writes nothing
//   ... --write                save the imported recipes and photos
//   ... --only RECIPE_ID       one recipe
//   ... --limit 10             the first 10 only (try a few first)
//
// What a recipe already has is kept: its title, collections, favorite,
// notes and anything else filled in. Only empty fields are filled.
// A report is written to out/reimport-<time>.json listing every recipe and
// why any failed, so those can be fixed by hand in the app.

import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { applicationDefault, cert, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { importFromUrl } from '../lib/importer.js';

function parseArgs(argv) {
  const args = { write: false, key: null, only: null, limit: Infinity, project: 'caitlyns-cookbook', bucket: 'caitlyns-cookbook.appspot.com' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--write') args.write = true;
    else if (a === '--key') args.key = argv[++i];
    else if (a === '--only') args.only = argv[++i];
    else if (a === '--limit') args.limit = Number(argv[++i]);
    else if (a === '--project') args.project = argv[++i];
    else if (a === '--bucket') args.bucket = argv[++i];
    else throw new Error(`Unknown argument: ${a}`);
  }
  return args;
}

/** Ingredient lines → stored ingredients. The app parses `raw` itself. */
function toIngredients(lines) {
  const out = [];
  let section;
  for (const line of lines) {
    const t = line.trim();
    if (!t) continue;
    if (t.endsWith(':') && t.length < 60) {
      section = t.slice(0, -1).trim() || undefined;
      continue;
    }
    out.push({ id: `i${out.length + 1}`, raw: t, ...(section ? { section } : {}) });
  }
  return out;
}

function toSteps(steps) {
  return steps.map((s, i) => ({ id: `s${i + 1}`, text: s.text, ...(s.section ? { section: s.section } : {}) }));
}

const isLinkOnly = (d) =>
  !(d.ingredients?.length) && !(d.steps?.length) && typeof d.sourceUrl === 'string' && d.sourceUrl.trim();

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const credential = args.key ? cert(JSON.parse(readFileSync(args.key, 'utf8'))) : applicationDefault();
  initializeApp({ credential, projectId: args.project, storageBucket: args.bucket });
  const db = getFirestore();
  const bucket = getStorage().bucket();

  const todo = [];
  for (const h of (await db.collection('households').get()).docs) {
    const recipes = await h.ref.collection('recipes').get();
    for (const r of recipes.docs) {
      if (args.only && r.id !== args.only) continue;
      if (isLinkOnly(r.data())) todo.push({ householdId: h.id, ref: r.ref, data: r.data() });
    }
  }
  const work = todo.slice(0, args.limit);
  console.log(`${todo.length} link-only recipes found; importing ${work.length}${args.write ? '' : ' (dry run, nothing is written)'}.\n`);

  const report = [];
  let next = 0;
  async function worker() {
    while (next < work.length) {
      const item = work[next++];
      const { data, ref, householdId } = item;
      const entry = { id: ref.id, title: data.title, url: data.sourceUrl };
      try {
        const wantPhoto = args.write && !data.photoUrl;
        const photo = wantPhoto ? { bucket, householdId, recipeId: ref.id } : undefined;
        let r;
        try {
          r = await importFromUrl(data.sourceUrl, { photo });
        } catch (e) {
          if (e?.code !== 'rate-limited') throw e;
          // The site asked us to slow down: wait as long as it says (up to a
          // minute) and try once more.
          const wait = Math.min(e.retryAfter ?? 20, 60);
          console.log(`  wait ${data.title} — the site asked to slow down; retrying in ${wait}s`);
          await new Promise((res) => setTimeout(res, wait * 1000));
          r = await importFromUrl(data.sourceUrl, { photo });
        }
        const update = {
          ingredients: toIngredients(r.ingredients),
          steps: toSteps(r.steps),
          importedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        };
        if (!data.title?.trim()) update.title = r.title;
        if (!data.description && r.description) update.description = r.description;
        if (data.servings == null && r.servings) update.servings = r.servings;
        if (data.prepMinutes == null && r.prepMinutes) update.prepMinutes = r.prepMinutes;
        if (data.cookMinutes == null && r.cookMinutes) update.cookMinutes = r.cookMinutes;
        if (!data.sourceName && r.sourceName) update.sourceName = r.sourceName;
        if (r.photo) Object.assign(update, r.photo);

        if (args.write) {
          await ref.update(update);
          if (r.photo) {
            // Planned meals show the recipe's thumbnail.
            const planned = await db.collection(`households/${householdId}/plan`).where('recipeId', '==', ref.id).get();
            await Promise.all(planned.docs.map((p) => p.ref.update({ thumbPath: r.photo.thumbPath, thumbUrl: r.photo.thumbUrl })));
          }
        }
        Object.assign(entry, {
          ok: true,
          ingredients: update.ingredients.length,
          steps: update.steps.length,
          photo: r.photo ? 'saved' : r.imageUrl ? (args.write ? 'failed' : 'found') : 'none',
        });
        console.log(`  ok   ${data.title} — ${entry.ingredients} ingredients, ${entry.steps} steps, photo ${entry.photo}`);
      } catch (e) {
        Object.assign(entry, { ok: false, reason: e?.message ?? String(e), code: e?.code });
        console.log(`  FAIL ${data.title} — ${entry.reason}`);
      }
      report.push(entry);
      await new Promise((res) => setTimeout(res, 1000)); // be gentle with the sites
    }
  }
  await Promise.all([worker(), worker()]);

  const ok = report.filter((e) => e.ok).length;
  mkdirSync('out', { recursive: true });
  const file = `out/reimport-${new Date().toISOString().replace(/[:.]/g, '-')}.json`;
  writeFileSync(file, JSON.stringify({ mode: args.write ? 'write' : 'dry-run', ok, failed: report.length - ok, recipes: report }, null, 2));
  console.log(`\n${ok} imported, ${report.length - ok} failed. Report: ${file}`);
  const byCode = {};
  for (const e of report.filter((x) => !x.ok)) byCode[e.code ?? 'other'] = (byCode[e.code ?? 'other'] ?? 0) + 1;
  for (const [code, n] of Object.entries(byCode)) console.log(`  ${n} × ${code}`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
