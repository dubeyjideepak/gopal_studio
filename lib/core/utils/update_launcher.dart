import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import '../../services/app_activation_service.dart';

/// Signature for launching a downloaded Windows installer executable.
typedef WindowsInstallerLauncher = Future<void> Function(String exePath);

/// Opens or runs the platform update installer.
///
/// On Windows, when [ActivationInfo.downloadUrl] points directly to an `.exe`
/// installer, displays an in-app download progress dialog, verifies the
/// downloaded binary, launches the Inno Setup wizard via `cmd /c start`, and
/// exits the running app so files can be replaced cleanly.
Future<void> launchAppUpdateDownload(
  BuildContext context,
  ActivationInfo info, {
  Dio? dio,
  WindowsInstallerLauncher? onLaunchWindowsInstaller,
  VoidCallback? onAfterInstallerStarted,
}) async {
  final urlStr = info.downloadUrl;
  if (urlStr == null || urlStr.isEmpty) {
    final message = Uri.encodeComponent(
      'Hello Admin, please share the latest StudioBill Pro update '
      '(v${info.targetUpdateVersion}) for ${info.platform.toUpperCase()}.\n'
      'Client ID: ${info.clientId}',
    );
    final waUri = Uri.parse('https://wa.me/917458829500?text=$message');
    try {
      if (await canLaunchUrl(waUri)) {
        await launchUrl(waUri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
    return;
  }

  final uri = Uri.tryParse(urlStr);
  if (uri == null) return;

  final isWindowsExe =
      !kIsWeb && Platform.isWindows && uri.path.toLowerCase().endsWith('.exe');
  if (isWindowsExe && context.mounted) {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _WindowsUpdateDownloadDialog(
        url: urlStr,
        version: info.targetUpdateVersion,
        dio: dio,
        onLaunchInstaller: onLaunchWindowsInstaller ?? launchWindowsSetupExe,
        onAfterLaunch: onAfterInstallerStarted ?? () => exit(0),
      ),
    );
    return;
  }

  await _openExternalDownloadUrl(context, urlStr, uri);
}

/// Launches the Windows Inno Setup `.exe` through `cmd /c start` (ShellExecute)
/// so UAC elevation prompts cleanly without CreateProcess elevation error 740.
Future<void> launchWindowsSetupExe(String exePath) async {
  await Process.start(
    'cmd',
    ['/c', 'start', '', exePath, '/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
    mode: ProcessStartMode.detached,
  );
  await Future<void>.delayed(const Duration(milliseconds: 350));
}

Future<void> _openExternalDownloadUrl(
  BuildContext context,
  String urlStr,
  Uri uri,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: urlStr));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Download link copied to clipboard! Paste in browser.'),
          backgroundColor: AppColors.gold,
        ),
      );
    }
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: urlStr));
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Download link copied to clipboard!'),
        backgroundColor: AppColors.gold,
      ),
    );
  }
}

class _WindowsUpdateDownloadDialog extends StatefulWidget {
  final String url;
  final String version;
  final Dio? dio;
  final WindowsInstallerLauncher onLaunchInstaller;
  final VoidCallback onAfterLaunch;

  const _WindowsUpdateDownloadDialog({
    required this.url,
    required this.version,
    required this.dio,
    required this.onLaunchInstaller,
    required this.onAfterLaunch,
  });

  @override
  State<_WindowsUpdateDownloadDialog> createState() =>
      _WindowsUpdateDownloadDialogState();
}

class _WindowsUpdateDownloadDialogState
    extends State<_WindowsUpdateDownloadDialog> {
  final CancelToken _cancelToken = CancelToken();
  double? _progress;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String _statusText = 'Connecting to release server...';
  String? _errorText;
  bool _isLaunching = false;

  @override
  void initState() {
    super.initState();
    _startDownload();
  }

  Future<void> _startDownload() async {
    setState(() {
      _errorText = null;
      _progress = null;
      _receivedBytes = 0;
      _totalBytes = 0;
      _statusText = 'Downloading StudioBill Pro v${widget.version}...';
    });

    final ownsDio = widget.dio == null;
    final client = widget.dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(minutes: 10),
          ),
        );

    try {
      final tempDir = await getTemporaryDirectory();
      final safeVersion =
          widget.version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final partFile =
          File('${tempDir.path}${Platform.pathSeparator}StudioBillPro_$safeVersion.part');
      final exeFile =
          File('${tempDir.path}${Platform.pathSeparator}StudioBillPro_${safeVersion}_Setup.exe');

      if (await partFile.exists()) await partFile.delete();
      if (await exeFile.exists()) await exeFile.delete();

      await client.download(
        widget.url,
        partFile.path,
        cancelToken: _cancelToken,
        deleteOnError: true,
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total > 0 ? total : 0;
            _progress = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
          });
        },
      );

      final size = await partFile.length();
      if (size < 1024 * 1024) {
        await partFile.delete();
        throw Exception(
          'Downloaded installer looks incomplete (${(size / 1024).toStringAsFixed(0)} KB).',
        );
      }

      await partFile.rename(exeFile.path);
      if (!mounted) return;

      setState(() {
        _isLaunching = true;
        _progress = 1.0;
        _statusText = 'Launching setup wizard & upgrading app...';
      });

      await widget.onLaunchInstaller(exeFile.path);
      widget.onAfterLaunch();
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      if (mounted) {
        setState(() {
          _errorText = e.message ?? 'Download failed. Check internet connection.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (ownsDio) client.close();
    }
  }

  String _formatMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  void dispose() {
    if (!_cancelToken.isCancelled && !_isLaunching) {
      _cancelToken.cancel('Dialog closed');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pct = _progress != null ? (_progress! * 100).round() : null;

    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.gold.withOpacity(0.4)),
      ),
      title: Row(
        children: [
          const Icon(Icons.system_update_rounded, color: AppColors.gold),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorText != null
                  ? 'Update Download Failed'
                  : 'Updating to v${widget.version}',
              style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_errorText != null) ...[
            Text(
              _errorText!,
              style: const TextStyle(color: AppColors.error, fontSize: 13),
            ),
          ] else ...[
            Text(
              _statusText,
              style:
                  const TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: _progress,
              backgroundColor: AppColors.surfaceLight,
              color: AppColors.gold,
              minHeight: 7,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _totalBytes > 0
                      ? '${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)}'
                      : _receivedBytes > 0
                          ? _formatMb(_receivedBytes)
                          : 'Preparing...',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 12),
                ),
                if (pct != null)
                  Text(
                    '$pct%',
                    style: const TextStyle(
                      color: AppColors.gold,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        if (!_isLaunching)
          TextButton(
            onPressed: () {
              if (!_cancelToken.isCancelled) {
                _cancelToken.cancel('User cancelled');
              }
              Navigator.of(context).pop();
            },
            child: const Text('Cancel',
                style: TextStyle(color: AppColors.textMuted)),
          ),
        if (_errorText != null) ...[
          TextButton(
            onPressed: () async {
              final uri = Uri.tryParse(widget.url);
              Navigator.of(context).pop();
              if (uri != null && context.mounted) {
                await _openExternalDownloadUrl(context, widget.url, uri);
              }
            },
            child: const Text('Open in Browser'),
          ),
          ElevatedButton(
            onPressed: _startDownload,
            child: const Text('Retry'),
          ),
        ],
      ],
    );
  }
}
