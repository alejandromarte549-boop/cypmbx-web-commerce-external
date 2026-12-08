# BP CODE — POLÍTICA Y DISCREPANCIA DOCUMENTAL

## Reglas que deben preservarse
- BP es un módulo propietario y su resultado debe consumirse mediante interfaces autorizadas.
- Perfiles BP01–BP15 y escalera de niveles P1–P10, conforme al documento maestro de integración.
- El precio seleccionado se registra con perfil, nivel y versión como referencia histórica inmutable.
- Una excepción necesita permiso, motivo, actor y auditoría.
- Un cambio de perfil o costo no reescribe transacciones ya emitidas.
- La interfaz de usuario no debe exponer márgenes y fórmulas restringidos a perfiles sin permiso.

## Inconsistencia entre fuentes consultadas
1. **DOCUMENTO MAESTRO — INTEGRACIÓN CRM, WHATSAPP, FACTURACIÓN Y OPERACIONES CYP COMERCIAL**: P1–P4 banda comercial; P5–P7 condiciones especiales; P8–P9 autorizaciones superiores; P10 Gerencia.
2. **09_FASE_2C — diseño Commerce, checkpoint BP/Pricing del 18 de octubre de 2026**: P1–P5 sin autorización adicional; P6–P8 Líder; P9–P10 Gerencia.

Ambos documentos se encuentran en `docs/canonical`. La divergencia **no autoriza elegir unilateralmente una versión**. Resolver contra la política efectiva y por decisión del propietario; registrar versión aprobada antes de las pruebas integradas. Los permisos pueden depender del contexto y modalidad; no deben codificarse como lista fija en el cliente.

## Ruta de referencia
- `reference/commerce/*034*bp*.sql`, `*035*bp*.sql`, `*036*bp*.sql`
- `reference/extended/*207*bp*.sql`, `*210*bp*.sql`
- `reference/desktop-ui/bp-governance.ts`
- `reference/desktop-ui/bp-intelligence.ts`
- `reference/legacy/code/GS_BUSINESS_FUNCTIONS_PART_*.gs`

**Estado**: pendiente de reconciliación de política; el usuario puede aprobarla antes de activar operaciones reales.
