import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models/app_user.dart';
import '../../core/providers/session_provider.dart';
import 'package:rooster_trader/core/navigation/menu_config.dart';
import 'package:rooster_trader/features/trader_admin/ai_report/ai_report_screen.dart';
import 'navigation_model.dart';

// ── Sidebar state ─────────────────────────────────────────────────────────────
final sidebarCollapsedProvider = StateProvider<bool>((ref) => false);

/// Open/closed state of each menu group (keyed by group title), set when the
/// user taps a group header. A group the user hasn't touched yet starts open
/// only if it contains the current page.
final sidebarGroupOpenProvider =
    StateProvider<Map<String, bool>>((ref) => const {});

const double kSidebarWidth          = 220.0;
const double kSidebarCollapsedWidth = 64.0;

// ═════════════════════════════════════════════════════════════════════════════
// AppSidebar
// ═════════════════════════════════════════════════════════════════════════════
class AppSidebar extends ConsumerWidget {
  const AppSidebar({
    super.key,
    this.pendingApprovals = 0,
    this.unreadAlerts     = 0,
    this.pendingOrders    = 0,
  });

  final int pendingApprovals;
  final int unreadAlerts;
  final int pendingOrders;

  // ── Colour tokens ──────────────────────────────────────────────────────────
  static const _bg          = Color(0xFF0D1117);  // slightly deeper — better contrast
  static const _bgHover     = Color(0xFF161B22);  // hover surface
  static const _bgActive    = Color(0xFF1C2331);  // active surface
  static const _border      = Color(0xFF21262D);  // subtle borders
  static const _textLabel   = Color(0xFF8B949E);  // section labels
  static const _textInactive= Color(0xFFB0BEC5);  // ↑ brighter — was 94A3B8
  static const _textActive  = Color(0xFFFFFFFF);
  static const _gold        = Color(0xFFF59E0B);
  static const _goldDim     = Color(0xFF92600A);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collapsed = ref.watch(sidebarCollapsedProvider);
    final user      = ref.watch(appUserProvider).valueOrNull;
    final loc       = GoRouterState.of(context).matchedLocation;
    final sections  = TraderNavigation.sidebarSections(
      pendingApprovals: pendingApprovals,
      unreadAlerts:     unreadAlerts,
      pendingOrders:    pendingOrders,
    );
    final activeRoute = activeSidebarRoute(loc, sections);
    final w = collapsed ? kSidebarCollapsedWidth : kSidebarWidth;

    // ★ The menu groups come from MenuConfig — the same list the app's
    // FEATURES sheet and the dashboard use, so all three always match.
    // Items of the old sidebar that are not in that list (e.g. Dashboard,
    // Settings) are kept: no-heading items stay on top, sections stay at the
    // bottom (ACCOUNT → ACCOUNTS), and OPERATIONS / TRACKING items go into
    // APPROVALS. Badges and the active highlight still come from the old list.
    final supervisorOn = user?.supervisorModuleEnabled == true;
    final menuRoutes = MenuConfig.menuRoutes;
    final badgeByRoute = <String, int>{};
    final top = <_SideItem>[];
    final intoApprovals = <_SideItem>[];
    final bottom = <String, List<_SideItem>>{};
    final seen = <String>{};

    for (final s in sections) {
      for (final i in s.items) {
        final badge = i.badge ?? 0;
        if (badge > 0) badgeByRoute[i.route] = badge;
        if (menuRoutes.contains(i.route) ||
            MenuConfig.isHidden(i.route, i.label) ||
            !seen.add(i.route)) {
          continue;
        }
        final item = _SideItem(
          label: i.label, route: i.route, icon: i.icon,
          activeIcon: i.activeIcon, badge: i.badge,
        );
        if (s.title == null) {
          top.add(item);
        } else if (MenuConfig.mergesIntoApprovals(s.title)) {
          intoApprovals.add(item);
        } else {
          (bottom[MenuConfig.sectionTitle(s.title!)] ??= []).add(item);
        }
      }
    }

    final groups = <(String, IconData?, List<_SideItem>)>[
      for (final g in MenuConfig.visibleGroups(supervisorModule: supervisorOn))
        (g.title, g.icon, [
          for (final m in g.items)
            _SideItem(
              label: m.label, route: m.route, icon: m.icon, activeIcon: m.icon,
              badge: badgeByRoute[m.route], push: m.push, aiReport: m.aiReport,
            ),
          if (g.group == MenuGroup.approvals) ...intoApprovals,
        ]),
      for (final e in bottom.entries) (e.key, null, e.value),
    ];

    bool isActive(_SideItem i) =>
        !i.aiReport &&
        (activeRoute == i.route || (activeRoute == null && loc.startsWith(i.route)));

