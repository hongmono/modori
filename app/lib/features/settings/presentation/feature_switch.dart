import 'package:flutter/material.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart';

/// Turns a part of the hub that is not a channel on or off, on every device.
class FeatureSwitch extends StatefulWidget {
  const FeatureSwitch(this.id, this.on, {super.key});
  final String id;
  final bool on;

  @override
  State<FeatureSwitch> createState() => _FeatureSwitchState();
}

class _FeatureSwitchState extends State<FeatureSwitch> {
  bool busy = false;

  Future<void> _set(bool on) async {
    setState(() => busy = true);
    await setChannel(context, () => readApp(context).toggleExtension(widget.id, on));
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Switch(value: widget.on, onChanged: busy ? null : _set);
}
