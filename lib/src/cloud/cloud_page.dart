import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/theme/zero_metrics.dart';
import 'package:football_ai_capture/src/theme/zero_type.dart';
import 'package:football_ai_capture/src/widgets/zero_widgets.dart';

/// Una pantalla de la nube: el título arriba y lo demás debajo, con desplazamiento.
class CloudPage extends StatelessWidget {
  const CloudPage({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ZeroColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(title, style: ZeroType.archivo(size: 20, weight: FontWeight.w600, color: ZeroColors.ink)),
      ),
      // Entero y no por partes, como haría un `ListView`: al salir de la pantalla, un campo perdería el
      // foco con el teclado abierto.
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(ZeroMetrics.gutter),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }
}

/// Un párrafo de explicación.
class CloudText extends StatelessWidget {
  const CloudText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: ZeroType.plex(size: 15, weight: FontWeight.w400, color: ZeroColors.inkSecondary, height: 1.5),
  );
}

/// Una fila que lleva a otro sitio, o que solo informa si [onTap] es `null`.
class CloudTile extends StatelessWidget {
  const CloudTile(this.title, this.note, this.onTap, {super.key});

  final String title;
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      child: ZeroTappable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
        decoration: BoxDecoration(
          color: ZeroColors.surface,
          border: Border.all(color: ZeroColors.border),
          borderRadius: BorderRadius.circular(ZeroMetrics.cardRadius),
        ),
        child: Padding(
          padding: ZeroMetrics.dataCardPadding,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: ZeroType.plex(size: 16, weight: FontWeight.w600, color: ZeroColors.ink, height: 1.3),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note,
                      style: ZeroType.plex(
                        size: 13,
                        weight: FontWeight.w400,
                        color: ZeroColors.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...<Widget>[
                const SizedBox(width: 14),
                Text(
                  '›',
                  style: ZeroType.archivo(size: 26, weight: FontWeight.w500, color: ZeroColors.accent, height: 1.0),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Pregunta antes de algo que no se puede deshacer.
Future<bool> confirmCloud(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  String no = 'Cancelar',
}) async {
  final bool? sure = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialog) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(no)),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          style: TextButton.styleFrom(foregroundColor: ZeroColors.alarm),
          child: Text(yes),
        ),
      ],
    ),
  );
  return sure ?? false;
}
