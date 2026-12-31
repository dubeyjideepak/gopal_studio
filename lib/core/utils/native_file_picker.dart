import 'dart:io';
import 'package:flutter/foundation.dart';

/// Opens native OS dialogs on Windows/macOS to pick folders or video files
/// without requiring manual typing of disk paths.
class NativeFilePicker {
  static Future<String?> pickFolder({String title = 'Select Folder'}) async {
    if (kIsWeb) return null;
    try {
      if (Platform.isWindows) {
        final safeTitle = title.replaceAll("'", "''");
        final script = '''
Add-Type -AssemblyName System.Windows.Forms
\$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
\$dlg.Description = '$safeTitle'
\$dlg.ShowNewFolderButton = \$true
if (\$dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output \$dlg.SelectedPath
}
''';
        final res = await Process.run(
          'powershell',
          ['-NoProfile', '-STA', '-Command', script],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
      } else if (Platform.isMacOS) {
        final safeTitle = title.replaceAll('"', r'\"');
        final res = await Process.run(
          'osascript',
          ['-e', 'POSIX path of (choose folder with prompt "$safeTitle")'],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
      } else if (Platform.isLinux) {
        final res = await Process.run(
          'zenity',
          ['--file-selection', '--directory', '--title=$title'],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> pickVideoFile({
    String title = 'Select Video File',
  }) async {
    if (kIsWeb) return null;
    try {
      if (Platform.isWindows) {
        final safeTitle = title.replaceAll("'", "''");
        final script = '''
Add-Type -AssemblyName System.Windows.Forms
\$dlg = New-Object System.Windows.Forms.OpenFileDialog
\$dlg.Title = '$safeTitle'
\$dlg.Filter = 'Video Files|*.mp4;*.mkv;*.mov;*.avi;*.m4v;*.webm|All Files|*.*'
if (\$dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output \$dlg.FileName
}
''';
        final res = await Process.run(
          'powershell',
          ['-NoProfile', '-STA', '-Command', script],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
      } else if (Platform.isMacOS) {
        final safeTitle = title.replaceAll('"', r'\"');
        final res = await Process.run(
          'osascript',
          [
            '-e',
            'POSIX path of (choose file of type {"public.movie"} with prompt "$safeTitle")',
          ],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
      } else if (Platform.isLinux) {
        final res = await Process.run(
          'zenity',
          ['--file-selection', '--title=$title'],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<void> openFolder(String dirPath) async {
    if (kIsWeb || dirPath.trim().isEmpty) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer', [dirPath], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [dirPath], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [dirPath], mode: ProcessStartMode.detached);
      }
    } catch (_) {}
  }
}
