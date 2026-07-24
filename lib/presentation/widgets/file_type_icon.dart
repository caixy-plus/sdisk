import 'package:flutter/material.dart';

import '../../domain/disk/file_entry.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';

enum _FileKind { folder, pdf, image, video, audio, archive, doc, other }

/// 按扩展名着色的圆角图标容器（NEW_UI P0-3）。实色底 + 白色图标，
/// 配色对齐设计稿 `.ftype`，两主题通用。
class FileTypeIcon extends StatelessWidget {
  final FileEntry entry;
  final double size;

  const FileTypeIcon({super.key, required this.entry, this.size = 36});

  _FileKind get _kind {
    if (entry.isDir) return _FileKind.folder;
    final ext = _ext(entry.name);
    if ([
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'heic',
      'bmp',
      'svg',
    ].contains(ext)) {
      return _FileKind.image;
    }
    if (['mp4', 'mov', 'mkv', 'avi', 'webm'].contains(ext)) {
      return _FileKind.video;
    }
    if (['mp3', 'm4a', 'wav', 'flac', 'aac', 'ogg'].contains(ext)) {
      return _FileKind.audio;
    }
    if (ext == 'pdf') return _FileKind.pdf;
    if (['zip', 'rar', '7z', 'tar', 'gz', 'bz2'].contains(ext)) {
      return _FileKind.archive;
    }
    if ([
      'md',
      'txt',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'csv',
      'ppt',
      'pptx',
      'rtf',
    ].contains(ext)) {
      return _FileKind.doc;
    }
    return _FileKind.other;
  }

  String _ext(String name) {
    final i = name.lastIndexOf('.');
    if (i < 0) return '';
    return name.substring(i + 1).toLowerCase();
  }

  /// 设计稿 `.ftype` 固定底色；folder/zip/doc 复用 AppColors 同值常量。
  (Color bg, IconData icon) get _style {
    switch (_kind) {
      case _FileKind.folder:
        return (AppColors.gold, Icons.folder_rounded); // #C59A54
      case _FileKind.pdf:
        return (const Color(0xFFC45C4A), Icons.picture_as_pdf_rounded);
      case _FileKind.image:
        return (const Color(0xFF5E8F6B), Icons.image_rounded);
      case _FileKind.video:
        return (const Color(0xFFD27A3A), Icons.movie_rounded);
      case _FileKind.audio:
        return (const Color(0xFFB08A3E), Icons.audiotrack_rounded);
      case _FileKind.archive:
        return (AppColors.btPurple, Icons.folder_zip_rounded); // #7B5E8A
      case _FileKind.doc:
        return (AppColors.ossBlue, Icons.description_rounded); // #4A6FA5
      case _FileKind.other:
        return (const Color(0xFF8A8178), Icons.insert_drive_file_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (bg, icon) = _style;
    final iconSize = size * 0.52;
    final radius = AppDimens.radiusSmall;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, color: Colors.white, size: iconSize),
    );
  }
}
