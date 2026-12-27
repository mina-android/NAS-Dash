import 'package:intl/intl.dart';

/// Centralized, English-only formatting helpers and cached regex/date formatters.
class FormatUtils {
  FormatUtils._();

  static const String placeholder = '—';

  static const List<String> _iecByteUnits = [
    'B',
    'KiB',
    'MiB',
    'GiB',
    'TiB',
    'PiB',
  ];

  static const List<String> _iecByteRateUnits = [
    'B/s',
    'KiB/s',
    'MiB/s',
    'GiB/s',
    'TiB/s',
  ];

  static const List<String> _siBitRateUnits = [
    'b/s',
    'Kb/s',
    'Mb/s',
    'Gb/s',
    'Tb/s',
  ];

  // Cached DateFormat instances (compatible with intl 0.19 and 0.20).
  static final DateFormat _clockFormat = DateFormat('HH:mm');
  static final DateFormat _shortDateFormat = DateFormat('MMM d');
  static final DateFormat _dateTimeFormat = DateFormat('MMM d, HH:mm');
  static final DateFormat _dayDateFormat = DateFormat('EEE, MMM d');

  // Cached RegExp instances.
  static final RegExp macAddressRegex = RegExp(
    r'^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$',
  );
  static final RegExp appNameCleanupRegex = RegExp(r'[^a-zA-Z0-9]+');

  /// Formats a byte count using IEC binary units (`B`, `KiB`, `MiB`, `GiB`,
  /// `TiB`, `PiB`), dividing by `1024`.
  ///
  /// Returns `'—'` for `null`, negative, `NaN`, or infinite values.
  static String formatBytes(num? bytes, {int decimals = 1}) {
    if (bytes == null || bytes.isNaN || bytes.isInfinite || bytes < 0) {
      return placeholder;
    }

    double value = bytes.toDouble();
    int unitIndex = 0;
    while (value >= 1024 && unitIndex < _iecByteUnits.length - 1) {
      value /= 1024;
      unitIndex++;
    }

    final int effectiveDecimals = unitIndex == 0 ? 0 : decimals;
    return '${value.toStringAsFixed(effectiveDecimals)} ${_iecByteUnits[unitIndex]}';
  }

  /// Formats a byte-per-second throughput as bits per second (`b/s`, `Kb/s`,
  /// `Mb/s`, `Gb/s`, `Tb/s`), multiplying by `8` and scaling by `1000`.
  ///
  /// Returns `'—'` for `null`, negative, `NaN`, or infinite values.
  static String formatBitRate(num? bytesPerSec, {int decimals = 1}) {
    if (bytesPerSec == null ||
        bytesPerSec.isNaN ||
        bytesPerSec.isInfinite ||
        bytesPerSec < 0) {
      return placeholder;
    }

    double bits = bytesPerSec.toDouble() * 8;
    int unitIndex = 0;
    while (bits >= 1000 && unitIndex < _siBitRateUnits.length - 1) {
      bits /= 1000;
      unitIndex++;
    }

    final int effectiveDecimals = unitIndex == 0 ? 0 : decimals;
    return '${bits.toStringAsFixed(effectiveDecimals)} ${_siBitRateUnits[unitIndex]}';
  }

  /// Formats a byte-per-second throughput using IEC binary units (`B/s`,
  /// `KiB/s`, `MiB/s`, `GiB/s`, `TiB/s`), dividing by `1024`.
  ///
  /// Returns `'—'` for `null`, negative, `NaN`, or infinite values.
  static String formatByteRate(num? bytesPerSec, {int decimals = 1}) {
    if (bytesPerSec == null ||
        bytesPerSec.isNaN ||
        bytesPerSec.isInfinite ||
        bytesPerSec < 0) {
      return placeholder;
    }

    double value = bytesPerSec.toDouble();
    int unitIndex = 0;
    while (value >= 1024 && unitIndex < _iecByteRateUnits.length - 1) {
      value /= 1024;
      unitIndex++;
    }

    final int effectiveDecimals = unitIndex == 0 ? 0 : decimals;
    return '${value.toStringAsFixed(effectiveDecimals)} ${_iecByteRateUnits[unitIndex]}';
  }

  /// Formats a byte-per-second throughput as either bytes/s (default) or bits/s.
  ///
  /// Returns `'—'` for `null`, negative, `NaN`, or infinite values.
  static String formatRate(
    num? bytesPerSec, {
    int decimals = 1,
    bool asBits = false,
  }) {
    return asBits
        ? formatBitRate(bytesPerSec, decimals: decimals)
        : formatByteRate(bytesPerSec, decimals: decimals);
  }

  /// Strips subsecond/microsecond decimals from a TrueNAS uptime string.
  ///
  /// Returns `'—'` if [uptime] is `null` or empty after trimming.
  static String stripUptimeDecimals(String? uptime) {
    if (uptime == null) return placeholder;
    final stripped = uptime.split('.').first.trim();
    return stripped.isEmpty ? placeholder : stripped;
  }

  /// Formats uptime seconds into `Xd Xh Xm`, `Xh Xm`, or `Xm`.
  ///
  /// Returns `'—'` for `null`, negative, `NaN`, or infinite values.
  static String formatUptimeSeconds(num? seconds) {
    if (seconds == null ||
        seconds.isNaN ||
        seconds.isInfinite ||
        seconds < 0) {
      return placeholder;
    }

    final int totalMinutes = seconds ~/ 60;
    final int days = totalMinutes ~/ (24 * 60);
    final int hours = (totalMinutes % (24 * 60)) ~/ 60;
    final int minutes = totalMinutes % 60;

    if (days > 0) return '${days}d ${hours}h ${minutes}m';
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  /// Formats a percentage value cleanly with `%` without clamping.
  ///
  /// Returns `'—'` for `null`, `NaN`, or infinite values.
  static String formatPercent(num? value, {int decimals = 1}) {
    if (value == null || value.isNaN || value.isInfinite) {
      return placeholder;
    }
    return '${value.toStringAsFixed(decimals)}%';
  }

  /// Formats a Celsius temperature value as e.g. `42°C`.
  ///
  /// Returns `'—'` for `null`, `NaN`, or infinite values.
  static String formatTempC(num? celsius, {int decimals = 0}) {
    if (celsius == null || celsius.isNaN || celsius.isInfinite) {
      return placeholder;
    }
    return '${celsius.toStringAsFixed(decimals)}°C';
  }

  /// Formats time as `HH:mm`.
  static String formatClock(DateTime dateTime) => _clockFormat.format(dateTime);

  /// Formats date as `MMM d`.
  static String formatShortDate(DateTime dateTime) =>
      _shortDateFormat.format(dateTime);

  /// Formats timestamp as `MMM d, HH:mm`.
  static String formatDateTime(DateTime dateTime) =>
      _dateTimeFormat.format(dateTime);

  /// Formats date as `EEE, MMM d`.
  static String formatDayDate(DateTime dateTime) =>
      _dayDateFormat.format(dateTime);
}
