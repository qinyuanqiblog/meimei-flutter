import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/meimei_palette.dart';

const _key = 'meimei_theme';

class ThemeStore extends ChangeNotifier {
  ThemeStore(this._prefs) {
    _id = _prefs.getString(_key) ?? MeimeiPalette.warmLight.id;
  }

  final SharedPreferences _prefs;
  late String _id;

  String get id => _id;

  MeimeiPalette get palette => MeimeiPalette.byId(_id);

  Future<void> select(String id) async {
    if (_id == id) return;
    _id = id;
    await _prefs.setString(_key, id);
    notifyListeners();
  }
}
