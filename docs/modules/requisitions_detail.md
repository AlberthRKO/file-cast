# Módulo Detalle de Requisa

Plan para mostrar procedencia y metadata de cada evidencia desde su menú de tres puntos: [EVIDENCE_METADATA_IMPLEMENTATION_PLAN.md](../EVIDENCE_METADATA_IMPLEMENTATION_PLAN.md).

## Flujo actual

`/requisitions/:requisitionId` muestra la información de la requisa y sus evidencias en una única vista continua. La cabecera fija queda reducida al CUD o persona, estado de la requisa, sujetos, fiscales investigadores y lugar del hecho. La vista consulta `GET /api/v1/requisitions/:id`, convierte el envelope HTTP a modelos de dominio y mezcla únicamente las evidencias locales pendientes que todavía no aparecen en el servidor.

La cabecera no repite información en el cuerpo desplazable. Los sujetos y fiscales investigadores se muestran directamente cuando hay uno y mediante hojas inferiores cuando hay varios; las colecciones vacías se ocultan. Los fiscales investigadores provienen de los accesos activos que entrega el backend (`actorId` y `role`); para el actor de la sesión se resuelve el nombre desde el perfil autenticado y, si el API no entrega nombre para otro actor, se usa una etiqueta neutra sin exponer el ID. El propietario puede abrir la hoja desde el resumen y cambiar entre **Editor** y **Lector** para otros accesos activos. La fila del propietario permanece protegida; los demás roles solo consultan la lista. Los selectores de alta y edición comparten el diseño del filtro de estado, incluido el icono de nivel de acceso. El cambio usa `PATCH /api/v1/requisitions/:id/accesses/:actorId`, requiere red y se confirma con una lectura remota del detalle. La ubicación prioriza el lugar del hecho del caso y reutiliza `RequisitionLocationViewer` cuando existen coordenadas. En requisas por persona y mientras el estado permite edición aparece **Vincular a un CUD**: la búsqueda exacta usa `POST /api/v1/file-cast/casos/por-cud`, presenta el caso directamente y confirma el vínculo mediante `POST /api/v1/requisitions/:id/case-links`, enviando el snapshot de tipo, división, sujetos y funcionarios.

El propietario con el permiso `REQUISAS_GESTIONAR_ACCESOS` puede usar **Quitar acceso** en la hoja de participantes, incluso si la requisa ya está sellada. La app confirma la acción, llama `DELETE /api/v1/requisitions/:id/accesses/:actorId` con `Idempotency-Key` y retira al participante de la lista activa; el backend conserva su historial. Con `REQUISAS_ELIMINAR`, el propietario conectado puede usar **Eliminar requisa** desde el menú del detalle. La app exige confirmar y bloquea la operación mientras existan evidencias pendientes de sincronización. Después del `DELETE /api/v1/requisitions/:id` elimina las copias del catálogo y detalle en caché y navega al listado. Ambas rutas responden `204` sin cuerpo. La baja remota impide nuevas consultas del participante conectado; una copia ya descargada en otro dispositivo no puede borrarse a distancia mediante este flujo.

Las evidencias se agrupan en **Imágenes**, **Videos** y **Archivos**. Archivos incluye documentos, audios y formatos adicionales. Antes de los listados se muestran cards de carpeta con cantidad y peso acumulado por categoría. La cuadrícula del resumen usa 8 px lógicos de separación desde el título, sin padding automático de la ventana, con dos o tres columnas según el ancho disponible. Cada sección presenta como máximo seis elementos y ofrece **Ver todo**, que abre un `ModalBottomSheet` responsive con el listado completo.

Los `ModalBottomSheet` del detalle comparten el lenguaje del formulario de creación: fondo `Theme.cardColor`, encabezado con icono SVG, título, subtítulo y botón de cierre. Los archivos y acciones usan cards horizontales compactos para evitar espacios vacíos.

La tarjeta resumen está integrada al encabezado bajo el `AppBar`, dentro de una superficie `cardColor` con radios inferiores. El badge siempre representa el estado de la requisa. La información extensa del caso —estado del caso, delito, tipo, división, etapa, fecha y lugar del hecho, relato, fiscales asignados y contexto de la requisa— se abre desde **Ver detalle del caso** en el menú de tres puntos. El modal usa una columna en anchos compactos y dos columnas en anchos amplios. Los indicadores y acciones de sincronización se muestran junto al contenido de evidencias para mantener la cabecera compacta sin perder funcionalidad.

La información de la requisa se muestra inicialmente y puede ocultarse o restaurarse desde el botón de información del `AppBar`. El cambio usa `AnimatedSize` para liberar espacio vertical a las evidencias sin un salto brusco. Los botones circulares de consulta permanecen junto al texto con un espaciado corto; el área táctil conserva el tamaño accesible aunque el círculo visible sea compacto.

