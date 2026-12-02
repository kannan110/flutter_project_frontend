import 'dart:math' show min;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:rooster_trader/features/trader_admin/reports/report_dataset.dart';
import 'package:rooster_trader/features/trader_admin/reports/report_table.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/providers/session_provider.dart';
import '../../../core/theme/app_theme.dart';
import 'customer_ledger_row_builder.dart';
import 'bulk_ledger_print_sheet.dart';
import 'report_pdf_generator.dart';
import '../../../shared/layouts/responsive_layout.dart';

// ─────────────────────────────────────────────────────────────────────────────
// REPORTS HUB  — designed for 40+ age traders
// Large text, high contrast, easy to read
// ─────────────────────────────────────────────────────────────────────────────

enum DatePreset { today, last7, last30, thisMonth, custom }

extension DatePresetX on DatePreset {
  String get label => switch (this) {
    DatePreset.today     => 'Today',
    DatePreset.last7     => 'Last 7',
    DatePreset.last30    => 'Last 30',
    DatePreset.thisMonth => 'This Month',
    DatePreset.custom    => 'Custom',
  };
  (DateTime, DateTime) get range {
    final now = DateTime.now();
    return switch (this) {
      DatePreset.today     => (now, now),
      DatePreset.last7     => (now.subtract(const Duration(days: 6)), now),
      DatePreset.last30    => (now.subtract(const Duration(days: 29)), now),
      DatePreset.thisMonth => (DateTime(now.year, now.month, 1), now),
      DatePreset.custom    => (now.subtract(const Duration(days: 6)), now),
    };
  }
}

class _Rep {
  final String key, label;
  final IconData icon;
  final Color color;
  const _Rep(this.key, this.label, this.icon, this.color);
}

// One brand system: 4 category colors, matching ReportCategoryX.color in
// report_inventory.dart exactly (kept as literal consts here since Dart
// cannot const-evaluate an extension getter call inside a `const` list —
// report_inventory.dart remains the single source of truth for the actual
// color values; these must stay in sync with it if it ever changes).
const _cBusiness   = Color(0xFF1565C0);
const _cOperations = Color(0xFFE65100);
const _cSales       = Color(0xFF2E7D32);
const _cFinancial   = Color(0xFF4527A0);
const _cLedger      = Color(0xFF00695C); // matches ReportCategory.ledger in report_inventory.dart
const _cStockPoint  = Color(0xFF8D6E00); // matches ReportCategory.stockPoint in report_inventory.dart

const _kR = [
  _Rep('daily_summary',        'Daily Summary',      Icons.today_outlined,             _cBusiness),
  _Rep('stock_reconciliation', 'Stock Recon.',        Icons.inventory_2_outlined,       _cOperations),
  _Rep('shrinkage',            'Shrinkage',           Icons.compress_outlined,          _cOperations),
  _Rep('mortality',            'Mortality',           Icons.health_and_safety_outlined, _cOperations),
  _Rep('delivery_history',     'Deliveries',          Icons.local_shipping_outlined,    _cOperations),
  _Rep('agent_performance',    'Agent Report',        Icons.person_outlined,            _cOperations),
  _Rep('shift_audit',          'Shift Audit',         Icons.assignment_outlined,        _cOperations),
  _Rep('expense',              'Expenses',            Icons.receipt_long_outlined,      _cBusiness),
  _Rep('collection',           'Collection',          Icons.payments_outlined,          _cBusiness),
  _Rep('retailer_purchase',    'Retailer Purchase',   Icons.store_outlined,             _cSales),
  _Rep('profitability',        'Profitability',       Icons.trending_up_outlined,       _cBusiness),
  // ── Phase 5: Pricing Analytics ──────────────────────────────────────────
  _Rep('product_sales',        'Product Sales',       Icons.egg_alt_outlined,           _cSales),
  _Rep('zone_sales',           'Zone Sales',          Icons.map_outlined,               _cSales),
  _Rep('discount_leakage',     'Discount Leakage',    Icons.remove_circle_outline,      _cSales),
  _Rep('rate_source_breakdown','Pricing Source',       Icons.auto_fix_high_outlined,     _cSales),
  _Rep('profitability_enhanced','Profit (Full)',      Icons.analytics_outlined,         _cFinancial),
  // ── Phase 4/UI: Profitability Breakdown (by product/variant/retailer/zone/agent/batch) ──
  // Renamed "Profit Breakdown" (plain language) per the zero-learning-curve
  // spec. Uses proportional per-line cost allocation, a different (and
  // valid, for drill-down purposes) methodology than the get_pnl_statement
  // official full-batch-cost model — the P&L Statement remains the source
  // for the official Profit figure. No data/RPC change — label + banner only.
  _Rep('profitability_breakdown','Profit Breakdown',    Icons.pie_chart_outline,         _cFinancial),
  // ── Ledger (new) ────────────────────────────────────────────────────────
  _Rep('customer_ledger',       'Customer Ledger',      Icons.receipt_long_outlined,     _cLedger),
  // ── Daily Report (new) — one customer, one row per day ──────────────────
  _Rep('daily_report',          'Daily Report',         Icons.event_note_outlined,       _cLedger),
  // ── Weekly Report (new) — one customer, one row per 7-day block ─────────
  _Rep('weekly_report',         'Weekly Report',        Icons.date_range_outlined,       _cLedger),
  // ── Monthly Report (new) — one customer, one row per calendar month ───────
  _Rep('monthly_report',        'Monthly Report',       Icons.calendar_month_outlined,   _cLedger),
  // ── Stock Point (new — Stock Point Management Phase 2) ──────────────────
  _Rep('daily_closing_report',  'Daily Closing',        Icons.today_outlined,             _cStockPoint),
  _Rep('inventory_history',     'Inventory History',    Icons.history_outlined,           _cStockPoint),
  _Rep('return_stock_ledger',   'Return Stock Ledger',  Icons.assignment_return_outlined, _cStockPoint),
  _Rep('vehicle_report',        'Vehicle Report',       Icons.local_shipping_outlined,    _cStockPoint),
  _Rep('inventory_ledger',      'Inventory Ledger',     Icons.menu_book_outlined,         _cStockPoint),
  _Rep('loss_analysis',         'Loss Analysis',        Icons.trending_down_outlined,     _cStockPoint),
];

// ─────────────────────────────────────────────────────────────────────────────
class ReportsHubScreen extends ConsumerStatefulWidget {
  const ReportsHubScreen({super.key, this.initialReportKey, this.showChipPicker = true, this.initialProductId});

  /// Optional deep-link target — set when opening a specific report from
  /// the Reports screen category list. Defaults to null (opens on the
  /// first report), preserving the screen original behavior.
  final String? initialReportKey;

  /// When false, hides the top report-chip picker — used for the new
  /// "focused single report" flow (Reports screen → pick report → this
  /// screen shows ONLY that report, no chip row, no category nav). When
  /// true (default), behaves exactly as before — this is what "All Reports"
  /// still uses, unchanged.
  final bool showChipPicker;

  /// ★ Inventory Dashboard product selector — pre-filters the Inventory
  /// Ledger's existing Product dropdown when deep-linking from a specific
  /// product's dashboard, so Quick Actions stay product-specific. Defaults
  /// to null (no filter), preserving every existing call site unchanged.
  final String? initialProductId;

  @override ConsumerState<ReportsHubScreen> createState() => _RHS();
}

class _RHS extends ConsumerState<ReportsHubScreen> {
  final _c = Supabase.instance.client;
  late _Rep  _sel = widget.initialReportKey == null
      ? _kR.first
      : _kR.firstWhere((r) => r.key == widget.initialReportKey, orElse: () => _kR.first);
  DatePreset _preset = DatePreset.last7;
  // P3: shared Card/Table toggle state for the 7 reports that predate the
  // ReportDataSet architecture and render bespoke widgets (progress bars,
  // per-shift cards) rather than calling _tbl(). Only one report is visible
  // at a time, so one shared field is enough — reset to Card (the existing,
  // richer visualization) whenever the trader switches reports.
  ReportViewMode _bespokeMode = ReportViewMode.card;
  DateTime   _from   = DateTime.now().subtract(const Duration(days: 6));
  DateTime   _to     = DateTime.now();
  bool       _loading = false;
  Map<String,dynamic>? _data;
  String?    _error;
  String?    _agentId;
  String?    _retailerId;
  // Customer Ledger — Supervisor Filter Enhancement. Deliberately SEPARATE
  // state from _agentId/_retailers above (which stay exactly as they were
  // for every other report) — customer_ledger gets its own Supervisor
  // filter instead of Agent, everything else is untouched.
  String?    _supervisorId;
  List<Map<String,dynamic>> _supervisors = [];
  // Expense Report — Expense Type filter (All/trip/trader/fixed).
  String?    _expenseType;
  // Customer Ledger — Item filter (e.g. "Broiler"); null = all items.
  // Client-side only: narrows the loaded ledger, no reload.
  String?    _ledgerItem;

  /// Items sold/returned in the loaded Customer Ledger.
  List<String> get _ledgerItems => _sel.key == 'customer_ledger' && _data != null
      ? CustomerLedgerRowBuilder.items(_data!)
      : const [];

  /// The loaded Customer Ledger with the Item filter applied — passed to the
  /// screen table, PDF, Share and the Full/Half prints, so all of them match.
  Map<String, dynamic>? get _ledgerData {
    final d = _data;
    final item = _ledgerItem;
    if (d == null || item == null || !_ledgerItems.contains(item)) return d;
    return {...d, 'item_filter': item};
  }
  // Inline, expandable filters replace the old modal bottom sheet — per the
  // zero-learning-curve spec ("avoid unnecessary dialogs"). Collapsed by
  // default; expanding shows Agent/Retailer directly, applying on change.
  bool       _filtersExpanded = false;
  // See _buildReport() / _tbl(): disambiguates ReportTableBlock keys when a
  // single report calls _tbl() more than once (fixes a real duplicate-key
  // crash — Retailer Purchase and similar reports render 2 tables per build,
  // and both previously got the identical key report+dateRange).
  int        _tblCallIndex = 0;
  String     _profitDimension = 'product'; // Phase 4 UI: product|variant|retailer|zone|agent|batch
  List<Map<String,dynamic>> _agents    = [];
  List<Map<String,dynamic>> _retailers = [];
  // ★ Inventory Ledger filters (Product / Movement Type / Valuation Source).
  // Product & Movement Type are round-tripped to the RPC (server-side,
  // reusing its existing p_product_id/p_movement_type params). Valuation
  // Source is filtered client-side on the already-fetched rows — it's a
  // small derived enum, not worth a further RPC signature change.
  List<Map<String,dynamic>> _ledgerProducts = [];
  String? _ledgerProductId;
  String? _ledgerMovementType;
  String? _ledgerValuationSource;
  String _ledgerSearch = '';
    // Retailer Purchase sales-sheet: DC-loaded kg (Purchased KGS) for the current
  // dates + agent, from the shrinkage report. null = not available.
  double? _rpPurchasedKg;
  // Collection report: payment mode(s) per party for the selected dates,
  // keyed by retailer id AND shop name. Frontend-only lookup.
  Map<String, String> _collModes = const {};
  double? _rpLossPct;
  // Retailer Purchase bird type filter (null = all) and the bird-type-wise
  // rows from get_retailer_purchase_bird_types for the current filters.
  String? _rpBirdTypeId;
  List<Map<String, dynamic>> _rpBirdTypes = const [];
  List<Map<String, dynamic>> _rpByType = const [];
  // One row per shop and bird type, for the printed sheet.
  List<Map<String, dynamic>> _rpShopTypes = const [];

  static const _kLedgerMovementTypes = [
    'returned_in','shift_close_return','transferred_out','theft',
    'mortality_house','weight_loss','physical_count_increase',
    'physical_count_decrease','manual_adjustment_increase','manual_adjustment_decrease',
  ];
  static const _kValuationSources = [
    'Traced Purchase Cost','Existing Average Cost','MWAC','Pending Cost','Not Valued',
  ];

  @override
  void initState() { super.initState(); _ledgerProductId = widget.initialProductId; _loadFilters(); _load(); }

  Future<void> _loadFilters() async {
    final tid = ref.read(appUserProvider).valueOrNull?.traderId;
    if (tid == null) return;
    final ag = await _c.from('delivery_agents')
        .select('id,name').eq('trader_id',tid).eq('is_active',true).order('name');
    // Bulk Customer Ledger Print audit: this used to be .limit(50), which
    // silently truncated both the single-retailer dropdown AND would have
    // silently truncated "Print All" for any trader with 50+ retailers.
    // Raised to a safe high bound (no realistic single trader's retailer
    // count approaches this) rather than left unbounded, since PostgREST's
    // own default row cap shouldn't be relied upon implicitly.
    // supervisor_id added for the Customer Ledger Supervisor Filter
    // Enhancement — every other report/screen that reads _retailers still
    // only ever looks at 'id'/'shop_name', so this is purely additive.
    final rt = await _c.from('retailers')
        .select('id,shop_name,supervisor_id').eq('trader_id',tid).eq('is_active',true)
        .order('shop_name').limit(5000);
    final pr = await _c.from('master_products')
        .select('id,name').eq('is_active', true).order('name');
    final sv = await _c.from('supervisor_profiles')
        .select('id,name').eq('trader_id',tid).eq('is_active',true).order('name');
    if (mounted) {
      setState(() {
      _agents    = List<Map<String,dynamic>>.from(ag as List? ?? []);
      _retailers = List<Map<String,dynamic>>.from(rt as List? ?? []);
      _ledgerProducts = List<Map<String,dynamic>>.from(pr as List? ?? []);
      _supervisors = List<Map<String,dynamic>>.from(sv as List? ?? []);
    });
    }
  }

  /// Customer Ledger's retailer scope — every active retailer, narrowed to
  /// just the selected Supervisor's assigned retailers when one is picked.
  /// Reuses retailers.supervisor_id directly; no new mapping table. Every
  /// OTHER report keeps reading _retailers unfiltered, unaffected.
  List<Map<String,dynamic>> get _customerLedgerRetailers => _supervisorId == null
      ? _retailers
      : _retailers.where((r) => r['supervisor_id'] == _supervisorId).toList();

  Future<void> _load() async {
    final tid = ref.read(appUserProvider).valueOrNull?.traderId;
    if (tid == null) return;

    final isCustomerLedger = _sel.key == 'customer_ledger';
    final isDailyReport = _sel.key == 'daily_report' || _sel.key == 'weekly_report' || _sel.key == 'monthly_report';
    // Customer Ledger and Daily Report are retailer-scoped
    // (get_retailer_statement), unlike every other report here (trader-wide
    // get_report_data). Without a retailer picked there is nothing to fetch —
    // skip the call rather than error, and let the screen render the
    // "pick a customer" prompt instead.
    if ((isCustomerLedger || isDailyReport) && _retailerId == null) {
      setState(() { _loading = false; _error = null; _data = null; });
      return;
    }

    setState(() { _loading=true; _error=null; _data=null; });
    final isPricingAnalytics = const {
      'product_sales', 'zone_sales', 'discount_leakage',
      'rate_source_breakdown', 'profitability_enhanced',
    }.contains(_sel.key);
    final isProfitBreakdown = _sel.key == 'profitability_breakdown';
    // ── Stock Point Management (Phase 2) ────────────────────────────────
    // Each of these six is its own standalone RPC rather than a new branch
    // inside get_report_data — same dispatch-by-key pattern already used
    // above for Customer Ledger / Profit Breakdown / Pricing Analytics,
    // chosen specifically to avoid hand-editing get_report_data's existing
    // 300+ line body. get_daily_closing_report_v1 takes a single date
    // (p_date) rather than a range — it uses _to as "the date", so picking
    // any preset or a custom single day both work with the existing date
    // bar unchanged.
    const stockPointRpcByKey = {
      'daily_closing_report':  'get_daily_closing_report_v1',
      'inventory_history':     'get_inventory_history_v1',
      'return_stock_ledger':   'get_return_stock_ledger_v1',
      'vehicle_report':        'get_vehicle_report_v1',
      'inventory_ledger':      'get_inventory_ledger_v1',
      'loss_analysis':         'get_loss_analysis_v1',
    };
    final stockPointRpc = stockPointRpcByKey[_sel.key];

    try {
      if (stockPointRpc != null) {
        final params = stockPointRpc == 'get_daily_closing_report_v1'
            ? <String,dynamic>{'p_trader_id': tid, 'p_date': DateFormat('yyyy-MM-dd').format(_to)}
            : <String,dynamic>{
          'p_trader_id': tid,
          'p_from_date': DateFormat('yyyy-MM-dd').format(_from),
          'p_to_date':   DateFormat('yyyy-MM-dd').format(_to),
          // Inventory Ledger supports Product/Movement Type filtering
          // server-side already — no picker UI wired for them yet in
          // this pass (see Phase report), so always unfiltered for now.
          if (_sel.key == 'inventory_ledger') ...{
            'p_product_id': _ledgerProductId,
            'p_movement_type': _ledgerMovementType,
          },
        };
        final res = await _c.rpc(stockPointRpc, params: params)
            .timeout(const Duration(seconds: 20));
        if (mounted) setState(() => _data = res as Map<String,dynamic>?);
        return;
      }
      if (isDailyReport) {
        // Daily Report — two EXISTING RPCs in parallel, no backend change:
        //  • get_retailer_statement → opening balance, sales, collections
        //  • get_report_data (retailer_purchase) → birds / kg per order
        final fmt = DateFormat('yyyy-MM-dd');
        final results = await Future.wait<dynamic>([
          _c.rpc('get_retailer_statement', params: {
            'p_retailer_id': _retailerId,
            'p_from_date':   fmt.format(_from),
            'p_to_date':     fmt.format(_to),
          }).timeout(const Duration(seconds: 20)),
          _c.rpc('get_report_data', params: {
            'p_trader_id':   tid,
            'p_from_date':   fmt.format(_from),
            'p_to_date':     fmt.format(_to),
            'p_report':      'retailer_purchase',
            'p_retailer_id': _retailerId,
          }).timeout(const Duration(seconds: 20)),
        ]);
        if (mounted) {
          setState(() => _data = {
            'report': _sel.key,
            'statement': (results[0] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{},
            'sales_lines': ((results[1] as Map?)?['daily'] as List?) ?? const [],
          });
        }
        return;
      }
      if (isCustomerLedger) {
        // Same RPC the Retailer Statement screen uses — no duplicated
        // balance/ledger logic. Supervisor Filter Enhancement: Agent is no
        // longer a Customer Ledger filter (removed in favor of Supervisor,
        // which narrows the RETAILER PICKER itself via _customerLedgerRetailers
        // rather than being passed into this RPC) — p_agent_id is simply
        // never sent for this report now. get_retailer_statement's
        // p_agent_id parameter itself is untouched and still used exactly
        // as before by every other caller (Retailer Statement screen, etc).
        final res = await _c.rpc('get_retailer_statement', params: {
          'p_retailer_id': _retailerId,
          'p_from_date':   DateFormat('yyyy-MM-dd').format(_from),
          'p_to_date':     DateFormat('yyyy-MM-dd').format(_to),
        }).timeout(const Duration(seconds: 20));
        if (mounted) setState(() => _data = (res as Map?)?.cast<String, dynamic>());
        return;
      }

      final p = <String,dynamic>{
        'p_trader_id': tid,
        'p_from_date': DateFormat('yyyy-MM-dd').format(_from),
        'p_to_date':   DateFormat('yyyy-MM-dd').format(_to),
      };
      String rpcName;
      if (isProfitBreakdown) {
        // Phase 3 backend RPC — single function covering all 6 dimensions.
        // No new accounting logic here; this just picks which dimension to ask for.
        rpcName = 'get_profitability_breakdown';
        p['p_dimension'] = _profitDimension;
        if (_agentId != null)    p['p_agent_id']    = _agentId;
        if (_retailerId != null) p['p_retailer_id'] = _retailerId;
      } else if (isPricingAnalytics) {
        rpcName = 'get_pricing_analytics';
        p['p_report'] = _sel.key;
      } else {
        rpcName = 'get_report_data';
        p['p_report'] = _sel.key;
        if (_agentId != null)    p['p_agent_id']    = _agentId;
        if (_retailerId != null) p['p_retailer_id'] = _retailerId;
      }
      final res = await _c.rpc(rpcName, params: p)
          .timeout(const Duration(seconds: 20));
      final isRp = _sel.key == 'retailer_purchase';
      final birds = isRp ? await _fetchBirdTypes(tid) : null;
      final purchased = isRp ? await _fetchPurchasedKg(tid) : null;
      // Wt Loss %: shifts are picked by DC date (the same dates as Purchased
      // KGS). All = the Shrinkage loss figures for those shifts; a picked
      // bird type = that type's own loss. If the bird-type function isn't
      // available, All falls back to the Shrinkage report's own loss %.
      final lossPct = !isRp
          ? null
          : _rpBirdTypeId != null
              ? ((birds?['loss'] as Map?)?['loss_pct'] as num?)?.toDouble()
              : birds != null
                  ? ((birds['all_loss'] as Map?)?['loss_pct'] as num?)?.toDouble()
                  : await _fetchShrinkageLossPct(tid);
      var data = res as Map<String, dynamic>?;
      if (birds != null && _rpBirdTypeId != null && data != null) {
        // Bird type picked: the tables come from the bird-type function
        // (collected / outstanding can't be split by bird type).
        data = {
          ...data,
          'summary': birds['summary'],
          'retailers': birds['retailers'],
          'daily': birds['daily'],
          'bird_filtered': true,
        };
      }
      final collModes = _sel.key == 'collection'
          ? await _fetchCollectionModes(tid, data)
          : const <String, String>{};
      if (mounted) {
        setState(() {
          _data = data;
          _rpPurchasedKg = purchased;
          if (isRp) {
            _rpBirdTypes = List<Map<String, dynamic>>.from(birds?['bird_types'] as List? ?? const []);
            _rpByType = List<Map<String, dynamic>>.from(birds?['by_type'] as List? ?? const []);
            _rpShopTypes = List<Map<String, dynamic>>.from(birds?['shop_types'] as List? ?? const []);
          }
          _rpLossPct = lossPct;
          _collModes = collModes;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceAll('Exception:','').trim());
    } finally {
      if (mounted) setState(() => _loading=false);
    }
  }

  // ─── BUILD ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
        backgroundColor: kBgPage,
        appBar: AppBar(
            backgroundColor: kSurface, elevation: 0,
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.showChipPicker ? 'Reports' : _sel.label,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              Text('${DateFormat("d MMM").format(_from)} – ${DateFormat("d MMM yyyy").format(_to)}',
                  style: const TextStyle(fontSize: 12, color: kTextSub)),
            ]),
            actions: [
              IconButton(
                  icon: Icon(_filtersExpanded ? Icons.tune : Icons.tune_outlined, size: 22,
                      color: _filtersExpanded ? kNavy : null),
                  onPressed: () => setState(() => _filtersExpanded = !_filtersExpanded),
                  tooltip: 'Filters'),
              IconButton(icon: const Icon(Icons.picture_as_pdf_outlined, size: 22), onPressed: _exportPdf,
                  tooltip: 'Export PDF'),
              IconButton(icon: const Icon(Icons.share_outlined, size: 22), onPressed: _shareReport,
                  tooltip: 'Share'),
            ]),
        body: Column(children: [
          if (widget.showChipPicker) _buildReportGrid(),
          _buildDateBar(),
          // Customer Ledger's Retailer dropdown is mandatory (this report
          // is retailer-scoped), so its filters are always visible for
          // this report regardless of the collapsed/expanded toggle state
          // — same inline filter row every other report already has.
          // Daily Report is retailer-scoped too, so same rule.
          if (_filtersExpanded || _sel.key == 'customer_ledger' || _sel.key == 'daily_report' || _sel.key == 'weekly_report' || _sel.key == 'monthly_report' || _sel.key == 'inventory_ledger') _buildInlineFilters(),
          if (_sel.key == 'profitability_breakdown') _buildDimensionBar(),
          Expanded(child: _loading ? const LoadingList()
              : _error != null ? _buildError()
              : ((_sel.key == 'customer_ledger' || _sel.key == 'daily_report' || _sel.key == 'weekly_report' || _sel.key == 'monthly_report') && _retailerId == null)
              ? const EmptyState(
              icon: Icons.storefront_outlined,
              message: 'Pick a customer to view their ledger',
              sub: 'Use the Retailer filter above.')
              : _data == null  ? const EmptyState(icon: Icons.bar_chart_outlined, message: 'Loading...')
              : _buildReport()),
        ]));

