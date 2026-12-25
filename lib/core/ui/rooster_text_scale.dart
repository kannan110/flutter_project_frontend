import 'package:flutter/widgets.dart';

/// Whole-app text size. 1.0 = normal. Change this one number to adjust.
const double kRoosterTextScale = 1.2;

class RoosterTextScale extends StatelessWidget {
  const RoosterTextScale({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.maybeOf(context) ??
        MediaQueryData.fromView(View.of(context));
    final s = (mq.textScaler.scale(1) * kRoosterTextScale).clamp(1.0, 1.8).toDouble();
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear(s)),
      child: child,
    );
  }
}
