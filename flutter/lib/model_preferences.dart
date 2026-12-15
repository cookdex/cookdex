// Older versions stored the ID alone. A matching row was a preset, even if
// the user had originally typed the ID. Only these two exact IDs move.
const _removedPresets = {'gemini-3.8-flash', 'gemini-3.1-pro-preview'};
// The picker accepts up to 100 characters. Both native stores and Android
// backup accept 120. Keep these two markers outside the user-enterable space
// so even a custom ID resembling a marker is preserved verbatim.
final _customMarkers = {
  for (final id in _removedPresets)
    id: '.cookdex-custom.$id'.padRight(101, '_'),
};

// A new custom choice can deliberately name a former preset. Distinguish it
// at the storage boundary only, including in the native import preference.
String modelForStorage(String id) => _customMarkers[id] ?? id;

({String model, String thinking}) restoreModel(String id, String thinking) {
  if (_removedPresets.contains(id)) {
    return (
      model: 'gemini-4-hydrogen',
      thinking: thinking == 'minimal' ? 'low' : thinking,
    );
  }
  for (final entry in _customMarkers.entries) {
    if (id == entry.value) return (model: entry.key, thinking: thinking);
  }
  return (model: id, thinking: thinking);
}
