#!/usr/bin/env node
// Migrates the old app's data into the household model.
//
//   node migrate.js                         dry run: backup + report, writes nothing
//   node migrate.js --merge UID_A,UID_B     put both accounts in A's household
//   node migrate.js --write                 actually write the new documents
//   node migrate.js --only UID              one account
//   node migrate.js --force                 re-run for accounts already migrated
//   node migrate.js --merge A,B --delete-unlisted
//                                           also delete old documents that belong to
//                                           any other account or to no account
//
// With --merge or --only, only those accounts are migrated.
//
// Credentials: --key path/to/service-account.json, or the
// GOOGLE_APPLICATION_CREDENTIALS environment variable. Set
// FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 to run against the emulator.
//
// The old collections are only read, never changed or deleted.

import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { applicationDefault, cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { convertUser, mergeUsers } from './transform.js';

const LEGACY = ['meals', 'categories', 'scheduledMeals', 'ingredients'];
const TIME_ZONE = 'America/Los_Angeles';

// ---- Arguments --------------------------------------------------------------

function parseArgs(argv) {
  const args = { write: false, force: false, deleteUnlisted: false, merge: [], only: null, key: null, project: 'caitlyns-cookbook', out: 'out' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--write') args.write = true;
    else if (a === '--force') args.force = true;
    else if (a === '--delete-unlisted') args.deleteUnlisted = true;
    else if (a === '--merge') args.merge.push(argv[++i].split(',').map((s) => s.trim()).filter(Boolean));
    else if (a === '--only') args.only = argv[++i];
    else if (a === '--key') args.key = argv[++i];
    else if (a === '--project') args.project = argv[++i];
    else if (a === '--out') args.out = argv[++i];
    else if (a === '--help' || a === '-h') {
      const lines = readFileSync(new URL(import.meta.url), 'utf8').split('\n');
      console.log(lines.slice(1, lines.findIndex((l) => l.startsWith('import '))).join('\n'));
      process.exit(0);
    } else {
      throw new Error(`Unknown argument: ${a}`);
    }
  }
  if (args.deleteUnlisted && !args.merge.length && !args.only) {
    throw new Error('--delete-unlisted needs --merge or --only, so it knows which accounts to keep');
  }
  return args;
}

// ---- Helpers ----------------------------------------------------------------

/** Makes Firestore values JSON-friendly for the backup file. */
function plain(value) {
  if (value === null || value === undefined) return value;
  if (typeof value.toDate === 'function') return { __timestamp: value.toDate().toISOString() };
  if (Array.isArray(value)) return value.map(plain);
  if (typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, plain(v)]));
  }
  return value;
}

async function listAllUsers(auth) {
  const users = new Map();
  let token;
  do {
    const page = await auth.listUsers(1000, token);
    for (const u of page.users) users.set(u.uid, { displayName: u.displayName, email: u.email });
    token = page.pageToken;
  } while (token);
  return users;
}

/** Writes in batches of 400 (Firestore allows 500 operations per batch). */
async function writeAll(db, ops) {
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    for (const op of ops.slice(i, i + 400)) {
      batch.set(db.doc(op.path), op.data, op.merge ? { merge: true } : {});
    }
    await batch.commit();
  }
}

function opsFor(result) {
  const h = `households/${result.householdId}`;
  const ops = [
    { path: h, data: result.household },
    ...result.collections.map((c) => ({ path: `${h}/collections/${c.id}`, data: c.data })),
    ...result.recipes.map((r) => ({ path: `${h}/recipes/${r.id}`, data: r.data })),
    ...result.plan.map((p) => ({ path: `${h}/plan/${p.id}`, data: p.data })),
    ...result.shoppingItems.map((s) => ({ path: `${h}/shoppingItems/${s.id}`, data: s.data })),
    { path: `users/${result.uid}`, data: result.user, merge: true },
    ...(result.otherUsers || []).map((o) => ({ path: `users/${o.uid}`, data: o.user, merge: true })),
  ];
  return ops;
}

