# JJP Ingeniería — Sprint 3 · HU 3.2

## APK Android para QA interno

La preparación de firma segura, compilación local, instalación, distribución
manual/Firebase App Distribution, workflow manual de GitHub Actions y checklist
de dispositivo está documentada en [docs/android-qa.md](docs/android-qa.md).
No se publica en Google Play ni se distribuye automáticamente a clientes.

## HU 4.7.3: navegación lateral por rol

La navegación principal usa `AppNavigationScaffold` y el Drawer reutilizable
`AppNavigationDrawer`; ya no hay barra de navegación inferior. La configuración
tipada `AppNavigationItem` en `lib/shared/widgets/app_navigation_drawer.dart`
es la fuente única de las opciones visibles por rol y solo enlaza rutas ya
declaradas en `app_router.dart`.

- Admin: Inicio, Obras, Usuarios, Tareas operativas, Calendario y Notificaciones.
- Gestor/Supervisor: Inicio, Mis obras, Tareas, Tareas operativas, Calendario y Notificaciones.
- Trabajador: Inicio, Mis tareas, Tareas operativas, Calendario y Notificaciones.
- Cliente: Inicio, Mis obras y Notificaciones.

Las secciones sin listado global funcional (Aprobaciones y Equipo) continúan
dentro de la obra correspondiente y no se muestran como destinos ficticios.
El Drawer no sustituye `AccessGuard`, las redirecciones de `go_router` ni las
reglas de Firebase: esas capas continúan aplicando a enlaces profundos. Las
rutas de detalle conservan Atrás; Perfil se abre como detalle y el cierre de
sesión reutiliza `AuthController`, incluida la desactivación FCM existente.

Aplicación Flutter para gestión de obras con autenticación, roles, proyectos,
tareas y persistencia real en Cloud Firestore. Este Sprint incorpora objetivos
ponderados y la HU 3.2 de reportes de avance internos con fotografías en
Firebase Storage. No incluye revisión de avances, comentarios, notificaciones
ni chat.

## HU 3.6.1: nueva jerarquía de obra

Las obras nuevas usan **Obra → Objetivo → Actividad → Tarea**.

- `project_objectives/{objectiveId}` guarda `projectId`, título, descripción,
  orden, estado, porcentaje preparado para cálculo futuro y auditoría.
- `project_activities/{activityId}` guarda `projectId`, `objectiveId`, título,
  descripción, orden, estado, porcentaje preparado, `templateId` nullable e
  `isActive`.
- Toda tarea nueva contiene `projectId`, `objectiveId` y `activityId`. La app
  y las reglas comprueban que los tres documentos pertenecen a la misma obra.

Al crear una obra se solicita, como mínimo, un objetivo, una actividad y una
tarea. La navegación es `/projects/{projectId}/objectives/{objectiveId}` y
después `/activities/{activityId}`. Admin crea la estructura; supervisor la
administra solo en sus obras; worker solo puede leer la estructura relevante;
client no ve su detalle interno.

### Compatibilidad

`task_objectives` es la estructura **legacy**: no se borra, renombra, migra ni
se mezcla con `project_objectives`. Las tareas antiguas sin `activityId`, sus
objetivos ponderados y `task_progress_reports` siguen disponibles. Los reportes
existentes siguen ligados a `taskId` y al `objectiveId` legacy. Las tareas
nuevas no crean `task_objectives`; el cálculo de porcentaje Tarea → Actividad
→ Objetivo → Obra queda para una HU posterior.

No hay migración automática. Para migrar datos se deben crear primero los
nuevos objetivos/actividades y enlazar cada tarea tras revisar su jerarquía.
Despliega reglas e índices con:

```bash
firebase deploy --only firestore:rules,firestore:indexes
``` 

Validación manual: como admin cree una obra con “Entregar cocina terminada” →
“Instalación hidráulica” → “Instalar punto de agua”; confirme las tres
colecciones e IDs relacionados, reinicie la app y navegue la cadena completa.

## HU 3.6.2: catálogo de actividades estándar

`activity_templates/{templateId}` es el catálogo global que gestiona el rol
**admin**. Cada plantilla persiste `name`, `description`, `category` opcional,
`order`, `isActive`, `createdBy` y timestamps de servidor. No se hardcodea una
lista ni se eliminan documentos: una plantilla inactiva conserva sus referencias
históricas y deja de estar disponible para nuevas actividades.

El administrador abre **Catálogo** desde la navegación para crear, editar,
activar o desactivar actividades estándar. Al agregar una actividad a un
objetivo, admin y supervisor pueden seleccionar varias plantillas activas o
crear una actividad personalizada. Las plantillas producen copias independientes
en `project_activities`: estas guardan `templateId` con el ID de origen. Las
personalizadas guardan `templateId: null`. Editar o desactivar una plantilla no
modifica actividades existentes; además, una plantilla no se puede añadir dos
veces al mismo objetivo.

Las reglas permiten administrar `activity_templates` solo al admin. El
supervisor solo puede consultar plantillas activas y no tiene escritura; worker
y client no tienen acceso. Las reglas también comprueban que una actividad con
`templateId` se cree desde una plantilla activa. `firestore.indexes.json`
declara el índice de `isActive + order` para el selector.

Validación manual: cree tres plantillas como admin, abra un objetivo y agregue
varias desde el catálogo. Confirme los documentos de `project_activities` y sus
`templateId`; cree una actividad personalizada y confirme `templateId: null`.
Renombre una plantilla y verifique que la copia mantiene el título anterior;
desactívela y confirme que ya no aparece en el selector. Despliegue con:

```bash
firebase deploy --only firestore:rules,firestore:indexes
```

## HU 3.6.3: tareas dentro de actividades y preparación para calendario

Las tareas nuevas se crean únicamente desde el detalle de una actividad. El
formulario hereda `projectId`, `objectiveId` y `activityId`; esos IDs no se
pueden cambiar durante la edición. `tasks/{taskId}` conserva además de la
auditoría/evidencias existentes: `title`, `description`, `assignedUserIds`,
`priority`, `status`, `dueDate`, `scheduledStart`, `scheduledEnd`,
`completedAt`, `completedBy`, `createdBy`, `createdAt` y `updatedAt`.

`dueDate` es la fecha límite, mientras que `scheduledStart` y `scheduledEnd`
son el horario opcional de ejecución para la futura agenda. Si ambos horarios
existen, el fin no puede preceder al inicio; la fecha límite tampoco puede
preceder al inicio. Ambos horarios se guardan como `Timestamp` nullable, por
lo que las tareas existentes siguen siendo compatibles.

El repositorio comprueba la jerarquía contra `project_objectives` y
`project_activities` y verifica que cada responsable sea un usuario activo con
rol `worker` y membresía activa en la obra. Admin administra todas las tareas,
supervisor solo las de sus obras y worker solo consulta sus tareas asignadas;
su detalle no muestra porcentajes administrativos. Las reglas replican la
inmutabilidad de la jerarquía y validan fechas, estados, prioridades y los
campos obligatorios de nuevas tareas.

Las tareas legacy sin `objectiveId` o `activityId` no se eliminan ni reciben
una relación inventada: se presentan como tareas heredadas y pueden asociarse
manualmente en una HU/flujo administrativo posterior. Sus
`task_progress_reports` siguen vinculados por `taskId`.

