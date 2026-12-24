/// Merges an authoritative newest conversation page with rows the member
/// already had open. Rows older than the page stay visible; rows at or after
/// its first row are the server's page exactly, so take-backs and removals do
/// not linger. Conversation pages are not snapshot-isolated: a row created
/// after the server read can wait for the next page.
library;

int _compareRows<T>(T a, T b, String Function(T) id, String Function(T) createdAt) {
  final at = DateTime.parse(createdAt(a)).compareTo(DateTime.parse(createdAt(b)));
  if (at != 0) return at;
  return id(a).compareTo(id(b));
}

List<T> mergeConversationLatest<T>({
  required List<T> current,
  required List<T> latest,
  required String Function(T) id,
  required String Function(T) createdAt,
}) {
  if (latest.isEmpty) return <T>[];
  final first = latest.first;
  final latestIds = latest.map(id).toSet();
  final retained = <T>[];
  for (final row in current) {
    if (latestIds.contains(id(row))) continue;
    if (_compareRows(row, first, id, createdAt) < 0) retained.add(row);
  }
  return [...retained, ...latest]..sort((a, b) => _compareRows(a, b, id, createdAt));
}
