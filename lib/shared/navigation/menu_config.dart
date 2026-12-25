// ═════════════════════════════════════════════════════════════════════════════
// Central menu classification — Website sidebar + App More sheet / card menu
// Source: "Website & App Menu Classification – Developer Brief" + follow-ups.
// Only decides where an item is SHOWN, what it is CALLED, and whether it is
// SHOWN. Never deletes a route, screen, API or permission. To bring a hidden
// item back, set `visible: true` on it below.
// ═════════════════════════════════════════════════════════════════════════════
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:rooster_trader/core/router/app_router.dart';

enum MenuGroup { master, transactions, biReports, aiReport }

extension MenuGroupX on MenuGroup {
  String get title => switch (this) {
        MenuGroup.master       => 'MASTER',
        MenuGroup.transactions => 'TRANSACTIONS / MOVEMENTS',
        MenuGroup.biReports    => 'BI REPORTS',
        MenuGroup.aiReport     => 'AI REPORT',
      };

  IconData get icon => switch (this) {
        MenuGroup.master       => Icons.folder_special_outlined,
        MenuGroup.transactions => Icons.swap_horiz_rounded,
        MenuGroup.biReports    => Icons.insights_outlined,
        MenuGroup.aiReport     => Icons.auto_awesome_outlined,
      };
}

class MenuSpec {
  const MenuSpec({
    required this.id,
    required this.group,
    this.label,
    this.visible = true,
    this.routes = const [],
    this.aliases = const [],
  });
  final String id;
  final MenuGroup group;
  final String? label;          // null = keep existing label
  final bool visible;           // false = hidden from menu only
  final List<String> routes;    // exact route matches (checked first)
  final List<String> aliases;   // exact normalised label matches
}

class MenuEntry<T> {
  const MenuEntry(this.item, this.spec, [this.overrideLabel]);
  final T item;
  final MenuSpec? spec;
  final String? overrideLabel;
  String labelOr(String original) => spec?.label ?? overrideLabel ?? original;
}

class MenuBucket<T> {
  MenuBucket({this.title, this.icon, this.group, List<MenuEntry<T>>? entries})
      : entries = entries ?? <MenuEntry<T>>[];
  final String? title;
  final IconData? icon;
  final MenuGroup? group;
  final List<MenuEntry<T>> entries;
}

/// A menu item that may not exist in the original website sidebar list
/// (e.g. Expense Rules, Supervisors, In House Sale). The sidebar adds these;
/// if the sidebar already has the same route, the extra is ignored.
class MenuExtra {
  const MenuExtra({
    required this.route,
    required this.label,
    required this.icon,
    this.activeIcon,
    this.push = false,
    this.requiresSupervisorModule = false,
  });
  final String route;
  final String label;
  final IconData icon;
  final IconData? activeIcon;
  /// Open with context.push (screen returns a result / pops itself).
  final bool push;
  /// Only shown when the trader's Supervisor module is enabled.
  final bool requiresSupervisorModule;
}

class MenuConfig {
  MenuConfig._();

  // ── AI Report ─────────────────────────────────────────────────────────────
  static const bool   showAiReportOnWebsite = true;
  static const String aiReportLabel         = 'AI Report';
  /// Pseudo-route used only to place the AI Report tile in the app menus.
  static const String aiReportRouteKey      = 'ai-report';
  static String? get aiReportFallbackRoute => R.ledger; // null = Coming soon only
  static const String aiReportFallbackLabel = 'Customer Ledger';

  // ── Renames that apply wherever the item appears ──────────────────────────
  static Map<String, String> get labelByRoute => {
        R.crates: 'Cages',
      };

  /// Routes that must be opened with push (they pop themselves with a result).
  static Set<String> get pushRoutes => {R.inHouseSale, R.inventoryDashboard};

  // ── Website extras (added to the sidebar if not already there) ────────────
  static List<MenuExtra> get websiteExtras => [
        MenuExtra(route: R.expenseRules, label: 'Expense Rules',
            icon: Icons.receipt_long_outlined, activeIcon: Icons.receipt_long),
        MenuExtra(route: R.dayClosure, label: 'Day Closure',
            icon: Icons.lock_clock_outlined, activeIcon: Icons.lock_clock),
        MenuExtra(route: R.supervisorList, label: 'Supervisors',
            icon: Icons.payments_outlined, activeIcon: Icons.payments,
            requiresSupervisorModule: true),
        MenuExtra(route: R.inHouseSale, label: 'In House Sale',
            icon: Icons.storefront_outlined, activeIcon: Icons.storefront,
            push: true),
        MenuExtra(route: R.analytics, label: 'Analytics',
            icon: Icons.analytics_outlined, activeIcon: Icons.analytics),
      ];

