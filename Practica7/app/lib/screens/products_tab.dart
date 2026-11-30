import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models.dart';

/// Datos capturados en el formulario de producto.
class ProductInput {
  ProductInput({required this.name, required this.quantity, required this.price});

  final String name;
  final int quantity;
  final double price;
}

class ProductsTab extends StatelessWidget {
  const ProductsTab({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Scaffold(
        body: FutureBuilder<List<Product>>(
          future: controller.repo.products(),
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text('Error al leer datos locales: ${snap.error}'));
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final items = snap.data!;
            if (items.isEmpty) {
              return const Center(child: Text('Sin productos. Usa el botón Agregar.'));
            }
            return ListView.separated(
              itemCount: items.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, i) => _ProductTile(
                product: items[i],
                onEdit: (p) => _openForm(context, existing: p),
                onDelete: (p) => _confirmDelete(context, p),
              ),
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openForm(context),
          icon: const Icon(Icons.add),
          label: const Text('Agregar'),
        ),
      ),
    );
  }

  Future<void> _openForm(BuildContext context, {Product? existing}) async {
    final input = await showDialog<ProductInput>(
      context: context,
      builder: (_) => _ProductDialog(existing: existing),
    );
    if (input == null) return;
    if (existing == null) {
      await controller.repo.createProduct(input.name, input.quantity, input.price);
    } else {
      await controller.repo.updateProduct(Product(
        id: existing.id,
        name: input.name,
        quantity: input.quantity,
        price: input.price,
      ));
    }
    await controller.afterLocalChange();
  }

  Future<void> _confirmDelete(BuildContext context, Product product) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar producto'),
        content: Text('¿Eliminar "${product.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await controller.repo.deleteProduct(product.id);
    await controller.afterLocalChange();
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.onEdit,
    required this.onDelete,
  });

  final Product product;
  final void Function(Product) onEdit;
  final void Function(Product) onDelete;

  @override
  Widget build(BuildContext context) {
    final pendingText = product.isPending ? ' · pendiente de sincronizar' : '';
    return ListTile(
      leading: Icon(product.isPending ? Icons.cloud_upload_outlined : Icons.inventory_2_outlined),
      title: Text(product.name),
      subtitle: Text(
        'Cantidad: ${product.quantity} · Precio: \$${product.price.toStringAsFixed(2)}$pendingText',
      ),
      onTap: () => onEdit(product),
      trailing: IconButton(
        tooltip: 'Eliminar',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => onDelete(product),
      ),
    );
  }
}

class _ProductDialog extends StatefulWidget {
  const _ProductDialog({this.existing});

  final Product? existing;

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _qty =
      TextEditingController(text: '${widget.existing?.quantity ?? 0}');
  late final TextEditingController _price =
      TextEditingController(text: '${widget.existing?.price ?? 0}');

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _price.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.pop(
      context,
      ProductInput(
        name: _name.text.trim(),
        quantity: int.parse(_qty.text.trim()),
        price: double.parse(_price.text.trim().replaceAll(',', '.')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'Nuevo producto' : 'Editar producto'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nombre'),
              validator: (v) {
                final t = v?.trim() ?? '';
                return (t.isEmpty || t.length > 100) ? 'Obligatorio (máx. 100)' : null;
              },
            ),
            TextFormField(
              controller: _qty,
              decoration: const InputDecoration(labelText: 'Cantidad'),
              keyboardType: TextInputType.number,
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                return (n == null || n < 0) ? 'Entero mayor o igual a 0' : null;
              },
            ),
            TextFormField(
              controller: _price,
              decoration: const InputDecoration(labelText: 'Precio'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
                return (n == null || n < 0) ? 'Número mayor o igual a 0' : null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}
