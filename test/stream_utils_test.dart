import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/utils/stream_utils.dart';

void main() {
  test('combineLatestLists sin fuentes emite una lista vacía', () async {
    expect(await combineLatestLists<int>([]).first, isEmpty);
  });

  test('combineLatestLists espera a todas las fuentes y concatena', () async {
    final a = StreamController<List<int>>();
    final b = StreamController<List<int>>();
    final values = <List<int>>[];
    final subscription = combineLatestLists([a.stream, b.stream]).listen(values.add);

    a.add([1]);
    await pumpEventQueue();
    expect(values, isEmpty, reason: 'b todavía no ha emitido');

    b.add([2, 3]);
    await pumpEventQueue();
    expect(values.last, [1, 2, 3]);

    a.add([4]);
    await pumpEventQueue();
    expect(values.last, [4, 2, 3], reason: 'se reemplaza el último valor de a');

    await subscription.cancel();
    await a.close();
    await b.close();
  });

  test('combineLatestLists propaga errores', () async {
    final a = StreamController<List<int>>();
    final errors = <Object>[];
    final subscription = combineLatestLists([a.stream, Stream.value(<int>[])])
        .listen((_) {}, onError: errors.add);
    a.addError(StateError('permission-denied'));
    await pumpEventQueue();
    expect(errors, hasLength(1));
    await subscription.cancel();
    await a.close();
  });
}
