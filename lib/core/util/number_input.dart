import 'package:flutter/services.dart';

/// Weight / Kg: digits, one decimal point and at most 3 digits after it
/// ("45", "45.5", "45.250"). Any edit that would add a letter, a sign, a
/// comma, a second "." or a 4th decimal is ignored, so the field keeps its
/// previous text.
class WeightFormatter extends TextInputFormatter {
  const WeightFormatter();

  static final RegExp _valid = RegExp(r'^\d*\.?\d{0,3}$');
  static final RegExp _number = RegExp(r'^\d*\.?\d*$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (_valid.hasMatch(newValue.text)) return newValue;
    // A pre-filled value with more decimals can still be deleted digit by digit.
    final shorter = newValue.text.length < oldValue.text.length;
    return shorter && _number.hasMatch(newValue.text) ? newValue : oldValue;
  }
}

/// Allows only digits, one decimal point and at most 2 digits after it
/// ("1250", "1250.5", "1250.75"). Any other edit is ignored.
class MoneyFormatter extends TextInputFormatter {
  const MoneyFormatter();

  static final RegExp _valid = RegExp(r'^\d*\.?\d{0,2}$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      _valid.hasMatch(newValue.text) ? newValue : oldValue;
}

/// inputFormatters for Amount / Rate fields (₹): up to 2 decimal places.
const List<TextInputFormatter> moneyInputFormatters = [MoneyFormatter()];

/// inputFormatters for weight / Kg fields: up to 3 decimal places.
const List<TextInputFormatter> kgInputFormatters = [WeightFormatter()];

/// Text to pre-fill a weight field with: up to 3 decimals, without trailing
/// zeros (18 → "18", 18.5 → "18.5", 18.125 → "18.125"), so an untouched field
/// saves the weight it was loaded with.
String kgText(num kg) =>
    kg.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

/// inputFormatters for Birds / No. of birds (and other whole-number) fields:
/// digits only — no letters, signs, spaces or decimal point.
final List<TextInputFormatter> birdsInputFormatters = [FilteringTextInputFormatter.digitsOnly];
