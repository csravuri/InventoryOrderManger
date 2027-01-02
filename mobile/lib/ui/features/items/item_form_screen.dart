import 'dart:io';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/app_constants.dart';
import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../data/services/image_service.dart';
import '../../../domain/models/item_models.dart';
import '../../../domain/models/shop_models.dart';
import '../../core/app_theme.dart';
import 'item_image_preview.dart';
import 'square_camera_screen.dart';

const _uuid = Uuid();

class _PackDraft {
  _PackDraft({
    required this.id,
    required this.uomId,
    required String packQty,
    required String priceRupees,
  })  : qtyCtrl = TextEditingController(text: packQty),
        priceCtrl = TextEditingController(text: priceRupees);

  final String id;
  String uomId;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;

  void dispose() {
    qtyCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _ConvDraft {
  _ConvDraft({
    required this.id,
    required this.uomId,
    required String factor,
  }) : factorCtrl = TextEditingController(text: factor);

  final String id;
  String uomId;
  final TextEditingController factorCtrl;

  void dispose() {
    factorCtrl.dispose();
  }
}

class ItemFormScreen extends StatefulWidget {
  const ItemFormScreen({super.key, required this.appState, this.existing});

  final AppState appState;
  final ItemSummary? existing;

  @override
  State<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends State<ItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  final _imageService = ImageService();

  List<Uom> _uoms = [];
  String? _baseUomId;
  bool _isActive = true;
  String? _imagePath;
  File? _pendingPhoto;
  final List<_ConvDraft> _convs = [];
  final List<_PackDraft> _packs = [];
  _PackDraft? _primaryPack;
  bool _loading = true;
  bool _saving = false;
  late String _itemId;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _descCtrl.dispose();
    _stockCtrl.dispose();
    for (final c in _convs) {
      c.dispose();
    }
    for (final p in _packs) {
      p.dispose();
    }
    if (_primaryPack != null && !_packs.contains(_primaryPack)) {
      _primaryPack!.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    final shop = widget.appState.activeShop!;
    await widget.appState.repository.seedDefaultUomsIfEmpty(
      shop.id,
      queue: !widget.appState.isDemoMode,
    );
    final uoms = await widget.appState.repository.getUoms(shop.id);
    final existing = widget.existing;
    if (existing != null) {
      _itemId = existing.item.id;
      _nameCtrl.text = existing.item.name;
      _skuCtrl.text = existing.item.skuCode;
      _descCtrl.text = existing.item.description ?? '';
      _baseUomId = existing.item.baseUomId;
      _isActive = existing.item.isActive;
      _imagePath = existing.item.imagePath;
      _stockCtrl.text = existing.stockBase.toString();
      for (final c in existing.conversions) {
        _convs.add(
          _ConvDraft(
            id: c.id,
            uomId: c.uomId,
            factor: c.factorToBase.toString(),
          ),
        );
      }
      for (final p in existing.pricePacks) {
        final draft = _PackDraft(
          id: p.id,
          uomId: p.uomId,
          packQty: p.packQty.toString(),
          priceRupees: paiseToInputString(p.pricePaise),
        );
        _packs.add(draft);
        if (_primaryPack == null && p.uomId == _baseUomId && p.packQty == 1) {
          _primaryPack = draft;
        }
      }
      if (_primaryPack == null && _baseUomId != null) {
        _primaryPack = _PackDraft(
          id: _uuid.v4(),
          uomId: _baseUomId!,
          packQty: '1',
          priceRupees: '',
        );
      }
    } else {
      _itemId = _uuid.v4();
      _skuCtrl.text =
          await widget.appState.repository.generateNextSkuCode(shop.id);
      _baseUomId = uoms.firstWhere((u) => u.code == 'PCS', orElse: () => uoms.first).id;
      _stockCtrl.text = '0';
      _primaryPack = _PackDraft(
        id: _uuid.v4(),
        uomId: _baseUomId!,
        packQty: '1',
        priceRupees: '',
      );
      _packs.add(_primaryPack!);
    }

    if (!mounted) return;
    setState(() {
      _uoms = uoms;
      _loading = false;
    });
  }

  Future<void> _pickPhoto(bool fromCamera) async {
    File? processed;
    try {
      if (fromCamera) {
        final raw = await SquareCameraScreen.capture(context);
        if (raw == null || !mounted) return;
        processed = await _imageService.cropCenterSquareAndCompressToWebp(raw);
      } else {
        processed = await _imageService.pickAndCropGalleryPhoto();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not process photo: $e')),
        );
      }
      return;
    }

    if (processed == null || !mounted) return;
    final kb = (await processed.length() / 1024).round();
    if (!mounted) return;
    setState(() {
      _pendingPhoto = processed;
      _imagePath = processed!.path;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Photo ready ($kb KB · WebP)')),
    );
  }

  int _factorForUom(String uomId) {
    if (uomId == _baseUomId) return 1;
    final match = _convs.where((c) => c.uomId == uomId);
    if (match.isEmpty) return 1;
    return int.tryParse(match.first.factorCtrl.text.trim()) ?? 1;
  }

  String get _baseUomCode {
    if (_baseUomId == null || _uoms.isEmpty) return 'unit';
    final match = _uoms.where((u) => u.id == _baseUomId);
    return match.isEmpty ? 'unit' : match.first.code;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final shop = widget.appState.activeShop!;
    final name = _nameCtrl.text.trim();
    final sku = _skuCtrl.text.trim().toUpperCase();
    if (name.isEmpty || sku.isEmpty || _baseUomId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Item name, SKU code, and base UOM are required.')),
      );
      return;
    }

    final allPacks = List<_PackDraft>.from(_packs);
    if (_primaryPack != null &&
        !allPacks.contains(_primaryPack) &&
        _primaryPack!.priceCtrl.text.trim().isNotEmpty) {
      allPacks.insert(0, _primaryPack!);
    }

    final conversions = <ItemUomConversion>[];
    for (final c in _convs) {
      final factor = int.tryParse(c.factorCtrl.text.trim());
      if (factor == null || factor <= 0 || c.uomId == _baseUomId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Conversion factors must be positive whole numbers for non-base UOMs.')),
        );
        return;
      }
      conversions.add(
        ItemUomConversion(
          id: c.id,
          shopId: shop.id,
          itemId: _itemId,
          uomId: c.uomId,
          factorToBase: factor,
        ),
      );
    }

    final packs = <PricePack>[];
    for (final p in allPacks) {
      final qty = int.tryParse(p.qtyCtrl.text.trim());
      final pricePaise = parseRupeesToPaise(p.priceCtrl.text);
      if (qty == null || qty <= 0 || pricePaise == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Each price pack needs a positive qty and valid ₹ price.')),
        );
        return;
      }
      final baseQty = qty * _factorForUom(p.uomId);
      packs.add(
        PricePack(
          id: p.id,
          shopId: shop.id,
          itemId: _itemId,
          uomId: p.uomId,
          packQty: qty,
          baseQty: baseQty,
          pricePaise: pricePaise,
        ),
      );
    }

