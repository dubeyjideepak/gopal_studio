import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_theme.dart';
import '../../../services/app_activation_service.dart';
import '../../../services/local_db_service.dart';
import '../../../services/wedding_vault_service.dart';
import '../../../shared/models/customer_model.dart';
import '../../../shared/models/wedding_vault_models.dart';
import '../../../shared/widgets/search_input_bar.dart';

class WeddingVaultScreen extends ConsumerStatefulWidget {
  const WeddingVaultScreen({super.key});

  @override
  ConsumerState<WeddingVaultScreen> createState() => _WeddingVaultScreenState();
}

class _WeddingVaultScreenState extends ConsumerState<WeddingVaultScreen> {
  VaultHealth _health = const VaultHealth();
  VaultConfigModel _config = const VaultConfigModel();
  List<VaultWeddingModel> _weddings = const [];
  List<Customer> _customers = const [];
  bool _loading = true;
  bool _startingAgent = false;
  String? _error;
  final _searchCtrl = TextEditingController();
  String _query = '';
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _initVault();
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted) _refreshData(silent: true);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _initVault() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await WeddingVaultService.instance.ensureAgentRunning();
    await WeddingVaultService.instance.startFirestoreSyncListener();
    await _refreshData();
  }

  Future<void> _refreshData({bool silent = false}) async {
    try {
      final svc = WeddingVaultService.instance;
      final health = await svc.getHealth();
      final customers = await LocalDbService.instance.getAllCustomers();
      VaultConfigModel cfg = _config;
      List<VaultWeddingModel> weddings = _weddings;

      if (health.ok) {
        cfg = await svc.getConfig();
        weddings = await svc.listWeddings();
      }
      if (!mounted) return;
      setState(() {
        _health = health;
        _config = cfg;
        _weddings = weddings;
        _customers = customers;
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

  Future<void> _startAgentManually() async {
    setState(() => _startingAgent = true);
    final ok = await WeddingVaultService.instance.ensureAgentRunning();
    if (!mounted) return;
    setState(() => _startingAgent = false);
    await _refreshData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'StudioBill Media Server is now running!'
              : 'Could not start Media Agent automatically. Check Windows permissions or agent binary.',
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
      ),
    );
  }

  Future<void> _registerStartupTask() async {
    final msg = await WeddingVaultService.instance.installAlwaysOnWindowsTask();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  Future<void> _showCreateWeddingDialog() async {
    if (!_health.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Start the local Media Server first.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final coupleCtrl = TextEditingController();
    final dateCtrl = TextEditingController();
    final slugCtrl = TextEditingController();
    final pinCtrl = TextEditingController(text: '2580');
    final quotaCtrl = TextEditingController(text: '250');
    final expiryCtrl = TextEditingController(text: '90');
    Customer? selectedCustomer;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text(
            'New Wedding Vault',
            style: TextStyle(color: AppColors.gold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_customers.isNotEmpty)
                  DropdownButtonFormField<Customer>(
                    value: selectedCustomer,
                    dropdownColor: AppColors.cardColor,
                    decoration: const InputDecoration(
                      labelText: 'Link Existing Client (Optional)',
                    ),
                    items: _customers
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text('${c.name} (${c.mobile})'),
                            ))
                        .toList(),
                    onChanged: (c) {
                      setDlg(() {
                        selectedCustomer = c;
                        if (c != null && coupleCtrl.text.trim().isEmpty) {
                          coupleCtrl.text = c.name;
                        }
                      });
                    },
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: coupleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Couple / Event Title *',
                    hintText: 'e.g. Rohit & Priya Wedding',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dateCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Wedding Date',
                    hintText: 'e.g. 14 Dec 2026',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: slugCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Custom URL Code / Slug (Optional)',
                    hintText: 'e.g. rohit-priya',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: pinCtrl,
                        decoration: const InputDecoration(labelText: 'Secret PIN *'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: quotaCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Album Photo Quota'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: expiryCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Auto-Expiry (Days, 0 = Never)',
                  ),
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
                if (coupleCtrl.text.trim().isEmpty) return;
                await WeddingVaultService.instance.createWedding(
                  coupleTitle: coupleCtrl.text.trim(),
                  eventDate: dateCtrl.text.trim(),
                  slug: slugCtrl.text.trim().isEmpty ? null : slugCtrl.text.trim(),
                  customerId: selectedCustomer?.id,
                  customerName: selectedCustomer?.name ?? '',
                  customerMobile: selectedCustomer?.mobile ?? '',
                  pin: pinCtrl.text.trim().isEmpty ? '2580' : pinCtrl.text.trim(),
                  albumQuota: int.tryParse(quotaCtrl.text.trim()) ?? 250,
                  expiryDays: int.tryParse(expiryCtrl.text.trim()),
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Create Vault'),
            ),
          ],
        ),
      ),
    );

    if (created == true) {
      await _refreshData();
    }
  }

  Future<void> _showServerConfigDialog() async {
    final studioCtrl = TextEditingController(text: _config.studioName);
    final phoneCtrl = TextEditingController(text: _config.studioPhone);
    final domainCtrl = TextEditingController(text: _config.domainName);
    final publicUrlCtrl = TextEditingController(text: _config.publicBaseUrl);
    final rootDirCtrl = TextEditingController(text: _config.vaultRootDir);
    final ffmpegCtrl = TextEditingController(text: _config.ffmpegPath);
    final maxStreamsCtrl =
        TextEditingController(text: _config.maxConcurrentStreams.toString());

    var r2Enabled = _config.r2.enabled;
    final r2AccCtrl = TextEditingController(text: _config.r2.accountId);
    final r2BucketCtrl = TextEditingController(text: _config.r2.bucket);
    final r2KeyCtrl = TextEditingController(text: _config.r2.accessKeyId);
    final r2SecretCtrl = TextEditingController();
    final r2CdnCtrl = TextEditingController(text: _config.r2.publicBaseUrl);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text(
            'Media Server, Static IP & R2 Config',
            style: TextStyle(color: AppColors.gold),
          ),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. Studio Branding & Domain (Static IP)',
                    style: TextStyle(
                        color: AppColors.gold, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: studioCtrl,
                    decoration: const InputDecoration(labelText: 'Studio Brand Name'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(labelText: 'Studio WhatsApp / Phone'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: domainCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Custom Domain (for Caddy SSL)',
                      hintText: 'e.g. vault.gopalstudio.in',
                    ),
                    onChanged: (v) {
                      final trimmed = v.trim();
                      if (trimmed.isNotEmpty) {
                        publicUrlCtrl.text = 'https://$trimmed';
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: publicUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Public Share Base URL',
                      hintText: 'https://vault.gopalstudio.in',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: rootDirCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Vault Storage Directory (HDD/SSD)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ffmpegCtrl,
                          decoration: const InputDecoration(labelText: 'FFmpeg Path'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: maxStreamsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Max Concurrent Streams'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: r2Enabled,
                    activeColor: AppColors.gold,
                    title: const Text(
                      '2. Cloudflare R2 (24x7 Photo Previews)',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                    subtitle: const Text(
                      'Sync lightweight thumbnails so customers select photos even when PC is off.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                    onChanged: (v) => setDlg(() => r2Enabled = v),
                  ),
                  if (r2Enabled) ...[
                    TextField(
                      controller: r2AccCtrl,
                      decoration: const InputDecoration(labelText: 'R2 Account ID'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: r2BucketCtrl,
                      decoration: const InputDecoration(labelText: 'R2 Bucket Name'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: r2KeyCtrl,
                      decoration: const InputDecoration(labelText: 'R2 Access Key ID'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: r2SecretCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: _config.r2.hasSecretKey
                            ? 'R2 Secret Key (leave blank to keep existing)'
                            : 'R2 Secret Access Key',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: r2CdnCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Public R2 CDN Base URL',
                        hintText: 'https://cdn.gopalstudio.in',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                final res = await WeddingVaultService.instance.writeCaddyfile();
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text('Caddyfile written to ${res['path']}'),
                    backgroundColor: AppColors.info,
                  ),
                );
              },
              child: const Text('Generate Caddyfile'),
            ),
            ElevatedButton(
              onPressed: () async {
                await WeddingVaultService.instance.updateConfig({
                  'studioName': studioCtrl.text.trim(),
                  'studioPhone': phoneCtrl.text.trim(),
                  'domainName': domainCtrl.text.trim(),
                  'publicBaseUrl': publicUrlCtrl.text.trim(),
                  'vaultRootDir': rootDirCtrl.text.trim(),
                  'ffmpegPath': ffmpegCtrl.text.trim(),
                  'maxConcurrentStreams':
                      int.tryParse(maxStreamsCtrl.text.trim()) ?? 12,
                  'r2': {
                    'enabled': r2Enabled,
                    'accountId': r2AccCtrl.text.trim(),
                    'bucket': r2BucketCtrl.text.trim(),
                    'accessKeyId': r2KeyCtrl.text.trim(),
                    if (r2SecretCtrl.text.trim().isNotEmpty)
                      'secretAccessKey': r2SecretCtrl.text.trim(),
                    'publicBaseUrl': r2CdnCtrl.text.trim(),
                  },
                });
                await WeddingVaultService.instance.writeCaddyfile();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Save Settings'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) await _refreshData();
  }

  @override
  Widget build(BuildContext context) {
    final activationInfo = ref.watch(activationStateProvider).valueOrNull;
    // Defaults to true (unlocked); locks ONLY when toggled true in Firestore!
    final isVaultUnlocked = activationInfo?.isVaultUnlocked ?? true;

    if (!isVaultUnlocked) {
      return _buildVaultPaymentLockView(activationInfo!);
    }

    final filteredWeddings = _query.trim().isEmpty
        ? _weddings
        : _weddings.where((w) {
            final q = _query.trim().toLowerCase();
            return w.coupleTitle.toLowerCase().contains(q) ||
                w.slug.toLowerCase().contains(q) ||
                w.customerName.toLowerCase().contains(q) ||
                w.customerMobile.contains(q);
          }).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Wedding Vault & Media Server'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded, color: AppColors.gold),
            tooltip: 'Server, Static IP & Cloudflare R2 Settings',
            onPressed: _health.ok ? _showServerConfigDialog : null,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.gold),
            onPressed: _initVault,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateWeddingDialog,
        backgroundColor: AppColors.gold,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_photo_alternate_rounded),
        label: const Text('New Wedding'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
          : RefreshIndicator(
              onRefresh: _refreshData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildServerStatusCard(),
                  const SizedBox(height: 14),
                  SearchInputBar(
                    controller: _searchCtrl,
                    hintText: 'Search weddings by couple, slug, or mobile...',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 14),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!,
                          style: const TextStyle(color: AppColors.error)),
                    ),
                  if (filteredWeddings.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: AppColors.cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border, width: 0.5),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.video_library_outlined,
                              size: 48, color: AppColors.gold),
                          const SizedBox(height: 10),
                          const Text(
                            'No Wedding Vaults Created Yet',
                            style: TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Create a wedding project to host dual-quality videos (Original + Slim HD) and let couples select album photos online.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: _showCreateWeddingDialog,
                            icon: const Icon(Icons.add),
                            label: const Text('Create First Wedding Vault'),
                          ),
                        ],
                      ),
                    )
                  else
                    ...filteredWeddings.map(_buildWeddingCard),
                  const SizedBox(height: 90),
                ],
              ),
            ),
    );
  }

  Widget _buildServerStatusCard() {
    final online = _health.ok;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: online
              ? AppColors.success.withValues(alpha: 0.45)
              : AppColors.error.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                color: online ? AppColors.success : AppColors.error,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      online
                          ? 'Media Agent Online (Admin :${_health.adminPort} • Public :${_health.publicPort})'
                          : 'Media Agent Offline',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      online
                          ? 'Portal: ${_config.publicBaseUrl} • Active Streams: ${_health.activeVideoStreams}/${_health.maxConcurrentStreams}'
                          : 'Click Start Media Server to host wedding photos & films from this PC.',
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (!online)
                ElevatedButton(
                  onPressed: _startingAgent ? null : _startAgentManually,
                  child: Text(_startingAgent ? 'Starting...' : 'Start Server'),
                )
              else
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded,
                      color: AppColors.gold),
                  tooltip: 'Open Local Customer Portal',
                  onPressed: () {
                    final uri = Uri.parse('http://127.0.0.1:${_health.publicPort}/');
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
            ],
          ),
          if (online) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _BadgeChip(
                  label: _health.ffmpegAvailable
                      ? 'FFmpeg Ready'
                      : 'FFmpeg Missing (Install for Slim Video)',
                  color: _health.ffmpegAvailable
                      ? AppColors.success
                      : AppColors.warning,
                ),
                _BadgeChip(
                  label: _health.r2Configured
                      ? 'R2 24x7 Sync Ready'
                      : 'R2 Not Set (PC Preview Mode)',
                  color: _health.r2Configured ? AppColors.info : AppColors.textMuted,
                ),
                if (Platform.isWindows)
                  ActionChip(
                    avatar: const Icon(Icons.bolt_rounded,
                        size: 16, color: AppColors.gold),
                    label: const Text('Enable Always-On Startup'),
                    onPressed: _registerStartupTask,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWeddingCard(VaultWeddingModel w) {
    return Card(
      color: AppColors.cardColor,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border, width: 0.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push('/vault/${w.id}').then((_) => _refreshData()),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          w.coupleTitle,
                          style: const TextStyle(
                            color: AppColors.gold,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Code: ${w.slug} • PIN: ${w.accessPinPlain}${w.customerMobile.isNotEmpty ? ' • ${w.customerMobile}' : ''}',
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.share_rounded, color: AppColors.whatsapp),
                    tooltip: 'Share Link & PIN on WhatsApp',
                    onPressed: () =>
                        WeddingVaultService.instance.shareWeddingInviteViaWhatsApp(w),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _BadgeChip(
                    label:
                        'Photos: ${w.selectedCount}/${w.albumQuota} Selected (${w.photoCount} total)',
                    color: AppColors.gold,
                  ),
                  _BadgeChip(
                    label: '${w.videoCount} Videos',
                    color: AppColors.info,
                  ),
                  _BadgeChip(
                    label: w.originalDownloadLocked
                        ? 'Original Locked (Firestore)'
                        : 'Original Unlocked',
                    color: w.originalDownloadLocked
                        ? AppColors.warning
                        : AppColors.success,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVaultPaymentLockView(ActivationInfo info) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Wedding Vault Locked')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_rounded, color: AppColors.gold, size: 56),
                  const SizedBox(height: 14),
                  const Text(
                    'Wedding Vault & Media Server Locked',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.gold,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    info.effectiveVaultLockMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    'Client ID: ${info.clientId}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => ref
                              .read(activationStateProvider.notifier)
                              .checkActivation(forceOnlineCheck: true),
                          child: const Text('Verify Status'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          label: const Text('Unlock via WhatsApp'),
                          onPressed: () {
                            final msg = Uri.encodeComponent(
                              'Hello, please unlock Wedding Vault add-on for Client ID: ${info.clientId}',
                            );
                            launchUrl(
                              Uri.parse('https://wa.me/917458829500?text=$msg'),
                              mode: LaunchMode.externalApplication,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  final String label;
  final Color color;
  const _BadgeChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