Las consultas actuales por actividad, trabajador y obra se ordenan por fecha
límite. `firestore.indexes.json` añade los índices de `activityId +
scheduledStart` y `assignedUserIds array-contains + scheduledStart` para la
posterior vista calendario, además de los índices por fecha límite existentes.

Validación manual: como admin abra Obra → Objetivo → Actividad, seleccione
**Agregar**, asigne uno o más trabajadores activos, programe inicio/fin y una
fecha límite posterior; confirme en `tasks/{taskId}` los tres IDs, ambos
horarios y `dueDate`. Reinicie y vuelva a abrir la tarea. Como worker asignado
verifique que puede leerla sin editar ni ver porcentajes. Despliegue reglas e
índices con `firebase deploy --only firestore:rules,firestore:indexes`.

## HU 4.2: notificaciones push con Firebase Cloud Messaging

`notifications/{notificationId}` sigue siendo el origen persistente de los
avisos. FCM no se invoca desde Flutter con secretos: la Function
`sendPushOnNotificationCreated` se activa al crear la notificación y entrega
un aviso a cada dispositivo activo del destinatario.

- Cada instalación registra `users/{uid}/devices/{installationId}` con token,
  plataforma, ID local aleatorio, estado y timestamps. No se usa IMEI, MAC,
  ubicación ni un token único por usuario. El token se registra tras login,
  se actualiza con `onTokenRefresh` y se desactiva antes de cerrar sesión.
- Android declara `POST_NOTIFICATIONS`, crea el canal de alta importancia
  `general_notifications` y solicita permiso una sola vez. En foreground se
  muestra solo un `SnackBar`, sin duplicar la bandeja interna de Firestore.
- La Function busca devices activos, deduplica y envía en lotes de 500. Si FCM
  devuelve un token inválido, lo desactiva; un fallo push nunca revierte el
  evento de negocio ni la notificación interna.
- El payload solo contiene `notificationId`, `entityType`, `entityId`,
  `projectId` cuando existe y `notificationType`; no incluye presupuestos,
  historiales, tokens o comentarios. Los clientes solo reciben actualizaciones
  explícitamente publicadas (`clientProgressPublished` o `projectUpdated`).
- Al tocar una push, Flutter recupera primero la notificación persistida del
  usuario autenticado y reutiliza `NotificationNavigationService` para abrir
  la ruta protegida. Sin sesión va a login y conserva el tap; si ya no existe
  o no hay permiso, informa que la información no está disponible.

Configuración/despliegue desde `mobile_app/`:

```bash
flutter pub get
flutter analyze
flutter test
cd functions
npm ci
npm test
cd ..
firebase deploy --only firestore:rules
firebase deploy --only functions
```

`firebase.json` ejecuta la compilación TypeScript antes de desplegar. La
Function usa `southamerica-east1` (São Paulo, junto a Firestore); escoge una región distinta antes del
primer despliegue si la infraestructura del proyecto lo requiere. Cloud
Messaging debe estar habilitado para la app Android con el mismo application
ID; nunca agregues Server Keys, service accounts ni secretos al cliente.

## Modelo Firestore

- `projects/{projectId}`: datos de obra, miembros, estado, contadores de
  tareas y avance de obra.
- `project_members/{projectId}_{userId}`: membresía activa y rol en la obra.
- `tasks/{taskId}`: tarea, trabajadores asignados, prioridad, estado,
  `progressPercentage` y `objectivesCount`.
- `task_objectives/{objectiveId}`: `projectId`, `taskId`, `title`,
  `description`, `weight`, `status` (`pending`, `in_progress`, `completed`),
  `order`, `createdBy`, timestamps y datos de completado.
- `users/{uid}`: perfil, rol y estado activo del Sprint 1.

- `task_progress_reports/{reportId}`: evidencia enviada por un trabajador con
  `projectId`, `taskId`, `objectiveId`, `createdBy`, `description`, `workDate`, `status`
  (`submitted`), `photos`, `photoCount`, `createdAt` y `updatedAt`.

## HU 3.2: reportes de avance

Desde el detalle de una tarea asignada, un trabajador activo puede usar
**Registrar avance**. La descripción es obligatoria (máximo 2000 caracteres),
la fecha de trabajo no puede ser futura y se deben adjuntar entre una y cinco
fotografías JPG/JPEG, PNG o WEBP, de máximo 10 MB cada una. También debe
seleccionarse un objetivo activo (`pending` o `in_progress`) de la tarea; los
objetivos completados no aparecen ni aceptan nuevos avances.

Las evidencias se suben primero a Firebase Storage en esta ruta:

```text
projects/{projectId}/tasks/{taskId}/progress_reports/{reportId}/photo_{n}.jpg
```

Después se crea el documento de Firestore. Si esa creación falla, la app intenta
borrar los archivos que ya subió. El reporte no modifica
`tasks.progressPercentage`, el estado de tarea, objetivos ni métricas de obra:
es evidencia para la futura revisión por supervisor.

Cada reporte queda asociado a un único objetivo activo de su tarea mediante
`objectiveId`. Así, la evidencia no cambia el porcentaje, pero conserva el
contexto del hito trabajado. La aplicación evita eliminar objetivos que ya
tengan reportes asociados.

Los workers solo crean en tareas asignadas de obras donde son miembros activos
y solo leen sus propios reportes. Supervisor y admin pueden leer reportes
internos de sus obras/todas las obras. El client no tiene acceso a reportes ni
fotos internas; los reportes no se pueden editar o eliminar en esta HU.

## Objetivos y avance de tareas

Cada tarea nueva requiere uno o más objetivos y sus pesos deben sumar
exactamente 100%. La aplicación no ofrece un campo editable de porcentaje:
`tasks.progressPercentage` es la suma de pesos de objetivos completados y
`objectivesCount` se recalcula en la misma transacción que cada alta, edición,
cambio de estado o eliminación.

Las tareas heredadas de Sprint 2 sin objetivos siguen cargando y muestran una
configuración pendiente. Admin y supervisor pueden configurarlas. Una tarea no
puede marcarse como terminada si su progreso es menor a 100; al reabrir un
objetivo, una tarea terminada vuelve a `in_progress`.

Los reportes de avance no alteran objetivos. Por ahora los objetivos conservan
la estrategia previa de eliminación física; las futuras HUs de revisión deben
evaluar referencias antes de permitir cambios estructurales.

## HU 3.5: dashboard e historial de tarea

Los inicios de administrador, supervisor y trabajador usan `StreamProvider`
con consultas por rol: obras asignadas, tareas relevantes y los cinco reportes
más recientes. El supervisor consulta solo IDs de sus obras y el worker usa
`assignedUserIds array-contains` y `createdBy`; los contadores se actualizan al
recibir cambios de Firestore. Las tarjetas de obra, tarea y reporte navegan a
las rutas existentes.

`task_activity_events` es una colección de auditoría inmutable. No duplica
reportes ni comentarios: conserva solo los datos que no pueden reconstruirse
del estado actual, especialmente los porcentajes de objetivo y tarea antes y
después de aprobar un avance. El historial de la tarea consume ese stream y
muestra envíos, aprobaciones, rechazos, fotos asociadas y comentario de
revisión. Sus reglas limitan lectura a admin, supervisor de la obra y al
worker autor de su avance; el cliente no puede leer reportes, tareas, objetivos
ni historial interno.

