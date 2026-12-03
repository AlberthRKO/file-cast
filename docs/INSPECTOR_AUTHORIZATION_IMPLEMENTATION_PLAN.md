# Implementación móvil de autorización para Inspector

## Estado de implementación

La política de permisos, las rutas, las acciones del detalle, las cargas de
evidencia y las lecturas offline ya están conectadas al perfil vigente de
`ms-auth`. La app vuelve a consultar `/me` al recuperar conectividad y al
regresar al primer plano. Los `403` y `404` al leer el detalle se guardan como
revocación confirmada para la cuenta y requisa, se quitan los datos de catálogo
y detalle y se eliminan las claves locales de esa requisa.

Quedan pendientes contratos del backend para auditoría administrativa con
motivo, lectura de contenido FCE para el Supervisor y una notificación o
reconciliación explícita de revocaciones. Las pruebas de dispositivo y la
validación de CI deben ejecutarse con cuentas institucionales de prueba.

## Estado de partida

El perfil adjunto devuelve `roles: ["OPERADOR"]`, incluye `inspector` en `apps` y contiene los 13 permisos operativos `REQUISAS_*` como cadenas. Ese perfil sirve para validar el flujo Operador. Para validar Supervisor y Superadmin se necesitan perfiles de prueba separados, con los permisos globales correspondientes. Los ejemplos y las pruebas deben usar respuestas sintéticas sin datos personales ni credenciales.

`AuthSessionService` ya normaliza `roles` y `permisos`, incluso si llegan como objetos con `codigo`, `code` o `nombre`. El código móvil actual consulta `POST /v1/auth/me` directamente en `Config.baseUrlAuth` y envía `x-aplicacion: inspector`. La fachada del backend expone `GET /api/v1/auth/me`. Actualizar la documentación anterior para distinguir ambos contratos y conservar el cliente de autenticación existente durante esta adaptación.

La autorización se normaliza en `InspectorAuthorizationPolicy` y se actualiza
en los repositorios, ViewModels y router cuando cambia el perfil. La sesión
actual vuelve a validar `/me` al reconectar y al regresar a la app. El detalle
confirma el alcance por participante antes de habilitar operaciones; el
backend conserva la última palabra en cada petición.

### Alineación con ms-auth

Los roles configurados en `ms-auth` son `OPERADOR`, `SUPERVISOR` y
`SUPERADMIN`. El backend acepta temporalmente `OPERADOR_INSPECTOR` como alias
antiguo de `OPERADOR`. El usuario Superadmin también recibe `OPERADOR` para
conservar las capacidades operativas; Supervisor es independiente y no se
combina con los otros dos. El móvil conserva los nombres del perfil y decide
las capacidades por los permisos efectivos de `/me`.

## Comportamiento por perfil

| Perfil | Requisas visibles | Acciones móviles |
| --- | --- | --- |
| Operador | Las que posee o en las que participa | Crea con `REQUISAS_CREAR` y queda `OWNER`. Opera como `OWNER` o `EDITOR` según la acción. Como `VIEWER`, consulta esa requisa. |
| Supervisor | Todas las activas en línea | Listado, detalle, filtros y consulta de evidencias según disponibilidad del contenido. Sin acciones de creación, adquisición, subida, edición, cierre, bajas ni gestión de participantes. |
| Superadmin | Todas las activas en línea | Puede operar una requisa ajena con `REQUISAS_ADMINISTRAR_TODAS` y el permiso específico. Las acciones respetan el estado y la custodia. La app identifica la actuación administrativa y recoge un motivo cuando el backend publique ese contrato. |

El `SUPERVISOR` recibe `REQUISAS_LISTAR`, `REQUISAS_VER`, `REQUISAS_VER_EVIDENCIA` y `REQUISAS_VER_TODAS`. Mantenerlo como rol independiente, sin asignación simultánea de `OPERADOR` o `SUPERADMIN`. El usuario `SUPERADMIN` recibe además el rol `OPERADOR`, más `REQUISAS_ADMINISTRAR_TODAS`, `MS_FILES_SUBIR` y `MS_FILES_LEER`. La app sigue usando las rutas de evidencia de la requisa para las subidas y vistas previas. El nombre de rol por sí solo no concede el alcance global: lo determina el permiso correspondiente.

## Fase 1. Sesión y política común — implementada

