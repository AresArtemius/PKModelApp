import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/auth_providers.dart';
import '../../core/public_links.dart';
import '../../core/roles_provider.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/studio_theme.dart';
import '../catalog/catalog_providers.dart';
import '../selection/public_profile_access_link_service.dart';
import '../selection/selection_pdf_options.dart';
import '../selection/selection_pdf_options_dialog.dart';
import 'pdf_content.dart';
import 'portfolio_layout.dart';

part 'profile_pdf_studio.dart';

Future<void> openPortfolioExport(
  BuildContext context,
  WidgetRef ref, {
  required PdfContent Function(SelectionPdfOptions) content,
  required String source,
  required String relatedId,
  bool hasReferences = false,
  bool single = false,
}) async {
  final account = ref.read(currentUserIdProvider);
  final service = PublicProfileAccessLinkService(ref.read(supabaseProvider));
  if (single) {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Consumer(
          builder: (context, ref, _) {
            if (ref.watch(currentUserIdProvider) != account) {
              return Scaffold(
                appBar: AppBar(),
                body: Center(
                  child: Text(
                    Localizations.localeOf(context).languageCode == 'ru'
                        ? 'Аккаунт изменился'
                        : 'Account changed',
                  ),
                ),
              );
            }
            final admin = ref.watch(isAdminProvider).asData?.value == true;
            return ProfilePdfStudio(
              key: ValueKey(admin),
              content: content,
              catalogLink: !admin,
              createLinks: (ids) async {
                if (ids.length != 1 ||
                    ids.single != relatedId ||
                    ref.read(currentUserIdProvider) != account) {
                  return {};
                }
                if (!admin) {
                  if (!await ref
                      .read(catalogRepositoryProvider)
                      .isPublished(relatedId)) {
                    return {};
                  }
                  return {relatedId: publicProfileLink(relatedId)};
                }
                return service.createLinks(
                  profileIds: ids,
                  source: source,
                  relatedId: relatedId,
                  cancelled: () =>
                      !context.mounted ||
                      ref.read(currentUserIdProvider) != account,
                );
              },
            );
          },
        ),
      ),
    );
    return;
  }
  final options = await showDialog<SelectionPdfOptions>(
    context: context,
    builder: (_) => Consumer(
      builder: (_, ref, _) {
        final admin = ref.watch(isAdminProvider).asData?.value == true;
        return SelectionPdfOptionsDialog(
          key: ValueKey(admin),
          hasReferences: hasReferences,
          allowLinks: admin,
        );
      },
    ),
  );
  if (options == null ||
      !context.mounted ||
      ref.read(currentUserIdProvider) != account) {
    return;
  }
  final data = content(options);
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          if (ref.watch(currentUserIdProvider) != account) {
            return Scaffold(
              appBar: AppBar(),
              body: Center(
                child: Text(data.ru ? 'Аккаунт изменился' : 'Account changed'),
              ),
            );
          }
          return PortfolioPreview(
            data: data,
            createLinks: (ids) async {
              return service.createLinks(
                profileIds: ids,
                source: source,
                relatedId: relatedId,
                cancelled: () =>
                    !context.mounted ||
                    ref.read(currentUserIdProvider) != account,
              );
            },
          );
        },
      ),
    ),
  );
}

typedef PdfPageLoader = Future<Uint8List> Function(Uint8List bytes, int index);
typedef PdfRenderer =
    Future<PdfProof> Function(
      PdfContent data, {
      required Map<String, String> links,
    });
typedef PdfExportAction =
    Future<void> Function(BuildContext button, {required bool print});
Future<Uint8List> _raster(Uint8List bytes, int index) async {
  final frame = await Printing.raster(
    kIsWeb ? Uint8List.fromList(bytes) : bytes,
    pages: [index],
    dpi: 132,
  ).first.timeout(const Duration(seconds: 25));
  return frame.toPng();
}

class PortfolioPreview extends StatefulWidget {
  const PortfolioPreview({
    super.key,
    required this.data,
    required this.createLinks,
    this.loadPage = _raster,
    this.render = renderPortfolio,
    this.studio,
    this.withoutLinks,
  });
  final PdfContent data;
  final PdfLinkBuilder createLinks;
  final PdfPageLoader loadPage;
  final PdfRenderer render;
  final Widget Function(Widget body, PdfExportAction? export, bool sharing)?
  studio;
  final VoidCallback? withoutLinks;
  @override
  State<PortfolioPreview> createState() => _PortfolioPreviewState();
}

