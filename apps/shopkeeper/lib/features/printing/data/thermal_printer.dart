import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:printing/printing.dart';

import '../../../core/security/secure_storage_provider.dart';
import 'thermal_receipt.dart';

class ThermalPrinterSettings {
  const ThermalPrinterSettings({
    this.widthMm = 80,
    this.printerUrl,
    this.printerName,
    this.autoPrint = false,
  });

  final int widthMm;
  final String? printerUrl, printerName;
  final bool autoPrint;
}

final thermalPrinterProvider = Provider<ThermalPrinter>((ref) =>
    ThermalPrinter(ref.watch(secureStorageProvider)));

/// Local installation settings, never part of a financial record or sync.
class ThermalPrinter {
  ThermalPrinter(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'paintshop_lite.thermal_printer.v1';
  static const _channel = MethodChannel('paintshop_lite/thermal_printer');

  Future<ThermalPrinterSettings> load() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return const ThermalPrinterSettings();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final url = data['url'] as String?;
    return ThermalPrinterSettings(
      widthMm: data['width'] == 58 ? 58 : 80,
      printerUrl: url,
      printerName: data['name'] as String?,
      autoPrint: url != null && data['auto'] == true,
    );
  }

  Future<void> save(ThermalPrinterSettings settings) =>
      _storage.write(key: _key, value: jsonEncode({
        'width': settings.widthMm,
        'url': settings.printerUrl,
        'name': settings.printerName,
        'auto': settings.autoPrint && settings.printerUrl != null,
      }));

  Future<List<Printer>> printers({bool requestBluetooth = false}) async {
    if (Platform.isAndroid) {
      final devices = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'list', {'requestBluetooth': requestBluetooth},
      );
      return (devices ?? []).map((device) => Printer(
        url: device['url'] as String,
        name: device['name'] as String,
        isAvailable: true,
      )).toList(growable: false);
    }
    final info = await Printing.info();
    if (!info.canListPrinters || !info.directPrint) return [];
    return Printing.listPrinters();
  }

  Future<bool> printLines(List<String> lines, ThermalPrinterSettings settings,
      {String name = 'Paint Shop receipt', bool automatic = false}) async {
    final url = settings.printerUrl;
    if (Platform.isAndroid && url != null) {
      if (!url.startsWith('bt:') && !url.startsWith('usb:')) {
        throw StateError('Printer dobara select karein.');
      }
      try {
        return await _channel.invokeMethod<bool>('print', {
          'id': url,
          'bytes': ThermalReceipt.escPos(lines),
          'automatic': automatic,
        }) ?? false;
      } on PlatformException catch (e) {
        throw StateError(e.message ?? 'Thermal print nahi hua.');
      }
    }
    final info = await Printing.info();
    if (!info.canPrint) {
      throw StateError('Printing service available nahi hai.');
    }
    final bytes = await ThermalReceipt.pdf(lines, settings.widthMm);
    final format = ThermalReceipt.format(settings.widthMm, lines.length);
    if (settings.printerUrl != null && info.directPrint && info.canListPrinters) {
      final devices = await Printing.listPrinters();
      final matched = devices.where((p) => p.url == settings.printerUrl);
      if (matched.isEmpty || !matched.first.isAvailable) {
        throw StateError('Saved printer nahi mila. Printer settings check karein.');
      }
      return await Printing.directPrintPdf(
        printer: matched.first, name: name, format: format,
        dynamicLayout: false, onLayout: (_) async => bytes,
      );
    }
    if (automatic) throw StateError('Automatic print ke liye direct printer chahiye.');
    return Printing.layoutPdf(
      name: name, format: format, dynamicLayout: false,
      onLayout: (_) async => bytes,
    );
  }
}