    void open(_SideItem i) {
      if (i.aiReport) {
        AiReportScreen.open(context);
      } else if (i.push) {
        context.push(i.route);
      } else {
        context.go(i.route);
      }
    }

    final openState = ref.watch(sidebarGroupOpenProvider);

    List<Widget> itemsOf(List<_SideItem> items) => [
      for (final i in items)
        _NavItem(
          label:      i.label,
          icon:       i.icon,
          activeIcon: i.activeIcon,
          badge:      i.badge,
          tag:        i.aiReport ? 'Soon' : null,
          isActive:   isActive(i),
          collapsed:  collapsed,
          onTap:      () => open(i),
        ),
    ];

    // ★ Dropdown group: header with arrow + animated open/close list.
    List<Widget> dropdownOf(String title, IconData? icon, List<_SideItem> items) {
      final hasActive = items.any(isActive);
      final isOpen = openState[title] ?? hasActive;
      final badgeTotal = items.fold<int>(0, (s, i) => s + (i.badge ?? 0));
      return <Widget>[
        _SectionLabel(
          title,
          icon:       icon,
          isOpen:     isOpen,
          hasActive:  hasActive,
          badgeTotal: badgeTotal,
          onTap: () => ref
              .read(sidebarGroupOpenProvider.notifier)
              .update((m) => {...m, title: !isOpen}),
        ),
        ClipRect(
          child: AnimatedSize(
            duration:  const Duration(milliseconds: 180),
            curve:     Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: isOpen
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: itemsOf(items))
                : const SizedBox(width: double.infinity),
          ),
        ),
      ];
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve:    Curves.easeInOut,
      width:    w,
      decoration: const BoxDecoration(
        color:  _bg,
        border: Border(right: BorderSide(color: _border, width: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Brand(collapsed: collapsed, onToggle: () =>
        ref.read(sidebarCollapsedProvider.notifier).state = !collapsed),

        Expanded(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // No heading (e.g. Dashboard) → always visible.
            ...itemsOf(top),
            for (final (title, icon, items) in groups)
              if (items.isEmpty)
                const SizedBox.shrink()
              // Icon-only sidebar → no dropdowns, show every icon.
              else if (collapsed) ...[
                const _SectionDivider(),
                ...itemsOf(items),
              ]
              // ★ Dropdown group: tap header to open / close.
              else
                ...dropdownOf(title, icon, items),
          ]),
        )),

        _Footer(user: user, collapsed: collapsed,
            onSignOut: () => ref.read(appUserProvider.notifier).signOut()),
      ]),
    );
  }
}

// ── Sidebar entry ───────────────────────────────────────────────────────────
class _SideItem {
  const _SideItem({
    required this.label,
    required this.route,
    required this.icon,
    required this.activeIcon,
    this.badge,
    this.push = false,
    this.aiReport = false,
  });
  final String   label;
  final String   route;
  final IconData icon;
  final IconData activeIcon;
  final int?     badge;
  final bool     push;
  final bool     aiReport;
}

// ── Brand header ──────────────────────────────────────────────────────────────
// Expanded: the full ROOSTER logo on a white card + collapse arrow.
// Collapsed: the rooster icon only — tap it to expand the sidebar again.
class _Brand extends StatelessWidget {
  const _Brand({required this.collapsed, required this.onToggle});
  final bool collapsed;
  final VoidCallback onToggle;

  static const _logo = 'assets/images/rooster_logo.png';
  static const _icon = 'assets/images/rooster_icon.png';

  @override
  Widget build(BuildContext context) => Container(
    height:     64,
    padding:    EdgeInsets.symmetric(horizontal: collapsed ? 10 : 12),
    decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF21262D), width: 0.5))),
    child: collapsed
        ? Center(
            child: Tooltip(
              message: 'Expand menu',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: onToggle,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Container(
                    width: 42, height: 42,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Image.asset(_icon, fit: BoxFit.contain),
                  ),
                    Positioned(
                      right: -8, bottom: -8,
                      child: Container(
                        width: 24, height: 24,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF0D1117), width: 2),
                        ),
                        child: const Icon(Icons.keyboard_double_arrow_right_rounded,
                            size: 15, color: Color(0xFF0D1117)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          )
        : Row(children: [
            Expanded(
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.centerLeft,
                child: Image.asset(_logo,
                    fit: BoxFit.contain, alignment: Alignment.centerLeft),
              ),
            ),
            const SizedBox(width: 10),
            // Collapse toggle
            GestureDetector(
              onTap: onToggle,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Tooltip(
                  message: 'Hide / show menu',
                  child: Container(
                    width: 38, height: 38,
                    decoration: BoxDecoration(
                      color:        const Color(0xFFF59E0B),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Color(0x59F59E0B),
                          blurRadius: 10, offset: Offset(0, 2))],
                    ),
                    child: const Icon(Icons.keyboard_double_arrow_left_rounded,
                        size: 24, color: Color(0xFF0D1117)),
                  ),
                ),
              ),
            ),
          ]),
  );
}

