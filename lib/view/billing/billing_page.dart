import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:test_bill/controller/table_controller.dart';
import 'package:test_bill/controller/product_controller.dart';
import 'package:test_bill/core/utils/portion_helper.dart';
import 'package:test_bill/models/bill_model.dart';
import 'package:test_bill/models/table_model.dart';
import 'package:test_bill/models/product_model.dart';
import 'package:test_bill/service/api_service.dart';
import 'package:test_bill/service/print_service.dart';
import 'package:test_bill/theme/colors.dart';
import 'package:test_bill/view/billing/takeout_bill_dialog.dart';
import 'package:test_bill/view/delivery/delivery_bill_dialog.dart';
import 'package:test_bill/view/widgets/bill_receipt_preview.dart';
import 'package:test_bill/view/widgets/inline_qty_control.dart';
import 'package:test_bill/view/widgets/password_confirm_dialog.dart';

// ─── Table Order Page ──────────────────────────────────────────────────────────
class TableOrderPage extends StatefulWidget {
  const TableOrderPage({super.key});

  @override
  State<TableOrderPage> createState() => _TableOrderPageState();
}

class _TableOrderPageState extends State<TableOrderPage> {
  String _search = '';
  TableStatus? _filterStatus;

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<TableController>();

    return Scaffold(
      backgroundColor: kBgGray,
      body: Obx(() {
        final tables = controller.tables;
        final loading = controller.isLoading.value;
        final err = controller.error.value;

        final filtered = tables.where((t) {
          final q = _search.toLowerCase();
          final matchSearch = q.isEmpty ||
              t.tableId.toLowerCase().contains(q) ||
              (t.waiter ?? '').toLowerCase().contains(q);
          final matchStatus = _filterStatus == null || t.status == _filterStatus;
          return matchSearch && matchStatus;
        }).toList()
          ..sort((a, b) => a.tableId.compareTo(b.tableId));

        final empty = tables.where((t) => t.status == TableStatus.empty).length;
        final occupied = tables.where((t) => t.status == TableStatus.occupied).length;
        final reserved = tables.where((t) => t.status == TableStatus.reserved).length;
        final billing = tables.where((t) => t.status == TableStatus.billing).length;

        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Summary cards ────────────────────────────────────────────
              Row(
                children: [
                  _SummaryCard('Total Tables', '${tables.length}', Icons.table_restaurant_rounded, kBlue),
                  const SizedBox(width: 16),
                  _SummaryCard('Empty', '$empty', Icons.event_available_rounded, kGreen),
                  const SizedBox(width: 16),
                  _SummaryCard('Occupied', '$occupied', Icons.people_alt_rounded, kOrange),
                  const SizedBox(width: 16),
                  _SummaryCard('Reserved', '$reserved', Icons.bookmark_rounded, kPurple),
                  const SizedBox(width: 16),
                  _SummaryCard('Billing', '$billing', Icons.receipt_long_rounded, kRed),
                ],
              ),

              const SizedBox(height: 24),

              // ── Toolbar ──────────────────────────────────────────────────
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
                          hintText: 'Search by table number or waiter...',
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
                    _FilterChip('All', _filterStatus == null, () => setState(() => _filterStatus = null)),
                    const SizedBox(width: 6),
                    _FilterChip('Empty', _filterStatus == TableStatus.empty, () => setState(() => _filterStatus = TableStatus.empty), color: kGreen),
                    const SizedBox(width: 6),
                    _FilterChip('Occupied', _filterStatus == TableStatus.occupied, () => setState(() => _filterStatus = TableStatus.occupied), color: kOrange),
                    const SizedBox(width: 6),
                    _FilterChip('Reserved', _filterStatus == TableStatus.reserved, () => setState(() => _filterStatus = TableStatus.reserved), color: kPurple),
                    const SizedBox(width: 6),
                    _FilterChip('Billing', _filterStatus == TableStatus.billing, () => setState(() => _filterStatus = TableStatus.billing), color: kRed),
                    const SizedBox(width: 6),
                    _FilterChip('Cleaning', _filterStatus == TableStatus.cleaning, () => setState(() => _filterStatus = TableStatus.cleaning), color: kTextGray),
                    const Spacer(),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kBlue,
                        side: const BorderSide(color: kBlue),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      icon: loading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: kBlue),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Refresh', style: TextStyle(fontWeight: FontWeight.w600)),
                      onPressed: loading ? null : () => controller.fetchTables(),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kBlue,
                        foregroundColor: kWhite,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Table', style: TextStyle(fontWeight: FontWeight.w600)),
                      onPressed: () => _addTable(context, controller),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kOrange,
                        side: const BorderSide(color: kOrange),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      icon: const Icon(Icons.shopping_bag_rounded, size: 18),
                      label: const Text('Takeout Bill', style: TextStyle(fontWeight: FontWeight.w600)),
                      onPressed: () => showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => const TakeoutBillDialog(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kTeal,
                        foregroundColor: kWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      icon: const Icon(Icons.delivery_dining_rounded, size: 18),
                      label: const Text('Delivery', style: TextStyle(fontWeight: FontWeight.w600)),
                      onPressed: () => showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => const DeliveryBillDialog(),
                      ),
                    ),
                  ],
                ),
              ),

              if (err.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: kRed.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
                    child: Row(children: [
                      const Icon(Icons.error_outline_rounded, color: kRed, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(err, style: const TextStyle(color: kRed, fontSize: 12))),
                      TextButton(
                        onPressed: () => controller.fetchTables(),
                        child: const Text('Retry', style: TextStyle(color: kRed, fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                ),

              const SizedBox(height: 16),

              // ── Table grid ───────────────────────────────────────────────
              Expanded(
                child: RefreshIndicator(
                  color: kBlue,
                  onRefresh: () => controller.fetchTables(),
                  child: loading && tables.isEmpty
                      ? const Center(child: CircularProgressIndicator(color: kBlue))
                      : filtered.isEmpty
                          ? ListView(children: const [
                              SizedBox(height: 80),
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.table_restaurant_outlined, color: kTextGray, size: 48),
                                    SizedBox(height: 12),
                                    Text('No tables found', style: TextStyle(color: kTextGray, fontSize: 15)),
                                  ],
                                ),
                              ),
                            ])
                          : GridView.builder(
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 16,
                                childAspectRatio: 1.15,
                              ),
                              itemCount: filtered.length,
                              itemBuilder: (ctx, i) => _TableCard(
                                table: filtered[i],
                                onTap: () => _openTable(context, controller, filtered[i]),
                                onDelete: () => _confirmDelete(context, controller, filtered[i]),
                                onPrint: () => _printTableBill(context, filtered[i]),
                              ),
                            ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  void _addTable(BuildContext ctx, TableController controller) async {
    final idCtrl = TextEditingController();
    final seatsCtrl = TextEditingController(text: '4');
    await showDialog(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Add Table', style: TextStyle(fontWeight: FontWeight.w700)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: idCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Table label (e.g. T9)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: seatsCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Seats'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          Obx(() => ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: kBlue, foregroundColor: kWhite, elevation: 0),
                onPressed: controller.isSaving.value
                    ? null
                    : () async {
                        final label = idCtrl.text.trim();
                        if (label.isEmpty) return;
                        final seats = int.tryParse(seatsCtrl.text) ?? 4;
                        final ok = await controller.addTable(label, seats);
                        if (ok && dialogCtx.mounted) Navigator.pop(dialogCtx);
                      },
                child: controller.isSaving.value
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: kWhite))
                    : const Text('Add'),
              )),
        ],
      ),
    );
  }

  void _openTable(BuildContext ctx, TableController controller, DiningTable table) {
    showDialog(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => TableOrderDialog(table: table, controller: controller),
    );
  }
