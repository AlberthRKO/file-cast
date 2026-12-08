# Plan de implementación: espacio y copias locales de evidencias

Fecha: 7 de diciembre de 2026. Estado: implementación técnica ampliada (8 de diciembre de 2026).
Alcance: app Flutter Android/iOS y contrato mínimo de confirmación en
`file-cast-back`. El flujo de adquisición, el formato FCE, la outbox y la subida
actuales se conservan.

### Estado de implementación al 8 de diciembre de 2026

- Implementado en código: capacidad del volumen privado mediante plugin
  Android/iOS registrable en los motores principal y de WorkManager; margen
  operativo de 256 MiB; preflight de importación, descarga y preview;
  inventario local por cuenta/requisa; tarjeta de capacidad en detalle y
  gestión global en configuración; indicador lineal de ocupación, límite de
  descargas automáticas explicado y tarjetas locales con referencia a persona
  o caso. Las confirmaciones usan bottom sheets y éxito usa el feedback común.
- La subida verificada persiste localmente el receipt y confirma que el sobre
  de clave remoto es recuperable. Liberar un FCE sincronizado compara tamaño y
  SHA-256 con ese receipt y no llama a servicios HTTP; funciona offline cuando
  la verificación ya se guardó. La sincronización offline guarda también el
  receipt después de verificar el sobre y autenticar el FCE. Los registros
  anteriores requieren una verificación online única antes de habilitar su
  limpieza offline.
- Se permite descartar offline una evidencia pendiente solo antes del primer
  intento de sincronización. El contador se incrementa al reclamar la outbox;
  una evidencia `SUBIENDO`, reintentada o con estado ambiguo queda bloqueada
  para evitar borrar una intención que pudo llegar al servidor.
- La base SQLCipher pasa de versión **13 a 15** con `local_copy_state`,
  `copy_origin`, `evidence_storage_receipts` y `storage_reservations`. `ruta_cifrada` permanece
  obligatoria y guarda la ruta esperada aun en estado `REMOTE_ONLY`, para
  mantener una migración aditiva compatible con los lectores actuales.
- El backend implementa un GET de comprobante derivado del evento
  `UPLOADED_VERIFIED`/`ENCRYPTED_UPLOAD_VERIFIED` y del archivo `AVAILABLE`.
  No añade tabla ni migración Prisma. Bajo presión, la subida confirmada
  intenta liberar automáticamente solo su propio FCE; la falta de comprobante
  nunca convierte la subida en error ni borra el archivo.
- Decisiones de esta iteración: reservas con lease renovable de quince minutos
  para escrituras Flutter; limpieza múltiple con comprobación individual y
  resultados parciales; estado transitorio `EVICTING` y reconciliación tras
  interrupción; eliminación de `.part` propios con más de dos días cuando no
  hay reservas activas. El guardado **automático** al abrir una evidencia se
  limita a 20 % de la capacidad, con mínimo de 2 GiB y máximo de 20 GiB. Al
  alcanzar ese límite, se usa preview temporal y se elimina al cerrar. Una
  sincronización offline solicitada explícitamente puede superar esa cuota,
  siempre sujeta al espacio real y al margen de 256 MiB.
- No se agrega un botón de «fijar» todavía: ninguna copia offline existente se
  elimina automáticamente por la cuota. Solo se intenta liberar el FCE de una
  subida recién confirmada si falta espacio, y únicamente con comprobante
  remoto y clave recuperable. Por tanto, «fijar» no aportaría una garantía
  adicional a las copias descargadas en esta política.
- No se ofrece «liberar miniaturas» como espacio recuperado: borrar filas de
  SQLCipher no reduce necesariamente el archivo físico de la base, y `VACUUM`
  puede requerir espacio adicional justamente cuando el volumen está lleno.
  Se mantienen sus límites de tamaño y antigüedad existentes.
- Pendiente fuera de esta entrega: streaming FCE a preview sin temporal cifrado,
  reservas coordinadas con los procesos nativos USB/grabación, política
  institucional de retención y validación física. No se cambia el formato FCE
  ni el protocolo de adquisición para evitar un riesgo probatorio sin pruebas
  de dispositivos.
  Android comprueba de nuevo el margen durante cada bloque de captura PNG y
  transferencia ADB, y limpia el parcial si falla. La grabación MP4 conserva
  su preflight de inicio; una parada automática por presión requeriría cerrar
  el muxer y entregar el resultado a la View sin perder la cadena de custodia.
