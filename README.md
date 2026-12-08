# CYPMBX — Web Commerce External
Repositorio público de trabajo para el desarrollo web de **Facturación, CRM, Inventario, Compras/Proveedores y BP Code**.

## Inicio inmediato del desarrollador
1. Clonar `git clone https://github.com/alejandromarte549-boop/cypmbx-web-commerce-external.git`.
2. Abrir `web/index.html` para ver el prototipo navegable con datos ficticios.
3. Leer **`docs/HANDOFF_DEVELOPER.md`** antes de escribir código.
4. Revisar **`docs/canonical/`** para las reglas de negocio, contratos y procesos completos.
5. Leer el código existente de cada módulo en **`reference/`**, los escenarios de prueba en **`reference/tests/`** y el inventario de 3968 funciones Legacy en **`reference/legacy/`**.
6. Trabajar en una rama propia por módulo y abrir pull requests; no ejecutar SQL ni rutinas Legacy contra servicios reales.

## Organización
- `web/` — prototipo actual navegable, sin conexión productiva.
- `contracts/commerce.ts` — interfaz de ejemplo; no es contrato productivo definitivo.
- `docs/canonical/` — documentos de arquitectura, estados, reglas y BP Code procedentes de Drive.
- `docs/crm/` — plan de implementación CRM y criterios de aceptación.
- `reference/commerce/` — código SQL referencial de inventario, compras, BP, cotizaciones, órdenes, facturas, pagos y fulfillment.
- `reference/crm/` — SQL referencial de CRM y comunicaciones.
- `reference/extended/` — implementaciones y extensiones de los dominios.
- `reference/desktop-ui/` — componentes TypeScript/CSS existentes, para adaptar a web.
- `reference/tests/` — pruebas estructurales y verificaciones de la implementación.
- `reference/legacy/` — inventario de funciones, acciones e identificadores y 569 funciones de negocio extraídas del GS original.
- `docs/PLAN.md` — orden sugerido de implementación.

## Claves del diseño
- BP Code conserva perfiles/versiones, niveles P1–P10 y decisiones de autorización. No duplicar precios ni derivarlos en el navegador.
- CRM es dueño de oportunidades, no del maestro de clientes ni del inventario.
- Compras y existencias son responsabilidades separadas; una factura no equivale a un movimiento físico.
- Los snapshots históricos, transiciones válidas, permisos, idempotencia y auditoría forman parte de la lógica de negocio.
- **Conflicto documental pendiente:** las bandas de autorización de niveles BP difieren entre fuentes. Ver `docs/BP_POLICY_RECONCILIATION.md`. No codificar reglas contradictorias como constantes.
- El código Legacy y SQL son referencias originales: requieren adaptación e integración. Su presencia en este repositorio NO los vuelve ejecutables por sí solos.

## Seguridad
Repositorio **público**. No agregar credenciales, datos personales reales, archivos de configuración productiva, claves de servicios ni tokens. Tampoco otorgar acceso al repositorio principal mediante enlaces o claves. Para operar con sistemas reales hace falta un adaptador aprobado y cuentas de prueba separadas.

## Estado real
Contiene documentación canónica, extensas referencias de implementación y código Legacy pertinente. **No es un producto web terminado** y no incluye una conexión certificada a servicios productivos. Las fuentes compartidas permiten iniciar el desarrollo técnico con trazabilidad; las dependencias no entregadas y las decisiones pendientes deben registrarse como bloqueos, no inventarse.