Future<void> _printTableBill(BuildContext ctx, DiningTable table) async {
  try {
    debugPrint('🖨️ [KOT] Fetching latest bill for table ${table.tableId} (id: ${table.id})');
    final result = await ApiService.instance.getBills(tableId: table.tableId, limit: 1);
    final data = (result['data'] as List<dynamic>? ?? []);
    debugPrint('🖨️ [KOT] Bills found: ${data.length}');

    if (data.isEmpty) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(content: Text('No bill found for this table yet. Generate one first.')),
        );
      }
      return;
    }
    final bills = data.map((e) => Bill.fromJson(e as Map<String, dynamic>)).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final latest = bills.first;

    debugPrint('🖨️ [KOT] Printing bill #${latest.billNumber} (id: ${latest.id}), ${latest.items.length} items');
    await PrintService.instance.printBillWithKOT(latest);
    debugPrint('🖨️ [KOT] printBillWithKOT completed OK for bill #${latest.billNumber}');

    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(content: Text('Bill #${latest.billNumber} sent to printer'), backgroundColor: kGreen),
      );
    }
  } on ApiException catch (e) {
    debugPrint('🖨️ [KOT] ApiException: ${e.message}');
    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: kRed));
    }
  } on PrintException catch (e) {
    debugPrint('🖨️ [KOT] PrintException: ${e.message}');
    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: kRed));
    }
  } catch (e, st) {
    // Catch-all so a printer/driver error doesn't fail silently.
    debugPrint('🖨️ [KOT] Unexpected error: $e\n$st');
    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('Print failed: $e'), backgroundColor: kRed));
    }
  }
}
void _confirmDelete(BuildContext ctx, TableController controller, DiningTable table) async {
    final verified = await PasswordConfirmDialog.verify(
      ctx,
      title: 'Remove Table ${table.tableId}',
      message: 'Enter your login password to permanently remove Table ${table.tableId}.',
      confirmLabel: 'Remove',
      isDestructive: true,
    );
    if (!verified) return;
    await controller.removeTable(table.id);
  }
}

// ─── Summary Card ─────────────────────────────────────────────────────────────
Widget _SummaryCard(String label, String value, IconData icon, Color color) {
  return Expanded(
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: kWhite,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: kTextGray, fontSize: 11)),
              const SizedBox(height: 3),
              Text(value, style: const TextStyle(color: kTextDark, fontSize: 18, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    ),
  );
}

