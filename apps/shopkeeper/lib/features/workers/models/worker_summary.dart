class WorkerSummary {
  const WorkerSummary({
    required this.id,
    required this.name,
    required this.phone,
    required this.isOwner,
    required this.active,
    required this.selected,
    required this.balance,
  });

  final String id;
  final String name;
  final String? phone;
  final bool isOwner;
  final bool active;
  final bool selected;
  final int balance;
}

class WorkerDetails {
  const WorkerDetails({required this.name, required this.phone});

  final String name;
  final String phone;

  static String? validateName(String? value) {
    final name = (value ?? '').trim();
    if (name.isEmpty || name.length > 120) {
      return 'Sahi naam likhein.';
    }
    return null;
  }

  static String? validatePhone(String? value) {
    final phone = (value ?? '').trim();
    if (phone.isNotEmpty &&
        !RegExp(r'^(?:03[0-9]{9}|\+923[0-9]{9})$').hasMatch(phone)) {
      return 'Sahi mobile number likhein.';
    }
    return null;
  }
}
