import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/services/store_review_service.dart';

/// Requests only after a card is closed and the previous screen stays idle.
class StoreReviewObserver extends NavigatorObserver
    with WidgetsBindingObserver {
  StoreReviewObserver({
    StoreReviewService? service,
    DateTime Function()? now,
    bool Function()? canPresent,
  }) : _service = service ?? StoreReviewService.instance,
       _now = now ?? DateTime.now,
       _canPresent = canPresent ?? (() => true);

  final StoreReviewService _service;
  final DateTime Function() _now;
  final bool Function() _canPresent;
  final Map<Route<dynamic>, DateTime> _cards = {};
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  void start() => WidgetsBinding.instance.addObserver(this);

  static void trackCard(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    for (final observer in Navigator.of(
      context,
    ).widget.observers.whereType<StoreReviewObserver>()) {
      observer._cards.putIfAbsent(route, observer._now);
    }
  }

  void cancelPending() {
    _generation++;
    _timer?.cancel();
    _timer = null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      cancelPending();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    cancelPending();
    final opened = _cards.remove(route);
    if (opened == null ||
        _now().difference(opened) < const Duration(seconds: 5)) {
      return;
    }
    final generation = _generation;
    unawaited(_afterUse(previousRoute, generation));
  }

  Future<void> _afterUse(Route<dynamic>? previous, int generation) async {
    if (!_service.supported) return;
    await _service.recordCompletedUse();
    if (_disposed ||
        generation != _generation ||
        previous is! PageRoute ||
        _cards.containsKey(previous)) {
      return;
    }
    _timer = Timer(const Duration(seconds: 6), () {
      bool canPresent() =>
          !_disposed &&
          generation == _generation &&
          previous.isCurrent &&
          _canPresent() &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !(FocusManager.instance.primaryFocus?.hasFocus == true &&
              WidgetsBinding.instance.platformDispatcher.views.any(
                (view) => view.viewInsets.bottom > 0,
              ));
      unawaited(_service.maybeRequest(canPresent: canPresent));
    });
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _cards.remove(oldRoute);
    cancelPending();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _cards.remove(route);
    cancelPending();
  }

  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) => cancelPending();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    cancelPending();
    // Background/locked time is not counted as time spent using a card.
    for (final route in _cards.keys.toList()) {
      _cards[route] = _now();
    }
  }

  void dispose() {
    _disposed = true;
    cancelPending();
    _cards.clear();
    WidgetsBinding.instance.removeObserver(this);
  }
}
