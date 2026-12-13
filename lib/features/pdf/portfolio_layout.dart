import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'pdf_content.dart';

/// Result reused verbatim for preview, printing and sharing.
typedef PdfProof = ({Uint8List bytes, int pages, String filename});

Future<Uint8List> buildCheckedPdf(
  PdfContent data,
  Map<String, String> links,
) async {
  await data.images.prepare(data.urls);
  if (data.images.missing.isNotEmpty ||
      data.visible.length != data.candidates.length) {
    throw StateError('PDF needs review');
  }
  return (await renderPortfolio(data, links: links)).bytes;
}

Future<PdfProof> renderPortfolio(
  PdfContent data, {
  Map<String, String> links = const {},
}) async {
  final people = data.visible;
  if (!data.options.isValid || people.isEmpty) throw StateError('Empty PDF');
  Future<pw.Font> load(String face) async =>
      pw.Font.ttf(await rootBundle.load('assets/fonts/$face.ttf'));
  final book = _Book(
    data,
    links,
    await load('GolosText-Regular'),
    await load('GolosText-Bold'),
    await load('GolosText-SemiBold'),
    pw.MemoryImage(
      Uint8List.sublistView(
        await rootBundle.load('assets/images/pk-logo-red-512.png'),
      ),
    ),
  );
  if (data.single) {
    book.profile(people.single);
  } else {
    book.selection(people);
  }
  return (
    bytes: await book.doc.save(),
    pages: book.count,
    filename: data.filename,
  );
}

const _ink = PdfColor.fromInt(0xff211d1c);
const _red = PdfColor.fromInt(0xff991321);
const _gray = PdfColor.fromInt(0xff625a56);
const _rule = PdfColor.fromInt(0xffcec7c2);
final _w = PdfPageFormat.a4.width - 64;

class _Book {
  _Book(
    this.data,
    this.links,
    this.regular,
    this.bold,
    this.semibold,
    this.logo,
  );
  final PdfContent data;
  final Map<String, String> links;
  final pw.Font regular, bold, semibold;
  final pw.MemoryImage logo;
  final doc = pw.Document(title: 'PK Management', author: 'PK Management');
  late final _context = pw.Context(document: doc.document);
  bool get ru => data.ru;
  bool get only => data.options.photosOnly;
  int count = 0;
  List<pw.Widget> _layer = [];
  String _num(int n) => n.toString().padLeft(2, '0');
  double _width(String s, pw.Font f, double size) =>
      f.getFont(_context).stringMetrics(s).advanceWidth * size;

  // Measure the actual embedded face, not the device's system font.
  List<String> _wrap(String s, pw.Font f, double width, double size) {
    final lines = <String>[];
    var line = '';
    for (final word in s.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      if (line.isNotEmpty && _width('$line $word', f, size) <= width) {
        line += ' $word';
        continue;
      }
      if (line.isNotEmpty) lines.add(line);
      line = '';
      for (final rune in word.runes) {
        final ch = String.fromCharCode(rune);
        if (line.isNotEmpty && _width(line + ch, f, size) > width) {
          lines.add(line);
          line = '';
        }
        line += ch;
      }
    }
    if (line.isNotEmpty) lines.add(line);
    return lines;
  }

  void _place(double x, double y, pw.Widget child) {
    _layer.add(pw.Positioned(left: 32 + x, top: y, child: child));
  }

  void _line(double y) =>
      _place(0, y, pw.Container(width: _w, height: 0.65, color: _rule));
  void _text(
    String text,
    double x,
    double y,
    double size, {
    pw.Font? face,
    PdfColor color = _ink,
    double tracking = 0,
    bool right = false,
    String? href,
    double? width,
  }) {
    if (text.isEmpty) return;
    final font = face ?? regular;
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final length = _width(clean, font, size) + tracking * clean.length;
    final fit = width != null && length > width ? width / length : 1.0;
    final t = pw.Text(
      clean,
      softWrap: false,
      style: pw.TextStyle(
        font: font,
        fontFallback: [if (face != regular) regular],
        fontSize: size * fit,
        letterSpacing: tracking * fit,
        color: color,
        decoration: href == null ? null : pw.TextDecoration.underline,
      ),
    );
    _place(
      right ? x - length * fit : x,
      y,
      href == null ? t : pw.UrlLink(destination: href, child: t),
    );
  }

