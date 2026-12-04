/// Basic card model for Turuf. A card is encoded as an int 0..51:
///   suit = id ~/ 13   (0 clubs, 1 diamonds, 2 hearts, 3 spades)
///   rank = id % 13    (0 = '2' ... 8 = '10', 9 = J, 10 = Q, 11 = K, 12 = A)
library;

const List<String> kSuitSymbols = ['♣', '♦', '♥', '♠'];
const List<String> kSuitNames = ['Clubs', 'Diamonds', 'Hearts', 'Spades'];
const List<String> kRankLabels = [
  '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'
];

int suitOf(int card) => card ~/ 13;
int rankOf(int card) => card % 13;
int makeCard(int suit, int rank) => suit * 13 + rank;
bool isRedSuit(int suit) => suit == 1 || suit == 2;

String cardLabel(int card) => '${kRankLabels[rankOf(card)]}${kSuitSymbols[suitOf(card)]}';

/// Unshuffled deck 0..51.
List<int> freshDeck() => List<int>.generate(52, (i) => i);

/// Sort a hand by suit, then rank high to low.
List<int> sortedHand(List<int> hand) {
  final h = List<int>.from(hand);
  // Alternate colours in the suit order so neighbouring suits are easy to tell apart.
  const order = [3, 2, 0, 1]; // spades, hearts, clubs, diamonds
  h.sort((a, b) {
    final sa = order.indexOf(suitOf(a));
    final sb = order.indexOf(suitOf(b));
    if (sa != sb) return sa.compareTo(sb);
    return rankOf(b).compareTo(rankOf(a));
  });
  return h;
}

/// Team of a seat: seats 0 & 2 are team 0, seats 1 & 3 are team 1.
int teamOf(int seat) => seat % 2;
