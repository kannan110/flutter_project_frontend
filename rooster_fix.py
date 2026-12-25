"""Rooster UI fix v2. Run inside flutter_project_frontend:  python3 rooster_fix.py
Finds files by their content (not by path). Safe to run more than once."""
import pathlib, re, sys

SCALE = '1.2'          # whole-app text size (1.0 = normal). Change and re-run if needed.
PKG   = 'rooster_trader'

LIB = pathlib.Path('lib')
if not LIB.is_dir():
    sys.exit('!! No lib folder here. cd ~/Projects/flutter_project_frontend first.')
FILES = sorted(LIB.rglob('*.dart'))
done, notes = [], []

def rd(p): return p.read_text(encoding='utf-8', errors='ignore')
def wr(p, new, old, what):
    if new == old:
        done.append(f'already ok  {what}  [{p}]'); return
    try:
        p.write_text(new, encoding='utf-8')
        done.append(f'CHANGED     {what}  [{p}]')
    except PermissionError:
        notes.append(f'NO PERMISSION to write {p} -> run:  sudo chown -R "$(whoami)" lib  and run again')

def match_close(s, i):
    """i = index of an opening ( [ {. Returns index just after its matching close."""
    pairs = {'(': ')', '[': ']', '{': '}'}
    stack, j, q = [], i, None
    while j < len(s):
        c = s[j]
        if q:
            if c == '\\': j += 2; continue
            if c == q: q = None
        elif c in "'\"": q = c
        elif c in pairs: stack.append(pairs[c])
        elif stack and c == stack[-1]:
            stack.pop()
            if not stack: return j + 1
        j += 1
    return -1

# ───────────────── 1. Report button names ─────────────────
NEW = {'daily_report':   'Customer Wise Daily Report',
       'weekly_report':  'Customer Wise Weekly Report',
       'monthly_report': 'Customer Wise Monthly Report',
       'daily_summary':  'Overall Daily Summary'}
LIT = [('Customerwise Daily Report', 'Customer Wise Daily Report'),
       ('Weekly Report',  'Customer Wise Weekly Report'),
       ('Monthly Report', 'Customer Wise Monthly Report'),
       ('Daily Summary',  'Overall Daily Summary')]
GAP = r"(?:(?!key:|label:|[A-Z]\w*\()[\s\S]){0,400}?"
for p in FILES:
    if 'menu_config' in p.name: continue
    s = o = rd(p)
    for k, v in NEW.items():
        q = f"'{v}'"
        s = re.sub(rf"(key:\s*['\"]{k}['\"]{GAP}label:\s*)(['\"])[^'\"]*\2", lambda m: m.group(1) + q, s)
        s = re.sub(rf"(label:\s*)(['\"])[^'\"]*\2({GAP}key:\s*['\"]{k}['\"])", lambda m: m.group(1) + q + m.group(3), s)
        s = re.sub(rf"(\(\s*['\"]{k}['\"]\s*,\s*)(['\"])[^'\"]*\2", lambda m: m.group(1) + q, s)
    for a, b in LIT:
        for qt in "'\"":
            s = s.replace(f'{qt}{a}{qt}', f"'{b}'")
    if '/reports/' in p.as_posix():
        s = s.replace("'Daily Report'", "'Customer Wise Daily Report'").replace('"Daily Report"', "'Customer Wise Daily Report'")
    if s != o: wr(p, s, o, 'report names')

