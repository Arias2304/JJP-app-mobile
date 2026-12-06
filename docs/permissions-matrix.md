# Matriz de permisos — HU 4.7.1

| Rol | Pantallas y acciones permitidas | Restricciones reales |
| --- | --- | --- |
| Admin | Obras, equipo, catálogo, estructura (único que **crea y elimina objetivos**), finanzas, aprobaciones finales y publicaciones al cliente. | Es el único que crea/edita datos generales de la obra, cambia gestor/supervisor/cliente y publica. |
| Gestor | Sus obras, edición de objetivos, creación/edición de actividades y tareas, pesos, progreso interno, finanzas, revisiones `pending_manager` y timeline. | Solo obras cuyo `managerId` coincide; no cambia equipo administrativo, catálogo ni contenido publicado. |
| Supervisor | Sus obras, edición de objetivos (sin pesos), creación/edición de actividades y tareas, fechas/prioridades, tareas, trabajadores de la obra y revisiones `pending_supervisor`. | No edita la obra general, finanzas, pesos, porcentajes ni timeline administrativo. Solo altera membresías de trabajadores. |
| Trabajador | Sus proyecciones de tarea, avances, evidencias, comentarios, tareas operativas y calendario personal. | No lee `tasks` internos: usa `worker_task_views`, sin pesos, progreso interno ni otros asignados. |
| Cliente | Rutas `/client`, estado, hitos y galería publicados de sus obras. | No puede leer colecciones internas, evidencias, tareas, finanzas ni perfiles internos. |

## Cambios de esta HU

- `/projects/:projectId/edit` es exclusiva de Admin y Mensajes se retiró de la navegación principal.
- `projects` solo admite actualizaciones administrativas de Admin. El Supervisor conserva pantallas operativas separadas.
- Los cambios del Supervisor sobre objetivos, actividades y tareas no pueden tocar `weight` ni `progressPercentage`.
- Los perfiles completos (`users`) se limitan al propietario y Admin. `project_assignable_users` es una proyección mínima y acotada por obra para asignaciones.
- `worker_task_views` es una proyección mínima creada por Cloud Functions al cambiar una tarea. Las reglas niegan al trabajador la lectura directa de `tasks`.

## Despliegue y migración

1. Desplegar Functions antes o junto con Firestore Rules: `firebase deploy --only functions,firestore:rules,storage`.
2. Las tareas existentes requieren una escritura administrativa (o un backfill con Admin SDK) para generar `worker_task_views`; el trigger cubre toda creación y actualización posterior.
3. Las membresías existentes requieren una escritura administrativa para poblar `project_assignable_users`; el trigger cubre los cambios posteriores.
4. No desplegar en producción sin ejecutar el conjunto de Emulator Rules y validar las consultas indexadas de asignación.
## HU 4.7.2: administración de usuarios

| Acción | Admin | Otros roles |
| --- | --- | --- |
| Ver `/admin/users` y perfiles completos | Sí | No: ruta y reglas lo rechazan. |
| Crear, editar rol/estado o restablecer acceso | Sí, exclusivamente por Cloud Functions | No. |
| Consultar obras de un usuario | Sí, mediante `project_members` | Solo sus propias relaciones autorizadas. |

`users` no permite al cliente modificar `role`, `isActive`, `uid`, correo ni campos administrativos. Las operaciones de administración y su auditoría son server-only. La consulta del listado se limita a 50 perfiles por carga; la búsqueda de texto se anuncia explícitamente como local a esa página.

## Estabilización MVP (diciembre 2026)

| Acción | Admin | Gestor | Supervisor | Trabajador | Cliente |
| --- | --- | --- | --- | --- | --- |
| Crear / eliminar objetivos | Sí | No | No | No | No |
| Editar objetivos | Sí | Sí, con pesos | Sí, sin pesos ni porcentajes | No | No |
| Crear / editar actividades y tareas | Sí | Sí, sus obras | Sí, sus obras (sin pesos) | No | No |
| Leer `user_directory` (nombre, rol, estado) | Sí | Sí | Sí | No | No |
| Crear tareas operativas | Sí (a Gestor/Supervisor/Trabajador) | Sí (a Supervisor/Trabajador) | Sí (a Trabajador) | No | No |

- `user_directory/{uid}` es una proyección mantenida por la Function
  `syncUserDirectoryOnWrite`: solo `uid`, `fullName`, `role`, `isActive`. Reemplaza
  las lecturas de `users` que Gestor y Supervisor tenían prohibidas por reglas y
  que dejaban vacías las listas de asignación y fallaban al crear tareas.
- Al retirar un trabajador de la obra, el Supervisor sella `assignedBy` y
  `assignedAt`, como exigen las reglas de `project_members`.
- Las reglas se verifican con el emulador: `npm --prefix rules-tests test`.