- El propietario debe ejecutar `flutter pub get`, `build_runner`, validación
  Flutter y pruebas físicas antes de distribuir. Los archivos generados
  `*.freezed.dart` y `*.g.dart` no se editan manualmente.

## 1. Contexto y objetivo

Leer junto con [CLIENT_SIDE_ENCRYPTION.md](CLIENT_SIDE_ENCRYPTION.md),
[OFFLINE_MODE_IMPLEMENTATION_PLAN.md](OFFLINE_MODE_IMPLEMENTATION_PLAN.md),
[LOCAL_SQLITE_DATABASE_DIAGRAM.md](LOCAL_SQLITE_DATABASE_DIAGRAM.md),
[HARDWARE_REQUIREMENTS.md](HARDWARE_REQUIREMENTS.md),
[IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) y
[modules/requisitions_detail.md](modules/requisitions_detail.md).

File Cast cifra cada adquisición como FCE, conserva el archivo en el espacio
privado del inspector y registra metadata y outbox en SQLCipher. La sincronización
de subida confirma el archivo remoto, pero conserva el FCE local. La acción
**Sincronizar evidencias** descarga FCE remotos para consulta offline; abrir el
preview de una evidencia remota también intenta crear una copia persistente
antes de mostrarla. Con el tiempo, estas copias pueden agotar el volumen del
teléfono. Además, una descarga a `.part` y la verificación actual mediante un
temporal descifrado necesitan espacio adicional al tamaño final del FCE.

Objetivo: medir y limitar el uso local, permitir retirar **solo copias locales
seguras**, y evitar que la falta de espacio convierta una adquisición o una
subida en una pérdida de evidencia. Con capacidad suficiente, la preparación
offline y la vista previa conservan su comportamiento actual. El usuario debe
distinguir «evidencia confirmada en servidor» de «copia disponible en este
dispositivo».

### Límites de este plan

- No cambiar AES-256-GCM/FCE, ADB, scrcpy, el transporte USB ni los métodos
  de adquisición. No escribir evidencias directamente a medios removibles.
- No convertir **Liberar espacio** en **Eliminar evidencia** del backend.
- No prometer preview con cero bytes libres: el visor actual materializa un
  archivo temporal descifrado y algunos formatos crean workspace adicional.
- No prometer captura, grabación, transferencia o importación «solo en la nube»:
  necesitan almacenamiento local durante la adquisición y el cifrado. Una
  subida directa y reanudable por streaming sería un proyecto posterior con
  otro contrato de backend y no resolvería la adquisición sin red.
- No borrar automáticamente una evidencia local pendiente, fallida, sin
  comprobante remoto, con integridad dudosa o en uso.
- No modificar permisos, roles ni disponibilidad offline de Superadmin. Las
  copias offline siguen limitadas a participantes autorizados.

## 2. Estado actual comprobado y brechas

| Área | Comportamiento actual | Brecha que cubre este plan |
|---|---|---|
| FCE y outbox | `EvidenceCryptoService` produce FCE; `LocalEvidenceDatabaseService` guarda ruta y outbox. | No existe presupuesto global de espacio ni distinción persistente entre obligación de subir y copia descartable. |
| Subida | `EvidenceSyncService` llama `markUploaded` al recibir `msFileId`; mantiene el FCE local. | No hay comprobante remoto suficiente para una política de liberación automática ni acción de limpieza local. |
| Descarga offline | `EvidenceOfflineSyncService` descarga `.part`, verifica hash FCE, instala el archivo y verifica el plano mediante un temporal. | No comprueba el pico de espacio, ni ofrece selección previa, ni distingue falta de disco de fallo de red para reintentos. |
| Preview | `RequisitionDetailViewModel.prepareEvidencePreview` recupera de forma persistente el FCE remoto para participantes. | Una consulta puntual consume cuota offline; sin espacio, no existe alternativa temporal explícita. |
| Adquisición | Android tenía preflight nativo de 64 MiB para ciertas operaciones. | El margen se elevó a 256 MiB y se comprueba por bloque para PNG y ADB; la grabación prolongada aún requiere vigilancia del muxer. |
| Datos | `evidencias_locales.ruta_cifrada` es obligatoria y `estado` mezcla disponibilidad local y sincronización. | No puede conservarse una ficha local con estado «solo en servidor» de forma explícita. |
| UI | El detalle muestra progreso y conteo offline. | No muestra espacio utilizable, tamaño por categoría, estimación de lote ni gestión de copias. |

