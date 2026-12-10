import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:test_bill/controller/product_controller.dart';
import 'package:test_bill/core/utils/portion_helper.dart';
import 'package:test_bill/models/bill_model.dart';
import 'package:test_bill/models/product_model.dart';
import 'package:test_bill/models/table_model.dart';
import 'package:test_bill/service/api_service.dart';
import 'package:test_bill/service/print_service.dart';
import 'package:test_bill/theme/colors.dart';
import 'package:test_bill/view/widgets/bill_receipt_preview.dart';
import 'package:test_bill/view/widgets/inline_qty_control.dart';

/// Delivery Order & Bill builder: mirrors Takeout Bill speed (tappable product
/// cards with Mandi Q/H/F typable pricing + live Receipt/KOT preview), plus
/// customer phone, delivery address, rider/partner, delivery charge, and COD/paid mode.
class DeliveryBillDialog extends StatefulWidget {
  final VoidCallback? onOrderCreated;
  const DeliveryBillDialog({super.key, this.onOrderCreated});

  @override
  State<DeliveryBillDialog> createState() => _DeliveryBillDialogState();
}

class _DeliveryBillDialogState extends State<DeliveryBillDialog> {
  final ProductController _productController = Get.find<ProductController>();
  final TextEditingController _productSearchCtrl = TextEditingController();
  final TextEditingController _customerNameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _addressCtrl = TextEditingController();
  final TextEditingController _partnerCtrl = TextEditingController(text: 'Own Rider');
  final TextEditingController _deliveryChargeCtrl = TextEditingController(text: '0');

  String _productQuery = '';
  String _selectedCategory = 'All';
  String _paymentMethod = 'cash'; // 'cash', 'upi', 'card', 'pending' (COD unpaid)

  List<OrderItem> _items = [];
  Bill? _generatedBill;
  bool _previewKOT = false;
  bool _busyPrinting = false;

  static const _quickPartners = ['Own Rider', 'Swiggy', 'Zomato', 'Pickup/Other'];

  @override
  void initState() {
    super.initState();
    if (_productController.products.isEmpty) {
      _productController.fetchProducts();
    }
  }

  @override
  void dispose() {
    _productSearchCtrl.dispose();
    _customerNameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _partnerCtrl.dispose();
    _deliveryChargeCtrl.dispose();
    super.dispose();
  }

  double get _deliveryCharge =>
      (double.tryParse(_deliveryChargeCtrl.text.trim()) ?? 0).clamp(0, double.infinity);

  double get _itemsSubtotal => _items.fold(0, (s, i) => s + i.total);
  double get _grandTotal => _itemsSubtotal + _deliveryCharge;

