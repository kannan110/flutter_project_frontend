// ═════════════════════════════════════════════════════════════════════════════
// ONE MENU for the whole product.
//
// The website sidebar, the app's FEATURES sheet and the dashboard menu panel
// all read the list below, so they always show exactly the same groups and
// buttons in the same order. Change a button here once and it changes
// everywhere.
//
// Nothing here deletes a route, screen, API or permission. A route listed in
// [hiddenRoutes] is only left out of the menus.
// ═════════════════════════════════════════════════════════════════════════════
import 'package:flutter/material.dart';
import 'package:rooster_trader/core/router/app_router.dart';

enum MenuGroup { master, transactions, approvals, biReports, aiReport }

extension MenuGroupX on MenuGroup {
  String get title => switch (this) {
        MenuGroup.master       => 'MASTER',
        MenuGroup.transactions => 'TRANSACTIONS / MOVEMENTS',
        MenuGroup.approvals    => 'APPROVALS',
        MenuGroup.biReports    => 'BI REPORTS',
        MenuGroup.aiReport     => 'AI REPORT',
      };

  IconData get icon => switch (this) {
        MenuGroup.master       => Icons.folder_special_outlined,
        MenuGroup.transactions => Icons.swap_horiz_rounded,
        MenuGroup.approvals    => Icons.verified_outlined,
        MenuGroup.biReports    => Icons.insights_outlined,
        MenuGroup.aiReport     => Icons.auto_awesome_outlined,
      };
}

/// One menu button.
class MenuItemDef {
  const MenuItemDef({
    required this.label,
    required this.icon,
    required this.color,
    required this.route,
    this.push = false,
    this.aiReport = false,
    this.supervisorOnly = false,
  });

  final String label;
  final IconData icon;
  final Color color;
  final String route;

  /// Open with context.push (the screen pops itself, e.g. In House Sale).
  final bool push;

  /// Opens the AI Report screen instead of a route.
  final bool aiReport;

  /// Only shown when the trader's Supervisor module is turned on.
  final bool supervisorOnly;
}

class MenuGroupDef {
  const MenuGroupDef(this.group, this.items);
  final MenuGroup group;
  final List<MenuItemDef> items;

  String get title => group.title;
  IconData get icon => group.icon;
}

class MenuConfig {
  MenuConfig._();

  // ── AI Report screen ──────────────────────────────────────────────────────
  static const String aiReportLabel = 'AI Report';
  static const String aiReportRouteKey = 'ai-report'; // not a real route
  static String? get aiReportFallbackRoute => R.ledger; // null = Coming soon only
  static const String aiReportFallbackLabel = 'Customer Statement';

