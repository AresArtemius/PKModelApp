part of 'portfolio_preview.dart';

/// One export session for a single profile. Changing fields replaces the
/// whole proof (including its pending raster and button callbacks).
class ProfilePdfStudio extends StatefulWidget {
  const ProfilePdfStudio({
    super.key,
    required this.content,
    required this.createLinks,
    required this.catalogLink,
    this.loadPage = _raster,
    this.render = renderPortfolio,
  });
  final PdfContent Function(SelectionPdfOptions) content;
  final PdfLinkBuilder createLinks;
  final bool catalogLink;
  final PdfPageLoader loadPage;
  final PdfRenderer render;

  @override
  State<ProfilePdfStudio> createState() => _ProfilePdfStudioState();
}

class _ProfilePdfStudioState extends State<ProfilePdfStudio> {
  SelectionPdfOptions get standard =>
      SelectionPdfOptions.portfolio(catalogLink: widget.catalogLink);
  late PdfContent data = widget.content(standard);
  SelectionPdfOptions get options => data.options;
  bool get ru => data.ru;
  bool enlarged = false;
  Future<Map<String, String>>? temporary;
  late final hourly = rate(true);
  late final daily = rate(false);
  String? rate(bool hour) {
    // Request just one fact so the hint uses the exact currency format of the PDF.
    const base = SelectionPdfOptions.photos();
    return widget
        .content(base.withExtras(hourly: hour, daily: !hour))
        .candidates
        .single
        .facts
        .firstOrNull
        ?.value;
  }

  Future<Map<String, String>> links(Iterable<String> ids) async {
    if (widget.catalogLink) return widget.createLinks(ids);
    final source = data;
    final request = temporary ??= widget.createLinks(ids);
    try {
      final result = await request;
      if (source.link(source.candidates.single, result) == null &&
          temporary == request) {
        temporary = null;
      }
      return result;
    } catch (_) {
      if (temporary == request) temporary = null;
      rethrow;
    }
  }

  void apply(SelectionPdfOptions next) {
    final updated = widget.content(next);
    updated.images.reuseFrom(data.images, updated.urls);
    setState(() => data = updated);
  }

  Future<void> fields() async {
    final next = await showDialog<SelectionPdfOptions>(
      context: context,
      builder: (_) => SelectionPdfOptionsDialog(
        initial: options,
        single: true,
        allowLinks: true,
        catalogLink: widget.catalogLink,
      ),
    );
    if (mounted && next != null) apply(next);
  }

  @override
  Widget build(BuildContext context) => PortfolioPreview(
    key: ObjectKey(data),
    data: data,
    createLinks: links,
    render: widget.render,
    loadPage: widget.loadPage,
    withoutLinks: () => apply(options.withExtras(link: false)),
    studio: (page, export, busy) => _screen(page, export, busy),
  );

