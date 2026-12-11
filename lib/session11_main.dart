// Shiny-lab AI x Flutter Session 11 starter. Learning tool, NOT an alert system.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const feedUrl =
    'https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_week.geojson';
// Fictional values for learning when offline. Not real earthquake records.
const sampleJson = '''
{
  "type": "FeatureCollection",
  "metadata": {
    "generated": 1767229200000,
    "count": 6
  },
  "features": [
    {
      "type": "Feature",
      "id": "training-A",
      "properties": {
        "type": "earthquake",
        "mag": 4.5,
        "place": "練習地域 A (架空)",
        "time": 1767225000000
      }
    },
    {
      "type": "Feature",
      "id": "training-B",
      "properties": {
        "type": "earthquake",
        "mag": 4.8,
        "place": "練習地域 B (架空)",
        "time": 1767225600000
      }
    },
    {
      "type": "Feature",
      "id": "training-C",
      "properties": {
        "type": "earthquake",
        "mag": 5.0,
        "place": "練習地域 C (架空)",
        "time": 1767226200000
      }
    },
    {
      "type": "Feature",
      "id": "training-D",
      "properties": {
        "type": "earthquake",
        "mag": 5.2,
        "place": "練習地域 D (架空)",
        "time": 1767226800000
      }
    },
    {
      "type": "Feature",
      "id": "training-E",
      "properties": {
        "type": "earthquake",
        "mag": 6.1,
        "place": "練習地域 E (架空)",
        "time": 1767227400000
      }
    },
    {
      "type": "Feature",
      "id": "training-F",
      "properties": {
        "type": "earthquake",
        "mag": null,
        "place": "練習地域 F (架空)",
        "time": 1767228000000
      }
    }
  ]
}
''';

// Convert Unix milliseconds (UTC) to a fixed Japanese time display.
String jst(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
      .add(const Duration(hours: 9));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}:${two(d.second)} JST';
}

class Quake {
  final String id;
  final double? mag;
  final String place;
  final int time;
  final String excerpt;
  const Quake(this.id, this.mag, this.place, this.time, this.excerpt);
}

class QuakeFeed {
  final int generated;
  final int receivedCount;
  final List<Quake> events;
  const QuakeFeed(this.generated, this.receivedCount, this.events);

  // JSON text -> Dart objects. Validate fields before showing them.
  factory QuakeFeed.parse(String body) {
    final root = jsonDecode(body);
    if (root is! Map<String, dynamic> || root['type'] != 'FeatureCollection') {
      throw const FormatException('FeatureCollectionではありません');
    }
    final meta = root['metadata'];
    final features = root['features'];
    if (meta is! Map<String, dynamic> || meta['generated'] is! int ||
        features is! List) {
      throw const FormatException('metadata / features の形式が違います');
    }
    final events = <Quake>[];
    for (final f in features) {
      if (f is! Map<String, dynamic> || f['properties'] is! Map<String, dynamic>) {
        throw const FormatException('イベントの形式が違います');
      }
      final p = f['properties'] as Map<String, dynamic>;
      if (p['type'] is! String) {
        throw const FormatException('イベント種別がありません');
      }
      if (p['type'] != 'earthquake') continue;
      final id = f['id'];
      final time = p['time'];
      final mag = p['mag'];
      final place = p['place'];
      if (id is! String || time is! int ||
          (mag != null && mag is! num) || (place != null && place is! String)) {
        throw const FormatException('地震データの型が違います');
      }
      events.add(Quake(
        id, (mag as num?)?.toDouble(), (place as String?) ?? '場所不明', time,
        const JsonEncoder.withIndent('  ').convert({
          'id': id, 'properties': {
            'mag': mag, 'place': place, 'time': time, 'type': p['type'],
          },
        }),
      ));
    }
    events.sort((a, b) => b.time.compareTo(a.time));
    return QuakeFeed(meta['generated'] as int, features.length, events);
  }
}

List<Quake> filterQuakes(List<Quake> events, double? minimum) {
  if (minimum == null) {
    return List<Quake>.of(events);
  }
  return events
      .where((q) => q.mag != null && q.mag! >= minimum)
      .toList();
}

// HTTP GET returns Future<Response>. A 200 response is only the first check.
Future<QuakeFeed> fetchFeed(http.Client client) async {
  final response = await client.get(Uri.parse(feedUrl))
      .timeout(const Duration(seconds: 12));
  if (response.statusCode != 200) {
    throw FormatException('HTTP ${response.statusCode}');
  }
  return QuakeFeed.parse(utf8.decode(response.bodyBytes));
}

