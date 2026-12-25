import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/providers/session_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/layouts/responsive_layout.dart';
import 'package:rooster_trader/core/util/number_input.dart';

class RetailerLedgerScreen extends ConsumerStatefulWidget {
  const RetailerLedgerScreen({super.key, required this.retailerId});
  final String retailerId;
  @override ConsumerState<RetailerLedgerScreen> createState() => _S();
}
class _S extends ConsumerState<RetailerLedgerScreen> {
  final _c = Supabase.instance.client;
  Map<String,dynamic>? _retailer;
  List<Map<String,dynamic>> _entries = [];
  Set<String> _reversedIds = {};
  double _outstanding = 0, _totalDebit = 0, _totalCredit = 0;
  bool _loading = true;
  String _filter = 'all'; // all, debit, credit
  DateTime? _fromDate, _toDate;

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final r = await _c.from('retailers')
          .select('id,shop_name,owner_name,phone,credit_limit,supervisor_id').eq('id', widget.retailerId).maybeSingle();

      var q = _c.from('ledger_entries')
          .select('id,entry_type,amount,payment_mode,description,entry_date,created_at,source_type,doc_no,manual_doc_no')
          .eq('retailer_id', widget.retailerId);
      if (_filter == 'debit')  q = q.eq('entry_type', 'debit');
      if (_filter == 'credit') q = q.eq('entry_type', 'credit');
      if (_fromDate != null) q = q.gte('entry_date', _fromDate!.toIso8601String().split('T')[0]);
      if (_toDate   != null) q = q.lte('entry_date', _toDate!.toIso8601String().split('T')[0]);

      final e = await q.order('entry_date', ascending: false).order('created_at', ascending: false).limit(200);
      final rawEntries = List<Map<String,dynamic>>.from(e);

      // Which credits have already been reversed/edited — used both to
      // hide the Edit/Remove affordance on entries that can't be touched
      // again, AND (ROOT CAUSE FIX, Cash Collection Edit/Remove reporting
      // audit) to hide the now-superseded original entry itself, and any
      // payment_reversal row, from the customer-facing ledger view —
      // only the latest effective collection should ever be shown here.
      final reversedRows = await _c.from('retailer_payment_audit_log')
          .select('original_entry_id').eq('retailer_id', widget.retailerId);
      final reversedIds = List<Map<String,dynamic>>.from(reversedRows)
          .map((r) => r['original_entry_id'] as String).toSet();

      // Retailer to Retailer Transfer: edits/deletes post reversing rows
      // instead of changing the ledger. Show only the current posting of each
      // active transfer (with its RTR Doc No), never reversals or the rows
      // they cancelled — same rule as get_retailer_statement.
      var transferRows = <Map<String,dynamic>>[];
      try {
        transferRows = List<Map<String,dynamic>>.from(await _c.from('retailer_transfers')
            .select('doc_no,from_ledger_id,to_ledger_id')
            .eq('status', 'active')
            .or('from_retailer_id.eq.${widget.retailerId},to_retailer_id.eq.${widget.retailerId}'));
      } catch (_) {
        // Transfers not set up on this database yet — nothing to show.
      }
      final transferDocNo = <String, String>{
        for (final t in transferRows) ...{
          if (t['from_ledger_id'] != null) t['from_ledger_id'] as String: t['doc_no'] as String,
          if (t['to_ledger_id'] != null) t['to_ledger_id'] as String: t['doc_no'] as String,
        }
      };

      final entries = rawEntries.where((x) =>
      x['source_type'] != 'payment_reversal' &&
          x['source_type'] != 'retailer_transfer_reversal' &&
          !(x['source_type'] == 'retailer_transfer' && !transferDocNo.containsKey(x['id'])) &&
          !(x['entry_type'] == 'credit' && reversedIds.contains(x['id']))
      ).map((x) => x['source_type'] == 'retailer_transfer'
          ? {...x, 'doc_no': transferDocNo[x['id']]}
          : x).toList();