Para validar: envía un reporte como worker y confirma que aparece en su inicio;
ábrelo como supervisor, apruébalo o recházalo y confirma que cambian el
contador y la actividad sin reiniciar. En la tarea revisa los valores antes y
después. Como cliente confirma que solo ve datos generales y fechas de sus
obras, sin porcentajes, tareas ni reportes internos.

## Permisos

- Admin: administra objetivos de cualquier obra.
- Supervisor: administra solo objetivos de tareas de sus obras.
- Worker: lectura de objetivos de tareas que tiene asignadas.
- Client: lectura según su acceso vigente a la obra.

Las reglas de Firestore impiden escrituras de worker y client, restringen al
supervisor por obra y no permiten una tarea `completed` con progreso menor a
100.

## Índices y despliegue

`firestore.indexes.json` incluye el índice de `task_objectives` por `taskId` y
`order`. Desde `mobile_app`:

```bash
flutter pub get
flutter analyze
flutter test
firebase deploy --only firestore:rules,firestore:indexes,storage
```

## HU 4.7: patrones de experiencia y resiliencia

- `AppErrorMapper` es la única capa para convertir errores de Firebase Auth,
  Firestore, Storage y Cloud Functions en texto para el usuario. No se debe
  interpolar una excepción (`$error`) en pantallas, diálogos o snackbars.
- `AppErrorState` estandariza error, mensaje seguro y **Reintentar**. Invalida
  el provider correspondiente desde el callback de reintento.
- `AppEmptyState` estandariza listas vacías y permite un CTA solo cuando el rol
  puede ejecutar la acción.
- Las acciones asíncronas deben deshabilitar su control mientras están en curso;
  `PrimaryButton.loading` bloquea taps y muestra un indicador. Las acciones de
  despublicar/ocultar confirman que no borran la evidencia interna.
- Los formularios validan antes de enviar, usan teclados apropiados, recortan
  texto al persistir y presentan mensajes junto al campo o en un único
  `SnackBar`.

### Smoke test manual

Verifica por cada rol el inicio, navegación a sus rutas permitidas, carga de
listas, estado vacío y logout. Para Admin prueba además crear obra, aprobar un
avance y publicar/ocultar contenido; para Gestor y Supervisor revisa tareas,
calendario y aprobaciones; para Trabajador registra un avance; para Cliente
abre obra, progreso publicado y galería. Simula red limitada, `permission-denied`,
un documento eliminado y una imagen inexistente: la UI debe mostrar un mensaje
amigable, sin detalles técnicos, y reintento cuando aplique.

## HU 4.5: vencimientos y recordatorios

`DeadlineService` deriva el vencimiento en memoria, sin persistir `isOverdue`.
Una tarea de obra es final en `completed` o `cancelled`; una operativa lo es en
`approved` o `cancelled`. Una operativa `pending_review` se presenta como
**Pendiente de revisión** y no como atraso del responsable. La interfaz compara
las fechas en la zona local del dispositivo; el backend evalúa los recordatorios
en `America/Bogota`. Las tareas sin `dueDate` no participan.

El calendario conserva las fuentes `tasks` y `operational_tasks`, añade filtros
**Vencidas**, **Vencen hoy** y **Próximas**, y ofrece el rango **Pendientes**.
Sus tarjetas muestran la etiqueta derivada y texto relativo. El dashboard suma
el indicador mínimo de vencidas y vencen hoy; el cliente continúa fuera de
estos módulos internos.

La función programada `checkTaskDeadlines` se ejecuta cada hora. Lee solamente
el rango `dueDate` de 48 horas anteriores a 25 horas posteriores, emite un
recordatorio a 24 h, al inicio del día de vencimiento o al entrar en atraso y
no llama directamente a FCM. Cada envío crea en la misma transacción una
notificación interna y un recibo determinista en `deadline_reminders` que
incluye tipo, tarea, usuario y `dueEpoch`; un reintento no duplica el push y
reprogramar una fecha permite un recordatorio nuevo. El push existente se
origina al crear la notificación.

En tareas de obra se notifica cada `assignedUserIds`; en operativas, a
`assignedTo` y, cuando vence, también a `assignedBy`. Antes de escribir, la
función vuelve a validar estado, fecha, usuario activo y rol (nunca cliente).
`deadline_reminders` no es legible ni escribible por clientes.

Despliegue:

```bash
firebase deploy --only functions,firestore:rules,firestore:indexes
```

## HU 4.6: dashboard por rol

El inicio operativo se compone en tiempo real mediante `DashboardRepository` y
providers de Riverpod; no existe una colección `dashboard_metrics`. Admin ve
obras activas, vencimientos, avances `pending_admin`, operativas que él asignó
para revisión, promedio de `project_internal_metrics`, alertas y los últimos
cinco eventos del timeline. Gestor recibe el mismo resumen, limitado por la
consulta existente `managerId == uid`. Supervisor ve solo operación de sus
obras (sin progreso interno ni datos financieros). Worker ve únicamente sus
tareas asignadas, operativas recibidas, reportes propios y notificaciones sin
leer. El dashboard Client publicado no se modifica.

Los atrasos y los vencimientos de hoy se derivan exclusivamente con
`DeadlineService`; las aprobaciones siguen tomando su estado de
`task_progress_reports`. Las tarjetas llevan a las pantallas existentes de
obras, calendario, tareas, revisión de avance u operativas. La actividad
reciente consulta `project_timeline_events` solo para Admin/Gestor, que son los
roles autorizados por las reglas. El índice ya declarado `projectId +
createdAt DESC` cubre la consulta acotada del Gestor; no se añaden reglas ni
índices para exponer métricas sensibles.

Validación manual: cree tres obras activas con métricas internas 50/70/90 y
compruebe 70% como promedio Admin; asigne dos al Gestor A y una al Gestor B y
confirme que A no recibe la tercera. Prepare tareas vencidas y para hoy,
reportes en cada estado de revisión y operativas `pending_review`; cada rol
debe ver solo sus conteos. Como Supervisor/Worker confirme que nunca se hace
una lectura de `project_internal_metrics` ni `project_financials`; como Client
confirme que permanece en su inicio publicado.

## HU 4.4: historial consolidado de obra

`project_timeline_events` es una proyección de auditoría; no sustituye obras,
tareas ni reportes de avance. Los repositorios registran entradas inmutables con
timestamp de servidor, agrupadas por `projectId`. El detalle de obra muestra
Historial solo a Admin y al Gestor asignado. La primera página es en tiempo real
y carga 30 eventos; las siguientes se solicitan con cursor por `createdAt DESC`.

Antes de desplegar, publique las reglas, índices y Cloud Functions: la
publicación de fotografías crea su evento desde el backend.

## Flujo funcional completo

La aplicación integra la estructura **Obra → Objetivo → Actividad → Tarea**
con cinco roles: Administrador, Gestor, Supervisor, Trabajador y Cliente. El
Gestor y el Supervisor pueden gestionar la estructura únicamente en las obras
asignadas; el Trabajador ejecuta tareas asignadas y registra avances con
evidencia. Los reportes atraviesan `pending_supervisor`, `pending_manager` y
`pending_admin`; solo la aprobación final actualiza el progreso interno
ponderado. El control de estado en transacción evita aplicar dos veces el
mismo reporte.

