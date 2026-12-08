# CYP_MAPA_CANONICO_COMPLETO_V1.md

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

# CYP COMERCIAL — MAPA CANÓNICO DE DESCOMPOSICIÓN FUNCIONAL

Corte documental: 2026-11-05. Fuente primaria: cuatro archivos completos recibidos en esta conversación.

## Decisión de ejecución INMUTABLE HASTA NUEVA ORDEN

Migración del sistema existente, **por componente y de extremo a extremo**, desde Google Apps Script (GS, Index, Styles, Script) hacia **GitHub + Supabase + Desktop**. Reutilizar y adaptar componentes del backend existente; no reconstruir por deporte, no iniciar por ejemplo «Mi Propósito», no ejecutar reconciliación masiva separada, no declarar cierre hasta que el usuario vea y pruebe la función en SU Desktop. Backend y frontend se integran en el mismo ciclo. **No modificar módulos de MBX/CP Credit mientras se migra CYP.**

## 1. Registro físico

| Fuente | Líneas | SHA-256 |
|---|---:|---|
| GS | 246,812 | `adb96b1eed50cf3e535a904b51aee968ad1ead0a13b5045557b45795da0eea85` |
| Index | 2,037 | `a919884b2cc78636eb1d8ead508d842959c51164e56bbe681a74f5fd65d9d259` |
| Styles | 27,936 | `70ca24e61f80b2d31a2752881d3e498132dc1c7282f9ac2a4b938111f50188bd` |
| Script | 43,085 | `d04bc40fdf4ffd22ef248cf2175d730a41f5b7e79914c24fb187d0c60c9724ec` |

## 2. Dominios y subcapacidades — enumeración operativa

La enumeración siguiente define el árbol de construcción. Los identificadores concretos de **cada declaración nominal** están en `CYP_FUNCIONES_ORIGINALES_INVENTARIO.csv`; las **134 acciones** se enumeran abajo y en `CYP_ACCIONES_INTERFAZ.csv`. No inferir que una función nominal equivale a una capacidad independiente.

00. **Plataforma base y navegación:** Contextos, shell, sidebar, perfiles, persistencia, infraestructura, bootstrap.
01. **Identidad y acceso:** Login, sesión, contraseñas, recuperación, perfiles, permisos, activación, revocación, auditoría de acceso.
02. **Personas y organización:** Empleados, perfiles, fotos, roles de vendedor/líder/admin/gerencia, desvinculación.
03. **Configuración y gobierno:** Variables del sistema, permisos, calendario de configuración, parámetros operacionales.
04. **Operación comercial:** Dashboards vendedor/líder, producción, correcciones/anulaciones, metas, niveles, ranking, calendario, historial, incentivos.
05. **Jornada y cumplimiento:** Apertura/cierre jornada, pausas, cobertura, incidencias, días libres, solicitudes, intercambios, planificación automática.
06. **Incidencias laborales y Ticket 3:** Casos, evidencias, notas, revisión, cierre/anulación, Ticket 3 vendedor/líder/admin.
07. **Tareas y comunicaciones operativas:** Tareas propias/asignadas, plantillas, validación, notificaciones, escalamiento.
08. **Compensación y nómina:** Asistencia/ausencias, períodos, preparación, autorización, ejecución, deducciones, préstamos, comprobantes.
09. **Mi Propósito y desarrollo:** Perfiles, objetivos financieros, hábitos, afirmaciones, ciclos, evidencias, grabaciones, saldos y retiros.
10. **Inventario:** Catálogos, unidades, productos, almacenes, existencias, lotes/series, movimientos, reservas, transferencias, costos.
11. **Compras y proveedores:** Proveedores, catálogo, órdenes, recepciones, acuerdos, cuentas por pagar, garantías e incidencias.
12. **BP e inteligencia comercial:** Perfiles BP, niveles de precio, autorizaciones, seguimiento, simulador de costos, modelos, recomendaciones y análisis.
13. **Reportes, indicadores y auditoría:** Consolidados, histórico, indicadores, trazabilidad y auditoría gerencial.

## 3. Correspondencia provisional de funciones nominales según código

