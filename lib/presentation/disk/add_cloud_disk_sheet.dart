import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/di.dart';
import '../../data/disk/disk_registry.dart';
import '../../data/oss/oss_config.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';

/// 阿里云 OSS 官方文档链接（NEW_UI P1-5「如何获取?」）。
abstract final class OssDocLinks {
  static const bucket =
      'https://help.aliyun.com/zh/oss/user-guide/create-a-bucket-4';
  static const accessKey =
      'https://help.aliyun.com/zh/ram/user-guide/create-an-accesskey-pair';
}

Future<void> openOssDoc(String url) async {
  final uri = Uri.parse(url);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// 添加或编辑阿里云 OSS 云盘表单（DESIGN §3.1 / NEW_UI P1-5）。
Future<bool?> showAddCloudDiskSheet(
  BuildContext context, {
  String? editDiskId,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AddCloudDiskSheet(editDiskId: editDiskId),
  );
}

class _AddCloudDiskSheet extends StatefulWidget {
  final String? editDiskId;
  const _AddCloudDiskSheet({this.editDiskId});

  @override
  State<_AddCloudDiskSheet> createState() => _AddCloudDiskSheetState();
}

class _AddCloudDiskSheetState extends State<_AddCloudDiskSheet> {
  final _form = GlobalKey<FormState>();
  final _nickname = TextEditingController();
  final _bucket = TextEditingController();
  final _endpoint = TextEditingController(text: 'oss-cn-hangzhou.aliyuncs.com');
  final _akId = TextEditingController();
  final _akSecret = TextEditingController();

  bool _testing = false;
  bool _saving = false;
  String? _testResult;
  bool _testOk = false;

  bool get _isEdit => widget.editDiskId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) _prefill();
  }

  void _prefill() {
    final disk = getIt<DiskRegistry>().disks.firstWhere(
      (d) => d.id == widget.editDiskId,
    );
    _nickname.text = disk.nickname;
    final cfg = OssConfig.fromConfigMap(disk.config);
    _bucket.text = cfg.bucket;
    _endpoint.text = cfg.endpoint;
    _akId.text = cfg.accessKeyId;
  }

  @override
  void dispose() {
    for (final c in [_nickname, _bucket, _endpoint, _akId, _akSecret]) {
      c.dispose();
    }
    super.dispose();
  }

  OssConfig _config() => OssConfig(
    bucket: _bucket.text.trim(),
    endpoint: _endpoint.text.trim(),
    accessKeyId: _akId.text.trim(),
  );

  Future<void> _test() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      await getIt<DiskRegistry>().testOssConnectionForDisk(
        widget.editDiskId,
        _config(),
        secret: _akSecret.text.trim().isEmpty ? null : _akSecret.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _testOk = true;
        _testResult = '连接成功，鉴权通过';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testResult = '连接失败：$e';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      if (_isEdit) {
        await getIt<DiskRegistry>().updateOssCredentials(
          widget.editDiskId!,
          nickname: _nickname.text.trim().isEmpty
              ? _bucket.text.trim()
              : _nickname.text.trim(),
          config: _config(),
          secret: _akSecret.text.trim().isEmpty ? null : _akSecret.text.trim(),
        );
      } else {
        final nick = _nickname.text.trim().isEmpty
            ? _bucket.text.trim()
            : _nickname.text.trim();
        await getIt<DiskRegistry>().addOssDisk(
          nick,
          _config(),
          _akSecret.text.trim(),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _testResult = '${_isEdit ? '保存' : '添加'}失败：$e';
        _testOk = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final scheme = Theme.of(context).colorScheme;
    return AuroraBackground(
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppDimens.sp4,
            AppDimens.sp4,
            AppDimens.sp4,
            AppDimens.sp4 + bottom,
          ),
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.cloud_rounded, color: AppColors.ossBlue),
                      const SizedBox(width: AppDimens.sp2),
                      Text(
                        _isEdit ? '修改 OSS 凭证' : '添加阿里云 OSS 云盘',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimens.sp3),
                  Container(
                    padding: const EdgeInsets.all(AppDimens.sp3),
                    decoration: BoxDecoration(
                      color: AppColors.cinnabar.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(
                        AppDimens.radiusSmall,
                      ),
                      border: Border.all(
                        color: AppColors.cinnabar.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: AppColors.cinnabar.withValues(alpha: .9),
                        ),
                        const SizedBox(width: AppDimens.sp2),
                        Expanded(
                          child: Text(
                            '建议用 RAM 子账号 + 仅目标 Bucket 的最小授权，避免主账号密钥风险。',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp3),
                  _field(_nickname, '昵称（可选）', '例如：我的备份盘'),
                  _field(
                    _bucket,
                    'Bucket',
                    '例如：my-bucket',
                    required: true,
                    helpUrl: OssDocLinks.bucket,
                  ),
                  _field(
                    _endpoint,
                    'Endpoint',
                    'oss-cn-hangzhou.aliyuncs.com',
                    required: true,
                  ),
                  _field(
                    _akId,
                    'AccessKey ID',
                    '以 LTAI 开头',
                    required: true,
                    helpUrl: OssDocLinks.accessKey,
                  ),
                  _field(
                    _akSecret,
                    'AccessKey Secret',
                    _isEdit ? '留空表示不修改' : '请妥善保管',
                    required: !_isEdit,
                    obscure: true,
                  ),
                  if (_testOk) ...[
                    const SizedBox(height: AppDimens.sp2),
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle,
                          color: Colors.green,
                          size: 18,
                        ),
                        const SizedBox(width: AppDimens.sp2),
                        Text(
                          _testResult ?? '连接成功，鉴权通过',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ] else if (_testResult != null) ...[
                    const SizedBox(height: AppDimens.sp2),
                    Row(
                      children: [
                        const Icon(
                          Icons.error_outline,
                          color: Colors.redAccent,
                          size: 18,
                        ),
                        const SizedBox(width: AppDimens.sp2),
                        Expanded(
                          child: Text(
                            _testResult!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.redAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppDimens.sp4),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: _testing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.wifi_tethering, size: 18),
                          label: const Text('测试连接'),
                          onPressed: _testing || _saving ? null : _test,
                        ),
                      ),
                      const SizedBox(width: AppDimens.sp3),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _testOk
                                ? scheme.primary
                                : scheme.primary.withValues(alpha: 0.55),
                          ),
                          icon: _saving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  _isEdit ? Icons.save : Icons.add,
                                  size: 18,
                                ),
                          label: Text(_isEdit ? '保存' : '添加'),
                          onPressed: _testing || _saving ? null : _save,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    String hint, {
    bool required = false,
    bool obscure = false,
    String? helpUrl,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp3),
      child: TextFormField(
        controller: c,
        obscureText: obscure,
        onChanged: (_) {
          if (_testOk) setState(() => _testOk = false);
        },
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: helpUrl == null
              ? null
              : TextButton(
                  onPressed: () => openOssDoc(helpUrl),
                  child: const Text('如何获取?', style: TextStyle(fontSize: 11)),
                ),
        ),
        validator: required
            ? (v) => (v == null || v.trim().isEmpty) ? '必填' : null
            : null,
      ),
    );
  }
}
