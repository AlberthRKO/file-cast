# Guía de ejecución y compilación de File Cast

Esta guía describe los comandos que ya ofrece `Makefile`, `scripts/build.sh`,
`scripts/run.sh` y `scripts/config.sh`. Ejecutarlos desde la raíz del proyecto.
El SDK está fijado en `.fvmrc` (Flutter 3.44.4); si usas FVM, selecciona esa
versión antes de ejecutar los comandos.

## Flavors

| Flavor | Alias de script | Entrypoint | ID Android |
| --- | --- | --- | --- |
| `development` | `dev` | `lib/main_development.dart` | `com.fiscalia.file_cast.dev` |
| `staging` | `stage` | `lib/main_staging.dart` | `com.fiscalia.file_cast.stg` |
| `production` | `prod` | `lib/main_production.dart` | `com.fiscalia.file_cast` |
| `cliente1` | `client1` | `lib/main_cliente1.dart` | `com.fiscalia.file_cast.cliente1` |
| `cliente2` | `client2` | `lib/main_cliente2.dart` | `com.fiscalia.file_cast.cliente2` |

Son cinco variantes independientes; los clientes no se combinan con los
entornos. `scripts/config.sh` registra sus nombres y URLs de referencia. Las
URLs predeterminadas efectivas para la app están en `lib/core/config/config.dart`.
Las de `staging`, `production` y ambos clientes para File Cast son valores de
ejemplo y se deben sustituir antes de distribuir esas variantes.

## Android: APK y AAB

El modo predeterminado del script y de `make` es **release**. `android` es alias
de `appbundle` (AAB). Usa `--debug` o `MODE=debug` cuando necesites esa variante.

```bash
# Un APK universal de desarrollo
make dev-apk
# Equivalente: ./scripts/build.sh development apk

# APKs separados por ABI, más pequeños
make dev-apk-split
# Equivalente: ./scripts/build.sh development apk --split-per-abi

# AAB de producción
make production-appbundle
# Equivalente: ./scripts/build.sh production appbundle

# También puedes elegir cualquier flavor sin un target específico
make apk FLAVOR=cliente1
make apk-split FLAVOR=cliente2
make appbundle FLAVOR=staging
```

`make help` lista los targets. La forma general es
`make <flavor>-apk`, `make <flavor>-apk-split` o
`make <flavor>-appbundle` para los cinco flavors de la tabla.
Los APK se guardan en `build/app/outputs/flutter-apk/` y los AAB en
`build/app/outputs/bundle/` (dentro de la variante correspondiente).
El script muestra las rutas encontradas al terminar.

Para un release firmado, configura `android/key.properties` o las variables
`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_ALIAS`,
`ANDROID_KEYSTORE_PRIVATE_KEY_PASSWORD` y `ANDROID_KEYSTORE_PASSWORD`.
El script avisa si no encuentra la configuración; Gradle requiere datos de
firma válidos para producir un release instalable o publicable.

### Ofuscación

```bash
make prod-apk-ofuscacion
make prod-apk-split-ofuscacion
./scripts/build.sh production appbundle --obfuscate
```

La ofuscación se admite solo en release. Los símbolos Dart se guardan en
`artifacts/symbols/<flavor>/<version>/<plataforma>/`; conserva la carpeta
correspondiente a cada versión para interpretar sus errores. `artifacts/`
está ignorado por Git.

## iOS

```bash
make development-ios
make staging-ios
make production-ios
make cliente1-ios
make cliente2-ios
# Equivalente: ./scripts/build.sh <flavor> ios
```

El script ejecuta `flutter build ios`, genera una app en
`build/ios/iphoneos/` y **no** genera un IPA. Para distribuirla se requiere el
flujo de firma y exportación de Xcode correspondiente.

## Ejecutar con hot reload

```bash
make run FLAVOR=development
make run FLAVOR=staging DEVICE=<id-del-dispositivo>
./scripts/run.sh cliente1 --device <id-del-dispositivo>
./scripts/run.sh production --release
```

Debug es el modo predeterminado de `run.sh` y permite hot reload. `--profile`
y `--release` también están disponibles, sin hot reload.

## URLs y configuración

```bash
make show-config FLAVOR=development
./scripts/config.sh --all

# Overrides compilados mediante --dart-define
make apk FLAVOR=staging BASE_URL_FILE_CAST=https://servidor-ejemplo \
  BASE_URL_AUTH=https://auth-ejemplo
./scripts/run.sh development --base-url https://servidor-ejemplo \
  --auth-url https://auth-ejemplo
```

`BASE_URL_FILE_CAST` y `BASE_URL_AUTH` son overrides del build, no una
configuración que el usuario pueda cambiar después de instalar la app. El
valor mostrado por `show-config` para cada flavor es informativo; los valores
predeterminados que consume Dart están en `Config`.

## Ícono Android sin fondo

Los archivos `flutter_launcher_icons-<flavor>.yaml` apuntan a PNG con canal
alfa. La app usa `@mipmap/ic_launcher` y recursos PNG por densidad. No se
configura un ícono adaptativo con fondo: sus recursos `mipmap-anydpi-v26`
ponían una capa blanca sobre la que Android dibujaba el logo.

Si cambias el arte, ejecuta `dart run flutter_launcher_icons` desde la raíz.
La versión fijada en `pubspec.lock` (0.14.4) detecta todos los archivos
`flutter_launcher_icons-*.yaml` y regenera todos los flavors en una sola
ejecución. No uses `-f flutter_launcher_icons*`: la shell expande `*` en varios
argumentos y `-f` admite un único archivo. Sin las propiedades
`adaptive_icon_background` y `adaptive_icon_foreground`, el generador no crea
los XML adaptativos eliminados. Comprueba igualmente que no reaparezcan
archivos `ic_launcher.xml` dentro de `mipmap-anydpi-v26` si cambias la
configuración. Los launchers pueden aplicar máscaras o tratamientos propios a
los íconos; la transparencia del PNG no obliga a todos los dispositivos a
mostrarlos de idéntica manera.

## Splash de inicio

Cada flavor tiene un archivo `flutter_native_splash-<flavor>.yaml` y un PNG en
`assets/<cliente>/splash_icon/` o `assets/common/splash_icon/`. En Android 12+
se configura `android_12.image` explícitamente: si falta, Android muestra el
ícono del launcher, que puede verse pixelado al ampliarse.

Para generar los recursos nativos de todos los flavors después de cambiar los
PNG o los YAML:

```bash
dart run flutter_native_splash:create --all-flavors
```

También puedes generar uno con
`dart run flutter_native_splash:create --flavor development` (sustituye el
nombre del flavor). El splash de Android 12+ recorta el ícono en un círculo;
conviene preparar un PNG de 1152 × 1152 px sin fondo detrás del ícono y
mantener el dibujo dentro de un círculo central de 768 px. Los PNG actuales
de `cliente1` y `cliente2` son de 360 × 360 px; para máxima nitidez deben
reemplazarse por originales de mayor resolución, no solo ampliarse.
