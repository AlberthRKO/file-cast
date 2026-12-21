# Plan de implementación de evidencias de File Cast en JL2

**Estado** · Fase 1 implementada en código. Migración y validación móvil pendientes. Catálogo y vista previa JL2 quedan en las fases siguientes.

**Fecha de revisión** · 14 de diciembre de 2026.

## 1. Resultado que debe entregar la integración

En el detalle de un caso penal, JL2 tendrá una pestaña **Evidencias** y un acceso **Evidencias** en cada fila de **Sujetos**. El acceso de la fila abre la misma pestaña con el filtro de la persona. La tabla y el panel lateral seguirán la línea gráfica de la V2 del mockup. La variante con pestaña es la referencia de implementación. El panel lateral sirve para mostrar la ficha y, cuando corresponda, la vista previa.

- **Caso → requisa.** Un caso tiene cero o una requisa. Una requisa por persona puede existir sin caso. Cuando se vincula, reclama el único vínculo permitido para ese caso. Una requisa vinculada conserva su caso durante su ciclo ordinario, incluso al sellarse o eliminarse lógicamente. Una corrección del vínculo requiere un flujo institucional auditado aparte.
- **Evidencia → persona.** Cada evidencia admite cero o un `personaId` válido. Puede registrarse y sincronizarse sin sujeto, y vincularse después desde **Anclar a sujeto** en la app. Un caso puede tener muchos sujetos y una persona puede tener muchas evidencias. La reasignación móvil reemplaza el vínculo activo y conserva el historial.
- **Históricos.** Una evidencia confirmada sin vínculo, nueva o anterior, aparece bajo **Sin asignar** si la política de visibilidad lo permite. La categoría se oculta si no hay resultados visibles. Un vínculo histórico múltiple, ambiguo o sin correspondencia con el caso requiere revisión. No se presenta como evidencia sin asignar ni se atribuye por inferencia.
- **JL2 de consulta.** Un perfil consulta la ficha. Otro puede consultar la ficha y abrir el archivo. Ambos usan la sesión de JL2 y el alcance que ya tienen sobre el caso. Participar en la requisa no es requisito para el acceso web. File Cast móvil conserva captura, importación, asignación, sincronización, eliminación y sellado.
- **Origen e integridad.** La fecha de captura, la requisa, la sesión, los identificadores, los hashes y el objeto original conservan su significado. La fecha de creación de la requisa sigue tomándose al pulsar **Iniciar requisa** en la app. La vista previa es temporal y el archivo FCE sigue almacenado cifrado.

### Repositorios revisados

| Repositorio | Rama y revisión local | Responsabilidad |
| --- | --- | --- |
| `fiscalia/apps/file_cast` | `dev` · `3d8f5a0` | Captura, asignación y manejo del conflicto al crear o vincular una requisa. Aquí vive el plan. |
| `fiscalia/file-cast-back` | `dev-alberth` · `82311df` | Restricciones de dominio, consulta por caso, autorización técnica, recuperación de claves y archivos. |
| `fiscalia/api-gw` | `dev-alberth` · `d2332da42` | API pública de JL2, sesión, permisos, acceso al caso, reglas de reserva y puente interno. |
| `fiscalia/jl2/frontend` | `dev-alberth` · `9fab21f06` | Pestaña, acceso desde Sujetos, catálogo, ficha y visor web. |

El checkout de la app estaba en `dev` y no tenía una referencia local a `dev-alberth`. Verificar la rama de destino de la implementación móvil antes de abrir su MR. El alta de roles y permisos en `ms-auth` es una dependencia de configuración institucional.

## 2. Identificadores y estado de partida

| Identificador | Significado y uso |
| --- | --- |
| `casoId` | Identificador oficial del caso en JL2. En File Cast corresponde a `RequisitionCase.externalCaseId`. El gateway resuelve el identificador de ruta según la convención vigente de JL2 y pasa el entero canónico al servicio interno. |
| CUD | Identificador visible de la denuncia. Sirve para búsqueda y reconciliación de vínculos históricos. El caso se valida por el identificador canónico antes de crear un vínculo nuevo. |
| `personaId` | Identificador de la persona individual. En las dos filas de ejemplo coincide con `suprPersona.id`. El filtro y la asignación usan ese identificador dentro de un caso determinado. |
| `id` de la fila de Sujetos | Identificador del sujeto procesal en ese caso. Es distinto de `personaId`. Si una persona tiene más de un registro procesal en el mismo caso, el filtro por persona puede devolver el mismo conjunto de evidencias desde ambas filas. |
| `requisitionId`, `sessionId`, `evidenceId` | Identificadores de File Cast. El servidor resuelve la requisa desde el caso y comprueba que cada evidencia pertenezca a esa requisa. |

