import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/theme/app_theme.dart';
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
      final jobs = await svc.listJobs();
      if (!mounted) return;
      setState(() {
        _wedding = w;
        _jobs = jobs.where((j) => j.weddingId == widget.weddingId).toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = '$e';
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
          'Import Wedding Photos',
          style: TextStyle(color: AppColors.gold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: dirCtrl,
              decoration: const InputDecoration(
                labelText: 'Photos Folder Path *',
                hintText: r'e.g. D:\Weddings\Rohit_Priya\Photos',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: folderCtrl,
              decoration: const InputDecoration(
                labelText: 'Default Folder / Event Label (Optional)',
                hintText: 'Subfolders like Haldi, Sangeet auto-detected',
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
            child: const Text('Generate Previews'),
          ),
        ],
      ),
    );

    if (submitted == true) await _load();
  }

  Future<void> _showAttachVideoDialog() async {
    final titleCtrl = TextEditingController(text: 'Full Wedding Film');
    final catCtrl = TextEditingController(text: 'Wedding Film');
    final origCtrl = TextEditingController();
    final slimCtrl = TextEditingController();
    var autoSlim = true;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text(
            'Attach Dual-Quality Video',
            style: TextStyle(color: AppColors.gold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Video Title *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: catCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Category (Highlights / Full Film / Teaser)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: origCtrl,
                  decoration: const InputDecoration(
                    labelText: '1. Original Mixed Video File Path *',
                    hintText: r'e.g. D:\Weddings\Rohit_Priya\Master_4K.mp4',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: slimCtrl,
                  decoration: const InputDecoration(
                    labelText: '2. Pre-Made Slim HD Video Path (Optional)',
                    hintText: 'Leave empty to auto-create slim HD MP4',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: autoSlim,
                  activeColor: AppColors.gold,
                  title: const Text('Auto-create Slim HD MP4 via FFmpeg'),
                  subtitle: const Text(
                    'Creates fast-start streamable HD version alongside untouched Original.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                  onChanged: (v) => setDlg(() => autoSlim = v),
                ),
              ],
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
                  autoGenerateSlim: autoSlim,
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Attach Video'),
            ),
          ],
        ),
      ),
    );

    if (submitted == true) await _load();
  }

  Future<void> _exportSelected() async {
    final res = await WeddingVaultService.instance
        .exportSelectedOriginals(widget.weddingId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Exported ${res['copied']} original selected photos to ${res['exportDir']}',
        ),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _toggleOriginalLock(bool lock) async {
    await WeddingVaultService.instance.updateWedding(widget.weddingId, {
      'originalDownloadLocked': lock,
    });
    await _load();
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
                    if (_jobs.any((j) => j.status == 'running' || j.status == 'queued'))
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
                      'Code: ${w.slug}  •  PIN: ${w.accessPinPlain}',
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
                  label: const Text('Copy Invite Link'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: w.shareUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Invite URL copied!')),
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
                  label: const Text('Send WhatsApp'),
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
              'Lock Original Video Download',
              style: TextStyle(color: AppColors.textPrimary),
            ),
            subtitle: const Text(
              'Unlocked by default. You can also toggle original_download_locked from Firestore.',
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
                      Text('${j.type.toUpperCase()}: ${j.message}',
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
                'Wedding Films (Dual Files)',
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
              'No videos attached yet. Add Original Mixed Video to auto-generate a Slim HD MP4 for fast streaming & compact mobile download.',
              style: TextStyle(color: AppColors.textMuted),
            )
          else
            ...w.videos.map((v) => Container(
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
                          Text(v.transcodeStatus.toUpperCase(),
                              style: TextStyle(
                                color: v.transcodeStatus == 'ready' ||
                                        v.transcodeStatus == 'notNeeded'
                                    ? AppColors.success
                                    : v.transcodeStatus == 'failed'
                                        ? AppColors.error
                                        : AppColors.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              )),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Original Mixed: ${formatVaultBytes(v.originalSizeBytes)} • Slim HD: ${formatVaultBytes(v.slimSizeBytes)}',
                        style: const TextStyle(
                            color: AppColors.textMuted, fontSize: 12),
                      ),
                      if (v.transcodeError != null &&
                          v.transcodeError!.isNotEmpty)
                        Text(v.transcodeError!,
                            style: const TextStyle(
                                color: AppColors.error, fontSize: 11)),
                    ],
                  ),
                )),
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
                'Photos (${w.selectedCount}/${w.albumQuota} Selected)',
                style: const TextStyle(
                  color: AppColors.gold,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              ElevatedButton.icon(
                onPressed: _showImportPhotosDialog,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Import Folder'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.cloud_upload_rounded, size: 16),
                label: const Text('Sync Previews to R2'),
                onPressed: () async {
                  await WeddingVaultService.instance.syncPhotosToR2(w.id);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Queued Cloudflare R2 preview sync.')),
                  );
                },
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.download_done_rounded, size: 16),
                label: Text('Export Selected (${selectedPhotos.length})'),
                onPressed: selectedPhotos.isEmpty ? null : _exportSelected,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (selectedPhotos.isEmpty)
            const Text(
              'No customer selections yet. Share the link & PIN above so couples can select album photos from phone/browser.',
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
                      ? Text('Note: ${p.comment}',
                          style: const TextStyle(color: AppColors.info))
                      : null,
                )),
        ],
      ),
    );
  }
}
