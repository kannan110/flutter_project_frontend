import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

// ═════════════════════════════════════════════════════════════════════════════
// USER GUIDES — Settings → GUIDES
// One content source per guide feeds BOTH the on-screen view and the
// downloadable PDF, so they always say the same thing.
// ═════════════════════════════════════════════════════════════════════════════

class GuideSection {
  const GuideSection(this.title, this.steps, {this.tip});
  final String title;
  final List<String> steps;
  final String? tip;
}

class UserGuide {
  const UserGuide({
    required this.title,
    required this.subtitle,
    required this.fileName,
    required this.icon,
    required this.sections,
    this.note,
  });
  final String title;
  final String subtitle;
  final String fileName;
  final IconData icon;
  final List<GuideSection> sections;
  final String? note;
}

class UserGuides {
  UserGuides._();

  // ── QUICK ENTRY ───────────────────────────────────────────────────────────
  static const quickEntry = UserGuide(
    title: 'Quick Entry Guide',
    subtitle: 'Step-by-step daily guide for traders and delivery supervisors',
    fileName: 'Rooster_Quick_Entry_Guide.pdf',
    icon: Icons.menu_book_outlined,
    sections: [
      GuideSection('Your day at a glance', [
        'Update today\'s price',
        'Open the agent hub',
        'Open the shift',
        'Upload the DC (delivery challan)',
        'Enter deliveries with Quick Entry',
        'Close the shift',
        'Approve the shift (mandatory)',
        'Approve the orders (mandatory)',
        'Record collections',
      ], tip: 'Follow this order every day. Approving the shift and the orders '
          'must be done before you close the day. "The menu" means the left menu '
          'on the website and FEATURES in the bottom bar on mobile.'),
      GuideSection('1. Update today\'s price', [
        'Open the menu → MASTER → Rate (mobile: PRICING in the bottom bar).',
        'Open Zone Rate.',
        'Select the product (for example Broiler).',
        'Enter today\'s price and tap Save.',
      ], tip: 'Quick Entry uses this price, so update it before any delivery.'),
      GuideSection('2. Open the agent hub', [
        'Open the menu → TRANSACTIONS / MOVEMENTS → Agents (mobile: AGENTS in the bottom bar).',
        'Choose the vehicle or supervisor (for example KL02BH7732).',
        'Open the Agent Assistant Hub.',
      ]),
      GuideSection('3. Open the shift', [
        'Tap Open Shift.',
        'Enter the starting odometer reading (km).',
        'Tap Save.',
      ]),
      GuideSection('4. Upload the DC', [
        'Tap DC Upload.',
        'Create a batch and choose the date.',
        'Tap Add DC.',
        'Choose Farm or In-House.',
        'Select the product.',
        'Choose the supplier.',
        'Enter the DC number.',
        'Enter the gross weight, empty weight and bird count.',
        'Tap Save DC.',
      ], tip: 'Check the DC number and weights against the paper DC before saving.'),
      GuideSection('5. Enter deliveries (Quick Entry)', [
        'Open Quick Entry.',
        'Search and select the customer.',
        'The product is Broiler by default — change it if needed.',
        'Enter the delivered birds (optional).',
        'Enter the delivered weight in kg.',
        'Add box / cage weight if needed.',
        'Tap Complete Delivery.',
        'Repeat for every customer on the route.',
      ]),
      GuideSection('6. Fix a wrong entry', [
        'Go to Current Batch Activities.',
        'Find the wrong delivery and tap Undo Delivery.',
        'Enter the delivery again with the correct values.',
      ]),
      GuideSection('7. Close the shift', [
        'Check the shift summary.',
        'Enter returned birds / weight (optional).',
        'Enter mortality (optional).',
        'Add expenses such as fuel and allowance.',
        'Enter the ending odometer reading.',
        'Tap Close Shift.',
      ]),
      GuideSection('8. Approve the shift (mandatory)', [
        'Open the menu → APPROVALS → Shifts (mobile: APPROVE → Shift Approval).',
        'Open the closed shift.',
        'Review DC, delivered, returns, mortality and expenses.',
        'Tap Approve.',
      ], tip: 'Settings → Preferences → "Auto-approve shift close" approves '
          'shifts you close yourself. Shifts closed by agents still wait for you.'),
      GuideSection('9. Approve the orders (mandatory)', [
        'Open the menu → APPROVALS → Approvals (mobile: APPROVE → Invoice Approval).',
        'Approve each order, or tap Approve All.',
        'The invoice is created automatically.',
      ], tip: 'Settings → Preferences → "Auto-approve Quick Entry" approves '
          'Quick Entries you save yourself. Agent entries still wait for you.'),
      GuideSection('10. Record a collection', [
        'Open the menu → TRANSACTIONS / MOVEMENTS → Ledger.',
        'Select the retailer.',
        'Tap Collect.',
        'Enter the amount.',
        'Choose the payment mode (Cash, UPI or Bank).',
        'Tap Record Payment.',
      ]),
      GuideSection('11. Check the customer ledger', [
        'Open the menu → BI REPORTS → Reports.',
        'Open Customer Ledger.',
        'Select the customer and choose the dates.',
        'View, print or download it (see the Reports Guide).',
      ]),
    ],
    note: 'Always approve the shift and the orders before closing the day '
        '(menu → MASTER → Day Closure).',
  );

