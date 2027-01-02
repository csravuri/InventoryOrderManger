import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/item_models.dart';
import '../../core/app_theme.dart';
import 'item_form_screen.dart';
import 'item_image_preview.dart';

class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  final _searchCtrl = TextEditingController();
  List<ItemSummary> _items = [];
  bool _showInactive = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ItemsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final items = await widget.appState.repository.getItemSummaries(
      shop.id,
      includeInactive: _showInactive,
    );
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _openForm([ItemSummary? summary]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ItemFormScreen(
          appState: widget.appState,
          existing: summary,
        ),
      ),
    );
    if (saved == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _items.where((s) {
      if (!_showInactive && !s.item.isActive) return false;
      if (q.isEmpty) return true;
      return s.item.name.toLowerCase().contains(q) ||
          s.item.skuCode.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Search name or SKU...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Inactive'),
                  selected: _showInactive,
                  onSelected: (v) {
                    setState(() => _showInactive = v);
                    _load();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No items yet. Tap + Add Item.',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final s = filtered[idx];
                          return _ItemCard(
                            summary: s,
                            onTap: () => _openForm(s),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add Item'),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.summary, required this.onTap});

  final ItemSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final item = summary.item;
    final img = item.imagePath;
    final hasImage = img != null &&
        img.isNotEmpty &&
        (img.startsWith('http') || File(img).existsSync());
    Widget thumb = Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.inventory_2_outlined, color: AppTheme.primary),
    );
    if (img != null && img.isNotEmpty) {
      if (img.startsWith('http')) {
        thumb = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            img,
            width: 52,
            height: 52,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => thumb,
          ),
        );
      } else if (File(img).existsSync()) {
        thumb = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(
            File(img),
            width: 52,
            height: 52,
            fit: BoxFit.cover,
          ),
        );
      }
    }

    if (hasImage) {
      thumb = GestureDetector(
        onTap: () => ItemImagePreviewScreen.open(
          context,
          title: item.name,
          imagePath: img,
        ),
        child: Stack(
          children: [
            thumb,
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.zoom_in,
                  size: 12,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              thumb,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!item.isActive)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'INACTIVE',
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.skuCode,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _Badge(
                          text: 'Stock: ${summary.stockBase} ${summary.baseUomCode}',
                          color: summary.isNegativeStock
                              ? AppTheme.danger
                              : AppTheme.primary,
                        ),
                        ...summary.pricePacks.take(3).map(
                              (p) => _Badge(
                                text: '${p.baseQty} ${summary.baseUomCode} = ${formatInr(p.pricePaise)}',
                                color: Colors.grey.shade800,
                              ),
                            ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
