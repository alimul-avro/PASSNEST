import '../models/record_type.dart';
import '../models/vault_record.dart';

enum VaultSort {
  recentlyUpdated,
  recentlyCreated,
  nameAscending,
  nameDescending;

  String get label {
    switch (this) {
      case VaultSort.recentlyUpdated:
        return 'Recently modified';
      case VaultSort.recentlyCreated:
        return 'Recently created';
      case VaultSort.nameAscending:
        return 'Name A–Z';
      case VaultSort.nameDescending:
        return 'Name Z–A';
    }
  }
}

/// Immutable list filter used by every vault list view.
class VaultQuery {
  const VaultQuery({
    this.search = '',
    this.types = const <RecordType>{},
    this.categoryId,
    this.favoritesOnly = false,
    this.tag,
    this.sort = VaultSort.recentlyUpdated,
    this.bySite = false,
  });

  /// Whether the list is shown under the names of the websites.
  final bool bySite;

  final String search;
  final Set<RecordType> types;
  final String? categoryId;
  final bool favoritesOnly;
  final String? tag;
  final VaultSort sort;

  bool get isFiltering =>
      search.trim().isNotEmpty ||
      types.isNotEmpty ||
      categoryId != null ||
      favoritesOnly ||
      tag != null;

  VaultQuery copyWith({
    String? search,
    Set<RecordType>? types,
    String? categoryId,
    bool clearCategory = false,
    bool? favoritesOnly,
    String? tag,
    bool clearTag = false,
    VaultSort? sort,
    bool? bySite,
  }) {
    return VaultQuery(
      search: search ?? this.search,
      types: types ?? this.types,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      tag: clearTag ? null : (tag ?? this.tag),
      sort: sort ?? this.sort,
      bySite: bySite ?? this.bySite,
    );
  }

  /// [groups] are the chosen group and the groups inside it.
  bool matches(VaultRecord record,
      {String categoryName = '', Set<String>? groups}) {
    if (favoritesOnly && !record.favorite) {
      return false;
    }
    if (types.isNotEmpty && !types.contains(record.type)) {
      return false;
    }
    if (categoryId != null &&
        !(groups?.contains(record.categoryId) ??
            record.categoryId == categoryId)) {
      return false;
    }
    if (tag != null &&
        !record.tags
            .any((value) => value.toLowerCase() == tag!.toLowerCase())) {
      return false;
    }
    final needle = search.trim().toLowerCase();
    if (needle.isEmpty) {
      return true;
    }
    if (record.searchableText.contains(needle)) {
      return true;
    }
    if (categoryName.isNotEmpty &&
        categoryName.toLowerCase().contains(needle)) {
      return true;
    }
    return false;
  }

  List<VaultRecord> apply(
    List<VaultRecord> records, {
    Map<String, String> categoryNames = const <String, String>{},
    Set<String>? groups,
  }) {
    final filtered = records
        .where((record) => matches(
              record,
              categoryName: categoryNames[record.categoryId] ?? '',
              groups: groups,
            ))
        .toList(growable: false);
    final sorted = List<VaultRecord>.from(filtered);
    switch (sort) {
      case VaultSort.recentlyUpdated:
        sorted.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case VaultSort.recentlyCreated:
        sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case VaultSort.nameAscending:
        sorted.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case VaultSort.nameDescending:
        sorted.sort(
            (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
        break;
    }
    return sorted;
  }
}
