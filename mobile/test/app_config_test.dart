import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/core/app_config.dart';

void main() {
  test('normalizeApiUrl handles trailing slashes and missing scheme', () {
    expect(AppConfig.normalizeApiUrl(''), '');
    expect(
      AppConfig.normalizeApiUrl('https://iomanager.ineedpg.in/'),
      'https://iomanager.ineedpg.in',
    );
    expect(
      AppConfig.normalizeApiUrl('iomanager.ineedpg.in'),
      'https://iomanager.ineedpg.in',
    );
    expect(
      AppConfig.normalizeApiUrl('10.0.2.2:3000'),
      'http://10.0.2.2:3000',
    );
    expect(
      AppConfig.normalizeApiUrl('localhost:3000/'),
      'http://localhost:3000',
    );
  });

  test('isValidApiUrl rejects empty or malformed values', () {
    expect(AppConfig.isValidApiUrl(''), false);
    expect(AppConfig.isValidApiUrl('https://'), false);
    expect(AppConfig.isValidApiUrl('bad host'), false);
    expect(AppConfig.isValidApiUrl('urlxxxx'), false);
    expect(AppConfig.isValidApiUrl('https://iomanager.ineedpg.in'), true);
    expect(AppConfig.isValidApiUrl('http://10.0.2.2:3000'), true);
  });
}
