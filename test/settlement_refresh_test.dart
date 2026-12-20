import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gopal_studio_pro/core/shell/main_shell.dart';
import 'package:gopal_studio_pro/features/billing/screens/bill_detail_screen.dart';
import 'package:gopal_studio_pro/features/customers/screens/customer_detail_screen.dart';
import 'package:gopal_studio_pro/features/customers/screens/customers_screen.dart';
import 'package:gopal_studio_pro/features/dashboard/screens/dashboard_screen.dart';
import 'package:gopal_studio_pro/features/reports/screens/reports_screen.dart';
import 'package:gopal_studio_pro/features/settlements/screens/settlement_screen.dart';
import 'package:gopal_studio_pro/services/local_db_service.dart';
import 'package:gopal_studio_pro/shared/models/bill_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDbService.instance.init();
    for (final b in await LocalDbService.instance.getAllBills()) {
      await LocalDbService.instance.deleteBill(b.id, syncToCloud: false);
    }
    for (final c in await LocalDbService.instance.getAllCustomers()) {
      await LocalDbService.instance.deleteCustomer(c.id, syncToCloud: false);
    }
  });

  GoRouter buildTestRouter() {
    return GoRouter(
      initialLocation: '/reports',
      routes: [
        GoRoute(
          path: '/reports',
          builder: (_, __) => const ReportsScreen(),
        ),
        GoRoute(
          path: '/bill/:id',
          builder: (_, state) =>
              BillDetailScreen(billId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/bill/:id/settle',
          builder: (_, state) =>
              SettlementScreen(billId: state.pathParameters['id']!),
        ),
      ],
    );
  }

  Future<Bill> seedPendingBill({
    double total = 1000,
    double advance = 200,
    String? mobile,
  }) async {
    final customer = await LocalDbService.instance.createCustomer(
      name: 'Ramesh Verma',
      mobile: mobile,
    );
    final now = DateTime.now();
    final bill = Bill(
      id: 'bill-1',
      billNumber: 101,
      customerId: customer.id,
      customerName: customer.name,
      customerMobile: customer.mobile,
      createdAt: now,
      items: [
        BillItem(
          id: 'item-1',
          particulars: 'Wedding Album',
          quantity: 1,
          rate: total,
          amount: total,
        ),
      ],
      totalAmount: total,
      advanceAmount: advance,
      balanceAmount: total - advance,
      paidAmount: advance,
      status: advance > 0 ? BillStatus.partial : BillStatus.pending,
      paymentHistory: advance > 0
          ? [
              PaymentEntry(
                id: 'pay-init',
                amount: advance,
                type: PaymentType.cash,
                date: now,
                note: 'Advance payment',
              ),
            ]
          : const [],
    );
    await LocalDbService.instance.saveBill(bill, syncToCloud: false);
    await LocalDbService.instance.recalculateCustomerBalance(customer.id);
    return bill;
  }

  test(
    'Customer.netBalance reflects true remaining due when bill has advance & settlement',
    () async {
      final bill = await seedPendingBill(total: 1000, advance: 600);
      final afterAdvance =
          await LocalDbService.instance.getCustomerById(bill.customerId);
      expect(afterAdvance!.totalDue, 400);
      expect(afterAdvance.totalAdvance, 600);
      expect(afterAdvance.netBalance, 400);
      expect(afterAdvance.hasOutstanding, isTrue);

      final settled = bill.copyWith(
        paidAmount: 1000,
        balanceAmount: 0,
        status: BillStatus.paid,
      );
      await LocalDbService.instance.saveBill(settled, syncToCloud: false);
      await LocalDbService.instance.recalculateCustomerBalance(bill.customerId);

      final afterSettle =
          await LocalDbService.instance.getCustomerById(bill.customerId);
      expect(afterSettle!.totalDue, 0);
      expect(afterSettle.netBalance, 0);
      expect(afterSettle.hasOutstanding, isFalse);
    },
  );

  test(
    'Saving or settling a bill refreshes reports, dashboard, bill detail, and customer providers',
    () async {
      final bill = await seedPendingBill(total: 1000, advance: 200);
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Keep listeners active as active screens do.
      final subReports = container.listen(allBillsProvider, (_, __) {});
      final subDash = container.listen(dashboardBillsProvider, (_, __) {});
      final subDetail =
          container.listen(billDetailProvider(bill.id), (_, __) {});
      final subCustomers = container.listen(customersProvider, (_, __) {});
      final subCustDetail =
          container.listen(customerDetailProvider(bill.customerId), (_, __) {});
      final subCustBills =
          container.listen(customerBillsProvider(bill.customerId), (_, __) {});
      addTearDown(() {
        subReports.close();
        subDash.close();
        subDetail.close();
        subCustomers.close();
        subCustDetail.close();
        subCustBills.close();
      });

      final initialReports = await container.read(allBillsProvider.future);
      expect(initialReports.single.remainingBalance, 800);
      final initialCustomer =
          await container.read(customersProvider.future);
      expect(initialCustomer.single.netBalance, 800);

      // Record a partial settlement (300 of 800).
      final partial = bill.copyWith(
        paidAmount: 500,
        balanceAmount: 500,
        status: BillStatus.partial,
        paymentHistory: [
          ...bill.paymentHistory,
          PaymentEntry(
            id: 'pay-2',
            amount: 300,
            type: PaymentType.upi,
            date: DateTime.now(),
          ),
        ],
      );
      await LocalDbService.instance.saveBill(partial, syncToCloud: false);
      await LocalDbService.instance.recalculateCustomerBalance(bill.customerId);

      // Give Riverpod's scheduler a tick to flush invalidated providers.
      await Future<void>.delayed(Duration.zero);

      final updatedReports = await container.read(allBillsProvider.future);
      final updatedDash = await container.read(dashboardBillsProvider.future);
      final updatedDetail =
          await container.read(billDetailProvider(bill.id).future);
      final updatedCustomers = await container.read(customersProvider.future);
      final updatedCustDetail =
          await container.read(customerDetailProvider(bill.customerId).future);
      final updatedCustBills =
          await container.read(customerBillsProvider(bill.customerId).future);

      expect(updatedReports.single.remainingBalance, 500);
      expect(updatedDash.single.remainingBalance, 500);
      expect(updatedDetail!.remainingBalance, 500);
      expect(updatedCustomers.single.netBalance, 500);
      expect(updatedCustDetail!.totalDue, 500);
      expect(updatedCustBills.single.remainingBalance, 500);
    },
  );

  testWidgets(
    'Reports > Dues & Pending refreshes immediately after recording partial and full payments',
    (WidgetTester tester) async {
      await seedPendingBill(total: 1000, advance: 200);
      final router = buildTestRouter();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Dues & Pending tab under Reports.
      await tester.tap(find.text('Dues & Pending'));
      await tester.pumpAndSettle();

      expect(find.text('₹800'), findsOneWidget);
      expect(find.text('Due: ₹800'), findsOneWidget);
      expect(find.text('1 unpaid / partial bills'), findsOneWidget);

      // Open Bill Detail -> Record Payment (Half = 400).
      await tester.tap(find.text('Ramesh Verma'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Record Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record Payment'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Half'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.pumpAndSettle();

      // Returned to BillDetailScreen with refreshed balance (800 - 400 = 400).
      expect(find.text('Bill #101'), findsOneWidget);
      expect(find.text('₹400'), findsWidgets);

      // Navigate back to Reports > Dues & Pending list.
      await tester.tap(find.byIcon(Icons.arrow_back_ios_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Due: ₹400'), findsOneWidget);
      expect(find.text('₹400'), findsOneWidget);

      // Now settle the remaining 400 in full.
      await tester.tap(find.text('Ramesh Verma'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Record Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record Payment'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Full Balance'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.pumpAndSettle();

      expect(find.text('Fully Paid'), findsOneWidget);

      // Back to Reports > Dues & Pending: item removed and dues cleared!
      await tester.tap(find.byIcon(Icons.arrow_back_ios_rounded));
      await tester.pumpAndSettle();

      expect(find.text('All cleared! No outstanding dues.'), findsOneWidget);
      expect(find.text('Due: ₹400'), findsNothing);
    },
  );

  testWidgets(
    'ShellRoute Reports > Add Payment CTA updates All Bills, Dues & Pending, and Summary',
    (WidgetTester tester) async {
      await seedPendingBill(total: 1000, advance: 200);
      final shellRouter = GoRouter(
        initialLocation: '/reports',
        routes: [
          ShellRoute(
            builder: (_, __, child) => MainShell(child: child),
            routes: [
              GoRoute(
                path: '/reports',
                builder: (_, __) => const ReportsScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/bill/:id',
            builder: (_, state) =>
                BillDetailScreen(billId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/bill/:id/settle',
            builder: (_, state) =>
                SettlementScreen(billId: state.pathParameters['id']!),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(routerConfig: shellRouter),
        ),
      );
      await tester.pumpAndSettle();

      // Start on Reports > All Bills tab.
      expect(find.text('Due: ₹800'), findsOneWidget);

      // Tap bill to open BillDetailScreen, then tap the top "Add Payment" CTA.
      await tester.tap(find.text('Ramesh Verma'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Payment'));
      await tester.pumpAndSettle();

      // Record half payment (₹400).
      await tester.tap(find.text('Half'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.pumpAndSettle();

      // Pop back from BillDetailScreen to Reports > All Bills.
      await tester.tap(find.byIcon(Icons.arrow_back_ios_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Due: ₹400'), findsOneWidget);
      expect(find.text('Due: ₹800'), findsNothing);

      // Switch to Dues & Pending, open detail, tap "Add Payment" CTA, settle in full.
      await tester.tap(find.text('Dues & Pending'));
      await tester.pumpAndSettle();
      expect(find.text('Due: ₹400'), findsOneWidget);

      await tester.tap(find.text('Ramesh Verma'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Payment'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Full Balance'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Record Payment'));
      await tester.pumpAndSettle();

      expect(find.text('Fully Paid'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back_ios_rounded));
      await tester.pumpAndSettle();

      // Both Dues & Pending and All Bills reflect full settlement.
      expect(find.text('All cleared! No outstanding dues.'), findsOneWidget);
      await tester.tap(find.text('All Bills'));
      await tester.pumpAndSettle();
      expect(find.text('PAID'), findsOneWidget);
      expect(find.text('Due: ₹400'), findsNothing);
    },
  );
}