// ─── Filter Chip ──────────────────────────────────────────────────────────────
Widget _FilterChip(String label, bool active, VoidCallback onTap, {Color color = kBlue}) {
  return GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: active ? color.withOpacity(0.12) : kBgGray,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: active ? color : Colors.transparent),
      ),
      child: Text(label, style: TextStyle(color: active ? color : kTextGray, fontSize: 12, fontWeight: FontWeight.w600)),
    ),
  );
}

// ─── Table Card ───────────────────────────────────────────────────────────────
class _TableCard extends StatefulWidget {
  final DiningTable table;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final Future<void> Function() onPrint;
  const _TableCard({
    required this.table,
    required this.onTap,
    required this.onDelete,
    required this.onPrint,
  });

  @override
  State<_TableCard> createState() => _TableCardState();
}

class _TableCardState extends State<_TableCard> {
  bool _printing = false;

  Color get _color => switch (widget.table.status) {
    TableStatus.empty => kGreen,
    TableStatus.occupied => kOrange,
    TableStatus.reserved => kPurple,
    TableStatus.billing => kRed,
    TableStatus.cleaning => kTextGray,
  };

  String get _label => switch (widget.table.status) {
    TableStatus.empty => 'Empty',
    TableStatus.occupied => 'Occupied',
    TableStatus.reserved => 'Reserved',
    TableStatus.billing => 'Billing',
    TableStatus.cleaning => 'Cleaning',
  };

  String? get _timeStr {
    if (widget.table.occupiedSince == null) return null;
    final diff = DateTime.now().difference(widget.table.occupiedSince!);
    return diff.inHours >= 1 ? '${diff.inHours}h ${diff.inMinutes % 60}m' : '${diff.inMinutes}m';
  }

