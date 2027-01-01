/// What a payment was for.
enum SpendCategory {
  food('Food & drinks'),
  groceries('Groceries'),
  transport('Transport'),
  travel('Travel'),
  shopping('Shopping'),
  entertainment('Entertainment'),
  bills('Bills & recharges'),
  health('Health'),
  education('Education'),
  personal('Personal care'),
  rent('Rent & stay'),
  other('Other');

  const SpendCategory(this.label);
  final String label;

  static SpendCategory? byName(String? name) => name == null ? null : values.asNameMap()[name];
}

/// Merchant category codes (MCC) that shop QR codes carry in their `mc`
/// field, mapped to a category. Ranges are inclusive.
const _mcc = <(int, int, SpendCategory)>[
  (5811, 5814, SpendCategory.food), // restaurants, bars, fast food, caterers
  (5462, 5462, SpendCategory.food), // bakeries
  (5411, 5411, SpendCategory.groceries), // supermarkets
  (5422, 5451, SpendCategory.groceries), // meat, sweets, dairy
  (5499, 5499, SpendCategory.groceries), // misc food stores
  (4111, 4131, SpendCategory.transport), // metro, rail, taxi, bus
  (4784, 4784, SpendCategory.transport), // tolls
  (5541, 5542, SpendCategory.transport), // fuel
  (7523, 7523, SpendCategory.transport), // parking
  (3000, 3350, SpendCategory.travel), // airlines
  (3501, 3999, SpendCategory.travel), // hotels
  (4511, 4511, SpendCategory.travel),
  (4722, 4722, SpendCategory.travel), // travel agents
  (7011, 7011, SpendCategory.travel), // lodging
  (5815, 5818, SpendCategory.entertainment), // digital media, games
  (7832, 7841, SpendCategory.entertainment), // cinemas, video
  (7922, 7922, SpendCategory.entertainment),
  (7991, 7999, SpendCategory.entertainment), // recreation
  (4812, 4816, SpendCategory.bills), // telecom
  (4899, 4900, SpendCategory.bills), // cable, utilities
  (5912, 5912, SpendCategory.health), // pharmacies
  (8011, 8099, SpendCategory.health), // doctors, hospitals, labs
  (8211, 8299, SpendCategory.education), // schools, colleges
  (5942, 5943, SpendCategory.education), // books, stationery
  (7230, 7230, SpendCategory.personal), // salons
  (7298, 7298, SpendCategory.personal), // spas
  (7210, 7211, SpendCategory.personal), // laundry
  (7997, 7997, SpendCategory.personal), // gyms (inside recreation range; checked first below)
  (6513, 6513, SpendCategory.rent),
  (5200, 5399, SpendCategory.shopping), // home, department, variety stores
  (5600, 5699, SpendCategory.shopping), // clothing, shoes
  (5700, 5735, SpendCategory.shopping), // furniture, electronics
  (5940, 5949, SpendCategory.shopping), // sport, toys, jewellery (books handled above)
  (5999, 5999, SpendCategory.shopping),
];

SpendCategory? categoryFromMcc(String? code) {
  final c = int.tryParse(code ?? '');
  // 7407 is NPCI's code for any small shop, so it says nothing about the kind.
  if (c == null || c == 0 || c == 7407) return null;
  if (c == 7997) return SpendCategory.personal;
  for (final (lo, hi, cat) in _mcc) {
    if (c >= lo && c <= hi) return cat;
  }
  return null;
}