# ───────────────── 2. Menu: Pricing → Rate, Cages → MASTER ─────────────────
cfgs = [p for p in FILES if 'class MenuConfig' in rd(p)]
if not cfgs: notes.append('menu: no file with "class MenuConfig" found')
for p in cfgs:
    s = o = rd(p)
    s = re.sub(r"(MenuItemDef\(\s*label:\s*)'Pricing'", r"\1'Rate'", s)
    m = re.search(r"MenuItemDef\(\s*label:\s*'(Cages|Crates)'", s)
    g = s.find('MenuGroupDef(MenuGroup.master')
    if not m or g < 0:
        notes.append(f'menu: Cages item or MASTER group not found in {p}')
    else:
        lb = s.index('[', g); mend = match_close(s, lb) - 1      # index of master's ]
        if not (lb < m.start() < mend):                          # not yet in master
            a = s.rfind('\n', 0, m.start()) + 1
            b = match_close(s, s.index('(', m.start()))
            if s[b:b+1] == ',': b += 1
            if s[b:b+1] == '\n': b += 1
            block = s[a:b]
            if not block.endswith('\n'): block += '\n'
            s = s[:a] + s[b:]
            lb = s.index('[', s.find('MenuGroupDef(MenuGroup.master')); mend = match_close(s, lb) - 1
            ins = s.rfind('\n', 0, mend) + 1
            prev = s[:ins].rstrip()
            if not prev.endswith(',') and not prev.endswith('['):
                s = prev + ',\n' + s[ins:]; ins = len(prev) + 2
            s = s[:ins] + block + s[ins:]
    wr(p, s, o, 'menu: Pricing->Rate, Cages->MASTER')

for p in FILES:
    if 'guide' in p.name:
        s = o = rd(p); s = s.replace('MASTER → Pricing', 'MASTER → Rate')
        if s != o: wr(p, s, o, 'guide text')

# ───────────────── 3. Sidebar: gold toggle + red Logout ─────────────────
TOGGLE = """Tooltip(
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
                )"""
BADGE = """Stack(clipBehavior: Clip.none, children: [
                    {img},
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
                  ])"""
FOOTER = '''class _Footer extends StatelessWidget {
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
    final p = n.trim().split(RegExp(r'\\s+'));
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
'''
sbs = [p for p in FILES if 'class _Footer' in rd(p) and 'onSignOut' in rd(p)]
if not sbs: notes.append('sidebar: no file with "class _Footer" + onSignOut found')
for p in sbs:
    s = o = rd(p)
    # remove an older _LogoutButton (from v1) so we never get duplicates
    s = re.sub(r'^//[^\n]*Logout button[^\n]*\n', '', s, flags=re.M)
    k = s.find('class _LogoutButton')
    if k >= 0:
        e = match_close(s, s.index('{', s.index('class _LogoutButton', k)))
        s = s[:k].rstrip() + '\n' + s[e:]
    a = s.index('class _Footer')
    e = match_close(s, s.index('{', a))
    s = s[:a] + FOOTER + s[e:].lstrip('\n')
    # toggle button: the widget right after onTap/onPressed: onToggle that shows a chevron
    for m in list(re.finditer(r"on(?:Tap|Pressed):\s*onToggle,", s))[::-1]:
        c = s.find('child:', m.end())
        if c < 0 or c - m.end() > 300: continue
        # skip a MouseRegion wrapper
        st = c + len('child:')
        while s[st] in ' \n': st += 1
        if s.startswith('MouseRegion(', st):
            c2 = s.find('child:', st); st = c2 + len('child:')
            while s[st] in ' \n': st += 1
        if not (s.startswith('Container(', st) or s.startswith('Tooltip(', st)): continue
        en = match_close(s, s.index('(', st))
        body = s[st:en]
        if ('chevron_left' in body or 'keyboard_double_arrow_left' in body) \
                and 'Image.asset' not in body and 'width: 38' not in body:
            s = s[:st] + TOGGLE + s[en:]
        elif 'Image.asset' in body and 'keyboard_double_arrow_right' not in body:
            s = s[:st] + BADGE.replace('{img}', body) + s[en:]
    wr(p, s, o, 'sidebar: gold toggle + red LOGOUT')

