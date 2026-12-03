import 'dart:js_interop';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

void downloadLicense(Object? data, String deviceId) {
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
