import 'package:cloud_firestore/cloud_firestore.dart';

/// Small, forgiving readers for Firestore data. A missing or wrong-typed field
/// falls back to a default instead of throwing, so one odd document can't
/// stop a whole list from loading (the old app's enum parsing could).
typedef Json = Map<String, dynamic>;

String readString(Json j, String key, [String fallback = '']) {
  final v = j[key];
  return v is String ? v : fallback;
}

String? readStringOrNull(Json j, String key) {
  final v = j[key];
  return v is String && v.isNotEmpty ? v : null;
}

double? readDouble(Json j, String key) {
  final v = j[key];
  return v is num ? v.toDouble() : null;
}

int? readInt(Json j, String key) {
  final v = j[key];
  return v is num ? v.round() : null;
}

bool readBool(Json j, String key, [bool fallback = false]) {
  final v = j[key];
  return v is bool ? v : fallback;
}

DateTime? readDate(Json j, String key) {
  final v = j[key];
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  return null;
}

List<String> readStringList(Json j, String key) {
  final v = j[key];
  if (v is! List) return const [];
  return v.whereType<String>().toList();
}

List<T> readObjectList<T>(Json j, String key, T Function(Json) fromJson) {
  final v = j[key];
  if (v is! List) return const [];
  return v
      .whereType<Map<Object?, Object?>>()
      .map((m) => fromJson(Map<String, dynamic>.from(m)))
      .toList();
}

Json readMap(Json j, String key) {
  final v = j[key];
  if (v is Map<String, dynamic>) return v;
  if (v is Map<Object?, Object?>) return Map<String, dynamic>.from(v);
  return const {};
}

/// Removes null values so documents stay small and optional fields are absent.
Json compact(Json j) => {
      for (final e in j.entries)
        if (e.value != null) e.key: e.value,
    };

/// A plan date as stored in Firestore: "2026-12-18", with no time zone, so a
/// meal never moves to another day when someone travels.
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime parseDateKey(String key) {
  final parts = key.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}
