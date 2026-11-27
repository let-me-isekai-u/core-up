import 'package:flutter/services.dart';

/// Premium endpoints require an IANA zone from the handset (e.g. Asia/Ho_Chi_Minh).
/// Order: --dart-define=CORE_TIME_ZONE override → native channel → offset fallback.
const _channel = MethodChannel('coreup/timezone');
const _override = String.fromEnvironment('CORE_TIME_ZONE');

/// Legacy tzdb aliases that some servers do not resolve.
const _aliases = {
  'Asia/Saigon': 'Asia/Ho_Chi_Minh',
  'Asia/Calcutta': 'Asia/Kolkata',
  'Asia/Katmandu': 'Asia/Kathmandu',
  'Asia/Rangoon': 'Asia/Yangon',
  'GMT': 'UTC',
  'Etc/UTC': 'UTC',
};

Future<String> deviceTimeZoneId() async {
  if (_override.isNotEmpty) return _override;
  try {
    final id = await _channel.invokeMethod<String>('getLocalTimezone');
    if (id != null && id.isNotEmpty) {
      final normalized = _aliases[id] ?? id;
      if (normalized == 'UTC' || normalized.contains('/')) return normalized;
    }
  } catch (_) {
    // Channel missing (tests, desktop): fall back to the current UTC offset.
  }
  return fallbackZoneForOffset(DateTime.now().timeZoneOffset);
}

/// Representative zone with the same current offset. Local dates match the
/// device except across a DST change, which Vietnam does not observe.
String fallbackZoneForOffset(Duration offset) {
  const known = {
    420: 'Asia/Ho_Chi_Minh',
    480: 'Asia/Singapore',
    540: 'Asia/Tokyo',
    330: 'Asia/Kolkata',
    0: 'UTC',
  };
  final minutes = offset.inMinutes;
  final match = known[minutes];
  if (match != null) return match;
  if (minutes % 60 == 0 && minutes.abs() <= 720) {
    final hours =
        -minutes ~/ 60; // Etc/GMT signs are inverted by POSIX convention.
    return hours == 0 ? 'UTC' : 'Etc/GMT${hours > 0 ? '+' : ''}$hours';
  }
  return 'UTC';
}
