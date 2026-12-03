# Plan de implementación móvil de File Cast

La adaptación de la app a Operador, Supervisor y Superadmin se detalla en el [plan de autorización móvil de Inspector](INSPECTOR_AUTHORIZATION_IMPLEMENTATION_PLAN.md).

## Objetivo

Mantener la integración móvil con `ms-auth`, `file-cast-back` y `ms-files-v2`,
conservando la arquitectura MVVM/repositorio, el funcionamiento offline y el
cifrado FCE de evidencias. La app conserva el flujo de autenticación
institucional, incluido el paso 2FA cuando `ms-auth` devuelve un desafío.

## Estado actual

- La app usa `RemoteAuthRepository` y `AuthSessionService`; la autenticación
  institucional se consulta directamente en `ms-auth`.
- Las requisas, el detalle, la creación, la adquisición y la sincronización de
  evidencias están conectados a los servicios existentes.
- La adaptación por rol y alcance de requisa está detallada en el
  [plan de autorización móvil de Inspector](INSPECTOR_AUTHORIZATION_IMPLEMENTATION_PLAN.md).
- Las verificaciones con cuentas institucionales de Operador, Supervisor y
  Superadmin, y la validación de CI, siguen pendientes.

## Flujo objetivo

```text
LoginView
  -> LoginViewModel
  -> AuthRepository
  -> AuthSessionService
  -> ms-auth /v1/auth/login
       (x-aplicacion: inspector)
       ├─ guarda accessToken y refreshToken en almacenamiento seguro
       └─ consulta ms-auth /v1/auth/me
            -> UserEntity
                 -> AuthSessionController
                      -> router y funcionalidades protegidas

Petición autenticada
  -> Http agrega Bearer accessToken
  -> si recibe 401, solicita ms-auth /v1/auth/refresh-token una sola vez
  -> guarda el nuevo par de tokens y reintenta la petición original
  -> si el refresh falla, limpia la sesión y vuelve al login
```

El login envía `numeroDocumento`, `password`, `deviceId` y `aplicacion`. Si
`ms-auth` devuelve un desafío 2FA, la app usa `/v1/2fa/generar` y
`/v1/auth/verificar-totp` antes de establecer la sesión.

## Mapa de integración y validación

### Fase 1 — Login y sesión real — implementada

1. Reemplazar `InMemoryAuthRepository` por un repositorio remoto.
2. Consumir `/api/v1/auth/login` y `/api/v1/auth/me`.
3. Persistir access token, refresh token y usuario en almacenamiento seguro/local apropiado.
4. Restaurar la sesión al iniciar la aplicación.
5. Implementar refresh preventivo/reactivo, exclusión de login/refresh del interceptor y reintento único ante `401`.
6. Implementar logout remoto best-effort y limpieza local.
7. Mantener el formulario actual y mapear errores de red, credenciales y servidor.

### Fase 2 — Configuración de entornos — implementada; validar ambientes

1. Configurar la URL del backend de File Cast por flavor y la URL independiente de `ms-auth` mediante `BASE_URL_AUTH`.
2. Mantener propagación de `x-aplicacion: inspector` a `ms-auth` y usar `BASE_URL_FILE_CAST` para las rutas de negocio.
3. Documentar las direcciones para escritorio, simulador y emulador Android (`10.0.2.2` para acceder al host local desde Android Emulator).

### Fase 3 — Requisas remotas — implementada

1. Implementar repositorios remotos para listado y detalle.
2. Consumir `GET /api/v1/requisitions` y `GET /api/v1/requisitions/:id`.
3. Retirar fixtures de los ambientes reales y conservar dobles solo para pruebas/desarrollo controlado.
4. Mapear paginación, filtros, estados y errores al estado Freezed de cada ViewModel.

### Fase 4 — Creación y sesiones de adquisición — implementada

1. Crear requisas con `POST /api/v1/requisitions`.
2. Crear sesiones con `POST /api/v1/requisitions/:id/sessions`.
3. Completar sesiones con `POST /api/v1/requisitions/:id/sessions/:sessionId/complete`.
4. Reemplazar identificadores locales temporales por IDs del backend cuando exista conexión.
5. Mantener operaciones pendientes en SQLite cuando el dispositivo esté offline.

