enum Currency {
  turkish('TRY', 'ليرة تركية', '₺', 'تركيا tl turkish lira'),
  syrian(
    'SYP',
    'الليرة السورية الجديدة',
    'ل.س',
    'سوريا سورية لس syrian pound lira',
  ),
  dollar('USD', 'دولار أمريكي', r'$', 'امريكا usa dollar'),
  euro('EUR', 'يورو', '€', 'اوروبا euro'),
  jordan('JOD', 'دينار أردني', 'د.أ', 'الاردن jordan', 3),
  saudi('SAR', 'ريال سعودي', '\u20c1', 'السعودية ر.س saudi'),
  emirates('AED', 'درهم إماراتي', '\u20c3', 'الامارات د.إ دبي uae dirham'),
  kuwait('KWD', 'دينار كويتي', 'د.ك', 'الكويت kuwait', 3),
  qatar('QAR', 'ريال قطري', 'ر.ق', 'قطر qatar'),
  bahrain('BHD', 'دينار بحريني', 'د.ب', 'البحرين bahrain', 3),
  oman('OMR', 'ريال عُماني', '\u20c4', 'عمان ر.ع oman', 3);

  const Currency(
    this.code,
    this.label,
    this.symbol,
    this.aliases, [
    this.digits = 2,
  ]);
  final String code, label, symbol, aliases;
  final int digits;

  static Currency fromCode(String? code) =>
      code == null ? turkish : values.firstWhere((c) => c.code == code);

  bool matches(String query) {
    String normalize(String s) => s
        .toLowerCase()
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll(RegExp('[ً-ْـ]'), '')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'\bال'), '');
    final text = normalize('$code $label $symbol $aliases');
    return normalize(query.trim())
        .split(RegExp(r'\s+'))
        .every(
          (word) =>
              text.contains(word.startsWith('ال') ? word.substring(2) : word),
        );
  }
}
