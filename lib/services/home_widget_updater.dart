import 'dart:async';

import 'package:home_widget/home_widget.dart';

import '../domain/entities/app_user.dart';
import '../domain/entities/location_sample.dart';
import '../domain/entities/saved_place.dart';
import '../domain/entities/sharing_pause.dart';
import '../domain/entities/space.dart';
import '../domain/logic/widget_status.dart';
import '../domain/repositories/location_repository.dart';
import '../domain/repositories/pause_repository.dart';
import '../domain/repositories/place_repository.dart';
import '../domain/repositories/user_repository.dart';

/// Where widget text goes. Swapped out in tests.
abstract interface class WidgetSink {
  Future<void> show(WidgetStatus status);
}

/// Writes to the Android home-screen widget (LoomaWidgetProvider.kt) through
/// the home_widget plugin. Works from the background isolate too.
class HomeWidgetSink implements WidgetSink {
  const HomeWidgetSink();

  static const _provider = 'com.looma.looma.LoomaWidgetProvider';

  @override
  Future<void> show(WidgetStatus status) async {
    for (final MapEntry(:key, :value) in status.toMap().entries) {
      await HomeWidget.saveWidgetData<String>(key, value);
    }
    await HomeWidget.updateWidget(qualifiedAndroidName: _provider);
  }
}

/// Redraws the widget only when its text actually changes: the partner's
/// live location updates every few seconds while they drive, and each
/// redraw costs a little battery.
class PartnerWidgetUpdater {
  PartnerWidgetUpdater(this._sink);

  final WidgetSink _sink;
  WidgetStatus? _last;

  Future<void> show(WidgetStatus status) async {
    if (status == _last) return;
    _last = status;
    try {
      await _sink.show(status);
    } on Object {
      // No widget placed, or the launcher is busy: harmless, try next time.
      _last = null;
    }
  }
}

/// Keeps the widget in step with the partner: their profile, live location,
/// pause and the couple's places, re-subscribing when the space changes.
class PartnerWidgetFeed {
  PartnerWidgetFeed({
    required this.uid,
    required this._space,
    required this._users,
    required this._locations,
    required this._places,
    required this._pauses,
    required this._updater,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String uid;
  final Stream<Space?> _space;
  final UserRepository _users;
  final LocationRepository _locations;
  final PlaceRepository _places;
  final PauseRepository _pauses;
  final PartnerWidgetUpdater _updater;
  final DateTime Function() _clock;
  static const _builder = WidgetStatusBuilder();

  StreamSubscription<Space?>? _spaceSub;
  final _inner = <StreamSubscription<Object?>>[];

  bool _paired = false;
  AppUser? _partner;
  LiveLocation? _partnerLoc;
  LiveLocation? _myLoc;
  List<SavedPlace> _placeList = const [];
  SharingPause? _pause;

  void start() {
    _spaceSub = _space.listen(_bind, onError: (Object _) {});
  }

  Future<void> stop() async {
    await _spaceSub?.cancel();
    await _unbind();
  }

  Future<void> _unbind() async {
    for (final s in _inner) {
      await s.cancel();
    }
    _inner.clear();
  }

  Future<void> _bind(Space? space) async {
    await _unbind();
    final partnerId = space?.partnerOf(uid);
    _paired = space != null && space.isActive && partnerId != null;
    _partner = null;
    _partnerLoc = null;
    _myLoc = null;
    _placeList = const [];
    _pause = null;
    refresh();
    if (!_paired) return;
    final id = space!.id;
    void listen<T>(Stream<T> stream, void Function(T) onData) {
      _inner.add(
        stream.listen((v) {
          onData(v);
          refresh();
        }, onError: (Object _) {}),
      );
    }

    listen(_users.watchUser(partnerId!), (u) => _partner = u);
    listen(_locations.watchLiveLocations(id), (all) {
      _partnerLoc = all.where((l) => l.uid == partnerId).firstOrNull;
      _myLoc = all.where((l) => l.uid == uid).firstOrNull;
    });
    listen(_places.watchPlaces(id), (p) => _placeList = p);
    listen(_pauses.watchPauses(id), (all) {
      _pause = all.where((p) => p.uid == partnerId).firstOrNull;
    });
  }

  /// Rebuilds the text. Also called on a timer, so a pause that ran out
  /// stops showing as paused.
  void refresh() {
    _updater.show(
      _builder.build(
        paired: _paired,
        partnerName: _partner?.displayName,
        partner: _partnerLoc,
        me: _myLoc,
        places: _placeList,
        partnerPause: _pause,
        now: _clock(),
      ),
    );
  }
}