  // ── WEBSITE sidebar ───────────────────────────────────────────────────────
  static final List<MenuSpec> website = [
    // MASTER
    MenuSpec(id: 'retailers', group: MenuGroup.master, label: 'Retailers',
        routes: [R.retailers], aliases: ['retailers', 'customers']),
    MenuSpec(id: 'pricing', group: MenuGroup.master, label: 'Pricing',
        routes: [R.pricingHub], aliases: ['pricing', 'pricing hub']),
    const MenuSpec(id: 'purchase', group: MenuGroup.master, label: 'Purchase',
        aliases: ['purchase', 'purchases', 'purchase entry', 'purchase entries',
          'purchase management']),
    MenuSpec(id: 'expense_rules', group: MenuGroup.master, label: 'Expense Rules',
        routes: [R.expenseRules], aliases: ['expense rules']),
    MenuSpec(id: 'day_closure', group: MenuGroup.master, label: 'Day Closure',
        routes: [R.dayClosure], aliases: ['day closure', 'close day']),
    MenuSpec(id: 'supervisors', group: MenuGroup.master, label: 'Supervisors',
        routes: [R.supervisorList], aliases: ['supervisors', 'supervisor']),
    // TRANSACTIONS / MOVEMENTS
    MenuSpec(id: 'agents', group: MenuGroup.transactions, label: 'Agents',
        routes: [R.agents], aliases: ['agents', 'delivery agents']),
    MenuSpec(id: 'ledger', group: MenuGroup.transactions, label: 'Ledger',
        routes: [R.ledger], aliases: ['ledger']),
    MenuSpec(id: 'invoices', group: MenuGroup.transactions, label: 'Invoices',
        routes: [R.invoices], aliases: ['invoices', 'bills']),
    MenuSpec(id: 'stock', group: MenuGroup.transactions, label: 'Stock',
        routes: [R.stock], aliases: ['stock', 'stock in']),
    MenuSpec(id: 'orders', group: MenuGroup.transactions, label: 'Orders',
        routes: [R.orders], aliases: ['orders']),
    MenuSpec(id: 'returns', group: MenuGroup.transactions, label: 'Returns',
        routes: [R.returns], aliases: ['returns']),
    MenuSpec(id: 'retailer_transfer', group: MenuGroup.transactions,
        label: 'Retailer Transfer', routes: [R.retailerTransfer],
        aliases: ['retailer transfer', 'retailer transfers', 'transfer', 'transfers']),
    MenuSpec(id: 'in_house_sale', group: MenuGroup.transactions,
        label: 'In House Sale', routes: [R.inHouseSale],
        aliases: ['in house sale', 'stock point sale']),
    // AI REPORT
    MenuSpec(id: 'analytics', group: MenuGroup.aiReport, label: 'Analytics',
        routes: [R.analytics], aliases: ['analytics']),
    // HIDDEN on website
    MenuSpec(id: 'inventory_dashboard', group: MenuGroup.biReports, visible: false,
        routes: [R.inventoryDashboard], aliases: ['inventory dashboard']),
    MenuSpec(id: 'reconciliation', group: MenuGroup.transactions, visible: false,
        routes: [R.cashRecon],
        aliases: ['reconciliation', 'cash recon', 'cash reconciliation', 'check cash']),
    const MenuSpec(id: 'pricing_rules', group: MenuGroup.master, visible: false,
        aliases: ['pricing rules', 'pricing rule']),
    MenuSpec(id: 'pnl', group: MenuGroup.biReports, visible: false,
        routes: [R.pnlStatement],
        aliases: ['p&l', 'p & l', 'pnl', 'profit & loss', 'profit and loss', 'p&l statement']),
    const MenuSpec(id: 'user_management', group: MenuGroup.master, visible: false,
        aliases: ['user management', 'users', 'manage users']),
    // Alerts now lives as a button in the dashboard header.
    MenuSpec(id: 'alerts', group: MenuGroup.biReports, visible: false,
        routes: [R.alerts], aliases: ['alerts']),
  ];