async function countNew(db, householdId) {
  const h = db.doc(`households/${householdId}`);
  const out = {};
  for (const sub of ['recipes', 'collections', 'plan', 'shoppingItems']) {
    out[sub] = (await h.collection(sub).count().get()).data().count;
  }
  return out;
}

// ---- Main -------------------------------------------------------------------

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const credential = args.key
    ? cert(JSON.parse(readFileSync(args.key, 'utf8')))
    : applicationDefault();
  initializeApp({ credential, projectId: args.project });
  const db = getFirestore();
  const auth = getAuth();
  const now = new Date();
  const stamp = now.toISOString().replace(/[:.]/g, '-');
  mkdirSync(args.out, { recursive: true });

  console.log(`${args.write ? 'WRITING' : 'DRY RUN'} against project ${args.project}` +
    (process.env.FIRESTORE_EMULATOR_HOST ? ` (emulator ${process.env.FIRESTORE_EMULATOR_HOST})` : ''));

  // 1. Read and back up every old document.
  const legacy = {};
  for (const name of LEGACY) {
    const snap = await db.collection(name).get();
    legacy[name] = snap.docs.map((d) => ({ id: d.id, data: d.data() }));
  }
  const backupPath = join(args.out, `backup-legacy-${stamp}.json`);
  writeFileSync(backupPath, JSON.stringify(plain(legacy), null, 2));
  console.log(`Backed up ${LEGACY.map((n) => `${legacy[n].length} ${n}`).join(', ')} to ${backupPath}`);

  // 2. Group by owner.
  const byUser = new Map();
  const bucket = (uid) => {
    if (!byUser.has(uid)) byUser.set(uid, { meals: [], categories: [], scheduled: [], shopping: [] });
    return byUser.get(uid);
  };
  const ownerless = [];
  const ownerOf = new Map(); // "collection/id" -> uid or null
  const group = (name, key) => {
    for (const doc of legacy[name]) {
      const uid = doc.data.userId ?? doc.data.meal?.userId;
      ownerOf.set(`${name}/${doc.id}`, uid ?? null);
      if (!uid) ownerless.push(`${name}/${doc.id}`);
      else bucket(uid)[key].push(doc);
    }
  };
  group('meals', 'meals');
  group('categories', 'categories');
  group('scheduledMeals', 'scheduled');
  group('ingredients', 'shopping');

  const profiles = await listAllUsers(auth);
  for (const uid of profiles.keys()) bucket(uid); // accounts with no data still get a household

  // 3. Convert.
  // Which accounts to keep: those named with --merge / --only, else everyone.
  const listed = new Set([...args.merge.flat(), ...(args.only ? [args.only] : [])]);
  let uids = [...byUser.keys()];
  if (listed.size) uids = uids.filter((u) => listed.has(u));

  const results = [];
  const skipped = [];
  const handled = new Set();
  const convert = (uid) => convertUser({
    uid, profile: profiles.get(uid), ...byUser.get(uid), now, timeZone: TIME_ZONE,
  });

  for (const groupUids of args.merge) {
    const missing = groupUids.filter((u) => !byUser.has(u));
    if (missing.length) throw new Error(`--merge: no account or data for ${missing.join(', ')}`);
    groupUids.forEach((u) => handled.add(u));
    if (args.only && !groupUids.includes(args.only)) continue;
    results.push(mergeUsers(groupUids.map(convert)));
  }
  for (const uid of uids) {
    if (!handled.has(uid)) results.push(convert(uid));
  }

  // Don't migrate an account twice unless asked.
  const toWrite = [];
  for (const r of results) {
    const allUids = r.mergedFrom ?? [r.uid];
    const already = [];
    for (const uid of allUids) {
      const snap = await db.doc(`users/${uid}`).get();
      if (snap.exists && snap.get('migratedAt')) already.push(uid);
    }
    if (already.length && !args.force) skipped.push({ uids: allUids, reason: `already migrated: ${already.join(', ')}` });
    else toWrite.push(r);
  }

  // Old documents of accounts not being kept (only with --delete-unlisted).
  const toDelete = args.deleteUnlisted
    ? [...ownerOf.entries()].filter(([, uid]) => !uid || !listed.has(uid)).map(([path]) => path)
    : [];
  const deleteSummary = {};
  for (const path of toDelete) {
    const uid = ownerOf.get(path) ?? '(no owner)';
    deleteSummary[uid] = (deleteSummary[uid] ?? 0) + 1;
  }

  // 4. Report.
  const report = {
    toDelete: { total: toDelete.length, byAccount: deleteSummary, paths: toDelete },
    mode: args.write ? 'write' : 'dry-run',
    project: args.project,
    ranAt: now.toISOString(),
    backup: backupPath,
    ownerlessDocuments: ownerless,
    skipped,
    accounts: toWrite.map((r) => ({
      uids: r.mergedFrom ?? [r.uid],
      names: Object.values(r.household.memberNames),
      household: r.householdId,
      ...r.stats,
      warnings: r.warnings,
      sampleRecipe: r.recipes[0]?.data ?? null,
    })),
  };
  const reportPath = join(args.out, `report-${stamp}.json`);
  writeFileSync(reportPath, JSON.stringify(report, null, 2));

  console.log('\nAccount(s)                     Recipes  Collections  Plan  Shopping  Photos dropped  Warnings');
  for (const a of report.accounts) {
    const label = a.names.join(' + ').padEnd(30).slice(0, 30);
    console.log(`${label} ${String(a.recipes).padStart(7)}  ${String(a.collections).padStart(11)}  ${String(a.planEntries).padStart(4)}  ${String(a.shoppingItems).padStart(8)}  ${String(a.photosDropped).padStart(14)}  ${String(a.warnings.length).padStart(8)}`);
  }
  for (const s of skipped) console.log(`Skipped ${s.uids.join(' + ')}: ${s.reason} (use --force to redo)`);
  if (listed.size) {
    const notKept = [...byUser.keys()].filter((u) => !listed.has(u));
    if (notKept.length) console.log(`Not migrated (not listed): ${notKept.join(', ')}`);
  }
  if (ownerless.length && !args.deleteUnlisted) console.log(`${ownerless.length} old document(s) have no userId and were ignored; see the report.`);
  if (toDelete.length) {
    console.log(`\nTo delete from the old collections: ${toDelete.length} document(s)`);
    for (const [uid, n] of Object.entries(deleteSummary)) console.log(`  ${uid}: ${n}`);
    console.log(args.write
      ? 'These are deleted after the migration below succeeds.'
      : 'Dry run: nothing deleted. The full list is in the report.');
  }
  console.log(`\nFull report: ${reportPath}`);

  // 5. Write and verify.
  if (!args.write) {
    console.log('Dry run: nothing was written. Re-run with --write when the report looks right.');
    return;
  }
  let allOk = true;
  for (const r of toWrite) {
    await writeAll(db, opsFor(r));
    const counts = await countNew(db, r.householdId);
    const ok = counts.recipes >= r.stats.recipes && counts.plan >= r.stats.planEntries &&
      counts.collections >= r.stats.collections && counts.shoppingItems >= r.stats.shoppingItems;
    console.log(`${ok ? 'OK' : 'MISMATCH'} ${r.householdId}: ${JSON.stringify(counts)}`);
    if (!ok) allOk = false;
  }
  if (!allOk) {
    process.exitCode = 1;
    if (toDelete.length) console.log('Migration had a mismatch, so nothing was deleted.');
    return;
  }

  // 6. Delete old documents of unlisted accounts. The backup file above still
  //    has every one of them.
  if (toDelete.length) {
    for (let i = 0; i < toDelete.length; i += 400) {
      const batch = db.batch();
      for (const path of toDelete.slice(i, i + 400)) batch.delete(db.doc(path));
      await batch.commit();
    }
    console.log(`Deleted ${toDelete.length} old document(s). They are still in ${backupPath}.`);
  }
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
