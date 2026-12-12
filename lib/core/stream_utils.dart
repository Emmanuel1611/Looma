import 'dart:async';

extension SwitchMap<T> on Stream<T> {
  /// Maps each event to a stream and forwards only the latest inner stream,
  /// cancelling the previous one (like rxdart's switchMap).
  Stream<R> switchMap<R>(Stream<R> Function(T value) mapper) {
    late StreamController<R> controller;
    StreamSubscription<T>? outer;
    StreamSubscription<R>? inner;

    controller = StreamController<R>(
      onListen: () {
        outer = listen(
          (value) {
            inner?.cancel();
            inner = mapper(value).listen(controller.add, onError: controller.addError);
          },
          onError: controller.addError,
          onDone: () async {
            await inner?.asFuture<void>().catchError((_) {});
            await controller.close();
          },
        );
      },
      onCancel: () async {
        await inner?.cancel();
        await outer?.cancel();
      },
    );
    return controller.stream;
  }
}