El plan offline ya identifica cuotas, retención, receipts, recuperación tras
crash y presión de disco como deuda. Este documento concreta esa fase sin
atribuir al código actual garantías que aún no tiene.

## 3. Reglas de seguridad y producto

1. La evidencia y su archivo local son conceptos distintos. Liberar una copia
   mantiene la tarjeta, su identidad, hashes, metadata, vínculo a requisa y
   sesión, estado remoto y eventos de custodia.
2. La outbox es prioritaria. Un FCE `SUBIENDO`, `ERROR`, reintentado o con
   estado ambiguo nunca se ofrece para limpieza local. Una evidencia nueva en
   `PENDIENTE`, con cero intentos registrados, sí puede descartarse con una
   confirmación explícita; se elimina solo el archivo y la cola SQLCipher.
3. Una copia es elegible solo si el servidor confirma `AVAILABLE`, el
   `evidenceId`, `msFileId`, tamaño y SHA-256 del FCE coinciden con los valores
   locales, existe un comprobante durable y la clave puede recuperarse para el
   dispositivo autorizado. La política de retención institucional debe
   permitir retirar la copia del inspector.
4. Tras una subida o una verificación online explícita, guardar el receipt y
   comprobar que el sobre de clave remoto se recupera. La limpieza offline usa
   ese comprobante local y vuelve a calcular el hash FCE antes de borrar. El
   receipt se recibe por la API autenticada y se guarda en SQLCipher; no está
   firmado criptográficamente por separado. La institución debe decidir si
   esa firma es requisito de producción y su política de retención.
5. No se borra una copia fijada para trabajo offline sin una acción explícita
   del usuario. La limpieza automática futura solo actúa sobre copias no
   fijadas y elegibles, conforme a la política aprobada.
6. Un archivo abierto, descargándose, verificándose, subiendo o liberándose no
   puede ser reclamado por otra operación incompatible. La coordinación debe
   funcionar entre la app y WorkManager, no solo con booleanos en memoria.
7. El sistema conserva un margen operativo para SQLite, el SO, cierre de MP4
   y escritura de estados. Si ni ese margen puede asegurarse, se rechaza el
   comienzo de una operación que escriba archivos grandes.
8. La falta de espacio es un estado recuperable y visible. No se presenta como
   archivo corrupto, fallo de internet ni subida confirmada.

### Dos dimensiones de estado

No usar `SINCRONIZADA` como sinónimo de «está en el teléfono»:

| Estado remoto/de subida | Estado de copia local | Comportamiento |
|---|---|---|
| `PENDING_UPLOAD`, `UPLOADING` o `ERROR` | `PRESENT` | FCE protegido; reintentar o pausar subida. |
| `AVAILABLE` con receipt válido | `PRESENT_VERIFIED` | Se puede consultar offline; limpieza según política. |
| `AVAILABLE` con receipt válido | `REMOTE_ONLY` | Tarjeta y metadata visibles; requiere red y espacio para preview. |
| `AVAILABLE` | `DOWNLOADING` o `EVICTING` | Estado transitorio; bloquear operaciones incompatibles. |
| Cualquiera | `MISSING` o `INTEGRITY_ERROR` | Diagnóstico y reconciliación; nunca aparentar disponibilidad offline. |

Un FCE adquirido y luego subido no cambia retrospectivamente su origen:
`LOCAL_ACQUISITION` y `REMOTE_DOWNLOAD` sirven para auditoría y política de
retención, mientras que la elegibilidad para limpiar depende del receipt y de
las reglas anteriores.

## 4. Presupuesto de espacio

### 4.1 Medición

Crear un servicio de plataforma que consulte el volumen real donde residen
`evidence_files`, DB y staging. En Android usar `StatFs.getAvailableBytes()` y
`getTotalBytes()` sobre la ruta correspondiente. En iOS consultar las claves
Foundation de capacidad total y disponible para uso importante del volumen;
declarar el uso de la API en el manifiesto de privacidad cuando corresponda.
No confundir bytes libres globales con bytes utilizables por la app.

Exponer un snapshot tipado con:

- capacidad total y disponible del volumen, instante de medición y estado
  `available`, `low`, `critical` o `unknown`;