**File Cast.** Prisma ya garantiza un único caso vigente por requisa. El índice histórico de vínculos de evidencia evita repetir el mismo par activo evidencia–sujeto, pero una evidencia puede tener dos vínculos activos a personas distintas. El DTO usa `personIds` y acepta listas vacías o múltiples. Los selectores móviles revisados son individuales, pero Mirror y Transferencia pueden construir una lista vacía. El catálogo remoto actual lista por requisa. El contenido FCE se sirve por un puente privado y las rutas actuales están bajo la política de `inspector`.

**JL2.** Vue Router monta el detalle bajo `/denuncias/caso/:id`. `CasoPage.vue` arma las pestañas desde `ARRAY_CASO_TABS`, `CASO_CASO_TABS_MAP` y `hasPermission`. `SujetoCasoPage.vue` usa la API de sujetos bajo `v1/supr/caso-personas/sujetos/caso/:casoId`. En el gateway, `CasosService.tieneAccesoCaso` considera asignaciones, suplencia y permisos territoriales, de oficina o división. El arranque registra una aplicación pública y otra interna, que aloja `/v1/file-cast/casos/por-cud`. Esta última sirve a las búsquedas de File Cast y no sustituye la autorización del usuario del portal. El controlador de casos ya tiene un ejemplo `v2` con `AuthGuardRolPerm`, `Usuario` y `RolesPermisos` de `ms-auth`.

## 3. Permisos, alcance y escenarios

Registrar en la aplicación `jl2` de `ms-auth` los dos permisos y ofrecer dos roles funcionales. Los mismos permisos pueden incorporarse a roles existentes. El gateway autoriza con los permisos efectivos, no con el nombre del rol.

| Rol propuesto | Permisos efectivos | Acciones |
| --- | --- | --- |
| `JL2_EVIDENCIAS_CONSULTA` | `JL2_EVIDENCIAS_VER_METADATOS` | Ver pestaña y acceso desde Sujetos, listar, filtrar y consultar ficha. |
| `JL2_EVIDENCIAS_VISUALIZADOR` | `JL2_EVIDENCIAS_VER_METADATOS` y `JL2_EVIDENCIAS_VER_CONTENIDO` | Consultar metadatos y solicitar una vista previa autorizada. |

| Escenario | Resultado |
| --- | --- |
| Consulta + acceso vigente al caso | Ficha de las evidencias visibles. La apertura directa se deniega. |
| Visualizador + acceso vigente al caso, sin participación en la requisa | Puede abrir el contenido permitido con su sesión de JL2. |
| Superadmin con permiso de metadatos | Solo ficha, dentro del alcance de casos que tenga en JL2. |
| Superadmin con ambos permisos y alcance global previamente concedido en JL2 | Puede abrir las evidencias autorizadas en ese alcance. La reserva sigue aplicando y la entrega queda auditada. |
| Usuario con permiso de contenido y caso fuera de su alcance | Se deniega el acceso aunque conozca el enlace o el UUID de la evidencia. |
| Usuario con acceso al caso pero sin autorización para una persona o evidencia reservada | La política del caso rige filas, nombres, filtros, conteos y apertura. Si la reserva no se puede resolver, se deniega la operación afectada. |
| Archivo autorizado sin clave de recuperación utilizable, formato no habilitado o tamaño fuera del límite | Ficha visible y estado específico de vista previa no disponible. |

La ruta web ordinaria no pide motivo cada vez. Si se necesita acceso excepcional fuera del alcance vigente, queda para un flujo independiente con permiso propio, motivo y auditoría. El acceso administrativo de `inspector` conserva su política actual.

## 4. File Cast móvil

**Pantallas** · Creación, detalle y vinculación al caso, importación, Mirror individual o múltiple y transferencia. Revisar cualquier otro flujo habilitado que registre una evidencia, incluida la transferencia vía MTP/PTP donde aplique.

1. **Importación desde el inspector.** Si la requisa tiene CUD y sujetos seleccionables, elegir un sujeto para el lote o **Continuar sin sujeto** antes de abrir el selector. La requisa personal sin CUD abre directamente el selector y asigna lo importado a la persona principal al sincronizar. **Importar archivos** abre el explorador. **Importar fotos y videos** abre la selección múltiple de la galería del sistema. iOS conserva su integración PhotoKit.
2. **Anclaje existente.** El detalle con CUD permite **Anclar a sujeto** a una evidencia que ya existe en el servidor. Mantener su selección individual, permisos y requisito de conexión.
3. **Adquisición y sincronización.** Mirror, grabación y transferencia conservan su flujo. La requisa personal sin caso asigna la persona principal por defecto. Conservar UUID, sesión, FCE y outbox.
4. **Históricos.** Mantener los registros y sus archivos. Reconciliar los vínculos múltiples existentes antes de aplicar el índice único de vínculos activos.
5. **Conflicto por caso ocupado.** Manejar `REQUISITION_CASE_ALREADY_LINKED` en la creación y la vinculación. Mostrar **Este caso ya tiene una requisa** y ofrecer **Abrir requisa existente** únicamente cuando la respuesta autorizada incluya su identificador. Evitar crear sesión, entrar a adquisición o descartar la requisa por persona ante un conflicto.
6. **Vista móvil.** Mantener el estilo y la composición adaptativa actuales. El botón abre la ruta central existente. Las Views muestran estado y emiten intenciones. Los ViewModels no navegan. Conservar los protocolos nativos y la adquisición offline.