El avance publicado al Cliente vive separado en `client_project_status`: el
Administrador lo publica de forma explícita y no se actualiza cuando cambia el
progreso interno. Los hitos publicados son copias seguras en
`client_project_milestones`; el Cliente no puede leer tareas, reportes,
finanzas, métricas internas, evidencias ni calendario interno.

Las tareas operativas usan `operational_tasks` y una aprobación directa por
quien las asignó. El calendario combina en tiempo real `tasks` y
`operational_tasks`, sin una colección duplicada. Las reglas de Firestore y
Storage son la fuente de autorización; las protecciones de ruta solo mejoran
la navegación.

Colecciones activas: `users`, `projects`, `project_members`,
`project_objectives`, `activity_templates`, `project_activities`, `tasks`,
`task_progress_reports`, `operational_tasks`, `project_financials`,
`project_internal_metrics`, `client_projects`, `client_project_status` y
`client_project_milestones`.

### Legacy / en transición

`task_objectives` y `projects.budgetAmount` se conservan para lectura de datos
anteriores. Las tareas legacy sin `activityId` no se asignan automáticamente a
una actividad: la interfaz las mantiene como pendientes de configuración, sin
inventar relaciones ni modificar datos existentes.

### Validación end-to-end

1. Como Administrador cree una obra, asigne Gestor, Supervisor, Trabajador y
   Cliente, y cree objetivo, actividad y tarea.
2. Como Trabajador envíe un avance con fotografía; apruébelo como Supervisor,
   Gestor y finalmente Administrador. Confirme que solo esta última acción
   recalcula el progreso.
3. Publique un porcentaje de Cliente y confirme que el Cliente ve solo ese
   valor y sus hitos publicados, incluso si luego cambia el avance interno.
4. Cree una tarea operativa, envíela con evidencia y apruébela como
   asignador; confirme que aparece junto con la tarea de obra en Calendario.
5. Compruebe accesos directos: Cliente a `/calendar`, rutas de proyecto y
   finanzas; Trabajador a rutas administrativas; y Supervisor a finanzas.
   Deben ser bloqueados por el router y por las reglas de Firebase.

## HU 3.6.9: vista publicada para cliente

La experiencia del cliente ya no consume `projects`, objetivos, actividades,
tareas, reportes ni métricas internas. La app usa tres proyecciones separadas:

- `client_projects/{projectId}` contiene únicamente nombre, ubicación, fechas
  y estado general seguros. No es una relación adicional: la autorización de
  cada cliente sigue usando `project_members/{projectId}_{uid}`.
- `client_project_status/{projectId}` contiene el porcentaje y mensaje que el
  **Admin** publicó expresamente. `progressPercentage` acepta de 0 a 100 y no
  se sincroniza con `project_internal_metrics.internalProgressPercentage`.
- `client_project_milestones/{activityId}` contiene una copia segura de cada
  actividad completada que el Admin eligió publicar. El cliente nunca lee
  `project_activities`.

El Admin publica el avance desde **Obra → Información para el cliente** y
puede publicar o despublicar una actividad completada desde su detalle. El
Gestor puede consultar el estado publicado, sin editarlo. Client solo puede
leer documentos publicados de obras donde tenga membresía activa; Worker no
tiene acceso. Las reglas también retiran al cliente la lectura de `projects`,
usuarios ajenos, finanzas, tareas, calendario, reportes y métricas internas.

Las obras nuevas crean su proyección segura en la misma operación de alta. En
obras existentes, la primera publicación de estado o hito la genera; así no se
requiere ninguna migración destructiva.

Las rutas de cliente son `/client`, `/client/projects` y
`/client/projects/{projectId}`. El dashboard y detalle usan streams de
Firestore: una actualización publicada por Admin se refleja sin reiniciar. Si
no existe estado publicado se muestra “Estamos preparando la información de
avance de tu obra”; si no hay hitos, se muestra su estado vacío.

Validación manual: cree/abra Apartamento 804 como Admin, publique 55% y un
mensaje desde la sección indicada. Marque como visibles actividades internas
completadas. Al iniciar como cliente asociado, compruebe que ve 55% y los
hitos, nunca el progreso interno (por ejemplo 68%), pesos, tareas, evidencias
ni presupuestos. Cambie solo la métrica interna y confirme que el 55% no
cambia; publique 60% y verifique la actualización en tiempo real. Antes de
validar en Firebase despliegue las reglas:

```bash
firebase deploy --only firestore:rules
```

## HU 3.6.8: presupuestos separados

Los presupuestos de ejecución y comerciales no se guardan en `projects`.
Cada obra puede tener un único documento privado en
`project_financials/{projectId}` con `internalBudgetAmount`,
`clientBudgetAmount`, `currency` (`COP`) y la auditoría `createdBy`,
`createdAt`, `updatedBy`, `updatedAt`. Los valores se persisten como números;
la interfaz los presenta con separador colombiano (por ejemplo,
`$ 85.000.000`). Ambos son opcionales e independientes.

Solo Admin y el Gestor asignado a la obra pueden leer o escribir este
documento. Supervisor, Trabajador y Cliente no lo consultan desde Flutter y
las reglas de Firestore deniegan su lectura/escritura. La sección **Información
financiera** está en el detalle de obra para Admin/Gestor; la pantalla protegida
es `/projects/{projectId}/financials`.

`projects.budgetAmount` se conserva sin alterarlo exclusivamente por
compatibilidad con obras previas. Se considera un valor **legacy sin
clasificar**: no se copia de forma automática a ninguno de los dos nuevos
presupuestos, no se modifica y ya no se muestra como presupuesto operativo.
Su clasificación debe realizarse manualmente por administración. Una futura
vista de cliente, si se aprueba, deberá leer una proyección comercial limitada
que nunca incluya el presupuesto interno.

Validación manual: como Admin cree o abra Apartamento 804, entre a Información
financiera y guarde `85.000.000` como interno y `110.000.000` como cliente.
Confirme `project_financials/{projectId}` (los números sin separadores y COP),
reinicie la app y verifique los valores. Como Gestor de la obra cambie el
interno y confirme `updatedBy`/`updatedAt`; como Gestor ajeno, Supervisor,
Trabajador o Cliente pruebe la lectura directa y confirme `permission-denied`.
Antes de validar en Firebase, despliegue las reglas:

```bash
firebase deploy --only firestore:rules
```

## HU 3.6.7: progreso interno ponderado

El progreso operativo se calcula de abajo hacia arriba, separado del avance
que verá el cliente (aún fuera de alcance):

- Actividad: `Σ(task.weight × task.progressPercentage / 100)`.
- Objetivo: `Σ(activity.weight × activity.progressPercentage / 100)`.
- Obra: `Σ(objective.weight × objective.progressPercentage / 100)`.

Los pesos aceptan decimales en `(0, 100]`. La validación central informa total,
faltante o exceso y nunca normaliza pesos. Un peso ausente en datos anteriores
se trata como configuración pendiente, sin migraciones destructivas.

El flujo continúa siendo `pending_supervisor -> pending_manager ->
pending_admin -> approved`. Solo la aprobación final aplica el porcentaje total
de la tarea (no un delta) y recalcula actividad, objetivo y obra en la misma
transacción. Los reportes guardan `progressApplied`, fecha y actor para evitar
una segunda aplicación. Los reportes pendientes o rechazados no alteran el
progreso oficial.

