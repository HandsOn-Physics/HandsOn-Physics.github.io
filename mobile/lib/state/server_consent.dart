import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/logging/debug_log.dart';
import '../features/settings/backend_url.dart';
import '../services/network/local_tracker.dart';

/// Why the app wants to send camera video to a server.
enum ConsentReason {
  /// The tracker on this device runs too slowly.
  tooSlow,

  /// The tracker on this device didn't start.
  couldNotStart,

  /// This browser can't track on this device at all.
  unsupportedBrowser,

  /// The page was opened from a `?server=` classroom link.
  classroomLink,

  /// Any other server address.
  other,
}

/// One question to the student: may the camera's video go to [url]?
class ConsentRequest {
  const ConsentRequest(this.url, this.reason, {this.detail});

  final String url;
  final ConsentReason reason;

  /// Extra words on why, like the tracker's error.
  final String? detail;

  /// The server as a person would name it: "our online server
  /// (name.onrender.com)" for the app's own server, otherwise its address.
  String get serverName => describeServer(url);

  String get title => switch (reason) {
    ConsentReason.tooSlow => 'Your device is too slow',
    ConsentReason.couldNotStart => "Tracking couldn't start on this device",
    ConsentReason.unsupportedBrowser => "This browser can't track on its own",
    ConsentReason.classroomLink => 'This link uses a classroom server',
    ConsentReason.other => 'Send video to a server?',
  };

  String get question => switch (reason) {
    ConsentReason.tooSlow ||
    ConsentReason.couldNotStart ||
    ConsentReason.unsupportedBrowser => 'Send video to $serverName instead?',
    ConsentReason.classroomLink ||
    ConsentReason.other => 'Send video to $serverName for tracking?',
  };
}

/// Why the app would send video to [url], when nothing has gone wrong.
ConsentReason consentReasonFor(String url) {
  final key = url.trim();
  if (key == linkedBackendUrl()) return ConsentReason.classroomLink;
  if (!LocalTracker.supported && key == AppConfig.defaultBackendUrl) {
    return ConsentReason.unsupportedBrowser;
  }
  return ConsentReason.other;
}

/// The host of [url], and "our online server" for the app's own.
String describeServer(String url) {
  final host = Uri.tryParse(url.trim())?.host;
  final name = (host == null || host.isEmpty) ? url.trim() : host;
  return url.trim() == AppConfig.defaultBackendUrl
      ? 'our online server ($name)'
      : name;
}

/// True when video sent to [url] never leaves this device: the tracker in
/// the browser, or a server on this same computer.
bool staysOnDevice(String url) {
  if (LocalTracker.isLocal(url)) return true;
  final host = Uri.tryParse(url.trim())?.host;
  return const {'localhost', '127.0.0.1', '::1', '[::1]'}.contains(host);
}

/// What the student has said about sending video to servers, for as long as
/// the page is open. Nothing is stored: a reload asks again.
class ServerConsentState {
  const ServerConsentState({
    this.allowed = const {},
    this.declined = const {},
    this.pending,
  });

  final Set<String> allowed;
  final Set<String> declined;

  /// The question on screen now, if any.
  final ConsentRequest? pending;
}

/// Asks before any camera video leaves the device. The session, video
/// analysis and tap-to-select all go through [ask]; [ServerConsentGate]
/// shows the question.
class ServerConsentController extends Notifier<ServerConsentState> {
  Completer<bool>? _answer;

  @override
  ServerConsentState build() {
    ref.onDispose(() => _answer?.complete(false));
    return const ServerConsentState();
  }

  bool isAllowed(String url) =>
      staysOnDevice(url) || state.allowed.contains(url.trim());

  bool isDeclined(String url) => state.declined.contains(url.trim());

  /// The student chose [url] themselves, for example in Settings.
  void allow(String url) {
    final key = url.trim();
    if (staysOnDevice(key)) return;
    log.i('Video may go to ${describeServer(key)}');
    state = ServerConsentState(
      allowed: {...state.allowed, key},
      declined: {...state.declined}..remove(key),
      pending: state.pending,
    );
  }

  /// True once the student agrees that video may go to [request]'s server.
  /// Asks at most once a page load for each server: an earlier no stays no
  /// until the student picks that server themselves.
  Future<bool> ask(ConsentRequest request) {
    final key = request.url.trim();
    if (isAllowed(key)) return Future.value(true);
    if (isDeclined(key)) return Future.value(false);
    final waiting = _answer;
    if (waiting != null && state.pending?.url.trim() == key) {
      return waiting.future;
    }
    // A newer question replaces an older one, which counts as a no.
    waiting?.complete(false);
    final answer = _answer = Completer<bool>();
    log.i('Asking before sending video to ${request.serverName}');
    state = ServerConsentState(
      allowed: state.allowed,
      declined: state.declined,
      pending: request,
    );
    return answer.future;
  }

  /// The student's answer to the question on screen.
  void answer(bool yes) {
    final request = state.pending;
    final answer = _answer;
    _answer = null;
    if (request == null) return;
    final key = request.url.trim();
    log.i(
      yes
          ? 'Student allowed video to ${request.serverName}'
          : 'Student kept video on this device',
    );
    state = ServerConsentState(
      allowed: yes ? {...state.allowed, key} : state.allowed,
      declined: yes ? state.declined : {...state.declined, key},
    );
    answer?.complete(yes);
  }
}

final serverConsentProvider =
    NotifierProvider<ServerConsentController, ServerConsentState>(
      ServerConsentController.new,
    );
