import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/money_calculator.dart';
import '../../../../domain/entities/vikshha_entities.dart';

class QuotationEditorDialog extends StatefulWidget {
  const QuotationEditorDialog({
    super.key,
    required this.customers,
    required this.leads,
    required this.products,
    required this.plots,
    this.preselectedPlot,
    this.preselectedLead,
  });

  final List<dynamic> customers;
  final List<Lead> leads;
  final List<dynamic> products;
  final List<Plot> plots;
  final Plot? preselectedPlot;
  final Lead? preselectedLead;

  @override
  State<QuotationEditorDialog> createState() => _QuotationEditorDialogState();
}

class _QuotationEditorDialogState extends State<QuotationEditorDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _quoteNumCtrl;
  late final TextEditingController _custNameCtrl;
  late final TextEditingController _custPhoneCtrl;
  late final TextEditingController _termsCtrl;
  late final TextEditingController _notesCtrl;

  // Inline item composer controllers (no nested dialog!)
  String _itemType = 'product';
  int? _selectedRefId;
  final _itemDescCtrl = TextEditingController();
  final _itemQtyCtrl = TextEditingController(text: '1');
  final _itemPriceCtrl = TextEditingController(text: '');
  final _itemDiscCtrl = TextEditingController(text: '0');
  final _itemGstCtrl = TextEditingController(text: '0');
  bool _showItemComposer = false;

  int? _customerId;
  int? _leadId;
  DateTime _validUntil = DateTime.now().add(const Duration(days: 15));

  final List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _quoteNumCtrl = TextEditingController(
      text: 'QT-${now.year}-${now.millisecondsSinceEpoch.toString().substring(8)}',
    );
    _custNameCtrl = TextEditingController(text: widget.preselectedLead?.name ?? '');
    _custPhoneCtrl = TextEditingController(text: widget.preselectedLead?.phone ?? '');
    _termsCtrl = TextEditingController(
      text: '1. Quotation valid for 15 days.\n2. 20% advance required upon confirmation.\n3. Subject to Hubli jurisdiction.',
    );
    _notesCtrl = TextEditingController();
    _leadId = widget.preselectedLead?.id;

    if (widget.preselectedPlot != null) {
      final p = widget.preselectedPlot!;
      _items.add({
        'itemType': 'plot',
        'referenceId': p.id,
        'description': 'Plot ${p.uniquePlotId} (${p.dimensions}, ${p.areaSqFt.toStringAsFixed(0)} Sq.Ft.)',
        'quantity': 1.0,
        'unitPrice': p.totalPrice,
        'discount': 0.0,
        'gstRate': 0.0,
        'total': p.totalPrice,
      });
    } else {
      _showItemComposer = true;
    }
  }

  void _resetItemComposer({String? newType}) {
    setState(() {
      if (newType != null) _itemType = newType;
      _selectedRefId = null;
      _itemDescCtrl.clear();
      _itemQtyCtrl.text = '1';
      _itemPriceCtrl.clear();
      _itemDiscCtrl.text = '0';
      _itemGstCtrl.text = '0';
    });
  }

  void _commitComposerItem() {
    final desc = _itemDescCtrl.text.trim();
    if (desc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a product/plot or enter an item description.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    final qty = double.tryParse(_itemQtyCtrl.text.trim()) ?? 1.0;
    final price = double.tryParse(_itemPriceCtrl.text.trim()) ?? 0.0;
    final disc = double.tryParse(_itemDiscCtrl.text.trim()) ?? 0.0;
    final gst = double.tryParse(_itemGstCtrl.text.trim()) ?? 0.0;

    if (qty <= 0 || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid quantity and unit price.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final lineBase = (qty * price) - disc;
    final tax = lineBase * (gst / 100);
    final total = (lineBase + tax).clamp(0.0, double.infinity);

    setState(() {
      _items.add({
        'itemType': _itemType,
        'referenceId': _selectedRefId,
        'description': desc,
        'quantity': qty,
        'unitPrice': price,
        'discount': disc,
        'gstRate': gst,
        'total': total,
      });
      _resetItemComposer();
      _showItemComposer = false;
    });
  }

  double get _subtotal => _items.fold(
        0.0,
        (sum, i) => sum + ((i['quantity'] as num).toDouble() * (i['unitPrice'] as num).toDouble()),
      );
  double get _discountTotal => _items.fold(0.0, (sum, i) => sum + (i['discount'] as num).toDouble());
  double get _taxTotal {
    double tax = 0.0;
    for (final i in _items) {
      final base = ((i['quantity'] as num).toDouble() * (i['unitPrice'] as num).toDouble()) -
          (i['discount'] as num).toDouble();
      tax += base * ((i['gstRate'] as num).toDouble() / 100);
    }
    return tax;
  }

  double get _grandTotal => _subtotal - _discountTotal + _taxTotal;

  @override
  void dispose() {
    _quoteNumCtrl.dispose();
    _custNameCtrl.dispose();
    _custPhoneCtrl.dispose();
    _termsCtrl.dispose();
    _notesCtrl.dispose();
    _itemDescCtrl.dispose();
    _itemQtyCtrl.dispose();
    _itemPriceCtrl.dispose();
    _itemDiscCtrl.dispose();
    _itemGstCtrl.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration(String label, {IconData? icon, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon != null ? Icon(icon, size: 18) : null,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: AppRadii.md),
      enabledBorder: OutlineInputBorder(
        borderRadius: AppRadii.md,
        borderSide: const BorderSide(color: AppColors.border),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 680, maxHeight: screenH * 0.9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: const BoxDecoration(
                color: AppColors.primary,
              ),
              child: Row(
                children: [
                  const Icon(TablerIcons.fileInvoice, color: Colors.white, size: 22),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Create Official Quotation',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        Text(
                          'Select client, add products or services, and generate estimate',
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(TablerIcons.x, color: Colors.white, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Body
            Flexible(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Section 1: Quotation Metadata
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: AppRadii.md,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '1. QUOTATION & CLIENT DETAILS',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _quoteNumCtrl,
                                    decoration: _fieldDecoration('Quotation No. *', icon: TablerIcons.hash),
                                    validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: InkWell(
                                    onTap: () async {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate: _validUntil,
                                        firstDate: DateTime.now(),
                                        lastDate: DateTime.now().add(const Duration(days: 180)),
                                      );
                                      if (picked != null) setState(() => _validUntil = picked);
                                    },
                                    child: InputDecorator(
                                      decoration: _fieldDecoration('Valid Until', icon: TablerIcons.calendar),
                                      child: Text(
                                        _validUntil.toLocal().toString().substring(0, 10),
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (widget.customers.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              DropdownButtonFormField<int?>(
                                initialValue: _customerId,
                                isExpanded: true,
                                decoration: _fieldDecoration('Quick Select Saved Customer (Optional)', icon: TablerIcons.users),
                                items: [
                                  const DropdownMenuItem<int?>(value: null, child: Text('Manual / New Client')),
                                  ...widget.customers.map<DropdownMenuItem<int?>>((c) {
                                    return DropdownMenuItem<int?>(
                                      value: c.id as int,
                                      child: Text('${c.name} (${c.phone ?? "No phone"})', overflow: TextOverflow.ellipsis),
                                    );
                                  }),
                                ],
                                onChanged: (val) {
                                  setState(() {
                                    _customerId = val;
                                    if (val != null) {
                                      final c = widget.customers.firstWhere((e) => e.id == val);
                                      _custNameCtrl.text = (c.name as String?) ?? '';
                                      _custPhoneCtrl.text = (c.phone as String?) ?? '';
                                    }
                                  });
                                },
                              ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextFormField(
                                    controller: _custNameCtrl,
                                    decoration: _fieldDecoration('Client Name *', icon: TablerIcons.user),
                                    validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: _custPhoneCtrl,
                                    keyboardType: TextInputType.phone,
                                    decoration: _fieldDecoration('Phone *', icon: TablerIcons.phone),
                                    validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Section 2: Line Items & Inline Composer
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: AppRadii.md,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '2. LINE ITEMS (${_items.length})',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                                ),
                                FilledButton.tonalIcon(
                                  icon: Icon(_showItemComposer ? TablerIcons.chevronUp : TablerIcons.plus, size: 16),
                                  label: Text(_showItemComposer ? 'Hide Form' : 'Add Item'),
                                  onPressed: () => setState(() => _showItemComposer = !_showItemComposer),
                                ),
                              ],
                            ),

                            if (_showItemComposer) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: AppRadii.md,
                                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    SegmentedButton<String>(
                                      segments: const [
                                        ButtonSegment(value: 'product', label: Text('Product'), icon: Icon(TablerIcons.leaf, size: 15)),
                                        ButtonSegment(value: 'plot', label: Text('Plot'), icon: Icon(TablerIcons.mapPin, size: 15)),
                                        ButtonSegment(value: 'service', label: Text('Service'), icon: Icon(TablerIcons.tools, size: 15)),
                                      ],
                                      selected: {_itemType},
                                      onSelectionChanged: (set) => _resetItemComposer(newType: set.first),
                                    ),
                                    const SizedBox(height: 10),
                                    if (_itemType == 'product')
                                      DropdownButtonFormField<int?>(
                                        initialValue: _selectedRefId,
                                        isExpanded: true,
                                        decoration: _fieldDecoration('Select Nursery Product'),
                                        items: widget.products.map<DropdownMenuItem<int?>>((p) {
                                          return DropdownMenuItem<int?>(
                                            value: p.id as int,
                                            child: Text('${p.name} (₹${p.price})', overflow: TextOverflow.ellipsis),
                                          );
                                        }).toList(),
                                        onChanged: (val) {
                                          if (val != null) {
                                            final p = widget.products.firstWhere((e) => e.id == val);
                                            setState(() {
                                              _selectedRefId = val;
                                              _itemDescCtrl.text = p.name as String;
                                              _itemPriceCtrl.text = (p.price as num).toStringAsFixed(2);
                                              _itemGstCtrl.text = ((p.gstRate as num?) ?? 0.0).toStringAsFixed(0);
                                            });
                                          }
                                        },
                                      )
                                    else if (_itemType == 'plot')
                                      DropdownButtonFormField<int?>(
                                        initialValue: _selectedRefId,
                                        isExpanded: true,
                                        decoration: _fieldDecoration('Select Plot'),
                                        items: widget.plots.map((p) {
                                          return DropdownMenuItem<int?>(
                                            value: p.id,
                                            child: Text('${p.uniquePlotId} - ${p.dimensions} (₹${p.totalPrice.toStringAsFixed(0)})', overflow: TextOverflow.ellipsis),
                                          );
                                        }).toList(),
                                        onChanged: (val) {
                                          if (val != null) {
                                            final p = widget.plots.firstWhere((e) => e.id == val);
                                            setState(() {
                                              _selectedRefId = val;
                                              _itemDescCtrl.text = 'Plot ${p.uniquePlotId} (${p.dimensions})';
                                              _itemPriceCtrl.text = p.totalPrice.toStringAsFixed(0);
                                              _itemGstCtrl.text = '0';
                                            });
                                          }
                                        },
                                      ),
                                    if (_itemType != 'service') const SizedBox(height: 10),
                                    TextFormField(
                                      controller: _itemDescCtrl,
                                      decoration: _fieldDecoration('Item Description *', hint: 'e.g. Red Sandalwood Sapling'),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextFormField(
                                            controller: _itemQtyCtrl,
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            decoration: _fieldDecoration('Qty'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextFormField(
                                            controller: _itemPriceCtrl,
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            decoration: _fieldDecoration('Price (₹)'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextFormField(
                                            controller: _itemDiscCtrl,
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            decoration: _fieldDecoration('Disc (₹)'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextFormField(
                                            controller: _itemGstCtrl,
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            decoration: _fieldDecoration('GST %'),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    FilledButton.icon(
                                      icon: const Icon(TablerIcons.check, size: 16),
                                      label: const Text('Add Line Item'),
                                      onPressed: _commitComposerItem,
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 10),
                            if (_items.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(16),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: AppRadii.md,
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: const Text(
                                  'No items added yet. Use the form above to add items.',
                                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                                ),
                              )
                            else
                              ..._items.asMap().entries.map((entry) {
                                final idx = entry.key;
                                final itm = entry.value;
                                return Card(
                                  elevation: 0,
                                  color: Colors.white,
                                  margin: const EdgeInsets.only(bottom: 6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppRadii.md,
                                    side: const BorderSide(color: AppColors.border),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    title: Text(
                                      itm['description'] as String,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      'Qty: ${itm['quantity']} × ₹${itm['unitPrice']} • Disc: ₹${itm['discount']} • GST: ${itm['gstRate']}%',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          MoneyCalculator.formatCurrency((itm['total'] as num).toDouble()),
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.primaryDark),
                                        ),
                                        IconButton(
                                          icon: const Icon(TablerIcons.trash, size: 17, color: AppColors.error),
                                          onPressed: () => setState(() => _items.removeAt(idx)),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Section 3: Totals & Terms
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer.withValues(alpha: 0.4),
                          borderRadius: AppRadii.md,
                          border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
                        ),
                        child: Column(
                          children: [
                            _summaryRow('Subtotal', MoneyCalculator.formatCurrency(_subtotal)),
                            if (_discountTotal > 0)
                              _summaryRow('Discount', '-${MoneyCalculator.formatCurrency(_discountTotal)}', color: AppColors.error),
                            if (_taxTotal > 0)
                              _summaryRow('GST Total', '+${MoneyCalculator.formatCurrency(_taxTotal)}'),
                            const Divider(height: 14),
                            _summaryRow(
                              'Grand Total',
                              MoneyCalculator.formatCurrency(_grandTotal),
                              bold: true,
                              color: AppColors.primaryDark,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _termsCtrl,
                        maxLines: 2,
                        decoration: _fieldDecoration('Terms & Conditions'),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _notesCtrl,
                        maxLines: 2,
                        decoration: _fieldDecoration('Internal / Client Notes (Optional)'),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Sticky Bottom Action Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      icon: const Icon(TablerIcons.fileCheck, size: 18),
                      label: const Text('Save & Generate Quotation'),
                      onPressed: () {
                        if (!_formKey.currentState!.validate()) return;
                        if (_items.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Please add at least one line item.')),
                          );
                          return;
                        }
                        Navigator.of(context).pop({
                          'quotationNumber': _quoteNumCtrl.text.trim(),
                          'customerId': _customerId,
                          'leadId': _leadId,
                          'customerName': _custNameCtrl.text.trim(),
                          'customerPhone': _custPhoneCtrl.text.trim(),
                          'validUntil': _validUntil,
                          'subtotal': _subtotal,
                          'discountTotal': _discountTotal,
                          'taxTotal': _taxTotal,
                          'cgstTotal': _taxTotal / 2,
                          'sgstTotal': _taxTotal / 2,
                          'igstTotal': 0.0,
                          'totalAmount': _grandTotal,
                          'status': 'sent',
                          'terms': _termsCtrl.text.trim(),
                          'notes': _notesCtrl.text.trim(),
                          'items': _items,
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: color ?? AppColors.textPrimary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 16 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