| Grupo regex provisional | GS | Script | Total |
|---|---:|---:|---:|
| 01 Identidad y acceso | 289 | 133 | 422 |
| 02 Configuración y organización | 316 | 202 | 518 |
| 03 Jornada y cumplimiento | 292 | 211 | 503 |
| 04 Operación comercial | 261 | 114 | 375 |
| 05 Tareas y notificaciones | 73 | 86 | 159 |
| 06 Nómina y propósito | 321 | 128 | 449 |
| 07 Inventario | 409 | 4 | 413 |
| 08 Compras y proveedores | 47 | 0 | 47 |
| 09 BP e inteligencia | 138 | 0 | 138 |
| 10 Reportes y auditoría | 35 | 39 | 74 |
| 11 Núcleo / transversal | 721 | 149 | 870 |

**IMPORTANTE:** agrupación por nombre aproximado para navegación; no sustituye el árbol definitivo de dependencias y UI.

## 4. Acciones frontend, enumeradas con valor real

### 01 Identidad y acceso — 18 acciones
1. `AUTH_LOGIN` (`ACTION_LOGIN`)
2. `AUTH_SESSION` (`ACTION_SESSION`)
3. `AUTH_TOUCH_ACCESS` (`ACTION_TOUCH_ACCESS`)
4. `AUTH_LOGOUT` (`ACTION_LOGOUT`)
5. `PROFILE_CHANGE_PASSWORD` (`ACTION_PROFILE_CHANGE_PASSWORD`)
6. `ADMIN_PAYROLL_AUTHORIZE` (`ACTION_ADMIN_PAYROLL_AUTHORIZE`)
7. `TASKS_ADMIN_USERS` (`ACTION_TASKS_ADMIN_USERS`)
8. `ADMIN_CREATE_USER` (`ACTION_ADMIN_CREATE_USER`)
9. `ADMIN_RESET_PASSWORD` (`ACTION_ADMIN_RESET_PASSWORD`)
10. `ADMIN_USERS` (`ACTION_ADMIN_USERS`)
11. `ADMIN_UPDATE_USER` (`ACTION_ADMIN_UPDATE_USER`)
12. `ADMIN_SET_USER_ACTIVE` (`ACTION_ADMIN_SET_USER_ACTIVE`)
13. `ADMIN_REVOKE_USER_SESSIONS` (`ACTION_ADMIN_REVOKE_USER_SESSIONS`)
14. `ADMIN_PERMISSIONS` (`ACTION_ADMIN_PERMISSIONS`)
15. `ADMIN_PERMISSIONS_UPDATE` (`ACTION_ADMIN_PERMISSIONS_UPDATE`)
16. `ADMIN_OFFBOARDING_LIST` (`ACTION_ADMIN_OFFBOARDING_LIST`)
17. `ADMIN_OFFBOARDING_DETAIL` (`ACTION_ADMIN_OFFBOARDING_DETAIL`)
18. `ADMIN_OFFBOARDING_EXECUTE` (`ACTION_ADMIN_OFFBOARDING_EXECUTE`)

### 02 Configuración y organización — 17 acciones
1. `ADMIN_PAYROLL_CONFIG_GET` (`ACTION_ADMIN_PAYROLL_CONFIG_GET`)
2. `ADMIN_PAYROLL_CONFIG_UPDATE` (`ACTION_ADMIN_PAYROLL_CONFIG_UPDATE`)
3. `TASKS_LEADER_SELLERS` (`ACTION_TASKS_LEADER_SELLERS`)
4. `TASKS_LEADER_CREATE_FOR_SELLER` (`ACTION_TASKS_LEADER_CREATE_FOR_SELLER`)
5. `TASKS_LEADER_RECOMMENDATIONS` (`ACTION_TASKS_LEADER_RECOMMENDATIONS`)
6. `EMPLOYEES_ADMIN_LIST` (`ACTION_EMPLOYEES_ADMIN_LIST`)
7. `EMPLOYEES_ADMIN_DETAIL` (`ACTION_EMPLOYEES_ADMIN_DETAIL`)
8. `EMPLOYEES_ADMIN_CREATE` (`ACTION_EMPLOYEES_ADMIN_CREATE`)
9. `EMPLOYEES_ADMIN_UPDATE` (`ACTION_EMPLOYEES_ADMIN_UPDATE`)
10. `EMPLOYEES_LEADER_LIST` (`ACTION_EMPLOYEES_LEADER_LIST`)
11. `EMPLOYEES_LEADER_DETAIL` (`ACTION_EMPLOYEES_LEADER_DETAIL`)
12. `EMPLOYEES_LEADER_CREATE` (`ACTION_EMPLOYEES_LEADER_CREATE`)
13. `EMPLOYEES_LEADER_UPDATE` (`ACTION_EMPLOYEES_LEADER_UPDATE`)
14. `EMPLOYEES_SELF_DETAIL` (`ACTION_EMPLOYEES_SELF_DETAIL`)
15. `EMPLOYEES_PHOTO_GET` (`ACTION_EMPLOYEES_PHOTO_GET`)
16. `ADMIN_CONFIGURATION` (`ACTION_ADMIN_CONFIGURATION`)
17. `ADMIN_CONFIGURATION_UPDATE` (`ACTION_ADMIN_CONFIGURATION_UPDATE`)