/// Words that point to a category, checked as whole words in the note and
/// the payee's name. Order matters: earlier categories win on a tie.
const _words = <SpendCategory, List<String>>{
  SpendCategory.groceries: [
    'dmart', 'd-mart', 'grocery', 'groceries', 'kirana', 'supermarket', 'blinkit', 'zepto', 'bigbasket', 'instamart',
    'jiomart', 'milk', 'dairy', 'vegetables', 'veggies', 'sabzi', 'fruits', 'eggs', 'ration', 'more retail', 'reliance fresh',
  ],
  SpendCategory.food: [
    'zomato', 'swiggy', 'restaurant', 'cafe', 'café', 'dhaba', 'pizza', 'burger', 'biryani', 'chai', 'tea', 'coffee',
    'canteen', 'mess', 'food', 'kitchen', 'bakery', 'maggi', 'juice', 'dinner', 'lunch', 'breakfast', 'snacks', 'momos',
    'dominos', "domino's", 'mcdonalds', "mcdonald's", 'kfc', 'subway', 'starbucks', 'chaayos', 'sweets', 'icecream',
    'ice cream', 'shake', 'thali', 'cake', 'pastry', 'dessert', 'meal', 'drinks', 'beer', 'birthday', 'paratha', 'samosa', 'dosa', 'eatery', 'foods', 'treat', 'party',
  ],
  SpendCategory.transport: [
    'uber', 'ola', 'rapido', 'auto', 'cab', 'taxi', 'metro', 'bus', 'train', 'irctc', 'petrol', 'diesel', 'fuel', 'fastag',
    'toll', 'parking', 'redbus', 'indianoil', 'hpcl', 'bpcl', 'rickshaw',
  ],
  SpendCategory.travel: [
    'flight', 'makemytrip', 'goibibo', 'oyo', 'airbnb', 'hotel', 'trip', 'yatra', 'indigo', 'cleartrip', 'ixigo', 'tour',
    'vacation', 'goa', 'manali',
  ],
  SpendCategory.entertainment: [
    'netflix', 'hotstar', 'spotify', 'pvr', 'inox', 'bookmyshow', 'movie', 'movies', 'cinema', 'game', 'gaming', 'steam',
    'playstation', 'concert', 'youtube', 'prime video', 'jiocinema', 'bowling', 'cricket', 'turf',
  ],
  SpendCategory.bills: [
    'airtel', 'jio', 'vodafone', 'recharge', 'electricity', 'bill', 'broadband', 'wifi', 'wi-fi', 'postpaid', 'prepaid',
    'dth', 'tatasky', 'tata play', 'gas', 'water bill', 'bescom', 'msedcl', 'subscription',
  ],
  SpendCategory.health: [
    'pharmacy', 'medical', 'medicine', 'medicines', 'apollo', 'pharmeasy', 'netmeds', '1mg', 'hospital', 'clinic', 'doctor',
    'dental', 'chemist', 'tablets',
  ],
  SpendCategory.education: [
    'book', 'books', 'stationery', 'xerox', 'photocopy', 'printout', 'print', 'college', 'school', 'course', 'udemy',
    'coursera', 'exam', 'notes', 'tuition',
  ],
  SpendCategory.personal: ['salon', 'barber', 'haircut', 'spa', 'parlour', 'gym', 'laundry', 'dhobi', 'shampoo', 'grooming'],
  SpendCategory.rent: ['rent', 'pg', 'hostel', 'room rent', 'deposit', 'maintenance'],
  SpendCategory.shopping: [
    'amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa', 'mall', 'store', 'clothes', 'shoes', 'decathlon', 'croma',
    'tshirt', 't-shirt', 'jeans', 'gift', 'shopping', 'electronics',
  ],
};

final _patterns = {
  for (final e in _words.entries)
    e.key: RegExp('(^|[^a-z0-9])(${e.value.map(RegExp.escape).join('|')})(\$|[^a-z0-9])'),
};

SpendCategory? categoryFromText(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final t = text.toLowerCase();
  for (final e in _patterns.entries) {
    if (e.value.hasMatch(t)) return e.key;
  }
  return null;
}

/// Best guess for a payment. What you wrote comes first (it's your intent),
/// then the shop's merchant code from its QR, then the shop's name.
SpendCategory guessCategory({String? description, String? payee, String? vpa, String? mcc}) =>
    categoryFromText(description) ??
    categoryFromMcc(mcc) ??
    categoryFromText(payee) ??
    categoryFromText(vpa?.split('@').first.replaceAll(RegExp(r'[._\-0-9]+'), ' ')) ??
    SpendCategory.other;