    return ResponsiveLayout(mobile: (_) => scaffold, desktop: (_) => scaffold);
  }

  // ─── REPORT GRID (2 rows, wraps properly — no overflow) ──────────────────
  Widget _buildReportGrid() => Container(
      color: kSurface,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Wrap(
          spacing: 6, runSpacing: 6,
          children: _kR.map((r) {
            final sel = r.key == _sel.key;
            return GestureDetector(
                onTap: () { setState(() { _sel=r; _data=null; _bespokeMode=ReportViewMode.card; }); _load(); },
                child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                        color: sel ? r.color : r.color.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: sel ? r.color : r.color.withValues(alpha: 0.3))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(r.icon, size: 14, color: sel ? Colors.white : r.color),
                      const SizedBox(width: 5),
                      Text(r.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                          color: sel ? Colors.white : r.color)),
                    ])));
          }).toList()));

  // ─── DATE BAR ─────────────────────────────────────────────────────────────
  Widget _buildDateBar() => Container(
      color: kSurface,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Row(children: [
        Expanded(child: Row(children: DatePreset.values.where((p)=>p!=DatePreset.custom).map((p) =>
            Padding(padding: const EdgeInsets.only(right: 5),
                child: GestureDetector(
                    onTap: () {
                      final (f,t)=p.range;
                      setState(() { _preset=p; _from=f; _to=t; });
                      _load();
                    },
                    child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                            color: _preset==p ? kNavy : kBgGrey,
                            borderRadius: BorderRadius.circular(kRadiusChip)),
                        child: Text(p.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                            color: _preset==p ? Colors.white : kTextSub)))))).toList())),
        GestureDetector(
            onTap: _pickCustomRange,
            child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                    color: _preset==DatePreset.custom ? kNavy : kBgGrey,
                    borderRadius: BorderRadius.circular(kRadiusChip)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.date_range_outlined, size: 12,
                      color: _preset==DatePreset.custom ? Colors.white : kTextSub),
                  const SizedBox(width: 4),
                  Text('Custom', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                      color: _preset==DatePreset.custom ? Colors.white : kTextSub)),
                ]))),
      ]));

  // ─── DIMENSION BAR (Profitability Breakdown only) ──────────────────────────
  static const _kDims = [
    ('product',  'Product',  Icons.egg_alt_outlined),
    ('variant',  'Variant',  Icons.category_outlined),
    ('retailer', 'Retailer', Icons.storefront_outlined),
    ('zone',     'Zone',     Icons.map_outlined),
    ('agent',    'Agent',    Icons.person_outlined),
    ('batch',    'Batch',    Icons.inventory_2_outlined),
  ];

  Widget _buildDimensionBar() => Container(
      color: kSurface,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Wrap(
          spacing: 6, runSpacing: 6,
          children: _kDims.map((d) {
            final (key, lbl, icon) = d;
            final sel = _profitDimension == key;
            return GestureDetector(
                onTap: () { setState(() => _profitDimension = key); _load(); },
                child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                        color: sel ? const Color(0xFF004D40) : const Color(0xFF004D40).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: sel ? const Color(0xFF004D40) : const Color(0xFF004D40).withValues(alpha: 0.3))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 13, color: sel ? Colors.white : const Color(0xFF004D40)),
                      const SizedBox(width: 4),
                      Text(lbl, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                          color: sel ? Colors.white : const Color(0xFF004D40))),
                    ])));
          }).toList()));

  // ─── ERROR ────────────────────────────────────────────────────────────────
  Widget _buildError() => Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: kErrorBg, borderRadius: BorderRadius.circular(kRadiusCard)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 40),
            const SizedBox(height: 12),
            Text(_error ?? 'Error loading report', textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.red)),
            const SizedBox(height: 16),
            ElevatedButton.icon(onPressed: _load,
                icon: const Icon(Icons.refresh), label: const Text('Retry')),
          ]))));

  // ─── REPORT ROUTER ────────────────────────────────────────────────────────
  Widget _buildReport() {
    // Reset once per build pass — _tbl() uses this to make each
    // the ReportTableBlock key unique even when a single report (e.g.
    // Retailer Purchase, which calls _tbl() twice) renders more than one
    // table with the same report key and date range.
    _tblCallIndex = 0;
    return switch (_data?['report'] as String? ?? _sel.key) {
      'daily_summary'        => _rDailySummary(),
      'stock_reconciliation' => _rStockRecon(),
      'shrinkage'            => _rShrinkage(),
      'mortality'            => _rMortality(),
      'delivery_history'     => _rDeliveryHistory(),
      'agent_performance'    => _rAgentPerformance(),
      'shift_audit'          => _rShiftAudit(),
      'expense'              => _rExpense(),
      'collection'           => _rCollection(),
      'retailer_purchase'    => _rRetailerPurchase(),
      'profitability'        => _rProfitability(),
    // Phase 5: Pricing Analytics
      'product_sales'        => _rProductSales(),
      'zone_sales'           => _rZoneSales(),
      'discount_leakage'     => _rDiscountLeakage(),
      'rate_source_breakdown'=> _rRateSource(),
      'profitability_enhanced'=> _rProfitabilityEnhanced(),
      'profitability_breakdown'=> _rProfitabilityBreakdown(),
      'customer_ledger'       => _rCustomerLedger(),
      'daily_report'          => _rDailyReport(),
      'weekly_report'         => _rWeeklyReport(),
      'monthly_report'        => _rWeeklyReport(),
    // ── Stock Point (new — Stock Point Management Phase 2) ──────────────
      'daily_closing_report'   => _rDailyClosingReport(),
      'inventory_history'      => _rInventoryHistory(),
      'return_stock_ledger'    => _rReturnStockLedger(),
      'vehicle_report'         => _rVehicleReport(),
      'inventory_ledger'       => _rInventoryLedger(),
      'loss_analysis'          => _rLossAnalysis(),
      _                      => const EmptyState(icon: Icons.bar_chart_outlined, message: 'No data'),
    };
  }

  // ─────────────────────────────────────────────────────────────────────────
  // VALUATION SOURCE BADGE — shared by every Stock Point report below.
  // 'Pending Cost' always renders in the warning color so it reads as
  // provisional at a glance, never blending in as just another value.
  // ─────────────────────────────────────────────────────────────────────────
  // (Valuation Source is now shown as a plain table column via _tbl() across
  // every Stock Point report, rather than a badge widget — the badge helper
  // that used to back the custom card layouts was removed as dead code once
  // all four reports were converted to the shared _tbl() pipeline.)

  // ═══════════════════════════════════════════════════════════════════════════
  // STOCK POINT: DAILY CLOSING REPORT
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rDailyClosingReport() {
    final s = _s(); final rows = _rows('rows');
    return _scroll([
      _banner('Closing Stock is read directly from the Stock Point ledger — never a separately hand-calculated total.', _cStockPoint),
      _kpiGrid([
        _kpi('Closing Stock', '${_d(s,"total_closing_kg").toStringAsFixed(0)} kg', _cStockPoint, Icons.inventory_2_outlined, primary: true),
        _kpi('Inventory Value', Fmt.amount(_d(s,'total_inventory_value')), Colors.indigo, Icons.currency_rupee, primary: true),
        _kpi('Market Value', Fmt.amount(_d(s,'total_market_value')), Colors.teal, Icons.storefront_outlined, primary: true),
        _kpi('Inventory Loss', Fmt.amount(_d(s,'total_inventory_loss')), Colors.red, Icons.trending_down_outlined, primary: true),
      ]),
      if (_i(s,'pending_cost_product_count') > 0)
        _banner('${_i(s,"pending_cost_product_count")} product(s) have no confirmed cost yet — shown as Pending Cost below, never valued at ₹0.', Colors.orange),
      _sec('PER-PRODUCT BREAKDOWN'),
      _tbl(
        ['Product','Opening kg','Loaded kg','Return kg','Mortality kg','Shrinkage kg','Closing kg',
          'Avg Cost','Inventory Value','Market Value','Potential Gain','Valuation Source','Day Closed','Stock Verified'],
        rows.map((r) => [
          _str(r,'product_name'),
          _d(r,'opening_kg').toStringAsFixed(1), _d(r,'loaded_kg').toStringAsFixed(1),
          _d(r,'return_kg').toStringAsFixed(1), _d(r,'mortality_kg').toStringAsFixed(1),
          _d(r,'shrinkage_kg').toStringAsFixed(1), _d(r,'closing_kg').toStringAsFixed(1),
          r['mwac_per_kg'] == null ? '—' : '₹${_d(r,"mwac_per_kg").toStringAsFixed(2)}',
          r['inventory_value'] == null ? '—' : Fmt.amount(_d(r,'inventory_value')),
          r['market_value'] == null ? '—' : Fmt.amount(_d(r,'market_value')),
          r['potential_gain'] == null ? '—' : Fmt.amount(_d(r,'potential_gain')),
          _str(r,'valuation_source'),
          r['day_closed'] == true ? 'Yes' : 'No',
          r['stock_verified'] == true ? 'Yes' : 'No',
        ]).toList(),
        hi: [8, 9], cardPrimary: [6, 8, 9],
        // ★ Print readability fix — same 14-column disaster risk as
        // Inventory Ledger, same fix (landscape + content-aware weights).
        landscape: true,
        columnFlex: const [1.2, 0.8, 0.8, 0.8, 0.8, 0.8, 0.8, 0.9, 1.1, 1.1, 1.0, 1.3, 0.7, 0.8],
        summary: [
          ReportSummaryItem('Total Loaded', '${_d(s,"total_loaded_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Return', '${_d(s,"total_return_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Mortality', '${_d(s,"total_mortality_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Shrinkage', '${_d(s,"total_shrinkage_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Theft', '${_d(s,"total_theft_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Closing Stock', '${_d(s,"total_closing_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Inventory Value', Fmt.amount(_d(s,'total_inventory_value'))),
          ReportSummaryItem('Market Value', Fmt.amount(_d(s,'total_market_value'))),
          ReportSummaryItem('Inventory Loss', Fmt.amount(_d(s,'total_inventory_loss'))),
          ReportSummaryItem('Market Loss', Fmt.amount(_d(s,'total_market_loss'))),
        ],
      ),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STOCK POINT: INVENTORY HISTORY
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rInventoryHistory() {
    final s = _s(); final rows = _rows('daily');
    return _scroll([
      _kpiGrid([
        _kpi('Opening', '${_d(s,"opening_stock_kg").toStringAsFixed(0)} kg', Colors.grey.shade700, Icons.login_outlined, primary: true),
        _kpi('Closing',  '${_d(s,"closing_stock_kg").toStringAsFixed(0)} kg', _cStockPoint, Icons.inventory_2_outlined, primary: true),
        _kpi('Inventory Value', Fmt.amount(_d(s,'inventory_value')), Colors.indigo, Icons.currency_rupee, primary: true),
        _kpi('Market Value', Fmt.amount(_d(s,'market_value')), Colors.teal, Icons.storefront_outlined, primary: true),
      ]),
      _banner('Tap any row (Card View) or use the date bar to drill into a single day\'s Daily Closing Report.', _cStockPoint),
      _sec('DAILY HISTORY'),
      _tbl(
        ['Date','Closing kg','Purchases kg','Returns kg','Loaded kg','Sold kg','Shrinkage kg','Mortality kg','Inventory Value','Status'],
        rows.map((d) => [
          _fd(d['dt']), _d(d,'closing_kg').toStringAsFixed(1),
          _d(d,'purchased_kg').toStringAsFixed(1), _d(d,'returned_kg').toStringAsFixed(1),
          _d(d,'loaded_kg').toStringAsFixed(1), _d(d,'sold_kg').toStringAsFixed(1),
          _d(d,'shrinkage_kg').toStringAsFixed(1), _d(d,'mortality_kg').toStringAsFixed(1),
          d['is_estimated'] == true ? 'Not closed yet' : Fmt.amount(_d(d,'inventory_value')),
          d['is_estimated'] == true ? 'Open' : 'Closed',
        ]).toList(),
        hi: [8], cardPrimary: [1, 8],
        summary: [
          ReportSummaryItem('Total Purchases', '${_d(s,"total_purchases_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Returns', '${_d(s,"total_returns_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Loaded', '${_d(s,"total_loaded_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Sales', '${_d(s,"total_sales_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Shrinkage', '${_d(s,"total_shrinkage_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Mortality', '${_d(s,"total_mortality_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Inventory Loss', Fmt.amount(_d(s,'total_inventory_loss'))),
          ReportSummaryItem('Total Market Loss', Fmt.amount(_d(s,'total_market_loss'))),
        ],
      ),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STOCK POINT: RETURN STOCK LEDGER
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rReturnStockLedger() {
    final s = _s(); final rows = _rows('rows');
    return _scroll([
      _kpiGrid([
        _kpi('Return Birds', '${_i(s,"total_return_birds")}', Colors.teal, Icons.egg_outlined, primary: true),
        _kpi('Return kg',    '${_d(s,"total_return_kg").toStringAsFixed(0)} kg', Colors.teal.shade700, Icons.scale_outlined, primary: true),
        _kpi('Total Value',  Fmt.amount(_d(s,'total_value')), Colors.indigo, Icons.currency_rupee, primary: true),
      ]),
      if (_i(s,'pending_cost_count') > 0)
        _banner('${_i(s,"pending_cost_count")} return(s) below have no confirmed cost yet — shown as Pending Cost, never valued at ₹0.', Colors.orange),
      _sec('RETURN RECORDS'),
      _tbl(
        ['Date','Product','Birds','Weight kg','Cost/kg','Value','Valuation Source','Movement Type','Remarks'],
        rows.map((r) => [
          _fd(r['entry_date']), _str(r,'product_name'),
          '${_i(r,"quantity_birds")}', _d(r,'quantity_kg').toStringAsFixed(1),
          r['cost_per_kg'] == null ? '—' : '₹${_d(r,"cost_per_kg").toStringAsFixed(2)}',
          r['value'] == null ? '—' : Fmt.amount(_d(r,'value')),
          _str(r,'valuation_source'), _label(_str(r,'movement_type')), _str(r,'notes'),
        ]).toList(),
        hi: [5], cardPrimary: [1, 3, 5],
        summary: [
          ReportSummaryItem('Total Return Birds', '${_i(s,"total_return_birds")}'),
          ReportSummaryItem('Total Return KG', '${_d(s,"total_return_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Value', Fmt.amount(_d(s,'total_value'))),
          ReportSummaryItem('Pending Cost Count', '${_i(s,"pending_cost_count")}'),
        ],
      ),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STOCK POINT: VEHICLE REPORT
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rVehicleReport() {
    final s = _s(); final rows = _rows('rows');
    return _scroll([
      _kpiGrid([
        _kpi('Trips',    '${_i(s,"total_trips")}',   Colors.blue, Icons.local_shipping_outlined, primary: true),
        _kpi('Vehicles', '${_i(s,"vehicle_count")}',  Colors.blueGrey, Icons.directions_car_outlined, primary: true),
        _kpi('Unaccounted Loss', '${_d(s,"total_unaccounted_loss_kg").toStringAsFixed(1)} kg', const Color(0xFF6A1B9A), Icons.compress_outlined, primary: true),
        _kpi('Mortality Loss',   '${_d(s,"total_mortality_loss_kg").toStringAsFixed(1)} kg', Colors.red, Icons.health_and_safety_outlined, primary: true),
      ]),
      _sec('BY VEHICLE'),
      _tbl(['Vehicle','Trips','DC kg','Delivered kg','Unacc. Loss kg','Mortality Loss kg','Avg Loss%'],
          rows.map((r) => [
            _str(r,'vehicle_no'), '${_i(r,"trips")}',
            _d(r,'total_dc_kg').toStringAsFixed(0), _d(r,'total_delivered_kg').toStringAsFixed(0),
            _d(r,'total_unaccounted_loss_kg').toStringAsFixed(1), _d(r,'total_mortality_loss_kg').toStringAsFixed(1),
            '${_d(r,"avg_loss_percent").toStringAsFixed(2)}%',
          ]).toList(),
          hi: [4,5,6], warnC: 6, warnT: 2.0),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STOCK POINT: INVENTORY LEDGER (Stock Register) — PRINT-READY
  // On _tbl() (Card/Table/PDF pipeline, same as every other report — no new
  // printing engine). Sorting is built into ReportTableBlock already
  // (tap any header). Pagination is NOT added — the table scrolls like
  // every other report in the app; a real pager would be a shared-component
  // change affecting 20+ reports, out of scope for this stabilization pass.
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rInventoryLedger() {
    final s = _s();
    var rows = _rows('rows');
    final stockPoint = _data?['stock_point'] as String? ?? 'Main Stock Point';

    // Client-side filters (Valuation Source + free-text search) — applied
    // to the already-fetched, server-filtered (Product/Movement Type) rows.
    if (_ledgerValuationSource != null) {
      rows = rows.where((r) => r['valuation_source'] == _ledgerValuationSource).toList();
    }
    if (_ledgerSearch.isNotEmpty) {
      final q = _ledgerSearch.toLowerCase();
      rows = rows.where((r) =>
      _str(r,'product_name').toLowerCase().contains(q) ||
          _str(r,'movement_type').toLowerCase().contains(q) ||
          _str(r,'reference_no').toLowerCase().contains(q) ||
          _str(r,'notes').toLowerCase().contains(q)
      ).toList();
    }

    List<String> rowOf(Map r) => [
      '${_fd(r['entry_date'])} ${_time(r['created_at'])}',
      _str(r,'reference_no'),
      _label(_str(r,'movement_type')),
      _str(r,'product_name'),
      _i(r,'birds_in') > 0 ? '${_i(r,"birds_in")}' : '—',
      _i(r,'birds_out') > 0 ? '${_i(r,"birds_out")}' : '—',
      _d(r,'kg_in') > 0 ? _d(r,'kg_in').toStringAsFixed(1) : '—',
      _d(r,'kg_out') > 0 ? _d(r,'kg_out').toStringAsFixed(1) : '—',
      '${_i(r,"running_balance_birds")}',
      _d(r,'running_balance_kg').toStringAsFixed(1),
      r['cost_per_kg'] == null ? '—' : '₹${_d(r,"cost_per_kg").toStringAsFixed(2)}',
      r['value'] == null ? '—' : Fmt.amount(_d(r,'value')),
      _str(r,'valuation_source'),
      _str(r,'notes'),
    ];

    // Opening row (first) and Closing row (last) — synthetic, not database
    // rows, styled distinctly via the movement-type column text itself so
    // they read clearly in both Table View and the PDF without changing
    // ReportDataSet's shape.
    final openingRow = [
      _fd(_from), '—', '— OPENING BALANCE —', '(all products)',
      '—','—','—','—', '${_i(s,"opening_birds")}', _d(s,'opening_kg').toStringAsFixed(1),
      '—','—','—','Brought forward',
    ];
    final closingRow = [
      _fd(_to), '—', '— CLOSING BALANCE —', '(all products)',
      '—','—','—','—', '${_i(s,"closing_birds")}', _d(s,'closing_kg').toStringAsFixed(1),
      s['avg_cost_per_kg'] == null ? '—' : '₹${_d(s,"avg_cost_per_kg").toStringAsFixed(2)}',
      Fmt.amount(_d(s,'closing_inventory_value')), '—', 'Carried forward',
    ];

    final tableRows = [openingRow, ...rows.map(rowOf), closingRow];

    return _scroll([
      _banner('Stock Point: $stockPoint  ·  Chronological, opening balance first / closing balance last.', _cStockPoint),
      TextField(
        decoration: InputDecoration(
          hintText: 'Search product, movement type, reference, remarks…',
          prefixIcon: const Icon(Icons.search, size: 20),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onChanged: (v) => setState(() => _ledgerSearch = v),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, children: _kValuationSources.map((v) => ChoiceChip(
        label: Text(v, style: const TextStyle(fontSize: 11)),
        selected: _ledgerValuationSource == v,
        onSelected: (sel) => setState(() => _ledgerValuationSource = sel ? v : null),
      )).toList()),
      const SizedBox(height: 8),
      _kpiGrid([
        _kpi2('Total In',   '${_d(s,"total_in_kg").toStringAsFixed(0)} kg',  Colors.green, Icons.arrow_downward),
        _kpi2('Total Out',  '${_d(s,"total_out_kg").toStringAsFixed(0)} kg', Colors.red,   Icons.arrow_upward),
        _kpi2('Theft',      '${_d(s,"total_theft_kg").toStringAsFixed(1)} kg', Colors.deepOrange, Icons.report_gmailerrorred_outlined),
        _kpi2('Mortality',  '${_d(s,"total_mortality_kg").toStringAsFixed(1)} kg', Colors.red.shade700, Icons.health_and_safety_outlined),
      ]),
      _sec('STOCK LEDGER'),
      _tbl(
        ['Date & Time','Ref No','Movement Type','Product',
          'Birds In','Birds Out','Wt In kg','Wt Out kg','Bal. Birds','Bal. kg',
          'Cost/kg','Inventory Value','Valuation Source','Remarks'],
        tableRows,
        hi: [11],
        cardPrimary: [3, 8, 9],
        // ★ Print readability fix: this table used to render at A4 portrait
        // with 15 equal-width columns (one of them — Stock Point — was
        // constant on every row, adding nothing) and wrapped words like
        // "Movement Type"/"Adjustment" into single-character lines.
        // Landscape + content-aware weights (text columns wider than short
        // numeric ones) fixes this without a new printing engine — same
        // _table()/_kpiRow() pipeline, just given the width information it
        // was always missing.
        landscape: true,
        columnFlex: const [1.3, 1.1, 1.3, 1.0, 0.6, 0.6, 0.7, 0.7, 0.7, 0.7, 0.8, 1.1, 1.3, 1.8],
        summary: [
          ReportSummaryItem('Stock Point', stockPoint),
          ReportSummaryItem('Opening Stock', '${_i(s,"opening_birds")} birds / ${_d(s,"opening_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Inward Birds', '${_i(s,"total_in_birds")}'),
          ReportSummaryItem('Total Outward Birds', '${_i(s,"total_out_birds")}'),
          ReportSummaryItem('Total Inward KG', '${_d(s,"total_in_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Outward KG', '${_d(s,"total_out_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Theft', '${_d(s,"total_theft_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Mortality', '${_d(s,"total_mortality_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Shrinkage', '${_d(s,"total_shrinkage_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Manual Adjustment', '${_d(s,"total_manual_adjustment_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Closing Birds', '${_i(s,"closing_birds")}'),
          ReportSummaryItem('Closing KG', '${_d(s,"closing_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Average Cost', s['avg_cost_per_kg'] == null ? 'Pending' : '₹${_d(s,"avg_cost_per_kg").toStringAsFixed(2)}/kg'),
          ReportSummaryItem('Closing Inventory Value', Fmt.amount(_d(s,'closing_inventory_value'))),
          ReportSummaryItem('Closing Market Value', Fmt.amount(_d(s,'closing_market_value'))),
        ],
      ),
    ]);
  }

  String _time(dynamic ts) {
    final dt = DateTime.tryParse(ts?.toString() ?? '');
    if (dt == null) return '';
    final local = dt.toLocal();
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '$h:${local.minute.toString().padLeft(2,'0')} $ampm';
  }

  String _label(String movementType) => movementType
      .split('_').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  // ═══════════════════════════════════════════════════════════════════════════
  // STOCK POINT: LOSS ANALYSIS
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rLossAnalysis() {
    final s = _s(); final byType = _rows('by_type'); final rows = _rows('rows');
    return _scroll([
      _banner('Sourced entirely from the Stock Point valuation ledger — kept separate from Batch/Shift loss figures shown elsewhere, which answer a different question (per-batch and per-shift, not per-Stock-Point).', _cStockPoint),
      _kpiGrid([
        _kpi('Total Loss', '${_d(s,"total_loss_kg").toStringAsFixed(1)} kg', const Color(0xFF6A1B9A), Icons.compress_outlined, primary: true),
        _kpi('Inventory Loss', Fmt.amount(_d(s,'total_inventory_loss')), Colors.red, Icons.currency_rupee, primary: true),
        _kpi('Market Loss', Fmt.amount(_d(s,'total_market_loss')), Colors.deepOrange, Icons.storefront_outlined, primary: true),
      ]),
      if (_d(s,'pending_valuation_kg') > 0)
        _banner('${_d(s,"pending_valuation_kg").toStringAsFixed(1)} kg of loss above has no confirmed cost yet — excluded from Inventory Loss until a cost is available.', Colors.orange),
      _sec('BY LOSS TYPE'),
      _tbl(['Type','Quantity kg','Inventory Loss','Market Loss'],
          byType.map((t) => [
            _str(t,'loss_type'), _d(t,'quantity_kg').toStringAsFixed(1),
            t['inventory_loss'] == null ? '—' : Fmt.amount(_d(t,'inventory_loss')),
            Fmt.amount(_d(t,'market_loss')),
          ]).toList(), hi: [2,3]),
      _sec('DETAIL'),
      _tbl(
        ['Date','Product','Loss Type','Quantity kg','Inventory Loss','Market Loss'],
        rows.map((r) => [
          _fd(r['entry_date']), _str(r,'product_name'), _str(r,'loss_type'),
          _d(r,'quantity_kg').toStringAsFixed(1),
          r['inventory_loss'] == null ? 'Pending' : Fmt.amount(_d(r,'inventory_loss')),
          Fmt.amount(_d(r,'market_loss')),
        ]).toList(),
        hi: [4,5], cardPrimary: [1, 2, 4],
        summary: [
          ReportSummaryItem('Total Loss', '${_d(s,"total_loss_kg").toStringAsFixed(1)} kg'),
          ReportSummaryItem('Total Inventory Loss', Fmt.amount(_d(s,'total_inventory_loss'))),
          ReportSummaryItem('Total Market Loss', Fmt.amount(_d(s,'total_market_loss'))),
          ReportSummaryItem('Pending Valuation', '${_d(s,"pending_valuation_kg").toStringAsFixed(1)} kg'),
        ],
      ),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 1. DAILY SUMMARY
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rDailySummary() {
    final s = _s(); final rows = _rows('daily');
    return _scroll([
      _kpiGrid([
        _kpi('Revenue',    Fmt.amount(_d(s,'total_revenue')),   const Color(0xFF1565C0), Icons.currency_rupee, primary: true),
        _kpi('Collected',  Fmt.amount(_d(s,'total_collected')), Colors.green,            Icons.check_circle_outline, primary: true),
        _kpi('Pending',    Fmt.amount(_d(s,'total_pending')),   Colors.orange,           Icons.pending_outlined, primary: true),
        _kpi('Outstanding',Fmt.amount(_d(s,'total_outstanding')),Colors.red,             Icons.warning_amber_outlined, primary: true),
      ]),
      _kpiGrid([
        _kpi2('DC Birds',    '${_i(s,"total_birds_dc")}',                              const Color(0xFF283593), Icons.egg_outlined),
        _kpi2('Gross Wt',    '${_d(s,"total_gross_wt").toStringAsFixed(0)} kg',        Colors.blueGrey,         Icons.scale_outlined),
        _kpi2('Tare Wt',     '${_d(s,"total_tare_wt").toStringAsFixed(0)} kg',         Colors.brown,            Icons.shopping_basket_outlined),
        _kpi2('Net Del Wt',  '${_d(s,"total_net_wt").toStringAsFixed(0)} kg',          Colors.teal,             Icons.verified_outlined),
      ]),
      _banner('Net Delivery Wt = Gross Weight  -  Cage/Tare Weight', Colors.teal),
      _sec('DAILY BREAKDOWN'),
      _tbl(
          ['Date','DC Birds','Gross Wt kg','Tare Wt kg','Net Del Wt kg','Revenue','Collected','Pending'],
          rows.map((d)=>[
            _fd(d['dt']),'${_i(d,"dc_birds")}',
            _kg(d,'gross_wt'), _kg(d,'tare_wt'), _kg(d,'net_wt'),
            Fmt.amount(_d(d,'revenue')), Fmt.amount(_d(d,'collected')), Fmt.amount(_d(d,'pending')),
          ]).toList(),
          tots:['TOTAL','${_i(s,"total_birds_dc")}',
            _kg(s,'total_gross_wt'), _kg(s,'total_tare_wt'), _kg(s,'total_net_wt'),
            Fmt.amount(_d(s,'total_revenue')), Fmt.amount(_d(s,'total_collected')), Fmt.amount(_d(s,'total_pending'))],
          hi:[5,6,7],
          // Card View: DC Birds + Net Del Wt alongside the Revenue hero,
          // matching the approved reference layout for this report.
          cardPrimary: [1, 4]),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. STOCK RECONCILIATION
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rStockRecon() {
    final s = _s(); final rows = _rows('daily');
    return _scroll([
      Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: kSurface,
              borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
          child: Column(children: [
            _hdr('Stock Reconciliation', Icons.inventory_2_outlined, kSuccess),
            _reconR('Opening Stock',     '${_i(s,"opening")} birds',          '',                                        Colors.grey),
            _reconR('+ DC Loaded',        '${_i(s,"dc_loaded")} birds',        '${_d(s,"dc_loaded_kg").toStringAsFixed(0)} kg',   Colors.blue),
            _reconR('- Delivered',        '${_i(s,"delivered")} birds',        '${_d(s,"delivered_kg").toStringAsFixed(0)} kg',   Colors.green),
            _reconR('+ Returned',         '${_i(s,"returned")} birds',         '${_d(s,"returned_kg").toStringAsFixed(0)} kg',    Colors.teal),
            _reconR('- Mortality',        '${_i(s,"mortality")} birds',        '${_d(s,"mortality_kg").toStringAsFixed(0)} kg',   Colors.red),
            _reconR('- Transferred Out',  '${_i(s,"transferred_out")} birds',  '',                                        Colors.orange),
            _reconR('- Shrinkage',        '',                                   '${_d(s,"shrinkage_kg").toStringAsFixed(2)} kg',  const Color(0xFF6A1B9A)),
            Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: const Color(0xFF2E7D32).withValues(alpha: 0.07),
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15))),
                child: Row(children: [
                  const Text('= Closing Stock',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Color(0xFF2E7D32))),
                  const Spacer(),
                  Text('${_i(s,"closing")} birds',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF2E7D32))),
                ])),
          ])),
      _sec('DAILY BREAKDOWN'),
      _tbl(['Date','DC Birds','DC kg','Del Birds','Del kg','Returned','Mortality','Transfer'],
          rows.map((d)=>[_fd(d['dt']),'${_i(d,"dc_birds")}',_kg(d,'dc_kg'),'${_i(d,"del_birds")}',
            _kg(d,'del_kg'),'${_i(d,"ret_birds")}','${_i(d,"mort_birds")}','${_i(d,"transfer_out")}']).toList(),
          hi:[3,4]),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 3. SHRINKAGE
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rShrinkage() {
    final s = _s(); final rows = _rows('rows');
    return _scroll([
      _banner('Shrinkage = DC Loaded kg  -  Delivered Net kg  -  Returned kg  -  Mortality kg', const Color(0xFF6A1B9A)),
      _kpiGrid([
        _kpi2('DC Loaded',   '${_d(s,"total_dc_kg").toStringAsFixed(0)} kg',       Colors.blue,             Icons.local_shipping_outlined),
        _kpi2('Shrinkage',   '${_d(s,"total_shrinkage_kg").toStringAsFixed(1)} kg', const Color(0xFF6A1B9A),Icons.compress_outlined),
        _kpi2('Avg Loss',    '${_d(s,"avg_loss_pct").toStringAsFixed(2)}%',         _d(s,'avg_loss_pct')>2?Colors.red:Colors.green, Icons.percent_outlined),
        _kpi2('High Loss',   '${_i(s,"high_loss_shifts")} shifts',                  Colors.red,              Icons.warning_amber_outlined),
      ]),
      _sec('SHIFT-WISE SHRINKAGE'),
      _tbl(['Date','Agent','DC Birds','DC kg','Del kg','Ret kg','Mort kg','Shrink kg','Loss%'],
          rows.map((r){
            final lp=_d(r,'loss_percent');
            return [_fd(r['shift_date']),_str(r,'agent_name'),'${_i(r,"dc_total_birds")}',
              (_d(r,"dc_total_weight_kg").toStringAsFixed(1)),(_d(r,"delivered_weight_kg").toStringAsFixed(1)),
              (_d(r,"returned_weight_kg").toStringAsFixed(1)),(_d(r,"mortality_weight_kg").toStringAsFixed(1)),
              (_d(r,"shrinkage_kg").toStringAsFixed(2)),'${lp.toStringAsFixed(2)}%'];
          }).toList(),
          hi:[7,8], warnC:8, warnT:2.0),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 4. MORTALITY
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rMortality() {
    final s = _s(); final rows = _rows('rows');
    return _scroll([
      _kpiGrid([
        _kpi('Mort Birds', '${_i(s,"total_mortality_birds")}',                       Colors.red,   Icons.health_and_safety_outlined),
        _kpi('Mort kg',    '${_d(s,"total_mortality_kg").toStringAsFixed(1)} kg',     Colors.red.shade700, Icons.scale_outlined),
        _kpi('DC Birds',   '${_i(s,"total_dc_birds")}',                              Colors.blue,  Icons.egg_outlined),
        _kpi('Mort Rate',  '${_d(s,"mortality_rate_pct").toStringAsFixed(2)}%',
            _d(s,'mortality_rate_pct')>1?Colors.red:Colors.green, Icons.percent_outlined),
      ]),
      if (rows.isEmpty) const Padding(padding: EdgeInsets.all(40),
          child: EmptyState(icon: Icons.check_circle_outline, message: 'No mortality recorded'))
      else ...[
        _sec('MORTALITY RECORDS'),
        _tbl(['Date','Agent','Shop','DC Birds','Delivered','Dead','Mort kg','Weak','Rejected'],
            rows.map((r)=>[_fd(r['del_date']),_str(r,'agent_name'),_sh(_str(r,'shop_name'),12),
              '${_i(r,"dc_birds")}','${_i(r,"del_birds")}','${_i(r,"mortality_birds")}',
              (_d(r,"mortality_weight_kg").toStringAsFixed(1)),'${_i(r,"weak_birds")}','${_i(r,"rejected_birds")}']).toList(),
            hi:[5,6], warnC:5, warnT:5),
      ],
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 5. DELIVERY HISTORY
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rDeliveryHistory() {
    final s = _s(); final rows = _rows('rows');
    return _scroll([
      _banner('Net Delivery Weight = Gross Weight  -  Cage/Tare Weight', Colors.teal),
      _kpiGrid([
        _kpi2('Deliveries', '${_i(s,"total_deliveries")}',                         Colors.blue,     Icons.local_shipping_outlined),
        _kpi2('Gross Wt',   '${_d(s,"total_gross_wt").toStringAsFixed(0)} kg',     Colors.blueGrey, Icons.scale_outlined),
        _kpi2('Tare Wt',    '${_d(s,"total_tare_wt").toStringAsFixed(0)} kg',      Colors.brown,    Icons.shopping_basket_outlined),
        _kpi2('Net Del Wt', '${_d(s,"total_net_del_wt").toStringAsFixed(0)} kg',   Colors.teal,     Icons.verified_outlined),
      ]),
      _sec('DELIVERY RECORDS'),
      _tbl(['Date','Agent','Shop','DC#','Gross Wt','Tare Wt','Net Del Wt','DC Birds','Del Birds','Mort','Collected'],
          rows.map((r){
            final remarks = (r['order_remarks'] as String?)?.trim();
            final shop = _sh(_str(r,'shop_name'),10) + (remarks == null || remarks.isEmpty ? '' : '\n📝 $remarks');
            return [_fd(r['del_date']),_str(r,'agent_name'),shop,
              _sh(_str(r,'dc_number'),8),
              (_d(r,"gross_weight").toStringAsFixed(0)),(_d(r,"tare_weight").toStringAsFixed(0)),
              (_d(r,"net_del_weight").toStringAsFixed(0)),
              '${_i(r,"dc_birds")}','${_i(r,"del_birds")}','${_i(r,"mortality_birds")}',
              Fmt.amount(_d(r,'collected_amount'))];
          }).toList(),
          hi:[6]),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 6. AGENT PERFORMANCE
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rAgentPerformance() {
    final agents = _rows('agents'); final daily = _rows('daily');
    return _scroll([
      ...agents.map((a) {
        final lp = _d(a,'loss_pct');
        return Container(
            margin: const EdgeInsets.fromLTRB(12,10,12,0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: kSurface,
                borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 44, height: 44,
                    decoration: BoxDecoration(color: kNavy, borderRadius: BorderRadius.circular(kRadiusChip)),
                    child: Center(child: Text((_str(a,'agent_name'))[0],
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: kGoldLight)))),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_str(a,'agent_name'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  if (a['vehicle_no'] != null) Text(_str(a,'vehicle_no'),
                      style: const TextStyle(fontSize: 12, color: kTextSub)),
                ])),
                Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                        color: lp>2?kError.withValues(alpha: 0.08):kSuccess.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(kRadiusChip)),
                    child: Text('Loss: ${lp.toStringAsFixed(2)}%',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800,
                            color: lp>2?Colors.red:Colors.green))),
              ]),
              const SizedBox(height: 12), const Divider(height:1), const SizedBox(height: 10),
              Row(children: [
                _st('Deliveries','${_i(a,"deliveries")}'),
                _st('Birds','${_i(a,"del_birds")}'),
                _st('Net kg',_d(a,"del_weight").toStringAsFixed(0)),
                _st('Mortality','${_i(a,"mortality")}'),
                _st('Shrink kg',_d(a,"shrinkage_kg").toStringAsFixed(2)),
                _st('Cash',Fmt.amount(_d(a,'cash_collected'))),
              ]),
            ]));
      }),
      _sec('DAILY TREND'),
      _tbl(['Date','Del Birds','Net kg','Mortality','Shrink kg','Collected'],
          daily.map((d)=>[_fd(d['dt']),'${_i(d,"del_birds")}',(_d(d,"del_weight").toStringAsFixed(0)),
            '${_i(d,"mortality")}',(_d(d,"shrinkage").toStringAsFixed(2)),Fmt.amount(_d(d,'collected'))]).toList()),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 7. SHIFT AUDIT
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rShiftAudit() {
    final shifts = _rows('shifts');
    if (shifts.isEmpty) return const EmptyState(icon: Icons.assignment_outlined, message: 'No closed shifts');
    final cardView = ListView.builder(
        padding: const EdgeInsets.fromLTRB(16,16,16,80),
        itemCount: shifts.length,
        itemBuilder: (_, i) {
          final s = shifts[i];
          final approved = s['shift_approval_status'] == 'approved';
          final lp = _d(s,'loss_percent');
          return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: kSurface,
                  borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_str(s,'agent_name'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(_fd(s['shift_date']),
                        style: const TextStyle(fontSize: 13, color: kTextSub)),
                  ])),
                  Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                          color: approved?kSuccess.withValues(alpha: 0.08):Colors.orange.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(kRadiusChip)),
                      child: Text(approved?'APPROVED':'PENDING',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800,
                              color: approved?Colors.green:Colors.orange))),
                ]),
                const SizedBox(height: 10), const Divider(height:1), const SizedBox(height: 10),
                _sR('DC Loaded',  '${_d(s,"dc_loaded_kg").toStringAsFixed(0)} kg', Colors.blue),
                _sR('Delivered',  '${_i(s,"delivered_birds")} birds / ${_d(s,"delivered_kg").toStringAsFixed(0)} kg', Colors.green),
                _sR('Returned',   '${_d(s,"returned_weight").toStringAsFixed(0)} kg', Colors.teal),
                _sR('Mortality',  '${_i(s,"total_mortality")} birds', Colors.red),
                _sR('Weight Variance',  '${_d(s,"shrinkage_kg").toStringAsFixed(2)} kg  (${lp.toStringAsFixed(2)}%)',
                    lp>2?Colors.red:const Color(0xFF6A1B9A)),
                const SizedBox(height: 8), const Divider(height:1), const SizedBox(height: 8),
                Row(children: [
                  _st('Cash',     Fmt.amount(_d(s,'total_cash_collected'))),
                  _st('Expenses', Fmt.amount(_d(s,'total_expenses'))),
                  _st('KM',       _d(s,"distance_km").toStringAsFixed(0)),
                  _st('Crates',   '${_i(s,"crates_taken")} → ${_i(s,"crates_returned")}'),
                  _st('Orders',   '${_i(s,"total_orders")}'),
                ]),
              ]));
        });

    final heads = ['Agent','Date','Status','DC kg','Delivered Birds','Delivered kg',
      'Returned kg','Mortality Birds','Weight Var kg','Loss %','Cash','Expenses','KM'];
    final rows = shifts.map((s) => [
      _str(s,'agent_name'), _fd(s['shift_date']),
      (s['shift_approval_status'] == 'approved') ? 'Approved' : 'Pending',
      _d(s,'dc_loaded_kg').toStringAsFixed(1),
      '${_i(s,'delivered_birds')}', _d(s,'delivered_kg').toStringAsFixed(1),
      _d(s,'returned_weight').toStringAsFixed(1), '${_i(s,'total_mortality')}',
      _d(s,'shrinkage_kg').toStringAsFixed(2), _d(s,'loss_percent').toStringAsFixed(2),
      Fmt.amount(_d(s,'total_cash_collected')), Fmt.amount(_d(s,'total_expenses')),
      _d(s,'distance_km').toStringAsFixed(0),
    ]).toList();
    final ds = ReportDataSet(title: _sel.label, headers: heads, rows: rows,
        fromDate: _from, toDate: _to, warnColumn: 9, warnThreshold: 2);
    return _bespokeReport(cardView, ds);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 8. EXPENSE
  // ═══════════════════════════════════════════════════════════════════════════
  // Expense Report — Trip/Trader/Fixed capitalized label, shared by both
  // the category-breakdown table and the detail-rows table so they can
  // never disagree on how a type is displayed.
  String _expTypeLabel(String t) => t.isEmpty ? '—' : '${t[0].toUpperCase()}${t.substring(1)}';

  Widget _rExpense() {
    final s = _s();
    final byA = _rows('by_agent');
    final day = _rows('daily');
    final catBreakdown = _rows('category_breakdown');
    final allRows = _rows('rows');
    // Client-side only — get_report_data already returns every type;
    // this narrows what's rendered, no reload needed.
    final filteredRows = _expenseType == null
        ? allRows
        : allRows.where((r) => r['expense_type'] == _expenseType).toList();
    final filteredCats = _expenseType == null
        ? catBreakdown
        : catBreakdown.where((c) => c['expense_type'] == _expenseType).toList();
    // BY AGENT / DAILY EXPENSES are structurally trip-only (shift-based)
    // — hidden rather than shown empty/misleading when Trader or Fixed
    // is specifically selected.
    final showTripSections = _expenseType == null || _expenseType == 'trip';

    return _scroll([
      _kpiGrid([
        _kpi('Total',  Fmt.amount(_d(s,'total_expenses')),  Colors.orange,     Icons.receipt_long_outlined),
        _kpi('Trip',   Fmt.amount(_d(s,'trip_expenses')),   Colors.deepOrange, Icons.local_shipping_outlined),
        _kpi('Trader', Fmt.amount(_d(s,'trader_expenses')), Colors.indigo,     Icons.storefront_outlined),
        _kpi('Fixed',  Fmt.amount(_d(s,'fixed_expenses')),  Colors.teal,       Icons.repeat_outlined),
      ]),
      Container(margin: const EdgeInsets.fromLTRB(12,0,12,8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
          child: Row(children: [
            _st('Diesel', Fmt.amount(_d(s,'diesel'))),
            _st('Allowance', Fmt.amount(_d(s,'allowance'))),
            _st('Total KM', _d(s,'total_km').toStringAsFixed(0)),
          ])),
      if (filteredCats.isNotEmpty) ...[
        _sec('BY CATEGORY'),
        _tbl(['Type','Category','Entries','Amount'],
            filteredCats.map((c)=>[_expTypeLabel(_str(c,'expense_type')),_str(c,'category'),
              '${_i(c,"entry_count")}',Fmt.amount(_d(c,'total_amount'))]).toList(),
            hi:[3]),
      ],
      _sec('EXPENSE DETAILS'),
      if (filteredRows.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text('No expenses recorded for this filter.', style: TextStyle(color: kTextHint, fontSize: 13))),
      if (filteredRows.isNotEmpty)
        _tbl(['Date','Type','Category','Remarks','Created By','Payment Mode','Amount'],
            filteredRows.map((r)=>[
              _fd(r['business_date']),
              _expTypeLabel(_str(r,'expense_type')),
              _str(r,'category'),
              (r['remarks'] as String?)?.isNotEmpty == true ? r['remarks'] as String : '—',
              _str(r,'created_by'),
              // No expense source in the schema tracks payment mode
              // (trader_daily_expenses / delivery_expenses / recurring_
              // expenses all lack the column) — shown as '—', not
              // fabricated.
              (r['payment_mode'] as String?) ?? '—',
              Fmt.amount(_d(r,'amount')),
            ]).toList(),
            hi:[6]),
      if (showTripSections) ...[
        _sec('BY AGENT'),
        _tbl(['Agent','Shifts','Diesel','Allowance','Total Exp','KM'],
            byA.map((a)=>[_str(a,'agent_name'),'${_i(a,"shifts")}',Fmt.amount(_d(a,'diesel')),
              Fmt.amount(_d(a,'allowance')),Fmt.amount(_d(a,'total_expenses')),(_d(a,"km_driven").toStringAsFixed(0))]).toList(),
            hi:[4]),
        _sec('DAILY EXPENSES'),
        _tbl(['Date','Agent','Diesel','Allowance','Total','KM'],
            day.map((d)=>[_fd(d['dt']),_str(d,'agent_name'),Fmt.amount(_d(d,'diesel_cost')),
              Fmt.amount(_d(d,'allowance')),Fmt.amount(_d(d,'total_expenses')),(_d(d,"distance_km").toStringAsFixed(0))]).toList(),
            hi:[4]),
      ],
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 9. COLLECTION
  // ═══════════════════════════════════════════════════════════════════════════
  // Widget _rCollection() {
  //   final s = _s(); final ret = _rows('retailers'); final day = _rows('daily');
  //   final bil=_d(s,'total_billed'); final col=_d(s,'total_collected'); final pen=_d(s,'total_pending');
  //   return _scroll([
  //     _kpiGrid([
  //       _kpi('Billed',      Fmt.amount(bil),                                   Colors.blue,   Icons.receipt_outlined),
  //       _kpi('Collected',   Fmt.amount(col),                                   Colors.green,  Icons.check_circle_outline),
  //       _kpi('Pending',     Fmt.amount(pen),                                   Colors.orange, Icons.pending_outlined),
  //       _kpi('Outstanding', Fmt.amount(_d(s,'total_outstanding')),             Colors.red,    Icons.warning_amber_outlined),
  //     ]),
  //     Container(margin: const EdgeInsets.fromLTRB(12,0,12,8),
  //         padding: const EdgeInsets.all(14),
  //         decoration: BoxDecoration(color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
  //         child: Row(children: [
  //           _st('Cash', Fmt.amount(_d(s,'cash'))), _st('UPI', Fmt.amount(_d(s,'upi'))),
  //           _st('Bank', Fmt.amount(_d(s,'bank'))), _st('Credit', Fmt.amount(_d(s,'credit'))),
  //         ])),
  //     if (ret.isNotEmpty) ...[
  //       _sec('BY RETAILER'),
  //       _tbl(['Shop','Orders','Billed','Collected','Outstanding'],
  //           ret.map((r)=>[_sh(_str(r,'shop_name'),14),'${_i(r,"orders")}',
  //             Fmt.amount(_d(r,'billed')),Fmt.amount(_d(r,'collected')),Fmt.amount(_d(r,'outstanding'))]).toList(),
  //           hi:[4]),
  //     ],
  //     _sec('DAILY COLLECTION'),
  //     _tbl(['Date','Billed','Collected','Pending'],
  //         day.map((d)=>[_fd(d['dt']),Fmt.amount(_d(d,'billed')),Fmt.amount(_d(d,'collected')),Fmt.amount(_d(d,'pending'))]).toList(),
  //         tots:['TOTAL',Fmt.amount(bil),Fmt.amount(col),Fmt.amount(pen)], hi:[1,2,3]),
  //   ]);
  // }

    // ═══════════════════════════════════════════════════════════════════════════
  // 9. COLLECTION
  // Only parties with a cash-collection entry in the selected dates.
  // Old Balance = balance before this collection = Current Balance + Collected.
  // ═══════════════════════════════════════════════════════════════════════════

  /// Payment mode per party, read from the Customer Ledger itself.
  /// For every party that has a collection in the selected dates, fetch
  /// get_retailer_statement (same RPC Customer Ledger uses) for the SAME
  /// dates and pick up "Payment via Cash / Bank / UPI" from the ledger's
  /// Product / Description column. Keyed by retailer id AND shop name.
    /// Payment mode per party, read from the Customer Ledger itself
  /// (get_retailer_statement for the SAME dates). Keyed by retailer id AND shop name.
  Future<Map<String, String>> _fetchCollectionModes(String tid, Map<String, dynamic>? report) async {
    final parties = List<Map<String, dynamic>>.from(report?['retailers'] as List? ?? [])
        .where((r) => _d(r, 'collected') > 0)
        .toList();
    if (parties.isEmpty) return const {};

    // _retailers may not have loaded yet on first open — fetch it here if so.
    var lookup = _retailers;
    if (lookup.isEmpty) {
      try {
        final rt = await _c.from('retailers').select('id,shop_name').eq('trader_id', tid).limit(5000);
        lookup = List<Map<String, dynamic>>.from(rt as List? ?? []);
      } catch (_) {}
    }
    final idByShop = <String, String>{
      for (final r in lookup)
        (r['shop_name'] as String? ?? '').trim().toLowerCase(): r['id'] as String,
    };

    final fmt = DateFormat('yyyy-MM-dd');
    final out = <String, String>{};

    Future<void> one(Map<String, dynamic> p) async {
      final shop = (p['shop_name'] as String? ?? '');
      final id = (p['retailer_id'] ?? p['id'])?.toString() ?? idByShop[shop.trim().toLowerCase()];
      if (id == null) return;
      try {
        final res = await _c.rpc('get_retailer_statement', params: {
          'p_retailer_id': id,
          'p_from_date':   fmt.format(_from),
          'p_to_date':     fmt.format(_to),
        }).timeout(const Duration(seconds: 20));
        final data = (res as Map?)?.cast<String, dynamic>();
        if (data == null) return;
        final modes = _paymentModesFromLedger(data);
        if (modes.isEmpty) return;
        final label = modes.join(' / ');
        out[id] = label;
        if (shop.isNotEmpty) { out[shop] = label; out[shop.trim()] = label; }
      } catch (_) {
        // this party just shows without the (mode) bracket
      }
    }

    for (var i = 0; i < parties.length; i += 8) {
      await Future.wait(parties.skip(i).take(8).map(one));
    }
    return out;
  }

  /// Finds "Payment via Cash / Bank / UPI" anywhere in the ledger:
  ///  1) raw statement rows — any *mode*/*method* field on a payment (credit)
  ///     row, plus any text field containing "via <mode>"
  ///  2) every cell of the built Customer Ledger table (Product / Description)
   /// Reads the payment mode from the SAME rows the Customer Ledger screen
  /// shows (CustomerLedgerRowBuilder.build → LedgerPrintRow). For every
  /// payment row (paymentAmt > 0) the "Product / Description" text, e.g.
  /// "Payment via Cash", gives the mode.
  Set<String> _paymentModesFromLedger(Map<String, dynamic> data) {
    final modes = <String>{};
    final viaRe = RegExp(r'\bvia\s*[:\-]?\s*([A-Za-z]+)', caseSensitive: false);
    final kwRe  = RegExp(r'\b(cash|upi|gpay|phonepe|paytm|bank|neft|rtgs|imps|cheque)\b',
        caseSensitive: false);

    void add(String? raw) {
      final l = ReportPdfGenerator.paymentModeLabel(raw);
      if (l != null) modes.add(l);
    }

    for (final r in CustomerLedgerRowBuilder.build(data)) {
      final isPayment = (r.paymentAmt ?? 0) > 0 ||
          (r.type ?? '').toLowerCase().contains('pay');
      if (!isPayment) continue;

      final text = '${r.description} ${r.type ?? ''}';
      final via = viaRe.allMatches(text).toList();
      if (via.isNotEmpty) {
        for (final m in via) { add(m.group(1)); }
      } else {
        for (final m in kwRe.allMatches(text)) { add(m.group(1)); }
      }
    }
    return modes;
  }

  Widget _rCollection() {
    final s = _s(); final day = _rows('daily');
    final bil=_d(s,'total_billed'); final col=_d(s,'total_collected'); final pen=_d(s,'total_pending');
    final t = ReportPdfGenerator.collectionPartyTable(_rows('retailers'), _collModes);

    final cardView = _scroll([
      _kpiGrid([
        _kpi('Old Balance',     Fmt.amount(t.oldTotal),       Colors.blueGrey, Icons.history_outlined),
        _kpi('Collected',       Fmt.amount(t.collectedTotal), Colors.green,    Icons.check_circle_outline),
        _kpi('Current Balance', Fmt.amount(t.balanceTotal),   Colors.red,      Icons.account_balance_wallet_outlined),
      ]),
      Container(margin: const EdgeInsets.fromLTRB(12,0,12,8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
          child: Row(children: [
            _st('Cash', Fmt.amount(_d(s,'cash'))), _st('UPI', Fmt.amount(_d(s,'upi'))),
            _st('Bank', Fmt.amount(_d(s,'bank'))), _st('Credit', Fmt.amount(_d(s,'credit'))),
          ])),
      _sec('COLLECTION BY PARTY'),
      if (t.rows.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text('No cash collection entries for the selected dates.',
                style: TextStyle(color: kTextHint, fontSize: 13)))
      else ...[
        ...t.rows.map((r) => _collCard(r)),
        _collCard(t.totals, total: true),
      ],
      _sec('DAILY COLLECTION'),
      _tbl(['Date','Billed','Collected','Pending'],
          day.map((d)=>[_fd(d['dt']),Fmt.amount(_d(d,'billed')),Fmt.amount(_d(d,'collected')),Fmt.amount(_d(d,'pending'))]).toList(),
          tots:['TOTAL',Fmt.amount(bil),Fmt.amount(col),Fmt.amount(pen)], hi:[1,2,3]),
    ]);

    // Table view + the Card/Table bar's PDF / Print / Share use this.
    final ds = ReportDataSet(title: _sel.label, headers: t.headers, rows: t.rows,
        totals: t.totals, fromDate: _from, toDate: _to, highlightColumns: const [2]);
    return _bespokeReport(cardView, ds);
  }

  /// One party card: Shop name, then Old Balance | Collected (mode) | Current Balance.
  /// [r] = [shop, old, collected (mode), current] — same row the PDF prints.
  Widget _collCard(List<String> r, {bool total = false}) {
    Widget cell(String label, String value, Color c) {
      final i = value.indexOf(' (');
      final amount = i < 0 ? value : value.substring(0, i);
      final mode = i < 0 ? null : value.substring(i + 1); // "(Cash)"
      return Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 11, color: kTextSub)),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text(amount, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c))),
        if (mode != null)
          Text(mode, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kTextSub)),
      ]));
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: total ? kNavy.withValues(alpha: 0.05) : kSurface,
        borderRadius: BorderRadius.circular(kRadiusCard),
        border: Border.all(color: kBorderLight),
        boxShadow: total ? null : kCardShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(r[0], style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kNavy)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          cell('Old Balance',     r[1], kTextSub),
          cell('Collected',       r[2], Colors.green.shade700),
          cell('Current Balance', r[3], Colors.red.shade700),
        ]),
      ]),
    );
  }

    /// Collection report: type-to-search Retailer filter.
  /// Tap → search sheet; ✕ clears back to All Retailers.
  Widget _collectionRetailerField() {
    final name = _retailerId == null
        ? null
        : _retailers.firstWhere((r) => r['id'] == _retailerId, orElse: () => const {})['shop_name'] as String?;
    return InkWell(
      onTap: () async {
        final picked = await showModalBottomSheet<String>(
          context: context, isScrollControlled: true, useRootNavigator: true,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          builder: (_) => _RetailerSearchSheet(retailers: _retailers, selectedId: _retailerId),
        );
        if (picked == null || !mounted) return;
        setState(() => _retailerId = picked);
        _load();
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Retailer', isDense: true,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          suffixIcon: _retailerId == null
              ? const Icon(Icons.search, size: 18)
              : IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'All Retailers',
                  onPressed: () { setState(() => _retailerId = null); _load(); },
                ),
        ),
        child: Text(name ?? 'All Retailers', overflow: TextOverflow.ellipsis),
      ),
    );
  }

  // ═══ RETAILER PURCHASE: sales-sheet pieces (agent, bold date, totals) ═══
  String get _selectedAgentName {
    if (_agentId == null) return 'All Agents';
    final a = _agents.firstWhere((x) => x['id'] == _agentId, orElse: () => const {});
    return (a['name'] as String?) ?? 'All Agents';
  }

  /// Purchased KGS = DC net kg (adjusted when set), same dates and same agent as the report.
  /// Retailer Purchase bird types: the filter list, the bird-type-wise rows
  /// and (when a bird type is picked) the report tables for that bird type.
  /// null when it can't load — the report then shows as before, unfiltered.
  Future<Map<String, dynamic>?> _fetchBirdTypes(String tid) async {
    try {
      final res = await _c.rpc('get_retailer_purchase_bird_types', params: {
        'p_trader_id': tid,
        'p_from_date': DateFormat('yyyy-MM-dd').format(_from),
        'p_to_date':   DateFormat('yyyy-MM-dd').format(_to),
        if (_agentId != null) 'p_agent_id': _agentId,
        if (_retailerId != null) 'p_retailer_id': _retailerId,
        if (_rpBirdTypeId != null) 'p_bird_type_id': _rpBirdTypeId,
      }).timeout(const Duration(seconds: 20));
      return (res as Map?)?.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  /// Name of the picked bird type (null = all bird types).
  String? get _rpBirdTypeName {
    if (_rpBirdTypeId == null) return null;
    final t = _rpBirdTypes.where((b) => b['id'] == _rpBirdTypeId);
    return t.isEmpty ? null : t.first['name'] as String?;
  }

  // Bird type chips: All + every bird type sold in the selected dates.
  Widget _rpBirdTypeFilter() {
    if (_rpBirdTypes.isEmpty && _rpBirdTypeId == null) return const SizedBox.shrink();
    const palette = [
      Color(0xFF1565C0), Color(0xFF2E7D32), Color(0xFFE65100), Color(0xFF6A1B9A),
      Color(0xFF00838F), Color(0xFFAD1457), Color(0xFF5D4037), Color(0xFF283593),
    ];
    Widget chip(String label, String? id, Color color) {
      final sel = _rpBirdTypeId == id;
      return ChoiceChip(
        label: Text(label),
        selected: sel,
        showCheckmark: false,
        selectedColor: color,
        backgroundColor: color.withValues(alpha: 0.08),
        side: BorderSide(color: color.withValues(alpha: sel ? 1 : 0.35)),
        labelStyle: TextStyle(
            fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : color),
        onSelected: (_) {
          if (_rpBirdTypeId == id) return;
          setState(() => _rpBirdTypeId = id);
          _load();
        },
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(kSpMd, kSpMd, kSpMd, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('BIRD TYPE', style: kTypeCaption),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          chip('All', null, kNavy),
          for (var i = 0; i < _rpBirdTypes.length; i++)
            chip(_rpBirdTypes[i]['name'] as String? ?? '—',
                _rpBirdTypes[i]['id'] as String?, palette[i % palette.length]),
        ]),
      ]),
    );
  }

  Future<double?> _fetchPurchasedKg(String tid) async {
    // Read straight from the DCs (by DC date), so open shifts count too. The
    // agent comes from the DC's batch.
    try {
      var q = _c
          .from('delivery_challans')
          .select('net_weight,dc_adjusted_weight,delivery_batches!inner(delivery_agent_id)')
          .eq('trader_id', tid)
          .gte('dc_date', DateFormat('yyyy-MM-dd').format(_from))
          .lte('dc_date', DateFormat('yyyy-MM-dd').format(_to));
      if (_agentId != null) q = q.eq('delivery_batches.delivery_agent_id', _agentId!);
      // DCs are recorded at the main bird type (e.g. Broiler), the same level
      // as the bird type filter.
      if (_rpBirdTypeId != null) q = q.eq('product_id', _rpBirdTypeId!);
      final rows = await q.timeout(const Duration(seconds: 20));
      return (rows as List).fold<double>(0, (sum, r) {
        final m = r as Map;
        final kg = (m['dc_adjusted_weight'] as num?) ?? (m['net_weight'] as num?) ?? 0;
        return sum + kg.toDouble();
      });
    } catch (_) {
      return null; // report still loads; the block shows "—"
    }
  }

  /// Wt. Loss % = the Shrinkage report's average loss % (same dates and agent).
  Future<double?> _fetchShrinkageLossPct(String tid) async {
    try {
      final res = await _c.rpc('get_report_data', params: {
        'p_trader_id': tid,
        'p_from_date': DateFormat('yyyy-MM-dd').format(_from),
        'p_to_date':   DateFormat('yyyy-MM-dd').format(_to),
        'p_report':    'shrinkage',
        if (_agentId != null) 'p_agent_id': _agentId,
      }).timeout(const Duration(seconds: 20));
      final s = ((res as Map?)?['summary'] as Map?) ?? const {};
      // Exactly the Shrinkage report's Avg Loss % (0 when it has no closed
      // shifts for these dates, as on the Shrinkage screen).
      return (s['avg_loss_pct'] as num?)?.toDouble() ?? 0;
    } catch (_) {
      return null; // couldn't load → "—"
    }
  }

  // Same helper the PDFs use, so screen and PDF always agree.
  List<ReportSummaryItem> _rpSheetItems() => ReportPdfGenerator.retailerPurchaseSheetSummary(
    agentName: _selectedAgentName,
    purchasedKg: _rpPurchasedKg,
    soldKg: _rows('retailers').fold<double>(0, (sum, r) => sum + _d(r, 'total_kg')),
    lossPct: _rpLossPct,
    birdType: _rpBirdTypeName,
    byType: _rpByType,
  );

  // Top block: AGENT (left), DATE in bold (right).
  Widget _rpSheetHeader() {
    final f = DateFormat('dd/MM/yyyy');
    final date = DateUtils.isSameDay(_from, _to) ? f.format(_to) : '${f.format(_from)} - ${f.format(_to)}';
    return Container(
      margin: const EdgeInsets.fromLTRB(kSpMd, kSpMd, kSpMd, 0),
      padding: const EdgeInsets.all(kSpMd),
      decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(kRadiusCard),
          border: Border.all(color: kBorderLight)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('AGENT', style: kTypeCaption),
          const SizedBox(height: 2),
          Text(_selectedAgentName,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kNavy),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ])),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('DATE', style: kTypeCaption),
          const SizedBox(height: 2),
          Text(date, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: kNavy)),
        ]),
      ]),
    );
  }

  // Bottom block: Purchased / Sold / Balance / Wt Loss %.
  Widget _rpSheetTotals(List<ReportSummaryItem> items) {
    String v(String label) => items.firstWhere((i) => i.label == label).value;
    Widget line(String label, String value, {bool rule = false, bool strong = false}) => Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
          border: rule ? const Border(bottom: BorderSide(color: kBorder)) : null),
      child: Row(children: [
        Expanded(child: Text(label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kTextSub))),
        Text(value,
            style: TextStyle(fontSize: strong ? 18 : 15, fontWeight: FontWeight.w900, color: kNavy)),
      ]),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(kSpMd, kSpMd, kSpMd, 0),
      padding: const EdgeInsets.symmetric(horizontal: kSpMd, vertical: kSpSm),
      decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(kRadiusCard),
          border: Border.all(color: kBorderLight)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        line('PURCHASED KGS', v('Purchased KGS')),
        line('SOLD KGS', v('Sold KGS'), rule: true),
        line('BALANCE KGS', v('Balance KGS'), rule: true),
        line('WT LOSS IN %', v('Wt Loss in %'), strong: true),
        const SizedBox(height: 4),
        const Text('Purchased KGS = DC net kg for the selected dates/agent. Sold KGS = total kg of the tables above. Wt Loss % = loss of the closed shifts whose DCs fall in these dates (Shrinkage figures; per bird type from its stock entries).',
            style: kTypeCaption),
      ]),
    );
  }
  // ═══════════════════════════════════════════════════════════════════════════
  // 10. RETAILER PURCHASE
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rRetailerPurchase() {
    final s = _s(); final ret = _rows('retailers'); final day = _rows('daily');
    final sheet = _rpSheetItems();
    // Bird type picked: collected / outstanding can't be split by bird type.
    final byBird = _data?['bird_filtered'] == true;
    String money(Map r, String k) => byBird ? '—' : Fmt.amount(_d(r, k));
    return _scroll([
      _rpSheetHeader(),
      _rpBirdTypeFilter(),
      _kpiGrid([
        _kpi2('Orders',    '${_i(s,"total_orders")}',                              Colors.blue,   Icons.shopping_cart_outlined),
        _kpi2('Total kg',  _d(s,"total_kg").toStringAsFixed(0),               Colors.teal,   Icons.scale_outlined),
        _kpi2('Billed',    Fmt.amount(_d(s,'total_billed')),                       Colors.indigo, Icons.receipt_outlined),
        _kpi2('Pending',   money(s, 'total_pending'),                              Colors.orange, Icons.pending_outlined),
      ]),
      if (_rpByType.isNotEmpty) ...[
        _sec('BY BIRD TYPE'),
        () {
          final t = ReportPdfGenerator.retailerPurchaseBirdTypeTable(_rpByType,
              totalLossPct: _rpLossPct);
          return _tbl(t.headers, t.rows, tots: t.totals, hi: t.highlightColumns,
              columnFlex: t.columnFlex);
        }(),
      ],
      if (ret.isNotEmpty) ...[
        _sec('BY RETAILER'),
        _tbl(['Shop','Dc.No','Phone','Orders','Birds','Total kg','Avg Wt','Rate','Billed','Collected','Outstanding'],
            ret.map((r)=>[_str(r,'shop_name'),(r['doc_nos'] as String?) ?? '',_str(r,'phone'),'${_i(r,"orders")}',
              '${_i(r,"total_birds")}',(_d(r,"total_kg").toStringAsFixed(0)),
              _i(r,'total_birds') > 0 ? (_d(r,'total_kg') / _i(r,'total_birds')).toStringAsFixed(3) : '',
              ReportPdfGenerator.retailerPurchaseRate(r),
              Fmt.amount(_d(r,'billed')),
              money(r,'collected'),money(r,'outstanding')]).toList(),
            tots: [
              'TOTAL',
              '',
              '',
              '${ret.fold<int>(0, (sum, r) => sum + _i(r, "orders"))}',
              '${ret.fold<int>(0, (sum, r) => sum + _i(r, "total_birds"))}',
              (ret.fold<double>(0, (sum, r) => sum + _d(r, "total_kg")).toStringAsFixed(0)),
              '',
              '',
              Fmt.amount(ret.fold<double>(0, (sum, r) => sum + _d(r, 'billed'))),
              byBird ? '—' : Fmt.amount(ret.fold<double>(0, (sum, r) => sum + _d(r, 'collected'))),
              byBird ? '—' : Fmt.amount(ret.fold<double>(0, (sum, r) => sum + _d(r, 'outstanding'))),
            ],
            hi:[10],
            // Print/PDF: the sales sheet (agent, bold date, totals block) with
            // its own columns: S.No, Dc.No, Shop, Birds, Kgs, Rate, Amount, Remarks.
            summary: sheet,
            printVersion: ReportPdfGenerator.retailerPurchasePrintTable(ret, shopTypes: _rpShopTypes)),
      ],
      _sec('ORDER HISTORY'),
      _tbl(['Date','Shop','kg','Birds','Rate','Billed','Collected'],
          day.map((d)=>[_fd(d['order_date']),_sh(_str(d,'shop_name'),10),
            (_d(d,"kg").toStringAsFixed(0)),'${_i(d,"birds")}',
            (_d(d,"rate").toStringAsFixed(2)),Fmt.amount(_d(d,'billed')),money(d,'collected')]).toList(),
          hi:[5]),
      _rpSheetTotals(sheet),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 18. CUSTOMER LEDGER  (Reports → Ledger → Customer Ledger)
  //
  // Deliberately built the exact same way as _rRetailerPurchase() above:
  // _kpiGrid for summary cards, _sec for the section label, _tbl() for the
  // table — which gives this report the identical Card/Table toggle,
  // PDF/Excel/Print/Share toolbar, responsive table, and styling every
  // other report already has, with zero new UI code. Only the summary
  // cards and the table's columns are report-specific.
  //
  // Data source: get_retailer_statement() RPC (see _load()'s isCustomerLedger
  // branch) — the same RPC the Retailer Statement screen uses. Row
  // flattening (multi-product invoice splitting, interpolated balance) is
  // shared with the PDF generator via CustomerLedgerRowBuilder, so the
  // on-screen table and the exported PDF can never disagree.
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rCustomerLedger() {
    if (_data == null) return const EmptyState(icon: Icons.receipt_long_outlined, message: 'No data for the selected range');

    final header = (_data!['header'] as Map?)?.cast<String, dynamic>() ?? {};
    final opening = (_data!['opening_balance'] as num?)?.toDouble() ?? 0;
    final closing = (_data!['closing_balance'] as num?)?.toDouble() ?? 0;
    final s = _s();

    // Same shared builder the PDF uses (CustomerLedgerTableData.from) — the
    // on-screen table and every exported PDF are guaranteed to show
    // identical headers/rows/totals text.
    final t = CustomerLedgerTableData.from(_ledgerData!);

    return _scroll([
      _kpiGrid([
        _kpi2('Opening Bal.', Fmt.amount(opening), Colors.blueGrey, Icons.account_balance_outlined),
        _kpi2('Total Sales',  Fmt.amount(_d(s, 'total_invoiced')), const Color(0xFFE65100), Icons.receipt_outlined),
        _kpi2('Collected',    Fmt.amount(_d(s, 'total_collections')), Colors.green, Icons.payments_outlined),
        _kpi2('Closing Bal.', Fmt.amount(closing), closing > 0 ? Colors.red : Colors.green, Icons.account_balance_wallet_outlined),
      ]),
      _sec('${(header['retailer_name'] as String?) ?? 'Customer'} — LEDGER'),
      _tbl(
          t.headers,
          t.rows,
          tots: t.totals,
          hi: const [CustomerLedgerTableData.balanceColumn],
          customerIdentity: CustomerReportIdentity(
            customerName: header['retailer_name'] as String? ?? 'Customer',
            area: header['retailer_area'] as String?,
            periodLabel: '${DateFormat("d MMM yyyy").format(_from)} - ${DateFormat("d MMM yyyy").format(_to)}',
          ),
          customerLedgerData: _ledgerData),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // DAILY REPORT  (one customer, one row per day)
  //
  // Table is built by ReportPdfGenerator.dailyReportTable — the same result
  // feeds the screen (Card/Table), the table's PDF/Print/Share buttons, and
  // the AppBar PDF/Share buttons, so they always match.
  //   Day 1 Old Balance = opening balance; Day N Old Balance = Day N-1
  //   Current Balance. Cash Collected / Sales Amount show 0 on days with none.
  // ═══════════════════════════════════════════════════════════════════════════
  DailyReportResult? _dailyReportResult() {
    final st = (_data?['statement'] as Map?)?.cast<String, dynamic>();
    if (st == null) return null;
    final shop = _retailers.firstWhere((r) => r['id'] == _retailerId,
        orElse: () => const {})['shop_name'] as String?;
    return ReportPdfGenerator.dailyReportTable(
      statement: st,
      salesLines: List<Map<String, dynamic>>.from(_data?['sales_lines'] as List? ?? const []),
      fromDate: _from,
      toDate: _to,
      shopName: shop,
    );
  }

  Widget _rDailyReport() {
    final r = _dailyReportResult();
    if (r == null) {
      return const EmptyState(icon: Icons.event_note_outlined, message: 'No data for the selected range');
    }
    final ds = r.dataSet;
    return _scroll([
      _kpiGrid([
        _kpi2('Old Balance',  Fmt.amount(r.opening),   Colors.blueGrey,         Icons.history_outlined),
        _kpi2('Collected',    Fmt.amount(r.collected), Colors.green,            Icons.payments_outlined),
        _kpi2('Sales',        Fmt.amount(r.sales),     const Color(0xFFE65100), Icons.receipt_outlined),
        _kpi2('Current Bal.', Fmt.amount(r.closing),   r.closing > 0 ? Colors.red : Colors.green,
            Icons.account_balance_wallet_outlined),
      ]),
      _kpiGrid([
        _kpi2('Birds',  '${r.birds}',                    const Color(0xFF283593), Icons.egg_outlined),
        _kpi2('Weight', '${r.kg.toStringAsFixed(3)} kg', Colors.teal,             Icons.scale_outlined),
      ]),
      _sec('${ds.customerIdentity?.customerName ?? 'Customer'} — DAY-WISE'),
      _tbl(ds.headers, ds.rows,
          tots: ds.totals,
          hi: ds.highlightColumns,
          customerIdentity: ds.customerIdentity,
          columnFlex: ds.columnFlex),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // WEEKLY REPORT  (one customer, one row per 7-day block from the From date)
  //
  // Same data as the Daily Report; table built by
  // ReportPdfGenerator.weeklyReportTable for screen, PDF and Share alike.
  // ═══════════════════════════════════════════════════════════════════════════
  WeeklyReportResult? _weeklyReportResult() {
    final st = (_data?['statement'] as Map?)?.cast<String, dynamic>();
    if (st == null) return null;
    final shop = _retailers.firstWhere((r) => r['id'] == _retailerId,
        orElse: () => const {})['shop_name'] as String?;
    return ReportPdfGenerator.weeklyReportTable(
      statement: st,
      salesLines: List<Map<String, dynamic>>.from(_data?['sales_lines'] as List? ?? const []),
      fromDate: _from,
      toDate: _to,
      shopName: shop,
      monthly: _sel.key == 'monthly_report',
    );
  }

  Widget _rWeeklyReport() {
    final r = _weeklyReportResult();
    if (r == null) {
      return const EmptyState(icon: Icons.date_range_outlined, message: 'No data for the selected range');
    }
    final ds = r.dataSet;
    return _scroll([
      _kpiGrid([
        _kpi2('Opening',     Fmt.amount(r.opening), Colors.blueGrey,         Icons.history_outlined),
        _kpi2('Bill Amount', Fmt.amount(r.bill),    const Color(0xFFE65100), Icons.receipt_outlined),
        _kpi2('Receipt',     Fmt.amount(r.receipt), Colors.green,            Icons.payments_outlined),
        _kpi2('Closing',     Fmt.amount(r.closing), r.closing > 0 ? Colors.red : Colors.green,
            Icons.account_balance_wallet_outlined),
      ]),
      _kpiGrid([
        _kpi2('Kgs', '${r.kg.toStringAsFixed(3)} kg', Colors.teal, Icons.scale_outlined),
      ]),
      _sec('${ds.customerIdentity?.customerName ?? 'Customer'} — ${_sel.key == 'monthly_report' ? 'MONTH-WISE' : 'WEEK-WISE'}'),
      _tbl(ds.headers, ds.rows,
          tots: ds.totals,
          hi: ds.highlightColumns,
          customerIdentity: ds.customerIdentity,
          columnFlex: ds.columnFlex),
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 11. PROFITABILITY
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rProfitability() {
    final s = _s(); final day = _rows('daily');
    final rev = _d(s,'revenue'); final pur = _d(s,'purchase_cost');
    final exp = _d(s,'expenses'); final shL = _d(s,'shrinkage_loss'); final morL = _d(s,'mortality_loss');
    final net = rev-pur-exp-shL-morL;
    final margin = rev>0 ? net/rev*100 : 0.0;
    return _scroll([
      _banner(
          'This report uses a dc_date-based cost model for margin analysis. '
              'For the official Profit figure, use the P&L Statement.',
          _cBusiness),
      const SizedBox(height: 4),
      Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard), border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
          child: Column(children: [
            _hdr('Profit & Loss', Icons.trending_up_outlined, kSuccess),
            _plR('Revenue',            rev,  Colors.green,           '+'),
            _plR('Purchase Cost',      pur,  Colors.blue,            '-'),
            _plR('Operating Expenses', exp,  Colors.orange,          '-'),
            _plR('Shrinkage Loss',     shL,  const Color(0xFF6A1B9A),'-'),
            _plR('Mortality Loss',     morL, Colors.red,             '-'),
            Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                    color: net>=0?Colors.green.shade50:Colors.red.shade50,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15))),
                child: Row(children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('= Net Profit', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900,
                        color: net>=0?Colors.green:Colors.red)),
                    Text('${margin.toStringAsFixed(1)}% margin',
                        style: TextStyle(fontSize: 13, color: net>=0?Colors.green:Colors.red)),
                  ]),
                  const Spacer(),
                  Text(Fmt.amount(net), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900,
                      color: net>=0?Colors.green:Colors.red)),
                ])),
          ])),
      _sec('DAILY P&L'),
      _tbl(['Date','Revenue','Purchase','Expenses','Gross Profit'],
          day.map((d){
            final r2=_d(d,'revenue');final p2=_d(d,'purchase_cost');final e2=_d(d,'expenses');
            return [_fd(d['dt']),Fmt.amount(r2),Fmt.amount(p2),Fmt.amount(e2),Fmt.amount(r2-p2-e2)];
          }).toList(), hi:[4]),
    ]);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // REUSABLE TABLE — larger text for 40+ readability
  // ─────────────────────────────────────────────────────────────────────────
  // Every one of the 17 report renderers below calls this ONE function with
  // its heads/rows/totals — so wiring it to the shared ReportDataSet +
  // ReportTableBlock here gives every report Card View, Table View, and a
  // PDF/Share/Print actions bar simultaneously, from one place, with zero
  // changes needed at any call site. This is the fix for the Reports module
  // audit duplicate-table-logic finding (previously the on-screen table
  // and the PDF generator built two separate representations of the same
  // data — now both read the exact same ReportDataSet).
  // P3: wraps one of the 7 bespoke (pre-ReportDataSet) reports with the same
  // Card/Table toggle + export actions the _tbl()-based reports already
  // have. `cardView` is the report EXISTING widget (progress bars, per-
  // shift cards, etc.) — never replaced, only supplemented with a Table View
  // built from the same headers/rows fed into ReportDataSet.
  Widget _bespokeReport(Widget cardView, ReportDataSet ds) {
    final user = ref.read(appUserProvider).valueOrNull;
    final company = user?.companyName ?? 'DSR Chicken';
    bool busy = false;
    return StatefulBuilder(builder: (context, setLocal) {
      // Print Style — Color (default) or Black & White, chosen right
      // before PDF generation. A simple two-option dialog rather than a
      // persistent toggle, since most exports are Color and this keeps
      // the action bar itself completely unchanged (ReportActionsBar is
      // shared elsewhere in the app — its signature/behavior is untouched).
      Future<ReportPrintStyle?> pickPrintStyle() => showDialog<ReportPrintStyle>(
        context: context,
        builder: (dCtx) => SimpleDialog(
          title: const Text('Print Style'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dCtx, ReportPrintStyle.color),
              child: const Row(children: [
                Icon(Icons.palette_outlined, size: 18, color: kPrimary),
                SizedBox(width: 10),
                Text('Color'),
              ]),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dCtx, ReportPrintStyle.blackAndWhite),
              child: const Row(children: [
                Icon(Icons.contrast_outlined, size: 18, color: Colors.black87),
                SizedBox(width: 10),
                Text('Black & White'),
              ]),
            ),
          ],
        ),
      );

      Future<void> run(Future<void> Function() action) async {
        if (busy) return;
        setLocal(() => busy = true);
        try {
          await action();
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Export failed: ${e.toString().replaceAll("Exception:", "").trim()}')));
          }
        } finally {
          setLocal(() => busy = false);
        }
      }
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(children: [
            ReportViewToggle(
                mode: _bespokeMode,
                onChanged: (m) => setState(() => _bespokeMode = m)),
            const Spacer(),
            ReportActionsBar(
              busy: busy,
              onDownload: () async {
                final style = await pickPrintStyle();
                if (style == null) return;
                run(() => ReportPdfGenerator.generateFromDataSetAndShow(
                    context: context, dataSet: ds.copyWith(printStyle: style), companyName: company));
              },
              onShare: () async {
                final style = await pickPrintStyle();
                if (style == null) return;
                run(() => ReportPdfGenerator.shareFromDataSet(
                    dataSet: ds.copyWith(printStyle: style), companyName: company));
              },
              onPrint: () async {
                final style = await pickPrintStyle();
                if (style == null) return;
                run(() => ReportPdfGenerator.generateFromDataSetAndShow(
                    context: context, dataSet: ds.copyWith(printStyle: style), companyName: company));
              },
            ),
          ]),
        ),
        Expanded(
          child: _bespokeMode == ReportViewMode.card
              ? cardView
              : ReportTable(dataSet: ds),
        ),
      ]);
    });
  }

  Widget _tbl(List<String> heads, List<List<String>> rows, {
    List<String>? tots, List<int> hi=const[], int? warnC, double warnT=0,
    List<int>? cardPrimary, CustomerReportIdentity? customerIdentity,
    Map<String, dynamic>? customerLedgerData,
    // ★ Stock Point Management — optional footer/KPI summary shown above
    // the table in Card View AND in the PDF's summary section. Default
    // empty list — every existing call site is completely unaffected.
    List<ReportSummaryItem> summary = const [],
    // ★ Print readability fix — see report_pdf_generator.dart. Both
    // default off, so every existing call site's PDF is unaffected.
    bool landscape = false,
    List<double>? columnFlex,
    ReportDataSet? printVersion,
  }) {
    final user = ref.read(appUserProvider).valueOrNull;
    final company = user?.companyName ?? 'Rooster';
    final dataSet = ReportDataSet(
      title: _sel.label,
      headers: heads,
      rows: rows,
      fromDate: _from,
      toDate: _to,
      totals: tots,
      highlightColumns: hi,
      warnColumn: warnC,
      warnThreshold: warnT,
      cardPrimaryColumns: cardPrimary,
      customerIdentity: customerIdentity,
      customerLedgerData: customerLedgerData,
      summary: summary,
      landscape: landscape,
      columnFlex: columnFlex,
      printVersion: printVersion,
      // useBrandedFooter left at its default (false) — the Table/Toolbar
      // PDF always gets the plain footer; only the Header PDF (built
      // separately in report_pdf_generator.dart's _customerLedgerDataSet)
      // opts into the branded one, keeping the two independent as required.
    );
    return ReportTableBlock(
      key: ValueKey('${_sel.key}_${_from}_${_to}_${_tblCallIndex++}'),
      dataSet: dataSet,
      companyName: company,
      fromDate: _from,
      toDate: _to,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _exportPdf() async {
    if (_data == null) { showError(context, 'Load a report first'); return; }
    final user = ref.read(appUserProvider).valueOrNull;
    final company = user?.companyName ?? 'DSR Chicken';
    try {
      if (_sel.key == 'customer_ledger') {
        // Agent filter removed from Customer Ledger (Supervisor Filter
        // Enhancement) — agentFilterName is always null now. The param
        // itself is untouched on ReportPdfGenerator, so nothing else that
        // calls it is affected.
        await ReportPdfGenerator.generateCustomerLedgerReportAndShow(
          context: context,
          data: _ledgerData!,
          companyName: company,
          fromDate: _from,
          toDate: _to,
          agentFilterName: null,
        );
        return;
      }
      if (_sel.key == 'daily_report') {
        final r = _dailyReportResult();
        if (r == null) { showError(context, 'Pick a customer first'); return; }
        await ReportPdfGenerator.generateFromDataSetAndShow(
            context: context, dataSet: r.dataSet, companyName: company);
        return;
      }
      if (_sel.key == 'weekly_report' || _sel.key == 'monthly_report') {
        final r = _weeklyReportResult();
        if (r == null) { showError(context, 'Pick a customer first'); return; }
        await ReportPdfGenerator.generateFromDataSetAndShow(
            context: context, dataSet: r.dataSet, companyName: company);
        return;
      }
            if (_sel.key == 'collection') {
        await ReportPdfGenerator.generateAndShow(
          context:     context,
          reportData:  {..._data!, 'coll_modes': _collModes},
          reportLabel: _sel.label,
          companyName: company,
          fromDate:    _from,
          toDate:      _to,
        );
        return;
      }
            if (_sel.key == 'retailer_purchase') {
        await ReportPdfGenerator.generateAndShow(
          context:     context,
          reportData:  {..._data!, 'sheet_agent': _selectedAgentName, 'sheet_purchased_kg': _rpPurchasedKg, 'sheet_loss_pct': _rpLossPct, 'sheet_bird_type': _rpBirdTypeName, 'sheet_by_type': _rpByType, 'sheet_shop_types': _rpShopTypes},
          reportLabel: _sel.label,
          companyName: company,
          fromDate:    _from,
          toDate:      _to,
        );
        return;
      }
      await ReportPdfGenerator.generateAndShow(
        context:     context,
        reportData:  _data!,
        reportLabel: _sel.label,
        companyName: company,
        fromDate:    _from,
        toDate:      _to,
      );
    } catch (e) {
      if (mounted) showError(context, 'PDF Error: ${e.toString().replaceAll("Exception:","").trim()}');
    }
  }

  // Inline, expandable filters — replaces the old showModalBottomSheet.
  // Applies on change directly (no Apply/Clear dialog needed), matching
  // "avoid unnecessary dialogs" from the zero-learning-curve spec.
  Widget _buildInlineFilters() {
    if (_sel.key == 'inventory_ledger') {
      return Container(
        color: kSurface,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _ledgerProductId,
              isDense: true,
              decoration: const InputDecoration(
                  labelText: 'Product', isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
              items: [
                const DropdownMenuItem(value: null, child: Text('All Products')),
                ..._ledgerProducts.map((p) => DropdownMenuItem(
                    value: p['id'] as String, child: Text(p['name'] as String? ?? '—'))),
              ],
              onChanged: (v) { setState(() => _ledgerProductId = v); _load(); },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _ledgerMovementType,
              isDense: true,
              decoration: const InputDecoration(
                  labelText: 'Movement Type', isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
              items: [
                const DropdownMenuItem(value: null, child: Text('All Movement Types')),
                ..._kLedgerMovementTypes.map((t) => DropdownMenuItem(
                    value: t, child: Text(_label(t), overflow: TextOverflow.ellipsis))),
              ],
              onChanged: (v) { setState(() => _ledgerMovementType = v); _load(); },
            ),
          ),
        ]),
      );
    }
    // Daily Report reuses Customer Ledger's Supervisor + searchable Retailer
    // row. The Item filter and bulk-print buttons below still check
    // 'customer_ledger' directly, so they stay Customer-Ledger-only.
    final isCustomerLedgerFilters = _sel.key == 'customer_ledger' || _sel.key == 'daily_report' || _sel.key == 'weekly_report' || _sel.key == 'monthly_report';
    if (!isCustomerLedgerFilters && _agents.isEmpty && _retailers.isEmpty) return const SizedBox.shrink();
    if (isCustomerLedgerFilters && _supervisors.isEmpty && _retailers.isEmpty) return const SizedBox.shrink();
    return Container(
      color: kSurface,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (isCustomerLedgerFilters)
        // ── Customer Ledger — Supervisor Filter Enhancement ─────────────
        // Agent filter replaced with Supervisor (retailers.supervisor_id
        // narrows the retailer picker itself, not passed to the RPC —
        // see _load()'s isCustomerLedger branch and _customerLedgerRetailers
        // above). Retailer picker is now a searchable sheet, not a plain
        // dropdown — was already unwieldy at 5000 retailers even before
        // this change, and search is an explicit requirement here.
        // Every OTHER report below (the `else` branch) is byte-for-byte
        // unchanged.
          Row(children: [
            if (_supervisors.isNotEmpty)
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _supervisorId,
                  isDense: true,
                  decoration: const InputDecoration(
                      labelText: 'Supervisor', isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Supervisors')),
                    ..._supervisors.map((sv) => DropdownMenuItem(
                        value: sv['id'] as String, child: Text(sv['name'] as String? ?? '—'))),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _supervisorId = v;
                      // A retailer selected under the old scope may no
                      // longer be in the new supervisor's list — clear
                      // rather than silently keep an out-of-scope selection.
                      if (_retailerId != null &&
                          !_customerLedgerRetailers.any((r) => r['id'] == _retailerId)) {
                        _retailerId = null;
                      }
                    });
                    _load();
                  },
                ),
              ),
            if (_supervisors.isNotEmpty && _retailers.isNotEmpty) const SizedBox(width: 10),
            if (_retailers.isNotEmpty)
              Expanded(child: _retailerSearchField()),
          ])
        else
          Row(children: [
            if (_agents.isNotEmpty)
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _agentId,
                  isDense: true,
                  decoration: const InputDecoration(
                      labelText: 'Agent', isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Agents')),
                    ..._agents.map((a) => DropdownMenuItem(
                        value: a['id'] as String, child: Text(a['name'] as String? ?? '—'))),
                  ],
                  onChanged: (v) { setState(() => _agentId = v); _load(); },
                ),
              ),
            if (_agents.isNotEmpty && _retailers.isNotEmpty) const SizedBox(width: 10),
                        if (_retailers.isNotEmpty)
              Expanded(
                child: _sel.key == 'collection'
                    ? _collectionRetailerField()
                    : DropdownButtonFormField<String>(
                  initialValue: _retailerId,
                  isDense: true,
                  decoration: const InputDecoration(
                      labelText: 'Retailer', isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Retailers')),
                    ..._retailers.map((r) => DropdownMenuItem(
                        value: r['id'] as String, child: Text(r['shop_name'] as String? ?? '—'))),
                  ],
                  onChanged: (v) { setState(() => _retailerId = v); _load(); },
                ),
              ),
          ]),
        // ── Expense Report — Expense Type filter (All/Trip/Trader/
        // Fixed). Purely client-side: get_report_data's 'expense' branch
        // already returns every row across all 3 types; this just
        // narrows what _rExpense() renders from 'rows'/'category_
        // breakdown' — no reload, no new RPC param, so it applies
        // instantly.
        if (_sel.key == 'expense') ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _expenseType,
            isDense: true,
            decoration: const InputDecoration(
                labelText: 'Expense Type', isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
            items: const [
              DropdownMenuItem(value: null, child: Text('All')),
              DropdownMenuItem(value: 'trip', child: Text('Trip')),
              DropdownMenuItem(value: 'trader', child: Text('Trader')),
              DropdownMenuItem(value: 'fixed', child: Text('Fixed')),
            ],
            onChanged: (v) => setState(() => _expenseType = v),
          ),
        ],
        // ── Bulk Customer Ledger Print — Print All / Download All /
        // Select Retailers. Only shown for Customer Ledger, since bulk
        // printing every other report doesn't make sense (they're
        // trader-wide already, not retailer-scoped). Reuses the exact
        // same CustomerLedgerPrintBuilder design (logo/BILL TO/header/
        // table/calculations) as the single-retailer flow above — this
        // does not touch that flow at all. Now scoped to
        // _customerLedgerRetailers so Print All / Download All respect
        // the active Supervisor filter too.
        // ── Customer Ledger — Item filter (bird-wise). Lists the items in
        // the loaded ledger; picking one shows only that item's lines
        // (Opening/Closing Balance stay). Client-side, applies instantly.
        if (_sel.key == 'customer_ledger' && _ledgerItems.isNotEmpty) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: ValueKey('ledger-item-${_ledgerItems.join('|')}'),
            initialValue: _ledgerItems.contains(_ledgerItem) ? _ledgerItem : null,
            isDense: true,
            decoration: const InputDecoration(
                labelText: 'Item', isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
            items: [
              const DropdownMenuItem(value: null, child: Text('All Items')),
              ..._ledgerItems.map((i) => DropdownMenuItem(value: i, child: Text(i))),
            ],
            onChanged: (v) => setState(() => _ledgerItem = v),
          ),
        ],
        if (_sel.key == 'customer_ledger' && _customerLedgerRetailers.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildBulkLedgerActions(),
        ],
      ]),
    );
  }

  /// Tappable field styled like the other dropdowns; opens a search sheet
  /// scoped to _customerLedgerRetailers (i.e. already narrowed by the
  /// selected Supervisor, if any).
  Widget _retailerSearchField() {
    final selectedName = _retailerId == null
        ? null
        : _customerLedgerRetailers.firstWhere((r) => r['id'] == _retailerId, orElse: () => const {})['shop_name'] as String?;
    return InkWell(
      onTap: _showRetailerSearchSheet,
      child: InputDecorator(
        isEmpty: selectedName == null,
        decoration: const InputDecoration(
            labelText: 'Retailer', isDense: true,
            // Label always floats to the top (matches the Supervisor
            // dropdown beside it, which is never "empty" so its label
            // always floats) — without this, an empty InputDecorator
            // renders the label AND the hint in the same center slot,
            // which is what produced the overlapping "Retailer"/"Search
            // & select…" text.
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: 'Search & select…',
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            suffixIcon: Icon(Icons.search, size: 18)),
        child: selectedName != null ? Text(selectedName, overflow: TextOverflow.ellipsis) : null,
      ),
    );
  }

  Future<void> _showRetailerSearchSheet() async {
    final candidates = _customerLedgerRetailers;
    final picked = await showModalBottomSheet<String>(
      context: context, isScrollControlled: true, useRootNavigator: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _RetailerSearchSheet(retailers: candidates, selectedId: _retailerId),
    );
    if (picked == null || !mounted) return;
    setState(() => _retailerId = picked);
    _load();
  }

  Future<void> _runBulkAll(bool isPrint) async {
    final user = ref.read(appUserProvider).valueOrNull;
    // Scoped to _customerLedgerRetailers (not the full _retailers list) so
    // Print All / Download All respect the active Supervisor filter —
    // "only those 5 [retailers]" when a Supervisor with 5 assigned
    // retailers is selected. Agent is no longer a Customer Ledger filter,
    // so it's no longer threaded through here either.
    await runBulkPrintOrSaveAllFlow(
      context: context,
      allRetailers: _customerLedgerRetailers,
      isPrint: isPrint,
      companyName: user?.companyName ?? 'DSR Chicken',
      fromDate: _from,
      toDate: _to,
    );
  }

  Future<void> _runBulkSelect() async {
    final user = ref.read(appUserProvider).valueOrNull;
    // Same Supervisor-filtered scope as _runBulkAll — "Select Retailers"
    // only ever offers retailers already in scope of the active filter.
    await runBulkSelectRetailersFlow(
      context: context,
      allRetailers: _customerLedgerRetailers,
      companyName: user?.companyName ?? 'DSR Chicken',
      fromDate: _from,
      toDate: _to,
    );
  }

  Widget _buildBulkLedgerActions() {
    Widget btn(IconData icon, String label, VoidCallback onTap, {bool filled = false}) {
      return Expanded(
        child: filled
            ? ElevatedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 16, color: Colors.white),
          label: Text(label,
              style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis),
          style: ElevatedButton.styleFrom(
            backgroundColor: kNavy,
            padding: const EdgeInsets.symmetric(vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusCard)),
          ),
        )
            : OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 16, color: kNavy),
          label: Text(label,
              style: const TextStyle(fontSize: 12, color: kNavy, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: kNavy),
            padding: const EdgeInsets.symmetric(vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusCard)),
          ),
        ),
      );
    }

    return Row(children: [
      btn(Icons.print_outlined, 'Print All', () => _runBulkAll(true)),
      const SizedBox(width: 8),
      btn(Icons.download_outlined, 'Download All', () => _runBulkAll(false), filled: true),
      const SizedBox(width: 8),
      btn(Icons.checklist_outlined, 'Select Retailers', _runBulkSelect),
    ]);
  }

  Future<void> _shareReport() async {
    if (_data == null) { showError(context, 'No report to share'); return; }
    if (_sel.key == 'customer_ledger') {
      final user = ref.read(appUserProvider).valueOrNull;
      try {
        await ReportPdfGenerator.shareCustomerLedgerReport(
          data: _ledgerData!,
          companyName: user?.companyName ?? 'DSR Chicken',
          fromDate: _from,
          toDate: _to,
          agentFilterName: null,
        );
      } catch (e) {
        if (mounted) showError(context, e.toString().replaceAll('Exception: ', ''));
      }
      return;
    }
    if (_sel.key == 'daily_report' || _sel.key == 'weekly_report' || _sel.key == 'monthly_report') {
      final ds = _sel.key != 'daily_report'
          ? _weeklyReportResult()?.dataSet
          : _dailyReportResult()?.dataSet;
      if (ds == null) { showError(context, 'Pick a customer first'); return; }
      final user = ref.read(appUserProvider).valueOrNull;
      try {
        await ReportPdfGenerator.shareFromDataSet(
            dataSet: ds, companyName: user?.companyName ?? 'DSR Chicken');
      } catch (e) {
        if (mounted) showError(context, e.toString().replaceAll('Exception: ', ''));
      }
      return;
    }
    final buf = StringBuffer();
    buf.writeln('DSR Chicken - ${_sel.label}');
    buf.writeln('${DateFormat("d MMM yyyy").format(_from)} - ${DateFormat("d MMM yyyy").format(_to)}');
    buf.writeln('');
    if (_sel.key == 'profitability_breakdown') {
      final rows = List<Map<String,dynamic>>.from(_data?['rows'] as List? ?? []);
      buf.writeln('BY ${(_data?['dimension'] as String? ?? _profitDimension).toUpperCase()}');
      for (final r in rows) {
        final cost = r['total_cost'] as num?;
        buf.writeln('${_str(r,"group_label")}: ${Fmt.amount(_d(r,"net_revenue"))} revenue, '
            '${cost == null ? "cost pending" : Fmt.amount(cost.toDouble())} cost');
      }
    } else {
      final s = _s();
      s.forEach((k,v)=>buf.writeln('${k.replaceAll("_"," ").toUpperCase()}: $v'));
      if (_sel.key == 'retailer_purchase') {
        buf.writeln('');
        for (final i in _rpSheetItems()) { buf.writeln('${i.label}: ${i.value}'); }
      }
    }
    buf.writeln('');
    buf.writeln('Rooster Trader v2');
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (mounted) showSuccess(context, 'Report copied — paste in WhatsApp to share');
  }

  Future<void> _pickCustomRange() async {
    final r = await showDateRangePicker(context: context,
        firstDate: DateTime(2024), lastDate: DateTime.now(),
        initialDateRange: DateTimeRange(start: _from, end: _to));
    if (r != null && mounted) {
      setState((){_preset=DatePreset.custom; _from=r.start; _to=r.end;});
      _load();
    }
  }

  // ─── Micro-helpers ────────────────────────────────────────────────────────
  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 5 — PRICING ANALYTICS REPORTS
  // Data from get_pricing_analytics RPC
  // ═══════════════════════════════════════════════════════════════════════════

  // ── REPORT P1: Product Sales ─────────────────────────────────────────────
  Widget _rProductSales() {
    final summary  = List<Map<String,dynamic>>.from(_data?['summary'] as List? ?? []);
    final daily    = List<Map<String,dynamic>>.from(_data?['daily_trend'] as List? ?? []);
    final totalRev = summary.fold(0.0, (s, r) => s + _d(r, 'total_revenue'));
    final totalKg  = summary.fold(0.0, (s, r) => s + _d(r, 'total_kg'));
    final totalInv = summary.fold(0, (s, r) => s + _i(r, 'invoice_count'));

    final cardView = _scroll([
      _banner('Sales breakdown by product for the selected period.',
          const Color(0xFF1A237E)),
      const SizedBox(height: 4),
      _kpiGrid([
        _kpi('Total Revenue', Fmt.amount(totalRev), const Color(0xFF1A237E), Icons.currency_rupee),
        _kpi('Total Sold',    '${totalKg.toStringAsFixed(0)} kg', const Color(0xFF006064), Icons.scale_outlined),
      ]),
      const SizedBox(height: 12),

      if (summary.isEmpty)
        _banner('No invoiced sales in this period. Approve deliveries to see data.', Colors.orange)
      else ...[
        _sec('BY PRODUCT'),
        ...summary.map((p) {
          final rev    = _d(p, 'total_revenue');
          final kg     = _d(p, 'total_kg');
          final rate   = _d(p, 'avg_rate');
          final invCnt = _i(p, 'invoice_count');
          final pct    = totalRev > 0 ? rev / totalRev * 100 : 0.0;
          return Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(kRadiusCard),
              border: Border.all(color: kBorderLight),
              boxShadow: kCardShadow,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                      color: const Color(0xFF1A237E).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(kRadiusChip)),
                  child: Text(_str(p, 'product_name'),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF1A237E))),
                ),
                const Spacer(),
                Text('${pct.toStringAsFixed(1)}% of total',
                    style: const TextStyle(fontSize: 11, color: kTextSub)),
              ]),
              const SizedBox(height: 8),
              // Progress bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct / 100,
                  minHeight: 6,
                  backgroundColor: const Color(0xFF1A237E).withValues(alpha: 0.1),
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF1A237E)),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                _st('Revenue', Fmt.amount(rev)),
                _st('Weight', '${kg.toStringAsFixed(0)} kg'),
                _st('Avg Rate', '${Fmt.amount(rate)}/kg'),
                _st('Invoices', '$invCnt'),
              ]),
            ]),
          );
        }),
      ],

      if (daily.isNotEmpty) ...[
        _sec('DAILY TREND (Revenue)'),
        _dailyBar(daily, 'revenue', const Color(0xFF1A237E)),
      ],
    ]);

    final heads = ['Product','Revenue','Weight (kg)','Avg Rate','Invoices','% of Total'];
    final rows = summary.map((p) {
      final rev = _d(p,'total_revenue');
      final pct = totalRev > 0 ? rev/totalRev*100 : 0.0;
      return [_str(p,'product_name'), Fmt.amount(rev), _d(p,'total_kg').toStringAsFixed(1),
        Fmt.amount(_d(p,'avg_rate')), '${_i(p,'invoice_count')}', '${pct.toStringAsFixed(1)}%'];
    }).toList();
    final tots = ['Total', Fmt.amount(totalRev), totalKg.toStringAsFixed(1),
      Fmt.amount(totalKg>0?totalRev/totalKg:0), '$totalInv', '100%'];
    final ds = ReportDataSet(title: _sel.label, headers: heads, rows: rows, totals: tots,
        fromDate: _from, toDate: _to, highlightColumns: const [1]);
    return _bespokeReport(cardView, ds);
  }

  // ── REPORT P2: Zone Sales ─────────────────────────────────────────────────
  Widget _rZoneSales() {
    final byZone    = List<Map<String,dynamic>>.from(_data?['by_zone'] as List? ?? []);
    final byZoneProd= List<Map<String,dynamic>>.from(_data?['by_zone_product'] as List? ?? []);
    final totalRev  = byZone.fold(0.0, (s, r) => s + _d(r, 'total_revenue'));
    final totalKgZ  = byZone.fold(0.0, (s, r) => s + _d(r, 'total_kg'));

    final cardView = _scroll([
      _banner('Revenue breakdown by delivery zone.', const Color(0xFF006064)),
      const SizedBox(height: 4),
      _kpiGrid([
        _kpi('Total Revenue', Fmt.amount(totalRev), const Color(0xFF006064), Icons.currency_rupee),
        _kpi('Zones Active',  '${byZone.length}', const Color(0xFF00695C), Icons.map_outlined),
      ]),
      const SizedBox(height: 12),

      if (byZone.isEmpty)
        _banner('No zone data yet. Assign retailers to zones and approve deliveries.', Colors.orange)
      else ...[
        _sec('REVENUE BY ZONE'),
        ...byZone.map((z) {
          final rev  = _d(z, 'total_revenue');
          final kg   = _d(z, 'total_kg');
          final rate = _d(z, 'avg_rate');
          final pct  = totalRev > 0 ? rev / totalRev * 100 : 0.0;
          return Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard),
              border: Border.all(color: kBorderLight), boxShadow: kCardShadow,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 36, height: 36,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [kNavy, kNavyMid]),
                    borderRadius: BorderRadius.circular(kRadiusChip),
                  ),
                  child: Center(child: Text(
                    (_str(z, 'zone_code').length >= 3 ? _str(z, 'zone_code').substring(0, 3) : _str(z, 'zone_code')),
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: kGoldLight),
                  )),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(_str(z, 'zone_name'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: kNavy))),
                Text('${pct.toStringAsFixed(1)}%',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF006064))),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct / 100, minHeight: 6,
                  backgroundColor: const Color(0xFF006064).withValues(alpha: 0.1),
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF006064)),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                _st('Revenue', Fmt.amount(rev)),
                _st('Weight', '${kg.toStringAsFixed(0)} kg'),
                _st('Avg Rate', '${Fmt.amount(rate)}/kg'),
              ]),
            ]),
          );
        }),
        if (byZoneProd.isNotEmpty) ...[
          _sec('ZONE × PRODUCT BREAKDOWN'),
          ...byZoneProd.map((zp) => _sR(
            '${_str(zp, "zone_name")} · ${_str(zp, "product_name")}',
            '${Fmt.amount(_d(zp, "total_revenue"))} (${_d(zp, "total_kg").toStringAsFixed(0)} kg)',
            const Color(0xFF006064),
          )),
        ],
      ],
    ]);

    final heads = ['Zone','Revenue','Weight (kg)','Avg Rate','% of Total'];
    final rows = byZone.map((z) {
      final rev = _d(z,'total_revenue');
      final pct = totalRev > 0 ? rev/totalRev*100 : 0.0;
      return [_str(z,'zone_name'), Fmt.amount(rev), _d(z,'total_kg').toStringAsFixed(1),
        Fmt.amount(_d(z,'avg_rate')), '${pct.toStringAsFixed(1)}%'];
    }).toList();
    final tots = ['Total', Fmt.amount(totalRev), totalKgZ.toStringAsFixed(1),
      Fmt.amount(totalKgZ>0?totalRev/totalKgZ:0), '100%'];
    final ds = ReportDataSet(title: _sel.label, headers: heads, rows: rows, totals: tots,
        fromDate: _from, toDate: _to, highlightColumns: const [1]);
    return _bespokeReport(cardView, ds);
  }

  // ── REPORT P3: Discount Leakage ───────────────────────────────────────────
  Widget _rDiscountLeakage() {
    final s          = (_data?['summary'] as Map<String,dynamic>?) ?? {};
    final byRetailer = List<Map<String,dynamic>>.from(_data?['by_retailer'] as List? ?? []);
    final byProduct  = List<Map<String,dynamic>>.from(_data?['by_product']  as List? ?? []);
    final total      = _d(s, 'total_discount_given');
    final totalKg    = _d(s, 'total_kg_discounted');
    final avgPerKg   = _d(s, 'avg_discount_per_kg');
    final custCount  = _i(s, 'discount_customer_count');

    return _scroll([
      _banner(
          'Shows how much revenue was discounted via Flat Discount or Percentage Discount pricing. '
              'Only available for orders approved with the Phase 3+ engine.',
          const Color(0xFFBF360C)),
      const SizedBox(height: 4),
      _kpiGrid([
        _kpi('Total Discounted', Fmt.amount(total), const Color(0xFFBF360C), Icons.remove_circle_outline),
        _kpi('Avg / kg', '${Fmt.amount(avgPerKg)}/kg', Colors.deepOrange, Icons.straighten_outlined),
      ]),
      _kpiGrid([
        _kpi2('Kg Discounted', '${totalKg.toStringAsFixed(0)} kg', Colors.orange, Icons.scale_outlined),
        _kpi2('Customers',     '$custCount', Colors.brown, Icons.person_outline),
      ]),
      const SizedBox(height: 12),

      if (total == 0)
        _banner('No discount pricing detected in this period. Either no flat/pct discounts are active, '
            'or no deliveries were approved in this range.', Colors.green)
      else ...[
        if (byRetailer.isNotEmpty) ...[
          _sec('BY CUSTOMER'),
          ...byRetailer.map((r) => Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard),
              border: Border.all(color: kBorderLight),
            ),
            child: Row(children: [
              Container(width: 4, height: 28,
                  color: const Color(0xFFBF360C).withValues(alpha: 0.6),
                  margin: const EdgeInsets.only(right: 10)),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_str(r, 'shop_name'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: kNavy)),
                Text('${_d(r, "total_kg").toStringAsFixed(0)} kg · ${Fmt.amount(_d(r, "avg_per_kg"))}/kg avg',
                    style: const TextStyle(fontSize: 11, color: kTextSub)),
              ])),
              Text('−${Fmt.amount(_d(r, "discount_given"))}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFFBF360C))),
            ]),
          )),
        ],
        if (byProduct.isNotEmpty) ...[
          _sec('BY PRODUCT'),
          ...byProduct.map((p) => _sR(
            _str(p, 'product_name'),
            '−${Fmt.amount(_d(p, "discount_given"))} (${_d(p, "total_kg").toStringAsFixed(0)} kg)',
            const Color(0xFFBF360C),
          )),
        ],
      ],
    ]);
  }

  // ── REPORT P4: Rate Source Breakdown ─────────────────────────────────────
  Widget _rRateSource() {
    final bySource  = List<Map<String,dynamic>>.from(_data?['by_source'] as List? ?? []);
    final totalRev  = (_data?['total_revenue'] as num?)?.toDouble() ?? 0;

    const sourceColors = <String, Color>{
      'Customer Adjustment': Color(0xFF059669),
      'Contract':            Color(0xFF7C3AED),
      'Fixed Customer':      Color(0xFF2563EB),
      'Zone Rate':           kNavy,
      'Default Rate':        Color(0xFF374151),
    };

    return _scroll([
      _banner(
          'Shows what percentage of your revenue came from each pricing tier: '
              'Customer Adjustment, Zone Rate, or Default Rate.',
          const Color(0xFF4527A0)),
      const SizedBox(height: 4),
      _kpiGrid([
        _kpi('Total Revenue', Fmt.amount(totalRev), const Color(0xFF4527A0), Icons.currency_rupee),
        _kpi('Rate Sources',  '${bySource.length}', _cSales, Icons.auto_fix_high_outlined),
      ]),
      const SizedBox(height: 12),

      if (bySource.isEmpty)
        _banner('No invoiced data in this period.', Colors.orange)
      else ...[
        _sec('REVENUE BY RATE SOURCE'),
        ...bySource.map((src) {
          final label  = _str(src, 'source_label');
          final rev    = _d(src, 'total_revenue');
          final kg     = _d(src, 'total_kg');
          final pct    = _d(src, 'pct_of_total');
          final color  = sourceColors[label] ?? const Color(0xFF374151);

          return Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(kRadiusCard),
              border: Border.all(color: color.withValues(alpha: 0.2)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(kRadiusChip)),
                  child: Text(label, style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800, color: color)),
                ),
                const Spacer(),
                Text('${pct.toStringAsFixed(1)}%',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (pct / 100).clamp(0.0, 1.0), minHeight: 8,
                  backgroundColor: color.withValues(alpha: 0.1),
                  valueColor: AlwaysStoppedAnimation(color),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                _st('Revenue', Fmt.amount(rev)),
                _st('Weight', '${kg.toStringAsFixed(0)} kg'),
                _st('Avg Rate', totalRev > 0 && kg > 0
                    ? '${Fmt.amount(rev / kg)}/kg' : '—'),
              ]),
            ]),
          );
        }),
      ],
    ]);
  }

  // ── REPORT P5: Enhanced Profitability ─────────────────────────────────────
  Widget _rProfitabilityEnhanced() {
    final s        = (_data?['summary'] as Map<String,dynamic>?) ?? {};
    final byProd   = List<Map<String,dynamic>>.from(_data?['by_product']  as List? ?? []);
    final daily    = List<Map<String,dynamic>>.from(_data?['daily_trend'] as List? ?? []);

    final revenue     = _d(s, 'revenue');
    final cost        = _d(s, 'purchase_cost');
    final expenses    = _d(s, 'expenses');
    final grossMargin = _d(s, 'gross_margin');
    final marginPct   = _d(s, 'gross_margin_pct');
    final netProfit   = _d(s, 'net_profit');
    final avgSell     = _d(s, 'avg_sell_rate');
    final avgBuy      = _d(s, 'avg_buy_rate');
    final discGiven   = _d(s, 'discount_given');
    final premEarned  = _d(s, 'premium_earned');
    final netPricingImpact = _d(s, 'net_pricing_impact');

    return _scroll([
      _banner(
          'This report uses invoice-date average-cost margin analysis with '
              'discount/premium tracking. For the official Profit figure, use '
              'the P&L Statement.',
          _cFinancial),
      const SizedBox(height: 4),
      _banner('Full profitability including purchase cost, expenses, discount leakage & premium earned.',
          const Color(0xFF1B5E20)),
      const SizedBox(height: 4),

      // Revenue vs Cost KPIs
      _kpiGrid([
        _kpi('Revenue',      Fmt.amount(revenue),     const Color(0xFF1B5E20), Icons.trending_up_outlined),
        _kpi('Purchase Cost',Fmt.amount(cost),         const Color(0xFFBF360C), Icons.shopping_cart_outlined),
      ]),
      _kpiGrid([
        _kpi('Gross Margin', Fmt.amount(grossMargin),
            grossMargin >= 0 ? const Color(0xFF1B5E20) : kError, Icons.calculate_outlined),
        _kpi('Margin %',     '${marginPct.toStringAsFixed(1)}%',
            marginPct >= 10 ? kSuccess : marginPct >= 5 ? Colors.orange : kError,
            Icons.percent_outlined),
      ]),
      _kpiGrid([
        _kpi2('Expenses',   Fmt.amount(expenses),   Colors.orange,    Icons.receipt_long_outlined),
        _kpi2('Net Profit', Fmt.amount(netProfit),
            netProfit >= 0 ? kSuccess : kError, Icons.account_balance_wallet_outlined),
        _kpi2('Avg Sell', '${Fmt.amount(avgSell)}/kg', kNavy,           Icons.sell_outlined),
        _kpi2('Avg Buy',  '${Fmt.amount(avgBuy)}/kg',  Colors.brown,    Icons.shopping_bag_outlined),
      ]),

      // Pricing impact section
      if (discGiven > 0 || premEarned > 0) ...[
        _sec('PRICING ADJUSTMENTS IMPACT'),
        Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 0),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kSurface,
            borderRadius: BorderRadius.circular(kRadiusCard),
            border: Border.all(color: kBorderLight),
          ),
          child: Column(children: [
            if (discGiven > 0) _plR('Discount Given',    discGiven,       kError,   '−'),
            if (premEarned > 0)_plR('Premium Earned',    premEarned,      kSuccess, '+'),
            Container(height: 1, color: kBorderLight, margin: const EdgeInsets.symmetric(vertical: 6)),
            _plR('Net Pricing Impact', netPricingImpact.abs(),
                netPricingImpact >= 0 ? kSuccess : kError,
                netPricingImpact >= 0 ? '+' : '−'),
          ]),
        ),
      ],

      // Profitability note if no purchase data
      if (cost == 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: _banner('Purchase cost is ₹0 — add purchase entries to see full margin analysis.',
              Colors.orange),
        ),

      // By product
      if (byProd.isNotEmpty) ...[
        _sec('BY PRODUCT'),
        ...byProd.map((p) => Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
              color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard),
              border: Border.all(color: kBorderLight)),
          child: Row(children: [
            Container(width: 4, height: 28, color: const Color(0xFF1B5E20).withValues(alpha: 0.6),
                margin: const EdgeInsets.only(right: 10)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_str(p, 'product_name'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: kNavy)),
              Text('${_d(p, "total_kg").toStringAsFixed(0)} kg · ${Fmt.amount(_d(p, "avg_rate"))}/kg',
                  style: const TextStyle(fontSize: 11, color: kTextSub)),
            ])),
            Text(Fmt.amount(_d(p, 'total_revenue')),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF1B5E20))),
          ]),
        )),
      ],

      // Daily trend
      if (daily.isNotEmpty) ...[
        _sec('DAILY REVENUE TREND'),
        _dailyBar(daily, 'revenue', const Color(0xFF1B5E20)),
      ],
    ]);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 4 UI — PROFITABILITY BREAKDOWN
  // Data from get_profitability_breakdown RPC (Phase 3 backend, single
  // dimension-parameterized function). No accounting calculation lives here —
  // this only renders whatever rows the RPC returns for the selected dimension.
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _rProfitabilityBreakdown() {
    final rows = List<Map<String,dynamic>>.from(_data?['rows'] as List? ?? []);
    final dimension = _data?['dimension'] as String? ?? _profitDimension;
    // ★ FIXED: get_profitability_breakdown renamed total_revenue → gross_sales
    // and added net_revenue (post-credit-note) — this screen must read
    // net_revenue so returns actually reduce what's shown here, matching
    // every other fixed report.
    final totalRevenue = rows.fold(0.0, (s,r) => s + _d(r,'net_revenue'));
    final totalGrossSales = rows.fold(0.0, (s,r) => s + _d(r,'gross_sales'));
    final totalReturns = rows.fold(0.0, (s,r) => s + _d(r,'total_returns'));
    final pendingRows = rows.where((r) => _i(r,'lines_cost_pending') > 0).length;

    if (rows.isEmpty) {
      return _scroll([
        Padding(padding: const EdgeInsets.all(40),
            child: EmptyState(icon: Icons.pie_chart_outline,
                message: 'No invoiced sales for this $dimension in the selected period')),
      ]);
    }

    return _scroll([
      _banner('Profit Breakdown by $dimension — uses the same per-kg cost rate as the P&L statement, '
          'allocated proportionally per line. For the official Profit figure, use the P&L Statement.',
          _cFinancial),
      _kpiGrid([
        _kpi('Net Revenue', Fmt.amount(totalRevenue), const Color(0xFF004D40), Icons.currency_rupee),
        _kpi('${dimension[0].toUpperCase()}${dimension.substring(1)}s', '${rows.length}',
            const Color(0xFF00695C), Icons.list_alt_outlined),
      ]),
      if (totalReturns > 0)
        _kpiGrid([
          _kpi('Gross Sales', Fmt.amount(totalGrossSales), const Color(0xFF37474F), Icons.point_of_sale_outlined),
          _kpi('Returns', Fmt.amount(totalReturns), Colors.deepOrange, Icons.assignment_return_outlined),
        ]),
      if (pendingRows > 0)
        _banner('$pendingRows row${pendingRows == 1 ? '' : 's'} have batches not yet costed — '
            'their Cost/Profit/Margin show as "Pending".', Colors.orange),
      const SizedBox(height: 4),
      _sec('BY ${dimension.toUpperCase()}'),
      ...rows.map((r) {
        final rev = _d(r, 'net_revenue');
        final kg = _d(r, 'total_kg');
        final cost = r['total_cost'] as num?;
        final gp = r['gross_profit'] as num?;
        final margin = r['margin_pct'] as num?;
        final pending = _i(r, 'lines_cost_pending') > 0;
        final pct = totalRevenue > 0 ? rev / totalRevenue * 100 : 0.0;
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: kSurface, borderRadius: BorderRadius.circular(kRadiusCard),
              border: Border.all(color: kBorderLight), boxShadow: kCardShadow),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(_str(r, 'group_label'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: kNavy),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (pending)
                Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4)),
                    child: const Text('COST PENDING',
                        style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: Colors.orange))),
              const SizedBox(width: 6),
              Text('${pct.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 11, color: kTextSub)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: pct/100, minHeight: 6,
                    backgroundColor: const Color(0xFF004D40).withValues(alpha: 0.1),
                    valueColor: const AlwaysStoppedAnimation(Color(0xFF004D40)))),
            const SizedBox(height: 8),
            Row(children: [
              _st('Revenue', Fmt.amount(rev)),
              _st('kg', kg.toStringAsFixed(0)),
              _st('Cost', cost == null ? (pending ? 'Pending' : '₹0') : Fmt.amount(cost.toDouble())),
              _st('Profit', gp == null ? 'Pending' : Fmt.amount(gp.toDouble())),
              _st('Margin', margin == null ? '—' : '${margin.toStringAsFixed(1)}%'),
            ]),
          ]),
        );
      }),
    ]);
  }

  // ── Shared: compact daily bar chart (pure Flutter, no charting lib) ───────
  Widget _dailyBar(List<Map<String,dynamic>> daily, String key, Color color) {
    final vals = daily.map((d) => _d(d, key)).toList();
    final maxV = vals.isEmpty ? 1.0 : vals.reduce((a, b) => a > b ? a : b);
    if (maxV == 0) return const SizedBox.shrink();

    return Container(
      height: 90,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(kRadiusCard),
          border: Border.all(color: kBorderLight)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: daily.asMap().entries.map((e) {
          final v   = _d(e.value, key);
          final pct = maxV > 0 ? v / maxV : 0.0;
          final dateStr = _fd(e.value['dt'] ?? e.value['d']);
          final isLast  = e.key == daily.length - 1;
          return Expanded(child: Column(children: [
            Expanded(child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                width: double.infinity,
                height: (pct * 55).clamp(2.0, 55.0),
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                    color: isLast ? color : color.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(2))),
              ),
            )),
            const SizedBox(height: 2),
            if (daily.length <= 10 || e.key % 3 == 0)
              Text(dateStr,
                  style: const TextStyle(fontSize: 7, color: kTextHint),
                  textAlign: TextAlign.center)
            else
              const SizedBox(height: 8),
          ]));
        }).toList(),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  Map<String,dynamic> _s() => (_data?['summary'] as Map<String,dynamic>?)??{};
  List<Map<String,dynamic>> _rows(String k) => List<Map<String,dynamic>>.from(_data?[k] as List? ?? []);
  double _d(Map m, String k) => (m[k] as num?)?.toDouble()??0;
  int    _i(Map m, String k) => (m[k] as num?)?.toInt()??0;
  String _str(Map m, String k) => m[k] as String? ?? '—';
  String _sh(String s, int mx) => s.length>mx?'${s.substring(0,mx)}…':s;
  String _kg(Map m, String k) => _d(m,k).toStringAsFixed(0);
  String _fd(dynamic s) {
    if (s==null) return '—';
    try { return DateFormat('d MMM').format(DateTime.parse(s.toString())); }
    catch (_) { return s.toString().substring(0, min(10,s.toString().length)); }
  }

  Widget _scroll(List<Widget> c) => SingleChildScrollView(
      child: Column(children:[...c, const SizedBox(height: kBottomNavClearance)]));

  Widget _sec(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(kSpMd, kSpLg, kSpMd, kSpXs),
      child: Text(t, style: kTypeSectionTitle));

  // KPI grid — unchanged row layout (safe, no structural risk to the 17
  // existing call sites), but every card inside now reads from the shared
  // type scale and supports the primary/secondary distinction below.
  Widget _kpiGrid(List<Widget> cards) => Padding(
      padding: const EdgeInsets.fromLTRB(kSpMd, kSpSm, kSpMd, 0),
      child: Row(children: cards.expand((c)=>[c,const SizedBox(width: kSpSm)]).toList()..removeLast()));

  // Primary business KPIs (Revenue, Collection, Pending, Outstanding, ...):
  // larger number, whitespace-led — a thin left accent bar instead of a
  // full tinted border+shadow box, so the emphasis comes from typography
  // and space, not another container competing for attention.
  // Secondary operational KPIs (Birds, Net/Gross/Tare Weight): unchanged
  // compact tinted-box treatment, deliberately quieter than primary.
  //
  // Both use FittedBox to SHRINK large values to fit rather than truncate
  // them with an ellipsis — "avoid truncated values" applies to real
  // numbers (₹12,45,678 etc.), and ellipsis was the previous failure mode.
  Widget _kpi(String label, String value, Color c, IconData icon, {bool primary = false}) {
    if (primary) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: kSpMd, vertical: kSpSm),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: c, width: 3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: kTypeKpiLabel, maxLines: 1),
            const SizedBox(height: kSpXs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: kTypeKpiPrimary.copyWith(color: c), maxLines: 1),
            ),
          ]),
        ),
      );
    }
    return Expanded(child: Container(
        padding: const EdgeInsets.all(kSpMd),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(kRadiusCard),
            border: Border.all(color: c.withValues(alpha: 0.25))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: c),
          const SizedBox(height: kSpXs + 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: kTypeKpiSecondary.copyWith(color: c), maxLines: 1),
          ),
          const SizedBox(height: kSpXs / 2),
          Text(label, style: kTypeKpiLabel, maxLines: 1),
        ])));
  }

  Widget _kpi2(String label, String value, Color c, IconData icon) =>
      Expanded(child: Container(
          padding: const EdgeInsets.all(kSpSm + 2),
          decoration: BoxDecoration(color: c.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(kRadiusInner)),
          child: Column(children: [
            Icon(icon, size: 16, color: c),
            const SizedBox(height: kSpXs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: kTypeKpiSecondary.copyWith(color: c),
                  maxLines: 1, textAlign: TextAlign.center),
            ),
            Text(label, style: kTypeCaption, textAlign: TextAlign.center, maxLines: 1),
          ])));

  Widget _st(String label, String value) => Expanded(child: Column(children: [
    Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
    Text(label,  style: const TextStyle(fontSize: 10, color: kTextSub),
        textAlign: TextAlign.center),
  ]));

  Widget _banner(String text, Color c) => Container(
      margin: const EdgeInsets.fromLTRB(kSpMd, kSpMd, kSpMd, 0),
      padding: const EdgeInsets.all(kSpMd),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(kRadiusInner),
          border: Border.all(color: c.withValues(alpha: 0.3))),
      child: Row(children: [
        Icon(Icons.info_outline, size: 14, color: c), const SizedBox(width: kSpSm),
        Expanded(child: Text(text, style: kTypeCaption.copyWith(color: c, fontWeight: FontWeight.w600))),
      ]));

  Widget _hdr(String title, IconData icon, Color c) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.07),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(kRadiusCard))),
      child: Row(children: [
        Icon(icon, size: 16, color: c), const SizedBox(width: 8),
        Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: c)),
      ]));

  Widget _reconR(String label, String birds, String kg, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kBorder))),
      child: Row(children: [
        Container(width: 4, height: 20, color: c, margin: const EdgeInsets.only(right: 10)),
        Expanded(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c))),
        if (birds.isNotEmpty) Text(birds, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        if (birds.isNotEmpty && kg.isNotEmpty) const SizedBox(width: 12),
        if (kg.isNotEmpty) Text(kg, style: TextStyle(fontSize: 13, color: c, fontWeight: FontWeight.w700)),
      ]));

  Widget _sR(String label, String value, Color c) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Container(width: 4, height: 18, color: c, margin: const EdgeInsets.only(right: 8)),
        Text(label, style: TextStyle(fontSize: 13, color: c, fontWeight: FontWeight.w600)),
        const Spacer(),
        Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ]));

  Widget _plR(String label, double value, Color c, String sign) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kBorder))),
      child: Row(children: [
        Container(width: 4, height: 20, color: c, margin: const EdgeInsets.only(right: 10)),
        Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: c, fontWeight: FontWeight.w600))),
        Text('$sign ${Fmt.amount(value)}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      ]));
}

