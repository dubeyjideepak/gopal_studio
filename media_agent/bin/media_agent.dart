import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:studiobill_media_agent/studiobill_media_agent.dart';

Future<void> main(List<String> args) async {
  final defaultDataDir = Platform.isWindows
      ? p.join(
          Platform.environment['ProgramData'] ?? r'C:\ProgramData',
          'StudioBillPro',
          'MediaAgent',
        )
      : p.join(
          Platform.environment['HOME'] ?? Directory.current.path,
          '.studiobill_media_agent',
        );

  String dataDir = defaultDataDir;
  int? adminPortOverride;
  int? publicPortOverride;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--data-dir' && i + 1 < args.length) {
      dataDir = args[++i];
    } else if (arg == '--admin-port' && i + 1 < args.length) {
      adminPortOverride = int.tryParse(args[++i]);
    } else if (arg == '--public-port' && i + 1 < args.length) {
      publicPortOverride = int.tryParse(args[++i]);
    }
  }

  final store = VaultStore(dataDir: dataDir);
  await store.init();

  final processor = MediaProcessor(store: store);
  final server = VaultHttpServer(store: store, processor: processor);

  await server.start(
    overrideAdminPort: adminPortOverride,
    overridePublicPort: publicPortOverride,
  );

  print(
    '[StudioBillMediaAgent] Admin API: http://127.0.0.1:${server.adminPort}/admin/health',
  );
  print(
    '[StudioBillMediaAgent] Public Portal & Streamer: http://0.0.0.0:${server.publicPort}/',
  );
  print('[StudioBillMediaAgent] Vault Dir: ${store.config.vaultRootDir}');

  final completer = Completer<void>();
  void shutdown(ProcessSignal _) {
    if (!completer.isCompleted) completer.complete();
  }

  ProcessSignal.sigint.watch().listen(shutdown);
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen(shutdown);
  }

  await completer.future;
  await server.stop();
}
