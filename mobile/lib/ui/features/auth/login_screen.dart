import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_config.dart';
import '../../../core/app_constants.dart';
import '../../../core/country_codes.dart';
import '../../../data/repositories/app_state.dart';
import '../../core/app_theme.dart';
import '../../core/phone_input_field.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneFormKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final CountryOption _selectedCountry = defaultCountry;

  bool _otpSent = false;
  String? _e164Phone;
  bool _busy = false;
  String? _error;
  int _resendSeconds = 0;
  Timer? _resendTimer;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = AppLimits.otpResendSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  void _showCountrySelector() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select Country',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ...supportedCountries.map(
                (country) => ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selected: country.isoCode == _selectedCountry.isoCode,
                  selectedTileColor: AppTheme.primary.withValues(alpha: 0.08),
                  leading: Text(country.flag, style: const TextStyle(fontSize: 24)),
                  title: Text(
                    country.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: Text(
                    country.dialCode,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () => Navigator.pop(ctx),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.lock_outline, size: 16, color: Colors.grey.shade600),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      AppStrings.moreCountriesNote,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendOtp() async {
    if (!_otpSent && !(_phoneFormKey.currentState?.validate() ?? false)) {
      return;
    }
    final normalized = _otpSent
        ? _e164Phone
        : normalizePhoneToE164(_phoneCtrl.text, country: _selectedCountry);
    if (normalized == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.appState.sendPhoneOtp(normalized);
      if (!mounted) return;
      setState(() {
        _e164Phone = normalized;
        _otpSent = true;
        _otpCtrl.clear();
      });
      _startResendTimer();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    final phone = _e164Phone;
    final otp = _otpCtrl.text.trim();
    if (phone == null || otp.length != AppLimits.otpLength) {
      setState(() => _error = 'Enter the ${AppLimits.otpLength}-digit OTP sent to your mobile.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.appState.verifyPhoneOtp(e164Phone: phone, otp: otp);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = AppConfig.isSupabaseConfigured;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 84,
                        height: 84,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'IO Manager',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sign in with your mobile number & OTP',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 24),
                  if (!configured)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.amber.shade300),
                      ),
                      child: const Text(
                        AppStrings.demoBannerMessage,
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  if (!_otpSent)
                    Form(
                      key: _phoneFormKey,
                      child: Column(
                        children: [
                          LockedCountryField(
                            country: _selectedCountry,
                            onTap: _busy ? null : _showCountrySelector,
                          ),
                          const SizedBox(height: 12),
                          PhoneInputField(
                            controller: _phoneCtrl,
                            country: _selectedCountry,
                            labelText: 'Mobile Number',
                            required: true,
                            autofocus: true,
                            textInputAction: TextInputAction.send,
                            autofillHints: const [AutofillHints.telephoneNumberNational],
                            onFieldSubmitted: (_) {
                              if (!_busy) _sendOtp();
                            },
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.sms_outlined, color: AppTheme.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'OTP sent to ${formatPhoneDisplay(_e164Phone!)}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () {
                                    _resendTimer?.cancel();
                                    setState(() {
                                      _otpSent = false;
                                      _error = null;
                                    });
                                  },
                            child: const Text('Change'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _otpCtrl,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 6,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(AppLimits.otpLength),
                      ],
                      onSubmitted: (_) {
                        if (!_busy) _verifyOtp();
                      },
                      decoration: InputDecoration(
                        labelText: '${AppLimits.otpLength}-Digit OTP',
                        hintText: '0' * AppLimits.otpLength,
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.danger, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : (_otpSent ? _verifyOtp : _sendOtp),
                    child: _busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(_otpSent ? 'Verify & Continue' : 'Send OTP'),
                  ),
                  if (_otpSent)
                    TextButton(
                      onPressed:
                          (_busy || _resendSeconds > 0) ? null : _sendOtp,
                      child: Text(
                        _resendSeconds > 0
                            ? 'Resend OTP in ${_resendSeconds}s'
                            : 'Resend OTP',
                      ),
                    ),
                  const Divider(height: 28),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.offline_bolt_outlined),
                    label: const Text('Try Offline Demo Shop (2 Shops)'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => widget.appState.enterDemoMode(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