  Future<void> _handlePrint() async {
    setState(() => _printing = true);
    await widget.onPrint();
    if (mounted) setState(() => _printing = false);
  }

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    return InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onDelete,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _color.withOpacity(0.35), width: 1.5),
          boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.table_restaurant_rounded, color: _color, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(table.tableId,
                      style: const TextStyle(color: kTextDark, fontWeight: FontWeight.w800, fontSize: 16),
                      overflow: TextOverflow.ellipsis),
                ),
                if (table.items.isNotEmpty) ...[
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: _printing
                        ? const Padding(
                            padding: EdgeInsets.all(4),
                            child: CircularProgressIndicator(strokeWidth: 2, color: kBlue),
                          )
                        : IconButton(
                            onPressed: _handlePrint,
                            icon: const Icon(Icons.print_rounded, size: 16, color: kBlue),
                            tooltip: 'Print last bill',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                  ),
                  const SizedBox(width: 6),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: _color.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(_label, style: TextStyle(color: _color, fontSize: 10, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('${table.seats} seats', style: const TextStyle(color: kTextGray, fontSize: 12)),
            const Spacer(),
            if (table.waiter != null)
              Text('Waiter: ${table.waiter}', style: const TextStyle(color: kTextGray, fontSize: 11)),
            if (table.items.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('${table.items.length} item${table.items.length > 1 ? 's' : ''} · ₹${table.subtotal.toStringAsFixed(0)}',
                  style: const TextStyle(color: kTextDark, fontWeight: FontWeight.w700, fontSize: 13)),
            ],
            if (_timeStr != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.access_time_rounded, size: 12, color: kTextGray),
                  const SizedBox(width: 3),
                  Text(_timeStr!, style: const TextStyle(color: kTextGray, fontSize: 11)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Table Order Dialog (view + edit order + status) ──────────────────────────
class TableOrderDialog extends StatefulWidget {
  final DiningTable table;
  final TableController controller;
  const TableOrderDialog({super.key, required this.table, required this.controller});

  @override
  State<TableOrderDialog> createState() => _TableOrderDialogState();
}

class _TableOrderDialogState extends State<TableOrderDialog> {
  late TextEditingController _waiterCtrl;
  late TextEditingController _seatsCtrl;
  late List<OrderItem> _items;
  late TableStatus _status;
  DateTime? _occupiedSince;
  bool _generatingBill = false;
  bool _printing = false;
  bool _previewKOT = false;

  /// Set once "Generate Bill" succeeds. While this is non-null the footer
  /// switches from "Generate Bill" to "Print Bill" / "New Bill".
  Bill? _generatedBill;

  // ── Product picker (tap a block → add straight to the bill) ──
  final ProductController _productController = Get.find<ProductController>();
  final TextEditingController _productSearchCtrl = TextEditingController();
  String _productQuery = '';
  String _selectedCategory = 'All';

  @override
  void initState() {
    super.initState();
    final savedWaiter = GetStorage().read<String>('lastWaiter');
    final initialWaiter = (widget.table.waiter != null && widget.table.waiter!.isNotEmpty)
        ? widget.table.waiter
        : savedWaiter;
    _waiterCtrl = TextEditingController(text: initialWaiter ?? '');
    _seatsCtrl = TextEditingController(text: widget.table.seats.toString());
    _items = widget.table.items.map((i) => OrderItem(name: i.name, qty: i.qty, rate: i.rate)).toList();
    _status = widget.table.status;
    _occupiedSince = widget.table.occupiedSince;

    // Make sure the product catalog is loaded so the block grid has data.
    if (_productController.products.isEmpty) {
      _productController.fetchProducts();
    }
  }

  @override
  void dispose() {
    _waiterCtrl.dispose();
    _seatsCtrl.dispose();
    _productSearchCtrl.dispose();
    super.dispose();
  }

  double get _subtotal => _items.fold(0, (s, i) => s + i.total);

  bool _busyPrinting = false;

  void _autoSetOccupiedIfItemsPresent() {
    if (_items.isNotEmpty && _status == TableStatus.empty) {
      _status = TableStatus.occupied;
      _occupiedSince ??= DateTime.now();
    }
  }

  /// Adds a product from the catalog to the current order immediately.
  void _addProductToOrder(Product p) {
    setState(() {
      final idx = _items.indexWhere((i) => i.name == p.name);
      final newQty = idx >= 0 ? _items[idx].qty + 1 : 1.0;
      final rate = PortionHelper.effectiveRateForQty(p, newQty);
      if (idx >= 0) {
        _items[idx] = OrderItem(name: p.name, qty: newQty, rate: rate);
      } else {
        _items.add(OrderItem(name: p.name, qty: newQty, rate: rate));
      }
      _autoSetOccupiedIfItemsPresent();
    });
  }

  /// Decreases a product's quantity by 1.
  void _decreaseProductFromOrder(Product p) {
    setState(() {
      final idx = _items.indexWhere((i) => i.name == p.name);
      if (idx < 0) return;
      final newQty = _items[idx].qty - 1;
      if (newQty <= 0) {
        _items.removeAt(idx);
      } else {
        final rate = PortionHelper.effectiveRateForQty(p, newQty);
        _items[idx] = OrderItem(name: p.name, qty: newQty, rate: rate);
      }
    });
  }

  /// Directly sets a product's quantity (supports typed numeric or F/H/Q input).
  void _setProductQty(Product p, double newQty) {
    setState(() {
      final idx = _items.indexWhere((i) => i.name == p.name);
      if (newQty <= 0) {
        if (idx >= 0) _items.removeAt(idx);
        return;
      }
      final rate = PortionHelper.effectiveRateForQty(p, newQty);
      if (idx >= 0) {
        _items[idx] = OrderItem(name: p.name, qty: newQty, rate: rate);
      } else {
        _items.add(OrderItem(name: p.name, qty: newQty, rate: rate));
      }
      _autoSetOccupiedIfItemsPresent();
    });
  }

  Future<bool> _saveTableInternal({TableStatus? overrideStatus, bool clearItems = false}) async {
    _autoSetOccupiedIfItemsPresent();
    final targetStatus = overrideStatus ?? _status;
    final waiterText = _waiterCtrl.text.trim();
    if (waiterText.isNotEmpty) {
      GetStorage().write('lastWaiter', waiterText);
    }
    final updated = widget.table.copyWith(
      seats: int.tryParse(_seatsCtrl.text) ?? widget.table.seats,
      status: targetStatus,
      waiter: waiterText.isEmpty ? null : waiterText,
      clearWaiter: waiterText.isEmpty,
      items: clearItems ? [] : _items.where((i) => i.name.trim().isNotEmpty).toList(),
      occupiedSince: targetStatus == TableStatus.empty ? null : (_occupiedSince ?? DateTime.now()),
      clearOccupiedSince: targetStatus == TableStatus.empty,
    );
    return await widget.controller.saveTable(updated);
  }

  Future<void> _save() async {
    _autoSetOccupiedIfItemsPresent();
    if (_status != TableStatus.empty && _status != TableStatus.cleaning && _waiterCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Assign a waiter'), backgroundColor: kRed));
      return;
    }
    final ok = await _saveTableInternal();
    if (ok && mounted) Navigator.pop(context);
  }

  /// 1. Print KOT Only: Saves order, updates status to Occupied, prints KOT ticket, leaves table occupied.
  Future<void> _handlePrintKOT() async {
    final validItems = _items.where((i) => i.name.trim().isNotEmpty).toList();
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one item to print KOT'), backgroundColor: kRed),
      );
      return;
    }

    setState(() => _busyPrinting = true);
    _autoSetOccupiedIfItemsPresent();
    await _saveTableInternal();

    final tempBill = Bill(
      id: '',
      billNumber: widget.table.tableId,
      source: 'table',
      tableId: widget.table.tableId,
      waiter: _waiterCtrl.text.trim().isEmpty ? null : _waiterCtrl.text.trim(),
      items: validItems.map((i) => BillItem(name: i.name, qty: i.qty, rate: i.rate, total: i.total)).toList(),
      subtotal: _subtotal,
      taxRate: 0,
      taxAmount: 0,
      discount: 0,
      grandTotal: _subtotal,
      paymentMethod: 'cash',
      status: BillStatus.unpaid,
      createdAt: DateTime.now(),
    );

    try {
      await PrintService.instance.printKitchenBill(tempBill);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('KOT sent to printer · Table is Occupied'), backgroundColor: kGreen),
        );
      }
    } on PrintException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: kRed));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Print error: $e'), backgroundColor: kRed));
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  /// 2. Print Bill Only: Saves order, generates bill, marks paid, prints bill, and clears/empties table.
  Future<void> _handlePrintBill() async {
    final validItems = _items.where((i) => i.name.trim().isNotEmpty).toList();
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No items to bill'), backgroundColor: kRed),
      );
      return;
    }

    setState(() => _busyPrinting = true);
    _autoSetOccupiedIfItemsPresent();
    final ok = await _saveTableInternal();
    if (!ok) {
      if (mounted) setState(() => _busyPrinting = false);
      return;
    }

    final bill = await widget.controller.generateBill(widget.table.id);
    if (bill == null) {
      if (mounted) setState(() => _busyPrinting = false);
      return;
    }

    try {
      final printTask = PrintService.instance.printBill(bill);
      final apiTask = () async {
        await ApiService.instance.markBillPaid(bill.id, paymentMethod: 'cash');
        await _saveTableInternal(overrideStatus: TableStatus.empty, clearItems: true);
        await widget.controller.fetchTables();
      }();

      await Future.wait([printTask, apiTask]);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bill #${bill.billNumber} printed & Table ${widget.table.tableId} emptied!'), backgroundColor: kGreen),
        );
        Navigator.pop(context);
      }
    } on PrintException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: kRed));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: kRed));
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  /// 3. KOT & Bill (Combo): Saves order, generates bill, marks paid, prints KOT + Bill, and clears/empties table.
  Future<void> _handleKOTAndBill() async {
    final validItems = _items.where((i) => i.name.trim().isNotEmpty).toList();
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No items to bill'), backgroundColor: kRed),
      );
      return;
    }

    setState(() => _busyPrinting = true);
    _autoSetOccupiedIfItemsPresent();
    final ok = await _saveTableInternal();
    if (!ok) {
      if (mounted) setState(() => _busyPrinting = false);
      return;
    }

    final bill = await widget.controller.generateBill(widget.table.id);
    if (bill == null) {
      if (mounted) setState(() => _busyPrinting = false);
      return;
    }

    try {
      final printTask = PrintService.instance.printBillWithKOT(bill);
      final apiTask = () async {
        await ApiService.instance.markBillPaid(bill.id, paymentMethod: 'cash');
        await _saveTableInternal(overrideStatus: TableStatus.empty, clearItems: true);
        await widget.controller.fetchTables();
      }();

      await Future.wait([printTask, apiTask]);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('KOT & Bill #${bill.billNumber} printed & Table ${widget.table.tableId} emptied!'), backgroundColor: kGreen),
        );
        Navigator.pop(context);
      }
    } on PrintException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: kRed));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: kRed));
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 1160,
        height: MediaQuery.of(context).size.height * 0.88,
        child: Column(
          mainAxisSize: MainAxisSize.max,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(color: kBlue, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
              child: Row(
                children: [
                  const Icon(Icons.table_restaurant_rounded, color: kWhite),
                  const SizedBox(width: 10),
                  Text('Table ${widget.table.tableId}', style: const TextStyle(color: kWhite, fontWeight: FontWeight.w700, fontSize: 16)),
                  const Spacer(),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: kWhite), padding: EdgeInsets.zero),
                ],
              ),
            ),

            // Body
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Order Builder (Products, Items, Waiter)
                    Expanded(
                      flex: 6,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Order Items', style: TextStyle(fontWeight: FontWeight.w700, color: kTextDark, fontSize: 14)),
                            const SizedBox(height: 8),

                            // ── Optional search to narrow the block grid below ──
                            TextField(
                              controller: _productSearchCtrl,
                              decoration: InputDecoration(
                                hintText: 'Search products (optional) — or just tap a block below...',
                                hintStyle: const TextStyle(color: kTextGray, fontSize: 13),
                                prefixIcon: const Icon(Icons.search_rounded, color: kTextGray, size: 18),
                                filled: true,
                                fillColor: kBgGray,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                              ),
                              onChanged: (v) => setState(() => _productQuery = v),
                            ),
                            const SizedBox(height: 10),

                            // ── Category-wise Filter Chips ──
                            Obx(() {
                              final categories = ['All', ..._productController.categories];
                              return SizedBox(
                                height: 34,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: categories.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                                  itemBuilder: (ctx, idx) {
                                    final cat = categories[idx];
                                    final active = _selectedCategory.toLowerCase() == cat.toLowerCase();
                                    return ChoiceChip(
                                      label: Text(cat == 'Shawarma' ? '🥙 Shawarma' : cat),
                                      selected: active,
                                      selectedColor: kBlue,
                                      backgroundColor: kBgGray,
                                      labelStyle: TextStyle(
                                        color: active ? kWhite : kTextDark,
                                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                      onSelected: (_) => setState(() => _selectedCategory = cat),
                                    );
                                  },
                                ),
                              );
                            }),
                            const SizedBox(height: 10),

                            // ── Tappable product blocks — Category-wise ──
                            Obx(() {
                              final products = _productController.products;
                              final q = _productQuery.toLowerCase();
                              var matches = q.isEmpty
                                  ? products
                                  : products.where((p) => p.name.toLowerCase().contains(q)).toList();

                              if (_selectedCategory != 'All') {
                                matches = matches.where((p) => p.category.toLowerCase() == _selectedCategory.toLowerCase()).toList();
                              }

                              if (_productController.isLoading.value && products.isEmpty) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 24),
                                  child: Center(child: CircularProgressIndicator(color: kBlue)),
                                );
                              }

                              if (matches.isEmpty) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                  child: Text(
                                    products.isEmpty ? 'No products in catalog yet' : 'No products match "$_productQuery"',
                                    style: const TextStyle(color: kTextGray, fontSize: 12),
                                  ),
                                );
                              }

                              return Container(
                                padding: const EdgeInsets.all(10),
                                constraints: const BoxConstraints(maxHeight: 280),
                                decoration: BoxDecoration(
                                  color: kBgGray,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: SingleChildScrollView(
                                  child: Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: matches.map((p) => _ProductBlock(
                                      product: p,
                                      qtyInOrder: _items
                                          .where((i) => i.name == p.name)
                                          .fold(0.0, (s, i) => s + i.qty),
                                      onTap: () => _addProductToOrder(p),
                                      onDecrease: () => _decreaseProductFromOrder(p),
                                      onSetQty: (q) => _setProductQty(p, q),
                                    )).toList(),
                                  ),
                                ),
                              );
                            }),
                            const SizedBox(height: 20),

                            Row(
                              children: [
                                Expanded(child: _Field('Seats', _seatsCtrl, hint: '4', keyboardType: TextInputType.number)),
                                const SizedBox(width: 16),
                                Expanded(child: _Field('Waiter', _waiterCtrl, hint: 'e.g. Anil')),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Status', style: TextStyle(color: kTextGray, fontSize: 12, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 6),
                                      DropdownButtonFormField<TableStatus>(
                                        value: _status,
                                        decoration: InputDecoration(
                                          filled: true,
                                          fillColor: kBgGray,
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                                        ),
                                        items: TableStatus.values.map((s) {
                                          final l = switch (s) {
                                            TableStatus.empty => 'Empty',
                                            TableStatus.occupied => 'Occupied',
                                            TableStatus.reserved => 'Reserved',
                                            TableStatus.billing => 'Billing',
                                            TableStatus.cleaning => 'Cleaning',
                                          };
                                          return DropdownMenuItem(value: s, child: Text(l, style: const TextStyle(fontSize: 13)));
                                        }).toList(),
                                        onChanged: (s) => setState(() {
                                          _status = s!;
                                          if (_status != TableStatus.empty) _occupiedSince ??= DateTime.now();
                                        }),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),

                            Row(
                              children: [
                                const Text('Bill Lines', style: TextStyle(fontWeight: FontWeight.w700, color: kTextDark, fontSize: 13)),
                                const Spacer(),
                                TextButton.icon(
                                  onPressed: () => setState(() => _items.add(OrderItem(name: '', qty: 1, rate: 0))),
                                  icon: const Icon(Icons.add_rounded, size: 16),
                                  label: const Text('Custom Item'),
                                  style: TextButton.styleFrom(foregroundColor: kBlue),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            if (_items.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Text('No items ordered yet — tap a product block above to add', style: TextStyle(color: kTextGray, fontSize: 13)),
                              )
                            else ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(color: kBgGray, borderRadius: BorderRadius.circular(8)),
                                child: const Row(
                                  children: [
                                    Expanded(flex: 5, child: Text('Item Name', style: TextStyle(color: kTextGray, fontSize: 11, fontWeight: FontWeight.w600))),
                                    SizedBox(width: 8),
                                    SizedBox(width: 70, child: Text('Qty', style: TextStyle(color: kTextGray, fontSize: 11, fontWeight: FontWeight.w600))),
                                    SizedBox(width: 8),
                                    SizedBox(width: 90, child: Text('Rate (₹)', style: TextStyle(color: kTextGray, fontSize: 11, fontWeight: FontWeight.w600))),
                                    SizedBox(width: 8),
                                    SizedBox(width: 90, child: Text('Total', style: TextStyle(color: kTextGray, fontSize: 11, fontWeight: FontWeight.w600))),
                                    SizedBox(width: 32),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...List.generate(_items.length, (i) => _OrderItemRow(
                                key: ValueKey('item_$i-${_items[i].name}'),
                                item: _items[i],
                                onChanged: (item) => setState(() => _items[i] = item),
                                onDelete: () => setState(() => _items.removeAt(i)),
                              )),
                            ],

                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(color: kLightBlue, borderRadius: BorderRadius.circular(12)),
                              child: _TotalRow('Order Total', '₹${_subtotal.toStringAsFixed(2)}', bold: true, large: true),
                            ),

                            if (_generatedBill != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(color: kGreen.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
                                child: Row(
                                  children: [
                                    const Icon(Icons.check_circle_rounded, color: kGreen, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Bill #${_generatedBill!.billNumber} generated. You can print again or start a new bill.',
                                        style: const TextStyle(color: kGreen, fontSize: 12, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(width: 20),

                    // Right Column: Live Thermal Receipt Preview
                    Container(
                      width: 340,
                      height: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: kBgGray,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.black.withOpacity(0.06)),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Switcher: [Receipt Preview] | [KOT Preview]
                            Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.black12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setState(() => _previewKOT = false),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 6),
                                        decoration: BoxDecoration(
                                          color: !_previewKOT ? kBlue : Colors.transparent,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'Receipt Preview',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: !_previewKOT ? kWhite : kTextGray,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setState(() => _previewKOT = true),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 6),
                                        decoration: BoxDecoration(
                                          color: _previewKOT ? kPurple : Colors.transparent,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'KOT Preview',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: _previewKOT ? kWhite : kTextGray,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            BillReceiptPreview(
                              tableId: widget.table.tableId,
                              waiter: _waiterCtrl.text.trim(),
                              billNumber: _generatedBill?.billNumber,
                              items: _items,
                              subtotal: _subtotal,
                              grandTotal: _subtotal,
                              isKOT: _previewKOT,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Footer
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  if (widget.table.id.isNotEmpty && _items.isNotEmpty) ...[
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kPurple,
                        foregroundColor: kWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _busyPrinting ? null : _handlePrintKOT,
                      icon: const Icon(Icons.restaurant_rounded, size: 18),
                      label: const Text('Print KOT', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kGreen,
                        foregroundColor: kWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _busyPrinting ? null : _handlePrintBill,
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text('Print Bill', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kOrange,
                        foregroundColor: kWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _busyPrinting ? null : _handleKOTAndBill,
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('KOT & Bill', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ],
                  const Spacer(),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  Obx(() => ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kBlue,
                          foregroundColor: kWhite,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        ),
                        icon: widget.controller.isSaving.value || _busyPrinting
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: kWhite))
                            : const Icon(Icons.save_rounded, size: 18),
                        label: const Text('Save Order', style: TextStyle(fontWeight: FontWeight.w600)),
                        onPressed: widget.controller.isSaving.value || _busyPrinting ? null : _save,
                      )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _TotalRow(String label, String value, {Color? color, bool bold = false, bool large = false}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(color: kTextGray, fontSize: large ? 14 : 13, fontWeight: bold ? FontWeight.w700 : FontWeight.normal)),
        Text(value, style: TextStyle(color: color ?? (bold ? kTextDark : kTextGray), fontSize: large ? 16 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
      ],
    ),
  );
}

// ─── Product Block (tappable card with inline typable − qty + / F-H-Q) ────────
class _ProductBlock extends StatelessWidget {
  final Product product;
  final double qtyInOrder;
  final VoidCallback onTap;
  final VoidCallback onDecrease;
  final ValueChanged<double> onSetQty;
  const _ProductBlock({
    required this.product,
    required this.qtyInOrder,
    required this.onTap,
    required this.onDecrease,
    required this.onSetQty,
  });

  @override
  Widget build(BuildContext context) {
    final inOrder = qtyInOrder > 0;
    final isPortion = PortionHelper.isPortionProduct(product);
    return Container(
      width: isPortion ? 166 : 154,
      height: 98,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: inOrder ? kBlue.withOpacity(0.10) : kWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: inOrder ? kBlue : kBgGray, width: inOrder ? 1.5 : 1),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: InkWell(
        // Tapping anywhere else on the card (when not yet ordered) still adds it.
        onTap: inOrder ? null : onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kTextDark),
                  ),
                ),
                if (isPortion) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: kOrange.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Text(
                      'F/H/Q',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: kOrange),
                    ),
                  ),
                ],
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    product.hasPortionPrices && !inOrder
                        ? 'Q₹${product.effectiveQuarterPrice.toStringAsFixed(0)} H₹${product.effectiveHalfPrice.toStringAsFixed(0)} F₹${product.effectiveFullPrice.toStringAsFixed(0)}'
                        : '₹${(inOrder && product.hasPortionPrices ? PortionHelper.calculatePortionTotal(product, qtyInOrder) : product.price).toStringAsFixed(0)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: product.hasPortionPrices && !inOrder ? 10 : 12,
                      color: kDarkBlue,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!inOrder)
                  InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(20),
                    child: const Icon(Icons.add_circle_rounded, color: kGreen, size: 20),
                  )
                else
                  InlineQtyControl(
                    qty: qtyInOrder,
                    isPortion: isPortion,
                    accentColor: kBlue,
                    inputWidth: isPortion ? 44 : 36,
                    onDecrease: onDecrease,
                    onIncrease: onTap,
                    onSetQty: onSetQty,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Order Item Row ────────────────────────────────────────────────────────────
class _OrderItemRow extends StatefulWidget {
  final OrderItem item;
  final Function(OrderItem) onChanged;
  final VoidCallback onDelete;
  const _OrderItemRow({super.key, required this.item, required this.onChanged, required this.onDelete});

  @override
  State<_OrderItemRow> createState() => _OrderItemRowState();
}

class _OrderItemRowState extends State<_OrderItemRow> {
  late TextEditingController _nameCtrl;
  late TextEditingController _qtyCtrl;
  late TextEditingController _rateCtrl;
  late FocusNode _qtyFocus;

  bool get _isPortion => PortionHelper.isPortionItemByName(_nameCtrl.text);

  String _fmtQty(double q) =>
      PortionHelper.formatQtyForItem(_nameCtrl.text, q, forcePortion: _isPortion);

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.item.name);
    _qtyCtrl = TextEditingController(text: _fmtQty(widget.item.qty));
    _rateCtrl = TextEditingController(text: widget.item.rate == 0 ? '' : widget.item.rate.toStringAsFixed(0));
    _qtyFocus = FocusNode()..addListener(_onQtyFocusChange);
  }

  void _onQtyFocusChange() {
    if (_qtyFocus.hasFocus) {
      _qtyCtrl.selection = TextSelection(baseOffset: 0, extentOffset: _qtyCtrl.text.length);
    } else {
      final parsed = PortionHelper.parseQtyInput(_qtyCtrl.text, allowFHQ: _isPortion);
      final normalized = _fmtQty(parsed != null && parsed > 0 ? parsed : widget.item.qty);
      if (_qtyCtrl.text != normalized) {
        _qtyCtrl.text = normalized;
      }
    }
  }

  @override
  void didUpdateWidget(covariant _OrderItemRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the text fields in sync if the item was updated from outside
    // (e.g. tapping the same product block again bumps qty).
    if (oldWidget.item != widget.item) {
      if (_nameCtrl.text != widget.item.name) _nameCtrl.text = widget.item.name;
      if (!_qtyFocus.hasFocus) {
        final newQty = _fmtQty(widget.item.qty);
        if (_qtyCtrl.text != newQty) _qtyCtrl.text = newQty;
      }
      final newRate = widget.item.rate == 0 ? '' : widget.item.rate.toStringAsFixed(0);
      if (_rateCtrl.text != newRate) _rateCtrl.text = newRate;
    }
  }

  @override
  void dispose() {
    _qtyFocus.removeListener(_onQtyFocusChange);
    _qtyFocus.dispose();
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  void _notify({bool qtyChanged = false}) {
    final parsedQty = PortionHelper.parseQtyInput(_qtyCtrl.text, allowFHQ: _isPortion);
    final effectiveQty = (parsedQty != null && parsedQty > 0) ? parsedQty : widget.item.qty;
    double rate = double.tryParse(_rateCtrl.text) ?? 0;
    if (qtyChanged) {
      final prod = PortionHelper.findProductByName(_nameCtrl.text);
      if (prod != null && prod.hasPortionPrices) {
        rate = PortionHelper.effectiveRateForQty(prod, effectiveQty);
        _rateCtrl.text = rate.toStringAsFixed(0);
      }
    }
    widget.onChanged(OrderItem(
      name: _nameCtrl.text,
      qty: effectiveQty,
      rate: rate,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isPortion = _isPortion;
    final parsedQty = PortionHelper.parseQtyInput(_qtyCtrl.text, allowFHQ: isPortion) ?? widget.item.qty;
    final prod = PortionHelper.findProductByName(_nameCtrl.text);
    final total = (prod != null && prod.hasPortionPrices)
        ? PortionHelper.calculatePortionTotal(prod, parsedQty)
        : parsedQty * (double.tryParse(_rateCtrl.text) ?? 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: TextField(controller: _nameCtrl, onChanged: (_) => _notify(), decoration: _inputDec('Item name'), style: const TextStyle(fontSize: 13)),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 70,
            child: TextField(
              controller: _qtyCtrl,
              focusNode: _qtyFocus,
              onChanged: (_) { _notify(qtyChanged: true); setState(() {}); },
              decoration: _inputDec(isPortion ? 'Q/H/F' : '1'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              keyboardType: isPortion
                  ? TextInputType.text
                  : const TextInputType.numberWithOptions(decimal: true),
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  isPortion ? RegExp(r'[0-9fFhHqQ+\s]') : RegExp(r'^\d*\.?\d*'),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 90,
            child: TextField(
              controller: _rateCtrl,
              onChanged: (_) { _notify(); setState(() {}); },
              decoration: _inputDec('0.00'),
              style: const TextStyle(fontSize: 13),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 90,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(color: kLightBlue, borderRadius: BorderRadius.circular(10)),
              child: Text('₹${total.toStringAsFixed(0)}', style: const TextStyle(color: kDarkBlue, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 32,
            child: IconButton(
              onPressed: widget.onDelete,
              icon: const Icon(Icons.remove_circle_rounded, color: kRed, size: 20),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDec(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: kTextGray, fontSize: 12),
    filled: true,
    fillColor: kBgGray,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
  );
}

// ─── Field Helper ─────────────────────────────────────────────────────────────
Widget _Field(String label, TextEditingController ctrl, {
  String hint = '',
  TextInputType keyboardType = TextInputType.text,
  Function(String)? onChanged,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: kTextGray, fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      TextField(
        controller: ctrl,
        keyboardType: keyboardType,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: kTextGray, fontSize: 13),
          filled: true,
          fillColor: kBgGray,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: kBlue, width: 1.5)),
        ),
      ),
    ],
  );
}