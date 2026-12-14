import 'dart:async';
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterExceptionHandler;
import 'package:flutter_test/flutter_test.dart';
import 'package:ouisync/ouisync.dart' as native;
import 'package:ouisync_app/app/cubits/error.dart';

class _FakeStateMonitor implements native.StateMonitor {
  /// Emit an error here to make the subscription to the changes fail.
  final changesController = StreamController<void>.broadcast();

  /// Returned by `load`. Set to an exception to make `load` throw it instead.
  Object node = native.StateMonitorNode({'panic_counter': '0'}, []);

  @override
  native.StateMonitor child(native.MonitorId childId) => this;

  @override
  Stream<void> get changes => changesController.stream;

  @override
  Future<native.StateMonitorNode?> load() async {
    final node = this.node;
    if (node is native.StateMonitorNode) return node;
    throw node;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSession implements native.Session {
  final monitor = _FakeStateMonitor();

  @override
  native.StateMonitor get rootStateMonitor => monitor;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Lets the cubit process the events emitted so far.
Future<void> _settle() => Future<void>.delayed(Duration(milliseconds: 50));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ErrorLog global handlers', () {
    late FlutterExceptionHandler? flutterOnError;
    late ErrorCallback? platformOnError;

    setUp(() {
      flutterOnError = FlutterError.onError;
      platformOnError = PlatformDispatcher.instance.onError;
    });

    tearDown(() {
      FlutterError.onError = flutterOnError;
      PlatformDispatcher.instance.onError = platformOnError;
    });

    // Losing the connection to the service is handled by `SessionCubit` (which shows the
    // connecting screen and reconnects), so it's not an error to report.
    test('do not record a lost connection', () async {
      final log = ErrorLog()..installGlobalHandlers();

      PlatformDispatcher.instance.onError!(
        native.ConnectionLost(),
        StackTrace.current,
      );

      expect(log.errors, isEmpty);

      await log.close();
    });

    test('record other errors', () async {
      final log = ErrorLog()..installGlobalHandlers();

      PlatformDispatcher.instance.onError!('boom', StackTrace.current);

      expect(log.errors, hasLength(1));

      await log.close();
    });
  });

  group('panic detection', () {
    test('does not report a lost connection of the subscription', () async {
      final log = ErrorLog();
      final session = _FakeSession();
      final cubit = ErrorCubit(log, session);
      await _settle();

      session.monitor.changesController.addError(native.ConnectionLost());
      await _settle();

      expect(log.errors, isEmpty);
      expect(cubit.state.errorHappened, isFalse);

      await cubit.close();
      await log.close();
    });

    test(
      'does not report a lost connection when loading the monitor',
      () async {
        final log = ErrorLog();
        final session = _FakeSession();
        session.monitor.node = native.ConnectionLost();

        final cubit = ErrorCubit(log, session);
        await _settle();

        expect(log.errors, isEmpty);
        expect(cubit.state.errorHappened, isFalse);

        await cubit.close();
        await log.close();
      },
    );

    test('reports a panic', () async {
      final log = ErrorLog();
      final session = _FakeSession();
      session.monitor.node = native.StateMonitorNode({
        'panic_counter': '1',
      }, []);

      final cubit = ErrorCubit(log, session);
      await _settle();

      expect(log.errors, hasLength(1));
      expect(cubit.state.errorHappened, isTrue);

      await cubit.close();
      await log.close();
    });
  });
}