- bytes FCE pendientes de confirmación, FCE remotos disponibles offline,
  temporales/derivados y DB; conteo por cuenta y por requisa;
- bytes reservados por operaciones activas y cuota de copias offline;
- estimación del espacio que consumiría el lote seleccionado.

El total del dispositivo se puede mostrar a cualquier usuario autenticado.
El desglose por requisa y la limpieza solo incluyen la cuenta autenticada; no
revelar nombres o metadata de otras cuentas del mismo dispositivo. Si existen
bytes de otras cuentas, mostrarlos únicamente como total agregado sin detalle
ni permiso para borrarlos desde la sesión actual.

La medición del SO es una fotografía, no una garantía: otras apps pueden ocupar
espacio después. Reconsultar antes de cada escritura grande y durante trabajos
largos. No sumar archivos mediante escaneo completo en cada `build`; mantener
contadores de SQLCipher y ejecutar una reconciliación acotada al iniciar, tras
fallos o cuando el usuario abre la gestión de almacenamiento.

### 4.2 Estimación del pico

Definir esta condición antes de empezar:

```text
availableBytes - activeReservations >= peakAdditionalBytes + safetyReserveBytes
```

Calcular con el flujo que realmente se ejecutará:

| Operación | Espacio adicional a reservar antes de optimizar |
|---|---|
| Descarga FCE offline | FCE entrante + temporal de verificación del plano + margen. Si reemplaza una copia, conservar la anterior hasta instalar y verificar la nueva. |
| Preview remoto puntual sin copia persistente | Descarga temporal FCE + plano temporal + workspace del visor si aplica. |
| Importación | Copia del picker si pertenece a la app + FCE de salida + posible copia entre volúmenes + margen de DB. No contar como disponible el archivo del proveedor externo. |
| Captura/transferencia | Archivo nativo o staging + FCE + `.part` y margen. |
| Grabación | Estimación por bitrate y duración prevista, espacio de cierre de MP4, FCE posterior y margen. Volver a medir mientras graba. |
| Subida de FCE existente | No duplicar el archivo completo; mantener margen para DB, logs y temporales pequeños. |

El picker puede crear una copia interna antes de que File Cast conozca su
tamaño. El preflight posterior no impide ese consumo inicial: manejar su fallo
sin perder archivos anteriores y evaluar un adaptador nativo de lectura por
stream para proveedores que permitan consultar tamaño antes de copiar. Este
ajuste no cambia el selector visible sin una validación física previa.

El margen inicial de 256 MiB es una decisión técnica para el piloto, no una
constante jurídica ni un porcentaje universal. Calibrarlo con equipos de
128/256 GB, tamaños reales y videos largos. El preflight nativo Android y las
reservas Flutter protegen flujos distintos y no se sustituyen entre sí.

### 4.3 Reducción del pico de descarga

Agregar a `EvidenceCryptoService` una operación de **verificación FCE por
streaming**: autenticar cada bloque, calcular hash y longitud del plano y
descartar el bloque descifrado, sin materializar un archivo plano completo.
Debe usar la misma AAD, algoritmo y reglas de compatibilidad histórica que
`decryptToTemporaryFile`. Solo después de verificar se registra `PRESENT_VERIFIED`.
El preview conserva su temporal descifrado, porque los visores actuales lo
necesitan. Esto reduce el pico de la preparación offline, no elimina el pico
de todas las vistas previas.

### 4.4 Reservas y presión continua

Registrar reservas con identificador de operación, volumen, bytes previstos,
propietario, instante y vencimiento. Adquirir/liberar en transacciones cortas
de SQLCipher para coordinar UI y WorkManager. Una reserva evita competencia
entre trabajos de File Cast, pero no aparta físicamente bytes frente a otras
apps: comprobar el SO también al escribir. Recuperar reservas vencidas tras
crash y reconciliar archivos `.part` por lista de rutas permitidas.

Ante `ENOSPC` o equivalente, cerrar handles, retirar solo temporales propios,
conservar FCE anteriores y registrar `WAITING_FOR_SPACE`. No repetir el worker
con backoff de red hasta que haya capacidad suficiente o el usuario reanude.
No limpiar rutas desconocidas ni archivos originales del proveedor.

## 5. Contrato mínimo con backend antes de liberar FCE

