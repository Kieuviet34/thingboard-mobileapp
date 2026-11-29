import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';

/// Tonal color trio for an alarm severity (or the cleared state).
@immutable
class AlarmTone {
  const AlarmTone({
    required this.accent,
    required this.container,
    required this.onContainer,
  });

  final Color accent;
  final Color container;
  final Color onContainer;

  static AlarmTone of(
    TbStatusColors c,
    AlarmSeverity severity, {
    bool cleared = false,
  }) {
    if (cleared) return forCleared(c);
    return switch (severity) {
      AlarmSeverity.critical => AlarmTone(
        accent: c.critical,
        container: c.criticalContainer,
        onContainer: c.onCriticalContainer,
      ),
      AlarmSeverity.major => AlarmTone(
        accent: c.major,
        container: c.majorContainer,
        onContainer: c.onMajorContainer,
      ),
      AlarmSeverity.minor => AlarmTone(
        accent: c.minor,
        container: c.minorContainer,
        onContainer: c.onMinorContainer,
      ),
      AlarmSeverity.warning => AlarmTone(
        accent: c.warning,
        container: c.warningContainer,
        onContainer: c.onWarningContainer,
      ),
      AlarmSeverity.indeterminate => AlarmTone(
        accent: c.indeterminate,
        container: c.indeterminateContainer,
        onContainer: c.onIndeterminateContainer,
      ),
    };
  }

  static AlarmTone forCleared(TbStatusColors c) => AlarmTone(
    accent: c.cleared,
    container: c.clearedContainer,
    onContainer: c.onClearedContainer,
  );
}
