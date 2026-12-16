import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hands_on_physics/app.dart';
import 'package:hands_on_physics/core/config/app_config.dart';
import 'package:hands_on_physics/core/logging/debug_log.dart';
import 'package:hands_on_physics/core/routing/router.dart';
import 'package:hands_on_physics/experiments/catalog.dart';
import 'package:hands_on_physics/features/home/home_screen.dart';
import 'package:hands_on_physics/features/lab/lab_screen.dart';
import 'package:hands_on_physics/features/learn/learn_screen.dart';
import 'package:hands_on_physics/features/settings/backend_url.dart';
import 'package:hands_on_physics/models/experiment_mode.dart';
import 'package:hands_on_physics/models/session_config.dart';
import 'package:hands_on_physics/models/rolling_shape.dart';
import 'package:hands_on_physics/services/camera/frame_source.dart';
import 'package:hands_on_physics/models/vec2.dart';
import 'package:hands_on_physics/models/physics_state.dart';
import 'package:hands_on_physics/services/network/acquisition_client.dart';
import 'package:hands_on_physics/features/calibration/widgets/calibration_stage.dart';
import 'package:hands_on_physics/features/experiment/widgets/telemetry_panel.dart';
import 'package:hands_on_physics/state/calibration_controller.dart';
import 'package:hands_on_physics/state/experiment_settings.dart';
import 'package:hands_on_physics/state/server_consent.dart';
import 'package:hands_on_physics/state/session_controller.dart';

/// Counts how often the app tries to open the camera.
class _FakeCamera implements FrameSource {
  @override
  String get name => 'fake camera';

  int starts = 0;
  int stops = 0;
  bool running = false;

  /// What the next start throws, as a broken camera plugin might.
  Object? startError;

  /// Opens without a picture yet, so it has no frame size.
  bool sizeless = false;

  @override
  Future<void> start() async {
    if (running) return;
    if (startError case final error?) throw error;
    starts++;
    running = true;
  }

  @override
  Future<void> stop() async {
    if (!running) return;
    stops++;
    running = false;
  }

  @override
  bool get isRunning => running;

  @override
  FrameSize? get frameSize =>
      running && !sizeless ? const FrameSize(320, 240) : null;

  @override
  Future<EncodedFrame?> capture({int width = 320}) async => EncodedFrame(
    jpeg: img.encodeJpg(img.Image(width: 320, height: 240)),
    size: const FrameSize(320, 240),
    captureTime: 1,
  );

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();
}

class _Acquisition extends AcquisitionClient {
  _Acquisition({this.fail = false});
  final bool fail;
  int calls = 0;
  @override
  Future<AcquisitionProposal> propose(
    String url,
    Vec2 point,
    EncodedFrame frame,
  ) async {
    calls++;
    return AcquisitionProposal(
      fail ? null : PixelRect(point.x - 16, point.y - 16, 32, 32),
      fail ? 'no_clear_boundary' : 'enclosing_contour',
    );
  }
}

/// The student has already said yes to the app's own server.
class _AllowServer extends ServerConsentController {
  @override
  ServerConsentState build() =>
      const ServerConsentState(allowed: {AppConfig.defaultBackendUrl});
}

