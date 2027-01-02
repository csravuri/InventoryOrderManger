class CountryOption {
  const CountryOption({
    required this.isoCode,
    required this.name,
    required this.flag,
    required this.dialCode,
    required this.nationalLength,
    this.enabled = false,
  });

  final String isoCode;
  final String name;
  final String flag;
  final String dialCode;
  final int nationalLength;
  final bool enabled;

  String get dialDigits => dialCode.replaceAll('+', '');

  String get displayLabel => '$flag  $name ($dialCode)';

  static const india = CountryOption(
    isoCode: 'IN',
    name: 'India',
    flag: '🇮🇳',
    dialCode: '+91',
    nationalLength: 10,
    enabled: true,
  );
}

/// Active default country for phone inputs and OTP login.
const defaultCountry = CountryOption.india;

/// Countries available for phone OTP login. Locked to India for now.
const supportedCountries = <CountryOption>[
  CountryOption.india,
];

/// Normalizes user input into E.164 format for the selected country.
/// Strips non-digits and optional leading dial code or `0`, requiring exactly
/// [country.nationalLength] digits. Returns null if invalid.
String? normalizePhoneToE164(
  String input, {
  CountryOption country = defaultCountry,
}) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  final dialDigits = country.dialDigits;

  if (digits.length == country.nationalLength + dialDigits.length &&
      digits.startsWith(dialDigits)) {
    digits = digits.substring(dialDigits.length);
  } else if (digits.length == country.nationalLength + 1 &&
      digits.startsWith('0')) {
    digits = digits.substring(1);
  }

  if (digits.length != country.nationalLength) {
    return null;
  }
  return '${country.dialCode}$digits';
}

/// Extracts national digits (e.g. `9876543210`) for pre-filling [PhoneInputField].
String extractNationalPhoneDigits(
  String? phone, {
  CountryOption country = defaultCountry,
}) {
  if (phone == null || phone.isEmpty) return '';
  var digits = phone.replaceAll(RegExp(r'\D'), '');
  final dialDigits = country.dialDigits;
  if (digits.length == country.nationalLength + dialDigits.length &&
      digits.startsWith(dialDigits)) {
    digits = digits.substring(dialDigits.length);
  }
  if (digits.length > country.nationalLength) {
    return digits.substring(digits.length - country.nationalLength);
  }
  return digits;
}

/// Formats a phone number for display (e.g. `+91 98765 43210`).
String formatPhoneDisplay(
  String phone, {
  CountryOption country = defaultCountry,
}) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  final dialDigits = country.dialDigits;
  final totalLen = country.nationalLength + dialDigits.length;

  if (digits.length == totalLen && digits.startsWith(dialDigits)) {
    final national = digits.substring(dialDigits.length);
    return '${country.dialCode} ${national.substring(0, 5)} ${national.substring(5)}';
  }
  if (digits.length == country.nationalLength) {
    return '${country.dialCode} ${digits.substring(0, 5)} ${digits.substring(5)}';
  }
  return phone.startsWith('+') ? phone : '+$phone';
}