  // ── REPORTS ───────────────────────────────────────────────────────────────
  static const reports = UserGuide(
    title: 'Reports Guide',
    subtitle: 'How to open, filter, view, print and download any report',
    fileName: 'Rooster_Reports_Guide.pdf',
    icon: Icons.description_outlined,
    sections: [
      GuideSection('1. Open Reports', [
        'Mobile: tap FEATURES in the bottom bar → BI REPORTS → Reports.',
        'Website: open BI REPORTS in the left menu → Reports.',
        'Pick the report you want. Reports are colour-grouped: Business, '
            'Operations, Sales, Financial, Ledger and Stock Point.',
      ], tip: 'Daily Report is now called "Customer Wise Daily Report" and Daily '
          'Summary is now "Overall Daily Summary".'),
      GuideSection('2. Pick a quick date range', [
        'Look at the date bar under the report title.',
        'Tap Today, Last 7, Last 30 or This Month.',
        'The report reloads straight away.',
        'The selected period is shown under the title (for example 1 Dec – 7 Dec 2026).',
      ]),
      GuideSection('3. Pick your own dates (Custom)', [
        'Tap Custom (calendar icon) at the right end of the date bar.',
        'In the calendar, tap the start date.',
        'Tap the end date.',
        'Tap Save / OK.',
        'The report reloads for exactly that period and Custom stays highlighted.',
      ], tip: 'You can pick any date from 2024 up to today. Future dates cannot be chosen.'),
      GuideSection('4. Filter the report', [
        'Tap the Filters icon (sliders) at the top right.',
        'Choose an Agent and / or a Retailer — the report reloads on its own.',
        'Collection report: tap Retailer to search; tap ✕ to go back to All Retailers.',
        'Expenses report: choose the Expense Type (All, Trip, Trader, Fixed).',
        'Retailer Purchase: tap a Bird Type chip to see only that bird type.',
        'Inventory Ledger: choose Product and Movement Type, or type in the search box.',
      ]),
      GuideSection('5. Customer reports', [
        'Customer Ledger, Customerwise Daily Report, Weekly Report and Monthly '
            'Report are for one customer at a time.',
        'Their filter row is always shown.',
        'Optional: choose a Supervisor to see only that supervisor\'s customers.',
        'Tap Retailer, search the name and select it — the report loads.',
        'Customer Ledger only: use the Item filter to see one bird type.',
      ], tip: 'If you see "Pick a customer to view their ledger", select a retailer first.'),
      GuideSection('6. Card view or Table view', [
        'Above the data, switch between Card and Table.',
        'Card view is easiest to read on a phone.',
        'Table view shows every column, like the printed report.',
      ]),
      GuideSection('7. Download, print or share one table', [
        'Use the buttons on the bar above the table: Download (PDF), Print or Share.',
        'When asked, choose Color or Black & White.',
        'Website: the PDF downloads or opens to print.',
        'Phone: the share / save sheet opens — save to Files, Drive or send on WhatsApp.',
      ]),
      GuideSection('8. Download the whole report', [
        'Tap the PDF icon in the top bar (Export PDF).',
        'The full report PDF opens with all its sections.',
        'Save it or print it from there.',
      ]),
      GuideSection('9. Share the report', [
        'Tap the Share icon in the top bar.',
        'Customer Ledger, Customerwise Daily / Weekly / Monthly and Inventory '
            'Ledger are shared as a PDF.',
        'Other reports copy a short summary — paste it in WhatsApp.',
      ]),
      GuideSection('10. Print many customer ledgers at once', [
        'Open Customer Ledger.',
        'Tap Print All, Download All, or Select Retailers to choose some.',
        'If a Supervisor is selected, only that supervisor\'s customers are included.',
      ]),
    ],
    note: 'Tip: the date range and filters you choose apply to the screen, '
        'the PDF and the share — what you see is what you download.',
  );
}

