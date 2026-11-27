import 'package:flutter/material.dart';

/// Spacing scale shared by every Core-Up screen (4-pt grid).
abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
}

abstract final class AppRadius {
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
}

/// Semantic colours for statuses that must stay readable in light and dark.
@immutable
class CoreStatusColors {
  const CoreStatusColors._({
    required this.workout,
    required this.completed,
    required this.rest,
    required this.recovery,
    required this.missed,
    required this.rescheduled,
    required this.premium,
    required this.warning,
    required this.danger,
    required this.success,
  });

  final Color workout, completed, rest, recovery, missed, rescheduled;
  final Color premium, warning, danger, success;

  static const _dark = CoreStatusColors._(
    workout: Color(0xff3d93ff),
    completed: Color(0xff3cc483),
    rest: Color(0xff8d9bb0),
    recovery: Color(0xff2fc2b0),
    missed: Color(0xffe8a93c),
    rescheduled: Color(0xff9d8cff),
    premium: Color(0xffffbe55),
    warning: Color(0xffffb547),
    danger: Color(0xffff6b6b),
    success: Color(0xff3cc483),
  );

  static const _light = CoreStatusColors._(
    workout: Color(0xff0966dc),
    completed: Color(0xff15824b),
    rest: Color(0xff5b6b80),
    recovery: Color(0xff0b7f72),
    missed: Color(0xff9a5c00),
    rescheduled: Color(0xff5b45d6),
    premium: Color(0xff9a5b00),
    warning: Color(0xff8f5200),
    danger: Color(0xffc62828),
    success: Color(0xff15824b),
  );

  static CoreStatusColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;
}

/// Durations respect the platform "reduce motion" preference.
Duration motion(BuildContext context, [int milliseconds = 220]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);