### 03 Jornada y cumplimiento — 31 acciones
1. `WORKDAY_SELF` (`ACTION_WORKDAY_SELF`)
2. `WORKDAY_OPEN` (`ACTION_WORKDAY_OPEN`)
3. `WORKDAY_CLOSE` (`ACTION_WORKDAY_CLOSE`)
4. `WORKDAY_PAUSE_SELF` (`ACTION_WORKDAY_PAUSE_SELF`)
5. `WORKDAY_PAUSE_START` (`ACTION_WORKDAY_PAUSE_START`)
6. `WORKDAY_PAUSE_RETURN` (`ACTION_WORKDAY_PAUSE_RETURN`)
7. `WORKDAY_PAUSE_DEFER` (`ACTION_WORKDAY_PAUSE_DEFER`)
8. `WORKDAY_PAUSE_BUSY` (`ACTION_WORKDAY_PAUSE_BUSY`)
9. `WORKDAY_TEAM_MONITOR` (`ACTION_WORKDAY_TEAM_MONITOR`)
10. `WORKDAY_INCIDENTS_LIST` (`ACTION_WORKDAY_INCIDENTS_LIST`)
11. `WORKDAY_INCIDENT_REVIEW` (`ACTION_WORKDAY_INCIDENT_REVIEW`)
12. `WORKDAY_DAY_OFF_SELF` (`ACTION_WORKDAY_DAY_OFF_SELF`)
13. `WORKDAY_DAY_OFF_TEAM` (`ACTION_WORKDAY_DAY_OFF_TEAM`)
14. `WORKDAY_DAY_OFF_ASSIGN_TEAM` (`ACTION_WORKDAY_DAY_OFF_ASSIGN_TEAM`)
15. `WORKDAY_DAY_OFF_REQUEST_CREATE_SELF` (`ACTION_WORKDAY_DAY_OFF_REQUEST_CREATE_SELF`)
16. `WORKDAY_DAY_OFF_REQUESTS_SELF` (`ACTION_WORKDAY_DAY_OFF_REQUESTS_SELF`)
17. `WORKDAY_DAY_OFF_REQUESTS_TEAM` (`ACTION_WORKDAY_DAY_OFF_REQUESTS_TEAM`)
18. `WORKDAY_DAY_OFF_REQUEST_REVIEW` (`ACTION_WORKDAY_DAY_OFF_REQUEST_REVIEW`)
19. `WORKDAY_DAY_OFF_AUTO_PLAN` (`ACTION_WORKDAY_DAY_OFF_AUTO_PLAN`)
20. `WORKDAY_DAY_OFF_AUTO_COMMIT` (`ACTION_WORKDAY_DAY_OFF_AUTO_COMMIT`)
21. `WORKDAY_DAY_OFF_SWAP_CREATE_SELF` (`ACTION_WORKDAY_DAY_OFF_SWAP_CREATE_SELF`)
22. `WORKDAY_DAY_OFF_SWAPS_SELF` (`ACTION_WORKDAY_DAY_OFF_SWAPS_SELF`)
23. `WORKDAY_DAY_OFF_SWAPS_TEAM` (`ACTION_WORKDAY_DAY_OFF_SWAPS_TEAM`)
24. `WORKDAY_DAY_OFF_SWAP_MATCH_TEAM` (`ACTION_WORKDAY_DAY_OFF_SWAP_MATCH_TEAM`)
25. `WORKDAY_DAY_OFF_SWAP_RESPOND_SELF` (`ACTION_WORKDAY_DAY_OFF_SWAP_RESPOND_SELF`)
26. `WORKDAY_DAY_OFF_SWAP_REVIEW` (`ACTION_WORKDAY_DAY_OFF_SWAP_REVIEW`)
27. `PAYROLL_ATTENDANCE_SELF` (`ACTION_PAYROLL_ATTENDANCE_SELF`)
28. `PAYROLL_ABSENCE_SUBMIT_SELF` (`ACTION_PAYROLL_ABSENCE_SUBMIT_SELF`)
29. `ADMIN_PAYROLL_ATTENDANCE_QUEUE` (`ACTION_ADMIN_PAYROLL_ATTENDANCE_QUEUE`)
30. `ADMIN_PAYROLL_ABSENCE_EVIDENCE_GET` (`ACTION_ADMIN_PAYROLL_ABSENCE_EVIDENCE_GET`)
31. `ADMIN_PAYROLL_ABSENCE_REVIEW` (`ACTION_ADMIN_PAYROLL_ABSENCE_REVIEW`)

