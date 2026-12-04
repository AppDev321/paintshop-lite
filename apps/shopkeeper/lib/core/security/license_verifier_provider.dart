import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'license_verifier.dart';

final licenseVerifierProvider = Provider<LicenseVerifier>((ref) {
  return LicenseVerifier(
    publicKeyBase64: const String.fromEnvironment('LITE_LICENSE_PUBLIC_KEY', defaultValue: 'e+o0dP6YgoDL6zR/IX/uOQJvMslehDCDSbBUU5ClqJ4='),
  );
});
