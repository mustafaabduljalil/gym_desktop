/// Global USB HID Barcode/QR Scanner Helper with 100% Arabic Keyboard Translation
/// (Exact port of Dumbbell Laravel `CheckInService::translateArabicKeyboard()`).
class UsbScannerHelper {
  static const Map<String, String> _arabicToQwerty = {
    'ض': 'q', 'ص': 'w', 'ث': 'e', 'ق': 'r', 'ف': 't', 'غ': 'y', 'ع': 'u',
    'ه': 'i', 'خ': 'o', 'ح': 'p', 'ج': '[', 'د': ']',
    'ش': 'a', 'س': 's', 'ي': 'd', 'ب': 'f', 'ل': 'g', 'ا': 'h', 'ت': 'j',
    'ن': 'k', 'م': 'l', 'ك': ';', 'ط': "'",
    'ئ': 'z', 'ء': 'x', 'ؤ': 'c', 'ر': 'v', 'ى': 'n', 'ة': 'm', 'و': ',',
    'ز': '.', 'ظ': '/', 'ذ': '`',
    'أ': 'H', 'إ': 'Y', 'آ': 'N', 'ـ': 'J',
    '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
    '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
  };

  /// Translates mis-scanned Arabic keyboard characters & Eastern Arabic numerals to ASCII QWERTY.
  static String normalizeScanInput(String raw) {
    var input = raw.trim();
    if (input.isEmpty) return '';

    // Handle Arabic 'لا' / 'لأ' / 'لإ' / 'لآ' ligatures first
    input = input
        .replaceAll('لا', 'b')
        .replaceAll('لأ', 'G')
        .replaceAll('لإ', 'T')
        .replaceAll('لآ', 'B');

    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(_arabicToQwerty[ch] ?? ch);
    }

    return buffer.toString().trim();
  }
}
