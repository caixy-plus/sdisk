import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../theme/glass.dart';

/// 添加局域网盘时填写访问令牌。
Future<String?> showLanTokenDialog(
  BuildContext context, {
  required String deviceName,
  required String host,
  int port = 49110,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) =>
        _LanTokenDialog(deviceName: deviceName, host: host, port: port),
  );
}

class _LanTokenDialog extends StatefulWidget {
  final String deviceName;
  final String host;
  final int port;

  const _LanTokenDialog({
    required this.deviceName,
    required this.host,
    required this.port,
  });

  @override
  State<_LanTokenDialog> createState() => _LanTokenDialogState();
}

class _LanTokenDialogState extends State<_LanTokenDialog> {
  final _token = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _token.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final t = _token.text.trim();
    if (t.isEmpty) {
      setState(() => _error = '请输入对方「共享本机」面板上显示的 6 位令牌');
      return;
    }
    Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('输入访问令牌'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassPanel(
            radius: 12,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.deviceName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '${widget.host}:${widget.port}',
                  style: TextStyle(fontSize: 11, color: context.mutedInkColor),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '请向对方索要访问令牌（共享本机面板可见）',
            style: TextStyle(fontSize: 12, color: context.mutedInkColor),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _token,
            focusNode: _focus,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 12,
            decoration: InputDecoration(
              labelText: '访问令牌',
              hintText: '6 位数字',
              counterText: '',
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('确认添加')),
      ],
    );
  }
}