### 04 Operación comercial — 21 acciones
1. `DASHBOARD_SELF` (`ACTION_DASHBOARD_SELF`)
2. `DASHBOARD_TEAM` (`ACTION_DASHBOARD_TEAM`)
3. `DASHBOARD_TEAM_ANALYSIS` (`ACTION_DASHBOARD_TEAM_ANALYSIS`)
4. `PRODUCTION_TEAM_INTERNAL` (`ACTION_PRODUCTION_TEAM_INTERNAL`)
5. `PRODUCTION_REGISTER` (`ACTION_PRODUCTION_REGISTER`)
6. `PRODUCTION_CORRECT` (`ACTION_PRODUCTION_CORRECT`)
7. `PRODUCTION_ANNUL` (`ACTION_PRODUCTION_ANNUL`)
8. `PRODUCTION_SELF` (`ACTION_PRODUCTION_SELF`)
9. `HISTORY_SELF` (`ACTION_HISTORY_SELF`)
10. `HISTORY_MONTH_SELF` (`ACTION_HISTORY_MONTH_SELF`)
11. `INCENTIVES_SELF` (`ACTION_INCENTIVES_SELF`)
12. `INCENTIVES_TEAM` (`ACTION_INCENTIVES_TEAM`)
13. `GOAL_PROGRESS_SELF` (`ACTION_GOAL_PROGRESS_SELF`)
14. `GOAL_SELECT_SELF` (`ACTION_GOAL_SELECT_SELF`)
15. `ADMIN_GOALS` (`ACTION_ADMIN_GOALS`)
16. `ADMIN_GOALS_UPDATE` (`ACTION_ADMIN_GOALS_UPDATE`)
17. `ADMIN_CALENDAR` (`ACTION_ADMIN_CALENDAR`)
18. `ADMIN_CALENDAR_UPSERT` (`ACTION_ADMIN_CALENDAR_UPSERT`)
19. `ADMIN_INCENTIVE_REVIEW` (`ACTION_ADMIN_INCENTIVE_REVIEW`)
20. `ADMIN_INCENTIVE_DECISION` (`ACTION_ADMIN_INCENTIVE_DECISION`)
21. `ADMIN_INCENTIVE_EXECUTE` (`ACTION_ADMIN_INCENTIVE_EXECUTE`)

