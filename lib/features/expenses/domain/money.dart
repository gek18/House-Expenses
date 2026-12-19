import '../../../core/currency.dart';

/// Parse decimal input without rounding or interpreting grouping separators.
int? parseMinorUnits(String input, [Currency currency = Currency.turkish]) {
  final normalized = input.trim().replaceAllMapped(RegExp('[٠-٩۰-۹]'), (match) {
    final digit = match[0]!.codeUnitAt(0);
    return (digit - (digit >= 0x6f0 ? 0x6f0 : 0x660)).toString();
  });
  final parts = RegExp(r'^(\d{1,16})(?:[.,٫،](\d{1,3}))?$')
      .firstMatch(normalized);
  if (parts == null) return null;
  final fraction = parts[2] ?? '';
  if (fraction.length > currency.digits) return null;
  final cents = fraction.padRight(currency.digits, '0');
  final amount = int.tryParse('${parts[1]}$cents');
  return amount != null && amount > 0 && amount <= 999999999999999
      ? amount
      : null;
}

String decimalAmount(int minorUnits, [Currency currency = Currency.turkish]) {
  final scale = currency.digits == 3 ? 1000 : 100;
  final absolute = minorUnits.abs();
  final fraction = (absolute % scale).toString().padLeft(currency.digits, '0');
  return "${minorUnits < 0 ? '-' : ''}${absolute ~/ scale}.$fraction";
}
