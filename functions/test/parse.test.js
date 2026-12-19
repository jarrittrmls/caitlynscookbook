import { test } from 'node:test';
import assert from 'node:assert/strict';
import { clean, extractRecipe, isoMinutes, servingsFrom, stepsFrom } from '../lib/parse.js';

const page = (ld, extra = '') => `<!doctype html><html><head>
<title>Ignored title | Site</title>
<meta property="og:site_name" content="Sally&#39;s Kitchen">
<meta property="og:image" content="/img/og.jpg">
<script type="application/ld+json">${JSON.stringify(ld)}</script>${extra}
</head><body></body></html>`;

test('reads a JSON-LD recipe inside @graph', () => {
  const html = page({
    '@context': 'https://schema.org',
    '@graph': [
      { '@type': 'WebPage', name: 'page' },
      {
        '@type': ['Recipe', 'NewsArticle'],
        name: 'Chicken Tikka Masala',
        description: 'Creamy &amp; <b>rich</b>.',
        recipeYield: ['4', '4 servings'],
        prepTime: 'PT20M',
        cookTime: 'PT1H5M',
        image: [{ url: 'https://x.test/small.jpg', width: 300 }, { url: 'https://x.test/big.jpg', width: 1200 }],
        recipeIngredient: ['1 &frac12; lb chicken thighs', '2 cloves garlic'],
        recipeInstructions: [
          {
            '@type': 'HowToSection',
            name: 'Marinade',
            itemListElement: [{ '@type': 'HowToStep', text: 'Mix the yogurt.' }],
          },
          { '@type': 'HowToStep', text: '<p>Grill the chicken.</p>' },
        ],
      },
    ],
  });
  const r = extractRecipe(html, 'https://www.sallys.test/tikka');
  assert.equal(r.title, 'Chicken Tikka Masala');
  assert.equal(r.description, 'Creamy & rich.');
  assert.equal(r.servings, 4);
  assert.equal(r.prepMinutes, 20);
  assert.equal(r.cookMinutes, 65);
  assert.equal(r.imageUrl, 'https://x.test/big.jpg');
  assert.deepEqual(r.ingredients, ['1 ½ lb chicken thighs', '2 cloves garlic']);
  assert.deepEqual(r.steps, [
    { text: 'Mix the yogurt.', section: 'Marinade' },
    { text: 'Grill the chicken.' },
  ]);
  assert.equal(r.sourceName, "Sally's Kitchen");
});

test('instructions as one string, image from og:image, title fallback', () => {
  const html = page({
    '@type': 'Recipe',
    recipeIngredient: '2 cups flour',
    recipeInstructions: '1. Preheat oven. 2. Mix. 3. Bake.',
  });
  const r = extractRecipe(html, 'https://bakes.test/bread');
  assert.equal(r.title, 'Ignored title | Site');
  assert.deepEqual(r.steps.map((s) => s.text), ['Preheat oven.', 'Mix.', 'Bake.']);
  assert.equal(r.imageUrl, 'https://bakes.test/img/og.jpg');
});

test('microdata fallback and pages with no recipe', () => {
  const html = `<html><body>
    <h1 itemprop="name">Grandma's Soup</h1>
    <li itemprop="recipeIngredient">1 onion</li>
    <li itemprop="recipeIngredient">4 cups stock</li>
    <div itemprop="recipeInstructions"><p>Chop.</p><p>Simmer.</p></div>
  </body></html>`;
  const r = extractRecipe(html, 'https://www.soup.test/a');
  assert.equal(r.title, "Grandma's Soup");
  assert.deepEqual(r.ingredients, ['1 onion', '4 cups stock']);
  assert.deepEqual(r.steps.map((s) => s.text), ['Chop.', 'Simmer.']);
  assert.equal(r.sourceName, 'soup.test');
  assert.equal(extractRecipe('<html><p>No recipe</p></html>', 'https://a.test'), null);
});

test('helpers', () => {
  assert.equal(isoMinutes('PT1H30M'), 90);
  assert.equal(isoMinutes('P0DT0H45M'), 45);
  assert.equal(isoMinutes('PT0S'), undefined);
  assert.equal(isoMinutes('20 minutes'), undefined);
  assert.equal(servingsFrom('Serves 4-6'), 4);
  assert.equal(servingsFrom(8), 8);
  assert.equal(servingsFrom(undefined), undefined);
  assert.equal(clean('a&amp;amp;b &nbsp; c'), 'a&b c');
  assert.deepEqual(stepsFrom({ '@type': 'ItemList', itemListElement: ['Step 1: Boil.'] }), [{ text: 'Boil.' }]);
});
