import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';
import 'package:uuid/uuid.dart';

/// Los productos de la empresa que todavía no están en [items], por nombre.
List<Product> productsMissingFrom(
  List<InventoryItem> items,
  List<Product> catalog,
) {
  final present = {for (final item in items) item.productId};
  return [
    for (final product in catalog)
      if (!present.contains(product.id)) product,
  ]..sort((a, b) =>
      InventoryQuery.fold(a.name).compareTo(InventoryQuery.fold(b.name)));
}

/// Artículo nuevo de [product] para un local. [example] es el mismo producto en
/// otro local: de ahí salen el tipo y la unidad, que el catálogo no guarda. La
/// ubicación, los mínimos y el precio son de cada local: no se copian de él.
InventoryItem itemFromCatalog(
  Product product, {
  required double quantity,
  String? locationId,
  String? categoryId,
  InventoryItem? example,
}) {
  final type = example?.itemType ?? ItemType.consumable;
  return InventoryItem(
    id: const Uuid().v4(),
    productId: product.id,
    productName: product.name,
    productImageUrl: product.imageUrl,
    productBarcode: product.barcode,
    productUnit: product.unit,
    quantity: quantity,
    inventoryUnit: example?.inventoryUnit ?? product.unit,
    conversionFactorToProductUnit: example?.conversionFactorToProductUnit,
    minimumStockLevel: 0,
    locationId: locationId,
    categoryId: categoryId,
    itemType: type,
    equipmentStatus: type == ItemType.equipment || type == ItemType.utensil
        ? EquipmentStatus.available
        : null,
    onShoppingList: false,
    lastUpdated: Timestamp.now(),
  );
}
