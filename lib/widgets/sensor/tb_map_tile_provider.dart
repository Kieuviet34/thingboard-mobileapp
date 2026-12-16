import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Offline/test-safe [TileProvider] returning a 1x1 transparent PNG immediately
/// with zero network sockets or timers.
class MemoryTransparentTileProvider extends TileProvider {
  MemoryTransparentTileProvider();

  static final Uint8List _transparentPixelPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentPixelPng);
  }
}

/// Resolves the [TileProvider] used by [FlutterMap]. Automatically uses
/// [MemoryTransparentTileProvider] under `TestWidgetsFlutterBinding` so widget
/// tests remain 100% offline and deterministic.
final tbMapTileProviderFactory = Provider<TileProvider Function()>((ref) {
  final bindingName = WidgetsBinding.instance.runtimeType.toString();
  if (bindingName.contains('Test')) {
    return MemoryTransparentTileProvider.new;
  }
  return NetworkTileProvider.new;
});

/// Reuses one [TileProvider] across zoomed-in rebuilds and drops the reference
/// when [TileLayer] unmounts (since `TileLayer.dispose()` closes its client).
class TbMapTileProviderHolder {
  TileProvider? _current;
  TileProvider Function()? _lastFactory;

  TileProvider acquire(TileProvider Function() factory) {
    if (_current == null || !identical(_lastFactory, factory)) {
      _current?.dispose();
      _lastFactory = factory;
      _current = factory();
    }
    return _current!;
  }

  /// Clears the reference without double-disposing after [TileLayer] unmounts.
  void detach() {
    _current = null;
  }

  void dispose() {
    _current?.dispose();
    _current = null;
    _lastFactory = null;
  }
}
