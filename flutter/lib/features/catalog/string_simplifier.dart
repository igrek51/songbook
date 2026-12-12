/// Folds Polish and common Latin diacritics to lowercase ASCII for forgiving
/// search and alphabetical sorting (ported from Android `StringSimplifier`).
abstract final class StringSimplifier {
  static const Map<String, String> _replacements = {
    'ą': 'a', 'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
    'ć': 'c', 'ç': 'c', 'č': 'c',
    'ď': 'd', 'đ': 'd',
    'ę': 'e', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ě': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ł': 'l', 'ĺ': 'l', 'ľ': 'l',
    'ń': 'n', 'ñ': 'n', 'ň': 'n',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o',
    'ŕ': 'r', 'ř': 'r',
    'ś': 's', 'š': 's', 'ş': 's', 'ß': 'ss',
    'ť': 't', 'ţ': 't',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ů': 'u',
    'ý': 'y', 'ÿ': 'y',
    'ź': 'z', 'ż': 'z', 'ž': 'z',
  };

  static final RegExp _stripPattern = RegExp(r"['’`]");

  static String simplify(String input) {
    if (input.isEmpty) return '';
    final lower = input.toLowerCase().replaceAll(_stripPattern, '');
    final buffer = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      buffer.write(_replacements[ch] ?? ch);
    }
    return buffer.toString();
  }

  static int compareStrings(String a, String b) {
    final cmp = simplify(a).compareTo(simplify(b));
    if (cmp != 0) return cmp;
    return a.toLowerCase().compareTo(b.toLowerCase());
  }
}