// ── Section label ─────────────────────────────────────────────────────────────
class _SectionLabel extends StatefulWidget {
  const _SectionLabel(
    this.title, {
    required this.isOpen,
    required this.onTap,
    this.icon,
    this.hasActive = false,
    this.badgeTotal = 0,
  });
  final String title;
  final IconData? icon;
  final bool isOpen;
  final bool hasActive;      // group contains the current page
  final int badgeTotal;      // shown only while the group is closed
  final VoidCallback onTap;

  @override
  State<_SectionLabel> createState() => _SectionLabelState();
}

class _SectionLabelState extends State<_SectionLabel> {
  bool _hov = false;

  @override
  Widget build(BuildContext c) {
    final highlight = _hov || widget.hasActive;
    final textColor = highlight ? const Color(0xFFB0BEC5) : const Color(0xFF8B949E);
    return MouseRegion(
      cursor:  SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit:  (_) => setState(() => _hov = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap:    widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin:   const EdgeInsets.fromLTRB(8, 10, 8, 2),
          padding:  const EdgeInsets.fromLTRB(8, 7, 6, 7),
          decoration: BoxDecoration(
            color: _hov ? const Color(0xFF161B22) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(children: [
            if (widget.icon != null) ...[
              Icon(widget.icon, size: 12,
                  color: widget.hasActive
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF6E7681)),
              const SizedBox(width: 6),
            ],
            Expanded(child: Text(widget.title,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
                    color: textColor, letterSpacing: 0.7))),
            if (!widget.isOpen && widget.badgeTotal > 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(99)),
                child: Text(
                    widget.badgeTotal > 99 ? '99+' : '${widget.badgeTotal}',
                    style: const TextStyle(fontSize: 9,
                        fontWeight: FontWeight.w700, color: Colors.white)),
              ),
              const SizedBox(width: 4),
            ],
            AnimatedRotation(
              turns:    widget.isOpen ? 0.5 : 0,
              duration: const Duration(milliseconds: 180),
              child: Icon(Icons.keyboard_arrow_down_rounded, size: 16,
                  color: textColor),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SectionDivider extends StatelessWidget {
  const _SectionDivider();
  @override
  Widget build(BuildContext c) => const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Divider(height: 1, color: Color(0xFF21262D), indent: 14, endIndent: 14));
}

// ── Nav item ──────────────────────────────────────────────────────────────────
class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.isActive,
    required this.collapsed,
    required this.onTap,
    this.badge,
    this.tag,
  });
  final String       label;
  final IconData     icon;
  final IconData     activeIcon;
  final int?         badge;
  final String?      tag;          // small chip, e.g. "Soon"
  final bool         isActive;
  final bool         collapsed;
  final VoidCallback onTap;
  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hov = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.isActive;
    final hov    = _hov && !active;
    final c      = widget.collapsed;

    // ── Icon + label row ────────────────────────────────────────────────────
    Widget row;

