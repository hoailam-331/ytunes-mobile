// The Cast button and its device list: this phone, or a TV or speaker on the Wi-Fi.

import 'package:flutter/material.dart';

import '../cast.dart';
import '../player.dart';
import '../strings.dart';
import '../theme.dart';
import 'widgets.dart';

class CastButton extends StatelessWidget {
  final Color? color;

  const CastButton({super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => IconButton(
        tooltip: 'Chromecast',
        icon: Icon(p.cast != null ? Icons.cast_connected_rounded : Icons.cast_rounded, color: p.cast != null ? Brand.accentText : (color ?? Colors.white.withAlpha(190))),
        onPressed: () => showCastPicker(context),
      ),
    );
  }
}

void showCastPicker(BuildContext context) {
  final scanner = CastScanner.instance;
  scanner.start();
  showModalBottomSheet(
    context: context,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) => _CastList(onDone: () => Navigator.of(sheet).pop()),
  ).whenComplete(scanner.stop);
}

class _CastList extends StatefulWidget {
  final VoidCallback onDone;

  const _CastList({required this.onDone});

  @override
  State<_CastList> createState() => _CastListState();
}

class _CastListState extends State<_CastList> {
  String? _connecting;

  Future<void> _pick(CastDevice? d) async {
    final p = PlayerController.instance;
    if (d == null) {
      await p.stopCast();
      widget.onDone();
      return;
    }
    if (p.cast?.device.id == d.id) {
      widget.onDone();
      return;
    }
    setState(() => _connecting = d.id);
    try {
      await p.startCast(d);
      if (mounted) {
        toast(context, '${tr('casting_to')} ${d.name}', icon: Icons.cast_connected_rounded);
        widget.onDone();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _connecting = null);
        toast(context, '${tr('cast_failed')}: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([CastScanner.instance, PlayerController.instance]),
      builder: (context, _) {
        final p = PlayerController.instance;
        final devices = CastScanner.instance.devices.values.toList()..sort((a, b) => a.name.compareTo(b.name));
        final on = p.cast?.device.id;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Row(children: [
                  Text(tr('play_on'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Brand.text)),
                  const Spacer(),
                  if (CastScanner.instance.scanning) SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Brand.textDim)),
                ]),
              ),
              ListTile(
                leading: Icon(Icons.smartphone_rounded, color: Brand.text),
                title: Text(tr('this_phone'), style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
                trailing: on == null ? Icon(Icons.check_rounded, color: Brand.accentText) : null,
                onTap: () => _pick(null),
              ),
              for (final d in devices)
                ListTile(
                  leading: Icon(d.model.toLowerCase().contains('speaker') || d.model.toLowerCase().contains('home') || d.model.toLowerCase().contains('nest') ? Icons.speaker_rounded : Icons.tv_rounded, color: Brand.text),
                  title: Text(d.name, style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
                  subtitle: d.model.isEmpty ? null : Text(d.model, style: TextStyle(color: Brand.textDim)),
                  trailing: _connecting == d.id
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : (on == d.id ? Icon(Icons.check_rounded, color: Brand.accentText) : null),
                  onTap: _connecting == null ? () => _pick(d) : null,
                ),
              if (devices.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Text(tr('cast_none'), style: TextStyle(color: Brand.textDim, fontSize: 13)),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
