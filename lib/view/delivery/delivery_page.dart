import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:test_bill/controller/bill_controller.dart';
import 'package:test_bill/core/utils/portion_helper.dart';
import 'package:test_bill/models/bill_model.dart';
import 'package:test_bill/service/api_service.dart';
import 'package:test_bill/service/print_service.dart';
import 'package:test_bill/theme/colors.dart';
import 'package:test_bill/view/delivery/delivery_bill_dialog.dart';
import 'package:test_bill/view/reports/reports_page.dart';
import 'package:test_bill/view/widgets/password_confirm_dialog.dart';

/// Dedicated Delivery Management Section:
/// Create new delivery orders, track status (Preparing -> Out for Delivery -> Delivered),
/// collect COD payments, print delivery bills/KOTs, and manage delivery history.
class DeliveryPage extends StatefulWidget {
  const DeliveryPage({super.key});

  @override
  State<DeliveryPage> createState() => _DeliveryPageState();
}

class _DeliveryPageState extends State<DeliveryPage> {
  List<Bill> _deliveryBills = [];
  bool _loading = true;
  String _error = '';
  String _search = '';
  String _statusFilter = 'all'; // 'all', 'preparing', 'out_for_delivery', 'delivered'

  @override
  void initState() {
    super.initState();
    _loadDeliveries();
  }

