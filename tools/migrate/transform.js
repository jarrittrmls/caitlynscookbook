// Pure conversion from the old app's data (schema v1) to the household model
// (schema v2). No Firebase imports, so it can be unit-tested with plain Node.
//
// Old collections, all top-level and keyed by a `userId` field:
//   meals          { mealid?, title, imageUrl, recipeUrl, ingredients[], instructions,
//                    duration, complexity, affordability, isGlutenFree, isLactoseFree,
//                    isVegan, isVegetarian, categories[{catid,title,color}], userId }
//   categories     { catid, title, color (hex string), userId }
//   scheduledMeals { scheduledMealId, day (Timestamp), meal{...copy, mealid = meals doc id}, userId }
//   ingredients    { title, measurement ("Measurement.cup"), quantity, userId }  <- shopping list

const UNIT_FROM_MEASUREMENT = {
  cup: 'cup', pint: 'pint', quart: 'quart', gallon: 'gallon', ounce: 'oz',
  tablespoon: 'tbsp', teaspoon: 'tsp', gram: 'g', liter: 'l', milliliter: 'ml',
  dash: 'dash', pinch: 'pinch', slice: 'slice', clove: 'clove', piece: 'piece',
  bunch: 'bunch', serving: 'serving',
  // No unit: sizes become a note ("2 onions, large"), "other" is just a count.
  small: null, medium: null, large: null, other: null,
};
const SIZES = new Set(['small', 'medium', 'large']);

// [singular, plural] as the app shows them (lib/core/units/units.dart).
const UNIT_LABELS = {
  cup: ['cup', 'cups'], pint: ['pint', 'pints'], quart: ['quart', 'quarts'],
  gallon: ['gallon', 'gallons'], oz: ['oz', 'oz'], tbsp: ['tbsp', 'tbsp'],
  tsp: ['tsp', 'tsp'], g: ['g', 'g'], l: ['l', 'l'], ml: ['ml', 'ml'],
  dash: ['dash', 'dashes'], pinch: ['pinch', 'pinches'], slice: ['slice', 'slices'],
  clove: ['clove', 'cloves'], piece: ['piece', 'pieces'], bunch: ['bunch', 'bunches'],
  serving: ['serving', 'servings'],
};

const DIFFICULTY = { easy: 'easy', challenging: 'medium', hard: 'hard' };
const COST = { affordable: 1, pricey: 2, luxurious: 3 };

// ---- Food keys (same rules as lib/core/ingredients/ingredient_parser.dart) --

const DESCRIPTORS = new Set(('fresh freshly chopped finely roughly coarsely diced minced sliced ' +
  'thinly thickly grated shredded crushed peeled seeded deveined boneless skinless large ' +
  'medium small extra big ripe softened melted cold warm hot room temperature packed ' +
  'lightly firmly heaping level divided optional plus more for to taste about of the and ' +
  'or organic raw uncooked drained rinsed trimmed halved quartered cubed julienned beaten ' +
  'whisked sifted all purpose unsalted salted kosher sea flaky table virgin good quality ' +
  'whole cut into pieces inch cm').split(' '));
const IRREGULAR = {
  leaves: 'leaf', halves: 'half', loaves: 'loaf', knives: 'knife', cookies: 'cookie',
  brownies: 'brownie', smoothies: 'smoothie', calories: 'calorie',
};
const KEEP = new Set(('molasses hummus couscous asparagus swiss grits citrus octopus ' +
  'lettuce cheese rice juice sauce spice').split(' '));

export function singularize(w) {
  if (IRREGULAR[w]) return IRREGULAR[w];
  if (w.length <= 3 || KEEP.has(w)) return w;
  if (w.endsWith('ies')) return w.slice(0, -3) + 'y';
  if (w.endsWith('oes')) return w.slice(0, -2);
  for (const end of ['ches', 'shes', 'xes', 'sses', 'zes']) {
    if (w.endsWith(end)) return w.slice(0, -2);
  }
  if (w.endsWith('s') && !w.endsWith('ss') && !w.endsWith('us') && !w.endsWith('is')) {
    return w.slice(0, -1);
  }
  return w;
}

