import 'package:flutter_test/flutter_test.dart';
import 'package:meimei_application/state/history_store.dart';

void main() {
  group('resume helpers', () {
    test('isEpisodeCompleted by ratio', () {
      expect(isEpisodeCompleted(90, 100), isTrue);
      expect(isEpisodeCompleted(50, 100), isFalse);
    });

    test('isEpisodeCompleted by outro', () {
      expect(isEpisodeCompleted(80, 100, outroStart: 75), isTrue);
      expect(isEpisodeCompleted(70, 100, outroStart: 75), isFalse);
    });

    test('getValidResumeSeconds thresholds', () {
      expect(getValidResumeSeconds(10, 100), 0);
      expect(getValidResumeSeconds(45, 100), 45);
      expect(getValidResumeSeconds(95, 100), 0);
    });

    test('getValidResumeSeconds respects outro', () {
      expect(getValidResumeSeconds(80, 100, outroStart: 75), 0);
      expect(getValidResumeSeconds(60, 100, outroStart: 75), 60);
    });

    test('parseEpisodeIndexFromName', () {
      expect(parseEpisodeIndexFromName('第12集'), 12);
      expect(parseEpisodeIndexFromName('第 3 集'), 3);
      expect(parseEpisodeIndexFromName('EP08'), 8);
      expect(parseEpisodeIndexFromName('e15'), 15);
      expect(parseEpisodeIndexFromName('42'), 42);
      expect(parseEpisodeIndexFromName('继续观看'), isNull);
      expect(parseEpisodeIndexFromName(null), isNull);
    });
  });
}
