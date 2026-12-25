import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/navigation/menu_groups_panel.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/layouts/desktop_shell.dart';
import '../../../shared/layouts/responsive_layout.dart';
import '../../../shared/navigation/navigation_model.dart';

// ── ShellBadges ─────────────────────────────────────────────────────────────
// Public class — other screens write badge counts via shellBadgesProvider
class ShellBadges {
  const ShellBadges({
    this.pendingApprovals = 0,
    this.unreadAlerts = 0,
    this.pendingOrders = 0,
  });

  final int pendingApprovals;
  final int unreadAlerts;
  final int pendingOrders;

  ShellBadges copyWith({
    int? pendingApprovals,
    int? unreadAlerts,
    int? pendingOrders,
  }) =>
      ShellBadges(
        pendingApprovals: pendingApprovals ?? this.pendingApprovals,
        unreadAlerts: unreadAlerts ?? this.unreadAlerts,
        pendingOrders: pendingOrders ?? this.pendingOrders,
      );
}

final shellBadgesProvider =
    StateProvider<ShellBadges>((_) => const ShellBadges());

// ── TraderShell ──────────────────────────────────────────────────────────────
// Mobile  → premium glass BottomNav (cream bg, gold active, large radius)
// Tablet  → NavigationRail (navy bg, gold active)
// Desktop → DesktopShell (navy sidebar + white topbar)
class TraderShell extends ConsumerWidget {
  const TraderShell({super.key, required this.child});

  final Widget child;

  // Bottom bar: HOME · PRICING · AGENTS · APPROVE · FEATURES
  static int _tabIndex(String loc) {
    if (loc.startsWith(R.pricingHub)) return 1;
    if (loc.startsWith(R.agents)) return 2;
    if (loc.startsWith('/t/approval') ||
        loc.startsWith(R.approvals) ||
        loc.startsWith(R.shifts)) {
      return 3;
    }
    if (loc.startsWith('/t/dashboard')) return 0;
    return 4;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = GoRouterState.of(context).matchedLocation;
    final badges = ref.watch(shellBadgesProvider);

    return ResponsiveLayout(
      // ── MOBILE ────────────────────────────────────────────────────────
      mobile: (_) => Scaffold(
        backgroundColor: kBgPage,
        extendBody: true, // content goes under glass nav
        body: child,
        bottomNavigationBar: _GlassBottomNav(
          currentIndex: _tabIndex(loc),
          badges: badges,
          onTap: (i) {
            switch (i) {
              case 0:
                context.go(R.dashboard);
              case 1:
                context.go(R.pricingHub);
              case 2:
                context.go(R.agents);
              case 3:
                // APPROVE → choose Shift Approval or Invoice Approval
                _showApproveSheet(context, badges);
              default:
                // FEATURES → the full menu (same as the website menu)
                _showMoreSheet(context);
            }
          },
        ),
      ),

      // ── TABLET ────────────────────────────────────────────────────────
      tablet: (_) {
        final railNavItems = TraderNavigation.railItems(
          pendingApprovals: badges.pendingApprovals,
          unreadAlerts: badges.unreadAlerts,
          pendingOrders: badges.pendingOrders,
        );
        final selectedIndex = traderRailIndex(loc, railNavItems)
            .clamp(0, railNavItems.length - 1);

        final railDestinations = railNavItems.map((item) {
          final hasBadge = (item.badge ?? 0) > 0;
          Widget icon = hasBadge
              ? Badge(
                  label: Text('${item.badge}',
                      style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.w700)),
                  backgroundColor: kError,
                  child: Icon(item.icon))
              : Icon(item.icon);
          Widget activeIcon = hasBadge
              ? Badge(
                  label: Text('${item.badge}',
                      style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.w700)),
                  backgroundColor: kGold,
                  child: Icon(item.activeIcon))
              : Icon(item.activeIcon);
          return NavigationRailDestination(
              icon: icon, selectedIcon: activeIcon, label: Text(item.label));
        }).toList();

        return TabletShell(
          railItems: railDestinations,
          selectedIndex: selectedIndex,
          onDestinationSelected: (i) => context.go(railNavItems[i].route),
          child: child,
        );
      },

      // ── DESKTOP ───────────────────────────────────────────────────────
      desktop: (_) => DesktopShell(
        pendingApprovals: badges.pendingApprovals,
        unreadAlerts: badges.unreadAlerts,
        pendingOrders: badges.pendingOrders,
        child: child,
      ),
    );
  }

  static void _showMoreSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _MoreSheet(),
    );
  }

  static void _showApproveSheet(BuildContext context, ShellBadges badges) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ApproveSheet(pendingApprovals: badges.pendingApprovals),
    );
  }
}

// ── FEATURES sheet ────────────────────────────────────────────────────────────
// Exactly the website menu: MASTER, TRANSACTIONS / MOVEMENTS, APPROVALS,
// BI REPORTS, AI REPORT (from MenuConfig via MenuGroupsPanel), then a
// separate Settings button.
class _MoreSheet extends StatelessWidget {
  const _MoreSheet();

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _SheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(children: [
              const Text('Features',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800, color: kNavy)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 20, color: kTextHint),
                onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + bottomInset),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MenuGroupsPanel(inSheet: true),
                  // ★ Settings stays a separate button, outside the groups.
                  Divider(height: 18),
                  _MoreSettingsButton(),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 12, bottom: 4),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.grey.shade300,
          borderRadius: BorderRadius.circular(2),
        ),
      );
}

