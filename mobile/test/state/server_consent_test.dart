import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hands_on_physics/core/config/app_config.dart';
import 'package:hands_on_physics/models/session_config.dart';
import 'package:hands_on_physics/services/camera/frame_source.dart';
import 'package:hands_on_physics/services/network/physics_socket.dart';
import 'package:hands_on_physics/state/experiment_settings.dart';
import 'package:hands_on_physics/state/server_consent.dart';
import 'package:hands_on_physics/state/session_controller.dart';

class _FakeCamera implements FrameSource {
  @override
  String get name => 'fake camera';

  @override
  bool isRunning = false;

  @override
  Future<void> start() async => isRunning = true;

  @override
  Future<void> stop() async => isRunning = false;

  @override
  FrameSize? get frameSize => isRunning ? const FrameSize(320, 240) : null;

  @override
  Future<EncodedFrame?> capture({int width = 320}) async => null;

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();
}

void main() {
  const server = 'wss://tracker.invalid/ws/frames';
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [frameSourceProvider.overrideWithValue(_FakeCamera())],
    );
    addTearDown(container.dispose);
  });

  ServerConsentController consent() =>
      container.read(serverConsentProvider.notifier);

  test('video that stays on this device needs no question', () {
    expect(staysOnDevice('local://browser'), isTrue);
    expect(staysOnDevice('ws://localhost:8000/ws/frames'), isTrue);
    expect(staysOnDevice('ws://127.0.0.1:8000/ws/frames'), isTrue);
    expect(staysOnDevice('ws://192.168.1.20:8000/ws/frames'), isFalse);
    expect(staysOnDevice(server), isFalse);
    expect(consent().isAllowed('local://browser'), isTrue);
    expect(consent().isAllowed(server), isFalse);
  });

  test('the question names the server', () {
    expect(describeServer(server), 'tracker.invalid');
    expect(
      describeServer(AppConfig.defaultBackendUrl),
      startsWith('our online server ('),
    );
    const slow = ConsentRequest(server, ConsentReason.tooSlow);
    expect(slow.title, 'Your device is too slow');
    expect(slow.question, 'Send video to tracker.invalid instead?');
    const link = ConsentRequest(server, ConsentReason.classroomLink);
    expect(link.question, contains('tracker.invalid'));
  });

  test('asks once, and remembers yes and no for the page', () async {
    final yes = consent().ask(
      const ConsentRequest(server, ConsentReason.other),
    );
    expect(container.read(serverConsentProvider).pending?.url, server);
    consent().answer(true);
    expect(await yes, isTrue);
    expect(container.read(serverConsentProvider).pending, isNull);
    expect(
      await consent().ask(const ConsentRequest(server, ConsentReason.other)),
      isTrue,
    );

    const other = 'wss://elsewhere.invalid/ws/frames';
    final no = consent().ask(const ConsentRequest(other, ConsentReason.other));
    consent().answer(false);
    expect(await no, isFalse);
    // No new question for a server the student turned down.
    expect(
      await consent().ask(const ConsentRequest(other, ConsentReason.other)),
      isFalse,
    );
    expect(container.read(serverConsentProvider).pending, isNull);
    // Choosing it in Settings is a yes.
    consent().allow(other);
    expect(consent().isAllowed(other), isTrue);
  });

  test(
    'a session sends nothing to a server until the student says yes',
    () async {
      container.read(experimentSettingsProvider.notifier).setBackendUrl(server);
      final session = container.read(sessionProvider.notifier);
      await session.start();
      expect(container.read(serverConsentProvider).pending?.url, server);
      expect(container.read(sessionProvider).connection, ConnectionStatus.idle);

      consent().answer(false);
      await Future<void>.delayed(Duration.zero);
      final state = container.read(sessionProvider);
      expect(state.connection, ConnectionStatus.idle);
      expect(state.backendNotice, contains('Nothing is being sent'));
      await session.stop();
    },
  );

  test('a yes connects the session to the server', () async {
    container.read(experimentSettingsProvider.notifier).setBackendUrl(server);
    final session = container.read(sessionProvider.notifier);
    await session.start();
    consent().answer(true);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(sessionProvider).connection,
      isNot(ConnectionStatus.idle),
    );
    await session.stop();
  });
}
