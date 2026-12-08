# Estado, alcance y controles

## Alcance funcional publicado
Inventario, Compras, BP Code, CRM y Facturación. Se incluyen fuentes de referencia del ciclo de cotización/pedidos y dependencias mínimas de integración.

## Qué se puede ejecutar ya
- Prototipo `web/index.html` con datos ficticios.
- Código web nuevo que el programador desarrolle dentro de este repositorio.

## Qué no se ejecuta directamente
- Migraciones SQL de `reference/`, que corresponden a la implementación existente.
- Funciones Google Apps Script Legacy, no portables automáticamente.
- Interfaces TypeScript/CSS Desktop que dependen de un runtime distinto.
- Operaciones reales de fiscalidad, precios, pagos, acceso a clientes o producción.

## Restricciones
Repositorio público, no subir datos reales, claves ni configuraciones del sistema principal. No exponer el motor interno de precios a usuarios sin permiso. La presencia de código de referencia no implica que sea apropiado instalarlo o desplegarlo sin revisión.

## Evidencia
Fuentes referenciadas en el inventario y mapeo. Repositorio principal y servicios de producción no se modifican desde este repositorio. Certificación web extremo a extremo **pendiente**.
