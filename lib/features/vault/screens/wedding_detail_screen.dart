import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/native_file_picker.dart';
import '../../../services/wedding_vault_service.dart';
import '../../../shared/models/wedding_vault_models.dart';

class WeddingDetailScreen extends StatefulWidget {
  final String weddingId;
  const WeddingDetailScreen({super.key, required this.weddingId});

  @override
  State<WeddingDetailScreen> createState() => _WeddingDetailScreenState();
}

class _WeddingDetailScreenState extends State<WeddingDetailScreen> {
  VaultWeddingModel? _wedding;
  VaultHealth _health = const VaultHealth();
  List<VaultJobModel> _jobs = const [];
  bool _loading = true;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final svc = WeddingVaultService.instance;
      final w = await svc.getWedding(widget.weddingId);
      final health = await svc.getHealth();
      final jobs = await svc.listJobs();
      if (!mounted) return;
      setState(() {
        _wedding = w;
        _health = health;
        _jobs = jobs.where((j) => j.weddingId == widget.weddingId).toList();
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = 'Could not load wedding details.';
      });
    }
  }

  Future<void> _showImportPhotosDialog() async {
    final dirCtrl = TextEditingController();
    final folderCtrl = TextEditingController();

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Add Wedding Photos',
          style: TextStyle(color: AppColors.gold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: dirCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Photos Folder *',
                      hintText: r'e.g. D:\Weddings\Rohit_Priya\Photos',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.folder_open_rounded, size: 16),
                  label: const Text('Browse'),
                  onPressed: () async {
                    final picked = await NativeFilePicker.pickFolder(
                      title: 'Choose Folder with Wedding Photos',
                    );
                    if (picked != null) dirCtrl.text = picked;
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: folderCtrl,
              decoration: const InputDecoration(
                labelText: 'Album / Function Name (Optional)',
                hintText: 'e.g. Haldi, Sangeet (subfolders added automatically)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (dirCtrl.text.trim().isEmpty) return;
              await WeddingVaultService.instance.importPhotoFolder(
                weddingId: widget.weddingId,
                sourceDir: dirCtrl.text.trim(),
                folderName: folderCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Add Photos'),
          ),
        ],
      ),
    );

    if (submitted == true) await _load();
  }

  Future<void> _showAttachVideoDialog() async {
    final titleCtrl = TextEditingController(text: 'Full Wedding Video');
    final catCtrl = TextEditingController(text: 'Wedding Film');
    final origCtrl = TextEditingController();
    final slimCtrl = TextEditingController();

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Add Wedding Video',
          style: TextStyle(color: AppColors.gold),
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Video Name *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: catCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Function / Type (Highlights, Full Film, Teaser)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: origCtrl,
                        decoration: const InputDecoration(
                          labelText: '1. Main Original Video File *',
                          hintText: r'e.g. D:\Weddings\Master_4K.mp4',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.video_file_rounded, size: 16),
                      label: const Text('Browse'),
                      onPressed: () async {
                        final picked = await NativeFilePicker.pickVideoFile(
                          title: 'Choose Original Wedding Video',
                        );
                        if (picked != null) origCtrl.text = picked;
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: slimCtrl,
                        decoration: const InputDecoration(
                          labelText: '2. Smaller Video from Slim4K (Optional)',
                          hintText: 'Faster to watch online & smaller download',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.video_file_rounded, size: 16),
                      label: const Text('Browse'),
                      onPressed: () async {
                        final picked = await NativeFilePicker.pickVideoFile(
                          title: 'Choose Smaller Slim4K Video',
                        );
                        if (picked != null) slimCtrl.text = picked;
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (origCtrl.text.trim().isEmpty) return;
              await WeddingVaultService.instance.attachVideo(
                weddingId: widget.weddingId,
                title: titleCtrl.text.trim(),
                category: catCtrl.text.trim(),
                originalPath: origCtrl.text.trim(),
                slimPath: slimCtrl.text.trim(),
                autoGenerateSlim: false,
              );
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save Video'),
          ),
        ],
      ),
    );

    if (submitted == true) await _load();
  }

  Future<void> _exportSelected() async {
    final res = await WeddingVaultService.instance
        .exportSelectedOriginals(widget.weddingId);
    final exportDir = (res['exportDir'] as String?) ?? '';
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Done! ${res['copied']} chosen photos saved to a clean folder.',
        ),
        backgroundColor: AppColors.success,
        action: exportDir.isNotEmpty
            ? SnackBarAction(
                label: 'Open Folder',
                textColor: Colors.white,
                onPressed: () => NativeFilePicker.openFolder(exportDir),
              )
            : null,
      ),
    );
  }

  Future<void> _toggleOriginalLock(bool lock) async {
    await WeddingVaultService.instance.updateWedding(widget.weddingId, {
      'originalDownloadLocked': lock,
    });
    await _load();
  }

  String _friendlyJobTitle(VaultJobModel j) {
    if (j.type == 'photos') return 'Preparing photos for phone view';
    if (j.type == 'r2_sync') return 'Saving previews for night viewing';
    return 'Working';
  }

  @override
  Widget build(BuildContext context) {
    final w = _wedding;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(w?.coupleTitle ?? 'Wedding Details'),
        actions: [
          if (w != null)
            IconButton(
              icon: const Icon(Icons.share_rounded, color: AppColors.whatsapp),
              tooltip: 'Send on WhatsApp',
              onPressed: () =>
                  WeddingVaultService.instance.shareWeddingInviteViaWhatsApp(w),
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.gold),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
          : _error != null || w == null
              ? Center(
                  child: Text(_error ?? 'Wedding not found',
                      style: const TextStyle(color: AppColors.error)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _buildInviteAndLockCard(w),
                    const SizedBox(height: 14),
                    if (_jobs.any(
                        (j) => j.status == 'running' || j.status == 'queued'))
                      _buildActiveJobsCard(),
                    _buildVideosCard(w),
                    const SizedBox(height: 14),
                    _buildPhotosCard(w),
                    const SizedBox(height: 40),
                  ],
                ),
    );
  }

  Widget _buildInviteAndLockCard(VaultWeddingModel w) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              QrImageView(
                data: w.shareUrl.isNotEmpty ? w.shareUrl : w.directPortalUrl,
                version: QrVersions.auto,
                size: 86,
                backgroundColor: Colors.white,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      w.coupleTitle,
                      style: const TextStyle(
                        color: AppColors.gold,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Wedding Code: ${w.slug}  •  PIN: ${w.accessPinPlain}',
                      style: const TextStyle(color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      w.shareUrl.isNotEmpty ? w.shareUrl : w.directPortalUrl,
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy Link'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(
                        text: w.shareUrl.isNotEmpty
                            ? w.shareUrl
                            : w.directPortalUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Customer link copied!')),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.whatsapp,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.chat_rounded, size: 18),
                  label: const Text('Send on WhatsApp'),
                  onPressed: () =>
                      WeddingVaultService.instance.shareWeddingInviteViaWhatsApp(w),
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: AppColors.border),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: w.originalDownloadLocked,
            activeColor: AppColors.warning,
            title: const Text(
              'Pause Full Original Video Download',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            subtitle: const Text(
              'Open by default. Turn ON if payment is pending — photo selection and online watch still stay open.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            onChanged: _toggleOriginalLock,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveJobsCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _jobs
            .where((j) => j.status == 'running' || j.status == 'queued')
            .map((j) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_friendlyJobTitle(j)}: ${j.message}',
                          style: const TextStyle(color: AppColors.textPrimary)),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: j.progress > 0 ? j.progress : null,
                        color: AppColors.gold,
                      ),
                    ],
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildVideosCard(VaultWeddingModel w) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Wedding Videos',
                style: TextStyle(
                  color: AppColors.gold,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              ElevatedButton.icon(
                onPressed: _showAttachVideoDialog,
                icon: const Icon(Icons.video_call_rounded, size: 18),
                label: const Text('Add Video'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (w.videos.isEmpty)
            const Text(
              'No videos added yet. Tap Add Video to pick your main wedding video (and optional smaller copy from Slim4K).',
              style: TextStyle(color: AppColors.textMuted),
            )
          else
            ...w.videos.map((v) {
              final hasSlim = v.slimSizeBytes > 0;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(v.title,
                            style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.bold)),
                        Text(
                            hasSlim
                                ? 'Compact + Original Ready'
                                : 'Original Ready',
                            style: TextStyle(
                              color:
                                  hasSlim ? AppColors.success : AppColors.info,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            )),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hasSlim
                          ? 'Full Original: ${formatVaultBytes(v.originalSizeBytes)} • Phone Copy (Slim4K): ${formatVaultBytes(v.slimSizeBytes)}'
                          : 'Full Original: ${formatVaultBytes(v.originalSizeBytes)}',
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildPhotosCard(VaultWeddingModel w) {
    final selectedPhotos = w.photos.where((p) => p.selected).toList();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Photos (${w.selectedCount} / ${w.albumQuota} Chosen)',
                style: const TextStyle(
                  color: AppColors.gold,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              ElevatedButton.icon(
                onPressed: _showImportPhotosDialog,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Add Photo Folder'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_health.r2Configured)
                OutlinedButton.icon(
                  icon: const Icon(Icons.cloud_upload_rounded, size: 16),
                  label: const Text('Upload for Night Viewing'),
                  onPressed: () async {
                    await WeddingVaultService.instance.syncPhotosToR2(w.id);
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                            'Uploading small photo previews so customers can choose photos even at night.'),
                      ),
                    );
                  },
                ),
              ElevatedButton.icon(
                icon: const Icon(Icons.download_done_rounded, size: 16),
                label: Text('Save Chosen Photos (${selectedPhotos.length})'),
                onPressed: selectedPhotos.isEmpty ? null : _exportSelected,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (selectedPhotos.isEmpty)
            const Text(
              'No photos chosen yet. Send the link & PIN above on WhatsApp so the family can tap ♥ on photos they want in their album.',
              style: TextStyle(color: AppColors.textMuted),
            )
          else
            ...selectedPhotos.take(40).map((p) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.favorite_rounded,
                      color: AppColors.gold, size: 18),
                  title: Text('${p.folderName} / ${p.fileName}',
                      style: const TextStyle(color: AppColors.textPrimary)),
                  subtitle: p.comment.isNotEmpty
                      ? Text('Customer Note: ${p.comment}',
                          style: const TextStyle(color: AppColors.info))
                      : null,
                )),
        ],
      ),
    );
  }
}
