import '../../../core/json.dart';
import '../../plan/domain/plan_entry.dart';

/// `households/{hid}`: the shared space for recipes, plan and list.
class Household {
  const Household({
    required this.id,
    required this.name,
    required this.ownerUid,
    required this.memberUids,
    this.memberNames = const {},
    this.weekStartsOn = DateTime.monday,
    this.mealTypes = MealType.values,
    this.staples = const [],
    this.aisleOverrides = const {},
    this.createdAt,
  });

  factory Household.fromJson(String id, Json j) {
    final enabled = readStringList(j, 'mealTypes');
    final overrides = readMap(j, 'aisleOverrides');
    final names = readMap(j, 'memberNames');
    return Household(
      id: id,
      name: readString(j, 'name', 'Our kitchen'),
      ownerUid: readString(j, 'ownerUid'),
      memberUids: readStringList(j, 'memberUids'),
      memberNames: {
        for (final e in names.entries)
          if (e.value is String) e.key: e.value as String,
      },
      weekStartsOn: readInt(j, 'weekStartsOn') ?? DateTime.monday,
      mealTypes: enabled.isEmpty
          ? MealType.values
          : [
              for (final m in MealType.values)
                if (enabled.contains(m.name)) m,
            ],
      staples: readStringList(j, 'staples'),
      aisleOverrides: {
        for (final e in overrides.entries)
          if (e.value is String) e.key: e.value as String,
      },
      createdAt: readDate(j, 'createdAt'),
    );
  }

  final String id;
  final String name;
  final String ownerUid;
  final List<String> memberUids;

  /// uid -> display name, for "added by Caitlyn".
  final Map<String, String> memberNames;

  /// DateTime.monday (1) ... DateTime.sunday (7).
  final int weekStartsOn;

  /// Which meal slots show in the planner.
  final List<MealType> mealTypes;

  /// Food keys left unticked when adding a week to the list (salt, oil...).
  final List<String> staples;

  /// foodKey -> aisle, remembered when someone moves an item.
  final Map<String, String> aisleOverrides;
  final DateTime? createdAt;

  Json toJson() => compact({
        'name': name,
        'ownerUid': ownerUid,
        'memberUids': memberUids,
        'memberNames': memberNames,
        'weekStartsOn': weekStartsOn,
        'mealTypes': [for (final m in mealTypes) m.name],
        'staples': staples,
        'aisleOverrides': aisleOverrides,
        'createdAt': createdAt,
      });
}

/// `users/{uid}`: profile and personal settings.
class AppUser {
  const AppUser({
    required this.uid,
    required this.displayName,
    required this.email,
    this.householdId,
    this.handle,
    this.metric = false,
    this.schemaVersion = 2,
    this.migratedAt,
  });

  factory AppUser.fromJson(String uid, Json j) => AppUser(
        uid: uid,
        displayName: readString(j, 'displayName'),
        email: readString(j, 'email'),
        householdId: readStringOrNull(j, 'householdId'),
        handle: readStringOrNull(j, 'handle'),
        metric: readString(j, 'units') == 'metric',
        schemaVersion: readInt(j, 'schemaVersion') ?? 2,
        migratedAt: readDate(j, 'migratedAt'),
      );

  final String uid;
  final String displayName;
  final String email;
  final String? householdId;
  final String? handle;
  final bool metric;
  final int schemaVersion;
  final DateTime? migratedAt;

  Json toJson() => compact({
        'displayName': displayName,
        'email': email,
        'householdId': householdId,
        'handle': handle,
        'units': metric ? 'metric' : 'us',
        'schemaVersion': schemaVersion,
        'migratedAt': migratedAt,
      });
}
