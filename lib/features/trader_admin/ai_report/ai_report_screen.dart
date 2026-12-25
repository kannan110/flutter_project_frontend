import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:rooster_trader/core/navigation/menu_config.dart';

/// Dedicated AI Report destination (website sidebar → AI REPORT).
///
/// AI report generation is not implemented yet, so this shows a clear
/// "Coming soon" state. It never fabricates report output. If
/// [MenuConfig.aiReportFallbackRoute] is set, it also offers a button that
/// opens that real, existing report (Customer Ledger by default).
class AiReportScreen extends StatelessWidget {
  const AiReportScreen({super.key});

  /// Opens the screen on top of the current page (no router change needed).
  static Future<void> open(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const AiReportScreen()),
      );

  static const _bg     = Color(0xFFF8F9FB);
  static const _panel  = Color(0xFFFFFFFF);
  static const _border = Color(0xFFE5E7EB);
  static const _text1  = Color(0xFF0F172A);
  static const _text2  = Color(0xFF475569);
  static const _text3  = Color(0xFF94A3B8);
  static const _accent = Color(0xFF4F46E5);
  static const _amber  = Color(0xFFD97706);

  @override
  Widget build(BuildContext context) {
    final fallbackRoute = MenuConfig.aiReportFallbackRoute;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _panel,
        foregroundColor: _text1,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: const Border(bottom: BorderSide(color: _border)),
        title: const Text(MenuConfig.aiReportLabel,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Container(
              padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
              decoration: BoxDecoration(
                color: _panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
                boxShadow: const [
                  BoxShadow(color: Color(0x0D000000), blurRadius: 12,
                      offset: Offset(0, 4)),
                ],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 64, height: 64,
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.auto_awesome_outlined,
                      color: _accent, size: 30),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _amber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: _amber.withValues(alpha: 0.3)),
                  ),
                  child: const Text('COMING SOON',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                          color: _amber, letterSpacing: 0.8)),
                ),
                const SizedBox(height: 14),
                const Text('AI Report will be updated soon',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800,
                        color: _text1, letterSpacing: -0.2)),
                const SizedBox(height: 8),
                const Text(
                    'AI-generated insights are not available yet. '
                    'Your existing reports are under BI REPORTS in the menu.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: _text2, height: 1.45)),
                if (fallbackRoute != null) ...[
                  const SizedBox(height: 24),
                  const Divider(height: 1, color: _border),
                  const SizedBox(height: 18),
                  const Text('Meanwhile, you can open',
                      style: TextStyle(fontSize: 11, color: _text3)),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final router = GoRouter.of(context);
                        Navigator.of(context).pop();
                        router.go(fallbackRoute);
                      },
                      icon: const Icon(Icons.menu_book_outlined, size: 16),
                      label: const Text(MenuConfig.aiReportFallbackLabel),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _accent,
                        side: BorderSide(color: _accent.withValues(alpha: 0.35)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        textStyle: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}