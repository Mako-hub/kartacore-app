import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/inventory_management_provider.dart';
import 'package:mi_despensa_app/providers/product_catalog_provider.dart';
import 'package:mi_despensa_app/providers/reporting_provider.dart';
import 'package:mi_despensa_app/services/firestore_service.dart';
import 'package:mi_despensa_app/utils/browser_page.dart';

/// Cierra la sesión y borra de la memoria los datos de la cuenta, para que no
/// los vea quien entre después en la misma computadora.
///
/// En la web ([forgetsDevice]) borra también la copia que queda en el
/// navegador. Si hay cambios sin enviar la conserva: se perderían, y salen
/// cuando esa persona vuelva a entrar.
Future<void> closeSession(
  BuildContext context, {
  bool forgetsDevice = kIsWeb,
  VoidCallback reload = reloadPage,
}) async {
  // Al salir la pantalla desaparece: todo se toma antes de esperar.
  final config = context.read<AppConfigProvider>();
  final inventory = context.read<InventoryManagementProvider>();
  final catalog = context.read<ProductCatalogProvider>();
  final reporting = context.read<ReportingProvider>();
  final navigator = Navigator.of(context);
  final firestore = forgetsDevice ? context.read<FirestoreService>() : null;

  // Antes de salir: después ya no se puede saber.
  final clears = firestore != null && !await firestore.hasUnsentWrites();
  await config.logout();
  // Si no se pudo salir, la cuenta sigue abierta y sus datos también.
  if (config.currentUser != null) return;
  // Se borra recién ahora: antes, la consola volvería a cargar el local.
  inventory.clear();
  catalog.clear();
  reporting.clearReports();
  if (navigator.mounted) navigator.popUntil((route) => route.isFirst);
  if (!clears) return;
  try {
    await firestore.clearLocalData();
  } catch (e) {
    // Por ejemplo, con la consola abierta en otra pestaña.
    debugPrint('Non-critical: local data not cleared: $e');
  }
  // La base de datos quedó cerrada: se abre de nuevo con la página.
  reload();
}
