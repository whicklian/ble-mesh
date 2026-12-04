import 'dart:collection';
import 'package:flutter/foundation.dart';

enum LogSeverity { debug, info, warn, error }

class AppLogEntry {
  const AppLogEntry({
    required this.timestamp,
    required this.severity,
    required this.tag,
    required this.message,
  });

  final DateTime timestamp;
  final LogSeverity severity;
  final String tag;
  final String message;
}

/// Bounded in-app diagnostic logger that never records decrypted message bodies.
class AppLogger {
  AppLogger({this.maxEntries = 200});

  final int maxEntries;
  final ListQueue<AppLogEntry> _entries = ListQueue<AppLogEntry>();
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  List<AppLogEntry> get entries => _entries.toList(growable: false);

  void log(LogSeverity severity, String tag, String message) {
    if (_entries.length >= maxEntries) {
      _entries.removeFirst();
    }
    _entries.addLast(
      AppLogEntry(
        timestamp: DateTime.now(),
        severity: severity,
        tag: tag,
        message: message,
      ),
    );
    revision.value++;
    if (kDebugMode) {
      debugPrint('[${severity.name.toUpperCase()}][$tag] $message');
    }
  }

  void info(String tag, String message) => log(LogSeverity.info, tag, message);
  void warn(String tag, String message) => log(LogSeverity.warn, tag, message);
  void error(String tag, String message) => log(LogSeverity.error, tag, message);

  void clear() {
    _entries.clear();
    revision.value++;
  }
}
