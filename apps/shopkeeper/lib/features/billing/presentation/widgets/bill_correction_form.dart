import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../models/bill.dart';
import '../../models/lite_payment.dart';
import '../../../products/models/product_item.dart';
import 'bill_line_form.dart';
import 'bill_product_picker.dart';
import 'bill_correction_sections.dart';

typedef BillDiscountCorrection = ({
  int discount,
  String reason,
  List<BillLine>? lines,
  LitePayment? additional,
  LitePayment? refund,
});

class BillCorrectionForm extends StatefulWidget {
  const BillCorrectionForm({
    super.key,
    required this.bill,
    required this.search,
    required this.create,
  });
  final BillReceipt bill;
  final Future<List<ProductItem>> Function(String) search;
  final Future<void> Function(ProductInput) create;
  @override
  State<BillCorrectionForm> createState() => _BillCorrectionFormState();
}

class _BillCorrectionFormState extends State<BillCorrectionForm> {
  late final _discount = TextEditingController(
    text: Money.format(widget.bill.discount),
  );
  final _reason = TextEditingController();
  bool _onCredit = false;
  PaymentMethod _method = PaymentMethod.cash;
  late final _lines = List<BillLine>.of(widget.bill.lines);
  bool _changed = false;
  late final _additional = TextEditingController(
    text: Money.format(_maximumReceipt(widget.bill.summary.total)),
  );

  int _maximumReceipt(int total) {
    final b = widget.bill;
    final gap = (total - b.summary.paid).clamp(0, 99999999999).toInt();
    final customerDue = b.customerCurrentDue;
    if (customerDue == null) return gap;
    return (customerDue + total - b.summary.total).clamp(0, gap).toInt();
  }

  void _suggestPayment() {
    try {
      final discount = Money.parse(_discount.text);
      final subtotal = _lines.fold<int>(0, (sum, line) => sum + line.total);
      final total = subtotal - discount;
      _additional.text = Money.format(_maximumReceipt(total));
    } on FormatException {
      _additional.text = '0';
    }
  }

  Future<void> _add({bool custom = false}) async {
    ProductItem? product;
    if (!custom) {
      product = await showAppBottomSheet<ProductItem>(
        context,
        title: 'Maal Select Karein',
        builder: (_) =>
            BillProductPicker(search: widget.search, create: widget.create),
      );
      if (!mounted || product == null) return;
    }
    final line = await showAppBottomSheet<BillLine>(
      context,
      title: 'Maal Add Karein',
      builder: (_) => BillLineForm(product: product),
    );
    if (!mounted || line == null) return;
    setState(() {
      _lines.add(line);
      _changed = true;
      _suggestPayment();
    });
  }

  Future<void> _edit(int index) async {
    final line = await showAppBottomSheet<BillLine>(
      context,
      title: 'Maal Edit Karein',
      builder: (_) => BillLineForm(line: _lines[index]),
    );
    if (!mounted || line == null) return;
    setState(() {
      _lines[index] = line;
      _changed = true;
      _suggestPayment();
    });
  }

