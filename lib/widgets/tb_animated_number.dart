import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';

/// Integer counter that eases to each new value with tabular figures, so live
/// counts (alarms, online devices) animate without jitter. Static when the
/// system asks for reduced motion.
class TbAnimatedNumber extends StatelessWidget {
  const TbAnimatedNumber({
    super.key,
    required this.value,
    this.style,
    this.suffix = '',
  });

  final int value;
  final TextStyle? style;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final base =
        style ??
        Theme.of(context).textTheme.titleLarge ??
        TbTextStyles.titleMedium;
    final effective = TbTextStyles.tabular(base);

    if (MediaQuery.disableAnimationsOf(context)) {
      return Text('$value$suffix', style: effective);
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: DesignTokens.motionSlow,
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) =>
          Text('${animated.round()}$suffix', style: effective),
    );
  }
}