**Puntos de trabajo** · `lib/ui/features/requisitions/create/view_models/create_requisition_view_model.dart`, `lib/ui/features/requisitions/detail/view_models/requisition_detail_view_model.dart`, `lib/ui/features/acquisition/shared/widgets/acquisition_subject_picker_sheet.dart`, ViewModels de `mirror` y `transfer`, `lib/data/services/evidence_sync_service.dart`, `requisition_creation_service.dart` y repositorios de detalle y adquisición. Aplicar las skills Flutter y las reglas de [AGENTS.md](../AGENTS.md) al implementar.

## 5. Backend File Cast

### 5.1 Modelo, validación y migración

- **Unicidad por caso.** Crear un índice único parcial en `casos_requisa(sistema_externo, caso_externo_id)` para el vínculo vigente con ID canónico. Reutilizar un único valor canónico para JL2, cuya integración actual usa `CASO`, y reconciliar variantes anteriores antes del índice. Mantener la restricción vigente por `requisa_id`. Si la política futura admite corregir vínculos, definir la custodia y la regla de reutilización del caso antes de abrir ese flujo.
- **Unicidad por evidencia.** Crear un índice único parcial en `vinculos_evidencia_sujeto(evidencia_id)` con `desanclado_at IS NULL`. Este índice garantiza **como máximo uno**. La creación, sincronización y actualización admiten cero o un vínculo. Los cambios de asignación conservan el historial. Conserva el índice del historial durante la transición. El índice compuesto por par y fecha que existe en la rama no cubre esta regla.
- **ID canónico.** En creación por CUD y vinculación posterior, resolver el caso y los sujetos en la fuente institucional. Exigir `externalCaseId` positivo para vínculos nuevos. Si llegan ID y CUD, comprobar que coinciden con el mismo caso. El backend consulta la correspondencia vigente con `personaId`. El normalizador puede adoptar el `personaId` de primer nivel cuando el contrato de origen lo exponga y verificarlo contra `suprPersona.id` si vienen ambos. Un snapshot sirve de contexto histórico y no define por sí solo la pertenencia vigente.
- **Consistencia en todas las entradas.** Compartir validaciones entre `POST /requisitions`, `POST /requisitions/:id/case-links`, operaciones equivalentes de sync, intención de evidencia, upload directo y múltiple, actualización de sujetos y finalización de una intención pendiente. Validar la longitud antes de deduplicar. Una evidencia nueva acepta `personIds` omitido, vacío o con una persona válida. La requisa personal asigna al sujeto principal por defecto. El backend admite `metadata.skipAutomaticSubject` en intenciones de importación ya generadas. La app actual usa la asignación automática para la requisa personal sin CUD. Verificar la pertenencia al CUD actual al anclar. Un reintento de una evidencia ya confirmada debe seguir su contrato de compatibilidad e idempotencia. Clasificar aparte las intenciones antiguas aún no finalizadas.
- **Concurrencia.** Tratar un choque del índice del caso como `409 REQUISITION_CASE_ALREADY_LINKED`. Diferenciar ese conflicto del replay por UUID ya creado y de colisiones en otros índices. Un reintento del mismo vínculo a la misma requisa devuelve el estado vigente sin duplicar el evento. La respuesta puede incluir `requisitionId` solo después de verificar que el actor puede abrirla. En reasignación, cerrar y crear los vínculos dentro de una transacción. Serializar o usar la versión existente para evitar sobrescrituras concurrentes y dejar el cambio auditado.

**Preflight antes de la migración**

1. Inventariar por ambiente vínculos vigentes sin ID canónico, CUD con ID contradictorio, varios vínculos al mismo caso, evidencias con cero o varios vínculos activos e intenciones pendientes. Contar también requisas selladas y eliminadas lógicamente.
2. Completar IDs canónicos con datos oficiales y revisar manualmente conflictos. Para duplicados de requisa, identificar con el propietario qué vínculo operativo queda vigente y cómo se documentarán los registros históricos. Para evidencias multivínculo, preservar atribución y cadena de custodia. Si están selladas, revisar el procedimiento de corrección antes de cualquier cambio.
3. Preparar una migración Prisma versionada con SQL para índices parciales. Detener la aplicación del índice si persisten colisiones o vínculos vigentes sin ID canónico. El índice admite evidencias sin vínculo, incluidas las anteriores. Ensayar la migración desde base vacía y con una copia representativa. Ejecutar la migración primero en un ambiente de prueba autorizado.
4. Validar la compatibilidad de las escrituras con las versiones móviles instaladas y sus pendientes. Las restricciones podrán activarse por etapas. Probar expresamente que dos creaciones concurrentes producen una sola requisa y que una requisa sellada o eliminada sigue ocupando el caso.