Importar archivos permite seleccionar múltiples elementos con el selector del sistema. Antes de confirmar se muestra un diálogo responsive con miniaturas, nombres y tamaño total. La sesión `FILE_CAST`/`SYSTEM_PICKER` se crea únicamente al confirmar ese preview; cancelar la selección no crea sesiones ni modifica la requisa. Al confirmar, el lote se cifra y se guarda en la outbox local. Se programa el respaldo persistente de WorkManager después del guardado de las evidencias y antes de iniciar la subida visible, que continúa sin bloquear la navegación. El worker tiene una demora inicial de 30 segundos y reintentos exponenciales. Si otro sincronizador mantiene una reclamación activa, conserva el trabajo pendiente de ejecución. SQLCipher reclama las evidencias de forma atómica, renueva las reservas durante la subida y recupera las que permanecen sin renovación durante 15 minutos. El contador de intento evita que un sincronizador anterior confirme una reclamación recuperada por otro. **Pendiente de validación en dispositivo:** terminar el proceso después de registrar el respaldo y durante una subida, comprobar que WorkManager recupera las evidencias sin abrir la app y verificar que solo existe una reclamación activa por archivo. El control de estas pruebas y los demás escenarios se mantiene en la [matriz de homologación](#matriz-de-homologación-de-subida-de-evidencias).

El bloque de sincronización que antecede a las evidencias muestra el archivo actual, su avance y el total de evidencias que todavía no fueron confirmadas. Distingue **Preparando seguridad** —registro del dispositivo, consulta de destinatarios y generación local de envolturas— de **Subiendo evidencia**, que comienza recién antes de crear la intención remota. Las envolturas X25519 para varios dispositivos autorizados se calculan en hasta seis isolates, dejando al menos un procesador fuera del lote, conservando todos los destinatarios y su orden sin bloquear el isolate visual ni procesarlos secuencialmente. Si una carga falla, conserva la evidencia local, muestra el error y habilita **Reintentar**. **Pausar carga** solo aparece durante una carga activa y desactiva el reintento automático de las filas no confirmadas sin borrar su FCE; una petición que el servidor ya haya aceptado se confirma localmente antes de pausar las siguientes para no duplicarla. Cada evidencia pendiente ofrece un menú de tres puntos junto al botón de vista previa con **Cargar** y **Eliminar**. **Cargar** reclama únicamente ese archivo y conserva pausado el resto; el contador global se recalcula desde la misma outbox al terminar. El estado de cada evidencia se deriva de la outbox local: `PENDING_UPLOAD` (pendiente/pausada), `UPLOADING` (subiendo), `ERROR` (error de subida) o `AVAILABLE` (sincronizada). El mirror muestra ese estado dentro del pie de cada miniatura y el detalle inmediatamente junto a su metadata, sin presentarlo como botón.

Los cambios de outbox actualizan las pantallas combinando el detalle remoto cacheado con SQLite; no ejecutan un nuevo `GET` por cada transición. Las lecturas se coalescen y repiten una última vez si llegó otro evento durante la combinación, de modo que una respuesta lenta no pueda sobrescribir `AVAILABLE` con un snapshot anterior. Al confirmar una o varias cargas, primero se refleja inmediatamente `AVAILABLE` desde SQLite y después se ejecuta una única reconciliación remota del detalle completo en segundo plano. Las tarjetas muestran miniaturas de imágenes locales —incluidas imágenes FCE descifradas temporalmente— y de videos locales mediante un JPEG derivado y cacheado. El extractor de video prueba varios instantes y modos de seek, reduce el frame durante la extracción cuando la API lo permite y usa `ThumbnailUtils` como respaldo para MP4 reproducibles que el extractor primario no logra muestrear. Las miniaturas conservan su estado por ID incluso al salir y volver al viewport, evitando descifrar o regenerar los primeros elementos al hacer scroll. Los videos disponibles únicamente mediante URL remota conservan el icono de tipo y el estado **En servidor** hasta que exista una copia local preparada; una miniatura ya cacheada puede reutilizarse sin volver a descifrar el video. La vista previa se abre únicamente desde el botón eye; tocar el resto del card no ejecuta ninguna acción. Las evidencias con `uploadStatus = PENDING_UPLOAD` o `ERROR` muestran además un botón de eliminación, con confirmación. Si la evidencia ya está registrada en el backend, el botón llama `DELETE /api/v1/requisitions/:id/evidences/:evidenceId` y elimina también la copia local si existe; si solo existe localmente, borra la copia y su operación de outbox. Una evidencia ya `AVAILABLE`/sincronizada o que está `UPLOADING` no muestra ese botón. Los temporales descifrados o descargados se eliminan al cerrar la vista previa. Las evidencias cifradas solo pueden previsualizarse en el dispositivo que conserva la envoltura de clave local.

El panel de evidencias compartido por mirror individual y múltiple se crea de forma diferida en su primera apertura y luego permanece montado fuera de pantalla al ocultarlo. Lista el inventario completo de la requisa, conserva miniaturas y preferencias entre aperturas repetidas dentro de la misma composición responsive y mantiene vivos los previews que salen temporalmente del viewport. Cada celda usa el ID estable de la evidencia y el builder puede resolver su índice nuevo: cuando una captura o grabación se inserta al inicio, Flutter reubica los elementos existentes sin desmontarlos y solo prepara el preview nuevo. Cuadrícula y lista comparten el mismo builder y el mismo subárbol de preview; alternar la geometría no vuelve a descifrar imágenes ni a extraer thumbnails de video. Un segundo botón iconográfico activa o retira una capa `BackdropFilter` sobre esos previews ya montados: tampoco modifica el archivo, su hash ni sus metadatos.

El card de disponibilidad offline separa el inventario completo de la requisa del lote ejecutado. Su resumen principal siempre muestra cuántas evidencias están disponibles localmente, el total elegible y cuántas faltan; abrir una sola evidencia con el botón eye no reemplaza ese total por el progreso `1 de 1`. Durante una sincronización general se muestra el nombre y avance del lote actual. Al terminar correctamente vuelve al resumen global; si hubo fallos, agrega como información secundaria el resultado del último intento y conserva **Ver detalle** con los errores recuperables.

El botón eye solicita únicamente la evidencia elegida. Si su descarga inmediata falla por red, timeout o indisponibilidad temporal, se registra un worker con el ID de esa evidencia y no con toda la requisa; el modal permite **Reintentar ahora** sin iniciar una segunda descarga directa en paralelo. El botón general **Sincronizar evidencias** sí mantiene alcance de requisa completa. Los trabajos de una misma requisa se serializan y cualquier intento manual cancela primero los workers pendientes de esa requisa para evitar competencia sobre el almacén cifrado local.

WorkManager se usa como respaldo después de un fallo recuperable del intento visible. Espera conectividad, aplica reintento exponencial y conserva el alcance original —una evidencia o la requisa completa— aunque la pantalla se cierre. La notificación de progreso desaparece al finalizar y se publica una notificación de resultado separada: **Evidencia disponible offline** para una selección o **Sincronización offline completada** para un lote. Tocar el resultado abre el detalle de la requisa; no se incluyen nombres, CUD ni datos personales en el texto del sistema.

La vista previa se abre como diálogo responsive con ancho máximo en pantallas grandes y márgenes visibles en móviles; el procesamiento del archivo conserva la misma preparación asíncrona y limpieza temporal. En Android, los controles existentes de `video_player` usan `video_player_media_kit` como backend basado en FFmpeg/libmpv para ampliar la compatibilidad de contenedores y códecs; el archivo sigue siendo local y temporal durante la vista previa.

Las grabaciones del mirror reutilizan sin recodificar las muestras H.264 entregadas por el encoder de scrcpy. Al pulsar grabar, la UI muestra **Preparando…** mientras espera el siguiente keyframe; scrcpy solicita un intervalo de un segundo y el contador comienza cuando esa primera muestra posterior al toque queda escrita, sin incluir un pre-roll anterior. Si un encoder ignora esa configuración, existe un timeout defensivo de 20 segundos. SPS/PPS se escriben como CSD Annex-B, el MP4 se construye primero como `.part`, recibe un marcador EOS para cerrar la duración del último frame y se valida con `MediaMetadataRetriever` antes de calcular hash, cifrar y registrar la evidencia. Un contenedor inválido falla en **Guardando…** y nunca entra a la outbox. Al salir de la pantalla de mirror se libera la textura, el decoder y la sesión nativa; al volver se crea una textura y un decoder nuevos, evitando mostrar el último frame congelado con el canal táctil todavía activo.

El gesto pull-to-refresh usa una consulta remota estricta y reemplaza el snapshot completo del detalle —cabecera, requisa, sesiones y evidencias— antes de volver a mezclar la outbox local. Si el backend no responde, conserva la vista anterior y presenta el error en vez de aparentar una actualización parcial desde caché.

- El botón flotante **+** abre un `ModalBottomSheet` con las acciones de adquisición disponibles mientras la requisa está en `DRAFT` o `IN_PROGRESS`: en Android incluye captura, transferencia e importación; en iOS conserva únicamente la importación local.
- **Captura de pantalla:** en Android crea o reutiliza una sesión `OPEN` en el backend con `ANDROID`/`USB_OTG_SCRCPY` y abre la conexión asociada a `requisitionId` y `sessionId`.
- **Transferencia de archivos:** en Android crea o reutiliza la misma sesión y continúa en `/requisitions/:requisitionId/acquisitions/:sessionId/transfer`. El selector permite ADB en objetivos Android y MTP/PTP de solo lectura cuando un iPad publica la interfaz USB `6/1/1`; el browser MTP usa únicamente los almacenamientos y objetos que el objetivo expone. El backend conserva temporalmente el método genérico `DEVICE_TRANSFER` y la sesión `ANDROID`/`USB_OTG_ADB` hasta acordar identificadores específicos para MTP.
- **Importar archivos:** en Android e iOS selecciona uno o varios archivos mediante el selector del sistema, muestra el preview de confirmación, crea o reutiliza una sesión de tipo `FILE_CAST`/`SYSTEM_PICKER` al aceptar, cifra y registra el lote en el outbox local, y muestra su progreso junto al contenido de evidencias. Si se registra el lote sin conexión, se programa WorkManager. Al recuperar internet con la app en segundo plano, se conserva el trabajo programado y el worker procesa la outbox.
- **Sellar requisa:** solicita confirmación y llama `POST /api/v1/requisitions/:id/finalize`; el backend valida el caso y que las evidencias estén disponibles antes de cambiar el estado a `SEALED`.

## Matriz de homologación de subida de evidencias

Actualizado el 22 de diciembre de 2026. Aplica a importaciones con selector del
sistema, capturas, grabaciones y transferencias que terminan registradas en la
outbox local. Cada evidencia conserva su `requisitionId`, `sessionId`, ID de
evidencia y `clientOperationId` durante la sincronización.

La matriz distingue el comportamiento implementado, el resultado de las pruebas
anteriores y la validación de la revisión actual. Los resultados históricos se
conservan como referencia. El cambio reciente de programación persistente,
renovación de reclamaciones y exclusión entre sincronizadores todavía requiere
una nueva ejecución de pruebas y homologación en dispositivo.

### Flujo común de registro y sincronización

```mermaid
flowchart TD
    A[Confirmar importación o finalizar adquisición] --> B[Crear o reutilizar sesión]
    B --> C[Cifrar archivo FCE y calcular hashes]
    C --> D[Guardar evidencia y outbox en SQLCipher]
    D --> E[Programar respaldo antes del intento visible]
    E --> F{Backend accesible}
    F -->|Sí, app visible| G[Sincronizador de primer plano]
    F -->|Sí, app en segundo plano o cerrada| H[Worker Android]
    F -->|Sin conexión o acceso limitado| I[Conservar evidencia pendiente]
    I -->|Recuperar conectividad| J{App visible}
    J -->|Sí| G
    J -->|No| H
    G --> K{Reclamación disponible}
    H --> K
    K -->|Ocupada| L[Conservar respaldo y reintentar]
    L --> K
    K -->|Disponible| M[Reclamar evidencia en SQLCipher]
    M --> N[Preparar sesión y claves]
    N --> O[Registrar intención y enviar FCE multipart]
    O --> P{Resultado}
    P -->|Confirmado| Q[Persistir msFileId y estado sincronizado]
    P -->|Fallo recuperable| I
    P -->|Pausa, permiso o límite permanente| R[Conservar copia FCE para revisión o reintento manual]
    Q --> S[Verificar recibo remoto y actualizar detalle]
```

En Android, WorkManager programa el respaldo con una demora inicial de 30 s,
restricción de conectividad y espera exponencial desde 1 min para reintentos.
El sistema operativo decide cuándo ejecutar el trabajo según conectividad,
batería y restricciones del dispositivo. El retraso de programación favorece
la carga inmediata mientras la aplicación permanece visible.

La representación local de cada evidencia y su reflejo en la interfaz son:

| Estado de outbox | Estado visible | Significado |
|---|---|---|
| `PENDIENTE` | `PENDING_UPLOAD` | FCE guardado, en espera de conexión, turno o reactivación manual. |
| `SUBIENDO` | `UPLOADING` | Reclamación adquirida, preparación de sesión/claves o envío activo. |
| `ERROR` | `ERROR` | Intento fallido. `reintento_automatico` determina si vuelve a procesarse automáticamente. |
| `SINCRONIZADA` | `AVAILABLE` | Confirmación remota persistida con el identificador del archivo. |

Las operaciones existentes con control de acceso, sesiones locales, FCE y
recibos se validan igualmente en los intentos de WorkManager. Cuando la sesión
de adquisición se creó offline, el sincronizador resuelve su sesión remota
antes de registrar la intención de evidencia. Una subida confirmada puede liberar
su copia cifrada bajo presión de almacenamiento según la política de recibos.

### Registro de pruebas anteriores

Los siguientes registros provienen de [AUTH_SESSION_REFRESH.md](../AUTH_SESSION_REFRESH.md).
El entorno documentado fue un Pixel 8 Android con flavor `development` y Auth
configurado con access de 60 s y refresh de 180 s en las primeras pruebas. Se
mantuvieron los horarios UTC reportados en el registro original.

| Referencia | Prueba ejecutada | Resultado observado |
|---|---|---|
| H01 | Importación sin red de 6 imágenes, 5,9 MB, y recuperación de conexión. | Las seis obtuvieron HTTP 201 y hubo una renovación de access. Se detectó que el listener visible cancelaba el worker al recuperar red en segundo plano. El problema se corrigió posteriormente. |
| H02 | Importación offline de 2 videos, 37,7 MB, app en segundo plano con pantalla bloqueada y retorno de internet a las 19:21:42 UTC. | Worker iniciado a las 19:21:42, refresh 201 a las 19:21:43, subidas 201 a las 19:21:47 y 19:21:51, `Worker result SUCCESS` a las 19:21:51. Se verificaron 17 evidencias totales al reabrir la app, incluidas las 8 nuevas de H01 y H02. |
| H03 | Imagen sintética persistida como `PENDIENTE`, trabajo registrado y terminación del proceso desde el segundo plano sin forzar detención. | Android creó otro proceso a las 19:34:48 UTC. Refresh 201 a las 19:34:49, multipart 201 y `Worker result SUCCESS` a las 19:34:50. Tras reabrir la app se verificaron 18 evidencias totales y la imagen sincronizada. |
| H04 | Renovación preventiva, reanudación desde segundo plano, rotación concurrente, refresh rechazado y pruebas HTTP. | Se observaron 39 solicitudes de negocio 200 y tres renovaciones exitosas. Se verificó el rechazo de un refresh expirado y se registraron 16 pruebas automatizadas aprobadas en la revisión anterior, incluida la simulación de vigencias de producción. |

H03 cubrió el cierre del proceso con una evidencia `PENDIENTE` y trabajo ya
registrado. La interrupción posterior a la reclamación `SUBIENDO`, incluida la
confirmación HTTP recibida antes de persistir el resultado local, continúa
pendiente de prueba física con la revisión actual.

### Android, conectividad y ciclo de vida

En todas las pruebas utilizar una requisa de desarrollo editable, una cuenta
autorizada con `REQUISAS_CREAR_EVIDENCIA` y `REQUISAS_SINCRONIZAR`, y archivos de
prueba con tamaño y hash conocidos. Para probar sin conexión, preparar el
catálogo y detalle de la requisa mientras el usuario se encuentra conectado.

La columna **Estado actual** es el control de homologación. Cambiar a `Aprobada`
cuando se haya verificado el resultado esperado en el build indicado en el
registro de ejecución. `Revalidar` indica que existe una prueba histórica y que
falta repetirla en el build actual. `Pendiente` indica que todavía no consta una
ejecución completa de ese escenario. Los casos de plataforma sin implementación
completa se indican explícitamente.

| ID | Escenario y procedimiento | Resultado esperado | Registro previo | Estado actual |
|---|---|---|---|---|
| SUB-01 | App visible, conexión estable, importar un archivo y confirmar. | FCE y outbox persistidos, respaldo registrado antes de la primera subida, progreso de preparación y envío, HTTP 201 y `AVAILABLE`. | Implementado | Pendiente |
| SUB-02 | App visible, conexión estable, importar un lote de imágenes, videos y documentos. | Cada ID se sincroniza una sola vez, el progreso y el total se actualizan, y el respaldo finaliza cuando no queda trabajo automático. | Implementado | Pendiente |
| SUB-03 | App visible sin internet; importar y confirmar en una requisa preparada offline. | Sesión local si corresponde, FCE cifrado y outbox `PENDIENTE`, trabajo persistente registrado, sin intentar subir hasta contar con red accesible. | H01, H02 | Revalidar |
| SUB-04 | Con evidencias pendientes y app visible, recuperar internet. | El listener de conectividad verifica el backend, resuelve la sesión remota si hace falta e inicia la subida automática. | H01 (retorno de conexión, sin aislar primer plano) | Pendiente de recorrido específico |
| SUB-05 | Cortar internet con app visible mientras se envía el multipart y restaurarlo. | La evidencia conserva el FCE y pasa a error recuperable o queda en reserva hasta recuperar el intento. La carga se repite con la clave de idempotencia original. | Implementado | Pendiente |
| SUB-06 | Mantener Wi-Fi o datos conectados con el backend inaccesible, luego restaurarlo. | Conectividad limitada, conservación de pendientes, reintento cuando el backend vuelve a estar accesible. | Implementado | Pendiente |
| SUB-07 | Iniciar una subida online y enviar la app al launcher manteniendo internet. | Puede continuar el intento visible si el engine sigue activo; el respaldo conserva la operación y evita una segunda reclamación simultánea. | Implementado | Pendiente |
| SUB-08 | Importar sin internet; dejar la app en segundo plano y recuperar internet. | El listener de la app oculta conserva el respaldo; el worker valida Auth y procesa la outbox sin interacción del usuario. | H01, H02 | Revalidar |
| SUB-09 | Importar sin internet; enviar app a segundo plano, bloquear pantalla y recuperar internet. | Worker Android procesa todos los archivos automáticos y finaliza correctamente con la pantalla apagada. | H02 | Revalidar |
| SUB-10 | Importar offline, verificar `PENDIENTE` y trabajo registrado; cerrar el proceso normalmente y recuperar conexión. | Android inicia el worker sin abrir la interfaz, procesa la evidencia y persiste la confirmación. Al reabrir se muestra el resultado. | H03 (proceso cerrado con trabajo registrado; retorno de red durante el cierre sin registro específico) | Pendiente de recorrido completo |
| SUB-11 | Confirmar un archivo online; detener el proceso justo después de registrar WorkManager y antes de la reclamación visible. | La tarea programada permanece y termina la carga sin abrir la app nuevamente. | Implementado en la revisión actual | Pendiente |
| SUB-12 | Terminar el proceso cuando la fila ya está `SUBIENDO`, durante la preparación de sesión/claves o antes del multipart. | El worker conserva su reintento mientras la reserva está vigente. Tras caducar, vuelve a reclamar el mismo ID y continúa el envío. | Implementado en la revisión actual | Pendiente |
| SUB-13 | Terminar el proceso en pleno envío multipart con la red disponible. | El archivo FCE permanece. Tras caducar la reserva, WorkManager repite la carga completa sin duplicar la evidencia remota. | Implementado en la revisión actual | Pendiente |
| SUB-14 | Interrumpir el proceso mientras se sube, dejarlo cerrado sin internet y recuperar conexión posteriormente. | No hay subida sin red; el trabajo sigue programado y recupera la reclamación caducada al poder ejecutarse. | Implementado en la revisión actual | Pendiente |
| SUB-15 | Cerrar la app desde recientes con evidencia guardada y respaldo registrado; mantener internet. | El cierre normal de la interfaz permite que Android ejecute el worker persistente según las restricciones del equipo. | H03 cubre terminación del proceso | Pendiente de recorrido específico |
| SUB-16 | Reiniciar el teléfono con evidencias pendientes y trabajo registrado. Desbloquearlo y recuperar red disponible. | WorkManager restaura el trabajo programado y la outbox cifrada conserva IDs y archivos. La ejecución depende de disponibilidad del almacenamiento seguro y sesión. | Persistencia provista por Android | Pendiente |
| SUB-17 | Usar **Forzar detención** desde los ajustes de Android con una evidencia pendiente y conexión activa. Después abrir la app. | Durante la detención no se espera ejecución del worker. Al abrir, se restaura la sesión y se vuelve a procesar el trabajo automático conservado. | Limitación del sistema documentada | Pendiente de comprobar reapertura |
| SUB-18 | Alternar Wi-Fi y datos móviles durante una carga. | El cambio de transporte puede producir un fallo recuperable. Se conserva el FCE y se reintenta al existir conexión con el backend. | Implementado | Pendiente |
| SUB-19 | Completar la subida visible antes de que Android despierte el respaldo. | El worker detecta que la outbox automática está vacía, finaliza sin registrar otra evidencia y evita una consulta de autenticación innecesaria. | Implementado en la revisión actual | Pendiente |
| SUB-47 | Repetir H03: comprobar una fila `PENDIENTE` y su trabajo registrado, enviar la app al launcher y terminar el proceso sin marcar el paquete como detenido. | Android crea un proceso para WorkManager, valida o renueva la sesión, sube la evidencia y registra `SINCRONIZADA` sin reabrir la interfaz. | H03 | Revalidar |

La persistencia de tareas Android ante reinicios de la aplicación y del equipo
corresponde a [WorkManager — trabajo persistente](https://developer.android.com/develop/background-work/background-tasks/persistent).
La matriz conserva SUB-16 como pendiente porque aún falta comprobarlo con la
configuración de File Cast y sus datos cifrados.

### Exclusión, recuperación e idempotencia

```mermaid
sequenceDiagram
    participant UI as Engine visible
    participant DB as SQLCipher
    participant WM as WorkManager
    participant API as Backend
    UI->>DB: Guardar FCE y outbox pendiente
    UI->>WM: Registrar respaldo persistente
    UI->>DB: Reclamar evidencia
    DB-->>UI: SUBIENDO, intento 1
    WM->>DB: Comprobar trabajo y reclamar
    DB-->>WM: Reserva vigente
    Note over WM: Conservar reintento
    UI->>API: Enviar FCE con clientOperationId
    alt El proceso continúa
        UI->>DB: Renovar reserva mientras trabaja
        API-->>UI: Confirmación
        UI->>DB: Confirmar intento 1
    else El proceso termina
        Note over DB: Reserva caduca sin renovación
        WM->>DB: Recuperar evidencia
        DB-->>WM: SUBIENDO, intento 2
        WM->>API: Reintentar con mismo clientOperationId
        API-->>WM: Confirmación
        WM->>DB: Confirmar intento 2
    end
```

La reclamación se renueva cada minuto y caduca después de 15 min sin renovación.
La recuperación depende también de la planificación del siguiente worker. La
actualización terminal de la outbox exige que el número de intento coincida con
la reclamación vigente. El multipart utiliza el `clientOperationId` original
como `Idempotency-Key`. La intención puede usar otra clave de idempotencia por
intento debido a la aleatoriedad de las envolturas, conservando el ID y los hashes
de la evidencia para su resolución en el backend.

| ID | Escenario y procedimiento | Resultado esperado | Registro previo | Estado actual |
|---|---|---|---|---|
| SUB-20 | Provocar coincidencia de primer plano y WorkManager con dos o más archivos pendientes. | SQLCipher concede un turno de subida y el siguiente sincronizador espera sin reclamar simultáneamente el mismo archivo. | H02 (coincidencia de engines y refresh), prueba de regresión creada | Pendiente |
| SUB-21 | Mantener un intento durante varios intervalos de renovación y hacer coincidir un worker. | `actualizado_at` de la reclamación se renueva. No se considera caducada una subida que continúa activa. | Implementado | Pendiente |
| SUB-22 | Simular una reserva caducada e intentar confirmar tanto el propietario anterior como el nuevo. | Se incrementa `intentos` al recuperar. Solo la reclamación vigente puede modificar el estado terminal local. | Prueba de regresión creada | Pendiente |
| SUB-23 | Permitir que el backend acepte el multipart e interrumpir la app antes de `markUploaded`. | El siguiente intento conserva ID, hash y clave original del multipart; se obtiene la confirmación del mismo archivo y hay una sola evidencia remota. | Prueba de regresión con recuperación simulada creada | Pendiente de prueba integrada |
| SUB-24 | Subir un lote y provocar fallo recuperable en uno de los archivos. | Cada archivo exitoso queda `SINCRONIZADA`; los fallidos conservan FCE y reintento. Una nueva carga procesa lo que siga pendiente. | Implementado | Pendiente |
| SUB-25 | Probar archivos grandes con red lenta, timeout HTTP y recuperación posterior. | Se conserva el FCE íntegro y se reintenta el archivo completo. El timeout predeterminado de la petición multipart es de 60 s. La subida por partes continúa pendiente de implementación. | H02 cubre videos por 37,7 MB, sin timeout registrado | Pendiente de prueba con timeout |
| SUB-26 | Confirmar importación de múltiples archivos y registrar otro mientras un worker está acabando. | El alta de trabajo sucesor conserva las nuevas operaciones; el worker finaliza solo cuando no quedan filas reintentables ni reservas automáticas activas. | Implementado en la revisión actual | Pendiente |

### Autenticación, autorización y control manual

| ID | Escenario y procedimiento | Resultado esperado | Registro previo | Estado actual |
|---|---|---|---|---|
| SUB-27 | Subir con access vigente en primer plano. | Se reutiliza el bearer vigente y la operación se confirma. | H04, HTTP y renovación previos | Pendiente de recorrido integrado |
| SUB-28 | Subir en la ventana preventiva de vencimiento del access. | Auth renueva el par de tokens y la carga usa la credencial vigente. | H04 | Pendiente de recorrido integrado |
| SUB-29 | Con app oculta o cerrada, dejar vencer el access manteniendo refresh válido y recuperar conexión. | Worker valida la sesión, ejecuta refresh y continúa por sí mismo. | H02, H03 | Revalidar |
| SUB-30 | Forzar un HTTP 401 recuperable durante el multipart. | Se intenta renovar una vez, se vuelve a abrir el FCE desde disco y se conserva la misma clave de idempotencia. | H04, pruebas HTTP previas | Revalidar |
| SUB-31 | Dejar vencer el refresh token con archivos pendientes. Iniciar sesión de nuevo con la misma cuenta. | La carga requiere autenticación vigente. Las evidencias cifradas permanecen y se pueden reactivar después de recuperar la sesión. | H04 (rechazo de refresh expirado) | Pendiente de recorrido completo |
| SUB-32 | Interrumpir temporalmente Auth mientras el worker tiene conectividad. | El fallo temporal mantiene las credenciales y la outbox disponibles para otro intento. | Implementado | Pendiente |
| SUB-33 | Cerrar sesión con evidencias pendientes o una carga activa y volver a ingresar con la misma cuenta. | Se detienen las subidas automáticas ligadas a la sesión anterior. Las evidencias se conservan y pueden reactivarse con permisos vigentes. | Implementado | Pendiente |
| SUB-34 | Cambiar de cuenta con evidencias pendientes del usuario anterior. | El trabajador y la UI consultan únicamente la outbox de la cuenta autenticada. Los archivos previos permanecen separados. | Implementado | Pendiente |
| SUB-35 | Revocar permisos de carga o el acceso a la requisa antes o durante la sincronización, incluida una respuesta 403 o 404. | La app o el worker comprueban permisos vigentes, pausa el trabajo afectado cuando corresponde y conservan las evidencias cifradas. | Implementado | Pendiente |
| SUB-36 | Pulsar **Pausar carga** durante un multipart y conservar otra requisa con pendientes. | La petición ya en curso puede confirmar su resultado; los siguientes archivos de la requisa quedan pausados sin afectar el respaldo de otras requisas. | Prueba de regresión creada | Pendiente |
| SUB-37 | Pulsar **Reintentar** sobre una requisa pausada. | Se reactivan sus filas pendientes, se registra respaldo y se reintenta automáticamente o en primer plano. | Implementado | Pendiente |
| SUB-38 | Pulsar **Cargar** sobre una sola evidencia cuando hay varias pausadas. | Se reactiva únicamente el archivo seleccionado; los demás conservan la pausa. | Implementado | Pendiente |
| SUB-39 | Provocar rechazo del servidor por tamaño máximo (HTTP 413 o mensaje de límite de carga reconocido). | La evidencia local permanece con error; se desactiva su reintento automático y se habilita el reintento manual. Validar la respuesta real del backend. | Implementado | Pendiente |

### Límites antes del registro local y plataformas

| ID | Escenario y procedimiento | Resultado esperado | Estado actual |
|---|---|---|---|
| SUB-40 | Cancelar la selección en el diálogo de preview. | La requisa no registra nuevas sesiones ni evidencias con ese lote. | Pendiente |
| SUB-41 | Cerrar el proceso o agotar el espacio mientras un archivo todavía se está cifrando, antes de confirmar su fila de outbox. | Los archivos ya registrados conservan su recuperación. El archivo que no completó su registro local exige repetir la importación o recuperación correspondiente. | Pendiente |
| SUB-42 | Interrumpir entre el commit local y el registro del respaldo o simular que el scheduler no puede registrar el trabajo. | El FCE y la fila persistida quedan recuperables. Si no existe otro trabajo programado habrá que abrir la app para activar el reintento. En Android la recuperación autónoma se contempla tras el registro del respaldo, con sesión vigente y ejecución permitida por el sistema. | Límite conocido, pendiente de prueba |
| SUB-43 | iOS/iPadOS, importar online y sincronizar con la app visible. | Registro FCE, outbox y subida en primer plano. | Implementado, pendiente de homologación |
| SUB-44 | iOS/iPadOS, importar offline, recuperar internet con la app visible y volver desde segundo plano. | Se conservan las evidencias en la outbox y la app puede reanudar el trabajo cuando vuelve a estar activa con conexión. | Implementado, pendiente de homologación |
| SUB-45 | iOS/iPadOS, iniciar subida y enviar la app a segundo plano. | Puede continuar durante el tiempo de ejecución concedido por el sistema. El archivo queda recuperable localmente si se suspende la ejecución. | Cobertura limitada, pendiente de homologación |
| SUB-46 | iOS/iPadOS, terminar completamente la app antes o durante una subida y recuperar internet sin abrirla. | Para la recuperación autónoma con el proceso terminado se requiere implementar transporte y planificación persistentes específicos de iOS. | Pendiente de implementación |

La versión instalada del plugin WorkManager para iOS utiliza `beginBackgroundTask`
para la tarea de una sola ejecución. iOS concede tiempo de ejecución limitado a
ese mecanismo. Los controles de conectividad, demora y reintento descritos para
WorkManager en Android deben homologarse por plataforma. [Documentación de Apple sobre ejecución en segundo plano](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time).

Así, las subidas de iOS con la app cerrada completamente y la reanudación por
partes de un archivo interrumpido siguen siendo capacidades pendientes de
implementación. La outbox FCE constituye la base para recuperar los archivos
registrados al abrir nuevamente la app.

### Pruebas de regresión de la revisión actual

Las siguientes pruebas se añadieron a [evidence_sync_service_test.dart](../../test/data/services/evidence_sync_service_test.dart).
Las cinco están pendientes de ejecución por el propietario. Simulan la lógica de
programación, la persistencia y los intentos mediante dobles de prueba; la matriz
física anterior conserva los recorridos que requieren Android, SQLCipher,
WorkManager, Auth y backend reales.

| ID | Verificación | Casos relacionados | Estado |
|---|---|---|---|
| REG-01 | La subida visible espera la programación del respaldo y nunca cancela el worker. | SUB-01, SUB-11 | Pendiente |
| REG-02 | Una reserva vigente mantiene WorkManager reintentable y el worker puede finalizar al vaciarse la outbox automática. | SUB-12, SUB-13, SUB-19, SUB-20 | Pendiente |
| REG-03 | Pausar una requisa conserva el trabajo programado de las demás. | SUB-36 | Pendiente |
| REG-04 | El worker recupera una subida interrumpida simulada conservando la clave de idempotencia original. | SUB-13, SUB-23 | Pendiente |
| REG-05 | Una reclamación vigente excluye otro sincronizador y el número de intento invalida la confirmación de una reserva caducada. | SUB-20, SUB-22 | Pendiente |

Las pruebas previas de renovación e idempotencia se encuentran en
[auth_session_service_test.dart](../../test/data/services/auth_session_service_test.dart)
y [http_refresh_test.dart](../../test/core/network/http_refresh_test.dart). Los
resultados históricos pueden consultarse en el registro H04; deben volver a
ejecutarse con los cambios actuales para cerrar SUB-27 a SUB-32.

### Prioridad de homologación y registro de resultados

- [ ] Ejecutar REG-01 a REG-05 y la suite previa de Auth/HTTP con el build de revisión.
- [ ] Repetir SUB-01 a SUB-04, SUB-08 a SUB-10, SUB-19 y SUB-47 para confirmar la carga normal, offline y el respaldo sin operaciones redundantes.
- [ ] Completar SUB-11 a SUB-14 y SUB-20 a SUB-23 para validar la modificación reciente frente a interrupciones y concurrencia reales.
- [ ] Completar SUB-05 a SUB-07, SUB-15 a SUB-18 y SUB-24 a SUB-26 para cubrir transporte, reinicios, archivos grandes y lotes simultáneos.
- [ ] Completar SUB-27 a SUB-39 y SUB-40 a SUB-42 para validar autenticación, autorización, pausa y límites del registro local.
- [ ] Homologar SUB-43 a SUB-45 en iOS/iPadOS.
- [ ] Implementar la recuperación autónoma de iOS con la app terminada (SUB-46) y homologarla después de su implementación.
- [ ] Definir e implementar la reanudación por partes para archivos grandes y repetir SUB-25 con esa capacidad.

Registrar cada ejecución de la matriz en una fila nueva. Cuando un caso se
apruebe, anotar el build en su estado y vincular la ejecución correspondiente.
Si falla, conservar el resultado previo y abrir una corrección asociada al ID.

| Fecha/hora UTC | ID de caso | Commit/build/flavor | Dispositivo y SO | Resultado (aprobada/fallida/bloqueada) | Evidencia de prueba y observaciones |
|---|---|---|---|---|---|
| — | — | — | — | Pendiente | — |

Para cerrar cada caso integrado registrar el estado de la outbox antes y después,
`reintento_automatico`, número de intentos, estado del trabajo WorkManager cuando
aplique, respuestas HTTP relevantes, ID local y `msFileId`, tamaño y hash FCE, y
resultado visible al reabrir la requisa. Excluir tokens y datos personales de las
capturas y registros. Verificar que las evidencias confirmadas existan una sola
vez en el backend y que los archivos sin confirmación permanezcan recuperables
localmente.

## Estructura

```text
lib/domain/models/requisition_detail.dart
lib/domain/models/evidence_upload_progress.dart
lib/domain/repositories/requisition_detail_repository.dart
lib/data/services/evidence_picker_service.dart
lib/data/services/evidence_sync_service.dart
lib/data/services/requisition_detail_service.dart
lib/data/services/evidence_preview_service.dart
lib/data/services/android_evidence_video_thumbnail_service.dart
lib/data/services/requisition_service.dart
lib/data/repositories/remote_requisition_detail_repository.dart
lib/data/repositories/remote_requisition_repository.dart
lib/domain/services/evidence_preview_service.dart
lib/domain/services/evidence_video_thumbnail_service.dart
lib/ui/features/requisitions/detail/
├── widgets/evidence_preview_sheet.dart
├── widgets/import_evidence_preview_dialog.dart
├── widgets/case_detail_sheet.dart
├── widgets/participant_role_dropdown.dart
├── widgets/participants_sheet.dart
├── view_models/requisition_detail_view_model.dart
└── views/
    └── requisition_detail_view.dart
lib/ui/core/widgets/evidence_thumbnail.dart
lib/ui/core/widgets/evidence_video_thumbnail.dart

lib/ui/features/acquisition/transfer/
├── view_models/file_transfer_view_model.dart
├── views/file_transfer_view.dart
└── widgets/file_transfer_widgets.dart
```

## Límite iOS

En iOS/iPadOS las acciones de captura por ADB/scrcpy y transferencia ADB no se muestran, porque el canal Android no existe. La pantalla de conexión conserva un fallback si se alcanza por una ruta externa, pero no inicia adquisición. Importar archivos permanece disponible mediante los selectores del sistema.

## Deuda

- El detalle, sesiones, vínculo a caso, gestión jerárquica de roles y evidencias remotas ya se leen/escriben contra el backend; la importación local usa selección múltiple, preview de confirmación, outbox cifrada y progreso de sincronización por lote. Falta validar el flujo probatorio completo en un entorno integrado.
- La galería y el preview remoto de evidencias sin cifrado ya están conectados. Las evidencias cifradas de otro dispositivo no se pueden previsualizar porque el backend no devuelve la envoltura de clave del dispositivo emisor.
- La compatibilidad de video depende de que el archivo no esté corrupto, protegido por DRM o use un códec propietario ausente del build nativo; `media_kit` amplía la cobertura, pero no convierte automáticamente archivos dañados.
- El cierre explícito de una sesión (`POST /api/v1/requisitions/:id/sessions/:sessionId/complete`) todavía no está conectado al ciclo de salida de las pantallas de adquisición.
- Transferencia ADB desde almacenamiento compartido está implementada como vertical local; falta validación física, persistencia probatoria y backend.
- ADB/scrcpy conserva alcance Android. La adquisición de un iPhone objetivo desde un inspector Android queda documentada como PoC futura separada: mirror por HDMI/UVC y archivos mediante `libimobiledevice`/AFC de solo lectura; no está implementada todavía.