    setState(() => _saving = true);
    try {
      String? finalImage = _imagePath;
      if (_pendingPhoto != null) {
        finalImage = await _imageService.saveOrUploadItemPhoto(
          file: _pendingPhoto!,
          shopId: shop.id,
          itemId: _itemId,
          isDemoMode: widget.appState.isDemoMode,
        );
      }

      final stockVal = int.tryParse(_stockCtrl.text.trim());
      final item = Item(
        id: _itemId,
        shopId: shop.id,
        skuCode: sku,
        name: name,
        description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        baseUomId: _baseUomId!,
        imagePath: finalImage,
        latestPurchaseCostPaise: widget.existing?.item.latestPurchaseCostPaise,
        latestPurchaseAt: widget.existing?.item.latestPurchaseAt,
        isActive: _isActive,
      );

      await widget.appState.repository.saveItemWithConfig(
        item: item,
        conversions: conversions,
        pricePacks: packs,
        initialStockOverride: stockVal,
        previousStockBase: widget.existing?.stockBase ?? 0,
        deviceId: widget.appState.deviceId,
        queue: !widget.appState.isDemoMode,
      );
      await widget.appState.markDataChanged();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save item: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final primaryPackRequired =
        !isEdit || (_primaryPack != null && _packs.contains(_primaryPack));
    final extraPacks = _packs.where((p) => !identical(p, _primaryPack)).toList();

    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit Item' : 'New Item')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                Center(
                  child: GestureDetector(
                    onTap: () {
                      showModalBottomSheet<void>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                leading: const Icon(Icons.camera_alt_outlined),
                                title: const Text('Take Photo'),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _pickPhoto(true);
                                },
                              ),
                              ListTile(
                                leading: const Icon(Icons.photo_library_outlined),
                                title: const Text('Choose from Gallery'),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _pickPhoto(false);
                                },
                              ),
                              if (_imagePath != null)
                                ListTile(
                                  leading: const Icon(Icons.zoom_in_outlined),
                                  title: const Text('View Full Photo'),
                                  onTap: () {
                                    final path = _imagePath!;
                                    final title = _nameCtrl.text.trim().isEmpty
                                        ? 'Product Photo'
                                        : _nameCtrl.text.trim();
                                    Navigator.pop(ctx);
                                    ItemImagePreviewScreen.open(
                                      context,
                                      title: title,
                                      imagePath: path,
                                    );
                                  },
                                ),
                              if (_imagePath != null)
                                ListTile(
                                  leading: const Icon(Icons.delete_outline,
                                      color: AppTheme.danger),
                                  title: const Text('Remove Photo'),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    setState(() {
                                      _pendingPhoto = null;
                                      _imagePath = null;
                                    });
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: _pendingPhoto != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.file(_pendingPhoto!, fit: BoxFit.cover),
                            )
                          : (_imagePath != null && _imagePath!.startsWith('http'))
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: Image.network(_imagePath!, fit: BoxFit.cover),
                                )
                              : (_imagePath != null && File(_imagePath!).existsSync())
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(16),
                                      child: Image.file(File(_imagePath!), fit: BoxFit.cover),
                                    )
                                  : const Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.add_a_photo_outlined, size: 28),
                                        SizedBox(height: 4),
                                        Text('Photo', style: TextStyle(fontSize: 11)),
                                      ],
                                    ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameCtrl,
                  autofocus: !isEdit,
                  maxLength: AppLimits.itemNameMax,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Item Name *',
                    hintText: 'e.g. Parle-G Biscuit',
                    counterText: '',
                  ),
                  validator: (v) {
                    if ((v?.trim() ?? '').isEmpty) {
                      return 'Item name is required.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                if (_primaryPack != null) ...[
                  TextFormField(
                    controller: _primaryPack!.priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: primaryPackRequired
                          ? 'Selling Price per 1 $_baseUomCode (₹) *'
                          : 'Selling Price per 1 $_baseUomCode (₹) (optional)',
                      prefixText: '₹',
                      hintText: 'e.g. 20',
                    ),
                    validator: (v) {
                      final raw = v?.trim() ?? '';
                      if (raw.isEmpty) {
                        return primaryPackRequired
                            ? 'Selling price is required.'
                            : null;
                      }
                      if (parseRupeesToPaise(raw) == null) {
                        return 'Enter a valid selling price.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _skuCtrl,
                        maxLength: AppLimits.skuCodeMax,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'SKU Code *',
                          counterText: '',
                        ),
                        validator: (v) {
                          if ((v?.trim() ?? '').isEmpty) {
                            return 'SKU code is required.';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _baseUomId,
                        decoration: const InputDecoration(labelText: 'Base UOM *'),
                        items: _uoms
                            .map((u) => DropdownMenuItem(
                                  value: u.id,
                                  child: Text('${u.code} (${u.name})'),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() {
                          _baseUomId = v;
                          if (v != null && _primaryPack != null) {
                            _primaryPack!.uomId = v;
                          }
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(labelText: 'Description (optional)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _stockCtrl,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  decoration: InputDecoration(
                    labelText: isEdit
                        ? 'Current Stock (change creates audit adjustment)'
                        : 'Opening Stock (base UOM)',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active (visible in Counter Sale)'),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    const Text(
                      'UOM Conversions',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                      onPressed: () {
                        final alt = _uoms.firstWhere(
                          (u) => u.id != _baseUomId,
                          orElse: () => _uoms.first,
                        );
                        setState(() {
                          _convs.add(
                            _ConvDraft(id: _uuid.v4(), uomId: alt.id, factor: '12'),
                          );
                        });
                      },
                    ),
                  ],
                ),
                ..._convs.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final c = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: c.uomId,
                            decoration: const InputDecoration(labelText: '1 UOM'),
                            items: _uoms
                                .where((u) => u.id != _baseUomId)
                                .map((u) => DropdownMenuItem(
                                      value: u.id,
                                      child: Text(u.code),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => c.uomId = v);
                            },
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Text('='),
                        ),
                        SizedBox(
                          width: 100,
                          child: TextField(
                            controller: c.factorCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Base qty'),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: AppTheme.danger),
                          onPressed: () => setState(() {
                            _convs.removeAt(idx).dispose();
                          }),
                        ),
                      ],
                    ),
                  );
                }),
                const Divider(height: 24),
                Row(
                  children: [
                    const Text(
                      'Extra Pack Prices (Optional)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                      onPressed: () {
                        setState(() {
                          _packs.add(
                            _PackDraft(
                              id: _uuid.v4(),
                              uomId: _baseUomId!,
                              packQty: '',
                              priceRupees: '',
                            ),
                          );
                        });
                      },
                    ),
                  ],
                ),
                const Text(
                  'Example: 3 PCS = ₹50, 5 PCS = ₹80. Billing automatically picks the cheapest pack combo.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 10),
                ...extraPacks.map((p) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 72,
                          child: TextField(
                            controller: p.qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Qty'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: p.uomId,
                            decoration: const InputDecoration(labelText: 'UOM'),
                            items: _uoms
                                .map((u) => DropdownMenuItem(
                                      value: u.id,
                                      child: Text(u.code),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => p.uomId = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: p.priceCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Pack ₹',
                              prefixText: '₹',
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: AppTheme.danger),
                          onPressed: () => setState(() {
                            _packs.remove(p);
                            p.dispose();
                          }),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save Item'),
                ),
                ],
              ),
            ),
    );
  }
}
