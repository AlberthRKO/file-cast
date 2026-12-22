# Renovación de la sesión de File Cast

## Contrato con Auth

La app usa `POST /v1/auth/login`, `POST /v1/auth/verificar-totp`, `POST /v1/auth/me` y `POST /v1/auth/refresh-token` del microservicio Auth con `x-aplicacion: inspector`. Las vigencias del access token y del refresh token las configura Auth.

Al completar el login o 2FA, `AuthSessionService` extrae `exp` del access token y guarda la fecha UTC junto con el par de credenciales en `SecureStorageService`.

Cada refresh guarda el nuevo access token, el nuevo refresh token y la fecha de vencimiento que corresponde a la nueva pareja. Si Auth proporciona `expiresAt`, se considera también esa fecha. Se usa el vencimiento más próximo entre el JWT y Auth. Una respuesta sin fecha válida elimina el vencimiento previo si el JWT tampoco aporta una fecha legible.

Los claims `iat` y `exp` son segundos Unix. La conversión a UTC conserva el instante y es independiente de la hora local del teléfono. Leer los claims sirve para programar la renovación; Auth valida las firmas, vigencia, permisos y revocaciones.

## Margen preventivo

Antes de una petición autenticada se calcula el margen utilizando la duración original del access token:

```text
vigencia = exp - iat
margen = mínimo(vigencia / 10, 3 minutos)
renovar si vencimiento - ahora <= margen
```

| Access token configurado en Auth | Margen preventivo | Petición dentro de la ventana |
| --- | --- | --- |
| 60 segundos | 6 segundos | Desde ~54 segundos después de la emisión |
| 5 minutos | 30 segundos | Desde ~4 min 30 s |
| 24 horas | 3 minutos | Desde ~23 h 57 min |

La app evalúa el margen cuando necesita un token para una petición. Un JWT sin `iat` válido puede renovarse al alcanzar el vencimiento conocido. Un `401` permite renovar y reintentar una vez. Login, 2FA y el endpoint de refresh usan el cliente de Auth directamente.

## Sesiones existentes, concurrencia y evidencias

- Una sesión anterior puede deducir el margen desde su JWT aunque falte `token_expires_at`.
- El cliente HTTP y la consulta de perfil `/me` releen las credenciales al recuperar un `401`; si otro cliente ya rotó el access token rechazado, reutilizan el nuevo.
- `AuthSessionLock` coordina las rotaciones y escrituras de sesión entre el engine principal y el de WorkManager. Su base SQLite independiente contiene únicamente una lease temporal con propietario y vencimiento, mientras las credenciales permanecen en almacenamiento seguro. Una vez adquirida la lease se revisa de nuevo el estado de los tokens.
- Una renovación rechazada de forma definitiva mantiene la política existente de invalidación de la sesión. Un fallo temporal de Auth conserva las credenciales y el perfil offline. El siguiente intento para esa misma credencial se aplaza 15 s entre engines. Si `/me` devuelve `401` y la renovación falla temporalmente, la restauración usa el perfil offline; la validación estrictamente online informa del fallo.
- El cliente de negocio aplaza durante un minuto las solicitudes con un bearer que sigue rechazado después de intentar recuperarlo. Una credencial nueva puede usarse inmediatamente.
- Los JSON y las descargas reintentan una vez con la credencial recién guardada. Para uploads de evidencia, `fileFactory` vuelve a abrir el FCE desde disco con la misma clave de idempotencia, sin acumular en memoria el archivo ni reutilizar un stream consumido.
- Los trabajos de subida y sincronización offline de WorkManager utilizan las mismas reglas de renovación y el mismo bloqueo. Al registrar evidencias sin conexión se programa el trabajo persistente; si la app sigue en segundo plano cuando vuelve internet, el listener de conectividad conserva el trabajo de WorkManager. Al estar visible se mantiene el flujo de subida de primer plano. Las reglas de permisos y la conservación de evidencias cifradas continúan en sus servicios.

## Pruebas y diagnóstico

- `test/data/services/auth_session_service_test.dart` verifica vigencia UTC, margen proporcional, sesiones antiguas, refresh por 401, concurrencia, rotación de ambos tokens, recuperación del perfil offline y errores de Auth.
- `test/core/network/http_refresh_test.dart` verifica el reintento de JSON, descarga, multipart con archivo reabierto e idempotencia y control de un 401 persistente.
- Los logs de debug `FileCast.AuthSession` identifican `refresh.start` con motivo preventivo o reactivo y `refresh.success` con su hora UTC. `login.tokens` y `refresh.tokens` informan el vencimiento guardado; los cuerpos de Auth se redactan.

En dev con access de 60 s y refresh de 180 s, la comprobación esperada es que múltiples peticiones usen la misma credencial durante su vigencia, que al llegar a los últimos 6 s (o después de vencer) una petición renueve el par y que los siguientes envíos vuelvan a reutilizarlo.

### Validación en Pixel 8 (Android, flavor development)

Con Auth dev configurado a 60 s de access y 180 s de refresh, se observó en una misma sesión el siguiente recorrido, con horas UTC del emulador:

| Evento | Hora UTC | Resultado |
| --- | --- | --- |
| Login | 18:40:56 | Guardó el vencimiento 18:41:56. Las siguientes 17 solicitudes de negocio devolvieron 200 sin refresh. |
| Primera renovación | 18:41:52 | Refresh 201, cuatro segundos antes del vencimiento; nuevo vencimiento 18:42:53. Cuatro consultas 200 reutilizaron el token. |
| Regreso desde segundo plano | 18:43:04 | Refresh 201 tras el vencimiento del access, perfil 201 y nuevo vencimiento 18:44:05. Quince solicitudes de negocio 200 sin otra renovación. |
| Tercera renovación | 18:44:00 | Refresh 201 dentro del margen preventivo, nuevo vencimiento 18:45:02. Tres consultas posteriores 200 sin otra renovación. |

