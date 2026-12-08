# ENTREGA TÉCNICA — GUÍA DE DESARROLLO

## Objetivo
Implementar una aplicación web separada para **Facturación, CRM, Inventario, Compras/Proveedores y BP Code**, adaptando el comportamiento existente de CYPMBX.

## Fuentes por prioridad
1. Documentos de diseño y contratos de `docs/canonical`.
2. Código implementado y pruebas presentes en `reference/commerce`, `reference/crm`, `reference/extended` y `reference/tests`.
3. Vistas existentes en `reference/desktop-ui`.
4. Fuente funcional Legacy e índices en `reference/legacy`.

Si el documento y el código difieren, registrar la discrepancia; **no resolverla por suposición**. La autorización de precios BP presenta una contradicción documentada.

## Inventario de dominios
### Inventario
Categorías, unidades, productos, almacenes, costos, lotes/seriales, movimientos, saldos, reservas, transferencias y conteos. Revisar las implementaciones 025–029 y 195–199. Los movimientos publicados no se editan: se revierten con movimientos inversos. Exponer catálogo y disponibilidad solo bajo contratos autorizados.

### Compras
Proveedores, productos por proveedor, cotizaciones de abastecimiento, políticas de aprobación, órdenes, recepciones, incidencias, garantías y reposición. Revisar 030–033, 201 y 206. Recepción y stock deben mantener consistencia transaccional. No confundir órdenes de compra a proveedores con pedidos comerciales de clientes.

### BP Code / Pricing
Perfiles y versiones BP, asignaciones por producto, niveles de precio, autorizaciones, simulaciones, inteligencia de compras y snapshots. Revisar 034–036, 207, 210 y las funciones GS seleccionadas. La interfaz web consulta servicios autorizados; las funciones de cálculo no deben duplicarse en el navegador.

### CRM
Fuentes, etiquetas, razones de pérdida, versiones de pipeline, prospectos, oportunidades, intereses, asignaciones, actividades, SLA, campañas, atribución, recuperación y comunicaciones. Revisar 166–171, 176–183 y las especificaciones `docs/crm`. No crear otra fuente maestra de clientes.

### Facturación
Cotizaciones/órdenes como dependencias, fiscalidad, facturas, líneas, enlaces serializados, cobros, aplicaciones, rechazos y reversiones. Revisar 040–051, 055–060, 104 y 176. Una factura no debe modificar directamente existencias.

## Flujo de construcción
1. Crear componentes responsive para lectura/filtrado usando mocks.
2. Definir adaptadores separados para comandos y consultas de cada dominio.
3. Incorporar permisos y validación de estados en el contrato del servidor (nunca solo en el frontend).
4. Registrar versiones y referencias históricas de operaciones.
5. Probar errores, reintentos, concurrencia e idempotencia.
6. Preparar pruebas de integración con servicios expresamente autorizados.
7. Abrir pull request por funcionalidad con evidencia de aceptación.

## Restricciones operativas
- Los scripts SQL incluidos son **referencia**, no instrucciones para ejecutarlos en un ambiente de terceros.
- Las funciones GS originales pueden llamar utilidades o servicios no incluidos en el alcance; no están listas para ejecutar.
- No hay credenciales, datos reales ni adaptador productivo en este repositorio.
- Las capacidades documentadas no se consideran implementadas en web hasta que se prueben visual y funcionalmente.

## Definición de terminado
Código web implementado, tipos estables, pruebas unitarias, integración validada con un entorno autorizado, permisos comprobados, errores y estados manejados, trazabilidad histórica conservada, PR revisada y aprobación del propietario.