  Widget _screen(Widget page, PdfExportAction? export, bool busy) {
    final c = context.studio;
    final sheet = export == null ? page : _paper(page);
    return PopScope(
      canPop: !enlarged,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && enlarged) setState(() => enlarged = false);
      },
      child: Scaffold(
        backgroundColor: c.canvas,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 740;
              final pad = box.maxWidth < 360 ? 12.0 : 20.0;
              final actions = export == null ? null : _actions(export, busy);
              final settings = _settings(busy);
              final mode = _mode(busy);
              final controlsWidth = box.maxWidth >= 980 ? 350.0 : 310.0;
              final header = _header(
                busy,
                compact:
                    (wide ? controlsWidth : box.maxWidth) <
                    MediaQuery.textScalerOf(context).scale(14) * 24,
              );
              final preview = Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: sheet,
              );
              Widget layout;
              if (enlarged) {
                layout = Column(
                  children: [
                    header,
                    Expanded(child: preview),
                    if (actions != null) actions,
                  ],
                );
              } else if (wide) {
                layout = Row(
                  children: [
                    Expanded(child: preview),
                    const SizedBox(width: 32),
                    SizedBox(
                      width: controlsWidth,
                      child: SingleChildScrollView(
                        key: const PageStorageKey('profile-pdf-wide'),
                        child: Column(
                          children: [
                            header,
                            mode,
                            const SizedBox(height: 18),
                            settings,
                            const SizedBox(height: 12),
                            if (actions != null) actions,
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              } else {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final small = box.maxHeight < 670 || scale > 1.25;
                layout = Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        key: const PageStorageKey('profile-pdf-narrow'),
                        child: Column(
                          children: [
                            header,
                            mode,
                            SizedBox(
                              height: small
                                  ? 310
                                  : (box.maxHeight -
                                            (options.photosOnly ? 255 : 385))
                                        .clamp(320.0, 640.0),
                              child: preview,
                            ),
                            settings,
                            if (box.maxHeight < 360 && actions != null) actions,
                          ],
                        ),
                      ),
                    ),
                    if (actions != null && box.maxHeight >= 360) actions,
                  ],
                );
              }
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 1060 : 500),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: layout,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(bool busy, {required bool compact}) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          IconButton(
            tooltip: enlarged
                ? (ru ? 'К настройкам' : 'Back to settings')
                : MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: () => enlarged
                ? setState(() => enlarged = false)
                : Navigator.pop(context),
            icon: Icon(
              enlarged ? Icons.arrow_back_rounded : Icons.close_rounded,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!compact)
                  Text(
                    'PK MANAGEMENT',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: c.accent,
                    ),
                  ),
                Text(
                  enlarged
                      ? (ru ? 'Просмотр PDF' : 'PDF preview')
                      : (ru ? 'Анкета в PDF' : 'Profile PDF'),
                  style: TextStyle(
                    fontSize: compact ? 17 : 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.8,
                    color: c.ink,
                  ),
                ),
              ],
            ),
          ),
          if (!enlarged)
            IconButton(
              tooltip: ru ? 'Выбрать поля' : 'Choose fields',
              onPressed: busy ? null : fields,
              icon: const Icon(Icons.tune_rounded),
            ),
          DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.veil),
            child: const AppearanceButton(),
          ),
        ],
      ),
    );
  }

  Widget _mode(bool busy) {
    final c = context.studio;
    Widget tab(bool photos, String text) {
      final selected = options.photosOnly == photos;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              foregroundColor: selected ? c.paper : c.muted,
              backgroundColor: selected ? c.action : Colors.transparent,
              textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            onPressed: busy
                ? null
                : () {
                    if (selected) return;
                    apply(
                      photos ? const SelectionPdfOptions.photos() : standard,
                    );
                  },
            child: Text(text, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.veil,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            tab(false, ru ? 'Портфолио' : 'Portfolio'),
            tab(true, ru ? 'Только фото' : 'Photos only'),
          ],
        ),
      ),
    );
  }

  Widget _paper(Widget page) {
    final c = context.studio;
    final paper = Padding(
      padding: EdgeInsets.all(enlarged ? 0 : 12),
      child: Center(
        child: AspectRatio(
          aspectRatio: PdfPageFormat.a4.width / PdfPageFormat.a4.height,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Color(0x1c100e10),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: page,
          ),
        ),
      ),
    );
    if (enlarged) {
      return InteractiveViewer(minScale: 1, maxScale: 5, child: paper);
    }
    return Material(
      color: c.veil,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => enlarged = true),
        child: Semantics(
          button: true,
          label: ru ? 'Увеличить страницу' : 'Enlarge page',
          child: Stack(
            fit: StackFit.expand,
            children: [
              paper,
              Positioned(
                right: 8,
                bottom: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.paper,
                    border: Border.all(color: c.line),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Icon(
                      Icons.open_in_full_rounded,
                      size: 17,
                      color: c.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settings(bool busy) {
    final c = context.studio;
    final o = options;
    final on =
        (o.includeHourlyRate && hourly != null) ||
        (o.includeDailyFee && daily != null);
    final label = TextStyle(color: c.muted, fontSize: 13, height: 1.35);
    Widget toggle(
      IconData icon,
      String name,
      String hint,
      bool value,
      ValueChanged<bool> change,
    ) {
      return MergeSemantics(
        child: InkWell(
          onTap: busy ? null : () => change(!value),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 20, color: c.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: c.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(hint, style: label),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Switch(
                  value: value,
                  onChanged: busy ? null : change,
                  activeTrackColor: c.accent,
                  activeThumbColor: c.paper,
                  inactiveTrackColor: c.muted.withValues(alpha: .5),
                  inactiveThumbColor: c.paper,
                  trackOutlineColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final amount = [
      if (hourly != null && (!on || o.includeHourlyRate))
        '$hourly/${ru ? 'час' : 'h'}',
      if (daily != null && (!on || o.includeDailyFee))
        '$daily/${ru ? 'день' : 'day'}',
    ].join(' · ');

    final String note;
    if (o.photosOnly) {
      note = ru
          ? 'Без имени, параметров и ссылок. Человека можно узнать по фото.'
          : 'No name, details or links. People may still be recognized in photos.';
    } else if (o.canLink) {
      note = ru
          ? 'Ссылка работает в готовом PDF и открывает всю анкету, включая скрытые здесь данные.'
          : 'The link in the exported PDF opens the full profile, including details hidden here.';
    } else if (!o.includeFullName) {
      note = ru ? 'Без имени, резюме и ссылки.' : 'No name, bio or link.';
    } else if (on) {
      note = ru
          ? 'Ставки включены. Без ссылки на анкету.'
          : 'Rates included. No profile link.';
    } else {
      note = ru
          ? 'Без гонораров и ссылки на анкету.'
          : 'No rates or profile link.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!o.photosOnly) ...[
          if (o.includeFullName)
            toggle(
              Icons.link_rounded,
              ru ? 'Ссылка на анкету' : 'Profile link',
              widget.catalogLink
                  ? (ru
                        ? 'Полная страница в каталоге'
                        : 'Full catalogue profile')
                  : (ru
                        ? 'Временный доступ к полной анкете'
                        : 'Temporary access to the full profile'),
              o.canLink,
              (v) => apply(o.withExtras(link: v)),
            ),
          if (hourly != null || daily != null) ...[
            if (o.includeFullName) Divider(height: 1, color: c.line),
            toggle(
              Icons.account_balance_wallet_outlined,
              ru ? 'Гонорары' : 'Rates',
              amount,
              on,
              (v) => apply(
                o.withExtras(
                  hourly: v && hourly != null,
                  daily: v && daily != null,
                ),
              ),
            ),
          ],
        ],
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: Semantics(liveRegion: true, child: Text(note, style: label)),
        ),
      ],
    );
  }

  Widget _actions(PdfExportAction export, bool busy) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 14),
      child: Row(
        children: [
          Builder(
            builder: (button) => IconButton(
              style: IconButton.styleFrom(
                minimumSize: const Size.square(50),
                backgroundColor: c.veil,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              tooltip: ru ? 'Печать' : 'Print',
              icon: const Icon(Icons.print_outlined),
              onPressed: busy ? null : () => export(button, print: true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Builder(
              builder: (button) => FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                onPressed: busy ? null : () => export(button, print: false),
                icon: Icon(
                  kIsWeb ? Icons.download_rounded : Icons.ios_share_rounded,
                  size: 19,
                ),
                label: Text(
                  kIsWeb
                      ? (ru ? 'Скачать PDF' : 'Download PDF')
                      : (ru ? 'Поделиться PDF' : 'Share PDF'),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
