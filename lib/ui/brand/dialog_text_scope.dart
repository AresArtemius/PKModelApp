import 'package:flutter/widgets.dart';

/// Gives a dialog or sheet a text controller that lives exactly as long as
/// the dialog is on screen, the closing animation included.
///
/// A controller created next to `showDialog` and disposed as soon as the
/// call returns is still attached to the field while the dialog fades out:
/// the field loses focus, rebuilds and touches a disposed controller.
class DialogTextScope extends StatefulWidget {
  const DialogTextScope({super.key, this.text = '', required this.builder});

  final String text;
  final Widget Function(BuildContext context, TextEditingController controller)
  builder;

  @override
  State<DialogTextScope> createState() => _DialogTextScopeState();
}

class _DialogTextScopeState extends State<DialogTextScope> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.text,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
