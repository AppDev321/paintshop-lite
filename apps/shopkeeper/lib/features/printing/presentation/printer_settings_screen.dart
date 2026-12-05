import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/thermal_printer.dart';
import '../data/thermal_receipt.dart';

class PrinterSettingsScreen extends ConsumerStatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  ConsumerState<PrinterSettingsScreen> createState() => _PrinterSettingsState();
}

class _PrinterSettingsState extends ConsumerState<PrinterSettingsScreen> {
  ThermalPrinterSettings? _settings;
  List<Printer> _printers = [];
  bool _busy = false;
  String? _error;
  ThermalPrinter get _service => ref.read(thermalPrinterProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool requestBluetooth = false}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final value = await _service.load();
      if (!mounted) return;
      setState(() => _settings = value);
      final printers = await _service.printers(requestBluetooth: requestBluetooth);
      if (mounted) setState(() => _printers = printers);
    } catch (_) {
      if (mounted) {
        setState(() {
        _printers = [];
        _error = 'Printer settings load nahi hui.';
      });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(ThermalPrinterSettings value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _service.save(value);
      if (mounted) setState(() => _settings = value);
    } catch (_) {
      if (mounted) showAppMessage(context, 'Printer settings save nahi hui.', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    if (_busy || _settings == null) return;
    setState(() => _busy = true);
    try {
      final settings = _settings!;
      final sent = await _service.printLines(
        ThermalReceipt.testLines(settings.widthMm), settings,
        name: 'Paint Shop printer test',
      );
      if (mounted && sent) showAppMessage(context, 'Test print service ko bhej diya.');
    } catch (e) {
      if (mounted) {
        showAppMessage(context,
        e is StateError ? e.message.toString() : 'Test print nahi hua.',
        isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = _settings;
    if (value == null) {
      return _error == null ? const AppLoading() :
          AppErrorState(message: _error!, onRetry: _load);
    }
    final selected = _printers.where((p) => p.url == value.printerUrl);
    final available = selected.isNotEmpty && selected.first.isAvailable;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('Paper size', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 58, label: Text('58 mm')),
            ButtonSegment(value: 80, label: Text('80 mm')),
          ],
          selected: {value.widthMm},
          onSelectionChanged: _busy ? null : (size) => _save(
            ThermalPrinterSettings(widthMm: size.first,
              printerUrl: value.printerUrl, printerName: value.printerName,
              autoPrint: value.autoPrint)),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text('Printer', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Text(value.printerUrl == null ? 'System print dialog' :
            value.printerName ?? value.printerUrl!),
        if (value.printerUrl != null && !available)
          const Text('Saved printer filhaal available nahi hai.'),
        if (_error != null) Text(_error!),
        for (final printer in _printers)
          ListTile(
            leading: const Icon(LucideIcons.printer),
            title: Text(printer.name),
            subtitle: Text(printer.isAvailable ? 'Select kar sakte hain' : 'Unavailable'),
            trailing: printer.url == value.printerUrl
                ? const Icon(LucideIcons.check) : null,
            enabled: !_busy && printer.isAvailable,
            onTap: () => _save(ThermalPrinterSettings(widthMm: value.widthMm,
              printerUrl: printer.url, printerName: printer.name)),
          ),
        if (_printers.isEmpty)
          Text(Platform.isAndroid
            ? 'Bluetooth settings mein printer pair karein ya USB OTG lagayein.'
            : 'Direct printer list available nahi. System print service use karein.'),
        AppButton(label: 'Printer dobara talash karein', icon: LucideIcons.refreshCw,
          style: AppButtonStyle.secondary,
          onPressed: _busy ? null : () => _load(requestBluetooth: true)),
        if (value.printerUrl != null)
          AppButton(label: 'System print dialog use karein', style: AppButtonStyle.text,
            onPressed: _busy ? null : () => _save(
              ThermalPrinterSettings(widthMm: value.widthMm))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Sale ke baad automatic print'),
          subtitle: const Text('Sirf selected direct printer ke saath.'),
          value: value.autoPrint,
          onChanged: _busy || (!available && !value.autoPrint) ? null : (enabled) => _save(
            ThermalPrinterSettings(widthMm: value.widthMm,
              printerUrl: value.printerUrl, printerName: value.printerName,
              autoPrint: enabled)),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Test receipt preview', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Card(child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(ThermalReceipt.testLines(value.widthMm).join('\n'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
        )),
        const SizedBox(height: AppSpacing.md),
        AppButton(label: 'Test Print', icon: LucideIcons.printer,
          loading: _busy, fullWidth: true, onPressed: _busy ? null : _test),
        const SizedBox(height: AppSpacing.sm),
        Text(Platform.isAndroid
          ? 'Classic Bluetooth ESC/POS ya USB printer-class device use karein. Test Print se connection check karein. USB dobara lagane par printer reselect karna par sakta hai.'
          : 'Paper size driver mein bhi match karein.'),
      ],
    );
  }
}