### 5.2 Catálogo y ficha de consulta para JL2

- Crear un módulo o controlador interno de lectura para JL2 en File Cast, con su servicio y puerto. Separar esta política de los guards, roles y rutas de Inspector. Los guards globales de File Cast deben reconocer la identidad delegada **solo** en estas rutas con una validación explícita. Mantenerlas en la red privada y autenticar cada solicitud. Una excepción genérica de autenticación no sirve como protección.
- Consultar la requisa por el vínculo vigente con el caso y validar evidencia → requisa → caso. Mostrar únicamente evidencia confirmada (`AVAILABLE`), sin borrado lógico, dentro de una requisa visible. Clasificar asociaciones en base a vínculos activos, historial y política de JL2. Filtrar por persona y visibilidad **antes** de paginar y contar. Usar el orden `capturedAt DESC, id ASC`; limitar tamaño de página y búsqueda. Los conteos por persona, si se habilitan, salen del mismo criterio y pueden obtenerse en una consulta agregada.
- Devolver una proyección específica para JL2. Campos base: `id`, `displayName`, `kind`, `originalMimeType` si se autoriza, `byteLength` como cadena, `capturedAt`, estado de vinculación y datos mínimos de la persona autorizada. La cabecera identifica una sola requisa con ID, estado y fecha. La ficha incorpora sesión y método de captura si están habilitados. Excluir identificadores de `ms-files-v2`, rutas de origen sensibles, snapshots completos, enlaces firmados y envolturas de claves del catálogo y la ficha.
- Si hubo borrado lógico o cambio del acceso durante una consulta, comprobar de nuevo al abrir el recurso. La ficha y su estado de vista previa son independientes. Normalizar errores de dependencia y registrar trazabilidad por `requestId` y `correlationId`.

### 5.3 Apertura FCE por archivo

```mermaid
sequenceDiagram
    actor U as Usuario JL2
    participant W as Visor web
    participant G as API Gateway JL2
    participant F as File Cast backend
    participant M as ms-files-v2
    U->>W: Ver evidencia
    W->>W: Genera par temporal para la vista
    W->>G: Solicita apertura con clave pública
    G->>G: Verifica sesión, permisos, caso y reserva
    G->>F: Delega apertura para ese caso y evidencia
    F->>F: Valida relación, estado y alcance de la delegación
    F->>F: Recupera versión de RK, abre DEK y la envuelve para el visor
    F-->>G: Envoltura de una DEK y referencia temporal
    G-->>W: Apertura autorizada y metadatos de integridad
    W->>G: Solicita bytes de la apertura con su sesión
    G->>G: Vuelve a verificar sesión y alcance
    G->>F: Solicita FCE del mismo expediente
    F->>M: Obtiene FCE por el puente privado
    M-->>F: Contenedor cifrado
    F-->>W: FCE cifrado a través del gateway
    W->>W: Verifica y descifra en Web Worker
    W-->>U: Muestra vista previa temporal
```

1. **Recuperación de la versión correcta.** Leer la envoltura DEK de la evidencia, que referencia el ID y versión de RK aplicables. Recuperar esa RK con la envoltura institucional y abrir la DEK en memoria con el formato y AAD que usa Flutter. Probar compatibilidad con una evidencia creada antes de una rotación y con la versión actual. Si falta la envoltura válida, devolver un estado distinguible. Evaluar recuperaciones antiguas soportadas por el código con fixtures antes de habilitarlas.
2. **Envoltura para la vista.** Reutilizar las primitivas de `EncryptionRecoveryService` cuando sean compatibles. Implementar la apertura DEK bajo RK y la envoltura para la clave pública temporal del visor con contexto separado para JL2. La apertura queda atada al usuario, sesión, caso, evidencia, propósito, huella de la clave pública y vencimiento. No entregar la RK al navegador ni persistir claves en claro. Limpiar buffers temporales del servicio en la medida que permita el runtime. La clave institucional actual se configura en File Cast. Definir la custodia, rotación y uso de KMS/HSM con infraestructura antes del despliegue productivo.
3. **Entrega del FCE.** Pasar los bytes cifrados por File Cast y el gateway. Revisar límites y cancelación antes de reutilizar la descarga actual, que arma el archivo completo en memoria. Para el piloto, establecer un tope verificable antes de descargar y un límite efectivo durante la transferencia. Medir memoria, tiempos y concurrencia. En una fase posterior, evaluar reproducción y posicionamiento en audio y video grandes con verificación por bloques.
4. **Auditoría.** Registrar solicitud, denegación, autorización y entrega fallida o completada según corresponda. Correlacionar actor de JL2, aplicación, caso, requisa, evidencia, fecha, operación y resultado. Una entrega no demuestra que una persona vio el archivo. Usar un registro inmutable de accesos que preserve el manifiesto y el sello de la requisa. La emisión de una clave requiere que el registro autorizado quede persistido. Evitar duplicar eventos con una referencia de apertura y distinguir los reintentos. No registrar claves, credenciales, bytes, enlaces firmados ni motivos en URLs.
5. **Fallos y revocación.** Si cambia la evidencia, su vínculo, su disponibilidad o la autorización entre abrir y obtener bytes, invalidar la apertura. Un identificador de apertura no sustituye la sesión autenticada. Un archivo ya descifrado en la sesión no puede retirarse retroactivamente. Al detectar pérdida de autorización o al cerrar sesión, JL2 cancela y limpia el visor.