// Standalone Settings button at the bottom of the FEATURES sheet.
class _MoreSettingsButton extends StatelessWidget {
  const _MoreSettingsButton();

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            final router = GoRouter.of(context);
            Navigator.of(context, rootNavigator: true).pop();
            router.go(R.settings);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kBorderLight),
            ),
            child: const Row(children: [
              Icon(Icons.settings_rounded, size: 22, color: Color(0xFF475569)),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Settings',
                        style: TextStyle(fontSize: 14,
                            fontWeight: FontWeight.w800, color: kNavy)),
                    Text('Profile, preferences, user management, guides',
                        style: TextStyle(fontSize: 11, color: kTextHint)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: kTextHint),
            ]),
          ),
        ),
      );
}

// ── APPROVE sheet: Shift Approval / Invoice Approval ─────────────────────────
class _ApproveSheet extends StatelessWidget {
  const _ApproveSheet({required this.pendingApprovals});
  final int pendingApprovals;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.only(bottom: 20 + bottomInset),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _SheetHandle(),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Row(children: [
            Text('Approve',
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800, color: kNavy)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(
              child: _ApproveChoice(
                icon: Icons.schedule_rounded,
                title: 'Shift Approval',
                subtitle: 'Approve closed shifts',
                color: const Color(0xFF475569),
                route: R.shifts,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ApproveChoice(
                icon: Icons.receipt_long_rounded,
                title: 'Invoice Approval',
                subtitle: 'Approve orders → invoices',
                color: const Color(0xFF059669),
                route: R.approvals,
                badge: pendingApprovals,
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ApproveChoice extends StatelessWidget {
  const _ApproveChoice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.route,
    this.badge = 0,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final String route;
  final int badge;

  @override
  Widget build(BuildContext context) => Material(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            final router = GoRouter.of(context);
            Navigator.of(context, rootNavigator: true).pop();
            router.go(route);
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: color, size: 26),
                const Spacer(),
                if (badge > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                        color: kError, borderRadius: BorderRadius.circular(99)),
                    child: Text(badge > 99 ? '99+' : '$badge',
                        style: const TextStyle(fontSize: 10,
                            fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
              ]),
              const SizedBox(height: 12),
              Text(title,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900,
                      color: color)),
              const SizedBox(height: 2),
              Text(subtitle,
                  style: const TextStyle(fontSize: 11, color: kTextHint)),
            ]),
          ),
        ),
      );
}

// ── Glass Bottom Nav ─────────────────────────────────────────────────────────
// Matches reference: glass blur, 28px top radius, gold active bg pill
class _GlassBottomNav extends StatelessWidget {
  const _GlassBottomNav({
    required this.currentIndex,
    required this.badges,
    required this.onTap,
  });

  final int currentIndex;
  final ShellBadges badges;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final items = _navItems(badges);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.88),
            border: Border(
                top: BorderSide(color: kBorderLight.withValues(alpha: 0.5))),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: SafeArea(
            top: false,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(items.length, (i) {
                final item = items[i];
                final active = i == currentIndex;
                return _NavItem(
                  icon: active ? item.activeIcon : item.icon,
                  label: item.label,
                  badge: item.badge,
                  isActive: active,
                  onTap: () => onTap(i),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  List<_NavItemData> _navItems(ShellBadges b) => [
        const _NavItemData(
          icon: Icons.home_outlined,
          activeIcon: Icons.home_rounded,
          label: 'HOME',
        ),
        const _NavItemData(
          icon: Icons.local_offer_outlined,
          activeIcon: Icons.local_offer_rounded,
          label: 'PRICING',
        ),
        const _NavItemData(
          icon: Icons.directions_bike_outlined,
          activeIcon: Icons.directions_bike_rounded,
          label: 'AGENTS',
        ),
        _NavItemData(
          icon: Icons.verified_user_outlined,
          activeIcon: Icons.verified_user_rounded,
          label: 'APPROVE',
          badge: b.pendingApprovals > 0 ? b.pendingApprovals : null,
        ),
        const _NavItemData(
          icon: Icons.apps_outlined,
          activeIcon: Icons.apps_rounded,
          label: 'FEATURES',
        ),
      ];
}

class _NavItemData {
  const _NavItemData({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badge,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int? badge;
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Active: gold pill bg. Inactive: transparent
          Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isActive ? kGoldBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: isActive ? kWarning : kTextHint,
                ),
              ),
              // Badge dot
              if (badge != null)
                Positioned(
                  right: 6,
                  top: 4,
                  child: Container(
                    constraints:
                        const BoxConstraints(minWidth: 16, minHeight: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: kError,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      badge! > 99 ? '99+' : '$badge',
                      style: const TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                          color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: isActive ? kWarning : kTextHint,
            ),
          ),
        ]),
      ),
    );
  }
}
