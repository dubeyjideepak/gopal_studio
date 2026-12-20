import '../../shared/models/bill_model.dart';

/// Normalizes [input] to digits only for resilient phone-number matching.
String normalizePhoneDigits(String input) =>
    input.replaceAll(RegExp(r'\D'), '');

/// Matches a contact or bill record against [query] using name, mobile number
/// (ignoring spaces, dashes, or formatting), and optional [extras].
bool matchesContactOrBillQuery(
  String query, {
  String? name,
  String? mobile,
  Iterable<String?> extras = const [],
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;

  if (name != null && name.toLowerCase().contains(q)) return true;
  if (mobile != null && mobile.toLowerCase().contains(q)) return true;

  final queryDigits = normalizePhoneDigits(q);
  if (queryDigits.isNotEmpty && mobile != null) {
    final mobileDigits = normalizePhoneDigits(mobile);
    if (mobileDigits.contains(queryDigits)) return true;
  }

  for (final extra in extras) {
    if (extra != null && extra.toLowerCase().contains(q)) return true;
  }
  return false;
}

/// Resolves the best-known mobile number for [bill], falling back to
/// [mobileByCustomerId] if `bill.customerMobile` was not stored.
String? resolveBillMobile(
  Bill bill, {
  Map<String, String?> mobileByCustomerId = const {},
}) {
  final inline = bill.customerMobile?.trim();
  if (inline != null && inline.isNotEmpty) return inline;
  final fallback = mobileByCustomerId[bill.customerId]?.trim();
  return (fallback != null && fallback.isNotEmpty) ? fallback : null;
}

/// Filters a [bill] against [query] by customer mobile, name, bill number, or items.
bool matchesBillSearchQuery(
  String query,
  Bill bill, {
  Map<String, String?> mobileByCustomerId = const {},
}) {
  return matchesContactOrBillQuery(
    query,
    name: bill.customerName,
    mobile: resolveBillMobile(bill, mobileByCustomerId: mobileByCustomerId),
    extras: [
      '#${bill.billNumber}',
      bill.billNumber.toString(),
      ...bill.items.map((i) => i.particulars),
    ],
  );
}
