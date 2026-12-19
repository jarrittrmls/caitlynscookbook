# Cloud Functions

- `importRecipe`: link import (below).
- `joinHousehold`, `leaveHousehold`, `removeMember`: change who is in a
  household. The security rules never let the app do this itself, so nobody
  can add themselves to someone else's household; an invite code is needed.
  Codes are single-use and expire after 7 days. Someone who joins while alone
  in their own household brings its recipes and collections along.

## Link import

`importRecipe` reads a recipe from a web page for the app's **Import** buttons.
It reads the schema.org recipe data most recipe sites publish (JSON-LD, or
microdata on older pages), and saves the site's photo to Cloud Storage in the
same sizes the app uses. It needs no AI and no outside service.

It only opens public web addresses, follows at most 5 redirects, gives up
after 12 seconds and refuses pages over 5 MB, so a pasted link can't be used to
reach anything private.

## Setup (once)

Needs Node 22 (`node -v`).

```powershell
cd functions
npm install
npm test
```

## Deploy

From the project folder:

```powershell
firebase deploy --only functions
```

The first deploy turns on a few Google Cloud APIs and can take a few minutes.
On the Blaze plan the free tier covers this app's use many times over.

## Importing the old link-only recipes

`scripts/reimport.js` imports every recipe that is only a title and a link.
It keeps the title, collections, favorites and notes, and only fills empty
fields. It uses the migration service-account key.

```powershell
cd functions
node scripts/reimport.js --key ..\tools\migrate\service-account.json --limit 5
```

That dry run reads 5 websites and writes nothing. When the output looks
right, import them all:

```powershell
node scripts/reimport.js --key ..\tools\migrate\service-account.json --write
```

A report goes to `functions/out/` listing each recipe and why any failed
(the site blocked the request, the page is gone, or it has no recipe data).
Those can be filled in by hand in the app, or tried again with its
**Import recipe** button. Running the script again only touches recipes
that are still link-only.
