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

  static const india = CountryOption(
    isoCode: 'IN',
    name: 'India',
    flag: '🇮🇳',
    dialCode: '+91',
    nationalLength: 10,
    enabled: true,
  );
}

/// Countries available for phone OTP login. Locked to India for now.
const supportedCountries = <CountryOption>[
  CountryOption.india,
];

/// Normalizes user input into E.164 format for the selected country.
/// For India (+91), strips non-digits and optional leading `91` or `0`,
/// requiring exactly 10 digits. Returns null if invalid.
String? normalizePhoneToE164(String input, {CountryOption country = CountryOption.india}) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  final dialDigits = country.dialCode.replaceAll('+', '');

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

/// Formats an Indian E.164 phone number (`+919876543210` or `919876543210`)
/// as `+91 98765 43210` for display.
String formatPhoneDisplay(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    return '+91 ${digits.substring(2, 7)} ${digits.substring(7)}';
  }
  if (digits.length == 10) {
    return '+91 ${digits.substring(0, 5)} ${digits.substring(5)}';
  }
  return phone.startsWith('+') ? phone : '+$phone';
}