      // Compute totals from ALL entries (not filtered) for outstanding —
      // this signed debit-credit sum must NOT exclude reversals/originals,
      // it already nets them correctly and must stay that way.
      final all = List<Map<String,dynamic>>.from(await _c.from('ledger_entries')
          .select('entry_type,amount').eq('retailer_id', widget.retailerId));
      double debit = 0, credit = 0;
      for (final x in all) {
        if (x['entry_type'] == 'debit')  debit  += (x['amount'] as num).toDouble();
        if (x['entry_type'] == 'credit') credit += (x['amount'] as num).toDouble();
      }
      // Filtered totals — from the already-cleaned `entries` list, so
      // superseded/removed collections never inflate these either.
      double fd = 0, fc = 0;
      for (final x in entries) {
        if (x['entry_type'] == 'debit')  fd += (x['amount'] as num).toDouble();
        if (x['entry_type'] == 'credit') fc += (x['amount'] as num).toDouble();
      }

      if (mounted) setState(() { _retailer = r; _entries = entries; _reversedIds = reversedIds; _outstanding = debit - credit; _totalDebit = fd; _totalCredit = fc; _loading = false; });
    } catch (e) { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _recordPayment() async {
    final amtCtrl  = TextEditingController();
    final descCtrl = TextEditingController();
    final manualDocCtrl = TextEditingController();
    String mode = 'cash';
    DateTime entryDate = DateTime.now();
    final tid = ref.read(appUserProvider).valueOrNull?.traderId;
    final uid = ref.read(appUserProvider).valueOrNull?.userId;

    // Doc No preview (CSH-YYYYMM-XXXXX) — the real number is assigned by
    // record_payment on save; this only shows what it will most likely be.
    Future<String?> previewDocNo(DateTime d) async {
      try {
        return await _c.rpc('preview_cash_collection_doc_no', params: {
          'p_trader_id': tid,
          'p_date': DateFormat('yyyy-MM-dd').format(d),
        }) as String?;
      } catch (_) {
        return null;
      }
    }
    String? docNo = await previewDocNo(entryDate);

    // Supervisor — active supervisors; pre-selected with the retailer's
    // assigned supervisor (retailers.supervisor_id) when there is one.
    List<Map<String, dynamic>> supervisors = [];
    try {
      supervisors = List<Map<String, dynamic>>.from(await _c
          .from('supervisor_profiles')
          .select('id,name')
          .eq('trader_id', tid as Object)
          .eq('is_active', true)
          .order('name'));
    } catch (_) {}
    final assignedSupervisorId = _retailer?['supervisor_id'] as String?;
    String? supervisorId =
        supervisors.any((s) => s['id'] == assignedSupervisorId) ? assignedSupervisorId : null;
    if (!mounted) return;

    await showModalBottomSheet(context: context, isScrollControlled: true, useRootNavigator: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) => Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: StatefulBuilder(builder: (_, ss) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Collect Payment — ${_retailer?['shop_name'] ?? ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text('Outstanding: ${Fmt.amount(_outstanding)}', style: TextStyle(fontSize: 12, color: _outstanding > 0 ? Colors.orange : Colors.green, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Doc No (auto)',
                      prefixIcon: Icon(Icons.tag, size: 18)),
                  child: Text(docNo ?? 'Assigned on save',
                      style: TextStyle(fontWeight: FontWeight.w700,
                          color: docNo == null ? kTextHint : kNavy)),
                )),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: manualDocCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Man. Doc No (optional)'))),
              ]),
              if (supervisors.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  initialValue: supervisorId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Supervisor',
                    prefixIcon: const Icon(Icons.supervisor_account_outlined, size: 18),
                    helperText: assignedSupervisorId != null && supervisorId == assignedSupervisorId
                        ? 'Assigned to this retailer'
                        : null,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('No supervisor')),
                    for (final s in supervisors)
                      DropdownMenuItem<String?>(
                          value: s['id'] as String,
                          child: Text(s['name'] as String? ?? '—', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => ss(() => supervisorId = v),
                ),
              ],
              const SizedBox(height: 10),
              TextField(controller: amtCtrl, inputFormatters: moneyInputFormatters, keyboardType: const TextInputType.numberWithOptions(decimal: true), autofocus: true,
                  decoration: const InputDecoration(labelText: 'Amount received (₹) *', prefixText: '₹')),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                  segments: const [ButtonSegment(value:'cash',label:Text('Cash')), ButtonSegment(value:'upi',label:Text('UPI')), ButtonSegment(value:'bank',label:Text('Bank'))],
                  selected: {mode}, onSelectionChanged: (s) => ss(() => mode = s.first)),
              const SizedBox(height: 10),
              // Business Date — defaults to today, editable, never future —
              // lets the trader record a payment collected a few days ago
              // (e.g. entering 3-5 days of pending cash collections on a
              // catch-up day) so it lands on the correct day everywhere
              // downstream (Customer Ledger, P&L, Cash Flow) instead of
              // always being stamped with today's date.
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: entryDate,
                    firstDate: DateTime.now().subtract(const Duration(days: 365)),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) {
                    ss(() => entryDate = picked);
                    final n = await previewDocNo(picked);
                    ss(() => docNo = n);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Business Date',
                      prefixIcon: Icon(Icons.calendar_today_outlined, size: 18)),
                  child: Text(DateFormat('d MMM yyyy').format(entryDate)),
                ),
              ),
              const SizedBox(height: 10),
              TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Reference / Notes (optional)')),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim());
                if (amt == null || amt <= 0) return;
                Navigator.of(ctx, rootNavigator: true).pop();
                try {
                  final entryId = await _c.rpc('record_payment', params: {
                    'p_trader_id': tid, 'p_retailer_id': widget.retailerId,
                    'p_amount': amt, 'p_payment_mode': mode,
                    'p_description': descCtrl.text.trim().isEmpty ? 'Payment via $mode' : descCtrl.text.trim(),
                    'p_recorded_by': uid,
                    'p_entry_date': DateFormat('yyyy-MM-dd').format(entryDate),
                    'p_assign_doc_no': true,
                    if (manualDocCtrl.text.trim().isNotEmpty)
                      'p_manual_doc_no': manualDocCtrl.text.trim(),
                    if (supervisorId != null) 'p_supervisor_id': supervisorId,
                  });
                  String? savedDoc;
                  try {
                    final row = await _c.from('ledger_entries')
                        .select('doc_no').eq('id', entryId as String).maybeSingle();
                    savedDoc = row?['doc_no'] as String?;
                  } catch (_) {}
                  _load();
                  if (mounted) {
                    showSuccess(context,
                        'Payment recorded ✓${savedDoc != null ? '\nDoc No: $savedDoc' : ''}');
                  }
                } catch (e) { if (mounted) showError(context, e.toString()); }
              }, child: const Text('Record Payment')),
            ]))));
    // controllers are ephemeral locals — GC handles disposal
  }

  /// Expense paid on behalf of this customer — adds to their outstanding.
  Future<void> _recordExpense() async {
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, useRootNavigator: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _CustomerExpenseSheet(
        retailerId: widget.retailerId,
        shopName: _retailer?['shop_name'] as String? ?? '',
        outstanding: _outstanding,
      ),
    );
    if (saved == true && mounted) {
      showSuccess(context, 'Expense added ✓');
      _load();
    }
  }

  Future<void> _confirmAndReverseCollection(Map<String, dynamic> entry) async {
    final reasonCtrl = TextEditingController();
    final amt = Fmt.amount((entry['amount'] as num).toDouble());

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        String? error;
        return StatefulBuilder(builder: (dialogCtx, setDialogState) {
          return AlertDialog(
            title: const Text('Remove this collection?'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$amt — ${entry['description'] ?? 'Payment'}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              const SizedBox(height: 6),
              const Text(
                'This posts a reversal entry dated today — the original stays '
                    'in the ledger for audit. Outstanding, Customer Ledger and '
                    'reports update immediately.',
                style: TextStyle(fontSize: 12, color: kTextSub),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reasonCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Reason (required)',
                  hintText: 'e.g. Recorded by mistake',
                  errorText: error,
                  isDense: true,
                ),
                textCapitalization: TextCapitalization.sentences,
              ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx, false), child: const Text('Cancel')),
              TextButton(
                onPressed: () {
                  if (reasonCtrl.text.trim().isEmpty) {
                    setDialogState(() => error = 'Please enter a reason');
                    return;
                  }
                  Navigator.pop(dialogCtx, true);
                },
                child: const Text('Remove', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700)),
              ),
            ],
          );
        });
      },
    );
    if (confirmed != true) return;

    final reason = reasonCtrl.text.trim();
    final uid = ref.read(appUserProvider).valueOrNull?.userId;
    try {
      await _c.rpc('reverse_collection', params: {
        'p_entry_id': entry['id'],
        'p_reason': reason,
        'p_reversed_by': uid,
      });
      if (mounted) { showSuccess(context, 'Collection removed ✓'); _load(); }
    } catch (e) {
      if (mounted) showError(context, e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _openEditCollection(Map<String, dynamic> entry) async {
    final amtCtrl = TextEditingController(text: '${entry['amount']}');
    final descCtrl = TextEditingController(text: entry['description'] as String? ?? '');
    final reasonCtrl = TextEditingController();
    String mode = entry['payment_mode'] as String? ?? 'cash';
    DateTime entryDate = DateTime.tryParse(entry['entry_date'] as String? ?? '') ?? DateTime.now();
    final uid = ref.read(appUserProvider).valueOrNull?.userId;

    await showModalBottomSheet(
      context: context, isScrollControlled: true, useRootNavigator: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: StatefulBuilder(builder: (_, ss) => SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Edit Collection', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text(
              'This reverses the original entry and records a corrected one — '
                  'the original stays in the ledger for audit.',
              style: TextStyle(fontSize: 12, color: kTextSub),
            ),
            const SizedBox(height: 14),
            TextField(controller: amtCtrl, inputFormatters: moneyInputFormatters, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount (₹) *', prefixText: '₹')),
            const SizedBox(height: 10),
            SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'cash', label: Text('Cash')),
                  ButtonSegment(value: 'upi', label: Text('UPI')), ButtonSegment(value: 'bank', label: Text('Bank'))],
                selected: {mode}, onSelectionChanged: (s) => ss(() => mode = s.first)),
            const SizedBox(height: 10),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: ctx, initialDate: entryDate,
                  firstDate: DateTime.now().subtract(const Duration(days: 365)),
                  lastDate: DateTime.now(),
                );
                if (picked != null) ss(() => entryDate = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Business Date',
                    prefixIcon: Icon(Icons.calendar_today_outlined, size: 18)),
                child: Text(DateFormat('d MMM yyyy').format(entryDate)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Reference / Notes (optional)')),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason for correction (required)',
                hintText: 'e.g. Wrong amount entered',
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim());
                if (amt == null || amt <= 0) { showError(ctx, 'Enter a valid amount'); return; }
                if (reasonCtrl.text.trim().isEmpty) { showError(ctx, 'Please enter a reason'); return; }
                Navigator.of(ctx, rootNavigator: true).pop();
                try {
                  await _c.rpc('edit_collection', params: {
                    'p_entry_id': entry['id'],
                    'p_new_amount': amt,
                    'p_new_entry_date': DateFormat('yyyy-MM-dd').format(entryDate),
                    'p_new_payment_mode': mode,
                    'p_new_description': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                    'p_edited_by': uid,
                    'p_reason': reasonCtrl.text.trim(),
                  });
                  if (mounted) { showSuccess(context, 'Collection updated ✓'); _load(); }
                } catch (e) {
                  if (mounted) showError(context, e.toString().replaceAll('Exception: ', ''));
                }
              },
              child: const Text('Save Correction'),
            ),
          ]),
        )),
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final range = await showDateRangePicker(context: context,
        firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now(),
        initialDateRange: _fromDate != null && _toDate != null ? DateTimeRange(start: _fromDate!, end: _toDate!) : null);
    if (range != null) { if (mounted) setState(() { _fromDate = range.start; _toDate = range.end; }); _load(); }
  }

  Widget _buildScaffold(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingList());
    return Scaffold(
      backgroundColor: kBgPage,
      appBar: AppBar(
        backgroundColor: kSurface,
        title: Text(_retailer?['shop_name'] as String? ?? 'Ledger'),
        actions: [
          IconButton(icon: const Icon(Icons.date_range_outlined), onPressed: _pickDateRange, tooltip: 'Filter by date'),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: Column(children: [

        // Summary header — navy gradient
        Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [kNavy, kNavyMid],
                begin: Alignment.topLeft, end: Alignment.bottomRight,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(children: [
              LayoutBuilder(builder: (_, box) {
                final balance = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('OUTSTANDING', style: TextStyle(fontSize: 10, color: Color(0xFFB4C6F4),
                      fontWeight: FontWeight.w800, letterSpacing: 0.6)),
                  const SizedBox(height: 4),
                  Text(Fmt.amount(_outstanding), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900,
                      color: _outstanding > 0 ? kGoldLight : const Color(0xFF86EFAC))),
                ]);
                final expenseBtn = OutlinedButton.icon(
                    onPressed: _recordExpense,
                    icon: const Icon(Icons.receipt_long_outlined, size: 16),
                    label: const Text('Expense'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kGoldLight,
                      side: const BorderSide(color: kGold),
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusChip)),
                    ));
                final collectBtn = ElevatedButton.icon(
                    onPressed: _recordPayment,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Collect'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kGold,
                      foregroundColor: kNavy,
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusChip)),
                    ));
                // Phone: the two buttons go under the balance so it isn't squeezed.
                if (box.maxWidth < 480) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    balance,
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: expenseBtn),
                      const SizedBox(width: 10),
                      Expanded(child: collectBtn),
                    ]),
                  ]);
                }
                return Row(children: [
                  Expanded(child: balance),
                  expenseBtn,
                  const SizedBox(width: 10),
                  collectBtn,
                ]);
              }),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: _statBox('Total Billed', Fmt.amount(_totalDebit), Colors.red)),
                const SizedBox(width: 10),
                Expanded(child: _statBox('Total Received', Fmt.amount(_totalCredit), Colors.green)),
              ]),
              if (_fromDate != null) ...[const SizedBox(height: 12),
                Container(padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(kRadiusInner)),
                    child: Row(children: [
                      const Icon(Icons.date_range, size: 14, color: Color(0xFFB4C6F4)),
                      const SizedBox(width: 6),
                      Text('${DateFormat('d MMM').format(_fromDate!)} – ${DateFormat('d MMM y').format(_toDate!)}', style: const TextStyle(fontSize: 11, color: Color(0xFFB4C6F4), fontWeight: FontWeight.w600)),
                      const Spacer(),
                      GestureDetector(onTap: () { if (mounted) setState(() { _fromDate = null; _toDate = null; }); _load(); },
                          child: const Icon(Icons.close, size: 14, color: Color(0xFFB4C6F4))),
                    ])),
              ],
            ])),

        // Filter tabs
        Container(
            color: Colors.white, padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SegmentedButton<String>(
                segments: const [ButtonSegment(value:'all',label:Text('All')), ButtonSegment(value:'debit',label:Text('Purchases')), ButtonSegment(value:'credit',label:Text('Payments'))],
                selected: {_filter}, onSelectionChanged: (s) { if (mounted) setState(() => _filter = s.first); _load(); })),
        const Divider(height: 1),

        // Transactions list
        Expanded(child: _entries.isEmpty
            ? const EmptyState(icon: Icons.receipt_long_outlined, message: 'No transactions', sub: 'Transactions appear here after orders and payments')
            : ListView.separated(
            padding: const EdgeInsets.all(16), itemCount: _entries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final e = _entries[i];
              final isDebit = e['entry_type'] == 'debit';
              final amt  = (e['amount'] as num).toDouble();
              final date = DateTime.tryParse(e['entry_date'] as String? ?? '') ?? DateTime.now();
              // Only a genuine, not-yet-reversed collection can be
              // edited/removed — never a purchase/debit line, and never
              // something already corrected once (prevents double
              // reversal at the UI level too, on top of the RPC guard).
              final canEditDelete = !isDebit
                  && e['source_type'] == 'payment'
                  && !_reversedIds.contains(e['id']);
              return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kBorder)),
                  child: Row(children: [
                    Container(width: 38, height: 38,
                        decoration: BoxDecoration(color: (isDebit ? Colors.red : Colors.green).withValues(alpha: 0.1), shape: BoxShape.circle),
                        child: Icon(isDebit ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                            size: 18, color: isDebit ? Colors.red : Colors.green)),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e['description'] as String? ?? (isDebit ? 'Purchase' : 'Payment'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Row(children: [
                        Text(DateFormat('d MMM y').format(date), style: const TextStyle(fontSize: 10, color: kTextHint)),
                        if (e['payment_mode'] != null) ...[
                          const Text(' · ', style: TextStyle(fontSize: 10, color: kTextHint)),
                          Text(e['source_type'] == 'customer_expense'
                              ? 'EXPENSE' : (e['payment_mode'] as String).toUpperCase(), style: const TextStyle(fontSize: 10, color: kTextHint)),
                        ],
                      ]),
                      // Cash Collection Doc No / Man. Doc No
                      if (e['doc_no'] != null || e['manual_doc_no'] != null)
                        Text(
                            [
                              if (e['doc_no'] != null) e['doc_no'] as String,
                              if (e['manual_doc_no'] != null) 'Man: ${e['manual_doc_no']}',
                            ].join(' · '),
                            style: const TextStyle(fontSize: 10, color: kNavy, fontWeight: FontWeight.w600)),
                    ])),
                    Text('${isDebit ? '+' : '−'}${Fmt.amount(amt)}',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: isDebit ? Colors.red : Colors.green)),
                    if (canEditDelete) ...[
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 16, color: kTextHint),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _openEditCollection(e),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _confirmAndReverseCollection(e),
                      ),
                    ],
                  ]));
            })),
      ]),
    );
  }

  Widget _statBox(String l, String v, Color c) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(kRadiusInner)),
      child: Column(children: [
        Text(v, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white)),
        Text(l, style: const TextStyle(fontSize: 10, color: Color(0xFFB4C6F4), fontWeight: FontWeight.w700)),
      ]));
  @override
  Widget build(BuildContext context) => ResponsiveLayout(
    mobile:  (_) => _buildScaffold(context),
    desktop: (_) => _buildScaffold(context),
  );
}

