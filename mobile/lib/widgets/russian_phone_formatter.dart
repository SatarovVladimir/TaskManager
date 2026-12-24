import 'package:flutter/services.dart';

class RussianPhoneFormatter extends TextInputFormatter {
  const RussianPhoneFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue();

    if (digits.startsWith('8')) {
      digits = '7${digits.substring(1)}';
    } else if (!digits.startsWith('7')) {
      digits = '7$digits';
    }
    digits = digits.substring(0, digits.length > 11 ? 11 : digits.length);

    final national = digits.substring(1);
    final formatted = StringBuffer('+7');
    if (national.isNotEmpty) {
      formatted
          .write(' (${national.substring(0, national.length.clamp(0, 3))}');
    }
    if (national.length >= 3) formatted.write(')');
    if (national.length > 3) {
      formatted.write('-${national.substring(3, national.length.clamp(3, 6))}');
    }
    if (national.length > 6) {
      formatted.write('-${national.substring(6, national.length.clamp(6, 8))}');
    }
    if (national.length > 8) {
      formatted
          .write('-${national.substring(8, national.length.clamp(8, 10))}');
    }

    final text = formatted.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
