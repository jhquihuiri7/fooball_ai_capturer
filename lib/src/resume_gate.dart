/// Al abrir la app: si se cerró a mitad de una emisión, ofrece volver con un toque (A-06).
library;

import 'package:flutter/material.dart';

import 'package:football_ai_capture/src/generated/capture_api.g.dart';
import 'package:football_ai_capture/src/on_air_memory.dart';
import 'package:football_ai_capture/src/theme/zero_colors.dart';
import 'package:football_ai_capture/src/vps_pairing.dart';

class ResumeGate extends StatefulWidget {
  const ResumeGate({required this.api, required this.openCamera, required this.child, super.key});

  final CaptureHostApi api;

  /// Abre la cámara tal como estaba y, si dirigía, la pone a emitir sola.
  final void Function(OnAirMemory last) openCamera;
  final Widget child;

  @override
  State<ResumeGate> createState() => _ResumeGateState();
}

class _ResumeGateState extends State<ResumeGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offer());
  }

  /// El servidor del acceso que hay ahora en el Keychain.
  Future<String> _rigId() async {
    try {
      return (await VpsPairing.load(widget.api))?.rigId ?? '';
    } on Exception {
      return '';
    }
  }

  Future<void> _offer() async {
    final DateTime now = DateTime.now();
    final OnAirMemory? last = await OnAirMemory.load(now);
    if (last == null) return;
    // El segundo iPhone usa el acceso del que dirige, que no se queda en él.
    final bool same = !last.directs || last.rigId == await _rigId();
    if (!mounted) return;
    final bool back = same && await _ask(last, now.difference(last.since).inMinutes);
    if (!back) return OnAirMemory.forget();
    if (mounted) widget.openCamera(last);
  }

  Future<bool> _ask(OnAirMemory last, int minutes) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (BuildContext dialog) => AlertDialog(
          title: const Text('Zero se cerró mientras transmitías'),
          content: Text(
            '${minutes < 1 ? 'Hace un momento' : 'Empezaste hace $minutes min'}. ${last.directs ? 'Al volver, sale al '
                      'aire sola en cuanto la cámara esté lista, con el marcador como estaba.' : 'Al volver, el otro '
                      'iPhone pone en marcha esta cámara.'}',
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Ahora no')),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              style: TextButton.styleFrom(foregroundColor: ZeroColors.accent),
              child: Text(last.directs ? 'Volver al aire' : 'Volver a la cámara'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => widget.child;
}
