# CYPMBX Web Commerce — módulo web externo

Repositorio público de desarrollo con **demostración local y contratos ilustrativos**, no una integración productiva.

## Alcance
- Facturación: interfaz de caja y consulta de documentos.
- CRM: prospectos, oportunidades y seguimiento.
- Inventario: catálogo y existencias.
- Compras: proveedores y órdenes.
- BP Code: integración **consumidora** de precios autorizados mediante interfaz abstracta, sin motor ni fórmulas.

## Ejecutar
Abrir `web/index.html` en el navegador. Todo el contenido y todas las operaciones usan información ficticia. No requieren credenciales.

## Para desarrollar
1. Consultar `docs/PLAN.md`.
2. Trabajar en ramas separadas, una por módulo.
3. Implementar interfaces con los tipos de `contracts/commerce.ts`.
4. Mantener el modo de datos ficticios hasta que se autorice un adaptador de aplicación independiente.
5. Crear pull requests acompañadas de pruebas y capturas.

## Límites de seguridad
**Este repositorio es público.** Nunca agregar contraseñas, tokens, datos reales, URLs internas, documentación reservada, fórmulas de BP Code ni código de módulos ajenos. No vincular directamente infraestructura de producción. Los contratos expuestos son ejemplos de interfaz y **no certifican endpoints reales**.

No es un fork, clon ni copia del repositorio principal. No concede acceso a otros repositorios, servicios ni dominios.