  // ── APP: More sheet (trader_shell.dart) + dashboard card grid ─────────────
  static final List<MenuSpec> app = [
    // MASTER
    MenuSpec(id: 'retailers', group: MenuGroup.master, label: 'Retailers',
        routes: [R.retailers]),
    const MenuSpec(id: 'purchase', group: MenuGroup.master, label: 'Purchase',
        aliases: ['purchase', 'purchases']),
    MenuSpec(id: 'expense_rules', group: MenuGroup.master, label: 'Expense Rules',
        routes: [R.expenseRules]),
    MenuSpec(id: 'day_closure', group: MenuGroup.master, label: 'Day Closure',
        routes: [R.dayClosure]),
    MenuSpec(id: 'supervisors', group: MenuGroup.master, label: 'Supervisors',
        routes: [R.supervisorList]),
    // TRANSACTIONS / MOVEMENTS
    MenuSpec(id: 'agents', group: MenuGroup.transactions, label: 'Agents',
        routes: [R.agents]),
    MenuSpec(id: 'ledger', group: MenuGroup.transactions, label: 'Ledger',
        routes: [R.ledger]),
    MenuSpec(id: 'invoices', group: MenuGroup.transactions, label: 'Invoices',
        routes: [R.invoices]),
    MenuSpec(id: 'stock', group: MenuGroup.transactions, label: 'Stock',
        routes: [R.stock]),
    MenuSpec(id: 'orders', group: MenuGroup.transactions, label: 'Orders',
        routes: [R.orders]),
    MenuSpec(id: 'returns', group: MenuGroup.transactions, label: 'Returns',
        routes: [R.returns]),
    MenuSpec(id: 'retailer_transfer', group: MenuGroup.transactions,
        label: 'Retailer Transfer', routes: [R.retailerTransfer]),
    MenuSpec(id: 'in_house_sale', group: MenuGroup.transactions,
        label: 'In House Sale', routes: [R.inHouseSale]),
    // BI REPORTS (existing reports, labels unchanged)
    MenuSpec(id: 'pnl', group: MenuGroup.biReports, routes: [R.pnlStatement]),
    MenuSpec(id: 'cash_flow', group: MenuGroup.biReports,
        routes: [R.cashFlowStatement]),
    MenuSpec(id: 'reports', group: MenuGroup.biReports, routes: [R.reportsHome]),
    MenuSpec(id: 'daily_report', group: MenuGroup.biReports,
        routes: [R.dailyReport]),
    MenuSpec(id: 'inventory_dashboard', group: MenuGroup.biReports,
        routes: [R.inventoryDashboard]),
    // AI REPORT
    const MenuSpec(id: 'ai_report', group: MenuGroup.aiReport,
        label: aiReportLabel, routes: [aiReportRouteKey]),
    MenuSpec(id: 'analytics', group: MenuGroup.aiReport, label: 'Analytics',
        routes: [R.analytics]),
    // HIDDEN in app
    MenuSpec(id: 'delivery_areas', group: MenuGroup.master, visible: false,
        routes: [R.areaManagement]),
    MenuSpec(id: 'rates', group: MenuGroup.master, visible: false,
        routes: [R.rates]),
    MenuSpec(id: 'crates', group: MenuGroup.master, visible: false,
        routes: [R.crates]),
    MenuSpec(id: 'pricing', group: MenuGroup.master, visible: false,
        routes: [R.pricing, R.pricingHub]),
    MenuSpec(id: 'cash_recon', group: MenuGroup.transactions, visible: false,
        routes: [R.cashRecon]),
  ];

