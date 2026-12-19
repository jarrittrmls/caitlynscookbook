// Reads a recipe out of a web page's HTML. Most recipe sites publish
// schema.org Recipe data as JSON-LD for search engines; that is read first.
// Older pages mark up the recipe with microdata (itemprop="..."), which is
// the fallback. Nothing here touches the network, so it can be tested alone.

/** @typedef {{text: string, section?: string}} Step */
/**
 * @typedef {object} ParsedRecipe
 * @property {string} title
 * @property {string=} description
 * @property {number=} servings
 * @property {number=} prepMinutes
 * @property {number=} cookMinutes
 * @property {string[]} ingredients   lines as written; "Section:" lines start a section
 * @property {Step[]} steps
 * @property {string=} imageUrl
 * @property {string=} sourceName
 * @property {string} sourceUrl
 */

const ENTITIES = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', ndash: '–',
  mdash: '—', hellip: '…', rsquo: '’', lsquo: '‘', rdquo: '”', ldquo: '“',
  frac12: '½', frac14: '¼', frac34: '¾', frac13: '⅓', frac23: '⅔',
  frac18: '⅛', deg: '°', times: '×', eacute: 'é', egrave: 'è', ntilde: 'ñ',
  uuml: 'ü', ouml: 'ö', auml: 'ä', ccedil: 'ç', reg: '®', trade: '™', copy: '©',
};

export function decodeEntities(s) {
  return s.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+\d*);/gi, (m, code) => {
    if (code[0] === '#') {
      const n = code[1] === 'x' || code[1] === 'X'
        ? parseInt(code.slice(2), 16)
        : parseInt(code.slice(1), 10);
      try { return String.fromCodePoint(n); } catch { return m; }
    }
    return ENTITIES[code.toLowerCase()] ?? m;
  });
}

/** Plain text from a bit of HTML: tags dropped, entities decoded, spaces tidied. */
export function clean(value) {
  if (value == null) return '';
  let s = String(value);
  s = s.replace(/<br\s*\/?>/gi, '\n').replace(/<\/(p|li|div)>/gi, '\n');
  s = s.replace(/<[^>]*>/g, ' ');
  // Some sites encode twice ("&amp;frac12;").
  s = decodeEntities(decodeEntities(s));
  return s
    .split('\n')
    .map((l) => l.replace(/[ \t\u00a0]+/g, ' ').replace(/ ([.,;:!?)])/g, '$1').trim())
    .filter(Boolean)
    .join('\n');
}

/** ISO 8601 durations ("PT1H30M", "P0DT0H45M") as minutes. */
export function isoMinutes(value) {
  if (typeof value !== 'string') return undefined;
  const m = value.trim().match(
    /^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$/i,
  );
  if (!m) return undefined;
  const [, d, h, min, s] = m.map((x) => (x ? Number(x) : 0));
  const total = Math.round(d * 1440 + h * 60 + min + s / 60);
  return total > 0 ? total : undefined;
}

/** "4 servings", ["6", "6 slices"], 8, "Serves 4-6" → the first number. */
export function servingsFrom(value) {
  const list = Array.isArray(value) ? value : [value];
  for (const v of list) {
    if (typeof v === 'number' && v > 0) return v;
    if (typeof v === 'string') {
      const m = v.match(/(\d+(?:\.\d+)?)/);
      if (m && Number(m[1]) > 0) return Number(m[1]);
    }
  }
  return undefined;
}

function typesOf(node) {
  const t = node?.['@type'];
  return (Array.isArray(t) ? t : [t]).filter(Boolean).map((x) => String(x).toLowerCase());
}

/** Finds the first schema.org Recipe in parsed JSON-LD, however it is nested. */
export function findRecipeNode(data, depth = 0) {
  if (!data || typeof data !== 'object' || depth > 8) return undefined;
  if (Array.isArray(data)) {
    for (const item of data) {
      const found = findRecipeNode(item, depth + 1);
      if (found) return found;
    }
    return undefined;
  }
  if (typesOf(data).some((t) => t === 'recipe' || t.endsWith('/recipe'))) return data;
  for (const key of ['@graph', 'mainEntity', 'mainEntityOfPage', 'itemListElement', 'item']) {
    const found = findRecipeNode(data[key], depth + 1);
    if (found) return found;
  }
  return undefined;
}

function imageFrom(value) {
  if (!value) return undefined;
  if (typeof value === 'string') return value;
  if (Array.isArray(value)) {
    // Prefer the widest image when sizes are given; else the first.
    const withSize = value.filter((v) => v && typeof v === 'object' && v.width);
    if (withSize.length) {
      withSize.sort((a, b) => Number(b.width) - Number(a.width));
      return imageFrom(withSize[0]);
    }
    for (const v of value) {
      const url = imageFrom(v);
      if (url) return url;
    }
    return undefined;
  }
  if (typeof value === 'object') return imageFrom(value.url ?? value.contentUrl ?? value['@id']);
  return undefined;
}

