import 'package:flutter/foundation.dart';

import 'util/file_upload.dart' as web_util;

/// The APIs this user pinned, kept in the browser.
class Pins extends ChangeNotifier {
  static final Pins instance = Pins._();

  Pins._() {
    final raw = web_util.loadStoredSetting('pinnedApis');
    if (raw != null && raw.isNotEmpty) {
      _pinned.addAll(raw.split(',').where((s) => s.trim().isNotEmpty));
    }
  }

  final List<String> _pinned = [];

  List<String> get pinned => List.unmodifiable(_pinned);

  bool isPinned(String api) => _pinned.contains(api);

  void toggle(String api) {
    if (!_pinned.remove(api)) {
      _pinned.insert(0, api);
    }
    web_util.storeSetting('pinnedApis', _pinned.join(','));
    notifyListeners();
  }
}

/// What was added to or removed from the estate since this browser last looked.
class EstateDelta {
  final List<String> added;
  final List<String> removed;
  const EstateDelta(this.added, this.removed);

  bool get isEmpty => added.isEmpty && removed.isEmpty;

  static const _key = 'seenApis';

  /// Compares without saving, so the result survives a refresh until it is dismissed.
  static EstateDelta since(Iterable<String> currentApis) =>
      compare(web_util.loadStoredSetting(_key), currentApis);

  /// The comparison on its own, without browser storage.
  static EstateDelta compare(String? seen, Iterable<String> currentApis) {
    if (seen == null) {
      return const EstateDelta([], []);
    }
    final before = seen.split(',').where((s) => s.isNotEmpty).toSet();
    final now = currentApis.toSet();
    if (before.isEmpty) {
      return const EstateDelta([], []);
    }
    return EstateDelta(
      now.difference(before).toList()..sort(),
      before.difference(now).toList()..sort(),
    );
  }

  static void remember(Iterable<String> currentApis) {
    web_util.storeSetting(_key, currentApis.join(','));
  }

  /// Saves the estate the first time it is seen, as the baseline for [since].
  static void rememberFirstLook(Iterable<String> currentApis) {
    if (web_util.loadStoredSetting(_key) == null) remember(currentApis);
  }
}

/// The blast radius on screen, published by the map so the shell can put it in the address bar.
class FocusState extends ChangeNotifier {
  static final FocusState instance = FocusState._();
  FocusState._();

  String? _api;
  int _hops = 0;
  int _nodes = 0;
  int _direction = 0;

  String? get api => _api;

  /// Steps to the furthest API on the path, not the number of edges walked.
  int get hops => _hops;
  int get nodes => _nodes;

  /// 0 who it affects, 1 what it calls, 2 both.
  int get direction => _direction;
  bool get active => _api != null;

  void set(String? api, {int hops = 0, int nodes = 0, int direction = 0}) {
    if (_api == api && _hops == hops && _nodes == nodes && _direction == direction) return;
    _api = api;
    _hops = hops;
    _nodes = nodes;
    _direction = direction;
    notifyListeners();
  }
}