    if (c) {
      // Collapsed: icon centred with tooltip
      row = Tooltip(
        message:    widget.label,
        preferBelow: false,
        decoration: BoxDecoration(
            color: const Color(0xFF1C2331),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF30363D), width: 0.5)),
        textStyle: const TextStyle(
            fontSize: 12, color: Colors.white, fontWeight: FontWeight.w500),
        child: SizedBox(
          width: kSidebarCollapsedWidth,
          child: Center(child: Stack(clipBehavior: Clip.none, children: [
            Icon(active ? widget.activeIcon : widget.icon,
                size: 20,
                color: active ? const Color(0xFFF59E0B)
                    : hov  ? const Color(0xFFB0BEC5)
                    :         const Color(0xFF6E7681)),
            // Small badge dot when collapsed
            if (widget.badge != null && widget.badge! > 0)
              Positioned(top: -3, right: -6,
                  child: Container(
                    width: 8, height: 8,
                    decoration: const BoxDecoration(
                        color: Color(0xFFDC2626),
                        shape: BoxShape.circle),
                  )),
          ])),
        ),
      );
    } else {
      // Expanded: icon + gap + label + badge
      row = Row(children: [
        // Fixed-width icon zone — 40px gives breathing room
        SizedBox(width: 40,
          child: Center(child: Icon(
            active ? widget.activeIcon : widget.icon,
            size:  18,
            color: active ? const Color(0xFFF59E0B)
                : hov  ? const Color(0xFFB0BEC5)
                :         const Color(0xFF6E7681),
          )),
        ),
        // Label
        Expanded(child: Text(widget.label,
            style: TextStyle(
              fontSize:   13,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color:      active ? Colors.white
                  : hov  ? const Color(0xFFB0BEC5)
                  :         const Color(0xFFB0BEC5),
              letterSpacing: -0.1,
            ),
            maxLines: 1, overflow: TextOverflow.ellipsis)),
        // Badge
        if (widget.badge != null && widget.badge! > 0) ...[
          _Badge(widget.badge!, active: active),
          const SizedBox(width: 8),
        ] else if (widget.tag != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                    width: 0.5)),
            child: Text(widget.tag!,
                style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
                    color: Color(0xFFF59E0B), letterSpacing: 0.3)),
          ),
          const SizedBox(width: 8),
        ],
      ]);
    }

    // ── Container with left gold accent when active ─────────────────────────
    return MouseRegion(
      onEnter: (_) => setState(() => _hov = true),
      onExit:  (_) => setState(() => _hov = false),
      cursor:  SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: EdgeInsets.symmetric(
              horizontal: c ? 6 : 8, vertical: 1.5),
          padding: EdgeInsets.symmetric(
              horizontal: c ? 0 : 0,
              vertical: 9),                       // ↑ was 7 — taller tap target
          decoration: BoxDecoration(
            color:        active ? const Color(0xFF1C2331)
                : hov  ? const Color(0xFF161B22)
                :         Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: active
                ? Border.all(color: const Color(0xFF30363D), width: 0.5)
                : null,
          ),
          child: c
              ? row  // collapsed: just the icon row
              : Stack(children: [
            // Gold left accent bar on active item
            if (active) Positioned(left: 0, top: 6, bottom: 6,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Indent the row to make room for the accent bar
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: row,
            ),
          ]),
        ),
      ),
    );
  }
}

// ── Badge ─────────────────────────────────────────────────────────────────────
class _Badge extends StatelessWidget {
  const _Badge(this.count, {required this.active});
  final int count;
  final bool active;

  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
        color:        active ? const Color(0xFFF59E0B) : const Color(0xFFDC2626),
        borderRadius: BorderRadius.circular(99)),
    child: Text(count > 99 ? '99+' : '$count',
        style: TextStyle(
            fontSize: 10, fontWeight: FontWeight.w700,
            color: active ? const Color(0xFF0D1117) : Colors.white)),
  );
}

// ── Footer ────────────────────────────────────────────────────────────────────
class _Footer extends StatelessWidget {
  const _Footer({
    required this.user,
    required this.collapsed,
    required this.onSignOut,
  });
  final AppUser?     user;
  final bool         collapsed;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(collapsed ? 10 : 12),
    decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF21262D), width: 0.5))),
    child: collapsed
        ? Center(child: _LogoutButton(onTap: onSignOut, compact: true))
        : Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF1C2331), Color(0xFF161B22)],
                    begin: Alignment.topLeft, end: Alignment.bottomRight),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF30363D), width: 0.5)),
            child: Center(child: Text(
                _initials(user?.companyName),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800,
                    color: Color(0xFFF59E0B))))),
        const SizedBox(width: 10),
        Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize:       MainAxisSize.min,
            children: [
              Text(user?.companyName ?? 'Trader',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700,
                      color: Colors.white),
                  overflow: TextOverflow.ellipsis, maxLines: 1),
              const SizedBox(height: 1),
              Text(user?.role.label ?? 'Owner',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF8B949E))),
            ])),
      ]),
      const SizedBox(height: 12),
      _LogoutButton(onTap: onSignOut),
    ]),
  );

  String _initials(String? n) {
    if (n == null || n.trim().isEmpty) return '?';
    final p = n.trim().split(RegExp(r'\s+'));
    return p.length >= 2
        ? '${p[0][0]}${p[1][0]}'.toUpperCase()
        : p[0][0].toUpperCase();
  }
}

// Logout button: red and easy to see
class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onTap, this.compact = false});
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Logout',
    child: Material(
      color: const Color(0xFFDC2626),
      elevation: 3,
      shadowColor: const Color(0xFFDC2626),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        hoverColor: const Color(0x22FFFFFF),
        child: SizedBox(
          width:  compact ? 44 : double.infinity,
          height: compact ? 44 : 46,
          child: compact
              ? const Icon(Icons.logout_rounded, size: 22, color: Colors.white)
              : const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.logout_rounded, size: 20, color: Colors.white),
                  SizedBox(width: 8),
                  Text('LOGOUT', style: TextStyle(fontSize: 15,
                      fontWeight: FontWeight.w800, color: Colors.white,
                      letterSpacing: 0.8)),
                ]),
        ),
      ),
    ),
  );
}