/** recipeInstructions in any of its shapes → steps with optional sections. */
export function stepsFrom(value, section) {
  /** @type {Step[]} */
  const out = [];
  const add = (text) => {
    for (const line of clean(text).split('\n')) {
      const t = line.replace(/^(step\s*)?\d+[.):]\s+/i, '').trim();
      if (t) out.push(section ? { text: t, section } : { text: t });
    }
  };
  if (!value) return out;
  if (typeof value === 'string') {
    // One block of text: split on line breaks, else on sentences ending a step.
    const text = clean(value);
    if (text.includes('\n')) add(text);
    else add(text.replace(/(\.)\s+(?=\d+[.)]\s)/g, '$1\n'));
    return out;
  }
  if (Array.isArray(value)) {
    for (const v of value) out.push(...stepsFrom(v, section));
    return out;
  }
  if (typeof value === 'object') {
    const types = typesOf(value);
    if (types.includes('howtosection')) {
      const name = clean(value.name) || section;
      out.push(...stepsFrom(value.itemListElement ?? value.steps, name));
      return out;
    }
    if (value.itemListElement) {
      out.push(...stepsFrom(value.itemListElement, section));
      return out;
    }
    add(value.text ?? value.name ?? '');
  }
  return out;
}

function ingredientsFrom(value) {
  const list = Array.isArray(value) ? value : value ? [value] : [];
  const out = [];
  for (const v of list) {
    const text = typeof v === 'object' && v ? (v.text ?? v.name ?? '') : v;
    for (const line of clean(text).split('\n')) {
      if (line) out.push(line);
    }
  }
  return out;
}

function jsonLdBlocks(html) {
  const blocks = [];
  const re = /<script[^>]*type\s*=\s*["']?application\/ld\+json["']?[^>]*>([\s\S]*?)<\/script>/gi;
  let m;
  while ((m = re.exec(html))) {
    const raw = m[1].trim().replace(/^<!\[CDATA\[|\]\]>$/g, '');
    try {
      blocks.push(JSON.parse(raw));
    } catch {
      // Some sites leave raw line breaks inside strings; try once more.
      try { blocks.push(JSON.parse(raw.replace(/[\r\n\t]+/g, ' '))); } catch { /* skip */ }
    }
  }
  return blocks;
}

function metaContent(html, key) {
  const re = new RegExp(
    `<meta[^>]+(?:property|name)\\s*=\\s*["']${key}["'][^>]*>`, 'i',
  );
  const tag = html.match(re)?.[0];
  const content = tag?.match(/content\s*=\s*("([^"]*)"|'([^']*)')/i);
  const v = content ? (content[2] ?? content[3]) : undefined;
  return v ? clean(v) : undefined;
}

/** Text of every element carrying itemprop="name" (microdata fallback). */
function itemprops(html, names) {
  const out = [];
  const re = new RegExp(
    `<([a-z0-9]+)[^>]*itemprop\\s*=\\s*["'](?:${names.join('|')})["'][^>]*>([\\s\\S]*?)<\\/\\1>`,
    'gi',
  );
  let m;
  while ((m = re.exec(html))) out.push(m[2]);
  return out;
}

function siteNameFrom(html, url) {
  const og = metaContent(html, 'og:site_name');
  if (og) return og;
  try {
    return new URL(url).hostname.replace(/^www\./, '');
  } catch {
    return undefined;
  }
}

function absolute(url, base) {
  if (!url) return undefined;
  try {
    const u = new URL(url, base);
    return u.protocol === 'http:' || u.protocol === 'https:' ? u.toString() : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Pulls a recipe out of [html]. Returns null when the page has no recipe in
 * it that we can read (no ingredients and no steps).
 * @returns {ParsedRecipe | null}
 */
export function extractRecipe(html, url) {
  let node;
  for (const block of jsonLdBlocks(html)) {
    node = findRecipeNode(block);
    if (node) break;
  }

  /** @type {ParsedRecipe} */
  let recipe;
  if (node) {
    recipe = {
      title: clean(node.name ?? node.headline),
      description: clean(node.description) || undefined,
      servings: servingsFrom(node.recipeYield ?? node.yield),
      prepMinutes: isoMinutes(node.prepTime),
      cookMinutes: isoMinutes(node.cookTime),
      ingredients: ingredientsFrom(node.recipeIngredient ?? node.ingredients),
      steps: stepsFrom(node.recipeInstructions),
      imageUrl: imageFrom(node.image ?? node.thumbnailUrl),
      sourceUrl: url,
    };
    if (!recipe.cookMinutes && !recipe.prepMinutes) {
      recipe.cookMinutes = isoMinutes(node.totalTime);
    }
  } else {
    recipe = {
      title: clean(itemprops(html, ['name'])[0] ?? ''),
      ingredients: itemprops(html, ['recipeIngredient', 'ingredients'])
        .flatMap((x) => clean(x).split('\n'))
        .filter(Boolean),
      steps: stepsFrom(itemprops(html, ['recipeInstructions']).join('\n')),
      sourceUrl: url,
    };
  }

  if (!recipe.ingredients.length && !recipe.steps.length) return null;

  recipe.title ||= metaContent(html, 'og:title')
    || clean(html.match(/<title[^>]*>([\s\S]*?)<\/title>/i)?.[1] ?? '')
    || 'Imported recipe';
  recipe.imageUrl = absolute(recipe.imageUrl ?? metaContent(html, 'og:image'), url);
  recipe.sourceName = siteNameFrom(html, url);
  recipe.description = recipe.description?.slice(0, 600);
  // Keep a sane size: some pages repeat the recipe many times.
  recipe.ingredients = recipe.ingredients.slice(0, 150);
  recipe.steps = recipe.steps.slice(0, 100);
  return recipe;
}