El `msFileId` que hoy confirma la subida es una base, pero el plan offline aún
carece de un receipt durable. Definir con `file-cast-back` una respuesta o
consulta autenticada de confirmación que incluya al menos:

```text
receiptVersion, requisitionId, evidenceId, msFileId,
ciphertextSha256, ciphertextByteLength,
status = AVAILABLE, confirmedAt, receiptId
```

El backend debe derivar hash/tamaño del objeto almacenado o verificarlo antes
de emitir `AVAILABLE`; repetir la consulta o la carga con la misma identidad
no debe producir comprobantes contradictorios. Persistir el receipt con
integridad verificable y trazabilidad institucional; acordar si se firma
criptográficamente. La app debe confirmar que existe recuperación de clave
para el dispositivo o la ruta institucional aprobada antes de presentar
«podrás descargarla otra vez». Un FCE histórico sin envoltura recuperable no
es elegible para limpieza solo por tener `msFileId`.

La app guarda el receipt asociado a cuenta, requisa y evidencia. Si el
backend reporta borrado, revocación, hash distinto o estado indeterminado,
se bloquea la limpieza y se conserva el FCE. Ningún cambio de este plan
debe borrar contenido del backend.

## 6. Persistencia local y migración

La implementación evoluciona SQLCipher desde v13 a v15. El esquema aplicado es:

- `evidencias_locales`: conservar `estado` para la subida y agregar
  `local_copy_state`; mantener `ruta_cifrada` obligatoria con la ruta esperada
  cuando la copia está `REMOTE_ONLY`, mediante migración aditiva.
  Conservar ID, cuenta, requisa, sesión, hashes, metadata, clave envuelta y
  `client_operation_id`; no reescribir un FCE durante la migración.
- `evidence_storage_receipts`: comprobante, hash, tamaño, fecha de
  verificación y versión, asociado a `(account_id, evidence_id)`.
- `storage_reservations`: reservas activas con vencimiento para procesos/worker.
- Metadata de copia: origen y estado local. Las copias offline existentes
  permanecen protegidas de limpieza automática; por ello no se añade
  `pinned_for_offline` ni `last_accessed_at` en esta política.

Migrar las filas antiguas **sin asumir que `SINCRONIZADA` es receipt**.
Asignar estado provisional `PRESENT_UNVERIFIED` si hay archivo, comprobar
hash/tamaño de forma incremental y solicitar receipt cuando haya conexión.
Una fila pendiente sin FCE entra en `ERROR_ACTION_REQUIRED`, no en la cola de
subida. Una fila ya remota sin FCE puede ser `REMOTE_ONLY` después de validar
su identidad en el backend. No borrar archivos durante la migración.

Para liberar una copia: verificar elegibilidad, bloquear su ID, registrar una
intención `EVICTING`, retirar el FCE propio, confirmar `REMOTE_ONLY` y liberar
la reserva/bloqueo. Un cierre entre pasos se reconcilia al inicio mediante
estado, existencia y hash, sin borrar la ficha. Si `File.delete` falla, la UI
no informa bytes liberados. Registrar el evento de gestión local sin cambiar
hash ni metadata probatoria de la evidencia; integrar con el ledger cuando
esté disponible.

Las miniaturas y previews cacheados de esa evidencia se invalidan sin borrar
otra evidencia que comparta requisa. Una lectura posterior no debe construir
una tarjeta `AVAILABLE` con ruta inexistente ni considerar una fila sin FCE
como «disponible offline».

## 7. Comportamiento de los flujos

### 7.1 Subida y adquisición

- Mantener el pipeline **adquirir → cifrar FCE → persistir evidencia/outbox →
  subir → confirmar**. No eliminar el FCE al iniciar ni durante una subida.
- Si ya existe un FCE pendiente y el disco está bajo presión, priorizar su
  subida; no iniciar descargas offline que compitan por espacio. Conservar
  margen para que SQLCipher pueda guardar el resultado. Tras el receipt,
  liberar la copia solo según selección del usuario o política aprobada.
- Antes de importar, transferir, capturar o grabar, calcular el pico y mostrar
  la necesidad de espacio. En grabación, medir periódicamente y detener con
  margen para cerrar y validar el MP4; un archivo sin cierre válido no entra
  a la outbox. Preservar `requisitionId` y `sessionId` en cada origen.
- Si el espacio se agota después del preflight, limpiar staging propio y
  conservar todo FCE previo. Informar cuáles ítems del lote quedaron
  registrados y cuáles no; no mostrar éxito parcial como éxito total.

