import 'package:flutter/material.dart';

/// Let long document names wrap after underscores without changing the
/// attachment name, the accessible label, or the URL used for download.
class ChatFileName extends StatelessWidget {
  const ChatFileName(this.name, {required this.style, super.key});

  final String name;
  final TextStyle style;

  @override
  Widget build(BuildContext context) =>
      Text(name.replaceAll('_', '_\u200B'), semanticsLabel: name, style: style);
}