**Puntos de trabajo** · `prisma/schema.prisma`, migraciones y `prisma-requisitions.repository.ts`, `requisitions.service.ts`, DTO de evidencias y sync, `file-cast.service.ts`, `application/encryption-recovery.service.ts`, módulo interno de consulta y cliente de `ms-files-v2`. Referencias de la app: [cifrado y offline](CLIENT_SIDE_ENCRYPTION.md) y [modelo de clave por requisa](REQUISITION_KEY_MIGRATION_PLAN.md).

## 6. Backend JL2 · API Gateway

1. **Rutas en la aplicación pública.** Agregar el módulo de evidencias al agrupador de casos, junto a `src/modules/caso/casos`. Siguiendo el detalle de caso `v2` autenticado con `ms-auth`, usar el guard institucional y los permisos obtenidos del usuario. Registrar los dos códigos en `src/enums/permisos.ts`. Comprobar que se exige la sesión de `jl2` y los permisos esperados, incluso si el usuario es superadmin.
2. **Acceso al caso y reserva.** Resolver `casoId` con `CommonParamsDto.CasoId` y la validación que usa el gateway. Invocar `tieneAccesoCaso` y complementar con las reglas institucionales de reserva del caso, menores e identidad antes de autorizar resultados o aperturas. El servicio de sujetos aporta `personaId` y `reservaIdentidad`. Resolver la pertenencia y clasificación vigentes del lado servidor. Confirmar en el piloto qué política concreta rige perfiles con acceso global y sujetos reservados. No heredar esa autorización solo por una coincidencia de nombres de rol ni por un snapshot viejo.
3. **Cliente File Cast interno.** Cliente dedicado con URL y tiempos por ambiente, propagación de trazabilidad y control de cancelación. Preferir credenciales institucionales entre servicios y una delegación firmada y breve para el actor de JL2. En la fase 0, confirmar el mecanismo soportado y configurar verificación de firma, emisor, audiencia, expiración, ámbito y vinculación con la operación, el caso y el archivo. El usuario y sus permisos se determinan a partir de la sesión validada. File Cast no recibe headers de actor aportados por el navegador como prueba de identidad. Limitar la delegación de una apertura a un archivo. Para listados, suministrar una política de visibilidad verificable para filtrar antes de paginar.
4. **Respuesta y transporte.** Conservar el sobre de JL2 para JSON. Para el FCE binario, usar el mecanismo existente de exclusión de `ResponseFormatInterceptor` y propagar errores HTTP coherentes. Mantener `Cache-Control: private, no-store`, `X-Content-Type-Options: nosniff` y contenido cifrado. El navegador recibe bytes mediante el gateway. El token o URL de `ms-files-v2` se queda en File Cast.

### Contrato público propuesto

La base propuesta es `/v2/caso/casos/:casoId/evidencias`. El parámetro `:casoId` mantiene la convención de ruta del detalle de JL2. Las rutas finales y los DTO se fijan conjuntamente antes de implementar los consumidores.

| Operación | Permiso | Solicitud y resultado |
| --- | --- | --- |
| `GET` base | Metadatos | `page`, `size`, `personaId` opcional, `vinculacion=TODAS\|PERSONA\|SIN_ASIGNAR`, `kind` y `search` opcionales. Devuelve requisa resumida, filas, capacidades de ficha y paginación. Caso accesible sin requisa devuelve `200` con catálogo vacío y estado explícito. |
| `GET /:evidenceId` | Metadatos | Ficha y disponibilidad autorizada para ese perfil. No necesita una clave para consultar la ficha. |
| `POST /:evidenceId/vista-previa` | Metadatos y contenido | Cuerpo con clave pública temporal tipada. Respuesta con ID de apertura, vigencia, envoltura DEK, MIME original y metadatos de integridad. Emite acceso efímero, sin modificar el archivo ni su asignación. |
| `GET /:evidenceId/vista-previa/:previewId/contenido` | Metadatos y contenido | FCE binario. Exige misma sesión, mismo caso, misma evidencia y apertura vigente. Verifica el acceso otra vez. `previewId` es un identificador, no una credencial. |

