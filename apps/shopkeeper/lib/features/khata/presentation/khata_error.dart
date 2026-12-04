import '../../subscription/data/license_write_guard.dart';

String khataErrorMessage(Object error) => switch (error) {
  LicenseWriteDenied e => e.message,
  StateError e => e.message.toString(),
  FormatException e => e.message,
  _ => 'Record save nahi hua (${error.runtimeType}).',
};
