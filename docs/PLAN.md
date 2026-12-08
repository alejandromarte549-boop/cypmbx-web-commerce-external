# Plan de desarrollo web

| Paso | Módulo | Primera entrega |
|---|---|---|
| 0 | Base web | Navegación, estados de carga/error, diseño responsive y pruebas |
| 1 | Inventario | Categorías, productos, búsqueda, existencias y movimientos |
| 2 | Compras | Proveedores, órdenes, estados y recepciones |
| 3 | BP Code (cliente) | Opciones de precio permitidas y solicitud de autorización; no calcular precios internamente |
| 4 | CRM | Prospectos, oportunidades, pipeline y actividades |
| 5 | Facturación | Cola de caja, consulta de facturas, validaciones visuales e impresión |
| 6 | Integración | Adaptador aprobado por el propietario, pruebas E2E y revisión |

**Flujos sugeridos para mocks:** producto creado → orden a proveedor → recepción → disponibilidad; oportunidad → precio permitido → pedido simulado → cola de caja → factura ficticia.

## Criterios de trabajo
- Una rama por unidad y pull request para revisión.
- Nunca confiar en controles visuales para imponer permisos: el servicio autorizado decide.
- Mantener operaciones sensibles como solicitudes abstractas, no como modificaciones directas de una base de datos.
- Facturación y movimientos de almacén son eventos distintos.
- Guardar referencias históricas de precios sin revelar cómo se calculan.
- Todos los escenarios deben funcionar primero con datos sintéticos.

## Estado
Plantilla inicial **no conectada**. No reemplaza especificaciones privadas ni asegura equivalencia con el sistema existente.
