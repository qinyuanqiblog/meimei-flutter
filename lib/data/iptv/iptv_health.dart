import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'iptv_models.dart';

enum IptvChannelStatus {
  /// Not (fully) probed yet.
  unknown,

  /// At least one line verified playable recently.
  ok,

  /// Every line failed recently.
  dead,
}

class _LineHealth {
  const _LineHealth({required this.ok, required this.ms, required this.at});

  final bool ok;
  final int ms;
  final int at; // epoch ms
}

/// Cancels a background probe run.
class IptvProbeRun {
  bool cancelled = false;
  Future<void> done = Future.value();

  void cancel() => cancelled = true;
}

/// Verifies which lines actually serve video, remembers the results for a
/// while, and exposes them so the UI can show status and order lines.
///
/// A line is "ok" when its playlist (and first segment, for HLS) can be
/// fetched; for raw streams, when bytes arrive and it isn't an HTML page.
/// This is a strong hint, not a guarantee: the player's own failover remains
/// the safety net.
class IptvHealth {
  IptvHealth({Dio? dio, SharedPreferences? prefs})
    : _prefs = prefs,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 6),
              followRedirects: true,
              maxRedirects: 4,
            ),
          );

  static const _prefsKey = 'meimei_iptv_health_v1';

  /// A verified-playable line is trusted for two days: real playback results
  /// are written back at once (see [markOk] / [markDead]) and the player fails
  /// over on its own, so re-checking more often only burns bandwidth.
  static const okTtl = Duration(days: 2);

  /// A failed line is retried after half a day, so a channel that was only
  /// down for a while comes back without waiting for the next full cycle.
  static const deadTtl = Duration(hours: 12);

  /// Past [okTtl] a playable line is *still shown* as playable (and used to
  /// order lines) for this much longer while it is re-verified in the
  /// background. This avoids the whole list flipping back to “检测中…” every
  /// time the TTL runs out. Failed lines get no such grace: they must
  /// reappear and be retried, otherwise a hidden dead channel would never be
  /// probed again.
  static const okStaleGrace = Duration(days: 5);

  static const _persistMax = 6000;
  static const _probeTimeout = Duration(seconds: 7);

  /// Background probing looks at most this many lines per channel.
  static const _maxLinesPerChannel = 10;

  final Dio _dio;
  SharedPreferences? _prefs;
  final Map<String, _LineHealth> _map = {};
  final Map<String, Future<bool>> _inflight = {};

  /// Bumped whenever any result changes (listen + throttle in the UI).
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  bool _loaded = false;

  // ── persistence ───────────────────────────────────────────────────────────

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      decoded.forEach((k, v) {
        if (k is! String || v is! List || v.length < 3) return;
        final at = v[2];
        if (at is! int) return;
        final ok = v[0] == 1;
        if (now - at > _retainOf(ok).inMilliseconds) return;
        _map[k] = _LineHealth(ok: ok, ms: (v[1] as int?) ?? 0, at: at);
      });
      _bump();
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final entries = _map.entries.toList()
        ..sort((a, b) => b.value.at.compareTo(a.value.at));
      final out = <String, List<int>>{
        for (final e in entries.take(_persistMax))
          e.key: [e.value.ok ? 1 : 0, e.value.ms, e.value.at],
      };
      await prefs.setString(_prefsKey, jsonEncode(out));
    } catch (_) {}
  }

  // ── queries ───────────────────────────────────────────────────────────────

  static Duration _ttlOf(bool ok) => ok ? okTtl : deadTtl;

  /// How long a stored result is kept at all (fresh + stale grace).
  static Duration _retainOf(bool ok) => ok ? okTtl + okStaleGrace : deadTtl;

  bool _fresh(_LineHealth h) =>
      DateTime.now().millisecondsSinceEpoch - h.at <=
      _ttlOf(h.ok).inMilliseconds;

  /// Fresh result only: decides whether a line still has to be probed.
  _LineHealth? _of(String url) {
    final h = _map[url];
    if (h == null || !_fresh(h)) return null;
    return h;
  }

  /// What the UI may show: fresh results, plus playable results that are
  /// past their TTL but still inside the grace period (see [okStaleGrace]).
  _LineHealth? _shown(String url) {
    final h = _map[url];
    if (h == null) return null;
    if (_fresh(h)) return h;
    final age = DateTime.now().millisecondsSinceEpoch - h.at;
    return h.ok && age <= _retainOf(true).inMilliseconds ? h : null;
  }

  /// null = unknown, true = ok, false = dead. Fresh results only, so real
  /// playback can renew an expired result.
  bool? lineOk(String url) => _of(url)?.ok;

  /// True when [c] has no freshly verified line yet and at least one of its
  /// probe-able lines is untested (or expired), i.e. probing could still
  /// tell us something.
  bool needsProbe(IptvChannel c) {
    var missing = false;
    for (final l in c.lines.take(_maxLinesPerChannel)) {
      final h = _of(l.url);
      if (h == null) {
        missing = true;
      } else if (h.ok) {
        return false;
      }
    }
    return missing;
  }

  /// Only the first [_maxLinesPerChannel] lines are ever probed, so only they
  /// decide the status. (Judging every line made channels with more lines
  /// than that stay "unknown" forever, even after all probed lines failed.)
  ///
  /// A playable result that just passed its TTL still counts as [ok]; it is
  /// re-verified in the background (see [needsProbe]).
  IptvChannelStatus statusOf(IptvChannel c) {
    final lines = c.lines.take(_maxLinesPerChannel);
    var allDead = lines.isNotEmpty;
    for (final l in lines) {
      final h = _shown(l.url);
      if (h == null) {
        allDead = false;
      } else if (h.ok) {
        return IptvChannelStatus.ok;
      }
    }
    return allDead ? IptvChannelStatus.dead : IptvChannelStatus.unknown;
  }

  /// Verified-fast lines first, unknown in original order, dead last.
  List<IptvLine> orderLines(IptvChannel c) {
    final ok = <IptvLine>[];
    final unknown = <IptvLine>[];
    final dead = <IptvLine>[];
    for (final l in c.lines) {
      final h = _shown(l.url);
      if (h == null) {
        unknown.add(l);
      } else if (h.ok) {
        ok.add(l);
      } else {
        dead.add(l);
      }
    }
    ok.sort((a, b) => _shown(a.url)!.ms.compareTo(_shown(b.url)!.ms));
    return [...ok, ...unknown, ...dead];
  }

  // ── feedback from the real player ────────────────────────────────────────

  void markOk(String url, {int ms = 0}) {
    _map[url] = _LineHealth(
      ok: true,
      ms: ms,
      at: DateTime.now().millisecondsSinceEpoch,
    );
    _bump();
  }

  void markDead(String url) {
    _map[url] = _LineHealth(
      ok: false,
      ms: 0,
      at: DateTime.now().millisecondsSinceEpoch,
    );
    _bump();
  }

  /// Drop a remembered result so the line gets verified again.
  void forget(String url) {
    if (_map.remove(url) != null) _bump();
  }

  void _bump() => revision.value++;

  // ── probing ───────────────────────────────────────────────────────────────

  /// Probe [channel] until one line is OK (chunks of [parallel] lines) or the
  /// [budget] runs out. Already-known lines are not re-tested.
  Future<void> probeChannel(
    IptvChannel channel, {
    int parallel = 3,
    Duration? budget,
    IptvProbeRun? run,
  }) async {
    if (!needsProbe(channel)) return;
    final todo = channel.lines
        .take(_maxLinesPerChannel)
        .where((l) => _of(l.url) == null)
        .toList();
    final sw = Stopwatch()..start();
    for (var i = 0; i < todo.length; i += parallel) {
      if (run?.cancelled == true) return;
      if (budget != null && sw.elapsed >= budget) return;
      final chunk = todo.skip(i).take(parallel);
      final results = await Future.wait(chunk.map(probeLine));
      if (results.any((ok) => ok)) return;
    }
  }

  /// Probe one line (de-duplicated, cached for [ttl]).
  Future<bool> probeLine(IptvLine line) {
    final cached = _of(line.url);
    if (cached != null) return Future.value(cached.ok);
    return _inflight[line.url] ??= _probe(line).whenComplete(() {
      _inflight.remove(line.url);
    });
  }

  Future<bool> _probe(IptvLine line) async {
    final sw = Stopwatch()..start();
    final ok = await _check(line);
    final ms = sw.elapsedMilliseconds;
    if (ok) {
      markOk(line.url, ms: ms);
    } else {
      markDead(line.url);
    }
    return ok;
  }

  /// Probe many channels in the background, in the given order (put the
  /// category the user is looking at first). Only channels still unknown are
  /// touched, so restarting with a new order is cheap.
  IptvProbeRun probeAll(Iterable<IptvChannel> channels, {int concurrency = 8}) {
    final run = IptvProbeRun();
    final queue = Queue<IptvChannel>.of(channels.where(needsProbe));
    Future<void> worker() async {
      while (!run.cancelled && queue.isNotEmpty) {
        await probeChannel(queue.removeFirst(), run: run);
      }
    }

    run.done = Future.wait(List.generate(concurrency, (_) => worker()))
        .then((_) => save());
    return run;
  }

  // ── shared background queue ───────────────────────────────────────────────
  //
  // One long-lived queue per [IptvHealth]. Enqueuing never cancels or restarts
  // anything: channels that are already known, queued or in flight are
  // skipped, and `front` only moves the wanted ones to the head. This is what
  // the live page uses, so catalog updates / category switches stay cheap.

  /// Parallel channel probes in the background queue.
  static const queueConcurrency = 4;

  final ListQueue<IptvChannel> _queue = ListQueue<IptvChannel>();
  final Set<String> _queued = {};
  int _active = 0;
  bool _stopped = false;

  /// True while the background queue still has work (or is probing).
  final ValueNotifier<bool> busy = ValueNotifier<bool>(false);

  /// Queue still-unknown [channels]. Returns how many were newly added.
  ///
  /// [front] puts them ahead of everything else (the category the user is
  /// looking at); [limit] caps how many are added (cold-start trickle).
  int enqueue(
    Iterable<IptvChannel> channels, {
    bool front = false,
    int? limit,
  }) {
    if (_stopped) return 0;
    final picked = <IptvChannel>[];
    for (final c in channels) {
      if (limit != null && picked.length >= limit) break;
      if (!needsProbe(c)) continue;
      if (_queued.contains(c.id)) {
        if (!front) continue;
        _queue.removeWhere((x) => x.id == c.id); // move to the head below
      }
      picked.add(c);
    }
    if (picked.isEmpty) return 0;
    if (front) {
      for (final c in picked.reversed) {
        _queue.addFirst(c);
        _queued.add(c.id);
      }
    } else {
      for (final c in picked) {
        _queue.addLast(c);
        _queued.add(c.id);
      }
    }
    _pump();
    return picked.length;
  }

  void _pump() {
    while (!_stopped && _active < queueConcurrency && _queue.isNotEmpty) {
      final c = _queue.removeFirst();
      _queued.remove(c.id);
      _active++;
      if (!busy.value) busy.value = true;
      probeChannel(c).catchError((Object _) {}).whenComplete(() {
        _active--;
        _pump();
      });
    }
    if (_active == 0 && _queue.isEmpty && busy.value) {
      busy.value = false;
      if (!_stopped) unawaited(save());
    }
  }

  /// Drop everything still waiting and refuse new work (page disposed).
  void stop() {
    _stopped = true;
    _queue.clear();
    _queued.clear();
  }

  // ── the actual network check ─────────────────────────────────────────────

  Future<bool> _check(IptvLine line) async {
    try {
      final headers = _headersFor(line);
      final first = await _peek(
        line.url,
        headers,
        maxBytes: 256 * 1024,
        stopUnlessPlaylist: true,
      );
      if (first == null || first.isEmpty) return false;

      if (!_isPlaylist(first)) {
        // Raw stream (ts / flv / ...): bytes arrived and it isn't a web page.
        return !_looksLikeHtml(_asText(first, 64));
      }
      final text = _asText(first);

      var base = Uri.parse(line.url);
      var body = text;
      if (body.contains('#EXT-X-STREAM-INF')) {
        final sub = _firstUri(body);
        if (sub == null) return false;
        base = base.resolve(sub);
        final subBytes = await _peek(
          base.toString(),
          headers,
          maxBytes: 256 * 1024,
        );
        if (subBytes == null || subBytes.isEmpty) return false;
        body = _asText(subBytes);
      }
      final seg = _firstUri(body);
      if (seg == null) return false;
      final segBytes = await _peek(base.resolve(seg).toString(), {
        ...headers,
        'Range': 'bytes=0-2047',
      }, maxBytes: 2048);
      if (segBytes == null || segBytes.isEmpty) return false;
      return !_looksLikeHtml(_asText(segBytes));
    } catch (_) {
      return false;
    }
  }

  /// Mimic the player's default UA unless the source mandates its own.
  Map<String, String> _headersFor(IptvLine line) {
    final h = <String, String>{};
    final custom = line.headers;
    if (custom != null) h.addAll(custom);
    final hasUa = h.keys.any((k) => k.toLowerCase() == 'user-agent');
    if (!hasUa) h['User-Agent'] = 'libmpv';
    h['Accept'] = '*/*';
    return h;
  }

  /// GET the first [maxBytes] of a URL, then drop the connection.
  ///
  /// [stopUnlessPlaylist]: stop after the first chunk unless the body starts
  /// with `#EXTM3U` (don't download 256 KB of a live TS stream).
  Future<Uint8List?> _peek(
    String url,
    Map<String, String> headers, {
    required int maxBytes,
    bool stopUnlessPlaylist = false,
  }) async {
    final cancel = CancelToken();
    try {
      return await _peekInner(
        url,
        headers,
        maxBytes,
        cancel,
        stopUnlessPlaylist,
      ).timeout(_probeTimeout);
    } catch (_) {
      return null;
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
    }
  }

  Future<Uint8List?> _peekInner(
    String url,
    Map<String, String> headers,
    int maxBytes,
    CancelToken cancel,
    bool stopUnlessPlaylist,
  ) async {
    final res = await _dio.get<ResponseBody>(
      url,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        validateStatus: (s) => s != null && s >= 200 && s < 300,
      ),
    );
    final body = res.data;
    if (body == null) return null;
    final out = BytesBuilder(copy: false);
    var checked = false;
    await for (final chunk in body.stream) {
      out.add(chunk);
      if (out.length >= maxBytes) break;
      if (stopUnlessPlaylist && !checked && out.length >= 8) {
        checked = true;
        if (!_isPlaylist(out.toBytes())) break;
      }
    }
    return out.takeBytes();
  }

  bool _isPlaylist(Uint8List bytes) => _asText(
    bytes,
    64,
  ).trimLeft().replaceFirst('\uFEFF', '').startsWith('#EXTM3U');

  String? _firstUri(String playlist) {
    for (final raw in LineSplitter.split(playlist)) {
      final l = raw.trim();
      if (l.isEmpty || l.startsWith('#')) continue;
      return l;
    }
    return null;
  }

  /// Decode up to [max] leading bytes (all by default).
  String _asText(Uint8List bytes, [int? max]) {
    final n = (max == null || bytes.length < max) ? bytes.length : max;
    return utf8.decode(
      n == bytes.length ? bytes : bytes.sublist(0, n),
      allowMalformed: true,
    );
  }

  bool _looksLikeHtml(String head) {
    final t = head.trimLeft().toLowerCase();
    return t.startsWith('<!doctype') ||
        t.startsWith('<html') ||
        t.startsWith('<?xml');
  }
}