  // ══════════════════════════════════════════════════════════════════════════
  // THE MENU — order of groups and of buttons inside each group.
  // ══════════════════════════════════════════════════════════════════════════
  static List<MenuGroupDef> get groups => const [
        MenuGroupDef(MenuGroup.master, [
          MenuItemDef(label: 'Retailers', icon: Icons.storefront_rounded,
              color: Color(0xFF0284C7), route: R.retailers),
          MenuItemDef(label: 'Rate', icon: Icons.local_offer_rounded,
              color: Color(0xFF0D9488), route: R.pricingHub),
          MenuItemDef(label: 'Purchase', icon: Icons.shopping_cart_checkout_rounded,
              color: Color(0xFF9333EA), route: R.purchase),
          MenuItemDef(label: 'Expense Rules', icon: Icons.request_quote_rounded,
              color: Color(0xFFB45309), route: R.expenseRules),
          MenuItemDef(label: 'Day Closure', icon: Icons.lock_clock_rounded,
              color: Color(0xFFDC2626), route: R.dayClosure),
          MenuItemDef(label: 'Supervisors', icon: Icons.payments_rounded,
              color: Color(0xFF0F766E), route: R.supervisorList,
              supervisorOnly: true),
          MenuItemDef(label: 'Cages', icon: Icons.inventory_rounded,
              color: Color(0xFF7C3AED), route: R.crates),
        ]),
        MenuGroupDef(MenuGroup.transactions, [
          MenuItemDef(label: 'Agents', icon: Icons.directions_bike_rounded,
              color: Color(0xFF57534E), route: R.agents),
          MenuItemDef(label: 'Ledger', icon: Icons.account_balance_wallet_rounded,
              color: Color(0xFF1E3A8A), route: R.ledger),
          MenuItemDef(label: 'Invoices', icon: Icons.receipt_long_rounded,
              color: Color(0xFFB45309), route: R.invoices),
          MenuItemDef(label: 'Stock', icon: Icons.inventory_2_rounded,
              color: Color(0xFF0D9488), route: R.stock),
          MenuItemDef(label: 'Orders', icon: Icons.shopping_cart_rounded,
              color: Color(0xFF2563EB), route: R.orders),
          MenuItemDef(label: 'Returns', icon: Icons.assignment_return_rounded,
              color: Color(0xFFDC2626), route: R.returns),
          MenuItemDef(label: 'Retailer Transfer', icon: Icons.swap_horiz_rounded,
              color: Color(0xFF7C3AED), route: R.retailerTransfer),
          MenuItemDef(label: 'In House Sale', icon: Icons.point_of_sale_rounded,
              color: Color(0xFF16A34A), route: R.inHouseSale, push: true),
        ]),
        MenuGroupDef(MenuGroup.approvals, [
          MenuItemDef(label: 'Approvals', icon: Icons.fact_check_rounded,
              color: Color(0xFF059669), route: R.approvals),
          MenuItemDef(label: 'Shifts', icon: Icons.schedule_rounded,
              color: Color(0xFF475569), route: R.shifts),
          MenuItemDef(label: 'Dispatch', icon: Icons.local_shipping_rounded,
              color: Color(0xFF4F46E5), route: R.dispatch),
        ]),
        MenuGroupDef(MenuGroup.biReports, [
          MenuItemDef(label: 'P&L', icon: Icons.trending_up_rounded,
              color: Color(0xFF1B5E20), route: R.pnlStatement),
          MenuItemDef(label: 'Cash Flow', icon: Icons.water_drop_rounded,
              color: Color(0xFF0369A1), route: R.cashFlowStatement),
          MenuItemDef(label: 'Reports', icon: Icons.summarize_rounded,
              color: Color(0xFF0F172A), route: R.reportsHome),
          MenuItemDef(label: 'Daily Report', icon: Icons.event_note_rounded,
              color: Color(0xFF0F766E), route: R.dailyReport),
          MenuItemDef(label: 'Daily Stock Snapshots',
              icon: Icons.calendar_month_rounded,
              color: Color(0xFF8D6E00), route: R.dailyStock),
          MenuItemDef(label: 'Rate History', icon: Icons.history_rounded,
              color: Color(0xFF0369A1), route: R.zoneRateHistory),
        ]),
        MenuGroupDef(MenuGroup.aiReport, [
          MenuItemDef(label: aiReportLabel, icon: Icons.auto_awesome_rounded,
              color: Color(0xFF4F46E5), route: aiReportRouteKey, aiReport: true),
          // "Analytics" opens the Reports & Analytics screen.
          MenuItemDef(label: 'Analytics', icon: Icons.analytics_rounded,
              color: Color(0xFF7C3AED), route: R.reportsHub),
        ]),
      ];

  /// The menu for this trader (Supervisors only when the module is on).
  static List<MenuGroupDef> visibleGroups({required bool supervisorModule}) => [
        for (final g in groups)
          if (g.items.any((i) => !i.supervisorOnly || supervisorModule))
            MenuGroupDef(g.group, [
              for (final i in g.items)
                if (!i.supervisorOnly || supervisorModule) i,
            ]),
      ];

  /// Every route that has a button in the menu above.
  static Set<String> get menuRoutes =>
      {for (final g in groups) for (final i in g.items) i.route};

  // ── Left out of the menus (screens still work) ────────────────────────────
  static Set<String> get hiddenRoutes => {
        R.inventoryDashboard,
        R.cashRecon,
        R.areaManagement,
        R.rates,
        R.pricing,      // Pricing Rules
        R.alerts,       // now the Alerts button in the dashboard header
        R.userMgmt,     // in Settings
        R.analytics,    // "Analytics" now opens Reports & Analytics
      };

  static const List<String> hiddenLabels = [
    'pricing rules', 'user management', 'alerts', 'reconciliation',
    'cash recon', 'cash reconciliation', 'delivery areas',
    'inventory dashboard', 'rates',
  ];

  static bool isHidden(String route, String label) =>
      !menuRoutes.contains(route) &&
      (hiddenRoutes.contains(route) ||
          hiddenLabels.contains(label.trim().toLowerCase()));

  // ── Website sidebar: sections that are not part of the menu above ─────────
  /// Old website sections whose remaining items go into APPROVALS.
  static bool mergesIntoApprovals(String? sectionTitle) {
    final t = (sectionTitle ?? '').trim().toUpperCase();
    return t == 'OPERATIONS' || t == 'TRACKING';
  }

  /// Renamed website sections.
  static String sectionTitle(String title) {
    final t = title.trim().toUpperCase();
    if (t == 'ACCOUNT') return 'ACCOUNTS';
    return title;
  }
}
