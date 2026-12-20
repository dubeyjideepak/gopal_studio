import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gopal_studio_pro/core/utils/search_helper.dart';
import 'package:gopal_studio_pro/features/billing/screens/new_bill_screen.dart';
import 'package:gopal_studio_pro/features/customers/screens/customers_screen.dart';
import 'package:gopal_studio_pro/features/dashboard/screens/dashboard_screen.dart';
import 'package:gopal_studio_pro/features/reports/screens/reports_screen.dart';
import 'package:gopal_studio_pro/services/local_db_service.dart';
import 'package:gopal_studio_pro/shared/models/bill_model.dart';
import 'package:gopal_studio_pro/shared/widgets/search_input_bar.dart';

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

  Future<void> seedSampleData() async {
    final c1 = await LocalDbService.instance.createCustomer(
      name: 'Ramesh Verma',
      mobile: '9876543210',
    );
    final c2 = await LocalDbService.instance.createCustomer(
      name: 'Suresh Tiwari',
      mobile: '8881112223',
    );

    final now = DateTime.now();
    await LocalDbService.instance.saveBill(
      Bill(
        id: 'bill-ramesh',
        billNumber: 201,
        customerId: c1.id,
        customerName: c1.name,
        customerMobile: null, // Verify fallback lookup by customerId works too!
        createdAt: now,
        items: const [
          BillItem(
            id: 'i1',
            particulars: 'LED Frame',
            quantity: 1,
            rate: 1500,
            amount: 1500,
          ),
        ],
        totalAmount: 1500,
        balanceAmount: 1500,
        status: BillStatus.pending,
      ),
      syncToCloud: false,
    );

    await LocalDbService.instance.saveBill(
      Bill(
        id: 'bill-suresh',
        billNumber: 202,
        customerId: c2.id,
        customerName: c2.name,
        customerMobile: c2.mobile,
        createdAt: now.subtract(const Duration(minutes: 5)),
        items: const [
          BillItem(
            id: 'i2',
            particulars: 'Photo Print',
            quantity: 2,
            rate: 500,
            amount: 1000,
          ),
        ],
        totalAmount: 1000,
        balanceAmount: 600,
        paidAmount: 400,
        status: BillStatus.partial,
      ),
      syncToCloud: false,
    );
  }

  test('matchesContactOrBillQuery normalizes formatted mobile queries', () {
    expect(
      matchesContactOrBillQuery('98765 43210', name: 'Ramesh', mobile: '9876543210'),
      isTrue,
    );
    expect(
      matchesContactOrBillQuery('111222', name: 'Suresh', mobile: '+91-8881112223'),
      isTrue,
    );
    expect(
      matchesContactOrBillQuery('999000', name: 'Ramesh', mobile: '9876543210'),
      isFalse,
    );
  });

  testWidgets('CustomersScreen filters contacts by mobile number', (tester) async {
    await seedSampleData();
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: CustomersScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ramesh Verma'), findsOneWidget);
    expect(find.text('Suresh Tiwari'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '888111');
    await tester.pumpAndSettle();

    expect(find.text('Suresh Tiwari'), findsOneWidget);
    expect(find.text('Ramesh Verma'), findsNothing);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Ramesh Verma'), findsOneWidget);
    expect(find.text('Suresh Tiwari'), findsOneWidget);
  });

  testWidgets(
    'ReportsScreen filters both All Bills and Dues & Pending by mobile number',
    (tester) async {
      await seedSampleData();
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Search by Ramesh's mobile number (which wasn't cached directly on bill-ramesh).
      await tester.enterText(find.byType(TextField), '98765 43210');
      await tester.pumpAndSettle();

      expect(find.text('Ramesh Verma'), findsOneWidget);
      expect(find.text('Suresh Tiwari'), findsNothing);

      // Switch to Dues & Pending — search filter persists and updates total due!
      await tester.tap(find.text('Dues & Pending'));
      await tester.pumpAndSettle();

      expect(find.text('Ramesh Verma'), findsOneWidget);
      expect(find.text('Suresh Tiwari'), findsNothing);
      expect(find.text('₹1500'), findsWidgets);
    },
  );

  testWidgets('DashboardScreen filters Outstanding Bills by mobile number',
      (tester) async {
    await seedSampleData();
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final searchField = find.byType(SearchInputBar);
    await tester.ensureVisible(searchField);
    await tester.pumpAndSettle();

    await tester.enterText(find.descendant(of: searchField, matching: find.byType(TextField)), '88811');
    await tester.pumpAndSettle();

    expect(find.text('Suresh Tiwari'), findsOneWidget);
    expect(find.text('Ramesh Verma'), findsNothing);
  });

  testWidgets('NewBillScreen looks up contacts by mobile number in both fields',
      (tester) async {
    await seedSampleData();
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: NewBillScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Typing a mobile number in the Customer Name search field suggests Ramesh Verma.
    final nameField = find.widgetWithText(TextFormField, 'Customer Name or Search Mobile *');
    await tester.enterText(nameField, '987654');
    await tester.pumpAndSettle();

    expect(find.text('Ramesh Verma'), findsOneWidget);
    await tester.tap(find.text('Ramesh Verma'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'Ramesh Verma'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '9876543210'), findsOneWidget);

    // Clearing and typing mobile in Mobile Number field suggests Suresh Tiwari.
    final mobileField = find.byType(TextFormField).at(1);
    await tester.enterText(mobileField, '888111');
    await tester.pumpAndSettle();

    expect(find.text('Suresh Tiwari'), findsOneWidget);
    await tester.tap(find.text('Suresh Tiwari'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'Suresh Tiwari'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '8881112223'), findsOneWidget);
  });
}