Validar `personaId` junto con `vinculacion`. Si una persona no pertenece al caso o el filtro no está permitido, responder con el error de dominio conforme a la política de divulgación. Usar `401` para sesión inválida, `403` para permiso insuficiente y `404` cuando la política oculta la existencia del caso o recurso. Distinguir apertura vencida, contenido no recuperable, formato o tamaño no soportados y fallo transitorio con códigos de aplicación estables. Denegar desde el gateway el contenido a quien solo tiene metadatos y verificar la misma política en File Cast mediante la delegación.

**Ejemplo del listado para un perfil de consulta** · Datos ficticios. El gateway devuelve la requisa una vez y la paginación junto a `data` en el sobre de JL2. El cliente interpreta `preview.canOpen` como estado de interfaz; la API vuelve a autorizar al abrir.

```json
{
  "error": false,
  "message": "Consulta exitosa",
  "response": {
    "data": {
      "requisition": {
        "id": "8aab399f-f918-4e8b-8b49-3ad588ee6fbb",
        "status": "SEALED",
        "procedureAt": "2026-12-12T13:00:00Z"
      },
      "items": [
        {
          "id": "1a3294d1-84ca-4f61-80c0-fbf53cfebd88",
          "displayName": "Acta de prueba.pdf",
          "kind": "DOCUMENT",
          "originalMimeType": "application/pdf",
          "byteLength": "491520",
          "capturedAt": "2026-12-12T13:18:00Z",
          "linkage": "PERSONA",
          "subject": { "personaId": 42, "displayName": "Persona de prueba" },
          "preview": { "canOpen": false, "status": "METADATA_ONLY" }
        }
      ]
    },
    "pagination": { "page": 1, "size": 20, "total": 1, "pageCount": 1 }
  },
  "status": 200
}
```

Para un caso sin requisa, usar `requisition: null` e `items: []`. Distinguir `METADATA_ONLY`, `AVAILABLE`, `KEY_UNAVAILABLE`, `UNSUPPORTED_FORMAT` y `SIZE_LIMIT` en el contrato del visor solo hasta el nivel de detalle que pueda ver el perfil. En el listado, la disponibilidad es orientativa. La apertura comprueba la clave y vigencia definitivas. Los nombres y MIME nunca se usan para ejecutar contenido activo.

**Archivos de referencia** · `src/main.ts`, `src/modules/caso/caso.module.ts`, `src/modules/caso/casos/controllers/casos.controller.ts`, `src/modules/caso/casos/casos.service.ts`, `src/modules/sujetos-procesales/caso-personas/caso-persona.controller.ts`, `src/common/interceptors/response-format.interceptor.ts` y `docs/FILE-CAST.md`. El módulo `src/modules-api/file-cast` seguirá sirviendo las búsquedas internas que usa la app.

## 7. Frontend JL2

1. **Navegación.** Agregar la ruta hija `evidencias` (nombre propuesto `fud_evidencias`) bajo `/denuncias/caso/:id`. Registrar en `ARRAY_CASO_TABS` y `CASO_CASO_TABS_MAP` con `JL2_EVIDENCIAS_VER_METADATOS`. Proteger la entrada directa siguiendo los guards de JL2 y resolver `401/403/404` de la API. Mantener `personaId` y filtros compartibles en la query. Cambiar de caso, sujeto o sesión cancela las peticiones anteriores.
2. **Sujetos.** Agregar una acción circular **Evidencias** usando la navegación nombrada y `row.personaId`. Mostrar la acción cuando exista un `personaId` utilizable y el usuario pueda consultar la sección. El caso se toma del contexto de la ruta. Si se muestran conteos, obtenerlos en lote respetando las restricciones del catálogo.
3. **Pestaña y ficha.** Reutilizar el estilo de V2 y los componentes de JL2 como `Jl2SidebarVue` y las tablas institucionales. Mostrar la requisa en la cabecera y evitar repetirla en cada fila de una relación uno a uno. La tabla incluye archivo, tipo, persona, fecha de captura y acciones. Ofrecer **Detalle** para metadatos y **Ver evidencia** cuando corresponda. Distinguir carga, caso sin requisa, requisa sin evidencias disponibles, filtro vacío, error, acceso restringido y clave no recuperable. Mantener los filtros al cerrar el panel.
4. **Cliente y datos.** Usar `JL2_API_URL` y el flujo de sesión y refresh de `axiosInstance.ts`. Crear tipos y adaptadores de API en el módulo de Denuncias para catálogo, ficha y apertura. Para bytes, verificar que la instancia binaria mantenga autenticación y refresh sin el tratamiento previsto para un sobre JSON. El portal solo se comunica con el gateway. Evitar caché compartida o persistente para estos resultados.
5. **Visor temporal.** Crear un Web Worker con el lector FCE versionado. Generar un par de claves nuevo para cada apertura y mantener la privada en el worker cuando sea viable en los navegadores homologados. Abrir la DEK recibida, validar tamaño y hash del contenedor y comprobar versión, autenticación de cada bloque, AAD e integridad del archivo plano antes de mostrar el piloto de imágenes y PDF. Usar visores restringidos a los formatos aprobados. Limitar recursos y evitar renderizar contenido activo. No guardar archivos, claves ni previsualizaciones en almacenamiento persistente, caché del service worker o estado global. Al cerrar, cambiar de evidencia o salir del caso, abortar red, terminar el worker y revocar las URLs temporales. Mantener la interfaz con teclado y anchos reducidos. La ausencia de un botón **Descargar** limita las acciones ofrecidas por la interfaz, pero el navegador no puede impedir toda copia por un usuario autorizado.

