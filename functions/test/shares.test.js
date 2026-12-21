import { test } from 'node:test';
import assert from 'node:assert/strict';

// shares.js needs firebase-admin, so these run once npm install has.
let mod;
try {
  mod = await import('../lib/shares.js');
} catch {
  mod = null;
}

test('share ids are 12 unguessable characters', { skip: !mod && 'run npm install first' }, () => {
  const seen = new Set();
  for (let i = 0; i < 500; i++) {
    const id = mod.newShareId();
    assert.match(id, /^[A-Za-z0-9]{12}$/);
    seen.add(id);
  }
  assert.equal(seen.size, 500);
});

test('a share leaves household things behind', { skip: !mod && 'run npm install first' }, () => {
  const out = mod.shareableFields({
    title: 'Tacos',
    ingredients: [{ id: 'i1', raw: '1 lb beef' }],
    steps: [],
    favorite: true,
    collectionIds: ['c1'],
    notes: 'ours',
    timesCooked: 4,
    servings: null,
  });
  assert.deepEqual(Object.keys(out).sort(), ['ingredients', 'steps', 'title']);
});