  @override
  void dispose() {
    _discount.dispose();
    _reason.dispose();
    _additional.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    int? discount;
    try {
      discount = Money.parse(_discount.text);
    } on FormatException {
      discount = null;
    }
    final b = widget.bill;
    final linesValid =
        _lines.isNotEmpty &&
        _lines.length <= 1000 &&
        _lines.every(
          (line) =>
              line.quantity > 0 &&
              line.quantity <= 999999999 &&
              line.rate > 0 &&
              line.rate <= 999999999,
        );
    final subtotal = linesValid
        ? _lines.fold<int>(0, (sum, line) => sum + line.total)
        : 0;
    final total =
        discount == null ||
            !linesValid ||
            subtotal > 99999999999 ||
            discount > subtotal
        ? null
        : subtotal - discount;
    final refund = total == null
        ? 0
        : (b.summary.paid - total).clamp(0, b.summary.paid).toInt();
    final gap = total == null
        ? 0
        : (total - b.summary.paid).clamp(0, 99999999999).toInt();
    final maximumReceipt = total == null ? 0 : _maximumReceipt(total);
    int? additional = 0;
    if (maximumReceipt > 0 && !_onCredit) {
      try {
        additional = Money.parse(_additional.text);
      } on FormatException {
        additional = null;
      }
    }
    final adjustedPaid = b.summary.paid - refund + (additional ?? 0);
    final remainingDue = total == null ? 0 : total - adjustedPaid;
    final paymentValid =
        additional != null &&
        additional <= maximumReceipt &&
        (maximumReceipt == 0 || _onCredit || additional > 0);
    final valid =
        total != null &&
        paymentValid &&
        remainingDue >= 0 &&
        (b.customerCurrentDue == null
            ? remainingDue == 0
            : b.customerCurrentDue! + remainingDue - b.summary.due >= 0) &&
        (_changed || discount != b.discount || additional > 0);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CorrectionBillHeader(bill: b),
        const SizedBox(height: AppSpacing.sm),
        CorrectionItems(
          lines: _lines,
          onAdd: _lines.length >= 1000 ? null : () => _add(),
          onCustom: _lines.length >= 1000 ? null : () => _add(custom: true),
          onEdit: _edit,
          onRemove: (index) => setState(() {
            _lines.removeAt(index);
            _changed = true;
            _suggestPayment();
          }),
        ),
        if (!linesValid || subtotal > 99999999999)
          const CorrectionNotice('Maal, quantity aur rate check karein.'),
        const SizedBox(height: AppSpacing.sm),
        AppTextField(
          label: 'Discount (Rs.)',
          controller: _discount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(_suggestPayment),
        ),
        const SizedBox(height: AppSpacing.sm),
        CorrectionTotals(
          previousTotal: b.summary.total,
          subtotal: subtotal,
          previousPaid: b.summary.paid,
          total: total,
        ),
        if (refund > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          CorrectionMoney(
            label: 'Refund dena hai',
            amount: refund,
            outgoing: true,
          ),
        ],
        if (maximumReceipt > 0 || refund > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(refund > 0 ? 'Refund ka tareeqa' : 'Mazeed payment ka tareeqa'),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final method in PaymentMethod.values)
                ChoiceChip(
                  label: Text(method == PaymentMethod.cash ? 'Cash' : 'Online'),
                  selected: (refund > 0 || !_onCredit) && _method == method,
                  onSelected: (_) => setState(() {
                    _method = method;
                    _onCredit = false;
                  }),
                ),
              if (maximumReceipt > 0 && b.customerCurrentDue != null)
                ChoiceChip(
                  label: const Text('Udhar'),
                  selected: _onCredit,
                  onSelected: (_) => setState(() => _onCredit = true),
                ),
            ],
          ),
          if (maximumReceipt > 0) ...[
            AppAmountRow(
              label: 'Ab zyada se zyada wasooli',
              amount: maximumReceipt,
            ),
            if (!_onCredit)
              AppTextField(
                label: 'Ab wasool karein (Rs.)',
                controller: _additional,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            if (!paymentValid)
              const CorrectionNotice(
                'Sahi payment likhein. Zero payment ke liye Udhar select karein.',
              ),
            if (paymentValid && (additional ?? 0) > 0)
              CorrectionMoney(
                label: 'Mazeed wasool',
                amount: additional!,
                outgoing: false,
              ),
          ],
        ],
        if (total != null && paymentValid) ...[
          const SizedBox(height: AppSpacing.sm),
          CorrectionPaymentSummary(
            paid: adjustedPaid,
            billDue: remainingDue,
            previousCustomerDue: b.customerCurrentDue,
            customerDue: b.customerCurrentDue == null
                ? null
                : b.customerCurrentDue! + remainingDue - b.summary.due,
          ),
        ],
        if (total != null && b.customerCurrentDue != null) ...[
          if (maximumReceipt < gap)
            const CorrectionNotice('Khata ki pehle wali wasooli dobara nahi li jayegi.'),
        ],
        if (total != null &&
            paymentValid &&
            b.customerCurrentDue == null &&
            remainingDue > 0)
          const CorrectionNotice('Cash customer ka bill poora ada karein.'),
        if (total != null &&
            !valid &&
            b.customerCurrentDue != null &&
            b.customerCurrentDue! + remainingDue - b.summary.due < 0)
          const CorrectionNotice(
            'Pehle ki wasooli ki wajah se customer ka balance negative ho jayega.',
          ),
        if (b.commissions.isNotEmpty)
          const CorrectionNotice('Painter commission aur uski payment nahi badlegi.', neutral: true),
        const SizedBox(height: AppSpacing.md),
        AppTextField(label: 'Wajah (optional)', controller: _reason),
      ],
    );
    final save = AppButton(
          label: 'Correction Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: valid
              ? () async {
                  final amount = additional ?? 0;
                  if (refund > 0 || amount > 0) {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Payment confirm karein'),
                        content: Text(
                          refund > 0
                              ? 'Customer ko Rs. ${Money.format(refund)} refund de diya hai?'
                              : 'Customer se Rs. ${Money.format(amount)} wasool kar liye hain?',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Wapas'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Confirm'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                  }
                  Navigator.pop<BillDiscountCorrection>(context, (
                    discount: discount!,
                    reason: _reason.text.trim(),
                    lines: _changed ? List<BillLine>.of(_lines) : null,
                    additional: amount > 0
                        ? LitePayment(_method, amount)
                        : null,
                    refund: refund > 0 ? LitePayment(_method, refund) : null,
                  ));
                }
              : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight || constraints.maxHeight < 180) {
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [body, const SizedBox(height: AppSpacing.sm), save],
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: body,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            save,
          ],
        );
      },
    );
  }
}