**Puntos de integración** · `src/modules/denuncias/router/index.ts`, `constants/caso.const.ts`, `pages/tabs/CasoPage.vue`, `modules/sujetos/bandeja/pages/SujetoCasoPage.vue` y `api/sujetos.api.ts` dentro de esa bandeja. Permisos en `src/constants/permisos.const.ts` y helper `src/helpers/permissions.helper.ts`. Crear el catálogo, la ficha y el worker en un módulo de evidencias dentro de Denuncias.

## 8. Secuencia de trabajo y despliegue

| Fase | Responsable principal | Condición para avanzar |
| --- | --- | --- |
| 0 · Línea de base | Los cuatro repositorios, seguridad y `ms-auth` | Acordar contrato, política de reserva, alcance de superadmins y autenticación interna. Inventariar duplicados, históricos, pendientes y recuperación de claves. Elegir formatos, límites y navegadores del piloto. Confirmar rama móvil. |
| 1 · Escritura compatible | File Cast app y backend | Selección individual aplicada a cada flujo. Conflictos de caso y reintentos comprobados. Reconciliar datos y activar validaciones estrictas e índices en el orden acordado. |
| 2 · Consulta JL2 | File Cast backend, API Gateway y Frontend JL2 | Roles y permisos cargados en el ambiente. Pestaña y ficha operativas, permisos verificados y conteos acordes con la reserva. La vista previa se controla con un indicador de disponibilidad por ambiente. |
| 3 · Vista previa FCE | File Cast backend, API Gateway y Frontend JL2 | Prueba con imagen y PDF generados por Flutter, incluyendo usuario visualizador sin participación, versión anterior de RK, apertura restringida y archivo alterado. Validar memoria, latencia y auditoría. |
| 4 · Piloto y ampliación | Propietario del producto e infraestructura | Habilitar por ambiente y cohortes de permisos. Revisar compatibilidad y métricas antes de agregar audio, video o documentos con otro tratamiento. |

**Despliegue.** Publicar primero los contratos backend compatibles. Habilitar los permisos y el frontend cuando ambos servicios estén listos. Aplicar los índices después de conciliar los vínculos inválidos y los pendientes. Si falla la vista previa en un ambiente, desactivar su entrada y la entrega de claves y conservar la ficha. Mantener restricciones y migraciones ya aplicadas. En frontend JL2, comprobar los gatillos de CI `update` o `build` en el título que llega a cada rama de ambiente. Los cambios de persistencia de este plan se concentran en File Cast. Si se añadiera una migración al API Gateway, seguir su requisito de MR con `migrate` y verificar la ejecución del job de migración.

## 9. Criterios de aceptación