  double _heading(
    String s,
    double x,
    double y,
    double width,
    double size, {
    double minSize = 15,
  }) {
    if (s.isEmpty) return y;
    var lines = _wrap(s, semibold, width - 2, size);
    while (lines.length > 2 && size > minSize) {
      size -= 1;
      lines = _wrap(s, semibold, width - 2, size);
    }
    if (lines.length > 2) {
      final half = (lines.length / 2).ceil();
      lines = [lines.take(half).join(' '), lines.skip(half).join(' ')];
    }
    for (final l in lines) {
      _text(l, x, y, size, face: semibold, width: width);
      y += size * 1.1;
    }
    return y;
  }

  void _start(String label) {
    _layer = [];
    _place(0, 23, pw.Image(logo, width: 33, height: 33));
    _text('PK MANAGEMENT', 43, 32, 11, face: bold, tracking: 1.55);
    _text(
      label,
      _w,
      34,
      9,
      right: true,
      face: bold,
      color: _red,
      tracking: 1.55,
    );
    _line(69);
  }

  void _profileButton(String href, double width, double top) {
    _place(
      _w - width,
      top,
      pw.UrlLink(
        destination: href,
        child: pw.Container(
          width: width,
          height: 34,
          decoration: pw.BoxDecoration(
            color: _red,
            borderRadius: pw.BorderRadius.circular(5),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(
                ru ? 'Открыть анкету' : 'Open profile',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 11,
                  color: PdfColors.white,
                ),
              ),
              pw.SizedBox(width: 10),
              pw.CustomPaint(
                size: const PdfPoint(10, 10),
                painter: (canvas, _) {
                  canvas
                    ..setStrokeColor(PdfColors.white)
                    ..setLineWidth(1.3)
                    ..moveTo(1, 1)
                    ..lineTo(9, 9)
                    ..moveTo(1, 9)
                    ..lineTo(9, 9)
                    ..lineTo(9, 1)
                    ..strokePath();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _finish(int total) {
    _line(786);
    _text('PK MANAGEMENT', 0, 800, 8.5, color: _gray, tracking: 1.3);
    _text(
      '${_num(++count)}   /   ${_num(total)}',
      _w,
      799,
      9,
      right: true,
      face: bold,
    );
    final page = _layer;
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        build: (_) => pw.Stack(children: page),
      ),
    );
  }

  List<pw.MemoryImage> _photos(PdfCandidate c) => [
    for (final url in c.photos)
      if (data.images[url] case final image?) image,
  ];
  double _ratio(pw.MemoryImage image) => image.width! / image.height!;
  void _photo(pw.MemoryImage image, double x, double y, double w, double h) {
    final width = math.min(w, h * _ratio(image));
    final height = math.min(h, w / _ratio(image));
    _place(
      x + (w - width) / 2,
      y + (h - height) / 2,
      pw.Image(image, width: width, height: height),
    );
  }

  // Fit each column to the natural aspect ratio of its images. Never crop.
  void _gallery(
    List<pw.MemoryImage> photos,
    double x,
    double y,
    double width,
    double height, {
    bool strip = false,
  }) {
    if (photos.isEmpty) return;
    const gap = 6.0;
    final columns = <List<pw.MemoryImage>>[];
    if (strip || photos.length < 3) {
      for (final image in photos) {
        columns.add([image]);
      }
    } else {
      var index = 0;
      if (photos.length.isOdd) columns.add([photos[index++]]);
      for (; index < photos.length; index += 2) {
        columns.add(photos.sublist(index, index + 2));
      }
    }
    double weight(List<pw.MemoryImage> col) =>
        1 / col.fold<double>(0, (h, p) => h + 1 / _ratio(p));
    final sum = columns.fold<double>(0, (s, col) => s + weight(col));
    final fit = math.min(height, (width - gap * (columns.length - 1)) / sum);
    var left = x + (width - sum * fit - gap * (columns.length - 1)) / 2;
    for (final col in columns) {
      final w = weight(col) * fit;
      var top = y + (height - fit) / 2;
      for (final image in col) {
        final h = (fit - gap * (col.length - 1)) * weight(col) / _ratio(image);
        _photo(image, left, top, w, h);
        top += h + gap;
      }
      left += w + gap;
    }
  }

  void profile(PdfCandidate c) {
    _start(
      only
          ? (ru ? 'ТОЛЬКО ФОТО' : 'PHOTOS ONLY')
          : (ru ? 'ПОРТФОЛИО' : 'PORTFOLIO'),
    );
    final photos = _photos(c);
    var top = only ? 88.0 : 84.0;
    final href = data.link(c, links);
    const buttonWidth = 136.0;
    final titleWidth = href == null ? _w : _w - buttonWidth - 16;
    if (href != null) _profileButton(href, buttonWidth, top + 5);
    top = _heading(c.name, 0, top, titleWidth, photos.isEmpty ? 48 : 38);
    if (href != null) top = math.max(top, 125);
    final location = c.facts.where(
      (f) => ['Город', 'Страна', 'City', 'Country'].contains(f.label),
    );
    final subtitle = [
      if (c.roles.isNotEmpty) c.roles,
      if (location.isNotEmpty) location.map((f) => f.value).join(', '),
    ].join('     /     ');
    if (subtitle.isNotEmpty) {
      _text(subtitle, 0, top + 6, 11.5, color: _gray, width: _w, face: bold);
      top += 25;
    }
    if (!only) top += 16;
    final stats = c.facts.where((f) => !location.contains(f)).toList();
    final bio = _wrap(c.bio, regular, _w - 2, 12);
    final lines = bio.take(photos.isEmpty ? 22 : 5).toList();
    if (bio.length > lines.length) lines[lines.length - 1] += '…';
    final rows = stats.isEmpty ? 0 : (stats.length / 6).ceil();
    final statsHeight = rows == 0 ? 0.0 : rows * 48.0 + 15;
    final bioHeight = lines.isEmpty ? 0.0 : 40 + lines.length * 16.0;
    final bottom = photos.isEmpty ? top + 24 : 764 - statsHeight - bioHeight;
    if (photos.isNotEmpty) _gallery(photos, 0, top, _w, bottom - top);
    var y = bottom + 16;

    if (rows > 0) {
      _line(y);
      final columns = (stats.length / rows).ceil();
      for (var row = 0; row < rows; row++) {
        final group = stats.skip(row * columns).take(columns).toList();
        double cell(PdfFact f) => math.max(
          66.0,
          math.max(_width(f.label, regular, 9.5), _width(f.value, bold, 12)) +
              10,
        );
        final sum = group.fold<double>(0, (n, f) => n + cell(f));
        final extra = math.max(0.0, (_w - sum) / group.length);
        var x = 0.0;
        for (final fact in group) {
          final width = (cell(fact) + extra) * math.min(1.0, _w / sum);
          _text(fact.label, x, y + 10, 9.5, color: _gray, width: width - 7);
          _text(fact.value, x, y + 25, 12, face: bold, width: width - 7);
          x += width;
        }
        y += 48;
      }
      y += 10;
    }
    if (lines.isNotEmpty) {
      _line(y);
      _text(
        ru ? 'ОПЫТ' : 'EXPERIENCE',
        0,
        y + 13,
        9,
        color: _red,
        face: bold,
        tracking: 1.55,
      );
      y += 34;
      for (final l in lines) {
        _text(l, 0, y, 12, width: _w);
        y += 16;
      }
    }
    _finish(1);
  }

  void selection(List<PdfCandidate> people) {
    final refs = data.references;
    final refPages = (refs.length / 9).ceil();
    final countPerPage = people.every((c) => _photos(c).isEmpty)
        ? 4
        : people.any((c) => c.facts.length > 9)
        ? 2
        : 3;
    final sheets = (people.length / countPerPage).ceil();
    final title = data.title.isNotEmpty
        ? data.title
        : (only
              ? (ru ? 'Только фото' : 'Photos only')
              : (ru ? 'Подборка' : 'Selection'));
    double header(String label) {
      _start(label);
      return _heading(title, 0, 84, _w, 33) + 17;
    }

    for (var r = 0; r < refPages; r++) {
      final y = header(ru ? 'РЕФЕРЕНСЫ' : 'REFERENCES');
      final width = (_w - 24) / 3;
      final height = (770 - y) / 3;
      var i = 0;
      for (final ref in refs.skip(r * 9).take(9)) {
        final left = (i % 3) * (width + 12);
        final top = y + (i ~/ 3) * height;
        final img = data.images[ref.preview];
        if (img != null) _photo(img, left, top, width, height - 35);
        _text(
          ref.title,
          left,
          img == null ? top + 20 : top + height - 29,
          10,
          face: bold,
          color: ref.canOpen ? _red : _ink,
          href: ref.canOpen ? ref.url : null,
          width: width,
        );
        i++;
      }
      _finish(sheets + refPages);
    }
    for (var s = 0; s < sheets; s++) {
      final y = header(ru ? 'ПОДБОРКА' : 'SELECTION');
      final rows = people.skip(s * countPerPage).take(countPerPage).toList();
      final height = math.min(
        (770 - y) / rows.length,
        countPerPage == 4
            ? 156.0
            : rows.length == 1
            ? 390.0
            : 285.0,
      );
      for (var j = 0; j < rows.length; j++) {
        final c = rows[j];
        final top = y + j * height;
        if (j > 0) _line(top);
        final photos = _photos(c);
        if (!c.hasText) {
          _gallery(photos, 0, top + 9, _w, height - 18, strip: true);
          continue;
        }
        final href = data.link(c, links);
        final wide = photos.isEmpty || c.facts.length > 5 || c.name.length > 26;
        final textWidth = photos.isEmpty
            ? _w
            : wide
            ? 222.0
            : photos.length < 3
            ? 182.0
            : 128.0;
        final x = _w - textWidth;
        if (photos.isNotEmpty) {
          _gallery(photos, 0, top + 11, x - 16, height - 22, strip: !wide);
        }

        _text(
          _num(s * countPerPage + j + 1),
          x,
          top + 20,
          10,
          color: _red,
          face: bold,
          tracking: 1.0,
        );
        final compact = photos.isEmpty;
        final nameX = compact ? x + 35 : x;
        var line = _heading(
          c.name,
          nameX,
          top + (compact ? 14 : 40),
          textWidth - (nameX - x),
          compact ? 19 : 20,
          minSize: 13,
        );
        final columns = compact
            ? 5
            : wide
            ? 2
            : 1;
        final step = compact ? 17.0 : 14.0;
        final n = (c.facts.length / columns).ceil();
        line = math.max(
          line + 7,
          top + height - (href == null ? 24 : 38) - n * step,
        );
        final cell = textWidth / columns;
        for (var i = 0; i < c.facts.length; i++) {
          final f = c.facts[i];
          final left = x + (i % columns) * cell;
          final pos = line + (i ~/ columns) * step;
          _text(
            '${f.label}: ${f.value}',
            left,
            pos,
            10.5,
            face: bold,
            width: cell - 6,
          );
        }
        if (href != null) {
          _text(
            ru ? 'Открыть анкету' : 'Open profile',
            x,
            top + height - 24,
            10,
            color: _red,
            face: bold,
            href: href,
          );
        }
      }
      _finish(sheets + refPages);
    }
  }
}
