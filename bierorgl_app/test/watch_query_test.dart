import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/services/database_helper.dart';

void main() {
  late StreamController<DbTopic> bus;
  late List<int> seen;
  late int queries;
  var data = 0;

  /// Takes a moment, like a real query: reads first, answers later.
  Future<int> query() async {
    queries++;
    final result = data;
    await pumpEventQueue();
    return result;
  }

  void change(int value, [DbTopic topic = DbTopic.sessions]) {
    data = value;
    bus.add(topic);
  }

  StreamSubscription<int> watch([Future<int> Function()? q]) {
    final sub = watchQuery(
            bus: bus.stream, topic: DbTopic.sessions, query: q ?? query)
        .listen(seen.add, onError: (_) => seen.add(-1));
    addTearDown(sub.cancel);
    return sub;
  }

  Future<void> settle() => pumpEventQueue(times: 200);

  setUp(() {
    bus = StreamController.broadcast();
    addTearDown(bus.close);
    seen = [];
    queries = 0;
    data = 0;
  });

  test('queries again only for its own topics', () async {
    watch();
    await settle();
    change(1, DbTopic.events);
    await settle();
    change(2);
    await settle();
    change(3, DbTopic.all);
    await settle();
    expect(seen, [0, 2, 3]);
  });

  test('a change during the first query is not missed', () async {
    watch();
    await pumpEventQueue(times: 1);
    change(1);
    await settle();
    expect(seen.last, 1);
  });

  test('changes while paused cost one query, not one each', () async {
    final sub = watch();
    await settle();
    sub.pause();
    for (var i = 1; i <= 20; i++) {
      change(i);
      await settle();
    }
    expect(queries, 1);

    sub.resume();
    await settle();
    expect(queries, 2);
    expect(seen, [0, 20]);
  });

  test('keeps watching after a failed query', () async {
    var fail = true;
    watch(() => fail ? Future.error('broken') : query());
    await settle();
    fail = false;
    change(1);
    await settle();
    expect(seen, [-1, 1]);
  });

  test('stops querying when cancelled', () async {
    final sub = watch();
    await settle();
    await sub.cancel();
    change(1);
    await settle();
    expect(queries, 1);
    expect(bus.hasListener, isFalse);
  });
}
