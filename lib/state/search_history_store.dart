import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'meimei_search_history';
const _max = 12;

class SearchHistoryStore extends ChangeNotifier {
  SearchHistoryStore(this._prefs) {
    final raw = _prefs.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        _items = (jsonDecode(raw) as List).map((e) => '$e').toList();
      } catch (_) {
        _items = [];
      }
    }
  }

  final SharedPreferences _prefs;
  List<String> _items = [];

  List<String> get items => List.unmodifiable(_items);

  Future<void> add(String keyword) async {
    final q = keyword.trim();
    if (q.isEmpty) return;
    _items = [q, ..._items.where((e) => e != q)].take(_max).toList();
    await _prefs.setString(_key, jsonEncode(_items));
    notifyListeners();
  }

  Future<void> remove(String keyword) async {
    _items = _items.where((e) => e != keyword).toList();
    await _prefs.setString(_key, jsonEncode(_items));
    notifyListeners();
  }

  Future<void> clear() async {
    _items = [];
    await _prefs.remove(_key);
    notifyListeners();
  }
}