La métrica de obra se persiste en `project_internal_metrics/{projectId}`, no
en el documento público de `projects`; solo admin y el gestor de la obra pueden
leerla. Por eso el cliente no recibe el progreso interno aunque pueda leer su
proyecto. `task_objectives` se mantiene para tareas anteriores sin `activityId`;
las tareas de la jerarquía actual usan el nuevo recálculo tras la aprobación.

Validación manual: configure 30/40/30 en objetivos y pesos que sumen 100% en
cada padre. Apruebe una tarea de peso 40 al 100% y otra de peso 60 al 50% y
confirme actividad 70%. Compruebe que estados pendientes/rechazados no cambian
valores y que cliente no puede leer `project_internal_metrics`.

## HU 3.6.6: calendario unificado

`/calendar` reúne en una sola agenda las fuentes reales `tasks` y
`operational_tasks`. No existe ni se escribe una colección `calendar_items`:
`CalendarItem` es un modelo efímero de presentación que normaliza ambos tipos,
incluye el tipo de origen y conserva `sourceId` para abrir el detalle ya
existente de tarea de obra u operativa.

La fecha principal es `scheduledStart`; en su ausencia se utiliza `dueDate`.
Las consultas por rango se hacen por ambos campos, se combinan en streams y se
deduplican por fuente/ID antes de ordenar. Así un documento con las dos fechas
aparece una sola vez y conserva el inicio programado. La vista mensual usa
widgets nativos, permite cambiar de mes, volver a hoy y selecciona un día; la
vista Lista agrupa por día. Hay filtros de tipo, estado, obra y rango.

El worker recibe solo sus tareas de obra asignadas y operativas recibidas. El
supervisor y gestor consultan tareas de las obras que tienen asignadas y sus
operativas recibidas/asignadas; admin tiene alcance administrativo. Client no
ve el acceso y la ruta está protegida. Los streams actualizan el calendario en
tiempo real dentro del rango visible.

Los índices adicionales declarados en `firestore.indexes.json` cubren obra +
inicio programado y operativas por responsable/asignador + inicio/fecha límite.
Despliegue reglas e índices antes de validar:

```bash
firebase deploy --only firestore:rules,firestore:indexes
```

Validación manual: cree una `tasks` con inicio 15 oct. 08:00–11:00 y una
`operational_tasks` para el mismo usuario a las 14:00–15:00. Abra Calendario,
seleccione el 15 y confirme las etiquetas **OBRA** y **OPERATIVA**; pulse cada
una y compruebe que abre su detalle correspondiente. Pruebe tipo, estado y
obra; como worker confirme que no aparecen tareas ajenas y como client que
`/calendar` redirige al inicio permitido.

## Validación manual HU 3.1

1. Inicie como admin o supervisor y abra una tarea.
2. Cree objetivos de 40, 30, 20 y 10; confirme peso total 100%.
3. Compruebe en Firestore los documentos `task_objectives` y
   `tasks.objectivesCount == 4`.
4. Complete 40 y 30; confirme `progressPercentage == 70` y que finalizar la
   tarea está bloqueado.
5. Complete los demás objetivos; confirme 100% y finalice la tarea.
6. Reabra un objetivo y compruebe que el progreso disminuye y la tarea vuelve
   a proceso.
7. Entre como worker y compruebe que los objetivos son solo de lectura.

## Validación manual HU 3.2

1. Despliega las reglas y crea/habilita el bucket de Firebase Storage si
   Firebase Console lo solicita.
2. Inicia sesión como worker, abre una tarea asignada y pulsa **Registrar
   avance**. Comprueba que no deja enviar sin fotos ni descripción.
3. Adjunta entre una y cinco fotos, selecciona una fecha no futura y envía.
   En Firestore Console, revisa `task_progress_reports/{reportId}`: debe tener
   `projectId`, `taskId`, `createdBy`, `status: submitted` y `photoCount`.
4. En Storage Console confirma los archivos bajo la ruta documentada. Reinicia
   la app y verifica el historial de avances de la tarea.
5. Confirma que no cambiaron porcentaje/estado de tarea, objetivos ni avance
   de obra. Un supervisor puede leer el reporte; un client no.

## HU 3.6.4: Gestor y aprobación jerárquica

Los roles operativos son `admin`, `manager` (Gestor), `supervisor`, `worker` y
`client`. Una obra nueva exige `managerId` y una membresía `projectRole:
manager`; una obra anterior sin Gestor continúa legible para el administrador.

Los reportes nuevos recorren `pending_supervisor` → `pending_manager` →
`pending_admin` → `approved`. Los rechazos conservan `rejectedByRole`,
`rejectedBy`, `rejectedAt`, `rejectionComment` y `returnToRole`. La auditoría
se almacena en el mapa `approvalHistory`, por nivel (`supervisor`, `manager`,
`admin`), sin sobrescribir aprobaciones previas. Las reglas verifican el nivel,
la transición y el usuario autenticado asignado a la obra.

## HU 3.6.5: tareas operativas independientes

`tasks` sigue siendo exclusivamente trabajo de obra dentro de **Objetivo →
Actividad → Tarea**. Esta HU incorpora la colección aislada
`operational_tasks/{id}` para encargos cotidianos, con `projectId` nullable.
No migra ni cambia las tareas de obra existentes.

`OperationalTask` persiste título, descripción, asignador, responsable,
prioridad, fechas de programación y límite, cumplimiento, evidencia y revisión.
Sus estados son `pending`, `in_progress`, `pending_review`, `approved`,
`rejected` y `cancelled`. El asignador directo (`assignedBy`), no la cadena de
avances de obra, es el único que revisa y puede aprobar, rechazar o cancelar.

La jerarquía de delegación es admin → gestor/supervisor/trabajador; gestor →
supervisor/trabajador; supervisor → trabajador. No se permiten
autoasignaciones, ni delegación de worker/client. Una tarea ligada a obra exige
que su responsable sea miembro activo. Las tareas tienen historial inmutable
en `operational_tasks/{taskId}/history/{eventId}` y evidencia opcional u
obligatoria bajo `operational_tasks/{taskId}/evidence/{fileName}` (JPG, PNG o
WEBP, máximo 10 MB).

La app incluye **Tareas operativas**, creación, detalle, cumplimiento,
reenvío, revisión y dashboard mínimo. Sus rutas son `/operational-tasks`,
`/operational-tasks/create` y `/operational-tasks/{taskId}`. La etiqueta
“Operativa” evita confundirlas con una tarea constructiva.

Las reglas de Firestore validan actor, jerarquía, inmutabilidad y transición;
Storage permite evidencia solo al responsable, asignador y administración, y
nunca al cliente. Los índices incluyen consultas por responsable, asignador,
pendientes de revisión y programación por obra.

Validación manual: admin asigna una visita con evidencia obligatoria a un
supervisor; este la inicia, adjunta foto y la envía; ese mismo admin la aprueba.
Luego pruebe rechazo con comentario y reenvío. Repita gestor → trabajador y
confirme que no intervienen supervisor ni admin. Despliegue con:

```bash
firebase deploy --only firestore:rules,firestore:indexes,storage
```
## HU 4.7.2: Administración de usuarios, roles y accesos

