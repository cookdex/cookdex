import 'page_headings.dart';
import 'pixel_scroll.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_platform.dart';
import '../help_content.dart';
import '../settings_platform.dart';
import 'feedback.dart';
import 'navigation_feedback.dart';

Future<void> openHelpSection(
  BuildContext context,
  HelpSection section, {
  Future<void> Function(String)? openUrl,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  cookdexRoute<void>(
    context,
    builder: (_) => HowCookdexWorksScreen(
      initialSection: section,
      loadAppInfo: SettingsPlatform().appInfo,
      openUrl: openUrl ?? NativeAppPlatform().openSource,
    ),
  ),
);

class HowCookdexWorksScreen extends StatefulWidget {
  const HowCookdexWorksScreen({
    super.key,
    required this.loadAppInfo,
    required this.openUrl,
    this.initialSection,
  });

  final Future<String> Function() loadAppInfo;
  final Future<void> Function(String) openUrl;
  final HelpSection? initialSection;

  @override
  State<HowCookdexWorksScreen> createState() => _HowCookdexWorksScreenState();
}

class _HowCookdexWorksScreenState extends State<HowCookdexWorksScreen> {
  bool _copying = false;
  final _initialCard = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.initialSection != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final card = _initialCard.currentContext;
        if (card != null) Scrollable.ensureVisible(card);
      });
    }
  }

  Future<void> _copyAppInfo() async {
    if (_copying) return;
    setState(() => _copying = true);
    try {
      final info = await widget.loadAppInfo();
      await Clipboard.setData(ClipboardData(text: info));
      if (mounted) showFeedback(context, helpAppInfoCopied);
    } catch (_) {
      if (mounted) {
        showFeedback(context, helpAppInfoFailure, kind: FeedbackKind.error);
      }
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Future<void> _openLink(HelpLink link) async {
    try {
      await widget.openUrl(link.url);
    } catch (_) {
      if (mounted) {
        showFeedback(context, helpLinkFailure, kind: FeedbackKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageHeadingBar(context, title: helpTitle),
    body: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side =
              ((constraints.maxWidth - 760) / 2).clamp(0.0, double.infinity) +
              16;
          // Mount every section header so a direct link can reach even the
          // last card before the reader has scrolled through the guide.
          return PixelSingleChildScrollView(
            key: const PageStorageKey('how-cookdex-works'),
            padding: EdgeInsets.fromLTRB(side, 16, side, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(helpIntroduction),
                ),
                for (final section in helpSections)
                  Card(
                    key: section.id == widget.initialSection?.id
                        ? _initialCard
                        : null,
                    clipBehavior: Clip.antiAlias,
                    child: ExpansionTile(
                      key: PageStorageKey('help-${section.id}'),
                      initiallyExpanded:
                          section.id ==
                          (widget.initialSection?.id ?? 'start'),
                      title: Text(section.title),
                      expandedAlignment: Alignment.centerLeft,
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        ..._helpText(section.paragraphs, section.links),
                        for (final group in section.groups) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Semantics(
                                header: true,
                                child: Text(
                                  group.title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                            ),
                          ),
                          ..._helpText(group.paragraphs, group.links),
                        ],
                        if (section.id == 'feedback')
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _copying ? null : _copyAppInfo,
                              icon: const Icon(Symbols.content_copy),
                              label: const Text(helpCopyAppInfo),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );

  List<Widget> _helpText(List<String> paragraphs, List<HelpLink> links) => [
    for (final paragraph in paragraphs)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: _HelpParagraph(paragraph),
        ),
      ),
    for (final link in links)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _openLink(link),
          icon: const Icon(Symbols.open_in_new),
          label: Text(link.label),
        ),
      ),
  ];
}

class _HelpParagraph extends StatelessWidget {
  const _HelpParagraph(this.text);

  final String text;

  Widget _copy(String value) {
    if (!value.contains('⋮')) return Text(value);
    final parts = value.split('⋮');
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0)
              TextSpan(
                text: String.fromCharCode(Symbols.more_vert.codePoint),
                style: TextStyle(
                  fontFamily: Symbols.more_vert.fontFamily,
                  package: Symbols.more_vert.fontPackage,
                ),
              ),
            TextSpan(text: parts[i]),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final marker = RegExp(r'^(•|\d+\.) ').firstMatch(text);
    return Semantics(
      key: ValueKey('help-paragraph-$text'),
      label: text,
      excludeSemantics: true,
      child: marker == null
          ? _copy(text)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(marker.group(1)!),
                const SizedBox(width: 8),
                Expanded(child: _copy(text.substring(marker.end))),
              ],
            ),
    );
  }
}
