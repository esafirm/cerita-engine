import 'dart:typed_data';

/// The points a route coverage search has explored, by the 128-bit hash of their key, with the earliest run that
/// explored each (authoring tools §6.6). Full keys would take about 1 GB on Seawall. At a few million points the
/// chance that two keys share a hash is far below one in a billion.
///
/// Open addressing in typed lists: 17 bytes a slot, kept at most half full.
class PointSet {
  Int64List _high = Int64List(1 << 12);
  Int64List _low = Int64List(1 << 12);

  /// The run of each slot, from 1. 0 is an empty slot.
  Uint8List _runs = Uint8List(1 << 12);
  int _length = 0;

  /// Number of points stored.
  int get length => _length;

  /// Records that [run] explores the point with [key]. True when it should: the point is new, or only a later
  /// run explored it. Runs are numbered from 1 and must fit in a byte.
  bool visit(String key, int run) {
    final (high, low) = hash128(key);
    var slot = low & (_runs.length - 1);
    while (true) {
      final seen = _runs[slot];
      if (seen == 0) break;
      if (_high[slot] == high && _low[slot] == low) {
        if (seen <= run) return false;
        _runs[slot] = run;
        return true;
      }
      slot = (slot + 1) & (_runs.length - 1);
    }
    _high[slot] = high;
    _low[slot] = low;
    _runs[slot] = run;
    if (++_length * 2 > _runs.length) _grow();
    return true;
  }

  void _grow() {
    final high = _high, low = _low, runs = _runs;
    _high = Int64List(runs.length * 2);
    _low = Int64List(runs.length * 2);
    _runs = Uint8List(runs.length * 2);
    final mask = _runs.length - 1;
    for (var i = 0; i < runs.length; i++) {
      if (runs[i] == 0) continue;
      var slot = low[i] & mask;
      while (_runs[slot] != 0) {
        slot = (slot + 1) & mask;
      }
      _high[slot] = high[i];
      _low[slot] = low[i];
      _runs[slot] = runs[i];
    }
  }
}

/// Two independent 64-bit hashes of [key]: FNV-1a, and a multiply-rotate hash finished with MurmurHash3's mixer.
/// Relies on the Dart VM's wrapping 64-bit integers.
(int, int) hash128(String key) {
  var a = 0xcbf29ce484222325;
  var b = 0x2545f4914f6cdd1d;
  for (var i = 0; i < key.length; i++) {
    final c = key.codeUnitAt(i);
    a = (a ^ c) * 0x100000001b3;
    b = (b + c) * 0x9e3779b97f4a7c15;
    b = (b << 31) | (b >>> 33);
  }
  b ^= key.length;
  b ^= b >>> 33;
  b *= 0xff51afd7ed558ccd;
  b ^= b >>> 33;
  b *= 0xc4ceb9fe1a85ec53;
  b ^= b >>> 33;
  return (a, b);
}