El módulo **Usuarios** está disponible solamente para administradores en `/admin/users`. Permite consultar la primera página de 50 perfiles, filtrar por rol/estado, buscar dentro de esa página, crear cuentas, editar nombre y teléfono, cambiar rol, activar/desactivar y consultar las obras relacionadas en `project_members`. Las rutas y Firestore Rules bloquean a cualquier otro rol; la interfaz no es el control de seguridad.

Las cinco opciones de rol son exactamente `admin`, `manager`, `supervisor`, `worker` y `client`. Los datos administrativos sensibles se hacen mediante Functions: `createManagedUser`, `updateManagedUser`, `setManagedUserActive` y `requestManagedUserPasswordReset`. Nunca se crea una cuenta desde la sesión Firebase Auth del administrador. Las Functions verifican el perfil activo del actor en Firestore, protegen al último administrador activo y rechazan cambios de rol mientras haya membresías activas incompatibles.

La creación usa un recibo idempotente y compensa la cuenta de Authentication si falla la creación del perfil. Al desactivar se bloquea Auth, se revocan refresh tokens y se inactivan dispositivos FCM; los datos históricos y las membresías no se eliminan. `admin_audit_events` conserva una auditoría privada con actor, destinatario, operación y fecha.

Actualmente no hay proveedor de correo transaccional configurado. Las Functions pueden generar el enlace seguro de contraseña, pero no lo devuelven ni lo almacenan ni afirman haberlo enviado: la auditoría marca la entrega como pendiente de correo externo. Antes de usar invitaciones o restablecimientos en producción, integra un proveedor de correo seguro dentro de la Function y actualiza ese estado con el resultado real.

Despliegue (no se ejecuta automáticamente):

```bash
npm --prefix functions run build
firebase deploy --only functions,firestore:rules,firestore:indexes
```

## Estabilización MVP (diciembre 2026)

Correcciones de permisos e integración previas al piloto en Google Play. No se
agregaron funcionalidades nuevas.

- **Gestor y Supervisor ya pueden asignar personas.** Las listas de
  trabajadores/supervisores y la validación al crear o editar tareas, equipo de
  obra y tareas operativas leían `users`, que las reglas solo permiten al Admin.
  Ahora usan `user_directory`, una proyección mínima (nombre, rol, estado)
  mantenida por la Function `syncUserDirectoryOnWrite`.
- **Solo el Admin crea y elimina objetivos.** Gestor y Supervisor los editan
  (el Supervisor sin pesos ni porcentajes). Aplica en la app, el router y las
  reglas.
- **Retiro de trabajadores por Supervisor:** la actualización incluye
  `assignedBy`/`assignedAt`, requeridos por las reglas. Volver a asignar a un
  trabajador ya no falla por un evento de timeline duplicado.
- **Usuarios nuevos pueden ingresar:** tras `createManagedUser` la app envía
  el correo de Firebase Auth para definir contraseña; **Restablecer acceso**
  también lo envía. Una creación fallida puede reintentarse.
- **Dashboard:** las tareas se consultan solo en estado abierto y, para
  Gestor/Supervisor, por obra (sin el tope silencioso de 30 obras), así el
  historial de tareas terminadas no oculta vencimientos.
- El nombre visible en Android es **JJP Ingeniería**. Mensajes sigue fuera de
  la navegación.

### Despliegue de esta versión

```bash
npm --prefix functions ci
firebase deploy --only functions,firestore:rules,firestore:indexes
```

Después, como Admin, abre **Usuarios → ⋮ → Sincronizar datos de asignación**
una vez. Llena `user_directory` y `worker_task_views` con los datos
existentes; los cambios posteriores se sincronizan solos.

### Verificación

```bash
flutter analyze && flutter test
npm --prefix functions run build
npm --prefix rules-tests install && npm --prefix rules-tests test   # requiere Java
```

El workflow `.github/workflows/ci.yml` ejecuta las tres verificaciones en cada push.

## Creación de obra y borrado lógico (diciembre 2026)

**Creación de obra (Admin)**

- Los campos obligatorios se marcan con `*` y una nota lo indica arriba del
  formulario (también en editar obra).
- Debajo de las fechas se muestra la duración en **días hábiles de Colombia**:
  lunes a viernes, sin festivos nacionales (fijos, Ley Emiliani y los que
  dependen de la Pascua), contando inicio y fin. Se calcula sin conexión en
  `lib/core/utils/colombian_business_days.dart`.
- Al crear solo se elige el **gestor**. Supervisor, clientes y trabajadores se
  asignan después en **Gestionar equipo**; ahí solo el gestor es obligatorio.
- Sigue siendo obligatoria la estructura inicial (objetivo, actividad y tarea).
  La tarea inicial se crea sin trabajadores (las reglas ya aceptan
  `assignedUserIds` vacío); al editarla se le asignan.

**Eliminar obra (solo Admin, borrado lógico)**

- En el detalle de la obra, Admin tiene **Eliminar obra** (con confirmación).
  La obra queda con `isDeleted`, `deletedAt` y `deletedBy`; no se borra
  ningún dato (tareas, reportes, fotos, finanzas, historial).
- Desaparece para todos: Gestor y Supervisor (las reglas les niegan la obra y
  su estructura), trabajadores (la Function borra sus `worker_task_views`),
  cliente (`client_projects.isDeleted` y regla) y los recordatorios de
  vencimiento.
- Admin las ve en **Obras → Eliminadas** y puede **Restaurar obra**; al
  restaurar se regeneran las vistas de los trabajadores.
- El borrado físico de `projects` queda bloqueado en las reglas.

Despliegue (lo ejecuta el usuario):

```bash
npm --prefix functions ci
firebase deploy --only firestore:rules,functions
```

Validación manual:

1. Admin → Nueva obra: ver los `*`, cambiar fechas y comprobar los días
   hábiles (p. ej. 30/03/2026 a 03/04/2026 = 3 días por Semana Santa). Crear
   la obra eligiendo solo el gestor.
2. Gestionar equipo: asignar supervisor, cliente y trabajadores después.
3. Eliminar la obra: ya no aparece para Gestor, Supervisor, Trabajador ni
   Cliente; Admin la ve en **Eliminadas** y la restaura.

## Importar cotización desde Excel (diciembre 2026)

En el detalle de una obra existente, Admin ve la tarjeta **Cotización →
Cargar cotización (Excel)**. Lee el archivo del cotizador (`COTIZADOR JJP
2026 ... .xlsx`) directamente en el celular:

- Solo `.xlsx`. Se usan los valores que Excel ya calculó (las cantidades son
  fórmulas), por eso el archivo debe guardarse desde Excel.
- Se ofrecen las hojas **visibles** que tengan la tabla `ITEM / DESCRIPCION /
  CANT` (ESSENTIAL, PREMIUM...). Si hay varias, la app pregunta **qué plan se
  contrató**. Las hojas ocultas (BASE, MANO DE OBRA...) se ignoran.
- **Capítulo → actividad**, **ítem → tarea** (desde 2026-12-12). Toda la
  cotización queda bajo **un solo objetivo** ("Cotización <plan>", peso 100).
  Las tareas nacen sin trabajadores, prioridad media y con fecha límite en la
  entrega estimada de la obra; se asignan después. La importación suma las
  tareas a `totalTasks` de la obra, todo en una sola transacción.