En total, 39 solicitudes de negocio 200 y tres renovaciones exitosas, todas en su ventana preventiva o tras vencer el access. Se verificó además que un refresh expirado devuelve 401 y permite volver al login. La suite completa tuvo 15 pruebas exitosas, incluidas la rotación concurrente simulada de dos servicios y el reintento de subida. La prueba con el emulador cubrió la app en primer plano y su reanudación desde segundo plano; una subida real ejecutada por WorkManager no formó parte de esta prueba.

### Validación de subida real con WorkManager

En una requisa de desarrollo con 9 evidencias existentes se importaron 6 imágenes (5.9 MB) sin conexión. El primer recorrido mostró que el listener del engine principal cancelaba el trabajo de WorkManager al recuperar internet incluso estando en segundo plano. Las seis imágenes se subieron con 201 y una renovación del access en ese recorrido. Se ajustó la programación persistente de importaciones offline y la prioridad del scheduler al recuperar conectividad con la app oculta.

Con una nueva compilación se importaron dos videos de prueba (37.7 MB) sin conexión, se dejó la app en segundo plano y se bloqueó la pantalla. El access vencía a las 19:21:40 UTC y se recuperó internet a las 19:21:42.

| Evento | Hora UTC | Resultado |
| --- | --- | --- |
| WorkManager inicia trabajo de subida | 19:21:42 | `BackgroundWorker` ejecuta en engine independiente con pantalla apagada. |
| Renovación de sesión | 19:21:43 | Un solo refresh 201 compartido; nuevo vencimiento 19:22:44. |
| Primera carga multipart | 19:21:47 | Upload 201, recibo de almacenamiento y envoltura de clave 200. |
| Segunda carga multipart | 19:21:51 | Upload 201, recibo y envoltura 200, sin otro refresh. |
| Final del trabajo de Android | 19:21:51 | `Worker result SUCCESS`, sin reprogramación. |

Al volver a la app, el detalle mostró 17 evidencias en total, incluidas las 8 nuevas sincronizadas y disponibles localmente. Las 9 evidencias anteriores seguían disponibles en el servidor. El worker y el engine principal coincidieron tras recuperar red y reutilizaron la misma rotación de credenciales. Las vigencias siguen determinadas por Auth y los claims JWT.

La app vuelve a comprobar el backend al reanudarse y, si cambia el transporte durante una comprobación en curso, ejecuta una nueva comprobación al finalizar la anterior para actualizar el indicador de conectividad.

### Revisión con app cerrada y vigencias de producción

La prueba de cierre de proceso en el Pixel 8 usó una imagen sintética de control en la requisa de desarrollo. Primero se verificó en SQLite que había una evidencia y su operación de outbox en estado `PENDIENTE`, además del trabajo de Android registrado. Se llevó la app al launcher y se terminó su proceso en segundo plano sin marcar el paquete como detenido. El trabajo programado permaneció registrado. Una prueba anterior, en la que no se comprobó previamente la fila de outbox, quedó sin confirmación de subida y se repitió con esta verificación.

- Access emitido en el login con vencimiento `19:34:41` UTC.
- Android inició un proceso nuevo para `BackgroundWorker` a las `19:34:48`, con la interfaz de la app cerrada.
- El engine del worker ejecutó por sí mismo un refresh 201 a las `19:34:49` y guardó un nuevo vencimiento `19:35:49` UTC.
- `/me` devolvió 201 y las seis peticiones de negocio del worker (dispositivo, clave de requisa, intención, multipart, recibo y envoltura) finalizaron con 200 o 201. El multipart devolvió 201 y Android informó `Worker result SUCCESS` a las `19:34:50`.
- Al abrir la app nuevamente, la restauración del perfil utilizó la sesión renovada por el worker sin otro refresh. El detalle mostró 18 evidencias y la imagen sintética sincronizada.

La suite incluye una prueba con reloj simulado de access de 24 h y refresh de 72 h. Comprueba consultas sin renovación hasta 23 h 56 min 59 s, renovación de una sesión de 70 h mediante una instancia nueva del servicio, reutilización de la credencial y rechazo de Auth al intentar renovar una credencial de refresh vencida. Las duraciones de ese escenario están únicamente en las pruebas. Se aprobaron las 16 pruebas de la suite.

Para una compilación de producción, la vigencia efectiva proviene del servicio Auth al que apunta el binario. `BASE_URL_AUTH` y `BASE_URL_FILE_CAST` se pueden configurar al compilar. El flavor `production` del repositorio tiene valores predeterminados de ejemplo para File Cast y de desarrollo para Auth, por lo que el build de distribución debe utilizar las URLs institucionales de producción. El worker recibe las mismas URLs compiladas a través de los parámetros de su trabajo.

Android permite ejecutar trabajos persistentes programados tras el cierre normal de la interfaz o la finalización del proceso. El usuario puede impedirlos mediante **Forzar detención**; en ese caso Android reanuda su ejecución al volver a abrir la app. La prueba anterior cubre una evidencia con outbox confirmada y trabajo programado. Se modificó el flujo para registrar el respaldo antes del intento visible y conservarlo mientras existan filas automáticas pendientes, con error o en estado `SUBIENDO`. Cuando una reclamación deja de renovarse, SQLCipher permite recuperarla tras 15 minutos de inactividad. Falta repetir la prueba física interrumpiendo el proceso tanto antes de comenzar la subida como durante el envío del multipart. Un refresh cuya vigencia también haya terminado requiere una nueva autenticación.
