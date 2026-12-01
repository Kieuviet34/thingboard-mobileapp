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