// ─────────────────────────────────────────────────────────────────────────────
// _RetailerSearchSheet — Customer Ledger Supervisor Filter Enhancement.
// Single-select, search-as-you-type retailer picker. [retailers] is
// whatever the caller already narrowed (see _customerLedgerRetailers) —
// this widget has no opinion on supervisor scoping, it just searches
// whatever list it's given, so "only 5 retailers searchable/selectable
// when Supervisor 1 is picked" falls out naturally from the caller
// passing a pre-filtered list rather than any logic in here.
// ─────────────────────────────────────────────────────────────────────────────
class _RetailerSearchSheet extends StatefulWidget {
  const _RetailerSearchSheet({required this.retailers, required this.selectedId});
  final List<Map<String, dynamic>> retailers;
  final String? selectedId;

  @override State<_RetailerSearchSheet> createState() => _RetailerSearchSheetState();
}

class _RetailerSearchSheetState extends State<_RetailerSearchSheet> {
  final _search = TextEditingController();

  @override void dispose() { _search.dispose(); super.dispose(); }

  List<Map<String, dynamic>> get _filtered {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return widget.retailers;
    return widget.retailers.where((r) => (r['shop_name'] as String? ?? '').toLowerCase().contains(q)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    return DraggableScrollableSheet(
      initialChildSize: 0.75, minChildSize: 0.4, maxChildSize: 0.95, expand: false,
      builder: (ctx, scrollCtrl) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Select Retailer', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search retailers…',
                prefixIcon: const Icon(Icons.search, size: 18),
                filled: true, fillColor: kBgPage,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kBorderLight)),
              ),
            ),
            const Divider(height: 20),
            Expanded(
              child: widget.retailers.isEmpty
                  ? const Center(child: Text('No retailers in this scope.', style: TextStyle(color: kTextHint)))
                  : filtered.isEmpty
                  ? const Center(child: Text('No matches', style: TextStyle(color: kTextHint)))
                  : ListView.separated(
                controller: scrollCtrl,
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final r = filtered[i];
                  final selected = r['id'] == widget.selectedId;
                  return ListTile(
                    dense: true,
                    title: Text(r['shop_name'] as String? ?? '—',
                        style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600, fontSize: 13.5)),
                    trailing: selected ? const Icon(Icons.check_circle, color: kNavy, size: 18) : null,
                    onTap: () => Navigator.of(context, rootNavigator: true).pop(r['id'] as String),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}