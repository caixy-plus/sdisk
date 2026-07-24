import 'package:equatable/equatable.dart';

import 'disk_capabilities.dart';

/// 盘类型（DESIGN §2.1）。"本机对外共享"是设置项能力，不是独立盘类型。
enum DiskType { oss, local, lan, bluetooth }

extension DiskTypeX on DiskType {
  String get label {
    switch (this) {
      case DiskType.oss:
        return '云盘';
      case DiskType.local:
        return '本机';
      case DiskType.lan:
        return '局域网';
      case DiskType.bluetooth:
        return '蓝牙';
    }
  }

  DiskCapabilities get defaultCapabilities {
    switch (this) {
      case DiskType.oss:
        return DiskCapabilities.oss;
      case DiskType.local:
        return DiskCapabilities.local;
      case DiskType.lan:
        return DiskCapabilities.lan;
      case DiskType.bluetooth:
        return DiskCapabilities.bluetooth;
    }
  }
}

/// 盘统一抽象的元数据。敏感凭证不进此模型，
/// 单独经 flutter_secure_storage 加密存储（DESIGN §9/§11）。
class Disk extends Equatable {
  final String id;
  final DiskType type;
  final String nickname;
  final bool isDefault;
  final bool isPinned;
  final int sortOrder;

  /// 在线性。本地盘恒为 true；其余视连通性。
  final bool online;

  /// 非敏感配置（如本地 rootPath、OSS bucket/endpoint/region、LAN host/port）。
  /// 敏感字段（AK secret、密码）不放这里。
  final Map<String, dynamic> config;

  const Disk({
    required this.id,
    required this.type,
    required this.nickname,
    this.isDefault = false,
    this.isPinned = false,
    this.sortOrder = 0,
    this.online = false,
    this.config = const {},
  });

  DiskCapabilities get capabilities => type.defaultCapabilities;

  Disk copyWith({
    String? nickname,
    bool? isDefault,
    bool? isPinned,
    int? sortOrder,
    bool? online,
    Map<String, dynamic>? config,
  }) {
    return Disk(
      id: id,
      type: type,
      nickname: nickname ?? this.nickname,
      isDefault: isDefault ?? this.isDefault,
      isPinned: isPinned ?? this.isPinned,
      sortOrder: sortOrder ?? this.sortOrder,
      online: online ?? this.online,
      config: config ?? this.config,
    );
  }

  @override
  List<Object?> get props => [
    id,
    type,
    nickname,
    isDefault,
    isPinned,
    sortOrder,
    online,
    config,
  ];
}
