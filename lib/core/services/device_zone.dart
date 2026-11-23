import 'package:timezone/timezone.dart' as tz;

import 'day_boundary.dart';

/// Picks a starting IANA zone for a new install from the device's current UTC
/// offset (the OS zone *name* is not an IANA id on Windows). It is only a
/// default; the user can choose any zone in settings.
String guessDeviceTimeZone([DateTime? now]) {
  DayClock.ensureTimeZones();
  final n = now ?? DateTime.now();
  final offset = n.timeZoneOffset;
  const preferred = [
    'Asia/Taipei', 'Asia/Tokyo', 'Asia/Seoul', 'Asia/Bangkok', 'Asia/Kolkata',
    'Asia/Dubai', 'Europe/London', 'Europe/Berlin', 'Europe/Helsinki',
    'America/New_York', 'America/Chicago', 'America/Denver',
    'America/Los_Angeles', 'America/Sao_Paulo', 'Australia/Sydney',
    'Pacific/Auckland', 'UTC',
  ];
  bool matches(String name) =>
      tz.TZDateTime.from(n, DayClock.locationOf(name)).timeZoneOffset == offset;
  for (final name in preferred) {
    if (matches(name)) return name;
  }
  for (final name in DayClock.zoneNames) {
    if (matches(name)) return name;
  }
  return 'UTC';
}