# ───────────────── 4. Bigger text everywhere ─────────────────
ts = LIB / 'core' / 'ui' / 'rooster_text_scale.dart'
ts.parent.mkdir(parents=True, exist_ok=True)
tsrc = f'''import 'package:flutter/widgets.dart';

/// Whole-app text size. 1.0 = normal. Change this one number to adjust.
const double kRoosterTextScale = {SCALE};

class RoosterTextScale extends StatelessWidget {{
  const RoosterTextScale({{super.key, required this.child}});
  final Widget child;

  @override
  Widget build(BuildContext context) {{
    final mq = MediaQuery.maybeOf(context) ??
        MediaQueryData.fromView(View.of(context));
    final s = (mq.textScaler.scale(1) * kRoosterTextScale).clamp(1.0, 1.8).toDouble();
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear(s)),
      child: child,
    );
  }}
}}
'''
old = ts.read_text() if ts.exists() else ''
if old != tsrc: ts.write_text(tsrc, encoding='utf-8')
done.append(f'CHANGED     text size file (scale {SCALE})  [{ts}]' if old != tsrc else f'already ok  text size file  [{ts}]')
IMP = f"import 'package:{PKG}/core/ui/rooster_text_scale.dart';\n"
V1 = re.compile(r"\n\s*// ★ Slightly larger text across the whole app \(web \+ mobile\)\n\s*builder: \(context, child\) \{[\s\S]*?\n\s*\},", re.M)
app_files = [p for p in FILES if re.search(r'MaterialApp(\.router)?\(', rd(p))]
for p in app_files:
    s = o = rd(p)
    s = V1.sub('', s)                         # remove v1 builder
    if 'builder:' in s and 'RoosterTextScale' not in s:
        # an existing builder must not force normal text size
        s = s.replace('TextScaler.noScaling', 'TextScaler.linear(kRoosterTextScale)')
        s = re.sub(r'TextScaler\.linear\(\s*1(\.0)?\s*\)', 'TextScaler.linear(kRoosterTextScale)', s)
        s = re.sub(r'textScaleFactor:\s*1(\.0)?\b', 'textScaleFactor: kRoosterTextScale', s)
        s = re.sub(r'maxScaleFactor:\s*1(\.0)?\b', 'maxScaleFactor: 2.0', s)
    i = s.find('MaterialApp.router('); key = 'MaterialApp.router('
    if i < 0: i = s.find('MaterialApp('); key = 'MaterialApp('
    if i >= 0 and 'RoosterTextScale(' not in s:
        j = i + len(key); en = match_close(s, j - 1)
        args = s[j:en]
        if not re.search(r'(^|[\s,])builder:', args):
            s = s[:j] + '''
      builder: (context, child) =>
          RoosterTextScale(child: child ?? const SizedBox.shrink()),''' + s[j:]
        else:
            # wrap whatever the existing builder returns
            b = re.search(r'(^|[\s,])builder:\s*', args)
            bs = j + b.end()
            depth, k = 0, bs
            while k < en:
                c = s[k]
                if c in '([{': depth += 1
                elif c in ')]}': depth -= 1
                if depth < 0 or (depth == 0 and c == ','): break
                k += 1
            expr = s[bs:k].strip()
            s = s[:bs] + f'(context, child) => RoosterTextScale(\n        child: Builder(builder: (ctx) => ({expr})(ctx, child)))' + s[k:]
    if s != o and IMP not in s:
        last = list(re.finditer(r"^import .*;\n", s, re.M))
        pos = last[-1].end() if last else 0
        s = s[:pos] + IMP + s[pos:]
    wr(p, s, o, 'text size hooked into MaterialApp')
if not app_files: notes.append('text size: MaterialApp not found in lib')

print('\n'.join(done))
print('\n'.join('!! ' + n for n in notes) if notes else '\nAll steps applied.')
print('\nCheck (should list new names):')
for p in FILES:
    for n, line in enumerate(rd(p).splitlines(), 1):
        if re.search(r"Customer Wise|Overall Daily Summary|label: 'Rate'|label: 'Cages'|_LogoutButton\(|kRoosterTextScale\)", line):
            print(f'  {p}:{n}: {line.strip()[:90]}')
