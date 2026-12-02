import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/shop_license.dart';

final licenseLifecycleProvider =
    NotifierProvider<LicenseLifecycleState, LicenseVerification?>(
      LicenseLifecycleState.new,
    );

class LicenseLifecycleState extends Notifier<LicenseVerification?> {
  @override
  LicenseVerification? build() => null;

  void update(LicenseVerification? value) {
    state = value;
  }
}
