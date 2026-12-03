import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/activation_provider.dart';
import '../data/activation_service.dart';
import '../data/activation_storage.dart';
import '../data/shop_setup_service.dart';

final activationControllerProvider = Provider<ActivationController>(
  (ref) => ActivationController(
    ref.watch(activationServiceProvider),
    ref.watch(shopSetupProvider),
  ),
);

class ActivationController {
  ActivationController(this._activation, this._setup);
  final ActivationService _activation;
  final ShopSetupService _setup;

  Future<ActivationDetails> activate({
    required String activationCode,
    required String deviceName,
  }) => _activation.activate(
    activationCode: activationCode,
    deviceName: deviceName,
  );

  Future<ActivationDetails> details() => _activation.loadProfile();

  Future<void> confirmWelcome() => _setup.confirmWelcome();

  Future<void> complete({
    required String ownerName,
    required String phone,
    required String address,
  }) => _setup.complete(ownerName: ownerName, phone: phone, address: address);
}
