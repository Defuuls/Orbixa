import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One Apple Pencil hover, tap, or squeeze reported by iPadOS.
class PencilEvent {
  const PencilEvent({
    required this.type,
    required this.position,
    this.phase = 'ended',
    this.preferred = '',
    this.zOffset = 0,
    this.azimuth = 0,
    this.altitude = 0,
    this.roll = 0,
  });

  /// `hover`, `hoverEnd`, `tap`, or `squeeze`.
  final String type;
  final Offset position;
  final String phase;
  final String preferred;
  final double zOffset;
  final double azimuth;
  final double altitude;
  final double roll;

  factory PencilEvent.fromMap(Map<dynamic, dynamic> map) {
    double number(String key) => (map[key] as num?)?.toDouble() ?? 0;
    return PencilEvent(
      type: map['type'] as String? ?? '',
      position: Offset(number('x'), number('y')),
      phase: map['phase'] as String? ?? 'ended',
      preferred: map['preferred'] as String? ?? '',
      zOffset: number('z'),
      azimuth: number('azimuth'),
      altitude: number('altitude'),
      roll: number('roll'),
    );
  }
}

/// iPadOS Apple Pencil bridge. Other platforms report no events.
class PencilBridge {
  const PencilBridge();

  static const EventChannel _events = EventChannel('com.orbixa/pencil');
  static const MethodChannel _control = MethodChannel(
    'com.orbixa/pencil-control',
  );

  /// Test hook. When set, [events] reads from this stream instead of iPadOS.
  @visibleForTesting
  static Stream<PencilEvent>? debugEvents;

  Stream<PencilEvent> events() {
    final debug = debugEvents;
    if (debug != null) return debug;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const Stream<PencilEvent>.empty();
    }
    return _events.receiveBroadcastStream().map((raw) {
      if (raw is Map) return PencilEvent.fromMap(raw);
      return const PencilEvent(type: '', position: Offset.zero);
    });
  }

  Future<void> haptic(Offset position) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await _control.invokeMethod<void>('haptic', {
        'x': position.dx,
        'y': position.dy,
      });
    } on MissingPluginException {
      // Tests and non-iOS builds have no Pencil bridge.
    }
  }
}
