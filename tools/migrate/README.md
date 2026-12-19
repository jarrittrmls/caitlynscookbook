# Data migration (old app to household model)

Copies each account's recipes, categories, planned meals and shopping list
from the old collections (`meals`, `categories`, `scheduledMeals`,
`ingredients`) into `users/{uid}` and `households/{hid}/...`. The old
collections are only read; nothing is changed or deleted.

## One-time setup

1. Install Node.js (LTS) if you haven't.
2. Firebase console > Project settings > Service accounts > **Generate new
   private key**. Save the file in this folder as `service-account.json`.
   It's in `.gitignore`; never commit it, and delete it after cutover.
3. In this folder: `npm install`

## Dry run (safe, writes nothing to Firebase)

```sh
node migrate.js --key service-account.json
```

This saves a full backup of the old data and a report in `out/`, then prints
a table per account. Send me the table and the report's `warnings`.

To put two accounts in one household (they then share every recipe, the
plan and the list; exact duplicate recipes are kept once):

```sh
node migrate.js --key service-account.json --merge UID_A,UID_B
```

The first account's household is kept. Find uids in Firebase console >
Authentication. When you name accounts with `--merge` (or `--only`), only
those accounts are migrated.

To also delete the old documents of every other account (test accounts) and
of no account, add `--delete-unlisted`. In a dry run it only lists them; with
`--write` it deletes them after the migration has been verified. They stay in
the backup file in `out/`, but are otherwise gone for good.

## Real run (phase 9, at cutover)

```sh
node migrate.js --key service-account.json --merge UID_A,UID_B --delete-unlisted --write
```

It checks the written counts and prints OK or MISMATCH per household. Running
it again skips accounts that already have `migratedAt`; add `--force` to redo
one (documents are overwritten in place, not duplicated).

## Tests

```sh
npm test
```
