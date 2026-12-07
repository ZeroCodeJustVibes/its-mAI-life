// its mAI life: compact binary forms for dense health data, so years of
// minute-by-minute heart rate fit in a few megabytes.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:typed_data';

/// Rows of numbers as 16-bit integers, each column with its own [scales]
/// factor (10 keeps one decimal). Null is kept as its own mark. A heart
/// rate minute (minute, mean, low, high, HRV) takes 10 bytes.
class RowCodec {
  const RowCodec(this.scales);

  final List<double> scales;

  static const _version = 1;
  static const _null = -32768;

  int get width => scales.length;

  Uint8List encode(List<List<num?>> rows) {
    final data = ByteData(2 + rows.length * width * 2);
    data.setUint8(0, _version);
    data.setUint8(1, width);
    var o = 2;
    for (final row in rows) {
      for (var c = 0; c < width; c++) {
        final v = c < row.length ? row[c] : null;
        final n = v == null || v.isNaN
            ? _null
            : (v * scales[c]).round().clamp(-32767, 32767);
        data.setInt16(o, n, Endian.little);
        o += 2;
      }
    }
    return data.buffer.asUint8List();
  }

  List<List<double?>> decode(Uint8List bytes) {
    if (bytes.length < 2 || bytes[0] != _version) return const [];
    final stored = bytes[1];
    if (stored == 0) return const [];
    final data = ByteData.sublistView(bytes);
    final count = (bytes.length - 2) ~/ (stored * 2);
    return [
      for (var r = 0; r < count; r++)
        [
          for (var c = 0; c < width; c++)
            if (c >= stored)
              null
            else
              switch (data.getInt16(2 + (r * stored + c) * 2, Endian.little)) {
                _null => null,
                final n => n / scales[c],
              },
        ],
    ];
  }
}

/// Named lists of numbers as 32-bit floats: a workout's course by kind.
class SeriesCodec {
  const SeriesCodec._();

  static const _version = 1;

  static Uint8List encode(Map<String, List<num>> series) {
    final names = {for (final k in series.keys) k: utf8.encode(k)};
    var size = 2;
    for (final e in series.entries) {
      size += 1 + names[e.key]!.length + 4 + e.value.length * 4;
    }
    final data = ByteData(size);
    data.setUint8(0, _version);
    data.setUint8(1, series.length);
    var o = 2;
    for (final e in series.entries) {
      final name = names[e.key]!;
      data.setUint8(o++, name.length);
      for (final b in name) {
        data.setUint8(o++, b);
      }
      data.setUint32(o, e.value.length, Endian.little);
      o += 4;
      for (final v in e.value) {
        data.setFloat32(o, v.toDouble(), Endian.little);
        o += 4;
      }
    }
    return data.buffer.asUint8List();
  }

  static Map<String, List<double>> decode(Uint8List bytes) {
    if (bytes.length < 2 || bytes[0] != _version) return const {};
    final data = ByteData.sublistView(bytes);
    final out = <String, List<double>>{};
    var o = 2;
    try {
      for (var k = 0; k < bytes[1]; k++) {
        final len = data.getUint8(o++);
        final name = utf8.decode(bytes.sublist(o, o + len));
        o += len;
        final n = data.getUint32(o, Endian.little);
        o += 4;
        out[name] = [
          for (var i = 0; i < n; i++) data.getFloat32(o + i * 4, Endian.little),
        ];
        o += n * 4;
      }
    } on RangeError {
      // A cut-off record: keep what was whole.
    }
    return out;
  }
}
