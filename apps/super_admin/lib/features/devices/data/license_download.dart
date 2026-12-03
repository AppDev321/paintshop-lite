import 'dart:js_interop';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

String downloadLicense(Object? data, String deviceId, {required String shopName, required String deviceName, required String deviceCode}) {
  final String text;
  if (data is String) {
    text = data;
  } else if (data is Uint8List) {
    text = utf8.decode(data);
  } else if (data is List<int>) {
    text = utf8.decode(data);
  } else {
    throw const FormatException('Unexpected license response');
  }
  final envelope = jsonDecode(text);
  if (envelope is! Map ||
      envelope['payload'] is! String ||
      envelope['signature'] is! String ||
      text.length > 16384) {
    throw const FormatException('Invalid license response');
  }
  final payload = jsonDecode(utf8.decode(base64Decode(envelope['payload'] as String)));
  if (payload is! Map || payload['device_id'] != deviceId ||
      payload['revision'] is! int || payload['issued_at'] is! String) {
    throw const FormatException('Invalid license metadata');
  }
  String safe(String value, int max) {
    final clean = value.trim().replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+
    [text.toJS].toJS,
    web.BlobPropertyBag(type: 'application/octet-stream'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename;
  try {
    anchor.click();
  } finally {
    web.URL.revokeObjectURL(url);
  }
  return filename;
}
), '');
    if (clean.isEmpty) return 'unnamed';
    return clean.length > max ? clean.substring(0, max) : clean;
  }
  final issued = DateTime.parse(payload['issued_at'] as String)
      .toUtc().add(const Duration(hours: 5));
  String two(int value) => value.toString().padLeft(2, '0');
  final date = '${issued.year}-${two(issued.month)}-${two(issued.day)}';
  final plan = payload['plan_type'] == 'lifetime' ? 'Lifetime' : 'Monthly';
  final filename = '${safe(shopName, 60)}_${safe(deviceCode, 12)}_'
      '${safe(deviceName, 40)}_${plan}_${date}_r${payload['revision']}_'
      '${safe(deviceId, 36)}.license';
  final blob = web.Blob(
    [text.toJS].toJS,
    web.BlobPropertyBag(type: 'application/octet-stream'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = 'paintshop-$deviceId.license';
  try {
    anchor.click();
  } finally {
    web.URL.revokeObjectURL(url);
  }
}