  List<OrderItem> get _previewItems {
    final list = List<OrderItem>.from(_items);
    if (_deliveryCharge > 0) {
      list.add(OrderItem(name: 'Delivery Charge', qty: 1, rate: _deliveryCharge));
    }
    return list;
  }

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
    });
  }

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
    });
  }

  void _resetForNewOrder() {
    setState(() {
      _items = [];
      _generatedBill = null;
      _customerNameCtrl.clear();
      _phoneCtrl.clear();
      _addressCtrl.clear();
      _deliveryChargeCtrl.text = '0';
    });
  }

  Future<Bill?> _createDeliveryBill(List<OrderItem> validItems) async {
    try {
      final payloadItems = validItems
          .map((i) => {'name': i.name, 'qty': i.qty, 'rate': i.rate})
          .toList();
      if (_deliveryCharge > 0) {
        payloadItems.add({
          'name': 'Delivery Charge',
          'qty': 1.0,
          'rate': _deliveryCharge,
        });
      }

      final isUnpaid = _paymentMethod == 'pending';
      final data = await ApiService.instance.createDirectBill(
        items: payloadItems,
        customerName: _customerNameCtrl.text.trim().isEmpty
            ? 'Delivery Customer'
            : _customerNameCtrl.text.trim(),
        source: 'delivery',
        deliveryPhone: _phoneCtrl.text.trim(),
        deliveryAddress: _addressCtrl.text.trim(),
        deliveryPartner: _partnerCtrl.text.trim(),
        deliveryCharge: _deliveryCharge,
        deliveryStatus: 'preparing',
        paymentMethod: _paymentMethod,
        status: isUnpaid ? 'unpaid' : 'paid',
      );
      final bill = Bill.fromJson(data);
      // Ensure local print copy has delivery fields even if hosted backend isn't updated yet
      final enriched = Bill(
        id: bill.id,
        billNumber: bill.billNumber,
        source: 'delivery',
        tableId: bill.tableId,
        customerName: bill.customerName ?? (_customerNameCtrl.text.trim().isEmpty ? null : _customerNameCtrl.text.trim()),
        deliveryPhone: bill.deliveryPhone ?? (_phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim()),
        deliveryAddress: bill.deliveryAddress ?? (_addressCtrl.text.trim().isEmpty ? null : _addressCtrl.text.trim()),
        deliveryPartner: bill.deliveryPartner ?? (_partnerCtrl.text.trim().isEmpty ? null : _partnerCtrl.text.trim()),
        deliveryCharge: bill.deliveryCharge > 0 ? bill.deliveryCharge : _deliveryCharge,
        deliveryStatus: bill.deliveryStatus ?? 'preparing',
        waiter: bill.waiter,
        items: bill.items,
        subtotal: bill.subtotal,
        taxRate: bill.taxRate,
        taxAmount: bill.taxAmount,
        discount: bill.discount,
        grandTotal: bill.grandTotal,
        paymentMethod: bill.paymentMethod,
        status: bill.status,
        createdAt: bill.createdAt,
        paidAt: bill.paidAt,
      );
      widget.onOrderCreated?.call();
      return enriched;
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
      return null;
    }
  }

  List<OrderItem>? _validateBeforeAction() {
    final validItems = _items
        .where((i) => i.name.trim().isNotEmpty && i.qty > 0)
        .toList();
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one item'), backgroundColor: kRed),
      );
      return null;
    }
    return validItems;
  }

  Future<void> _handleSaveOnly() async {
    final validItems = _validateBeforeAction();
    if (validItems == null) return;

    setState(() => _busyPrinting = true);
    try {
      final bill = _generatedBill ?? await _createDeliveryBill(validItems);
      if (bill != null && mounted) {
        _resetForNewOrder();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delivery Order #${bill.billNumber} saved!'),
            backgroundColor: kGreen,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  Future<void> _handlePrintKOT() async {
    final validItems = _validateBeforeAction();
    if (validItems == null) return;

    setState(() => _busyPrinting = true);
    try {
      final bill = _generatedBill ?? await _createDeliveryBill(validItems);
      if (bill != null) {
        _generatedBill = bill;
        await PrintService.instance.printKitchenBill(bill);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Delivery KOT sent to printer'),
              backgroundColor: kGreen,
            ),
          );
        }
      }
    } on PrintException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: kRed),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  Future<void> _handlePrintBill() async {
    final validItems = _validateBeforeAction();
    if (validItems == null) return;

    setState(() => _busyPrinting = true);
    try {
      final bill = _generatedBill ?? await _createDeliveryBill(validItems);
      if (bill != null) {
        _generatedBill = bill;
        await PrintService.instance.printBill(bill);
        _resetForNewOrder();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Delivery Bill #${bill.billNumber} printed!'),
              backgroundColor: kGreen,
            ),
          );
        }
      }
    } on PrintException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: kRed),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  Future<void> _handleKOTAndBill() async {
    final validItems = _validateBeforeAction();
    if (validItems == null) return;

    setState(() => _busyPrinting = true);
    try {
      final bill = _generatedBill ?? await _createDeliveryBill(validItems);
      if (bill != null) {
        _generatedBill = bill;
        await PrintService.instance.printBillWithKOT(bill);
        _resetForNewOrder();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Delivery KOT & Bill #${bill.billNumber} printed!'),
              backgroundColor: kGreen,
            ),
          );
        }
      }
    } on PrintException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: kRed),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: kRed),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPrinting = false);
    }
  }

  InputDecoration _fieldDec(String hint, {IconData? icon}) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: kTextGray, fontSize: 12.5),
        prefixIcon: icon != null ? Icon(icon, color: kTextGray, size: 17) : null,
        filled: true,
        fillColor: kBgGray,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 1180,
        height: MediaQuery.of(context).size.height * 0.90,
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: const BoxDecoration(
                color: kTeal,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.delivery_dining_rounded, color: kWhite, size: 24),
                  const SizedBox(width: 10),
                  const Text(
                    'New Delivery Order',
                    style: TextStyle(color: kWhite, fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: kWhite),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Delivery Details + Catalog + Bill Lines
                    Expanded(
                      flex: 6,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Delivery Customer & Address Strip
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Customer Name', style: TextStyle(color: kTextGray, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 5),
                                      TextField(
                                        controller: _customerNameCtrl,
                                        onChanged: (_) => setState(() {}),
                                        decoration: _fieldDec('e.g. Rahul', icon: Icons.person_outline_rounded),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Phone Number', style: TextStyle(color: kTextGray, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 5),
                                      TextField(
                                        controller: _phoneCtrl,
                                        keyboardType: TextInputType.phone,
                                        onChanged: (_) => setState(() {}),
                                        decoration: _fieldDec('e.g. 9876543210', icon: Icons.phone_rounded),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SizedBox(
                                  width: 120,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Delivery Fee (₹)', style: TextStyle(color: kTextGray, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 5),
                                      TextField(
                                        controller: _deliveryChargeCtrl,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                        onChanged: (_) => setState(() {}),
                                        decoration: _fieldDec('0'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Delivery Address', style: TextStyle(color: kTextGray, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 5),
                                      TextField(
                                        controller: _addressCtrl,
                                        onChanged: (_) => setState(() {}),
                                        decoration: _fieldDec('House / Street / Landmark...', icon: Icons.location_on_outlined),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Rider / Partner', style: TextStyle(color: kTextGray, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 5),
                                      TextField(
                                        controller: _partnerCtrl,
                                        onChanged: (_) => setState(() {}),
                                        decoration: _fieldDec('Own Rider / Swiggy / Zomato', icon: Icons.two_wheeler_rounded),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            // Quick Rider Chips + Payment Method Chips
                            Row(
                              children: [
                                Wrap(
                                  spacing: 6,
                                  children: _quickPartners.map((p) {
                                    final active = _partnerCtrl.text.trim().toLowerCase() == p.toLowerCase();
                                    return ChoiceChip(
                                      label: Text(p, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? kWhite : kTextDark)),
                                      selected: active,
                                      selectedColor: kTeal,
                                      backgroundColor: kBgGray,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) => setState(() => _partnerCtrl.text = p),
                                    );
                                  }).toList(),
                                ),
                                const Spacer(),
                                DropdownButtonHideUnderline(
                                  child: Container(
                                    height: 34,
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    decoration: BoxDecoration(color: kBgGray, borderRadius: BorderRadius.circular(8)),
                                    child: DropdownButton<String>(
                                      value: _paymentMethod,
                                      items: const [
                                        DropdownMenuItem(value: 'cash', child: Text('Paid: Cash', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                                        DropdownMenuItem(value: 'upi', child: Text('Paid: UPI', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                                        DropdownMenuItem(value: 'card', child: Text('Paid: Card', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                                        DropdownMenuItem(value: 'pending', child: Text('COD / Unpaid', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kOrange))),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) setState(() => _paymentMethod = v);
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 16),
                            const Text('Order Items', style: TextStyle(fontWeight: FontWeight.w700, color: kTextDark, fontSize: 14)),
                            const SizedBox(height: 8),

                            // Search products
                            TextField(
                              controller: _productSearchCtrl,
                              decoration: _fieldDec('Search products — or tap a card below...', icon: Icons.search_rounded),
                              onChanged: (v) => setState(() => _productQuery = v),
                            ),
                            const SizedBox(height: 8),

                            // Category Filter Chips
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
                                      label: Text(cat),
                                      selected: active,
                                      selectedColor: kTeal,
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

                            // Tappable Product Blocks
                            Obx(() {
                              final products = _productController.products;
                              final q = _productQuery.toLowerCase();
                              var matches = q.isEmpty
                                  ? products
                                  : products.where((p) => p.name.toLowerCase().contains(q)).toList();
                              if (_selectedCategory != 'All') {
                                matches = matches
                                    .where((p) => p.category.toLowerCase() == _selectedCategory.toLowerCase())
                                    .toList();
                              }

                              if (_productController.isLoading.value && products.isEmpty) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 24),
                                  child: Center(child: CircularProgressIndicator(color: kTeal)),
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
                                constraints: const BoxConstraints(maxHeight: 240),
                                decoration: BoxDecoration(
                                  color: kBgGray,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: SingleChildScrollView(
                                  child: Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: matches
                                        .map(
                                          (p) => _DeliveryProductBlock(
                                            product: p,
                                            qtyInOrder: _items
                                                .where((i) => i.name == p.name)
                                                .fold(0.0, (s, i) => s + i.qty),
                                            onTap: () => _addProductToOrder(p),
                                            onDecrease: () => _decreaseProductFromOrder(p),
                                            onSetQty: (q) => _setProductQty(p, q),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ),
                              );
                            }),

                            const SizedBox(height: 14),

                            // Selected Items Summary Rows
                            if (_items.isNotEmpty) ...[
                              Row(
                                children: [
                                  const Text('Order Lines', style: TextStyle(fontWeight: FontWeight.w700, color: kTextDark, fontSize: 13)),
                                  const Spacer(),
                                  Text('${_items.length} item(s)', style: const TextStyle(color: kTextGray, fontSize: 12)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ...List.generate(_items.length, (i) {
                                final it = _items[i];
                                final qtyLabel = PortionHelper.formatQtyForItem(it.name, it.qty);
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: kBgGray,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(it.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: kTextDark)),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(color: kWhite, borderRadius: BorderRadius.circular(6)),
                                        child: Text(qtyLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: kTeal)),
                                      ),
                                      const SizedBox(width: 12),
                                      SizedBox(
                                        width: 74,
                                        child: Text(
                                          '₹${it.total.toStringAsFixed(0)}',
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: kTextDark),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => setState(() => _items.removeAt(i)),
                                        icon: const Icon(Icons.remove_circle_rounded, color: kRed, size: 18),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],

                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: kTeal.withOpacity(0.10),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _deliveryCharge > 0
                                        ? 'Total (incl. ₹${_deliveryCharge.toStringAsFixed(0)} delivery fee)'
                                        : 'Delivery Order Total',
                                    style: const TextStyle(color: kTextDark, fontSize: 13.5, fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    '₹${_grandTotal.toStringAsFixed(0)}',
                                    style: const TextStyle(color: kTeal, fontSize: 18, fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(width: 18),

                    // Right Column: Live Delivery Receipt / KOT Preview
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
                                          color: !_previewKOT ? kTeal : Colors.transparent,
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
                              isDelivery: true,
                              customerName: _customerNameCtrl.text.trim(),
                              deliveryPhone: _phoneCtrl.text.trim(),
                              deliveryAddress: _addressCtrl.text.trim(),
                              deliveryPartner: _partnerCtrl.text.trim(),
                              billNumber: _generatedBill?.billNumber ?? 'DEL',
                              items: _previewItems,
                              subtotal: _grandTotal,
                              grandTotal: _grandTotal,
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

            // Footer Buttons
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  if (_items.isNotEmpty) ...[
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
                        backgroundColor: kTeal,
                        foregroundColor: kWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _busyPrinting ? null : _handleKOTAndBill,
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('KOT & Bill', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kTeal,
                        side: const BorderSide(color: kTeal),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _busyPrinting ? null : _handleSaveOnly,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: const Text('Save Only', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ],
                  const Spacer(),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeliveryProductBlock extends StatelessWidget {
  final Product product;
  final double qtyInOrder;
  final VoidCallback onTap;
  final VoidCallback onDecrease;
  final ValueChanged<double> onSetQty;

  const _DeliveryProductBlock({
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
      height: 96,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: inOrder ? kTeal.withOpacity(0.10) : kWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: inOrder ? kTeal : kBgGray, width: inOrder ? 1.5 : 1),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: InkWell(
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
                      color: kTeal.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Text(
                      'F/H/Q',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: kTeal),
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
                    accentColor: kTeal,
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
