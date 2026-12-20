import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../services/local_db_service.dart';

/// Watches [LocalDbService] mutations for [table] and invalidates the owning
/// Riverpod provider whenever records are saved or deleted.
Future<T> watchDbTable<T>(
  Ref ref,
  DbTable table,
  Future<T> Function() loader,
) {
  void onChanged() => ref.invalidateSelf();
  LocalDbService.instance.addListener(table, onChanged);
  ref.onDispose(() => LocalDbService.instance.removeListener(table, onChanged));
  return loader();
}