- Ítems con cantidad 0 o vacía (opciones no contratadas) llegan desmarcados;
  los que tienen observación (p. ej. `OBSEQUIO`) se incluyen. En la vista
  previa se pueden marcar/desmarcar ítems y corregir nombres.
- Pesos internos sugeridos: proporcionales al valor (actividades por subtotal
  del capítulo, tareas por valor del ítem), con dos decimales y suma
  100. Un ítem de valor 0 recibe 1 %. El Gestor puede ajustarlos.
- Las tareas solo llevan la cantidad cotizada en su descripción, nunca
  valores en pesos (el Supervisor las lee).
- Cotizaciones importadas antes del cambio (capítulo = objetivo, ítem =
  actividad) siguen leyéndose igual; no se migran. En la cotización interna
  el pago de un ítem es el de su tarea (en las antiguas, las tareas de su
  actividad).
- Los valores (cantidad, unidad, valor unitario, valor, subtotal, AIU, IVA,
  total) y los datos de referencia (cliente cotizado, conjunto, m², plan,
  plazo en días hábiles) quedan en `project_quotes/{projectId}`, legible solo
  por Admin y el Gestor de la obra. Se importa **una sola vez** por obra y no
  se edita.
- La tarjeta **Cotización** muestra la referencia, los capítulos con sus
  ítems y valores, el pie de la cotización y la fecha en que se cumplen los
  días hábiles cotizados desde el inicio de la obra.

Código: `lib/features/quotes/` (`XlsxReader`, `QuoteParser`, `QuoteWeights`,
`ProjectQuoteRepository`, `ProjectQuoteImportPage`). El archivo se elige con
el selector de documentos de Android (canal `co.jjpingenieria.app/documents`
en `MainActivity.kt`, sin permisos de almacenamiento). No se usa
`file_picker`: la 11+ no compila con AGP 9 y `android.builtInKotlin=false`,
y la 10 falla por el jvmTarget de Kotlin 2.4.

Despliegue (lo ejecuta el usuario):

```bash
firebase deploy --only firestore:rules
```

Validación manual:

1. Admin abre una obra → **Cargar cotización (Excel)** → elige el cotizador.
2. Elige el plan (p. ej. PREMIUM: 26 ítems, total $31.800.000), revisa la
   vista previa e importa.
3. La obra muestra 4 objetivos nuevos con sus actividades y pesos; la
   tarjeta Cotización muestra valores y referencia.
4. Con el Gestor de la obra se ve la tarjeta; con el Supervisor no.

## Ajustes de cotización, objetivos y sesión (diciembre 2026)

- **Error rojo al editar nombres en la cotización** (`'_dependents.isEmpty'`):
  el diálogo liberaba su campo de texto mientras se cerraba. Ahora los
  diálogos de texto usan `showTextInputDialog`
  (`lib/shared/widgets/text_input_dialog.dart`), que libera el controlador
  cuando el diálogo se desmonta. Mismo arreglo en los comentarios de tareas
  operativas.
- **Cambio de usuario sin reiniciar la app**: `accessStateProvider` usaba
  `asyncExpand`, que se quedaba escuchando el perfil del primer usuario (un
  snapshot de Firestore nunca termina). Ahora se reconstruye en cada cambio de
  sesión y cancela el listener anterior.
- **Cotización → información financiera**: al importar, el total cotizado
  (`quotedTotal`, o la suma de ítems si el Excel no lo trae) queda como
  **presupuesto del cliente** en `project_financials`. El presupuesto interno
  no se toca. En obras importadas antes, la tarjeta muestra el total de la
  cotización y el formulario lo propone.
- **Eliminar objetivos** (solo Admin): ícono de papelera en la pantalla del
  objetivo. Borra el objetivo y sus actividades; se bloquea si el objetivo
  tiene tareas. Después hay que revisar los pesos de los objetivos restantes.
- **Nueva obra: a mano o con cotización.** "A mano" funciona como antes
  (objetivo + actividad + tarea inicial). "Cotización" carga el Excel en el
  mismo formulario (plan, vista previa, nombres, ítems), precarga el conjunto
  y la fecha estimada según los días hábiles cotizados, crea la obra sin
  tareas e importa la cotización. Si la importación falla, la obra queda
  creada y la cotización se carga desde su detalle. La regla de `projects`
  ahora acepta `totalTasks >= 0`.

Despliegue (lo ejecuta el usuario; necesario para crear obras con
cotización):

```bash
firebase deploy --only firestore:rules
```

Validación manual:

1. Admin → Cargar cotización → editar el nombre de un capítulo → Guardar: no
   aparece la pantalla roja.
2. Importar una cotización → Información financiera muestra el total como
   presupuesto del cliente.
3. Abrir un objetivo sin tareas → papelera → se elimina con sus
   actividades. En uno con tareas, aparece el aviso y no se borra.
4. Cerrar sesión e iniciar con otro usuario sin cerrar la app: entra con el
   nuevo usuario.
5. Nueva obra → Cotización → elegir el Excel → Crear obra: la obra queda con
   los objetivos/actividades del Excel y el presupuesto del cliente.

## Correcciones de QA (12 de diciembre de 2026)

- **Varios gestores y supervisores por obra.** `projects` guarda
  `managerIds` y `supervisorIds`; `managerId`/`supervisorId` quedan como el
  principal (el primero) para obras antiguas. Reglas, repositorios,
  notificaciones y comentarios aceptan a cualquiera de la lista. "Nueva obra"
  y "Gestionar equipo" permiten elegir varios (al menos un gestor).
- **Días hábiles.** Al crear o editar la obra se escribe el inicio y la
  cantidad de días hábiles (lunes a viernes sin festivos de Colombia); la
  fecha de entrega se calcula y se guarda `executionBusinessDays`.
- **Ciudad** con lista (Bogotá D.C. por defecto) y "Otra ciudad" para
  escribirla (solo letras).
- **Visibilidad de tareas por rol (solo Admin).** En crear/editar tarea:
  "Visible para gestores" y "Visible para supervisores" (por defecto, sí).
  Campos `hiddenFromManagers`/`hiddenFromSupervisors`. Las reglas niegan
  abrir una tarea oculta (`get`) y las listas la filtran en la app (Firestore
  no puede consultar "no oculta" sin perder las tareas antiguas). El avance
  de una tarea oculta salta la etapa de ese rol.
- **Pago al trabajador por tarea (solo Admin)** en `task_payments/{taskId}`.
  La tarjeta Cotización tiene la vista "Interna (Admin)": por ítem, cobrado
  al cliente, pagado en las tareas de su actividad y ganancia.
- **Editor del Excel:** cada capítulo e ítem se edita completo (nombre,
  cantidad, unidad, valor unitario, observación y peso %). Los campos
  numéricos no dejan escribir letras; un peso vacío se reparte por valor.
- **Avances del trabajador:** se leía `tasks` y `projects`, que las reglas
  le niegan; ahora usa su `worker_task_views`, y la Cloud Function
  `notifyProgressReviewers` avisa a los revisores. Si la bitácora falla
  después de guardar, ya no se borran las fotos.
