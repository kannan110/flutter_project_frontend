import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import 'package:rooster_trader/core/util/number_input.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CUSTOMER / CUTTING RATE — card on the customer's page
//
// Sets the customer's own rate per product at any time after the shop was
// added. Same data and same RPC (set_customer_rate) as Pricing > Customer
// Rates, so both places always show the same rates.
// ─────────────────────────────────────────────────────────────────────────────

const _types = [
  ('flat_discount', 'Flat Discount (Cutting Charge)'),
  ('flat_premium',  'Flat Premium (Extra Charge)'),
  ('fixed',         'Fixed Rate (₹/kg)'),
  ('contract',      'Contract Rate (₹/kg)'),
  ('pct_discount',  'Percentage Discount (%)'),
  ('pct_premium',   'Percentage Premium (%)'),
];

bool _isFixed(String type) => type == 'fixed' || type == 'contract';

double _valueOf(Map rate) =>
    ((_isFixed(rate['pricing_type'] as String? ?? '')
            ? rate['rate_per_kg']
            : rate['adjustment_value']) as num?)
        ?.toDouble() ?? 0;

String _plain(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _describe(Map rate) {
  final v = _plain(_valueOf(rate));
  return switch (rate['pricing_type']) {
    'flat_discount' => 'Zone rate − ₹$v',
    'flat_premium'  => 'Zone rate + ₹$v',
    'pct_discount'  => 'Zone rate − $v%',
    'pct_premium'   => 'Zone rate + $v%',
    'contract'      => 'Contract ₹$v/kg',
    _               => 'Fixed ₹$v/kg',
  };
}

class CustomerRatesCard extends StatefulWidget {
  const CustomerRatesCard({super.key, required this.traderId, required this.retailerId});

  final String traderId;
  final String retailerId;

  @override
  State<CustomerRatesCard> createState() => _CustomerRatesCardState();
}

class _CustomerRatesCardState extends State<CustomerRatesCard> {
  final _c = Supabase.instance.client;
  List<({String id, String name})> _products = const [];
  Map<String, Map<String, dynamic>> _rates = const {}; // by product id
  bool _loading = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Future.wait<dynamic>([
        _c.from('trader_products')
            .select('sort_order, master_products(id, name)')
            .eq('trader_id', widget.traderId)
            .eq('is_enabled', true)
            .order('sort_order'),
        _c.from('retailer_rates')
            .select('product_id, pricing_type, rate_per_kg, adjustment_value, '
                'expiry_date, master_products(name)')
            .eq('trader_id', widget.traderId)
            .eq('retailer_id', widget.retailerId)
            .eq('is_active', true)
            .order('effective_date', ascending: false)
            .order('created_at', ascending: false),
      ]);
      final products = [
        for (final p in res[0] as List)
          if (p['master_products'] != null)
            (id: p['master_products']['id'] as String,
             name: p['master_products']['name'] as String? ?? '—'),
      ];
      final rates = <String, Map<String, dynamic>>{};
      for (final r in res[1] as List) {
        final pid = r['product_id'] as String;
        rates.putIfAbsent(pid, () => Map<String, dynamic>.from(r as Map));
        // A rate on a product that has since been switched off still shows.
        if (!products.any((p) => p.id == pid)) {
          products.add((id: pid, name: r['master_products']?['name'] as String? ?? '—'));
        }
      }
      if (mounted) {
        setState(() {
          _products = products;
          _rates = rates;
          _loading = _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() { _loading = false; _failed = true; });
    }
  }

  Future<void> _edit(({String id, String name}) product) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RateSheet(
        traderId: widget.traderId,
        retailerId: widget.retailerId,
        productId: product.id,
        productName: product.name,
        current: _rates[product.id],
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Widget _row(({String id, String name}) p) {
    final rate = _rates[p.id];
    final expiry = DateTime.tryParse(rate?['expiry_date'] as String? ?? '');
    final expired = expiry != null && expiry.isBefore(DateUtils.dateOnly(DateTime.now()));
    return Row(children: [
      Expanded(child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          Text(
            rate == null
                ? 'Zone rate'
                : '${_describe(rate)}${expiry == null ? '' : ' · ${expired ? 'expired' : 'until'} ${DateFormat('d MMM yyyy').format(expiry)}'}',
            style: TextStyle(fontSize: 12,
                fontWeight: rate == null ? FontWeight.w500 : FontWeight.w700,
                color: rate == null ? kTextHint : expired ? Colors.red : Colors.green.shade700),
          ),
        ]),
      )),
      TextButton(
        onPressed: () => _edit(p),
        child: Text(rate == null ? 'Set' : 'Edit', style: const TextStyle(fontSize: 12)),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader('CUSTOMER / CUTTING RATE'),
      if (_loading)
        const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
      else if (_failed)
        Row(children: [
          const Expanded(child: Text('Could not load the rates',
              style: TextStyle(fontSize: 12, color: Colors.red))),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ])
      else if (_products.isEmpty)
        const Text('No active products found. Enable products first.',
            style: TextStyle(fontSize: 12, color: kTextHint))
      else
        for (final p in _products) _row(p),
    ])),
  );
}

