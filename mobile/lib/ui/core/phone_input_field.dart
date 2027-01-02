import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/country_codes.dart';

/// Displays the selected country (currently locked to India).
class LockedCountryField extends StatelessWidget {
  const LockedCountryField({
    super.key,
    this.country = defaultCountry,
    this.onTap,
    this.isDense = false,
  });

  final CountryOption country;
  final VoidCallback? onTap;
  final bool isDense;

  @override
  Widget build(BuildContext context) {
    final child = InputDecorator(
      decoration: InputDecoration(
        labelText: 'Country',
        isDense: isDense,
        suffixIcon: const Icon(Icons.lock_outline, size: 18),
      ),
      child: Text(
        country.displayLabel,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: child,
    );
  }
}

/// Reusable phone input locked to [country]'s digit length and dial code,
/// with consistent formatting and validation across login, shops, and customers.
class PhoneInputField extends StatelessWidget {
  const PhoneInputField({
    super.key,
    required this.controller,
    this.country = defaultCountry,
    this.labelText,
    this.required = false,
    this.autofocus = false,
    this.textInputAction = TextInputAction.next,
    this.onFieldSubmitted,
    this.autofillHints,
  });

  final TextEditingController controller;
  final CountryOption country;
  final String? labelText;
  final bool required;
  final bool autofocus;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final Iterable<String>? autofillHints;

  @override
  Widget build(BuildContext context) {
    final effectiveLabel =
        labelText ?? (required ? 'Mobile Number *' : 'Phone (optional)');
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.phone,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(country.nationalLength),
      ],
      onFieldSubmitted: onFieldSubmitted,
      decoration: InputDecoration(
        labelText: effectiveLabel,
        prefixText: '${country.dialCode}  ',
        hintText: '9876543210',
      ),
      validator: (value) {
        final raw = value?.trim() ?? '';
        if (raw.isEmpty) {
          return required ? 'Mobile number is required.' : null;
        }
        if (normalizePhoneToE164(raw, country: country) == null) {
          return 'Enter a valid ${country.nationalLength}-digit ${country.name} mobile number.';
        }
        return null;
      },
    );
  }
}