### 7.2 Sincronizar evidencias para uso offline

- Mostrar cantidad y bytes faltantes antes de descargar. Permitir **Todas**
  o selección por evidencia; omitir las ya verificadas. Si la cuota no alcanza,
  sugerir una selección que quepa sin elegir silenciosamente por el usuario.
- Procesar de manera secuencial por requisa como hoy; reservar y verificar
  espacio por archivo. Un archivo omitido por espacio deja la requisa en
  `PARTIAL`, con motivo visible. No programar reintentos automáticos por disco.
- Descargar a `.part` exclusivo, validar longitud y SHA-256 del FCE, verificar
  el plano por streaming, instalar de forma recuperable y confirmar la fila.
  Nunca eliminar primero una copia válida para reemplazarla por otra aún no
  verificada.
- Si se libera una copia mientras existe un worker de descarga, cancelar o
  esperar ese trabajo de forma coordinada. El estado final solo puede ser
  `PRESENT_VERIFIED` o `REMOTE_ONLY`, no una mezcla de archivo nuevo y fila vieja.

### 7.3 Vista previa

- Una evidencia `PRESENT_VERIFIED` usa el FCE local y un temporal descifrado
  eliminado al cerrar, como hoy.
- Una `REMOTE_ONLY` con red y presupuesto suficiente sigue recuperándose y
  guardándose para uso offline al pulsar el botón eye, como hoy. La cuota
  evita que este comportamiento haga crecer el almacén sin límite.
- Si la cuota de copias offline no alcanza, pero el espacio transitorio sí,
  ofrecer **Abrir solo esta vez**: descarga y preview temporales, sin FCE
  persistente. **Guardar para uso offline** permanece disponible tras liberar
  cuota o seleccionar otra copia para retirar. No pasar silenciosamente de
  guardado persistente a temporal.
- Sin red, mostrar «Esta evidencia está solo en el servidor» y la fecha de
  última disponibilidad conocida; conservar la ficha y metadata.
- Sin espacio para los temporales requeridos, mostrar metadatos y la acción
  **Gestionar almacenamiento**. No afirmar que streaming de red equivale a
  preview sin disco. El acceso administrativo auditado continúa sin copia
  persistente, tal como hoy.

### 7.4 Limpieza

Ofrecer dos operaciones con nombres y confirmaciones diferentes:

1. **Liberar copia de este dispositivo:** mantiene evidencia remota y
   metadata; muestra bytes recuperables y cuántas evidencias perderán acceso
   offline. Disponible solo para copias elegibles.
2. **Eliminar evidencia:** conserva el flujo y permisos actuales de borrado
   remoto; jamás se invoca desde la gestión de espacio.

Orden automático futuro, solo tras aprobar retención y receipts: temporales
huérfanos propios, miniaturas regenerables, luego FCE remotos verificados no
fijados. Nunca incluir outbox ni FCE con integridad/recuperación incierta.

## 8. Arquitectura y archivos previstos

Respetar `View → ViewModel → UseCase opcional → Repository → Service`. La
coordinación de capacidad, receipt, bloqueo y retirada de copias justifica
un caso de uso reutilizable; la UI no hace IO ni decide elegibilidad.

| Capa | Responsabilidad prevista |
|---|---|
| `lib/domain/models/` | Snapshots Freezed de capacidad, uso, estados de copia, elegibilidad y motivo de bloqueo. Sin Flutter ni plugins. |
| `lib/domain/repositories/` | Contratos de inventario/gestión de almacenamiento y confirmación de evidencias. |
| `lib/domain/use_cases/` | Presupuesto de operación y liberación segura, solo donde coordinen repositorios/reglas reutilizables. |
| `lib/data/services/` | Capacidad del volumen vía Android/iOS, SQLCipher, archivos, receipts HTTP, verificación FCE por streaming y limpieza de temporales propios. |
| `lib/data/repositories/` | Fuente de verdad que cruza DB, archivos y backend; actualiza inventario y publica cambios. |
| `lib/ui/features/requisitions/detail/` | Tarjeta de espacio, selección y estado offline por evidencia. ViewModel con estado inmutable y comandos. |
| `lib/ui/features/settings/` | Entrada global «Almacenamiento» y hoja/panel de gestión por requisa de la cuenta. |
| `lib/core/di/dependency_injection.dart` | Registro con `provider` de servicios, repositorios y ViewModels; worker crea las mismas dependencias de datos. |

