import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/core/secrets.dart';

class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.files);
  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final s = files[key];
    if (s == null) throw StateError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(s)));
  }
}

void main() {
  test('reads the CARTO key from the bundled secrets.json', () async {
    await Secrets.load(
        bundle: _FakeBundle({Secrets.assetPath: '{"CARTO_API_KEY": "abc"}'}));
    expect(Secrets.cartoApiKey, 'abc');
    expect(AppConstants.mapTileUrl(dark: false), endsWith('.png?key=abc'));
  });

  test('missing or invalid file gives an empty key instead of crashing',
      () async {
    await Secrets.load(bundle: _FakeBundle({}));
    expect(Secrets.cartoApiKey, isEmpty);
    await Secrets.load(bundle: _FakeBundle({Secrets.assetPath: 'not json'}));
    expect(Secrets.cartoApiKey, isEmpty);
  });
}
