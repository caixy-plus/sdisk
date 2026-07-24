import 'dart:io';

int _atomicWriteSequence = 0;

/// Writes [contents] beside [target] and atomically replaces the destination.
Future<void> writeStringAtomically(File target, String contents) async {
  await target.parent.create(recursive: true);
  final temporary = File('${target.path}.$pid.${_atomicWriteSequence++}.tmp');
  try {
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(target.path);
  } finally {
    if (await temporary.exists()) await temporary.delete();
  }
}