### 05 Tareas y notificaciones — 16 acciones
1. `TASKS_SELF` (`ACTION_TASKS_SELF`)
2. `TASKS_START_SELF` (`ACTION_TASKS_START_SELF`)
3. `TASKS_COMPLETE_SELF` (`ACTION_TASKS_COMPLETE_SELF`)
4. `TASKS_ASSIGNED_BY_ME` (`ACTION_TASKS_ASSIGNED_BY_ME`)
5. `NOTIFICATIONS_SELF` (`ACTION_NOTIFICATIONS_SELF`)
6. `NOTIFICATIONS_MARK_READ` (`ACTION_NOTIFICATIONS_MARK_READ`)
7. `TASKS_ESCALATION_TARGETS` (`ACTION_TASKS_ESCALATION_TARGETS`)
8. `TASKS_ESCALATE_CASE` (`ACTION_TASKS_ESCALATE_CASE`)
9. `TASKS_ADMIN_CREATE` (`ACTION_TASKS_ADMIN_CREATE`)
10. `TASKS_ADMIN_LIST` (`ACTION_TASKS_ADMIN_LIST`)
11. `TASKS_ADMIN_TEMPLATE_LIST` (`ACTION_TASKS_ADMIN_TEMPLATE_LIST`)
12. `TASKS_ADMIN_TEMPLATE_CREATE` (`ACTION_TASKS_ADMIN_TEMPLATE_CREATE`)
13. `TASKS_ADMIN_TEMPLATE_UPDATE` (`ACTION_TASKS_ADMIN_TEMPLATE_UPDATE`)
14. `TASKS_ADMIN_TASK_DETAIL` (`ACTION_TASKS_ADMIN_TASK_DETAIL`)
15. `TASKS_ADMIN_VALIDATE` (`ACTION_TASKS_ADMIN_VALIDATE`)
16. `TASKS_ADMIN_CANCEL` (`ACTION_TASKS_ADMIN_CANCEL`)

### 06 Nómina y propósito — 20 acciones
1. `PAYROLL_SELF` (`ACTION_PAYROLL_SELF`)
2. `PAYROLL_PURPOSE_CONFIRM_SELF` (`ACTION_PAYROLL_PURPOSE_CONFIRM_SELF`)
3. `PAYROLL_RECEIPT_SELF` (`ACTION_PAYROLL_RECEIPT_SELF`)
4. `PAYROLL_LOANS_SELF` (`ACTION_PAYROLL_LOANS_SELF`)
5. `PAYROLL_WALLET_SELF` (`ACTION_PAYROLL_WALLET_SELF`)
6. `PAYROLL_PURPOSE_WITHDRAWAL_CREATE_SELF` (`ACTION_PAYROLL_PURPOSE_WITHDRAWAL_CREATE_SELF`)
7. `ADMIN_PAYROLL_PREVIEW` (`ACTION_ADMIN_PAYROLL_PREVIEW`)
8. `ADMIN_PAYROLL_PREPARE` (`ACTION_ADMIN_PAYROLL_PREPARE`)
9. `ADMIN_PAYROLL_EXECUTE` (`ACTION_ADMIN_PAYROLL_EXECUTE`)
10. `ADMIN_PAYROLL_DEDUCTION_TYPES` (`ACTION_ADMIN_PAYROLL_DEDUCTION_TYPES`)
11. `ADMIN_PAYROLL_DEDUCTION_CREATE` (`ACTION_ADMIN_PAYROLL_DEDUCTION_CREATE`)
12. `ADMIN_PAYROLL_LIST` (`ACTION_ADMIN_PAYROLL_LIST`)
13. `ADMIN_PAYROLL_DETAIL` (`ACTION_ADMIN_PAYROLL_DETAIL`)
14. `ADMIN_PURPOSE_WITHDRAWALS_LIST` (`ACTION_ADMIN_PURPOSE_WITHDRAWALS_LIST`)
15. `ADMIN_PURPOSE_WITHDRAWAL_REVIEW` (`ACTION_ADMIN_PURPOSE_WITHDRAWAL_REVIEW`)
16. `ADMIN_PURPOSE_WITHDRAWAL_CREDIT` (`ACTION_ADMIN_PURPOSE_WITHDRAWAL_CREDIT`)
17. `ADMIN_PAYROLL_RECEIPT` (`ACTION_ADMIN_PAYROLL_RECEIPT`)
18. `ADMIN_PAYROLL_LOANS_LIST` (`ACTION_ADMIN_PAYROLL_LOANS_LIST`)
19. `ADMIN_PAYROLL_LOAN_CREATE` (`ACTION_ADMIN_PAYROLL_LOAN_CREATE`)
20. `ADMIN_PAYROLL_LOAN_DETAIL` (`ACTION_ADMIN_PAYROLL_LOAN_DETAIL`)

