import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  convertIngredient, convertUser, dateKeyIn, foodKeyFor, mergeUsers, parseColor,
  splitInstructions,
} from './transform.js';

const ts = (iso) => ({ toDate: () => new Date(iso) });
const now = new Date('2026-12-18T20:00:00Z');
const tz = 'America/Los_Angeles';

const meal = {
  id: 'm1',
  data: {
    mealid: null,
    title: 'Chicken tikka masala ',
    imageUrl: '/data/user/0/com.example.meals_app/cache/image_picker123.jpg',
    recipeUrl: 'https://example.com/tikka',
    ingredients: [
      { id: 'a', title: 'chicken thighs', measurement: 'Measurement.ounce', quantity: 24 },
      { id: 'b', title: 'garlic', measurement: 'Measurement.clove', quantity: 4 },
      { id: 'c', title: 'onion', measurement: 'Measurement.large', quantity: 1 },
      { id: 'd', title: 'yogurt', measurement: 'Measurement.cup', quantity: 1.5 },
      { id: 'e', title: 'mystery', measurement: 'Measurement.handful', quantity: 1 },
    ],
    instructions: '1. Marinate the chicken.\n\n2) Broil it.\nStep 3: Simmer the sauce.',
    duration: 45,
    complexity: 'Complexity.challenging',
    affordability: 'Affordability.pricey',
    isGlutenFree: true,
    isLactoseFree: false,
    isVegan: false,
    isVegetarian: false,
    categories: [{ catid: 'cat1', title: 'Dinner', color: 'ffff9800' }],
    userId: 'u1',
  },
};

test('ingredients map from the old enum strings', () => {
  const w = [];
  assert.deepEqual(convertIngredient(meal.data.ingredients[0], 'i1', w), {
    id: 'i1', raw: '24 oz chicken thighs', quantity: 24, unit: 'oz',
    name: 'chicken thighs', foodKey: 'chicken thigh',
  });
  assert.equal(convertIngredient(meal.data.ingredients[1], 'i2', w).raw, '4 cloves garlic');
  const onion = convertIngredient(meal.data.ingredients[2], 'i3', w);
  assert.equal(onion.unit, undefined);
  assert.equal(onion.note, 'large');
  assert.equal(onion.raw, '1 large onion');
  assert.equal(convertIngredient(meal.data.ingredients[3], 'i4', w).raw, '1½ cups yogurt');
  assert.equal(w.length, 0);
  convertIngredient(meal.data.ingredients[4], 'i5', w);
  assert.match(w[0], /Unknown measurement/);
});

test('helpers', () => {
  assert.equal(parseColor('ffff9800'), 0xffff9800);
  assert.equal(parseColor('ff9800'), 0xffff9800);
  assert.equal(parseColor(undefined), 0xFFF3C9A8);
  // 6 Jan 05:30 UTC is still 5 Jan in Los Angeles.
  assert.equal(dateKeyIn(ts('2026-01-06T05:30:00Z'), tz), '2026-01-05');
  assert.deepEqual(splitInstructions('1. Mix.\n\n2) Bake.').map((s) => s.text), ['Mix.', 'Bake.']);
  assert.equal(foodKeyFor('Fresh basil leaves'), 'basil leaf');
});

test('a whole user converts', () => {
  const out = convertUser({
    uid: 'u1',
    profile: { displayName: 'Caitlyn', email: 'c@example.com' },
    meals: [meal],
    categories: [{ id: 'docA', data: { catid: 'cat1', title: 'Dinner', color: 'ffff9800', userId: 'u1' } }],
    scheduled: [
      { id: 's1', data: { day: ts('2026-12-01T03:00:00Z'), meal: { mealid: 'm1', title: 'Chicken tikka masala' } } },
      { id: 's2', data: { day: ts('2026-12-25T02:00:00Z'), meal: { mealid: 'm1', title: 'Chicken tikka masala' } } },
      { id: 's3', data: { day: ts('2026-12-20T02:00:00Z'), meal: { mealid: 'gone', title: 'Old soup' } } },
    ],
    shopping: [{ id: 'x1', data: { title: 'milk', measurement: 'Measurement.gallon', quantity: 1 } }],
    now,
    timeZone: tz,
  });

  assert.equal(out.householdId, 'legacy-u1');
  assert.equal(out.user.householdId, 'legacy-u1');
  assert.deepEqual(out.household.memberUids, ['u1']);

  const r = out.recipes[0].data;
  assert.equal(r.title, 'Chicken tikka masala');
  assert.equal(r.sourceUrl, 'https://example.com/tikka');
  assert.equal(r.cookMinutes, 45);
  assert.equal(r.difficulty, 'medium');
  assert.equal(r.cost, 2);
  assert.equal(r.dietary.glutenFree, true);
  assert.deepEqual(r.collectionIds, ['legacy-cat1']);
  assert.deepEqual(r.steps.map((s) => s.text), ['Marinate the chicken.', 'Broil it.', 'Simmer the sauce.']);
  assert.equal(r.ingredients.length, 5);
  assert.equal(r.timesCooked, 1); // only the past entry counts
  assert.equal(r.photoPath, undefined);

  assert.equal(out.plan.length, 3);
  assert.equal(out.plan[0].data.date, '2026-11-30'); // 1 Dec 03:00 UTC = 30 Nov in LA
  assert.equal(out.plan[0].data.recipeId, 'legacy-m1');
  assert.equal(out.plan[2].data.note, 'Old soup');
  assert.equal(out.plan[2].data.recipeId, undefined);

  assert.equal(out.shoppingItems[0].data.unit, 'gallon');
  assert.equal(out.stats.photosDropped, 1);
  assert.equal(out.stats.orphanedPlanEntries, 1);
  assert.equal(out.warnings.length, 1);
});

test('merging two accounts keeps duplicates once', () => {
  const base = { categories: [], scheduled: [], shopping: [], now, timeZone: tz };
  const a = convertUser({ ...base, uid: 'a', profile: { displayName: 'A' }, meals: [meal] });
  const b = convertUser({
    ...base,
    uid: 'b',
    profile: { displayName: 'B' },
    meals: [{ ...meal, id: 'm9' }, { id: 'm10', data: { title: 'Tacos', ingredients: [], categories: [] } }],
    scheduled: [{ id: 'sb', data: { day: ts('2026-12-22T02:00:00Z'), meal: { mealid: 'm9', title: 'x' } } }],
  });
  const merged = mergeUsers([a, b]);
  assert.deepEqual(merged.household.memberUids, ['a', 'b']);
  assert.equal(merged.recipes.length, 2);
  assert.equal(merged.stats.duplicateRecipesSkipped, 1);
  assert.equal(merged.plan[0].data.recipeId, 'legacy-m1'); // re-pointed to A's copy
  assert.equal(merged.otherUsers[0].user.householdId, 'legacy-a');
  assert.equal(merged.collections.length, 1);
});