Reutilizar `lib/ui/core/adaptive/`, `layout_tokens.dart` y `Theme.of(context)`.
Promover un widget a `ui/core/widgets` solo si detalle y gestión global
comparten un contrato real. No editar `*.freezed.dart` ni `*.g.dart`; el
propietario ejecutará el generador cuando corresponda.

Puntos de integración concretos: `LocalEvidenceDatabaseService`,
`EvidenceOfflineSyncService`, `EvidenceCryptoService`,
`RemoteEvidencePreviewService`, `EvidenceSyncService`,
`EvidenceBackgroundSyncService`, `EvidencePickerService`,
`RemoteRequisitionDetailRepository`, `RequisitionDetailViewModel`,
`RequisitionDetailView`, `SettingsActionsSheet`, el puente Kotlin que hoy
consulta `usableSpace` y el puente iOS que se añada para capacidad. Buscar
todos sus consumidores antes de cambiar firmas o estados.

## 9. UI responsive, mensajes y navegación

En `/requisitions/:requisitionId`, ubicar la tarjeta de almacenamiento junto
al bloque de disponibilidad offline, sin agrandar la cabecera fija. Mostrar
«Disponible en este dispositivo», «Usado por File Cast» y «Esta requisa».
Dentro de la gestión, separar **Pendiente de subir — protegido**, **Copias
offline — liberables si verificadas** y **Temporales/miniaturas**. Si la
capacidad es desconocida, mostrarlo y deshabilitar solo las operaciones que
necesitan una estimación segura; no inventar cero bytes.

Los estados de cada tarjeta deben distinguir `Disponible offline`, `Solo en
servidor`, `Descargando`, `Esperando espacio` y `Error de integridad`. Tras
liberar, mantener el elemento en Imágenes, Videos o Archivos. Mostrar el efecto
antes de confirmar: «Liberarás aproximadamente X; Y evidencias requerirán
conexión para abrirse». La acción global debe permitir seleccionar por
requisa y revisar el total; no revelar datos de otras cuentas.

Usar `LayoutBuilder` con los umbrales canónicos: compact `<600`, medium
`600..839`, expanded `840..1199`, large `>=1200`, y altura compacta `<480`.
En compact, hoja desplazable de una columna; en expanded/large, contenido
centrado y ancho acotado con dos áreas si los constraints lo permiten.
Conservar las mismas acciones en ambos tamaños, `SafeArea`, insets del teclado,
text scaling, foco/teclado físico, mouse y targets de 48 dp. Las listas largas
usan builders, no `Column` con todos los archivos materializados.

La gestión por requisa puede ser un modal del detalle; la entrada global puede
abrirse desde `SettingsActionsSheet`. **No se necesita una ruta nueva** ni
modificar guards o path parameters. Si una fase futura exige una pantalla
restaurable, registrarla en el router central `go_router`, con fallback visible
y autorización, sin App Links/Universal Links ni rutas anónimas.

## 10. Escenarios de aceptación

| Escenario | Resultado esperado |
|---|---|
| Requisa con espacio suficiente | Se descargan las faltantes, con reserva por FCE y hash verificado; el resumen informa copias y bytes. |
| Apertura que rebasa la cuota automática | Preview temporal; no se registra una nueva copia offline. El botón de sincronización explícita puede guardar el FCE si cabe físicamente. |
| Lote explícito mayor que el espacio libre | Los elementos que caben se completan; los restantes informan falta de espacio sin reintento de WorkManager por ese motivo. |
| Limpieza de una copia confirmada | FCE local retirado, bytes medidos de nuevo, tarjeta y metadata intactas, backend sin `DELETE`; preview posterior exige red. |
| Intento de limpiar una pendiente/error/subiendo | Acción deshabilitada con motivo; FCE y outbox intactos. |
| `msFileId` sin receipt o sin clave recuperable | Copia protegida; se informa por qué no puede liberarse. |
| Se agota el espacio durante descarga | `.part` propio retirado, copia anterior conservada y error de espacio sin bucle de WorkManager. |
| Falta espacio antes de grabar | El preflight nativo rechaza el inicio. Una presión de disco durante MP4 sigue siendo gate de validación física y mejora del muxer. |
| App muere durante liberación | Reconciliación idempotente al iniciar; ficha conservada, archivo presente o `REMOTE_ONLY`, sin éxito ficticio. |
| App y worker actúan sobre la misma evidencia | Una operación espera o se cancela; no se borra archivo en uso ni se duplican descargas. |
| Sin red tras limpiar | Metadata visible; preview remoto no disponible; FCE pendiente de otra evidencia sigue utilizable y subible al reconectar. |
| Cuenta cambia o se revoca acceso | Desglose por cuenta aislado; se aplican reglas de revocación existentes; no se liberan pendientes por efecto secundario. |
| Corrupción o hash distinto | No marcar offline completo ni permitir limpieza basada en ese archivo; conservar diagnóstico y bloquear afirmaciones de integridad. |
| iOS/Android con capacidad no informada | Estado `unknown` visible; operaciones grandes no omiten preflight por interpretar `null` como infinito. |