enum _Stage { loading, missing, empty, links, failed, ready }

class _PortfolioPreviewState extends State<PortfolioPreview> {
  PdfContent get data => widget.data;
  bool get ru => data.ru;
  _Stage stage = _Stage.loading;
  PdfProof? proof;
  int page = 0;
  bool sharing = false;
  bool reading = false;
  Uint8List? image;
  Map<String, String> links = {};
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare({
    bool skipMissing = false,
    bool skipLinks = false,
  }) async {
    setState(() => stage = _Stage.loading);
    try {
      if (!skipMissing) {
        await data.images.prepare(data.urls, cancelled: () => !mounted);
        if (!mounted) return;
        if (data.images.missing.isNotEmpty ||
            data.withoutPhotos > 0 ||
            data.visible.length < data.candidates.length) {
          setState(() => stage = _Stage.missing);
          return;
        }
      }
      final people = data.visible;
      if (people.isEmpty) {
        setState(() => stage = _Stage.empty);
        return;
      }
      if (data.options.canLink && !skipLinks) {
        try {
          links = await widget.createLinks(people.map((c) => c.id).toSet());
          if (!mounted) return;
          if (people.any((c) => data.link(c, links) == null)) {
            throw StateError('Not all links are available');
          }
        } catch (_) {
          if (mounted) setState(() => stage = _Stage.links);
          return;
        }
      }
      final pdf = await widget.render(
        data,
        links: skipLinks ? const {} : links,
      );
      if (!mounted) return;
      setState(() {
        proof = pdf;
        stage = _Stage.ready;
      });
      await _show(0);
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.failed);
    }
  }

  Future<void> _show(int index) async {
    setState(() {
      page = index;
      image = null;
      reading = true;
    });
    Uint8List? rendered;
    try {
      rendered = await widget.loadPage(proof!.bytes, index);
    } catch (_) {
      // Never pass a failed preview to the native sharing sheet by default.
    }
    if (mounted) {
      setState(() {
        reading = false;
        image = rendered;
      });
    }
  }

  Future<void> _export(BuildContext button, {required bool print}) async {
    final file = proof!;
    final box = button.findRenderObject() as RenderBox;
    final bounds = box.localToGlobal(Offset.zero) & box.size;
    setState(() => sharing = true);
    try {
      if (print) {
        await Printing.layoutPdf(
          name: file.filename,
          format: PdfPageFormat.a4,
          dynamicLayout: false,
          onLayout: (_) => file.bytes,
        );
      } else {
        await Printing.sharePdf(
          bytes: file.bytes,
          filename: file.filename,
          bounds: bounds,
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ru ? 'Не удалось передать PDF' : 'PDF export failed'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  Widget _message(
    String label, {
    VoidCallback? retry,
    VoidCallback? proceed,
    String? action,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 20),
              if (retry != null)
                FilledButton(
                  onPressed: retry,
                  child: Text(ru ? 'Повторить' : 'Retry'),
                ),
              if (proceed != null)
                OutlinedButton(onPressed: proceed, child: Text(action!)),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(ru ? 'Назад' : 'Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    switch (stage) {
      case _Stage.loading:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 18),
              Text(ru ? 'Готовим PDF…' : 'Preparing PDF…'),
            ],
          ),
        );
      case _Stage.missing:
        final failed = data.images.missing.length;
        final absent = data.withoutPhotos;
        final skipped = data.candidates.length - data.visible.length;
        final none = data.visible.isEmpty;
        return _message(
          [
            if (failed > 0)
              ru
                  ? 'Не удалось загрузить изображений: $failed.'
                  : 'Unavailable images: $failed.',
            if (absent > 0)
              ru
                  ? 'Анкет без фотографий: $absent.'
                  : 'Profiles without photos: $absent.',
            if (none)
              ru
                  ? 'Нет данных для PDF. Выберите другие поля.'
                  : 'No content to export. Choose other fields.',
            if (!none && skipped > 0)
              ru
                  ? 'Будут пропущены анкеты без выбранных данных: $skipped.'
                  : 'Profiles with no selected data will be omitted: $skipped.',
          ].join('\n'),
          retry: failed > 0 ? () => _prepare() : null,
          proceed: none ? null : () => _prepare(skipMissing: true),
          action: absent == data.candidates.length
              ? (ru ? 'Текстовая версия' : 'Text version')
              : (ru
                    ? 'Продолжить без недоступных данных'
                    : 'Continue without missing content'),
        );
      case _Stage.links:
        return _message(
          data.options.catalogLink
              ? (ru
                    ? 'Не удалось подтвердить, что анкета доступна в каталоге.'
                    : 'Could not verify that this profile is in the catalogue.')
              : ru
              ? 'Не удалось получить временные ссылки.'
              : 'Temporary links unavailable.',
          retry: () => _prepare(skipMissing: true),
          proceed:
              widget.withoutLinks ??
              () => _prepare(skipMissing: true, skipLinks: true),
          action: ru ? 'Без ссылок на анкеты' : 'Without profile links',
        );
      case _Stage.empty:
        return _message(ru ? 'Нет данных для PDF' : 'No content to export');
      case _Stage.failed:
        return _message(
          ru ? 'Не удалось собрать PDF.' : 'Could not create PDF.',
          retry: () => _prepare(),
        );
      case _Stage.ready:
        final file = proof!;
        final available = image != null && !sharing;
        if (!reading && image == null) {
          return _message(
            ru ? 'Предпросмотр недоступен.' : 'Preview unavailable.',
            retry: () => _show(page),
            proceed: kIsWeb && !sharing
                ? () => _export(context, print: false)
                : null,
            action: ru ? 'Скачать PDF для проверки' : 'Download PDF for review',
          );
        }

        if (widget.studio != null) {
          if (reading) return const Center(child: CircularProgressIndicator());
          return Image.memory(
            image!,
            fit: BoxFit.contain,
            semanticLabel: ru ? 'Страница анкеты A4' : 'Profile page A4',
          );
        }
        return Column(
          children: [
            Expanded(
              child: ColoredBox(
                // The mat around the paper follows the theme, as on the
                // single-profile screen.
                color: Theme.of(context).brightness == Brightness.dark
                    ? context.studio.veil
                    : const Color(0xffeae8e6),
                child: Center(
                  child: reading
                      ? const CircularProgressIndicator()
                      : InteractiveViewer(
                          key: ValueKey(page),
                          maxScale: 5,
                          child: Image.memory(
                            image!,
                            fit: BoxFit.contain,
                            semanticLabel: ru
                                ? 'Страница ${page + 1}'
                                : 'Page ${page + 1}',
                          ),
                        ),
                ),
              ),
            ),
            // One page needs no pager.
            if (file.pages > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: ru ? 'Предыдущая' : 'Previous',
                    onPressed: page > 0 && available
                        ? () => _show(page - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('${page + 1} / ${file.pages}'),
                  IconButton(
                    tooltip: ru ? 'Следующая' : 'Next',
                    onPressed: page + 1 < file.pages && available
                        ? () => _show(page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                spacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  Builder(
                    builder: (btn) => OutlinedButton.icon(
                      onPressed: available
                          ? () => _export(btn, print: true)
                          : null,
                      icon: const Icon(Icons.print_outlined),
                      label: Text(ru ? 'Печать' : 'Print'),
                    ),
                  ),
                  Builder(
                    builder: (btn) => FilledButton.icon(
                      onPressed: available
                          ? () => _export(btn, print: false)
                          : null,
                      icon: Icon(kIsWeb ? Icons.download : Icons.ios_share),
                      label: Text(
                        kIsWeb
                            ? (ru ? 'Скачать' : 'Download')
                            : (ru ? 'Поделиться' : 'Share'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final studio = widget.studio;
    if (studio != null) {
      final ready = stage == _Stage.ready && !reading && image != null;
      return studio(_body(), ready ? _export : null, sharing);
    }
    return Scaffold(
      appBar: AppBar(title: Text(ru ? 'Просмотр PDF' : 'PDF preview')),
      body: SafeArea(child: _body()),
    );
  }
}