1. En `AuthSessionService`, `AuthRepository` y `AuthSessionController`, reutilizar la sesión existente para publicar los permisos vigentes al iniciar sesión, restaurar y volver a validar el perfil. Invalidar el estado de la cuenta anterior al cambiar de usuario. `apps` informa aplicaciones disponibles y no concede permisos por sí solo.
2. Centralizar el cálculo de acciones reutilizando `UserEntity`, el rol vigente de la requisa, su estado y la conectividad. Normalizar los códigos una sola vez y derivar lectura global con `REQUISAS_VER_TODAS` o `REQUISAS_ADMINISTRAR_TODAS`. Solo el segundo amplía el alcance de escritura. Mantener las decisiones en ViewModels o política de dominio y pasar capacidades a las vistas. Usar `provider` y los repositorios existentes.
3. Hacer que los ViewModels reaccionen a cambios de sesión y permisos. Al perder un permiso, invalidar acciones abiertas, detener nuevos envíos y reevaluar la ruta visible. La API decide el acceso definitivo en cada petición.
4. Tratar `401` como sesión que requiere renovación o nuevo inicio de sesión si la renovación falla. Distinguir el `403` de una operación del `403` o `404` del detalle de la requisa. Una denegación de edición por sí sola no elimina el derecho de lectura. Si cae la conexión, aplicar la política offline de la fase 4.

## Fase 2. Listado, detalle y navegación — implementada

| Superficie | Cambio de implementación |
| --- | --- |
| Listado, búsqueda y filtros | Usar `GET /api/v1/requisitions` con su paginación. Mostrar el alcance global cuando el perfil lo tenga. Habilitar **Nueva requisa** según `REQUISAS_CREAR`. La finalización desde una fila requiere `REQUISAS_FINALIZAR`, estado elegible y permiso sobre esa requisa. Si el resumen carece del rol del actor, resolverlo mediante el detalle antes de habilitar la acción o mover esa acción al detalle mientras se amplía el contrato del resumen. |
| Detalle y participantes | Usar `GET /api/v1/requisitions/:id` y los accesos devueltos por el backend. Buscar, invitar, cambiar rol y revocar requieren `REQUISAS_GESTIONAR_ACCESOS` y `OWNER` o administración global. La baja de la requisa requiere `REQUISAS_ELIMINAR` y el mismo alcance. Ocultar esas mutaciones al Supervisor y al `VIEWER`. |
| Sesiones, adquisición y vínculo | Adquirir requiere `REQUISAS_CREAR_SESION` y `REQUISAS_CREAR_EVIDENCIA` más `OWNER`, `EDITOR` o administración global. Vincular CUD requiere `REQUISAS_VINCULAR_CASO` y alcance de edición. Finalizar requiere `REQUISAS_FINALIZAR`, alcance de edición y los estados válidos del flujo existente. |
| Galería y hojas de evidencias | Consultar requiere `REQUISAS_VER_EVIDENCIA`. Subir o reintentar requiere `REQUISAS_CREAR_EVIDENCIA` y alcance de edición. Renombrar y actualizar sujetos requieren `REQUISAS_EDITAR`. Dar de baja un registro remoto requiere `REQUISAS_ELIMINAR_EVIDENCIA`, alcance de edición y `PENDING_UPLOAD`. Mantener separada la eliminación de borradores locales. Aplicar las mismas reglas en el resumen, la galería completa, la hoja de pendientes y sus accesos directos. |

En `app_router.dart`, aplicar los requisitos de sesión y permisos generales en los redirects de creación y adquisición. Validar también la requisa y la sesión en el punto de entrada antes de inicializar adquisición o cargar archivos. Cubrir entradas desde `/requisitions/new` y `/requisitions/:requisitionId/acquisitions/:sessionId/...`, incluidas las rutas de transferencia y mirror. Mostrar una salida al listado o al detalle permitido cuando una ruta ya no sea accesible.

Reutilizar los layouts y componentes adaptativos existentes. Mantener la misma disponibilidad de acciones en tarjetas, tabla, menús, paneles y pantallas de altura compacta.

## Fase 3. Evidencia cifrada y actuación administrativa — parcial

1. Separar en el detalle la consulta de metadatos y el acceso al contenido. El Supervisor puede visualizar metadatos autorizados. El guard actual exige `REQUISAS_CREAR_EVIDENCIA` al solicitar claves y envolturas, por lo que el Supervisor carece del flujo de descifrado FCE. Si el producto requiere esa vista previa, coordinar con backend una entrega de claves solo para lectura, vinculada al dispositivo autenticado y con auditoría. Los permisos de subida permanecen fuera de este perfil.
2. Para un Superadmin sin participación previa, habilitar las operaciones cifradas cuando el backend confirme que el dispositivo puede recibir la envoltura correspondiente. Usar el flujo FCE existente y distinguir clave no disponible, acceso denegado y ausencia de red. Mantener los metadatos visibles cuando el contenido cifrado no esté disponible.
3. Cuando exista el contrato de motivo y auditoría del backend, recoger el motivo en las confirmaciones de acciones administrativas sobre requisas ajenas. Propagarlo por el servicio HTTP y conservarlo al reintentar la misma acción con su clave de idempotencia. El registro persistente de la actuación corresponde al backend.