/// Smoke tests for the whole flow, at phone size, with a fake camera. They
/// catch layout overflows and crashes that unit tests can't see.
void main() {
  late _FakeCamera camera;

  setUp(() => camera = _FakeCamera());

  Future<ProviderContainer> pumpApp(
    WidgetTester tester, {
    String at = Routes.home,
    AcquisitionClient? acquisition,
    bool allowServer = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          frameSourceProvider.overrideWithValue(camera),
          acquisitionClientProvider.overrideWithValue(
            acquisition ?? _Acquisition(),
          ),
          // Most steps here are not about consent: the server is a yes.
          if (allowServer) serverConsentProvider.overrideWith(_AllowServer.new),
          backendTestProvider.overrideWithValue(
            (url) async => const Duration(milliseconds: 12),
          ),
        ],
        child: HandsOnPhysicsApp(router: buildAppRouter(initialLocation: at)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
  }

  /// Catches what the app puts on the clipboard.
  List<String> mockClipboard(WidgetTester tester) {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return copied;
  }

  /// Unmounts the app so its tickers and timers stop before the test ends.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  /// Opens the chosen experiment's card on the home screen.
  Future<void> openChosen(WidgetTester tester) async {
    final mode = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    ).read(experimentSettingsProvider).mode;
    // Nodes move round the ring, so call the node rather than aim a tap.
    tester
        .widget<InkWell>(find.byKey(ValueKey('select-${mode.name}')))
        .onTap!();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> selectAndConfirm(WidgetTester tester) async {
    await tester.pump();
    await tester.tap(find.byType(CalibrationStage));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(
      find.text('Confirm object'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Confirm object'));
    await tester.pump();
  }

  testWidgets('home lists every experiment and picks one', (tester) async {
    final container = await pumpApp(tester);

    expect(find.text('Choose an experiment'), findsOneWidget);
    for (final item in experiments) {
      expect(find.text(item.label), findsOneWidget);
    }
    tester
        .widget<InkWell>(find.byKey(const ValueKey('select-pendulum')))
        .onTap!();
    await tester.pump(const Duration(milliseconds: 400));

    expect(container.read(experimentSettingsProvider).mode.label, 'Pendulum');
    expect(find.text('Set up pendulum'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('sound opens its own lab instead of camera setup', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    container
        .read(experimentSettingsProvider.notifier)
        .setMode(ExperimentMode.sound);
    await tester.pump(const Duration(milliseconds: 400));
    await openChosen(tester);
    await tester.ensureVisible(find.text('Set up sound'));
    await tester.pump();
    await tester.tap(find.text('Set up sound'));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(LabScreen), findsOneWidget);
    expect(find.text('Start listening'), findsOneWidget);
    expect(camera.isRunning, isFalse, reason: 'sound needs no camera');
    await unmount(tester);
  });

  testWidgets('flow runs from home to the experiment on the camera', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    expect(find.textContaining('Backend:'), findsOneWidget);

    await openChosen(tester);
    await tester.ensureVisible(find.textContaining('Set up'));
    await tester.pump();
    await tester.tap(find.textContaining('Set up'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Start experiment'), findsOneWidget);
    expect(find.text('Set the scale'), findsOneWidget);
    expect(camera.isRunning, isTrue, reason: 'setup shows the camera');

    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Start experiment'),
          )
          .onPressed,
      isNull,
    );
    await selectAndConfirm(tester);

    await tester.tap(find.text('Start experiment'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));

    expect(container.read(sessionProvider).phase, SessionPhase.running);
    expect(camera.starts, 1, reason: 'the experiment reuses the setup camera');

    await unmount(tester);
  });

  /// The learn page's own scroll view, not the home screen's under it.
  final learnScroll = find
      .descendant(
        of: find.byType(LearnScreen),
        matching: find.byType(Scrollable),
      )
      .first;

  testWidgets('learn page explains the experiment and leads into setup', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    await openChosen(tester);
    final learn = find.text('Learn the physics of inclined ramp');
    await tester.ensureVisible(learn);
    await tester.pump();
    await tester.tap(learn);
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Inclined ramp'), findsWidgets);
    expect(find.text('Why we do it'), findsOneWidget);
    await tester.tap(find.text('Force vectors'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Normal force'),
      300,
      scrollable: learnScroll,
    );
    expect(camera.starts, 0, reason: 'learning needs no camera');

    // Switching lessons picks the experiment that setup will run.
    await tester.scrollUntilVisible(
      find.text('Next: pendulum'),
      300,
      scrollable: learnScroll,
    );
    await tester.tap(find.text('Next: pendulum'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Pendulum'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Set up pendulum'),
      300,
      scrollable: learnScroll,
    );
    await tester.tap(find.text('Set up pendulum'));
    await tester.pump(const Duration(milliseconds: 600));

    expect(container.read(experimentSettingsProvider).mode.label, 'Pendulum');
    expect(find.text('Set the scale'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('basics lesson opens from home', (tester) async {
    await pumpApp(tester);
    final basics = find.text('New to vectors? Start with the basics');
    await tester.ensureVisible(basics);
    await tester.pump();
    await tester.tap(basics);
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Vectors and forces'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Next: free fall'),
      400,
      scrollable: learnScroll,
    );
    expect(find.textContaining('Set up'), findsNothing);
    await unmount(tester);
  });

  testWidgets('how-to-use page opens from the corner of home', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('How to use this app'));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('How to use HandsOn Physics'), findsOneWidget);
    expect(find.text('Set the scale with a ruler'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Choose an experiment'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('settings checks the backend address', (tester) async {
    final container = await pumpApp(tester, at: Routes.settings);

    expect(find.text('Backend address'), findsOneWidget);
    // The form tests the address after its first frame.
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text('Connected in 12 ms'),
      findsOneWidget,
      reason: 'opening settings checks the hosted backend straight away',
    );
    expect(find.text('Use the online server'), findsNothing);

    await tester.enterText(find.byType(TextField), 'ftp://10.0.0.5:8000');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Use ws:// or wss://, not ftp://'), findsOneWidget);
    expect(
      container.read(experimentSettingsProvider).backendUrl,
      isNot('ftp://10.0.0.5:8000'),
      reason: 'an invalid address is never saved',
    );

    await tester.enterText(find.byType(TextField), 'ws://10.0.0.5:8000/ws');
    await tester.pump(const Duration(seconds: 1));
    expect(
      container.read(experimentSettingsProvider).backendUrl,
      'ws://10.0.0.5:8000/ws',
    );

    // A laptop's bare address is filled in, and testing shows it in full.
    await tester.enterText(find.byType(TextField), '10.0.0.6');
    await tester.pump(const Duration(seconds: 1));
    expect(
      container.read(experimentSettingsProvider).backendUrl,
      'ws://10.0.0.6:8000/ws/frames',
    );
    await tester.tap(find.text('Test connection'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ws://10.0.0.6:8000/ws/frames'), findsOneWidget);
    expect(find.text('Connected in 12 ms'), findsOneWidget);

    // So is a tunnel's, which needs wss.
    await tester.enterText(find.byType(TextField), 'name.trycloudflare.com');
    await tester.pump(const Duration(seconds: 1));
    expect(
      container.read(experimentSettingsProvider).backendUrl,
      'wss://name.trycloudflare.com/ws/frames',
    );

    await tester.tap(find.text('Use the online server'));
    await tester.pump(const Duration(seconds: 1));
    expect(
      container.read(experimentSettingsProvider).backendUrl,
      AppConfig.defaultBackendUrl,
    );

    await unmount(tester);
  });

  testWidgets('camera stays on for setup after an experiment', (tester) async {
    final container = await pumpApp(tester);
    tester.view.physicalSize = const Size(600, 900) * 3;
    await tester.pump();

    await openChosen(tester);
    await tester.ensureVisible(find.textContaining('Set up'));
    await tester.pump();
    await tester.tap(find.textContaining('Set up'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(camera.isRunning, isTrue);

    await selectAndConfirm(tester);
    await tester.tap(find.text('Start experiment'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(container.read(sessionProvider).phase, SessionPhase.running);
    expect(camera.isRunning, isTrue);

    container
        .read(experimentSettingsProvider.notifier)
        .setMode(ExperimentMode.freeFall);
    await tester.pump(const Duration(milliseconds: 400));
    expect(container.read(experimentSettingsProvider).mode.label, 'Free fall');
    expect(camera.isRunning, isTrue);
    expect(camera.stops, 0);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 600));
    // Setup opened the camera, so the session leaves it running throughout.
    expect(camera.isRunning, isTrue);
    expect(camera.starts, 1);
    expect(camera.stops, 0);

    await unmount(tester);
  });

  testWidgets('setup offers a retry when the camera fails to start', (
    tester,
  ) async {
    camera.startError = StateError('plugin crashed');
    await pumpApp(tester);
    await openChosen(tester);
    await tester.ensureVisible(find.textContaining('Set up'));
    await tester.pump();
    await tester.tap(find.textContaining('Set up'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(); // the start's outcome lands after that frame
    expect(find.textContaining('Starting camera'), findsNothing);
    expect(find.textContaining('The camera did not start'), findsOneWidget);

    camera.startError = null;
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.textContaining('The camera did not start'), findsNothing);
    expect(find.byType(CalibrationStage), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('setup offers a retry when the camera sends no picture', (
    tester,
  ) async {
    camera.sizeless = true;
    await pumpApp(tester);
    await openChosen(tester);
    await tester.ensureVisible(find.textContaining('Set up'));
    await tester.pump();
    await tester.tap(find.textContaining('Set up'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(); // the start's outcome lands after that frame
    expect(find.textContaining('sent no picture'), findsOneWidget);

    camera.sizeless = false;
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(CalibrationStage), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('tap-to-select asks before sending the picture to a server', (
    tester,
  ) async {
    final acquisition = _Acquisition();
    final container = await pumpApp(
      tester,
      acquisition: acquisition,
      allowServer: false,
    );
    await openChosen(tester);
    await tester.ensureVisible(find.textContaining('Set up'));
    await tester.pump();
    await tester.tap(find.textContaining('Set up'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.tap(find.byType(CalibrationStage));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Send video to our online server'), findsOne);
    expect(acquisition.calls, 0);

    await tester.tap(find.text("Don't send video"));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Send video'), findsNothing);
    expect(acquisition.calls, 0);
    expect(
      container.read(calibrationProvider).selectionError,
      contains('Nothing was sent'),
    );

    // A no is remembered for this page: the next tap doesn't ask again.
    await tester.tap(find.byType(CalibrationStage));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Send video'), findsNothing);
    expect(acquisition.calls, 0);

    // Choosing the server explicitly is a yes.
    container
        .read(serverConsentProvider.notifier)
        .allow(container.read(experimentSettingsProvider).backendUrl);
    await tester.tap(find.byType(CalibrationStage));
    await tester.pump(const Duration(milliseconds: 100));
    expect(acquisition.calls, 1);
    await unmount(tester);
  });

  testWidgets('failed tap requests a box and retry restores live selection', (
    tester,
  ) async {
    final container = await pumpApp(
      tester,
      acquisition: _Acquisition(fail: true),
    );
    await openChosen(tester);
    await tester.ensureVisible(find.textContaining('Set up'));
    await tester.pump();
    await tester.tap(find.textContaining('Set up'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.tap(find.byType(CalibrationStage));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      container.read(calibrationProvider).selectionError,
      contains('Draw a box'),
    );
    expect(container.read(calibrationProvider).targetBbox, isNull);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Start experiment'),
          )
          .onPressed,
      isNull,
    );
    final held = container.read(calibrationProvider).selectionFrame;
    final stage = find.byType(CalibrationStage);
    final bounds = tester.getRect(stage);
    final drag = await tester.startGesture(
      bounds.topLeft + Offset(bounds.width * .2, bounds.height * .6),
    );
    await drag.moveTo(
      bounds.topLeft + Offset(bounds.width * .3, bounds.height * .7),
    );
    await tester.pump();
    await drag.moveTo(
      bounds.topLeft + Offset(bounds.width * .5, bounds.height * .9),
    );
    await drag.up();
    await tester.pump();
    expect(container.read(calibrationProvider).targetBbox, isNotNull);
    expect(container.read(calibrationProvider).selectionError, isNull);
    expect(container.read(calibrationProvider).selectionFrame, same(held));
    await tester.scrollUntilVisible(
      find.text('Confirm object'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Confirm object'));
    await tester.pump();
    expect(container.read(calibrationProvider).selectionConfirmed, isTrue);
    await tester.scrollUntilVisible(
      find.text('Select again'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Select again'));
    await tester.pump();
    expect(container.read(calibrationProvider).selectionFrame, isNull);
    expect(container.read(calibrationProvider).selectionError, isNull);
    await unmount(tester);
  });

  testWidgets('experiment screen fits a landscape phone', (tester) async {
    await pumpApp(tester, at: Routes.experiment);
    tester.view.physicalSize = const Size(844, 390) * 3;
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('ramp switches between a rolling ball and a sliding block', (
    tester,
  ) async {
    await pumpApp(tester, at: Routes.experiment);

    expect(find.text('Rolling ball'), findsOneWidget);
    expect(find.text('Theory check'), findsOneWidget);
    expect(find.text('a = 5/7 g sin θ'), findsOneWidget);
    expect(find.text('Friction coefficient'), findsNothing);

    await tester.tap(find.text('Sliding block'));
    await tester.pump();

    expect(find.text('a = g sin θ'), findsOneWidget);
    expect(find.text('Friction coefficient'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('rolling race picks a shape and circular motion shows radius', (
    tester,
  ) async {
    final container = await pumpApp(tester, at: Routes.experiment);
    container
        .read(experimentSettingsProvider.notifier)
        .setMode(ExperimentMode.rotation);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Measured inertia'), findsOneWidget);
    await tester.tap(find.text('Hoop'));
    await tester.pump();
    expect(
      container.read(experimentSettingsProvider).rollingShape,
      RollingShape.hoop,
    );
    final model = find.text('a = g sin θ / (1 + 1/2)');
    await tester.scrollUntilVisible(
      model,
      200,
      scrollable: find
          .descendant(
            of: find.byType(TelemetryPanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(model, findsOneWidget);

    // Back to the top of the panel for the circular motion readouts.
    await tester.scrollUntilVisible(
      find.text('Measured inertia'),
      -200,
      scrollable: find
          .descendant(
            of: find.byType(TelemetryPanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    container
        .read(experimentSettingsProvider.notifier)
        .setMode(ExperimentMode.circularMotion);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Radius'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('momentum and energy show their own readouts', (tester) async {
    final container = await pumpApp(tester, at: Routes.experiment);
    final settings = container.read(experimentSettingsProvider.notifier);

    settings.setMode(ExperimentMode.momentum);
    await tester.pump();
    expect(find.text('Total momentum'), findsOneWidget);
    expect(find.text('Kinetic energy kept'), findsOneWidget);

    settings.setMode(ExperimentMode.energy);
    await tester.pump();
    expect(find.text('Height above the bottom'), findsOneWidget);
    expect(find.text('Energy lost'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('experiment screen copies the debug log', (tester) async {
    final copied = mockClipboard(tester);
    await pumpApp(tester, at: Routes.experiment);

    // At the end of the telemetry sheet, out of the physics' way.
    final copy = find.text('Copy debug log');
    await tester.scrollUntilVisible(
      copy,
      200,
      scrollable: find
          .descendant(
            of: find.byType(TelemetryPanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(copy);
    await tester.pump();
    await tester.tap(copy);
    await tester.pump();

    expect(copied, hasLength(1));
    expect(
      copied.single,
      startsWith('HandsOn Physics ${AppConfig.appVersion}'),
    );
    expect(copied.single, contains('======== Session '));
    expect(copied.single, contains('Config (session start): '));
    expect(
      find.textContaining(RegExp(r'^Copied [\d,]+ log lines$')),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('settings copies and clears the debug log', (tester) async {
    final copied = mockClipboard(tester);
    log.i('Something worth reading');
    await pumpApp(tester, at: Routes.settings);

    await tester.scrollUntilVisible(
      find.text('Copy debug log'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Copy debug log'));
    await tester.pump();
    await tester.tap(find.text('Copy debug log'));
    await tester.pump();
    expect(copied.single, contains('Something worth reading'));

    log.i('Logged while Settings is open');
    final shown = find.textContaining('entries so far');
    final before = tester.widget<Text>(shown).data;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(shown).data, isNot(before));

    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(log.entries.map((e) => e.message), ['Debug log cleared']);
    expect(find.text('1 entry so far'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
