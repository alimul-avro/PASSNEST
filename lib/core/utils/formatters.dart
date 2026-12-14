/// Local, dependency-free formatting helpers. No locale data is downloaded.
class Formats {
  const Formats._();

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Example: `May 25, 2020`.
  static String date(DateTime? value) {
    if (value == null) {
      return '—';
    }
    final local = value.toLocal();
    return '${_months[local.month - 1]} ${local.day}, ${local.year}';
  }

  /// Example: `May 25, 2020 · 14:08`.
  static String dateTime(DateTime? value) {
    if (value == null) {
      return '—';
    }
    final local = value.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${date(local)} · $hour:$minute';
  }

  /// Short ISO-8601 UTC form used inside encrypted payloads.
  static String isoUtc(DateTime value) => value.toUtc().toIso8601String();

  static DateTime? parseIso(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value)?.toUtc();
    }
    return null;
  }

  static String relative(DateTime? value) {
    if (value == null) {
      return 'Never';
    }
    final now = DateTime.now().toUtc();
    final diff = now.difference(value.toUtc());
    if (diff.inSeconds < 60) {
      return 'Just now';
    }
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return '$m ${m == 1 ? 'minute' : 'minutes'} ago';
    }
    if (diff.inHours < 24) {
      final h = diff.inHours;
      return '$h ${h == 1 ? 'hour' : 'hours'} ago';
    }
    if (diff.inDays < 30) {
      final d = diff.inDays;
      return '$d ${d == 1 ? 'day' : 'days'} ago';
    }
    return date(value);
  }

  static String durationLabel(Duration value) {
    if (value.inSeconds < 60) {
      return '${value.inSeconds} seconds';
    }
    final minutes = value.inMinutes;
    if (minutes < 60) {
      return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
    }
    final hours = value.inHours;
    return '$hours ${hours == 1 ? 'hour' : 'hours'}';
  }

  static String plural(int count, String singular, [String? pluralForm]) {
    return count == 1 ? singular : (pluralForm ?? '${singular}s');
  }
}