export function foodKeyFor(name) {
  const cleaned = name.toLowerCase().replace(/[^\p{L}\s\-']/gu, ' ');
  const words = cleaned
    .split(/[\s-]+/)
    .map((w) => w.replace(/'/g, ''))
    .filter((w) => w && !DESCRIPTORS.has(w));
  if (!words.length) return name.toLowerCase().trim();
  words[words.length - 1] = singularize(words[words.length - 1]);
  return words.join(' ');
}

// ---- Small helpers ----------------------------------------------------------

const FRACTIONS = [[0, ''], [1 / 8, '⅛'], [1 / 4, '¼'], [1 / 3, '⅓'], [3 / 8, '⅜'], [1 / 2, '½'],
  [5 / 8, '⅝'], [2 / 3, '⅔'], [3 / 4, '¾'], [7 / 8, '⅞'], [1, '']];

export function formatQuantity(v) {
  if (v >= 10) return String(Math.round(v));
  const whole = Math.floor(v);
  const frac = v - whole;
  let best = FRACTIONS[0];
  let diff = Infinity;
  for (const f of FRACTIONS) {
    const d = Math.abs(frac - f[0]);
    if (d < diff) { diff = d; best = f; }
  }
  if (diff > 0.04) return String(Number(v.toFixed(1)));
  const w = best[0] === 1 ? whole + 1 : whole;
  return w === 0 ? (best[1] || String(Number(v.toFixed(2)))) : `${w}${best[1]}`;
}

/** "Measurement.tablespoon" -> "tablespoon" */
function measurementName(value) {
  if (typeof value !== 'string') return null;
  return value.startsWith('Measurement.') ? value.slice('Measurement.'.length) : value;
}

/** "Complexity.easy" or "easy" -> "easy" */
function enumName(value) {
  if (typeof value !== 'string') return null;
  const dot = value.indexOf('.');
  return dot >= 0 ? value.slice(dot + 1) : value;
}

/** Old colours are hex strings from Color.value.toRadixString(16), e.g. "ffff9800". */
export function parseColor(value) {
  const fallback = 0xFFF3C9A8;
  if (typeof value !== 'string' || !/^[0-9a-f]{1,8}$/i.test(value)) return fallback;
  let n = parseInt(value, 16);
  if (value.length <= 6) n += 0xFF000000; // no alpha: make it opaque
  return n;
}

/** A Timestamp-like value as "YYYY-MM-DD" in the given time zone. */
export function dateKeyIn(value, timeZone) {
  const date = value && typeof value.toDate === 'function' ? value.toDate() : new Date(value);
  if (Number.isNaN(date.getTime())) return null;
  // en-CA formats as YYYY-MM-DD.
  return new Intl.DateTimeFormat('en-CA', {
    timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
  }).format(date);
}

/** Splits the old single instructions string into steps. */
export function splitInstructions(text) {
  if (typeof text !== 'string') return [];
  const lines = text
    .split(/\r?\n/)
    .map((l) => l.replace(/^\s*(step\s*)?\d+\s*[.):\-]\s*/i, '').trim())
    .filter(Boolean);
  return lines.map((t, i) => ({ id: `s${i + 1}`, text: t }));
}

function compact(obj) {
  return Object.fromEntries(Object.entries(obj).filter(([, v]) => v !== null && v !== undefined));
}

/**
 * One old ingredient ({title, measurement, quantity}) -> new ingredient map.
 * `warnings` collects anything that couldn't be mapped cleanly.
 */
export function convertIngredient(old, id, warnings) {
  const title = (typeof old?.title === 'string' ? old.title : '').trim();
  const m = measurementName(old?.measurement);
  let unit = null;
  let note = null;
  if (m && Object.hasOwn(UNIT_FROM_MEASUREMENT, m)) {
    unit = UNIT_FROM_MEASUREMENT[m];
    if (SIZES.has(m)) note = m;
  } else if (m) {
    warnings.push(`Unknown measurement "${old.measurement}" on "${title}"`);
  }
  const q = typeof old?.quantity === 'number' && old.quantity > 0 ? old.quantity : null;
  const label = unit ? UNIT_LABELS[unit][q !== null && q > 1 ? 1 : 0] : null;
  const raw = [q !== null ? formatQuantity(q) : null, note, label, title].filter(Boolean).join(' ');
  if (!title) warnings.push('Ingredient with no name was dropped');
  return title
    ? compact({ id, raw, quantity: q, unit, name: title, note, foodKey: foodKeyFor(title) })
    : null;
}

// ---- Per-user conversion ----------------------------------------------------

/**
 * @param {object} p
 * @param {string} p.uid
 * @param {{displayName?: string, email?: string}} p.profile  from Firebase Auth
 * @param {Array<{id: string, data: object}>} p.meals
 * @param {Array<{id: string, data: object}>} p.categories
 * @param {Array<{id: string, data: object}>} p.scheduled
 * @param {Array<{id: string, data: object}>} p.shopping
 * @param {Date} p.now
 * @param {string} p.timeZone  e.g. "America/Los_Angeles"
 */
export function convertUser({ uid, profile, meals, categories, scheduled, shopping, now, timeZone }) {
  const warnings = [];
  const name = (profile?.displayName || '').trim()
    || (profile?.email || '').split('@')[0]
    || 'Me';
  const householdId = `legacy-${uid}`;
  const today = dateKeyIn(now, timeZone);

  // Collections: from the categories collection, plus any category only
  // found embedded in a meal (e.g. deleted later).
  const collections = new Map(); // catid -> {id, data}
  const addCategory = (c) => {
    const catid = c?.catid;
    if (!catid || collections.has(catid)) return;
    collections.set(catid, {
      id: `legacy-${catid}`,
      data: { name: (c.title || 'Untitled').trim(), color: parseColor(c.color), sortOrder: collections.size },
    });
  };
  for (const c of categories) addCategory(c.data);
  for (const m of meals) for (const c of m.data.categories || []) addCategory(c);

  // Recipes
  const recipeIdByMeal = new Map();
  const recipes = [];
  let photosDropped = 0;
  for (const m of meals) {
    const d = m.data;
    const id = `legacy-${m.id}`;
    recipeIdByMeal.set(m.id, id);
    if (typeof d.imageUrl === 'string' && d.imageUrl && !d.imageUrl.includes('clipground')) {
      photosDropped++;
    }
    const ingredients = (d.ingredients || [])
      .map((ing, i) => convertIngredient(ing, `i${i + 1}`, warnings))
      .filter(Boolean);
    const difficulty = DIFFICULTY[enumName(d.complexity)] ?? null;
    const cost = COST[enumName(d.affordability)] ?? null;
    recipes.push({
      id,
      data: compact({
        title: (d.title || 'Untitled recipe').trim(),
        sourceUrl: typeof d.recipeUrl === 'string' && d.recipeUrl.trim() ? d.recipeUrl.trim() : null,
        cookMinutes: typeof d.duration === 'number' && d.duration > 0 ? Math.round(d.duration) : null,
        ingredients,
        steps: splitInstructions(d.instructions),
        collectionIds: (d.categories || [])
          .map((c) => collections.get(c?.catid)?.id)
          .filter((x, i, a) => x && a.indexOf(x) === i),
        tags: [],
        dietary: {
          glutenFree: d.isGlutenFree === true,
          dairyFree: d.isLactoseFree === true,
          vegan: d.isVegan === true,
          vegetarian: d.isVegetarian === true,
        },
        difficulty,
        cost,
        favorite: false,
        timesCooked: 0,
        createdBy: uid,
        legacyId: m.id,
        createdAt: now,
        updatedAt: now,
      }),
    });
  }

  // Plan entries; also count past ones as "times cooked".
  const plan = [];
  const perDay = new Map();
  const cooked = new Map(); // recipeId -> {count, last}
  let orphanedPlanEntries = 0;
  for (const s of scheduled) {
    const d = s.data;
    const date = dateKeyIn(d.day, timeZone);
    if (!date) {
      warnings.push(`Scheduled meal ${s.id} has no valid date and was skipped`);
      continue;
    }
    const mealId = d.meal?.mealid;
    const recipeId = mealId ? recipeIdByMeal.get(mealId) : undefined;
    const title = (d.meal?.title || 'Meal').trim();
    if (!recipeId) orphanedPlanEntries++;
    const order = perDay.get(date) ?? 0;
    perDay.set(date, order + 1);
    plan.push({
      id: `legacy-${s.id}`,
      data: compact({
        date,
        mealType: 'dinner',
        recipeId: recipeId ?? null,
        recipeTitle: recipeId ? title : null,
        note: recipeId ? null : title,
        sortOrder: order,
        addedBy: uid,
        addedByName: name,
      }),
    });
    if (recipeId && date < today) {
      const c = cooked.get(recipeId) ?? { count: 0, last: null };
      c.count++;
      if (!c.last || date > c.last) c.last = date;
      cooked.set(recipeId, c);
    }
  }
  for (const r of recipes) {
    const c = cooked.get(r.id);
    if (c) {
      r.data.timesCooked = c.count;
      const [y, mo, da] = c.last.split('-').map(Number);
      r.data.lastCookedAt = new Date(Date.UTC(y, mo - 1, da, 12));
    }
  }

  // Shopping list
  const shoppingItems = [];
  shopping.forEach((s, i) => {
    const ing = convertIngredient(s.data, s.id, warnings);
    if (!ing) return;
    shoppingItems.push({
      id: `legacy-${s.id}`,
      data: compact({
        name: ing.note ? `${ing.name} (${ing.note})` : ing.name,
        foodKey: ing.foodKey,
        aisle: 'Other',
        quantity: ing.quantity,
        unit: ing.unit,
        checked: false,
        manual: true,
        sources: [],
        sortOrder: i,
        updatedAt: now,
      }),
    });
  });

  return {
    uid,
    name,
    householdId,
    user: compact({
      displayName: name,
      email: profile?.email || '',
      householdId,
      units: 'us',
      schemaVersion: 2,
      migratedAt: now,
    }),
    household: {
      name: 'Our kitchen',
      ownerUid: uid,
      memberUids: [uid],
      memberNames: { [uid]: name },
      weekStartsOn: 7,
      mealTypes: ['breakfast', 'lunch', 'dinner', 'snack'],
      staples: [],
      aisleOverrides: {},
      createdAt: now,
    },
    recipes,
    collections: [...collections.values()],
    plan,
    shoppingItems,
    stats: {
      recipes: recipes.length,
      collections: collections.size,
      planEntries: plan.length,
      shoppingItems: shoppingItems.length,
      photosDropped,
      orphanedPlanEntries,
    },
    warnings,
  };
}

// ---- Merging several accounts into one household ----------------------------

function recipeFingerprint(r) {
  const keys = (r.data.ingredients || []).map((i) => i.foodKey).sort().join(',');
  return `${r.data.title.toLowerCase().trim()}|${keys}`;
}

/**
 * Puts several converted users into the first one's household. Exact
 * duplicate recipes (same title and ingredients) and same-named collections
 * are kept once; plan entries are re-pointed at the kept copy.
 */
export function mergeUsers(converted) {
  if (converted.length < 2) return converted[0];
  const [primary, ...others] = converted;
  const out = structuredClone(primary);
  out.mergedFrom = converted.map((c) => c.uid);

  const collectionByName = new Map(out.collections.map((c) => [c.data.name.toLowerCase(), c.id]));
  const recipeByPrint = new Map(out.recipes.map((r) => [recipeFingerprint(r), r.id]));
  let duplicateRecipes = 0;

  for (const other of others) {
    out.household.memberUids.push(other.uid);
    out.household.memberNames[other.uid] = other.name;

    const collectionMap = new Map();
    for (const c of other.collections) {
      const key = c.data.name.toLowerCase();
      if (collectionByName.has(key)) {
        collectionMap.set(c.id, collectionByName.get(key));
      } else {
        out.collections.push({ ...c, data: { ...c.data, sortOrder: out.collections.length } });
        collectionByName.set(key, c.id);
        collectionMap.set(c.id, c.id);
      }
    }

    const recipeMap = new Map();
    for (const r of other.recipes) {
      const print = recipeFingerprint(r);
      if (recipeByPrint.has(print)) {
        recipeMap.set(r.id, recipeByPrint.get(print));
        duplicateRecipes++;
        continue;
      }
      const ids = (r.data.collectionIds || []).map((id) => collectionMap.get(id) ?? id);
      out.recipes.push({ ...r, data: { ...r.data, collectionIds: [...new Set(ids)] } });
      recipeByPrint.set(print, r.id);
      recipeMap.set(r.id, r.id);
    }

    for (const p of other.plan) {
      const rid = p.data.recipeId ? recipeMap.get(p.data.recipeId) : undefined;
      out.plan.push({ ...p, data: { ...p.data, ...(rid ? { recipeId: rid } : {}) } });
    }
    out.shoppingItems.push(...other.shoppingItems);
    out.warnings.push(...other.warnings);
  }

  out.otherUsers = others.map((o) => ({
    uid: o.uid,
    user: { ...o.user, householdId: out.householdId },
  }));
  out.stats = {
    recipes: out.recipes.length,
    collections: out.collections.length,
    planEntries: out.plan.length,
    shoppingItems: out.shoppingItems.length,
    photosDropped: converted.reduce((n, c) => n + c.stats.photosDropped, 0),
    orphanedPlanEntries: converted.reduce((n, c) => n + c.stats.orphanedPlanEntries, 0),
    duplicateRecipesSkipped: duplicateRecipes,
  };
  return out;
}
