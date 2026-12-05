import 'dart:async';

/// Combines several list streams into one that emits the concatenation of the
/// latest value of every source, once all of them have emitted at least once.
///
/// Used to fan a query out per project (Firestore `whereIn` is capped at 30
/// values and per-project equality queries are the easiest for Security Rules
/// to prove) and present a single real-time result.
Stream<List<T>> combineLatestLists<T>(List<Stream<List<T>>> sources) {
  if (sources.isEmpty) return Stream.value(List<T>.empty());
  if (sources.length == 1) return sources.single;
  late final StreamController<List<T>> controller;
  final latest = List<List<T>?>.filled(sources.length, null);
  final subscriptions = <StreamSubscription<List<T>>>[];
  var completed = 0;

  void emitIfReady() {
    if (latest.every((value) => value != null)) {
      controller.add([for (final value in latest) ...value!]);
    }
  }

  controller = StreamController<List<T>>(
    onListen: () {
      for (var index = 0; index < sources.length; index++) {
        subscriptions.add(sources[index].listen(
          (value) {
            latest[index] = value;
            emitIfReady();
          },
          onError: controller.addError,
          onDone: () {
            if (++completed == sources.length) controller.close();
          },
        ));
      }
    },
    onPause: () {
      for (final subscription in subscriptions) {
        subscription.pause();
      }
    },
    onResume: () {
      for (final subscription in subscriptions) {
        subscription.resume();
      }
    },
    onCancel: () async {
      await Future.wait(subscriptions.map((subscription) => subscription.cancel()));
    },
  );
  return controller.stream;
}