- **Navegación:** el botón atrás del sistema vuelve al inicio desde las
  secciones del menú; desde el inicio sale de la app. Margen inferior global
  para la barra de navegación de Android (edge-to-edge).
- **Tarea operativa/obra/tarea creada:** muestran un aviso y vuelven a la
  lista; un fallo de la bitácora ya no se muestra como error.
- **Tareas vencidas** abre la lista con rango de pendientes (incluye fechas
  pasadas); Admin ya no cuenta tareas de obras eliminadas.

Despliegue (lo ejecuta el usuario):

```bash
firebase deploy --only firestore:rules,functions
```

Validación manual:

1. Nueva obra con dos gestores y dos supervisores, 20 días hábiles: la
   entrega se calcula; cada gestor/supervisor ve la obra.
2. Admin oculta una tarea a supervisores: el supervisor no la ve; un avance
   del trabajador llega al gestor.
3. Admin registra un pago en una tarea → Cotización → Interna (Admin).
4. Desde una sección del menú, atrás → inicio; atrás de nuevo → sale.
5. En un teléfono con botones en pantalla, "Crear obra" queda visible.

## Correcciones de QA del Gestor (12 de diciembre de 2026, segunda tanda)

- **El Gestor no podía crear tareas:** crear una tarea suma `totalTasks` de la
  obra en la misma transacción y la regla de `projects` solo dejaba
  actualizar al Admin. Ahora Gestor y Supervisor de la obra pueden mover
  **solo** `totalTasks`, `completedTasks`, `progressPercentage` y
  `updatedAt` (con límites). Además los trabajadores son opcionales al
  crear/editar una tarea: una obra recién creada desde la cotización aún no
  tiene equipo.
- **Obra simplificada para el Gestor:** no ve Información de obra, Equipo
  ni la tarjeta de valores de la cotización. Su sección **Cotización** lista
  los objetivos (capítulos) desplegables con sus actividades; cada una
  muestra % de avance y "N de M tareas terminadas". Al tocar una actividad
  se abren sus tareas con su % y el último avance del trabajador y en qué
  revisión va (supervisor/gestor/admin). Admin y Supervisor ven la misma
  vista como "Objetivos y actividades" (el Supervisor sin porcentajes).
- **Avance de la obra:** se calcula con las actividades creadas
  ("X % · N de M actividades terminadas"): ponderado si los pesos suman 100,
  si no, promedio de lo creado.
- **Historial** plegado por defecto; los eventos se cargan al abrirlo.

Despliegue (lo ejecuta el usuario):

```bash
firebase deploy --only firestore:rules
```

Validación manual:

1. Como Gestor, abrir una obra creada desde cotización → Cotización →
   desplegar un capítulo → tocar una actividad → Agregar tarea sin
   trabajadores: se crea y la actividad pasa a "0 de 1 tareas".
2. Como Gestor no aparecen Información de obra, Equipo ni los valores.
3. El historial aparece cerrado y se abre al tocarlo.

### Cotización: capítulo → actividad, ítem → tarea (2026-12-12)

Al importar el Excel, cada capítulo (OBRA CIVIL, CARPINTERÍA...) es una
**actividad** y cada ítem (Desmontes y demoliciones, Revestimiento...) una
**tarea** de esa actividad, todo bajo un único objetivo "Cotización <plan>".
No cambian reglas ni índices (el Admin ya puede crear tareas y actualizar la
obra); no hace falta desplegar nada.

Validación manual:

1. Admin → Nueva obra → Cotización → cargar el Excel → Crear obra: la obra
   tiene un objetivo "Cotización ...", una actividad por capítulo y una tarea
   por ítem marcado, sin trabajadores; el contador de tareas de la obra
   coincide con los ítems.
2. Abrir una tarea importada → asignarle trabajadores y fechas: se guarda.
3. Admin → Cotización → Interna: registrar un pago en una tarea importada y
   verlo como "Pagado" en su ítem y en su capítulo.
4. Una obra con cotización importada antes del cambio sigue mostrando su
   cotización y sus pagos.

## Correcciones de QA (12 de diciembre de 2026, tercera tanda)

- **El Gestor no podía aprobar avances:** al aprobar, la app consultaba
  `task_objectives` por `taskId` y la regla no lo dejaba (solo tenía el caso
  del Supervisor). Ahora existe `isManagerForTask` en `task_objectives` y en
  `task_progress_reports`, y Supervisor/Gestor ya no hacen esa consulta.
- **Aprobar avance por rol:** el Supervisor solo deja un comentario
  opcional. El Gestor puede proponer el % de la tarea (queda en
  `approvalHistory.manager.proposedProgress`) y el Admin decide el % final
  (el diálogo se precarga con la propuesta). Las fotos del avance se abren
  en grande al tocarlas.
- **Lo que ve el cliente:** se quitó "Información para el cliente" (progreso
  y mensaje a mano). Ahora el Admin, al aprobar un avance, elige **Mostrar
  este avance al cliente** y **Mostrar también las fotos**. El cliente ve los
  mismos objetivos y actividades, sin valores, con una barra por actividad
  (nueva colección `client_project_activities`, escrita solo por el Admin)
  y el avance general en `client_project_status`. En la obra, la sección
  **Avance para el cliente** (solo Admin) muestra lo publicado frente al
  avance interno y permite "Mostrar al cliente" por actividad, "Actualizar
  actividades" o "Publicar todo el avance actual".
- **Comentarios y dudas:** el Gestor lee, abre y responde hilos de sus
  obras; el trabajador ve sus hilos y las respuestas (antes la consulta del
  hilo era rechazada). Se arreglaron los textos con tildes dañadas
  ("AÃºn no hay comentarios").
- **Supervisor:** en "Editar tarea" solo cambia el trabajador responsable
  (también lo exige la regla de `tasks`). Se quitó la sección
  "Responsables" del detalle de tarea.
- **Trabajador:** "Mis tareas" agrupa por obra y muestra las obras donde está
  asignado aunque aún no tenga tareas (lee la ficha básica
  `client_projects`, sin valores). Si sigue viendo "Aún no tienes tareas
  asignadas en esta obra", falta asignarlo como trabajador responsable en
  cada tarea.
- **Gestor:** ya no ve "Información financiera"; su sección se llama
  **Actividades obra**.
- **Cotización interna opcional:** al editar una tarea antes de importar el
  Excel, el Admin puede escribir la **cotización interna** (lo que la tarea
  vale realmente). El valor cotizado al cliente no cambia; la interna se
  guarda como valor interno de la tarea (`task_payments`, solo Admin) y se ve
  en Cotización → Interna.

Despliegue (lo ejecuta el usuario):

```bash
firebase deploy --only firestore:rules
```

Validación manual:

1. Gestor → avance pendiente de gestor → Aprobar avance (con o sin %
   propuesto): pasa a pendiente del Admin.
2. Supervisor → aprobar: el diálogo solo pide comentario. Tocar la foto la
   abre en grande.
3. Admin → aprobar con "Mostrar al cliente" y "fotos": el cliente ve la
   barra de esa actividad y la foto en su galería.
4. Gestor y trabajador abren "Comentarios y dudas" sin error de permisos.
5. Supervisor → Editar tarea: solo aparece el trabajador responsable.
6. Trabajador asignado a una obra sin tareas: la obra aparece en "Mis
   tareas" con "Aún no tienes tareas asignadas en esta obra".
