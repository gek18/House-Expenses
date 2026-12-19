import 'dart:math';

// No 0, 1, I, L or O: people read these codes out to each other.
const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const _length = 8;

/// Long enough that guessing a code is hopeless.
String newInviteCode() {
  final random = Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < _length; i++)
      _alphabet.codeUnitAt(random.nextInt(_alphabet.length)),
  ]);
}

/// The code in [input] however it was typed, or null if it cannot be one.
String? parseInviteCode(String input) {
  final code = input.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
  return RegExp('^[$_alphabet]{$_length}\$').hasMatch(code) ? code : null;
}
