import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/update_launcher.dart';
import '../../../services/app_activation_service.dart';

/// Blocking screen displayed when Firestore enforces a mandatory app update.
class ForceUpdateScreen extends ConsumerStatefulWidget {
  const ForceUpdateScreen({super.key});

  @override
  ConsumerState<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends ConsumerState<ForceUpdateScreen> {
  bool _isChecking = false;

  Future<void> _recheckUpdate() async {
    setState(() => _isChecking = true);
    try {
      final info = await ref
          .read(activationStateProvider.notifier)
          .checkActivation(forceOnlineCheck: true);
      if (mounted && info.requiresForceUpdate) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Version ${info.targetUpdateVersion} is still required to continue.',
            ),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not reach Firestore: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  Future<void> _openDownload(ActivationInfo info) =>
      launchAppUpdateDownload(context, info);

  @override
  Widget build(BuildContext context) {
    final activationAsync = ref.watch(activationStateProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: activationAsync.when(
                data: (info) => _buildContent(context, info),
                loading: () => const Center(
                  child: CircularProgressIndicator(color: AppColors.gold),
                ),
                error: (e, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: AppColors.error, size: 56),
                    const SizedBox(height: 16),
                    Text('Error checking updates: $e',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.error)),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _recheckUpdate,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ActivationInfo info) {
    final hasUrl = info.downloadUrl != null && info.downloadUrl!.isNotEmpty;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.gold.withOpacity(0.14),
            border: Border.all(color: AppColors.gold.withOpacity(0.6), width: 2),
            boxShadow: [
              BoxShadow(
                color: AppColors.gold.withOpacity(0.22),
                blurRadius: 24,
                spreadRadius: 4,
              ),
            ],
          ),
          child: const Icon(
            Icons.system_update_rounded,
            color: AppColors.gold,
            size: 46,
          ),
        ).animate().scale(duration: 350.ms, curve: Curves.easeOutBack),
        const SizedBox(height: 24),
        const Text(
          'Update Required',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.4,
          ),
        ).animate().fadeIn(delay: 80.ms),
        const SizedBox(height: 10),
        Text(
          info.updateMessage ??
              'A mandatory update (v${info.targetUpdateVersion}) is required to keep using StudioBill Pro.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
            height: 1.45,
          ),
        ).animate().fadeIn(delay: 140.ms),
        const SizedBox(height: 26),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              _VersionRow(
                label: 'Installed Version',
                value: 'v${info.currentVersion}',
                color: AppColors.textMuted,
              ),
              const Divider(color: AppColors.border, height: 22),
              _VersionRow(
                label: 'Required Version',
                value: 'v${info.targetUpdateVersion}',
                color: AppColors.gold,
              ),
              const Divider(color: AppColors.border, height: 22),
              _VersionRow(
                label: 'Platform',
                value: info.platform.toUpperCase(),
                color: AppColors.textPrimary,
              ),
            ],
          ),
        ).animate().fadeIn(delay: 200.ms),
        const SizedBox(height: 26),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => _openDownload(info),
            icon: Icon(
              hasUrl ? Icons.download_rounded : Icons.chat_rounded,
            ),
            label: Text(
              hasUrl
                  ? 'Download Update (v${info.targetUpdateVersion})'
                  : 'Get Latest Build on WhatsApp',
            ),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ).animate().fadeIn(delay: 260.ms),
        if (hasUrl) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: info.downloadUrl!));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Download link copied to clipboard!'),
                      backgroundColor: AppColors.gold,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copy Download Link'),
            ),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _isChecking ? null : _recheckUpdate,
            icon: _isChecking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.gold),
                  )
                : const Icon(Icons.refresh_rounded),
            label: Text(
              _isChecking ? 'Checking Firestore...' : 'Recheck Status',
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.textPrimary,
              side: BorderSide(color: AppColors.gold.withOpacity(0.5)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ).animate().fadeIn(delay: 300.ms),
      ],
    );
  }
}

class _VersionRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _VersionRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 14,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ],
    );
  }
}
