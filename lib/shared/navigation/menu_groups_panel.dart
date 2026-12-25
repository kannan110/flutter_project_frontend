import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rooster_trader/core/navigation/menu_config.dart';
import 'package:rooster_trader/core/providers/session_provider.dart';
import 'package:rooster_trader/core/theme/app_theme.dart';
import 'package:rooster_trader/features/trader_admin/ai_report/ai_report_screen.dart';

// ═════════════════════════════════════════════════════════════════════════════
// MenuGroupsPanel — the same menu as the website sidebar, as tap-to-open
// group buttons (MASTER, TRANSACTIONS / MOVEMENTS, APPROVALS, BI REPORTS,
// AI REPORT). Used by the app's FEATURES sheet and the dashboard.
// One group is open at a time; tap it again to close.
// ═════════════════════════════════════════════════════════════════════════════
class MenuGroupsPanel extends ConsumerStatefulWidget {
  const MenuGroupsPanel({
    super.key,
    this.title,
    this.leadingTitle,
    this.leadingItems = const [],
    this.crossAxisCount = 3,
    this.childAspectRatio = 2.0,
    this.spacing = 10,
    this.inSheet = false,
  });

  /// Optional heading above the groups (e.g. "MENU").
  final String? title;

  /// Optional always-open row of shortcuts shown above the groups.
  final String? leadingTitle;
  final List<MenuItemDef> leadingItems;

  final int crossAxisCount;
  final double childAspectRatio;
  final double spacing;

  /// True inside a bottom sheet: the sheet closes before navigating.
  final bool inSheet;

  /// Opens a menu button's screen.
  static void open(BuildContext context, MenuItemDef item, {bool inSheet = false}) {
    final router = GoRouter.of(context);
    final rootNav = Navigator.of(context, rootNavigator: true);
    if (inSheet) rootNav.pop();
    if (item.aiReport) {
      rootNav.push(MaterialPageRoute(builder: (_) => const AiReportScreen()));
    } else if (item.push) {
      router.push(item.route);
    } else {
      router.go(item.route);
    }
  }

  @override
  ConsumerState<MenuGroupsPanel> createState() => _MenuGroupsPanelState();
}

class _MenuGroupsPanelState extends ConsumerState<MenuGroupsPanel> {
  MenuGroup? _open;

  @override
  Widget build(BuildContext context) {
    final supervisorOn =
        ref.watch(appUserProvider).valueOrNull?.supervisorModuleEnabled == true;
    final groups = MenuConfig.visibleGroups(supervisorModule: supervisorOn);

    Widget grid(List<MenuItemDef> items) => GridView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.crossAxisCount,
            mainAxisSpacing: widget.spacing,
            crossAxisSpacing: widget.spacing,
            childAspectRatio: widget.childAspectRatio,
          ),
          itemCount: items.length,
          itemBuilder: (_, i) => _MenuTile(
            item: items[i],
            onTap: () =>
                MenuGroupsPanel.open(context, items[i], inSheet: widget.inSheet),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.title != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            const Icon(Icons.apps_rounded, color: kGold, size: 16),
            const SizedBox(width: 6),
            Text(widget.title!,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900,
                    color: kNavy, letterSpacing: 0.6)),
          ]),
        ),
      if (widget.leadingItems.isNotEmpty) ...[
        if (widget.leadingTitle != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(widget.leadingTitle!,
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                    color: kTextHint, letterSpacing: 0.6)),
          ),
        grid(widget.leadingItems),
        const SizedBox(height: 12),
      ],
      for (final g in groups) ...[
        _GroupButton(
          title: g.title,
          icon: g.icon,
          count: g.items.length,
          isOpen: _open == g.group,
          onTap: () => setState(() => _open = _open == g.group ? null : g.group),
        ),
        ClipRect(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _open == g.group
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
                    child: grid(g.items))
                : const SizedBox(width: double.infinity),
          ),
        ),
        const SizedBox(height: 10),
      ],
    ]);
  }
}

// Group button: icon, title, number of buttons inside, up/down arrow.
class _GroupButton extends StatelessWidget {
  const _GroupButton({
    required this.title,
    required this.icon,
    required this.count,
    required this.isOpen,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final int count;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: isOpen ? kNavy : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isOpen ? kNavy : kBorderLight),
            ),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isOpen
                      ? Colors.white.withValues(alpha: 0.12)
                      : kGold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: isOpen ? kGoldLight : kGold),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        color: isOpen ? Colors.white : kNavy)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isOpen
                      ? Colors.white.withValues(alpha: 0.15)
                      : kNavy.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text('$count',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isOpen ? Colors.white : kTextHint)),
              ),
              const SizedBox(width: 8),
              AnimatedRotation(
                turns: isOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 180),
                child: Icon(Icons.keyboard_arrow_down_rounded,
                    size: 22, color: isOpen ? Colors.white : kTextHint),
              ),
            ]),
          ),
        ),
      );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item, required this.onTap});

  final MenuItemDef item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: item.color.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: item.color.withValues(alpha: 0.15)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(item.icon, color: item.color, size: 22),
            const SizedBox(height: 4),
            Text(item.label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: item.color)),
          ]),
        ),
      );
}
