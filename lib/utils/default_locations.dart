import 'package:mi_despensa_app/l10n/app_strings.dart';
import 'package:mi_despensa_app/utils/inventory_query.dart';

/// Ubicación sugerida, con el nombre en el idioma de quien la crea.
class DefaultLocationSpec {
  final String nameKey;
  final bool isColdStorage;
  final double? minTempCelsius;
  final double? maxTempCelsius;

  const DefaultLocationSpec({
    required this.nameKey,
    this.isColdStorage = false,
    this.minTempCelsius,
    this.maxTempCelsius,
  });

  String name(String lang) => AppStrings.translate(lang, nameKey);

  /// Si [other] es esta ubicación en cualquier idioma: el equipo de un local
  /// puede usar la app en varios.
  bool matches(String other) {
    final folded = InventoryQuery.fold(other.trim());
    return AppStrings.supportedCodes
        .any((lang) => InventoryQuery.fold(name(lang)) == folded);
  }
}

const fridgeLocation = DefaultLocationSpec(
  nameKey: 'loc_fridge',
  isColdStorage: true,
  minTempCelsius: 0,
  maxTempCelsius: 4,
);
const freezerLocation = DefaultLocationSpec(
  nameKey: 'loc_freezer',
  isColdStorage: true,
  minTempCelsius: -22,
  maxTempCelsius: -18,
);
const dryStorageLocation = DefaultLocationSpec(nameKey: 'loc_dry_storage');
const barLocation = DefaultLocationSpec(nameKey: 'loc_bar');
const kitchenLocation = DefaultLocationSpec(nameKey: 'loc_kitchen');

/// Se crean al declarar un local nuevo y con "Añadir sugeridas".
const List<DefaultLocationSpec> kDefaultLocationSpecs = [
  fridgeLocation,
  freezerLocation,
  dryStorageLocation,
  barLocation,
  kitchenLocation,
];