// ─────────────────────────────────────────────────────────────────────────────

class _RateSheet extends StatefulWidget {
  const _RateSheet({
    required this.traderId,
    required this.retailerId,
    required this.productId,
    required this.productName,
    required this.current,
  });

  final String traderId, retailerId, productId, productName;
  final Map<String, dynamic>? current;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  final _c = Supabase.instance.client;
  late String _type = widget.current?['pricing_type'] as String? ?? 'flat_discount';
  late final _value = TextEditingController(
      text: widget.current == null ? '' : _plain(_valueOf(widget.current!)));
  bool _saving = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      showSuccess(context, done);
      Navigator.of(context, rootNavigator: true).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showError(context, e is PostgrestException ? e.message : e.toString());
      }
    }
  }

  void _save() {
    final v = double.tryParse(_value.text.trim()) ?? 0;
    if (v <= 0) {
      showError(context, 'Enter a value greater than 0');
      return;
    }
    if (_type == 'pct_discount' && v >= 100) {
      showError(context, 'The discount must be less than 100%');
      return;
    }
    // Editing the amount keeps an end date that is still to come; an expired
    // rate is renewed without one.
    final today = DateUtils.dateOnly(DateTime.now());
    final until = DateTime.tryParse(widget.current?['expiry_date'] as String? ?? '');
    _run(
      () => _c.rpc('set_customer_rate', params: {
        'p_trader_id':      widget.traderId,
        'p_retailer_id':    widget.retailerId,
        'p_product_id':     widget.productId,
        'p_pricing_type':   _type,
        'p_effective_date': DateFormat('yyyy-MM-dd').format(today),
        if (until != null && !until.isBefore(today))
          'p_expiry_date':  DateFormat('yyyy-MM-dd').format(until),
        if (_isFixed(_type)) 'p_rate_per_kg': v else 'p_adjustment_value': v,
      }),
      '${widget.productName} rate saved ✓',
    );
  }

  // Same as Pricing > Customer Rates: the rate is switched off, not erased.
  Future<void> _remove() async {
    final ok = await confirmDialog(context,
        title: 'Remove Rate',
        message: '${widget.productName} will use the zone rate for this customer again.',
        confirmText: 'Remove');
    if (!ok || !mounted) return;
    await _run(
      () => _c.from('retailer_rates').update({'is_active': false})
          .eq('trader_id', widget.traderId)
          .eq('retailer_id', widget.retailerId)
          .eq('product_id', widget.productId)
          .eq('is_active', true),
      '${widget.productName} uses the zone rate now',
    );
  }

  @override
  Widget build(BuildContext context) {
    final pct = _type.startsWith('pct');
    return Container(
      decoration: const BoxDecoration(
        color: kBgPage,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${widget.productName} rate',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Pricing Type'),
            items: [
              for (final t in _types) DropdownMenuItem(value: t.$1, child: Text(t.$2)),
            ],
            onChanged: (v) { if (v != null) setState(() => _type = v); },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _value,
            autofocus: true,
            inputFormatters: moneyInputFormatters,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _isFixed(_type) ? 'Rate per kg' : pct ? 'Percentage' : 'Amount per kg',
              prefixText: pct ? null : '₹ ',
              suffixText: pct ? '%' : '/kg',
              helperText: _isFixed(_type)
                  ? 'The final rate charged to this customer'
                  : 'Applied to the zone rate, for new bills from today',
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 20, height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Save Rate'),
          ),
          if (widget.current != null)
            TextButton(
              onPressed: _saving ? null : _remove,
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Remove (use zone rate)'),
            ),
        ],
      )),
    );
  }
}
