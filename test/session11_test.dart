
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:session11_quakes/main.dart';

void main() {
  final feed = QuakeFeed.parse(sampleJson);

  // ========================================
  // 絞り込み機能：単体テスト5件
  // ========================================

  group('Filter: deterministic fixture', () {
    test(
      'all preserves order and includes unknown; does not mutate input',
      () {
        final before =
            feed.events.map((q) => q.id).toList();

        final all = filterQuakes(feed.events, null);

        expect(all.map((q) => q.id), before);
        expect(all.length, 6);
        expect(all.any((q) => q.mag == null), isTrue);
        expect(identical(all, feed.events), isFalse);

        all.clear();

        expect(feed.events.map((q) => q.id), before);
      },
    );

    test(
      'M5 includes boundary, excludes lower and unknown',
      () {
        final result = filterQuakes(feed.events, 5.0);

        expect(
          result.map((q) => q.mag),
          [6.1, 5.2, 5.0],
        );
      },
    );

    test('M6 gives one event', () {
      final result = filterQuakes(feed.events, 6.0);

      expect(
        result.map((q) => q.mag),
        [6.1],
      );
    });

    test('M7 gives zero; empty list is valid', () {
      expect(
        filterQuakes(feed.events, 7.0),
        isEmpty,
      );

      expect(
        filterQuakes([], null),
        isEmpty,
      );
    });

    test('filter all events before limiting to ten', () {
      final data = [
        for (var i = 0; i < 11; i++)
          Quake(
            'new-$i',
            4.8,
            'sample',
            100 - i,
            '{}',
          ),
        const Quake(
          'old-match',
          5.0,
          'sample',
          1,
          '{}',
        ),
      ];

      expect(
        filterQuakes(data, 5.0)
            .take(10)
            .map((q) => q.id),
        ['old-match'],
      );
    });
  });

  // ========================================
  // 第10回の機能を守る回帰テスト4件
  // ========================================

  group('Regression: API contract and parser', () {
    test(
      'parser preserves source count and sorts newest first',
      () {
        expect(feed.receivedCount, 6);

        expect(
          feed.events.map((q) => q.id),
          [
            'training-F',
            'training-E',
            'training-D',
            'training-C',
            'training-B',
            'training-A',
          ],
        );

        expect(feed.events.last.mag, 4.5);
        expect(feed.events.first.mag, isNull);

        expect(
          jst(0),
          '1970-01-01 09:00:00 JST',
        );
      },
    );

    test('GET 200 and UTF-8 body returns feed', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url, Uri.parse(feedUrl));

        return http.Response.bytes(
          utf8.encode(sampleJson),
          200,
        );
      });

      addTearDown(client.close);

      final result = await fetchFeed(client);

      expect(result.events.length, 6);
      expect(
        result.events.first.place,
        contains('架空'),
      );
    });

    test(
      'HTTP 503 fails rather than showing zero',
      () async {
        final client = MockClient(
          (_) async => http.Response(
            'unavailable',
            503,
          ),
        );

        addTearDown(client.close);

        await expectLater(
          fetchFeed(client),
          throwsFormatException,
        );
      },
    );

    test('invalid JSON fails', () async {
      final client = MockClient(
        (_) async => http.Response(
          'not json',
          200,
        ),
      );

      addTearDown(client.close);

      await expectLater(
        fetchFeed(client),
        throwsFormatException,
      );
    });
  });

  // ========================================
  // Widgetテスト1件
  // ========================================

  testWidgets(
    'Sample UI changes counts, empty message and restores all',
    (tester) async {
      tester.view.physicalSize = const Size(
        1000,
        1400,
      );

      tester.view.devicePixelRatio = 1.0;

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final counts = find.byKey(
        const ValueKey('session11-counts'),
      );

      final emptyFilter = find.byKey(
        const ValueKey('session11-empty-filter'),
      );

      final emptyFeed = find.byKey(
        const ValueKey('session11-empty-feed'),
      );

      String visibleTexts() {
        return tester
            .widgetList<Text>(find.byType(Text))
            .map(
              (widget) =>
                  widget.data ??
                  widget.textSpan?.toPlainText() ??
                  '',
            )
            .join(' | ');
      }

      Future<void> selectFilter(String label) async {
        final chip = find.widgetWithText(
          ChoiceChip,
          label,
        );

        expect(
          chip,
          findsOneWidget,
          reason: visibleTexts(),
        );

        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();

        expect(
          chip.hitTestable(),
          findsOneWidget,
        );

        await tester.tap(chip.hitTestable());
        await tester.pumpAndSettle();

        expect(
          tester.widget<ChoiceChip>(chip).selected,
          isTrue,
        );
      }

      void verifyCounts(int matched) {
        expect(
          counts,
          findsOneWidget,
          reason: visibleTexts(),
        );

        expect(
          tester.widget<Text>(counts).data,
          '受信レコード 6件／地震 6件'
          '／一致 $matched件／表示 $matched件'.replaceAll(
            '$matched件',
            '${matched}件',
          ),
        );

        expect(emptyFeed, findsNothing);
      }

      await tester.pumpWidget(
        const Session11App(),
      );

      final sample = find.widgetWithText(
        OutlinedButton,
        '模擬データで練習',
      );

      expect(sample, findsOneWidget);

      await tester.ensureVisible(sample);
      await tester.pumpAndSettle();

      expect(
        sample.hitTestable(),
        findsOneWidget,
      );

      await tester.tap(sample.hitTestable());
      await tester.pumpAndSettle();

      // 全件表示：6件。
      verifyCounts(6);
      expect(emptyFilter, findsNothing);

      // M5.0以上：3件。
      await selectFilter('M5.0以上');

      verifyCounts(3);
      expect(emptyFilter, findsNothing);

      // M7.0以上：0件。
      await selectFilter('M7.0以上');

      verifyCounts(0);

      expect(
        emptyFilter,
        findsOneWidget,
        reason: visibleTexts(),
      );

      expect(
        tester.widget<Text>(emptyFilter).data,
        '条件に一致する地震は0件です（取得失敗ではありません）',
      );

      await tester.ensureVisible(emptyFilter);
      await tester.pumpAndSettle();

      expect(
        tester
            .getRect(find.byType(ListView))
            .contains(tester.getCenter(emptyFilter)),
        isTrue,
      );

      // 全件へ戻す：6件。
      await selectFilter('全件');

      verifyCounts(6);
      expect(emptyFilter, findsNothing);
    },
  );
}

// END SESSION11 TEST