### 11 Núcleo / transversal — 11 acciones
1. `PROFILE_SELF` (`ACTION_PROFILE_SELF`)
2. `PROFILE_UPDATE_SELF` (`ACTION_PROFILE_UPDATE_SELF`)
3. `PROFILE_PHOTO_GET` (`ACTION_PROFILE_PHOTO_GET`)
4. `PROFILE_PHOTO_UPLOAD` (`ACTION_PROFILE_PHOTO_UPLOAD`)
5. `PROFILE_PHOTO_DELETE` (`ACTION_PROFILE_PHOTO_DELETE`)
6. `LABOR_INCIDENT_CREATE_TEAM` (`ACTION_LABOR_INCIDENT_CREATE_TEAM`)
7. `LABOR_INCIDENTS_TEAM` (`ACTION_LABOR_INCIDENTS_TEAM`)
8. `LABOR_INCIDENT_DETAIL_TEAM` (`ACTION_LABOR_INCIDENT_DETAIL_TEAM`)
9. `LABOR_INCIDENT_ADD_NOTE` (`ACTION_LABOR_INCIDENT_ADD_NOTE`)
10. `LABOR_INCIDENT_CLOSE` (`ACTION_LABOR_INCIDENT_CLOSE`)
11. `LABOR_INCIDENT_ANNUL` (`ACTION_LABOR_INCIDENT_ANNUL`)

## 5. Registro integral de funciones nominales

**3968 declaraciones nominales**, cada una con `source`, `line`, `function`, `functional_group_provisional`, `status`, en `CYP_FUNCIONES_ORIGINALES_INVENTARIO.csv`. Este índice es parte obligatoria de la continuidad y no se debe copiar manualmente para evitar truncamiento.

## 6. Componentes de vista

**344 IDs HTML** indexados en `CYP_COMPONENTES_INDEX_IDS.csv` y **27,936 líneas CSS** en Styles. Se mapearán al componente cuando se implemente; ninguna pantalla se declara operativa por existir un ID.

## 7. Secuencia de construcción / criterios de aceptación

La secuencia se rige por las dependencias. Orden inicial:

1. Núcleo Desktop/contexto CYP y login, sesión, rol, permisos, navegación persistente y cuentas iniciales.
2. Organización, usuarios, empleados, perfiles, configuración, calendario base y roles.
3. Operación comercial: tableros por rol, producción, historial, metas, calendario e incentivos.
4. Jornada/cumplimiento, incidencias, días libres, Ticket 3.
5. Tareas, notificaciones, escalaciones, reportes y auditoría.
6. Nómina, préstamos, deducciones y Mi Propósito/desarrollo.
7. Inventario: catálogos→productos→stock→movimientos→series/lotes→reservas→transferencias→costos.
8. Compras/proveedores/recepciones/garantías/cuentas por pagar.
9. BP/inteligencia de negocio y sus dependencias comerciales.

**Cada unidad**: (a) funciones reales GS y llamadas; (b) Index, Styles y Script; (c) función GitHub/Supabase existente y SoR; (d) cambios mínimos; (e) Desktop visible y operativo; (f) ejecución y evidencia de errores/casos; (g) aceptación expresa del usuario; (h) registrar commit, migración, build/run, MPC y siguiente cursor. Si falla, reparar **dentro del componente**, no iniciar auditoría global.

## 8. Estatus real de continuidad

- Cuatro archivos originales: recibidos y verificados.
- Descomposición léxica de declaraciones/acciones/vistas: creada.
- Descomposición definitiva de dependencias y equivalencia API/UI: pendiente por componente, NO prerrequisito global.
- Modificación de código operable en este corte: ninguna.
- Primera unidad pendiente: Desktop/contexto CYP + login/sesión/permisos, sin ejecutarla antes de fijar documentación.
- En caso de contradicción: priorizar instrucción del usuario de migrar de extremo a extremo y no preservar el estado antiguo de R2 como bloqueo.

## 9. Activación de siguiente hilo

Leer activador canónico, este mapa, los tres inventarios y Plan Canónico Desktop. Conectar GitHub y Supabase, comprobar cursor de implementación y ejecutar primera unidad. No afirmar validación por memoria ni suponer Desktop en computadora del usuario accesible remotamente.