void main() => runApp(const Session11App());

class Session11App extends StatelessWidget {
  const Session11App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: '第11回 世界の地震データ',
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      useMaterial3: true),
    home: const FeedPage(),
  );
}

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});
  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  static const List<(String, double?)> _filterOptions = [
    ('全件', null),
    ('M5.0以上', 5.0),
    ('M6.0以上', 6.0),
    ('M7.0以上', 7.0),
  ];

  bool _busy = false;
  bool _sample = false;
  String _status = '取得ボタンを押してみよう';
  QuakeFeed? _feed;
  int? _receivedAt;
  double? _minimum;

  Future<void> _fetch() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _sample = false;
      _feed = null; // Never present an old result as a new successful fetch.
      _receivedAt = null;
      _status = 'USGSへGETリクエストを送っています…';
    });
    final client = http.Client();
    try {
      final feed = await fetchFeed(client);
      if (!mounted) return;
      setState(() {
        _feed = feed;
        _receivedAt = DateTime.now().millisecondsSinceEpoch;
        _status = '取得・JSON解析に成功（HTTP 200）';
      });
    } on TimeoutException {
      if (mounted) setState(() => _status = '時間切れ。通信を確認して再取得してください');
    } catch (error) {
      if (mounted) setState(() => _status = '取得または解析に失敗: $error');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  void _loadSample() {
    final feed = QuakeFeed.parse(sampleJson);
    setState(() {
      _sample = true;
      _feed = feed;
      _receivedAt = null;
      _status = '模擬データを表示中（通信していません）';
    });
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final matched = feed == null
        ? const <Quake>[]
        : filterQuakes(feed.events, _minimum);
    final rows = matched.take(10).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('第11回｜世界の地震データ')),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: ListView(padding: const EdgeInsets.all(18), children: [
          const Text('外部データを読み解こう',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
          const Text('過去7日間のM4.5以上フィードから地震イベントを最大10件表示します。'),
          const SizedBox(height: 12),
          const Text('学習用。速報・警報・避難判断に使わないでください。',
            style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: _busy ? null : _fetch,
              icon: const Icon(Icons.refresh), label: const Text('USGSから取得')),
            OutlinedButton(onPressed: _busy ? null : _loadSample,
              child: const Text('模擬データで練習')),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (label, threshold) in _filterOptions)
              ChoiceChip(
                label: Text(label),
                selected: _minimum == threshold,
                onSelected: (_) {
                  if (_minimum != threshold) {
                    setState(() => _minimum = threshold);
                  }
                },
              ),
          ]),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: Text(_status)),
          const SizedBox(height: 12),
          if (feed != null) ...[
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_sample ? '模擬・架空データ（実際の地震ではありません）' : '出典：U.S. Geological Survey (USGS)',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('${_sample ? "模擬生成時刻" : "配信データ生成時刻"}：${jst(feed.generated)}'),
                Text(_sample ? '端末取得時刻：なし（通信なし）' : '端末取得時刻：${jst(_receivedAt!)}'),
                Text(
                  '受信レコード ${feed.receivedCount}件／地震 ${feed.events.length}件／一致 ${matched.length}件／表示 ${rows.length}件',
                  key: const ValueKey('session11-counts'),
                ),
                if (feed.events.isEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    '地震イベントは0件です（取得失敗とは別）',
                    key: ValueKey('session11-empty-feed'),
                  ),
                ] else if (matched.isEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    '条件に一致する地震は0件です（取得失敗ではありません）',
                    key: ValueKey('session11-empty-filter'),
                  ),
                ],
              ],
            ))),
            for (final q in rows)
              Card(child: ExpansionTile(
                title: Text(q.mag == null ? 'M 不明' : 'M ${q.mag!.toString()}'),
                subtitle: Text('${q.place}\n発生時刻：${jst(q.time)}'),
                children: [Padding(padding: const EdgeInsets.all(12), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('受信JSONの抜粋（元の値）'),
                    SelectableText(q.excerpt),
                  ],
                ))],
              )),
          ],
          const SizedBox(height: 10),
          const Text('取得元（公開フィード）', style: TextStyle(fontWeight: FontWeight.bold)),
          const SelectableText(feedUrl),
          const Text('Mは地震の規模で、地点ごとの揺れ（震度）ではありません。データは後から改訂される場合があります。'),
        ]),
      )),
    );
  }
}
// END SESSION11 MAIN
