import 'package:flutter_test/flutter_test.dart';

/// Live API smoke lives in `tool/smoke_movie_api.dart` (`dart run`),
/// because `flutter_test` can interfere with real sockets on this machine.
void main() {
  test('placeholder — run dart run tool/smoke_movie_api.dart for live API', () {
    expect(true, isTrue);
  });
}