## Fase 4. Offline y revocación — parcial

1. Usar el alcance global en línea. En `OfflineFirstRequisitionRepository` y `RemoteRequisitionDetailRepository`, separar el ámbito de participación del global y evitar la precarga o persistencia offline de páginas, detalles, contenido, miniaturas y claves obtenidos exclusivamente mediante alcance global. Conservar el flujo offline para requisas con participación confirmada en la cuenta y sincronización permitida. Una página filtrada o incompleta no sirve para concluir que se perdió acceso.
2. Al reconectar, validar sesión y acceso antes de abrir copias o reanudar la outbox. Aplicar la misma regla en `EvidenceSyncService`, `EvidenceOfflineSyncService` y `EvidenceBackgroundSyncService`, también cuando corran fuera del ViewModel. Asociar cada trabajo con su cuenta y requisa. Bloquear nuevos trabajos de Supervisor y suspender los existentes si el permiso dejó de estar vigente.
3. Ante pérdida confirmada de acceso al detalle, poner la requisa fuera de la lista y cerrar vistas previas activas. El cliente guarda una denegación por cuenta y requisa al recibir `403` o `404` del detalle, limpia su catálogo y snapshot local, elimina las claves registradas para esa requisa y conserva las evidencias pendientes cifradas y pausadas. Una falta de red conserva el estado pendiente y un `403` de mutación bloquea esa acción sin quitar automáticamente la lectura.
4. Utilizar `deletedAt` cuando el backend informe la baja y acordar un aviso explícito de revocación por cuenta y requisa o una consulta de reconciliación. La ausencia en `/sync/changes` no confirma una revocación. Mientras se acuerda ese contrato, revalidar las requisas al abrirlas en línea y antes de sincronizarlas. Una revocación remota se hace efectiva en el dispositivo cuando este recibe la confirmación o al expirar la autorización local que se defina para el modo offline.

## Orden de entrega y criterios de aceptación

| Orden | Entrega | Comprobación |
| --- | --- | --- |
| 1 | Sesión, catálogo y permisos | El perfil equivalente al adjunto habilita la creación. Los perfiles sintéticos de Supervisor y Superadmin reflejan los permisos acordados. Cambiar de cuenta o refrescar el perfil actualiza las acciones. Una invitación a un Operador funciona después de alinear el nombre del rol con el backend. |
| 2 | Listado, detalle y rutas | Operador crea y queda `OWNER`. Un `EDITOR` aporta evidencia y un `VIEWER` conserva la lectura. Supervisor lista requisas ajenas y carece de controles de escritura en todos los tamaños. Entrar por la ruta de creación o adquisición sin permiso lleva a una salida segura. Verificar también el `403` del backend en una petición directa con perfil Supervisor. |
| 3 | Integración administrativa y FCE | Superadmin puede operar una requisa ajena dentro de los permisos y estados válidos. El motivo se conserva en auditoría cuando la API lo implemente. El Supervisor puede consultar metadatos con permisos de lectura y la app indica cuándo falta acceso al contenido cifrado. |
| 4 | Trabajo offline | Revocar la participación o quitar el rol durante una sesión y reconectar impide reabrir los datos revocados o reanudar su subida. Una caída de red normal conserva los pendientes autorizados. El catálogo global queda fuera de las copias offline. |

El trabajo de sesión, listado, detalle, navegación y guardas de sincronización ya está implementado con la API actual. La auditoría persistente, el contrato de claves para lectura global y el aviso de revocación requieren coordinación con `file-cast-back`. Registrar los resultados de las verificaciones manuales con cuentas de prueba. Según `AGENTS.md`, no se ejecutan aquí las pruebas automatizadas de Flutter, los generadores ni la compilación; quedan a cargo del propietario o de CI.

## Referencias

- [Plan de autorización del backend](../../../file-cast-back/docs/requisitions/PLAN-AUTORIZACION-INSPECTOR.md)
- [Catálogo de permisos del backend](../../../file-cast-back/docs/requisitions/PERMISSIONS.md)
- [Plan de modo offline](OFFLINE_MODE_IMPLEMENTATION_PLAN.md)
- [Plan de migración de claves de requisa](REQUISITION_KEY_MIGRATION_PLAN.md)
