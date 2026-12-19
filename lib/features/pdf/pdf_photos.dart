import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;

typedef PdfPhotoLoader = Future<Uint8List> Function(String url);

const _maxBytes = 16 * 1024 * 1024;

Future<Uint8List> _download(String url) async {
  final uri = Uri.parse(url);
  if (!['http', 'https'].contains(uri.scheme) || uri.host.isEmpty) {
    throw const FormatException();
  }
  final client = http.Client();
  Future<Uint8List> read() async {
    final response = await client.send(http.Request('GET', uri));
    if (response.statusCode != 200 ||
        (response.contentLength ?? 0) > _maxBytes) {
      throw const FormatException();
    }
    final result = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (result.length + chunk.length > _maxBytes) {
        throw const FormatException();
      }
      result.add(chunk);
    }
    return result.takeBytes();
  }

  try {
    return await read().timeout(const Duration(seconds: 15));
  } finally {
    client.close();
  }
}

// Never embed the downloaded file: EXIF may include the photographer's
// identity, GPS coordinates, or a second image in its thumbnail.
Uint8List _printPhoto((Uint8List, int) input) {
  final (bytes, limit) = input;
  if (bytes.isEmpty || bytes.length > _maxBytes) throw const FormatException();
  final decoder = img.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (decoder == null || info == null || info.width * info.height > 24000000) {
    throw const FormatException();
  }
  final frame = decoder.decodeFrame(0);
  if (frame == null) throw const FormatException();
  var photo = img.bakeOrientation(frame);
  if (photo.width > limit || photo.height > limit) {
    photo = img.copyResize(
      photo,
      width: photo.width >= photo.height ? limit : null,
      height: photo.height > photo.width ? limit : null,
      interpolation: img.Interpolation.average,
    );
  }
  photo.exif = img.ExifData();
  photo.iccProfile = null;
  photo.textData = null;
  return img.encodeJpg(photo, quality: 90);
}

class PdfPhotos {
  PdfPhotos({this.loader = _download, required this.longSide});
  final PdfPhotoLoader loader;
  final int longSide;
  final _images = <String, pw.MemoryImage>{};
  final missing = <String>{};

  pw.MemoryImage? operator [](String url) => _images[url.trim()];

  // Session-local: reuse only sanitised photos that are still selected.
  void reuseFrom(PdfPhotos previous, Iterable<String> urls) {
    for (final url in urls) {
      final image = previous[url];
      if (image != null) _images[url.trim()] = image;
    }
  }

  Future<void> prepare(
    Iterable<String> urls, {
    bool Function()? cancelled,
  }) async {
    final queue = urls
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty && !_images.containsKey(u))
        .toSet()
        .iterator;
    Future<void> worker() async {
      while (cancelled?.call() != true && queue.moveNext()) {
        final url = queue.current;
        try {
          final data = await loader(url);
          if (cancelled?.call() == true) return;
          final clean = await compute(_printPhoto, (data, longSide));
          _images[url] = pw.MemoryImage(clean);
          missing.remove(url);
        } catch (_) {
          missing.add(url);
        }
      }
    }

    await Future.wait([worker(), worker()]);
  }
}
