/// Store aisles, in the order the list shows them.
const kAisles = [
  'Produce',
  'Meat & Seafood',
  'Dairy & Eggs',
  'Bakery',
  'Pantry',
  'Baking & Spices',
  'Frozen',
  'Drinks',
  'Household',
  'Other',
];

const _keywords = <String, List<String>>{
  'Produce': [
    'apple', 'avocado', 'banana', 'basil', 'bean sprout', 'bell pepper', 'berry',
    'blueberry', 'broccoli', 'brussels sprout', 'cabbage', 'carrot', 'cauliflower',
    'celery', 'chive', 'cilantro', 'corn on the cob', 'cucumber', 'dill', 'eggplant',
    'garlic', 'ginger', 'grape', 'green bean', 'green onion', 'herb', 'jalapeño',
    'jalapeno', 'kale', 'leek', 'lemon', 'lettuce', 'lime', 'mango', 'melon', 'mint',
    'mushroom', 'onion', 'orange', 'parsley', 'peach', 'pear', 'pineapple', 'potato',
    'radish', 'romaine', 'rosemary', 'sage', 'scallion', 'shallot', 'spinach',
    'squash', 'strawberry', 'sweet potato', 'thyme', 'tomato', 'zucchini', 'arugula',
    'asparagus', 'beet', 'chili', 'poblano', 'serrano', 'fruit', 'vegetable',
    'lemon juice', 'lime juice',
  ],
  'Meat & Seafood': [
    'bacon', 'beef', 'brisket', 'chicken', 'chorizo', 'cod', 'crab', 'fish',
    'ground turkey', 'ham', 'lamb', 'lobster', 'pork', 'prosciutto', 'rockfish',
    'salmon', 'sausage', 'scallop', 'shrimp', 'steak', 'tilapia', 'tuna steak',
    'turkey', 'veal', 'pepperoni', 'meatball', 'halibut', 'mahi', 'clam', 'mussel',
  ],
  'Dairy & Eggs': [
    'butter', 'buttermilk', 'cheddar', 'cheese', 'cottage cheese', 'cream',
    'cream cheese', 'egg', 'feta', 'half and half', 'heavy cream', 'milk',
    'mozzarella', 'parmesan', 'ricotta', 'sour cream', 'yogurt', 'gruyere',
    'whipping cream', 'creme fraiche',
  ],
  'Bakery': [
    'bagel', 'baguette', 'bread', 'bun', 'ciabatta', 'croissant', 'english muffin',
    'naan', 'pita', 'roll', 'tortilla', 'sourdough',
  ],
  'Pantry': [
    'bean', 'black bean', 'broth', 'canned', 'chickpea', 'coconut milk', 'couscous',
    'crushed tomato', 'diced tomato', 'honey', 'hot sauce', 'jam', 'ketchup',
    'lentil', 'maple syrup', 'mayonnaise', 'mayo', 'mustard', 'noodle', 'nut',
    'oat', 'oil', 'olive', 'olive oil', 'pasta', 'peanut butter', 'pickle', 'quinoa',
    'rice', 'salsa', 'sauce', 'soy sauce', 'spaghetti', 'stock', 'tomato paste',
    'tomato sauce', 'tuna', 'vinegar', 'worcestershire', 'cereal', 'cracker',
    'breadcrumb', 'panko', 'macaroni', 'penne', 'lasagna', 'tahini', 'creamed corn',
    'kernel corn', 'stewed tomato', 'bbq sauce', 'barbecue sauce', 'pesto',
  ],
  'Baking & Spices': [
    'baking powder', 'baking soda', 'black pepper', 'brown sugar', 'chili powder',
    'chocolate chip', 'cinnamon', 'cocoa', 'cornstarch', 'cumin', 'flour',
    'garlic powder', 'nutmeg', 'onion powder', 'oregano', 'paprika', 'pepper',
    'powdered sugar', 'red pepper flake', 'salt', 'seasoning', 'spice', 'sugar',
    'vanilla', 'yeast', 'curry powder', 'turmeric', 'bay leaf', 'cayenne',
    'italian seasoning', 'garam masala', 'extract', 'sprinkle', 'powder',
  ],
  'Frozen': [
    'frozen', 'ice cream', 'frozen pea', 'frozen corn', 'pea', 'ice',
  ],
  'Drinks': [
    'beer', 'coffee', 'juice', 'soda', 'sparkling water', 'tea', 'wine', 'vodka',
    'rum', 'tequila', 'whiskey', 'bourbon', 'gin', 'tonic', 'seltzer',
  ],
  'Household': [
    'foil', 'paper towel', 'plastic wrap', 'parchment', 'dish soap', 'trash bag',
    'napkin', 'zip bag',
  ],
};

/// Picks an aisle for a food key. A person's earlier choice (in
/// [overrides]) always wins. Otherwise the longest keyword found wins, and
/// on a tie the one at the end of the name (its main noun): "chicken broth"
/// is Pantry, "chicken thigh" is Meat & Seafood.
String aisleFor(String foodKey, {Map<String, String> overrides = const {}}) {
  final override = overrides[foodKey];
  if (override != null && kAisles.contains(override)) return override;

  final key = ' ${foodKey.toLowerCase().trim()} ';
  var best = 'Other';
  var bestScore = 0;
  for (final entry in _keywords.entries) {
    for (final kw in entry.value) {
      if (!key.contains(' $kw ') && !key.contains(' ${kw}s ')) continue;
      final words = kw.split(' ').length;
      final atEnd = key.endsWith(' $kw ') || key.endsWith(' ${kw}s ');
      final score = words * 10 + (atEnd ? 5 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = entry.key;
      }
    }
  }
  return best;
}
