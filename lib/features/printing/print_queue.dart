/// Print jobs that could not be delivered, kept on this device and retried,
/// so a printer that is off or out of range never loses a KOT or bill.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'print_models.dart';

enum PrintPayloadKind { raw, pdf }

class PrintJob {
  const PrintJob({
    required this.id,
    required this.printer,
    required this.label,
    required this.kind,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  final String id;

  /// Snapshot of the printer at the time, so a retry doesn't need a lookup.
  final PrinterConfig printer;
  final String label;
  final PrintPayloadKind kind;
  final Uint8List payload;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;

  PrintJob failedAgain(String error) => PrintJob(
    id: id,
    printer: printer,
    label: label,
    kind: kind,
    payload: payload,
    createdAt: createdAt,
    attempts: attempts + 1,
    lastError: error,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'printer': printer.toJson(),
    'label': label,
    'kind': kind.name,
    'payload': base64Encode(payload),
    'created_at': createdAt.toIso8601String(),
    'attempts': attempts,
    'last_error': lastError,
  };

  factory PrintJob.fromJson(Map<String, dynamic> json) => PrintJob(
    id: json['id'] as String,
    printer: PrinterConfig.fromJson(json['printer'] as Map<String, dynamic>),
    label: json['label'] as String? ?? '',
    kind: json['kind'] == 'pdf' ? PrintPayloadKind.pdf : PrintPayloadKind.raw,
    payload: base64Decode(json['payload'] as String),
    createdAt: DateTime.parse(json['created_at'] as String),
    attempts: (json['attempts'] as num?)?.toInt() ?? 0,
    lastError: json['last_error'] as String?,
  );
}

class PrintQueue {
  PrintQueue({
    SharedPreferences? prefs,
    this.maxJobs = 50,
    this.maxAge = const Duration(hours: 12),
  }) : _prefs = prefs;

  static const _key = 'print_queue_v1';

  SharedPreferences? _prefs;
  final int maxJobs;

  /// A KOT that is hours old is worse than none, so old jobs are dropped.
  final Duration maxAge;

  Future<SharedPreferences> get _store async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// Jobs still worth printing, oldest first. Expired or unreadable entries
  /// are dropped.
  Future<List<PrintJob>> load({DateTime? now}) async {
    final raw = (await _store).getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    final cutoff = (now ?? DateTime.now()).subtract(maxAge);
    final jobs = <PrintJob>[];
    try {
      for (final e in jsonDecode(raw) as List<dynamic>) {
        try {
          final job = PrintJob.fromJson(e as Map<String, dynamic>);
          if (job.createdAt.isAfter(cutoff)) jobs.add(job);
        } on Object {
          // Skip one bad entry, keep the rest.
        }
      }
    } on FormatException {
      return const [];
    }
    return jobs;
  }

  Future<void> save(List<PrintJob> jobs) async {
    final kept = jobs.length > maxJobs
        ? jobs.sublist(jobs.length - maxJobs)
        : jobs;
    await (await _store).setString(
      _key,
      jsonEncode([for (final j in kept) j.toJson()]),
    );
  }
}