### Fase 5 — Casos y personas — integrada; validar datos institucionales

1. Alinear búsquedas con `/api/v1/file-cast/casos/por-cud` y `/api/v1/file-cast/persona/buscar`.
2. Permitir crear una requisa vinculada inicialmente a una persona o a un caso.
3. Permitir vincular posteriormente el caso definitivo, respetando la versión del agregado.

### Fase 6 — Evidencias y galería remota — integrada; validar permisos FCE

1. Obtener evidencias desde `GET /api/v1/requisitions/:id/evidences` y el detalle.
2. Solicitar la URL de contenido de `ms-files-v2` usando el `msFileId` autorizado.
3. Descargar el FCE, descifrarlo localmente, verificar SHA-256/tamaño y mostrarlo en la galería.
4. Mantener el archivo local cifrado y eliminar temporales descifrados al terminar la vista o la operación.
5. Para Superadmin sin participación, pedir motivo por apertura, registrar su dispositivo criptográfico propio por cuenta y solicitar las envolturas mediante las rutas administrativas auditadas. No habilitar sincronización offline global.

### Fase 7 — Sincronización offline completa — integrada; revisar revocaciones

1. Consumir `GET /api/v1/sync/changes` para cambios incrementales del usuario.
2. Enviar `POST /api/v1/sync/operations` desde el outbox.
3. Sincronizar requisas, vínculos de caso/persona, sesiones, evidencias y finalización.
4. Usar `clientOperationId` para idempotencia y `version` para conflictos.
5. Rehidratar SQLite después de aplicar respuestas confirmadas.

### Fase 8 — Validación

1. Pruebas unitarias de repositorio, gestor de sesión y ViewModel.
2. Pruebas de contrato del login, refresh, `/me` y logout con respuestas representativas de `ms-auth`.
3. Pruebas de expiración, pérdida de red, refresh concurrente y logout remoto.
4. Validación manual en dispositivo/emulador con backend local.
5. Ejecutar `dart format`, `flutter analyze`, `flutter test` y compilación con el SDK propietario del proyecto antes de integrar la rama.

## Alcance actual

La adaptación de permisos por rol, alcance de requisa y lectura FCE administrativa
está implementada según el plan Inspector enlazado arriba. Falta validar con
perfiles institucionales de Operador, Supervisor y Superadmin y probar el flujo
con el backend desplegado y su migración aplicada.

## Decisiones de seguridad

- Los tokens se almacenan mediante `flutter_secure_storage`.
- El cliente redacta tokens, contraseñas, headers de autorización y datos
  personales antes de escribir diagnósticos de autenticación.
- Login y refresh se excluyen del interceptor y no se reintentan automáticamente.
- El refresh se serializa para evitar varias renovaciones simultáneas.
- Un refresh inválido elimina la sesión local y requiere iniciar sesión nuevamente.
- Las evidencias continúan cifrándose en el móvil antes de llegar a `ms-files-v2`; esa integración queda fuera de esta fase.

## Contrato de autenticación usado por el móvil

La app consume directamente `ms-auth`; las rutas de negocio siguen usando
`file-cast-back`:

| Operación | Método y ruta en `ms-auth` | Propósito |
|---|---|---|
| Login | `POST /v1/auth/login` | Credenciales, dispositivo y aplicación `inspector`. |
| Refresh | `POST /v1/auth/refresh-token` | Renueva el par de tokens. |
| Perfil | `POST /v1/auth/me` | Obtiene usuario, roles y permisos actuales. |
| Logout | `POST /v1/auth/logout` | Cierra la sesión remota y local. |

En desarrollo, `Config.baseUrl` usa `http://localhost:3000` en escritorio y
simuladores iOS. En Android Emulator usa automáticamente
`http://10.0.2.2:3000`, que representa al equipo anfitrión. En un dispositivo
Android físico se debe indicar la IP accesible del equipo que ejecuta el
backend, por ejemplo:

```bash
flutter run --dart-define=BASE_URL_FILE_CAST=http://192.168.1.100:3000
```

La configuración de cleartext para `http` queda limitada al manifest de
`debug`; los flavors de staging y producción siguen usando HTTPS según su
configuración.
