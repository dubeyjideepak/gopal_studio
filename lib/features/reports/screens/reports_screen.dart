import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers/db_refresh_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/search_helper.dart';
import '../../../shared/models/bill_model.dart';
import '../../../shared/widgets/search_input_bar.dart';
import '../../../services/local_db_service.dart';
import '../../billing/widgets/bill_list_tile.dart';
import '../../customers/screens/customers_screen.dart' show customersProvider;

final allBillsProvider = FutureProvider<List<Bill>>((ref) {
  return watchDbTable(ref, DbTable.bills, LocalDbService.instance.getAllBills);
});

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  int _activeTabIndex = 0;
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _tabCtrl.addListener(() {
      if (_tabCtrl.index != _activeTabIndex && mounted) {
        setState(() => _activeTabIndex = _tabCtrl.index);
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final billsAsync = ref.watch(allBillsProvider);
    final customers = ref.watch(customersProvider).valueOrNull ?? const [];
    final mobileByCustomerId = {
      for (final c in customers) c.id: c.mobile,
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Reports & Statements'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.gold),
            tooltip: 'Refresh Reports',
            onPressed: () {
              ref.invalidate(customersProvider);
              ref.invalidate(allBillsProvider);
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: AppColors.gold,
          labelColor: AppColors.gold,
          unselectedLabelColor: AppColors.textMuted,
          tabs: const [
            Tab(text: 'All Bills'),
            Tab(text: 'Dues & Pending'),
            Tab(text: 'Financial Summary'),
          ],
        ),
      ),
      body: billsAsync.when(
        data: (bills) {
          Future<void> onRefresh() => Future.wait([
                ref.refresh(customersProvider.future),
                ref.refresh(allBillsProvider.future),
              ]);
          final filteredBills = _searchQuery.trim().isEmpty
              ? bills
              : bills
                  .where((b) => matchesBillSearchQuery(
                        _searchQuery,
                        b,
                        mobileByCustomerId: mobileByCustomerId,
                      ))
                  .toList();

          return Column(
            children: [
              if (_activeTabIndex != 2)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: SearchInputBar(
                    controller: _searchCtrl,
                    hintText: 'Search by mobile, client name, or bill #...',
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  controller: _tabCtrl,
                  children: [
                    _AllBillsTab(
                      bills: filteredBills,
                      isSearching: _searchQuery.trim().isNotEmpty,
                      mobileByCustomerId: mobileByCustomerId,
                      onRefresh: onRefresh,
                    ),
                    _OutstandingTab(
                      bills: filteredBills,
                      isSearching: _searchQuery.trim().isNotEmpty,
                      mobileByCustomerId: mobileByCustomerId,
                      onRefresh: onRefresh,
                    ),
                    _SummaryTab(bills: bills, onRefresh: onRefresh),
                  ],
                ),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _BillsListView extends StatelessWidget {
  final List<Bill> bills;
  final Map<String, String?> mobileByCustomerId;
  final Future<void> Function() onRefresh;
  final EdgeInsetsGeometry padding;

  const _BillsListView({
    required this.bills,
    required this.mobileByCustomerId,
    required this.onRefresh,
    required this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.gold,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        itemCount: bills.length,
        itemBuilder: (ctx, i) {
          final bill = bills[i];
          return Padding(
            key: ValueKey(bill.id),
            padding: const EdgeInsets.only(bottom: 10),
            child: BillListTile(
              bill: bill,
              mobileFallback: mobileByCustomerId[bill.customerId],
              onTap: () => context.push('/bill/${bill.id}'),
            ).animate().fadeIn(delay: Duration(milliseconds: i * 30)),
          );
        },
      ),
    );
  }
}

class _AllBillsTab extends StatelessWidget {
  final List<Bill> bills;
  final bool isSearching;
  final Map<String, String?> mobileByCustomerId;
  final Future<void> Function() onRefresh;
  const _AllBillsTab({
    required this.bills,
    required this.isSearching,
    required this.mobileByCustomerId,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    if (bills.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        color: AppColors.gold,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 140),
            Center(
              child: Text(
                isSearching
                    ? 'No matching bills found'
                    : 'No bills created yet',
                style: const TextStyle(color: AppColors.textMuted),
              ),
            ),
          ],
        ),
      );
    }
    return _BillsListView(
      bills: bills,
      mobileByCustomerId: mobileByCustomerId,
      onRefresh: onRefresh,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
    );
  }
}

class _OutstandingTab extends StatelessWidget {
  final List<Bill> bills;
  final bool isSearching;
  final Map<String, String?> mobileByCustomerId;
  final Future<void> Function() onRefresh;
  const _OutstandingTab({
    required this.bills,
    required this.isSearching,
    required this.mobileByCustomerId,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final pending = bills
        .where((b) =>
            (b.status == BillStatus.pending || b.status == BillStatus.partial) &&
            !b.isFullyPaid)
        .toList();

    if (pending.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        color: AppColors.gold,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 140),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isSearching
                        ? Icons.search_off_rounded
                        : Icons.check_circle_rounded,
                    color: isSearching ? AppColors.textMuted : AppColors.success,
                    size: 64,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isSearching
                        ? 'No matching pending dues found.'
                        : 'All cleared! No outstanding dues.',
                    style: TextStyle(
                      color:
                          isSearching ? AppColors.textMuted : AppColors.success,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final totalDue = pending.fold<double>(0, (s, b) => s + b.remainingBalance);

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.warning.withOpacity(0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.warning.withOpacity(0.3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total Outstanding Dues', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                  Text('₹${totalDue.toStringAsFixed(0)}', style: const TextStyle(color: AppColors.warning, fontSize: 24, fontWeight: FontWeight.bold)),
                ],
              ),
              Text('${pending.length} unpaid / partial bills', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
            ],
          ),
        ),
        Expanded(
          child: _BillsListView(
            bills: pending,
            mobileByCustomerId: mobileByCustomerId,
            onRefresh: onRefresh,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          ),
        ),
      ],
    );
  }
}

class _SummaryTab extends StatelessWidget {
  final List<Bill> bills;
  final Future<void> Function() onRefresh;
  const _SummaryTab({required this.bills, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final activeBills = bills.where((b) => b.status != BillStatus.cancelled).toList();
    final total = activeBills.fold<double>(0, (s, b) => s + b.totalAmount);
    final collected = activeBills.fold<double>(0, (s, b) => s + b.paidAmount);
    final outstanding = activeBills.fold<double>(0, (s, b) => s + b.remainingBalance);
    final paidBills = activeBills.where((b) => b.status == BillStatus.paid || b.isFullyPaid).length;
    final partialBills = activeBills.where((b) => b.status == BillStatus.partial && !b.isFullyPaid).length;
    final pendingBills = activeBills.where((b) => b.status == BillStatus.pending && !b.isFullyPaid).length;

    final todayRevenue = Bill.collectionOnDate(activeBills, DateTime.now());

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.gold,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _StatCard(label: "Today's Collection", value: '₹${todayRevenue.toStringAsFixed(0)}', icon: Icons.today_rounded, color: AppColors.success).animate().fadeIn(),
          const SizedBox(height: 12),
          _StatCard(label: 'Total Invoiced Amount', value: '₹${total.toStringAsFixed(0)}', icon: Icons.trending_up_rounded, color: AppColors.gold).animate().fadeIn(delay: 60.ms),
          const SizedBox(height: 12),
          _StatCard(label: 'Total Settled / Collected', value: '₹${collected.toStringAsFixed(0)}', icon: Icons.account_balance_wallet_rounded, color: AppColors.info).animate().fadeIn(delay: 120.ms),
          const SizedBox(height: 12),
          _StatCard(label: 'Total Pending Dues', value: '₹${outstanding.toStringAsFixed(0)}', icon: Icons.pending_actions_rounded, color: AppColors.warning).animate().fadeIn(delay: 180.ms),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: _MiniStat('Fully Paid', paidBills.toString(), AppColors.success).animate().fadeIn(delay: 220.ms)),
              const SizedBox(width: 8),
              Expanded(child: _MiniStat('Partial', partialBills.toString(), AppColors.warning).animate().fadeIn(delay: 260.ms)),
              const SizedBox(width: 8),
              Expanded(child: _MiniStat('Unpaid Due', pendingBills.toString(), AppColors.error).animate().fadeIn(delay: 300.ms)),
            ],
          ),
          const SizedBox(height: 80),
        ],
      ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const _StatCard({required this.label, required this.value, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.3), width: 0.8),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
              Text(value, style: TextStyle(color: color, fontSize: 24, fontWeight: FontWeight.bold)),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniStat(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3), width: 0.8),
      ),
      child: Column(
        children: [
          Text(value, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