// ═════════════════════════════════════════════════════════════════════════════
class UserGuideScreen extends StatefulWidget {
  const UserGuideScreen({super.key, required this.guide});
  final UserGuide guide;

  static Future<void> open(BuildContext context, UserGuide guide) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => UserGuideScreen(guide: guide)),
      );

  @override
  State<UserGuideScreen> createState() => _UserGuideScreenState();
}

class _UserGuideScreenState extends State<UserGuideScreen> {
  static const _navy   = Color(0xFF0F172A);
  static const _navy2  = Color(0xFF1E293B);
  static const _gold   = Color(0xFFF59E0B);
  static const _bg     = Color(0xFFF8F9FB);
  static const _border = Color(0xFFE5E7EB);
  static const _text2  = Color(0xFF475569);

  bool _busy = false;

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await GuidePdf.build(widget.guide);
      await Printing.sharePdf(bytes: bytes, filename: widget.guide.fileName);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Could not create the PDF: '
                '${e.toString().replaceAll('Exception: ', '')}')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.guide;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: _navy,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: const Border(bottom: BorderSide(color: _border)),
        title: Text(g.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Download PDF',
            onPressed: _busy ? null : _download,
            icon: _busy
                ? const SizedBox(width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: [
              // ── Header ──────────────────────────────────────────────────
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [_navy, _navy2],
                      begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      width: 44, height: 44,
                      decoration: BoxDecoration(
                          color: _gold.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12)),
                      child: Icon(g.icon, color: _gold, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(g.title, style: const TextStyle(fontSize: 18,
                          fontWeight: FontWeight.w900, color: Colors.white)),
                      const SizedBox(height: 2),
                      Text(g.subtitle, style: const TextStyle(
                          fontSize: 12, color: Color(0xFFB4C6F4))),
                    ])),
                  ]),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _download,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: Text(_busy ? 'Preparing PDF…' : 'Download PDF'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: _navy,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        textStyle: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              for (final s in g.sections) _sectionCard(s),
              if (g.note != null) _noteBox(g.note!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard(GuideSection s) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.title, style: const TextStyle(
              fontSize: 15, fontWeight: FontWeight.w800, color: _navy)),
          const SizedBox(height: 10),
          for (var i = 0; i < s.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 22, height: 22,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      color: _navy, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 11,
                      fontWeight: FontWeight.w800, color: _gold)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(s.steps[i], style: const TextStyle(
                      fontSize: 14, height: 1.35, color: Color(0xFF0F172A))),
                )),
              ]),
            ),
          if (s.tip != null)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _gold.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _gold.withValues(alpha: 0.3)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.lightbulb_outline, size: 16, color: Color(0xFFB45309)),
                const SizedBox(width: 8),
                Expanded(child: Text(s.tip!, style: const TextStyle(
                    fontSize: 12.5, height: 1.35, color: _text2))),
              ]),
            ),
        ]),
      );

  Widget _noteBox(String note) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.3)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.priority_high_rounded, size: 18, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(child: Text(note, style: const TextStyle(fontSize: 13,
              fontWeight: FontWeight.w700, height: 1.35, color: Color(0xFF991B1B)))),
        ]),
      );
}

