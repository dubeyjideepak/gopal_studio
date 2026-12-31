import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/native_file_picker.dart';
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
    } catch (_) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = 'Could not load wedding list. Please try again.';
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
              ? 'Wedding sharing is now turned ON!'
              : 'Could not start sharing on this PC. Please check permissions and try again.',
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
          content: Text('Please tap Turn On first before adding a wedding.'),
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
            'Add New Wedding',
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
                      labelText: 'Select Client (Optional)',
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
                    labelText: 'Couple / Wedding Name *',
                    hintText: 'e.g. Rohit & Priya',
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
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: pinCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Customer PIN *'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: quotaCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Max Photos to Pick'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: slugCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Short Link Name (Optional)',
                    hintText: 'e.g. rohit-priya (auto if left blank)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: expiryCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Keep Link Active For (Days, 0 = Always)',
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
                  slug: slugCtrl.text.trim().isEmpty
                      ? null
                      : slugCtrl.text.trim(),
                  customerId: selectedCustomer?.id,
                  customerName: selectedCustomer?.name ?? '',
                  customerMobile: selectedCustomer?.mobile ?? '',
                  pin: pinCtrl.text.trim().isEmpty
                      ? '2580'
                      : pinCtrl.text.trim(),
                  albumQuota: int.tryParse(quotaCtrl.text.trim()) ?? 250,
                  expiryDays: int.tryParse(expiryCtrl.text.trim()),
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Create Wedding'),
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
            'Studio Sharing Settings',
            style: TextStyle(color: AppColors.gold),
          ),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: studioCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Your Studio Name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Studio WhatsApp / Phone Number'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: domainCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Your Studio Website Name (Optional)',
                      hintText: 'e.g. gallery.gopalstudio.in',
                    ),
                    onChanged: (v) {
                      final trimmed = v.trim();
                      if (trimmed.isNotEmpty) {
                        publicUrlCtrl.text = 'https://$trimmed';
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: rootDirCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Folder to Store Wedding Files',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text('Browse'),
                        onPressed: () async {
                          final picked = await NativeFilePicker.pickFolder(
                            title: 'Choose Folder for Wedding Files',
                          );
                          if (picked != null) {
                            rootDirCtrl.text = picked;
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    iconColor: AppColors.gold,
                    collapsedIconColor: AppColors.textMuted,
                    title: const Text(
                      'Advanced Options (Optional)',
                      style: TextStyle(
                        color: AppColors.gold,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    children: [
                      const SizedBox(height: 6),
                      TextField(
                        controller: publicUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Full Customer Web Link',
                          hintText: 'https://gallery.gopalstudio.in',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: maxStreamsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Max People Watching Together'),
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: r2Enabled,
                        activeColor: AppColors.gold,
                        title: const Text(
                          'Keep Photos Open When PC Is Off',
                          style: TextStyle(color: AppColors.textPrimary),
                        ),
                        subtitle: const Text(
                          'Optional: upload small photo previews to cloud storage so families can choose photos late at night.',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 12),
                        ),
                        onChanged: (v) => setDlg(() => r2Enabled = v),
                      ),
                      if (r2Enabled) ...[
                        TextField(
                          controller: r2AccCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Cloud Account ID'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: r2BucketCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Storage Space Name'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: r2KeyCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Access Key'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: r2SecretCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: _config.r2.hasSecretKey
                                ? 'Secret Key (saved — leave blank to keep)'
                                : 'Secret Key',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: r2CdnCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Cloud Photo Web Address',
                            hintText: 'https://photos.gopalstudio.in',
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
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
                await WeddingVaultService.instance.updateConfig({
                  'studioName': studioCtrl.text.trim(),
                  'studioPhone': phoneCtrl.text.trim(),
                  'domainName': domainCtrl.text.trim(),
                  'publicBaseUrl': publicUrlCtrl.text.trim(),
                  'vaultRootDir': rootDirCtrl.text.trim(),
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
              child: const Text('Save'),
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
    // Defaults to true (unlocked); locks ONLY when toggled remotely from Firebase!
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
        title: const Text('Wedding Photo & Video Sharing'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded, color: AppColors.gold),
            tooltip: 'Studio Sharing Settings',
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
        label: const Text('Add Wedding'),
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
                    hintText: 'Search by couple name or mobile number...',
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
                          const Icon(Icons.photo_library_outlined,
                              size: 48, color: AppColors.gold),
                          const SizedBox(height: 10),
                          const Text(
                            'No Weddings Added Yet',
                            style: TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Add a wedding so your customer can pick album photos on their phone and watch or download wedding videos without a pendrive.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: _showCreateWeddingDialog,
                            icon: const Icon(Icons.add),
                            label: const Text('Add First Wedding'),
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
                online
                    ? Icons.check_circle_rounded
                    : Icons.power_settings_new_rounded,
                color: online ? AppColors.success : AppColors.warning,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      online
                          ? 'Sharing Service is Ready'
                          : 'Sharing Service is Stopped',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      online
                          ? 'Share Link: ${_config.publicBaseUrl} • Watching Now: ${_health.activeVideoStreams}'
                          : 'Tap Turn On so customers can open their wedding photos & videos.',
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (!online)
                ElevatedButton(
                  onPressed: _startingAgent ? null : _startAgentManually,
                  child: Text(_startingAgent ? 'Starting...' : 'Turn On'),
                )
              else
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded,
                      color: AppColors.gold),
                  tooltip: 'Preview Customer Page',
                  onPressed: () {
                    final uri =
                        Uri.parse('http://127.0.0.1:${_health.publicPort}/');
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
                  label: '${_weddings.length} Weddings Ready',
                  color: AppColors.success,
                ),
                _BadgeChip(
                  label: _health.r2Configured
                      ? '24×7 Night Photo Selection: On'
                      : 'Works While PC Is On',
                  color: _health.r2Configured
                      ? AppColors.info
                      : AppColors.textMuted,
                ),
                if (Platform.isWindows)
                  ActionChip(
                    avatar: const Icon(Icons.bolt_rounded,
                        size: 16, color: AppColors.gold),
                    label: const Text('Start Automatically with Windows'),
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
                          'Wedding Code: ${w.slug} • PIN: ${w.accessPinPlain}${w.customerMobile.isNotEmpty ? ' • ${w.customerMobile}' : ''}',
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.share_rounded, color: AppColors.whatsapp),
                    tooltip: 'Send Link & PIN on WhatsApp',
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
                        'Chosen: ${w.selectedCount} of ${w.albumQuota} (${w.photoCount} photos)',
                    color: AppColors.gold,
                  ),
                  _BadgeChip(
                    label: '${w.videoCount} Videos',
                    color: AppColors.info,
                  ),
                  _BadgeChip(
                    label: w.originalDownloadLocked
                        ? 'Full Video Download Locked'
                        : 'Downloads Open',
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
      appBar: AppBar(title: const Text('Feature Locked')),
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
                    'Wedding Sharing Locked',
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
                    'Account Code: ${info.clientId}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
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
                          child: const Text('Check Again'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          label: const Text('Unlock on WhatsApp'),
                          onPressed: () {
                            final msg = Uri.encodeComponent(
                              'Hello, please unlock Wedding Photo & Video Sharing for Account Code: ${info.clientId}',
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