// ── Customer expense sheet ───────────────────────────────────────────────────
class _CustomerExpenseSheet extends StatefulWidget {
  const _CustomerExpenseSheet({
    required this.retailerId, required this.shopName, required this.outstanding,
  });
  final String retailerId, shopName;
  final double outstanding;
  @override State<_CustomerExpenseSheet> createState() => _CustomerExpenseSheetState();
}

class _CustomerExpenseSheetState extends State<_CustomerExpenseSheet> {
  final _reason = TextEditingController();
  final _amount = TextEditingController();
  String? _reasonError, _amountError;
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    _amount.dispose();
    super.dispose();
  }

  double get _amt => double.tryParse(_amount.text.trim()) ?? 0;

  Future<void> _save() async {
    final reason = _reason.text.trim();
    setState(() {
      _reasonError = reason.isEmpty ? 'Please enter a reason' : null;
      _amountError = _amt <= 0 ? 'Enter a valid amount' : null;
    });
    if (_reasonError != null || _amountError != null) return;
    setState(() => _saving = true);
    try {
      await Supabase.instance.client.rpc('record_customer_expense', params: {
        'p_retailer_id': widget.retailerId,
        'p_amount': _amt,
        'p_reason': reason,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(context, e is PostgrestException ? e.message : e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
    child: SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Add Expense — ${widget.shopName}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
            _amt > 0
                ? 'Outstanding: ${Fmt.amount(widget.outstanding)}  →  ${Fmt.amount(widget.outstanding + _amt)}'
                : 'Outstanding: ${Fmt.amount(widget.outstanding)}',
            style: const TextStyle(fontSize: 12, color: Colors.orange, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        TextField(
          controller: _reason,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: 'Reason *',
              hintText: 'e.g. Transport, loading charge', errorText: _reasonError),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _amount,
          inputFormatters: moneyInputFormatters,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: 'Amount (₹) *', prefixText: '₹',
              helperText: 'Added to this customer\'s outstanding', errorText: _amountError),
        ),
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save Expense'),
        ),
      ]),
    ),
  );
}
