import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'license_verifier.dart';

final licenseVerifierProvider = Provider<LicenseVerifier>((ref) {
  return LicenseVerifier(
    publicKeyBase64: 'KjLpYtNVKgje/TnR8lj0CCNk6s1iPImDchVaKqwI2IQ=',
  );
});