## 11. Fases y gates

### Fase 0 — política y contrato

- Acordar con institución/backend receipt, retención mínima local, quién puede
  fijar copias, cuota inicial, margen operativo y conducta sin conexión.
- Acordar la semántica de `AVAILABLE` y la comprobación de clave recuperable.
- Salida: contrato escrito y ejemplos de evidencia nueva, histórica, revocada
  y no recuperable. La comprobación técnica de recibo está implementada; la
  retención institucional sigue siendo gate para distribuir la limpieza en
  producción.

### Fase 1 — observabilidad y protección de escrituras

- Servicio de capacidad Android/iOS, inventario por cuenta/requisa, reservas
  transitorias y preflight en descarga, picker, transferencia, captura y
  grabación. Clasificar errores de disco y detener reintentos inútiles.
- Mostrar espacio en detalle y estimación del lote; aún sin botón de liberar
  FCE si el receipt no está implementado.
- Salida: ningún flujo grande empieza sin presupuesto; una falla tardía
  conserva las evidencias previamente registradas.

### Fase 2 — confirmación y modelo local

- Backend emite/consulta receipt; app lo persiste y comprueba. Migración
  SQLCipher para estados separados y ruta opcional; reconciliación de bases
  anteriores y archivos huérfanos. Verificación FCE por streaming.
- Salida: una evidencia subida, una descargada y una pendiente se distinguen
  tras cierre/reinicio, sin cambiar hashes ni outbox.

### Fase 3 — limpieza manual, cuota básica y preview temporal

- Gestión por requisa y global; selección, confirmación, bloqueo y operación
  recuperable de liberación local. Aplicar cuota básica a nuevas copias
  offline, con selección explícita cuando el lote no quepa. Preview remoto
  temporal como alternativa visible cuando la cuota no alcance; conservar
  la recuperación persistente al abrir con espacio suficiente.
- Salida: liberar espacio no ejecuta `DELETE` remoto ni retira una evidencia
  pendiente; volver a abrir con red recupera contenido verificado.

### Fase 4 — prioridades y automatización controlada

- Calibrar cuota de FCE offline por dispositivo/cuenta y habilitar fijación
  explícita. Limpieza automática de temporales y derivados; evaluar FCE
  verificados no fijados solo tras aprobar retención y auditar el piloto.
- Salida: presión de almacenamiento no afecta subida ni afirma `COMPLETE`
  cuando se omitieron archivos.

### Validación reservada al propietario

El propietario ejecutará los gates de Flutter, builds, generadores y pruebas
físicas conforme a `AGENTS.md`; no agregarlos ni ejecutarlos durante la
redacción de este plan. La matriz mínima del piloto cubre Android e iOS,
128/256 GB, archivos pequeños y multigigabyte, importación por picker,
ADB/MTP, grabación prolongada, WorkManager, cambio de cuenta, revocación,
backend indisponible, reinicio y agotamiento artificial del volumen. Verificar
en cada caso bytes reales, hash FCE, outbox, receipt y texto mostrado. La
validación probatoria y de retención exige aprobación institucional adicional.

## 12. Deuda que permanece fuera de esta mejora

Ledger append-only completo, uploads reanudables por chunks, conflictos
versionados y política general de revocación siguen el plan offline integral.
Un recibo de almacenamiento y una limpieza segura de copias no equivalen por
sí solos a la validación forense del producto. La exportación a SSD cifrado
continúa siendo una operación de custodia separada, no un sustituto automático
del almacén privado del inspector.
