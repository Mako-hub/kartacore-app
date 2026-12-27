# Guía de Deploy a Producción — KartaCore (Android + Firebase)

Esta guía resume los pasos exactos para llevar **KartaCore** desde el piloto interno en un restaurante/hotel hasta **Google Play Store**.

---

## 1. Desplegar reglas e índices de Firebase (obligatorio antes del piloto)

El proyecto ya incluye `firestore.rules`, `firestore.indexes.json` y `storage.rules` vinculados en `firebase.json`.

```bash
firebase login
firebase use mi-despensa-app
firebase deploy --only firestore:rules,firestore:indexes,storage
```

> Sin `firestore.indexes.json`, el **Reporte de Movimientos** y las consultas por categoría fallarán en producción con `FAILED_PRECONDITION`.

---

## 2. Configurar firma criptográfica de Release (Android)

El archivo `android/app/build.gradle.kts` ya está preparado para leer `android/key.properties` automáticamente.

1. Genera tu keystore de subida (guárdalo en un lugar seguro con backup, **nunca** lo subas a Git):
   ```bash
   keytool -genkey -v -keystore ~/mi_despensa_upload.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Crea `android/key.properties` (ignorado en `.gitignore`):
   ```properties
   storePassword=TU_PASSWORD_STORE
   keyPassword=TU_PASSWORD_KEY
   keyAlias=upload
   storeFile=/ruta/absoluta/mi_despensa_upload.jks
   ```
3. Obtén las huellas **SHA-1** y **SHA-256** y agrégalas en Firebase Console → Configuración del proyecto → App Android:
   ```bash
   keytool -list -v -keystore ~/mi_despensa_upload.jks -alias upload
   ```

---

## 3. Cambiar `applicationId` antes de subir a Google Play

Google Play Store rechaza cualquier app con prefijo `com.example.*`.

1. Elige tu ID definitivo (ej. `ch.makotech.kartacore`).
2. Actualiza `applicationId` (y `namespace`) en `android/app/build.gradle.kts` y el paquete en `android/app/src/main/kotlin/.../MainActivity.kt`.
3. Registra la nueva app Android en Firebase Console y regenera la configuración:
   ```bash
   flutterfire configure
   ```

---

## 4. Compilar para Piloto o Play Store

### Piloto directo (Firebase App Distribution o instalación por APK en celulares del staff)
```bash
flutter build apk --release --split-per-abi \
  --target-platform android-arm64,android-arm \
  --obfuscate --split-debug-info=build/debug-info
```
Entrega `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (celulares modernos 64 bits).

### Google Play Store (App Bundle `.aab`)
```bash
flutter build appbundle --release \
  --obfuscate --split-debug-info=build/debug-info
```
Sube `build/app/outputs/bundle/release/app-release.aab` a **Google Play Console** (comenzando por *Prueba Cerrada* con al menos 12 testers durante 14 días si es cuenta personal nueva).

---

## 5. Desplegar la consola web (Hostinger)

La consola web de escritorio es el mismo proyecto Flutter compilado para web (`kIsWeb` → `WebDashboardScreen`) y comparte Firebase con la app Android.

```bash
# Build release servido desde la raíz del dominio
flutter build web --release --base-href /
```

1. El ZIP debe contener **directamente en la raíz** todo el contenido de `build/web/`, incluido `.htaccess` (no dentro de una carpeta `web/`). No incluir `.last_build_id` ni archivos privados.
2. Mantener `build/web/.htaccess` en la raíz del sitio: declara el MIME de `.wasm`, envía cabeceras `no-cache` para `index.html`, `main.dart.js`, `flutter_bootstrap.js`, `flutter_service_worker.js` y assets de versión, y añade cabeceras de seguridad (`X-Content-Type-Options`, `Referrer-Policy`).
3. Guardar antes el ZIP publicado como `build/mi_despensa_web_anterior.zip`, para poder volver atrás. Generar el archivo listo para subir (contenido de `build/web/` en la raíz) como `build/mi_despensa_web_hostinger.zip` y subirlo/descomprimirlo en la carpeta pública del subdominio en Hostinger.
4. Verificar tras desplegar que los hashes de `main.dart.js`, `flutter_bootstrap.js` y `flutter_service_worker.js` en producción coinciden con `build/web/` y que la consola carga sin errores de consola en navegador.

5. El CDN y los navegadores guardan imágenes y fuentes durante días: al cambiar una imagen, cambiarle también el nombre.

### Funciones del servidor (PHP)

El sitio incluye archivos PHP para las invitaciones por correo y las noticias. No funcionan desde `localhost` con el servidor de Flutter; para probarlos, usar un servidor con PHP 8.3.

Su configuración (credencial de servicio y lista de fuentes) va en una carpeta privada **fuera de `public_html`**. Nunca se sube a Git ni se incluye en el ZIP.

Producción actual: **https://kartacore.makotech.ch/**

---

## 6. Checklist de Seguridad y Operación en Producción

- [ ] **Firebase App Check** activado (Play Integrity en Android) para proteger Firestore y Storage.
- [ ] **Alertas de presupuesto** configuradas en Google Cloud Billing.
- [ ] **Política de Privacidad** publicada en URL pública (requerida por Google Play por uso de cámara, correo electrónico y almacenamiento de fotos).
- [ ] Formulario **Seguridad de los Datos (Data Safety)** completado en Play Console.
- [ ] **Verificación automatizada** antes de cada release:
  ```bash
  flutter analyze && flutter test
  ```