// ═════════════════════════════════════════════════════════════════════════════
// PDF — same content as the screen.
// ═════════════════════════════════════════════════════════════════════════════
class GuidePdf {
  GuidePdf._();

  static const _navy = PdfColor.fromInt(0xFF0F172A);
  static const _gold = PdfColor.fromInt(0xFFF59E0B);
  static const _grey = PdfColor.fromInt(0xFF475569);
  static const _line = PdfColor.fromInt(0xFFE5E7EB);
  static const _tipBg = PdfColor.fromInt(0xFFFFFBEB);
  static const _noteBg = PdfColor.fromInt(0xFFFEF2F2);
  static const _red = PdfColor.fromInt(0xFF991B1B);

  // The built-in PDF font has no arrows / dashes / ₹ — swap them for plain text.
  static String _t(String s) => s
      .replaceAll('→', '>')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('…', '...')
      .replaceAll('✕', 'X')
      .replaceAll('“', '"')
      .replaceAll('”', '"')
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'[^\x00-\x7F]'), '');

  static Future<Uint8List> build(UserGuide g) async {
    final doc = pw.Document(title: g.title, author: 'Rooster');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
      footer: (ctx) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Text('Rooster  |  ${_t(g.title)}  |  Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _grey)),
      ),
      build: (ctx) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(16),
          decoration: pw.BoxDecoration(
              color: _navy, borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(_t(g.title).toUpperCase(), style: pw.TextStyle(
                fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
            pw.SizedBox(height: 4),
            pw.Text(_t(g.subtitle),
                style: const pw.TextStyle(fontSize: 10, color: _gold)),
          ]),
        ),
        pw.SizedBox(height: 14),
        for (final s in g.sections) ...[
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 8, bottom: 6),
            padding: const pw.EdgeInsets.only(bottom: 4),
            decoration: const pw.BoxDecoration(
                border: pw.Border(bottom: pw.BorderSide(color: _line))),
            child: pw.Text(_t(s.title), style: pw.TextStyle(
                fontSize: 13, fontWeight: pw.FontWeight.bold, color: _navy)),
          ),
          for (var i = 0; i < s.steps.length; i++)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Container(
                  width: 16, height: 16,
                  alignment: pw.Alignment.center,
                  decoration: const pw.BoxDecoration(
                      color: _navy, shape: pw.BoxShape.circle),
                  child: pw.Text('${i + 1}', style: pw.TextStyle(
                      fontSize: 8, fontWeight: pw.FontWeight.bold, color: _gold)),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(child: pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 2),
                  child: pw.Text(_t(s.steps[i]),
                      style: const pw.TextStyle(fontSize: 10.5)),
                )),
              ]),
            ),
          if (s.tip != null)
            pw.Container(
              margin: const pw.EdgeInsets.only(top: 2, bottom: 4),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                  color: _tipBg,
                  border: pw.Border.all(color: _gold, width: 0.5),
                  borderRadius: pw.BorderRadius.circular(4)),
              child: pw.Text('Tip: ${_t(s.tip!)}',
                  style: const pw.TextStyle(fontSize: 9.5, color: _grey)),
            ),
        ],
        if (g.note != null) ...[
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
                color: _noteBg, borderRadius: pw.BorderRadius.circular(4)),
            child: pw.Text('Important: ${_t(g.note!)}', style: pw.TextStyle(
                fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: _red)),
          ),
        ],
      ],
    ));
    return doc.save();
  }
}