  Future<void> _loadDeliveries() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final now = DateTime.now();
      final from = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 7));
      final res = await ApiService.instance.getBills(
        source: 'delivery',
        from: from,
        to: now.add(const Duration(days: 1)),
      );
      final raw = (res['data'] as List<dynamic>? ?? []);
      final list = raw
          .map((e) => Bill.fromJson(e as Map<String, dynamic>))
          .where((b) => b.isDelivery)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      if (mounted) {
        setState(() => _deliveryBills = list);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to load deliveries: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateDeliveryStatus(Bill bill, String nextStatus) async {
    try {
      await ApiService.instance.updateDeliveryStatus(bill.id, nextStatus);
      await _loadDeliveries();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Order #${bill.billNumber} marked as ${_statusLabel(nextStatus)}'),
            backgroundColor: kGreen,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
    }
  }

  Future<void> _markPaid(Bill bill, String method) async {
    try {
      await ApiService.instance.markBillPaid(bill.id, paymentMethod: method);
      await _loadDeliveries();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Order #${bill.billNumber} paid via ${method.toUpperCase()}'),
            backgroundColor: kGreen,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
    }
  }

  Future<void> _deleteDelivery(Bill bill) async {
    final verified = await PasswordConfirmDialog.verify(
      context,
      title: 'Delete Delivery #${bill.billNumber}',
      message: 'Enter your Edit & Delete password to permanently remove delivery order #${bill.billNumber}.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!verified) return;
    try {
      await ApiService.instance.deleteBill(bill.id);
      if (Get.isRegistered<BillController>()) {
        Get.find<BillController>().bills.removeWhere((b) => b.id == bill.id);
      }
      await _loadDeliveries();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delivery #${bill.billNumber} deleted'), backgroundColor: kRed),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
    }
  }

  String _statusLabel(String? status) => switch (status) {
        'preparing' => 'Preparing',
        'out_for_delivery' => 'Out for Delivery',
        'delivered' => 'Delivered',
        'cancelled' => 'Cancelled',
        _ => 'Preparing',
      };

  Color _statusColor(String? status) => switch (status) {
        'preparing' => kOrange,
        'out_for_delivery' => kBlue,
        'delivered' => kGreen,
        'cancelled' => kTextGray,
        _ => kOrange,
      };

  void _openNewDelivery() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => DeliveryBillDialog(onOrderCreated: _loadDeliveries),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeDeliveries = _deliveryBills.where((b) => b.status != BillStatus.cancelled).toList();
    final preparingCount = activeDeliveries.where((b) => (b.deliveryStatus ?? 'preparing') == 'preparing').length;
    final outCount = activeDeliveries.where((b) => b.deliveryStatus == 'out_for_delivery').length;
    final deliveredCount = activeDeliveries.where((b) => b.deliveryStatus == 'delivered').length;
    final totalRevenue = activeDeliveries.fold<double>(0, (s, b) => s + (b.subtotal - b.discount));

    final filtered = _deliveryBills.where((b) {
      final st = b.deliveryStatus ?? 'preparing';
      final matchStatus = _statusFilter == 'all' || st == _statusFilter;
      final q = _search.trim().toLowerCase();
      final matchSearch = q.isEmpty ||
          b.billNumber.toLowerCase().contains(q) ||
          (b.customerName ?? '').toLowerCase().contains(q) ||
          (b.deliveryPhone ?? '').toLowerCase().contains(q) ||
          (b.deliveryAddress ?? '').toLowerCase().contains(q) ||
          (b.deliveryPartner ?? '').toLowerCase().contains(q);
      return matchStatus && matchSearch;
    }).toList();

    return Scaffold(
      backgroundColor: kBgGray,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // KPI Summary Strip
            Row(
              children: [
                _kpiCard('Delivery Orders', '${activeDeliveries.length}', Icons.delivery_dining_rounded, kTeal),
                const SizedBox(width: 14),
                _kpiCard('Preparing', '$preparingCount', Icons.restaurant_rounded, kOrange),
                const SizedBox(width: 14),
                _kpiCard('Out for Delivery', '$outCount', Icons.two_wheeler_rounded, kBlue),
                const SizedBox(width: 14),
                _kpiCard('Delivered', '$deliveredCount', Icons.check_circle_rounded, kGreen),
                const SizedBox(width: 14),
                _kpiCard('Delivery Sales', '₹${totalRevenue.toStringAsFixed(0)}', Icons.payments_rounded, kPurple),
              ],
            ),
            const SizedBox(height: 20),

            // Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: kWhite,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 2))],
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search bill #, customer, phone, address, rider...',
                        hintStyle: const TextStyle(color: kTextGray, fontSize: 13),
                        prefixIcon: const Icon(Icons.search_rounded, color: kTextGray, size: 18),
                        filled: true,
                        fillColor: kBgGray,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _chip('All', 'all', kTeal),
                  const SizedBox(width: 6),
                  _chip('Preparing', 'preparing', kOrange),
                  const SizedBox(width: 6),
                  _chip('Out for Delivery', 'out_for_delivery', kBlue),
                  const SizedBox(width: 6),
                  _chip('Delivered', 'delivered', kGreen),
                  const Spacer(),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kTeal,
                      side: const BorderSide(color: kTeal),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    onPressed: _loading ? null : _loadDeliveries,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Refresh', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kTeal,
                      foregroundColor: kWhite,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    ),
                    onPressed: _openNewDelivery,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('New Delivery Order', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),

            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: kRed.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
                  child: Text(_error, style: const TextStyle(color: kRed, fontSize: 12.5)),
                ),
              ),

            const SizedBox(height: 16),

            // Delivery Orders List
            Expanded(
              child: RefreshIndicator(
                color: kTeal,
                onRefresh: _loadDeliveries,
                child: _loading && _deliveryBills.isEmpty
                    ? const Center(child: CircularProgressIndicator(color: kTeal))
                    : filtered.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.delivery_dining_rounded, size: 52, color: kTextGray),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'No delivery orders yet',
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kTextDark),
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'Click "New Delivery Order" to create and print a delivery bill.',
                                      style: TextStyle(fontSize: 13, color: kTextGray),
                                    ),
                                    const SizedBox(height: 16),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(backgroundColor: kTeal, foregroundColor: kWhite, elevation: 0),
                                      onPressed: _openNewDelivery,
                                      icon: const Icon(Icons.add_rounded, size: 18),
                                      label: const Text('New Delivery Order'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, idx) => _buildDeliveryCard(filtered[idx]),
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeliveryCard(Bill bill) {
    final dStatus = bill.deliveryStatus ?? 'preparing';
    final dColor = _statusColor(dStatus);
    final itemsText = bill.items
        .map((i) => '${i.name} (${PortionHelper.formatQtyForItem(i.name, i.qty)})')
        .join(', ');

    return Container(
      decoration: BoxDecoration(
        color: kWhite,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: 5,
              decoration: BoxDecoration(
                color: dColor,
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    // Bill # + time + status
                    SizedBox(
                      width: 148,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('#${bill.billNumber}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kTextDark)),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: dColor.withOpacity(0.14), borderRadius: BorderRadius.circular(12)),
                            child: Text(_statusLabel(dStatus), style: TextStyle(color: dColor, fontSize: 11, fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(height: 4),
                          Text(ReportsPageTimeFormatter.formatFull(bill.createdAt), style: const TextStyle(fontSize: 11, color: kTextGray)),
                        ],
                      ),
                    ),

                    Container(width: 1, height: 50, color: kBgGray, margin: const EdgeInsets.symmetric(horizontal: 14)),

                    // Customer, Phone, Address, Partner, Items
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                bill.customerName?.isNotEmpty == true ? bill.customerName! : 'Delivery Customer',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kTextDark),
                              ),
                              if (bill.deliveryPhone?.isNotEmpty == true) ...[
                                const SizedBox(width: 10),
                                const Icon(Icons.phone_rounded, size: 12, color: kTeal),
                                const SizedBox(width: 3),
                                Text(bill.deliveryPhone!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kTeal)),
                              ],
                              if (bill.deliveryPartner?.isNotEmpty == true) ...[
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(color: kBgGray, borderRadius: BorderRadius.circular(6)),
                                  child: Text(
                                    bill.deliveryPartner!,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kTextDark),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (bill.deliveryAddress?.isNotEmpty == true) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(Icons.location_on_outlined, size: 13, color: kTextGray),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    bill.deliveryAddress!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12, color: kTextGray),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            itemsText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: kTextDark, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 12),

                    // Amount + Payment Status
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('₹${(bill.subtotal - bill.discount).toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kTextDark)),
                        const SizedBox(height: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: (bill.status == BillStatus.paid ? kGreen : kOrange).withOpacity(0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            bill.status == BillStatus.paid ? bill.paymentMethod.toUpperCase() : 'COD / UNPAID',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: bill.status == BillStatus.paid ? kGreen : kOrange,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(width: 14),

                    // Status Action Buttons
                    if (dStatus == 'preparing')
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kBlue,
                          side: const BorderSide(color: kBlue),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () => _updateDeliveryStatus(bill, 'out_for_delivery'),
                        icon: const Icon(Icons.two_wheeler_rounded, size: 15),
                        label: const Text('Dispatch', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      )
                    else if (dStatus == 'out_for_delivery')
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kGreen,
                          foregroundColor: kWhite,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () => _updateDeliveryStatus(bill, 'delivered'),
                        icon: const Icon(Icons.check_rounded, size: 15),
                        label: const Text('Delivered', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),

                    if (bill.status != BillStatus.paid) ...[
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: () => _markPaid(bill, 'cash'),
                        child: const Text('Mark Paid', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kGreen)),
                      ),
                    ],

                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Print Delivery KOT',
                      onPressed: () async {
                        await PrintService.instance.printKitchenBill(bill);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Delivery KOT sent to printer'), backgroundColor: kGreen),
                          );
                        }
                      },
                      icon: const Icon(Icons.restaurant_rounded, size: 18, color: kPurple),
                    ),
                    IconButton(
                      tooltip: 'Print Delivery Bill',
                      onPressed: () async {
                        try {
                          await PrintService.instance.printBill(bill);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Delivery bill sent to printer'), backgroundColor: kGreen),
                            );
                          }
                        } on PrintException catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(e.message), backgroundColor: kRed),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.print_rounded, size: 19, color: kBlue),
                    ),
                    IconButton(
                      tooltip: 'Delete Delivery Order',
                      onPressed: () => _deleteDelivery(bill),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19, color: kRed),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, String value, Color color) {
    final active = _statusFilter == value;
    return GestureDetector(
      onTap: () => setState(() => _statusFilter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.14) : kBgGray,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? color : Colors.transparent),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? color : kTextGray,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kWhite,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 11, color: kTextGray, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kTextDark)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