  static List<String> get _knownReportRoutes =>
      [R.dailyReport, R.cashFlowStatement, R.reportsHome];

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9&]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String? _override(String? route) =>
      route == null ? null : labelByRoute[route];

  static MenuSpec? match(List<MenuSpec> specs,
      {String? route, required String label}) {
    if (route != null) {
      for (final s in specs) {
        if (s.routes.contains(route)) return s;
      }
    }
    final n = _norm(label);
    for (final s in specs) {
      if (s.aliases.any((a) => _norm(a) == n)) return s;
    }
    return null;
  }

  static bool _looksLikeReport(
      {required String route, required String label, String? sectionTitle}) {
    if (_knownReportRoutes.contains(route)) return true;
    final t = (sectionTitle ?? '').toUpperCase();
    if (t.contains('REPORT') || t.contains('ANALYTIC') || t.contains('INSIGHT')) {
      return true;
    }
    final l = label.toLowerCase();
    return l.contains('report') || l.contains('statement');
  }

  static bool _loggedWeb = false;

  static List<MenuBucket<T>> groupWebsite<T>({
    required List<(String?, List<T>)> sections,
    required String Function(T) routeOf,
    required String Function(T) labelOf,
  }) {
    MenuBucket<T> bucketFor(MenuGroup g) =>
        MenuBucket<T>(title: g.title, icon: g.icon, group: g);
    final master  = bucketFor(MenuGroup.master);
    final trans   = bucketFor(MenuGroup.transactions);
    final reports = bucketFor(MenuGroup.biReports);
    final ai      = bucketFor(MenuGroup.aiReport);

    final leading  = <MenuBucket<T>>[];
    final trailing = <MenuBucket<T>>[];
    final seenRoutes = <String>{};
    final hidden = <String>[];
    final unclassified = <String>[];
    int? firstClassifiedSection;

    final specOrder = {for (var i = 0; i < website.length; i++) website[i].id: i};
    final masterTmp = <(int, MenuEntry<T>)>[];
    final transTmp  = <(int, MenuEntry<T>)>[];
    final aiTmp     = <(int, MenuEntry<T>)>[];

    for (var si = 0; si < sections.length; si++) {
      final (title, items) = sections[si];
      final before = <MenuEntry<T>>[];
      final after  = <MenuEntry<T>>[];

      for (final item in items) {
        final route = routeOf(item);
        final label = labelOf(item);
        if (!seenRoutes.add(route)) continue;

        final spec = match(website, route: route, label: label);
        if (spec != null && !spec.visible) {
          hidden.add(label);
          firstClassifiedSection ??= si;
          continue;
        }
        final entry = MenuEntry<T>(item, spec, _override(route));
        if (spec != null && spec.group == MenuGroup.master) {
          masterTmp.add((specOrder[spec.id]!, entry));
          firstClassifiedSection ??= si;
        } else if (spec != null && spec.group == MenuGroup.transactions) {
          transTmp.add((specOrder[spec.id]!, entry));
          firstClassifiedSection ??= si;
        } else if (spec != null && spec.group == MenuGroup.aiReport) {
          aiTmp.add((specOrder[spec.id]!, entry));
          firstClassifiedSection ??= si;
        } else if (spec?.group == MenuGroup.biReports ||
            _looksLikeReport(route: route, label: label, sectionTitle: title)) {
          reports.entries.add(entry);
          firstClassifiedSection ??= si;
        } else {
          (firstClassifiedSection == null ? before : after).add(entry);
          unclassified.add(label);
        }
      }

      if (before.isNotEmpty) leading.add(MenuBucket<T>(title: title, entries: before));
      if (after.isNotEmpty)  trailing.add(MenuBucket<T>(title: title, entries: after));
    }

    for (final (tmp, bucket) in [(masterTmp, master), (transTmp, trans), (aiTmp, ai)]) {
      tmp.sort((a, b) => a.$1.compareTo(b.$1));
      bucket.entries.addAll(tmp.map((e) => e.$2));
    }

    if (kDebugMode && !_loggedWeb) {
      _loggedWeb = true;
      debugPrint('[MenuConfig] website hidden: $hidden');
      debugPrint('[MenuConfig] website unclassified (kept in original section): $unclassified');
    }

    return [
      ...leading,
      if (master.entries.isNotEmpty) master,
      if (trans.entries.isNotEmpty) trans,
      if (reports.entries.isNotEmpty) reports,
      // The sidebar adds the "AI Report" (coming soon) item to this group.
      if (showAiReportOnWebsite || ai.entries.isNotEmpty) ai,
      ...trailing,
    ];
  }

  static List<MenuBucket<T>> groupApp<T>({
    required List<T> items,
    required String? Function(T) routeOf,
    required String Function(T) labelOf,
    String? leadingTitle,
    IconData? leadingIcon,
    bool unclassifiedLast = false,
  }) {
    final leading = MenuBucket<T>(title: leadingTitle, icon: leadingIcon);
    final byGroup = <MenuGroup, List<(int, MenuEntry<T>)>>{};
    final specOrder = {for (var i = 0; i < app.length; i++) app[i].id: i};

    for (final item in items) {
      final route = routeOf(item);
      final spec = match(app, route: route, label: labelOf(item));
      if (spec == null) {
        leading.entries.add(MenuEntry(item, null, _override(route)));
      } else if (spec.visible) {
        (byGroup[spec.group] ??= [])
            .add((specOrder[spec.id]!, MenuEntry(item, spec, _override(route))));
      }
    }

    MenuBucket<T>? bucket(MenuGroup g) {
      final list = byGroup[g];
      if (list == null || list.isEmpty) return null;
      list.sort((a, b) => a.$1.compareTo(b.$1));
      return MenuBucket<T>(title: g.title, icon: g.icon, group: g,
          entries: list.map((e) => e.$2).toList());
    }

    return [
      if (!unclassifiedLast && leading.entries.isNotEmpty) leading,
      for (final g in MenuGroup.values)
        if (bucket(g) case final b?) b,
      if (unclassifiedLast && leading.entries.isNotEmpty) leading,
    ];
  }
}