| Área | Comprobación |
| --- | --- |
| Unicidad del caso | Dos altas concurrentes por el mismo caso dejan una requisa. Probar también alta por CUD contra vinculación por persona, reenvío con el mismo UUID, caso ocupado por requisa sellada o eliminada y actor sin permiso para abrir la existente. |
| Asignación de evidencia | Importar con un sujeto o continuar sin sujeto, sincronizar y anclar desde el detalle con CUD. Verificar que la requisa personal sin CUD abra directamente el selector de archivos o la galería y asigne lo importado a la persona principal. Rechazar múltiples y personas ajenas. Dos reasignaciones concurrentes dejan como máximo un vínculo activo y conservan su historial. |
| Compatibilidad | Un replay de operación completada devuelve su resultado original. La outbox conserva un histórico pendiente que requiere corrección. La migración preserva evidencia, hashes, manifiestos y cadena de custodia. |
| Roles JL2 | Consulta abre ficha, pero cualquier ruta de contenido o claves rechaza su sesión. Un visualizador que no participa abre una evidencia permitida. Un superadmin con solo metadatos no descifra. Un superadmin con ambos permisos puede abrir dentro de su alcance, con auditoría. |
| Caso y reserva | El mismo `personaId` en casos diferentes no mezcla resultados. Cambiar `casoId`, `evidenceId` o la ruta directa no amplía acceso. Reservas, conteos, filtros y detalle muestran únicamente lo autorizado. Probar revocación entre autorización y descarga y al reabrir una vista. |
| Cifrado | Probar imagen y PDF FCE reales, clave histórica válida, clave ausente, bloque alterado, hash distinto, archivo truncado, vencimiento, cruce de aperturas entre usuarios y cancelación. No aparecen secretos o bytes en logs ni contenido en caché persistente. |
| Experiencia | Desde Sujetos se abre la pestaña filtrada. Existe estado vacío para un caso sin requisa. La ficha lateral conserva el filtro al volver. La categoría Sin asignar aparece cuando hay resultados autorizados. Los errores y el acceso restringido tienen estados propios. Revisar teclado y anchos estrechos. |

**Entrega de fase 1.** La app muestra el conflicto por caso ocupado. File Cast valida un máximo de un vínculo activo por evidencia. El anclaje conserva el flujo del detalle con CUD y la importación en una requisa con CUD permite elegir un sujeto antes del selector. La migración comprueba los históricos y queda pendiente de aplicación. El propietario conserva la compilación y validación de Flutter, incluidos tests, analyze, run, build y generadores.

**Entrega de fase 2.** File Cast sirve metadatos confirmados mediante una delegación Ed25519. El Gateway exige `JL2_EVIDENCIAS_VER_METADATOS`, sesión de `jl2` y acceso al caso. Los casos reservados o de menores quedan fuera de esta fase mientras se valida su política específica. Los filtros y conteos excluyen los sujetos reservados. JL2 ofrece la pestaña Evidencias, el acceso desde Sujetos y la ficha lateral. Los dos perfiles ven metadatos en esta fase. La apertura FCE queda en fase 3.

**Habilitación por ambiente.** Registrar los permisos y roles de la tabla de roles y permisos bajo la aplicación `jl2`. El Gateway valida la sesión y los permisos efectivos en `ms-seguridad` mediante `ENV_HTTPS_MS_SEGURIDAD`. Configurar en el Gateway `ENV_FILE_CAST_BASE_URL` con la URL base de File Cast y `ENV_JL2_EVIDENCE_SIGNING_KEY` con la clave privada Ed25519 PKCS#8 DER en Base64. Configurar en File Cast `ENV_JL2_EVIDENCE_VERIFY_KEY` con la clave pública SPKI DER en Base64. Restringir las rutas internas al Gateway y usar HTTPS entre servicios.

**Entrega de fase 3.** La ficha abre automáticamente el visor a quienes tienen ambos permisos efectivos y acceso al caso cuando el contenido está disponible. La apertura y la entrega aplican la misma política de reserva de la consulta. File Cast recupera la RK referenciada, envuelve una sola DEK para el worker de JL2 y registra la apertura y la entrega en una tabla de solo inserción. El navegador verifica y descifra el FCE antes de renderizar.

El catálogo ampliado abarca 41 MIME en FCE v1 de hasta 16 MiB. Cada apertura se liga a la sesión, vence a los 90 segundos y permite una solicitud de contenido. Los dos servicios tienen `ENV_JL2_EVIDENCE_PREVIEW_ENABLED=false` por defecto. Para habilitar, aplicar la migración de auditoría en File Cast y establecer la variable en `true` en ambos servicios. La ficha admite `previewVersion=2` para anunciar el catálogo ampliado en coexistencia con el frontend anterior.

**Visores de JL2 web.** Se integró el visor PDF institucional, imagen interactiva, audio y video, visores Office modernos y visor de texto. DOC, RTF, XLS y PPT se convierten localmente con el motor x2t WebAssembly y se muestran en los visores DOCX, XLSX o PPTX. Si la conversión falla, se ofrece lectura limitada. La conversión y la visualización ocurren en memoria y conservan el original y sus metadatos. Las 22 fuentes de Office se comprimieron a WOFF2 con una reducción del 65,8 %, conservando cobertura Unicode y métricas horizontales.

El contexto técnico vigente del frontend está en `jl2/frontend/docs/reference/evidence-preview.md`, con rutas, motores, permisos, pruebas y limitaciones. Los contratos backend están en `api-gw/docs/FILE-CAST.md` y `file-cast-back/docs/requisitions/ENCRYPTION.md`. La mejora Office de JL2 no requiere cambios de API, ambiente ni dependencias npm nuevas. La aplicación móvil conserva su implementación actual de Office clásico.
