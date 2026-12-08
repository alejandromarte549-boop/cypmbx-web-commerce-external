# DOCUMENTO MAESTRO — INTEGRACION CRM, WHATSAPP, FACTURACION Y OPERACIONES CYP COMERCIAL

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿CONFIDENCIAL — CYP COMERCIAL
DOCUMENTO MAESTRO — INTEGRACIÓN CRM, WHATSAPP, FACTURACIÓN Y OPERACIONES
Especificación funcional y técnica para desarrollo


PROPÓSITO DEL DOCUMENTO


Este documento define la arquitectura completa que debe utilizarse como base para diseñar, modelar y posteriormente programar el módulo CRM integrado de CYP Comercial. No se busca construir un CRM genérico ni una simple bandeja de WhatsApp. Se busca construir el sistema nervioso comercial de la empresa: una plataforma donde el dato nazca desde el primer contacto del cliente y continúe, sin volver a ser digitado innecesariamente, durante todo su recorrido por conversación, oportunidad, cotización, orden de compra, Caja, facturación, pago, almacén, despacho, MBX Express, entrega, conciliación, postventa y futuras compras.


El sistema debe construirse bajo cuatro principios no negociables:


1. Una sola fuente de verdad para clientes, productos, inventario, precios, cotizaciones, órdenes, facturas, pagos y estados.
2. Trazabilidad completa: debe ser posible saber quién hizo qué, cuándo, sobre qué cliente y sobre qué operación.
3. Separación correcta de entidades y estados: cliente, oportunidad, cotización, orden, factura, pago y entrega son conceptos relacionados, pero no son el mismo registro ni deben compartir un único status genérico.
4. Configuración antes que hardcode: todo parámetro que razonablemente pueda cambiar —vendedores, etapas, tiempos, motivos, permisos, flujos, reglas de asignación, etiquetas, horarios— debe administrarse desde configuración cuando sea viable.


Antes de programar interfaces definitivas, el desarrollador deberá convertir esta especificación en arquitectura técnica, modelo entidad-relación, máquinas de estado, matriz de permisos, eventos, APIs e integración entre módulos. No se debe comenzar a construir dependencias críticas sobre supuestos no confirmados.


============================================================
SECCIÓN 1 — ARQUITECTURA GENERAL DEL RECORRIDO DEL CLIENTE
============================================================


Flujo maestro esperado:


Publicidad / tráfico / cliente recurrente
→ Número central de WhatsApp
→ WhatsApp Business API
→ Motor de chatbot interno
→ Creación o identificación del contacto
→ Enriquecimiento progresivo del expediente
→ Creación o identificación de oportunidad
→ Asignación automática de vendedor
→ Gestión humana desde CRM
→ Productos / inventario / BP CODE
→ Cálculo de transporte
→ Cotización
→ Seguimiento / negociación
→ Cotización aceptada
→ Orden de compra
→ Cola de Caja
→ Validación y facturación
→ Estado de pago
→ Preparación en almacén
→ Asignación a ruta MBX
→ Despacho
→ Entrega
→ Cuadre / conciliación
→ Cierre
→ Postventa / necesidades futuras / recuperación.


El mismo dato debe viajar durante todo ese recorrido. Si el nombre, teléfono, dirección, producto, precio, transporte o condición de pago ya fue recopilado anteriormente, el siguiente módulo debe reutilizarlo y no pedir volver a escribirlo salvo corrección autorizada.


============================================================
SECCIÓN 2 — WHATSAPP CENTRAL Y API
============================================================


2.1. Punto de entrada


CYP Comercial operará con un número central de WhatsApp conectado mediante la API oficial correspondiente. Todas las conversaciones comerciales que entren por ese número deben llegar al sistema.


El sistema debe permitir:
- recibir mensajes;
- responder mensajes;
- asociar cada mensaje a un contacto;
- visualizar conversación histórica;
- distinguir mensajes del cliente, bot, vendedor y líder;
- conservar fecha, hora, dirección del mensaje y usuario/agente responsable;
- manejar texto y, cuando la API lo permita, multimedia, documentos, ubicaciones y demás tipos compatibles;
- identificar conversaciones activas, pendientes y cerradas;
- registrar los identificadores externos necesarios para mantener sincronía con WhatsApp.


2.2. Registro desde el primer mensaje


El contacto debe existir desde el primer mensaje. No se debe esperar a que termine el chatbot.


Flujo:
- llega mensaje;
- normalizar número de teléfono;
- buscar contacto existente;
- si existe, abrir expediente existente;
- si no existe, crear nuevo contacto;
- crear sesión de conversación;
- registrar fuente, campaña y referencia publicitaria cuando esos datos estén disponibles;
- continuar enriqueciendo el contacto según avance la conversación.


2.3. Deduplificación


El número de teléfono será el identificador operativo principal. Debe existir normalización de formato para impedir que el mismo número sea creado varias veces por diferencias de prefijo, espacios o caracteres.


También debe contemplarse posteriormente deduplicación o fusión por:
- teléfono principal;
- teléfono secundario;
- cédula;
- otros identificadores autorizados.


La fusión de duplicados debe requerir permisos administrativos y preservar todo el historial.


2.4. Historial permanente


El cliente podrá irse y regresar días, semanas o meses después. Al volver a escribir desde el mismo número, el sistema debe recuperar inmediatamente:
- quién es;
- vendedor responsable actual o último vendedor;
- oportunidades activas y anteriores;
- productos consultados;
- cotizaciones;
- cálculo de transporte;
- órdenes;
- facturas;
- compras anteriores;
- tareas y seguimientos;
- mensajes y notas relevantes.


============================================================
SECCIÓN 3 — CONSTRUCTOR INTERNO DE CHATBOTS
============================================================


3.1. Objetivo


CYP Comercial necesita un constructor interno de flujos conversacionales de WhatsApp. No es un producto SaaS para terceros. Será una herramienta propia integrada al CRM para crear, probar, publicar y modificar flujos sin tener que solicitar cambios de código para cada conversación.


3.2. Estados del flujo


Cada flujo debe tener al menos:
- borrador;
- publicado/activo;
- inactivo;
- versión;
- fecha de creación;
- fecha de publicación;
- usuario creador/modificador.


Modificar un flujo no puede destruir el histórico de sesiones que recorrieron una versión anterior.


3.3. Nodos mínimos


El constructor debe contemplar nodos equivalentes a:


MENSAJE: envía texto o contenido permitido.


BOTONES / OPCIONES: presenta alternativas y registra selección.


CAPTURA DE CAMPO: solicita y guarda información como nombre, provincia, producto, presupuesto, dirección, fecha, etc.


CONDICIÓN: bifurca el flujo según respuesta, estado, etiqueta, dato del cliente o dato del sistema.


ASIGNACIÓN DE CAMPO: escribe un valor en el expediente.


ETIQUETA: agrega o elimina clasificación.


CONSULTA DE PRODUCTO: obtiene información del catálogo/inventario.


ACCIÓN INTERNA: ejecuta una operación controlada dentro del sistema.


WEBHOOK / INTEGRACIÓN: permite futuras integraciones internas o externas autorizadas.


ESPERA: pausa controlada cuando sea compatible con reglas de mensajería y operación.


TRANSFERENCIA A HUMANO: detiene la automatización y entrega conversación al vendedor/líder.


FIN DE FLUJO: finaliza la sesión del bot.


3.4. Enriquecimiento progresivo


El bot puede recopilar, según el flujo:
- nombre;
- apellido;
- tipo de cliente;
- categoría;
- producto;
- presupuesto;
- forma de pago;
- financiamiento;
- intención de compra;
- fecha estimada;
- provincia;
- sector;
- dirección;
- ubicación;
- entrega/retiro;
- observaciones.


No todos estos campos serán obligatorios desde el inicio. El expediente debe poder existir incompleto y enriquecerse progresivamente.


3.5. Analítica de chatbot


Debe conservarse:
- flujo recorrido;
- versión;
- nodos recorridos;
- respuestas;
- fecha/hora por evento;
- punto de abandono;
- transferencia a humano;
- resultado posterior de la oportunidad.


Esto debe permitir calcular entradas, finalizaciones, abandonos, nodos con mayor abandono, transferencias y conversión posterior.


3.6. Handoff Bot → Humano


Debe existir control explícito de quién tiene la conversación.


Estados conceptuales posibles:
- BOT;
- HUMANO;
- LÍDER;
- ESPERA.


Cuando una conversación pasa a humano, el bot no debe continuar enviando respuestas incompatibles hasta que el flujo permita reactivación.


============================================================
SECCIÓN 4 — ATRIBUCIÓN DE MARKETING
============================================================


El CRM debe registrar de dónde provino cada oportunidad cuando la información esté disponible.


Campos deseados:
- fuente;
- plataforma;
- campaña;
- conjunto/anuncio cuando aplique;
- producto anunciado;
- referencia externa;
- fecha/hora de entrada.


Fuentes iniciales:
- Meta Ads;
- Instagram;
- Facebook;
- Google;
- Google Business;
- referido;
- WhatsApp directo;
- QR;
- web;
- visita a tienda;
- cliente recurrente;
- otro.


Si WhatsApp/Meta provee metadata de referral, debe conservarse. Si no existe metadata suficiente, el bot o vendedor podrá completar la fuente manualmente.


El objetivo es responder posteriormente:
- cuántos clientes produjo cada campaña;
- cuántas cotizaciones produjo;
- cuántas órdenes;
- cuántas ventas;
- qué productos consultaron;
- conversión por fuente/campaña.


============================================================
SECCIÓN 5 — MODELO DE CLIENTE Y OPORTUNIDAD
============================================================


5.1. Contacto / Cliente


Una persona existe una sola vez dentro de la base.


Campos principales:
- contact_id;
- nombre;
- apellido;
- nombre completo;
- teléfono principal;
- teléfonos secundarios;
- cédula cuando exista;
- correo cuando exista;
- provincia;
- sector;
- dirección;
- ubicación;
- fecha de creación;
- fuente inicial;
- condición del cliente;
- última interacción;
- propietario principal si se utiliza.


Condición de relación posible:
- Prospecto: nunca ha comprado;
- Cliente: realizó al menos una compra;
- Recurrente: realiza nuevas compras posteriores.


El cambio de Prospecto a Cliente debe provenir de una operación cerrada, no de una edición arbitraria del vendedor.


5.2. Oportunidad


Una oportunidad representa una necesidad comercial específica. El mismo cliente puede tener múltiples oportunidades simultáneas o históricas.


Campos principales:
- opportunity_id;
- contact_id;
- responsable;
- categoría;
- producto principal;
- otros productos de interés;
- presupuesto;
- forma de pago;
- intención de compra;
- prioridad;
- etapa;
- fuente/campaña atribuida;
- fecha de creación;
- última actividad;
- próxima acción;
- resultado;
- motivo de pérdida;
- notas.


5.3. Regla fundamental


Nunca duplicar un cliente porque vuelva con otra necesidad. Se crea una nueva oportunidad vinculada al mismo contacto.


============================================================
SECCIÓN 6 — ASIGNACIÓN DE VENDEDORES Y CONTROL DEL LÍDER
============================================================


6.1. Round Robin


Las nuevas oportunidades que requieran atención humana deberán asignarse equitativamente mediante Round Robin entre vendedores disponibles.


Ejemplo:
Cliente 1 → Vendedor 1
Cliente 2 → Vendedor 2
Cliente 3 → Vendedor 3
Cliente 4 → Vendedor 1.


El motor debe recordar el último vendedor utilizado.


6.2. Disponibilidad


Cada vendedor debe poder tener estado operativo configurable:
- activo;
- inactivo;
- fuera de turno;
- descanso;
- vacaciones;
- suspendido de asignación.


Los no disponibles se excluyen del Round Robin.


6.3. Propiedad y permisos


El vendedor gestiona las oportunidades que le fueron asignadas. No debe responder arbitrariamente conversaciones asignadas a otro vendedor salvo permiso o reasignación.


Líder Operativo y Gerencia deben poder:
- visualizar todo;
- intervenir;
- reasignar;
- asumir temporalmente conversación;
- devolver oportunidad;
- revisar cumplimiento;
- consultar rendimiento.


6.4. Reasignación


Debe conservar:
- vendedor anterior;
- vendedor nuevo;
- usuario que hizo el cambio;
- fecha/hora;
- motivo.


6.5. Control en tiempo real


El Líder Operativo debe poder ver:
- clientes llegados hoy;
- asignados;
- sin asignar;
- atendidos;
- sin atender;
- volumen por vendedor;
- conversaciones activas;
- seguimientos de hoy;
- seguimientos vencidos;
- oportunidades calientes;
- cotizaciones pendientes;
- clientes estancados.


============================================================
SECCIÓN 7 — BANDEJA DE VENDEDOR Y FICHA 360°
============================================================


La pantalla principal debe responder: “¿A quién debo atender ahora?”


Bandejas sugeridas:
- Nuevos;
- Prioridad alta;
- Conversaciones activas;
- Seguimientos de hoy;
- Seguimientos vencidos;
- Esperando cliente;
- Cotizados;
- En negociación;
- Órdenes recientes;
- Ventas recientes.


La ficha 360° del cliente debe mostrar:


ENCABEZADO
- nombre;
- teléfono;
- vendedor;
- etapa actual;
- prioridad;
- última interacción;
- próxima acción.


DATOS DEL CLIENTE
- identificación y ubicación.


CONVERSACIÓN
- historial de WhatsApp y participantes.


OPORTUNIDADES
- activa e históricas.


PRODUCTOS
- consultados y seleccionados.


COTIZACIONES
- activas e históricas.


TRANSPORTE
- cálculos realizados.


ÓRDENES
- activas e históricas.


FACTURAS Y PAGOS
- estado e historial.


ENTREGAS
- ruta, despacho, entrega e incidencias.


ACTIVIDADES
- llamadas, citas, seguimientos, notas.


COMPRAS ANTERIORES
- historial comercial.


NECESIDADES FUTURAS
- productos previstos para 3, 6, 12 meses u otra fecha.


============================================================
SECCIÓN 8 — PIPELINE COMERCIAL
============================================================


Las etapas comerciales iniciales serán:


01 NUEVO: oportunidad recién creada.
02 NECESIDAD IDENTIFICADA: sabemos qué busca.
03 OPCIONES PRESENTADAS: se mostraron alternativas.
04 PRODUCTO SELECCIONADO: existe artículo específico.
05 COTIZADO / NEGOCIACIÓN: recibió precio/condiciones.
06 INTENCIÓN DE COMPRA: indicó horizonte de compra.
07 COORDINACIÓN: pago, transporte, fecha, datos u otras condiciones.
08 LISTO PARA ORDEN: aceptó condiciones y puede convertirse.
09 VENTA CERRADA: proceso comercial convertido correctamente.
10 SEGUIMIENTO: existe oportunidad futura con próxima acción.
11 PERDIDA: no se concretó.
12 REACTIVADA: oportunidad anterior vuelve a abrirse.


Las etapas deben ser configurables desde administración, pero el sistema debe mantener historial de cambios.


Campos obligatorios por etapa:
- Producto seleccionado exige producto.
- Cotizado exige cotización/precio.
- Seguimiento exige fecha y próxima acción.
- Perdida exige motivo.
- Venta cerrada exige vínculo con la operación correspondiente.


Intención de compra inicial:
- Hoy;
- Mañana;
- Esta semana;
- Quincena;
- Próximo mes;
- Fecha específica;
- Sin fecha definida.


Prioridad:
- Alta;
- Media;
- Baja.


============================================================
SECCIÓN 9 — ACTIVIDADES, CITAS Y SEGUIMIENTO
============================================================


Tipos iniciales de actividad:
- WhatsApp;
- llamada;
- cita;
- cotización;
- seguimiento;
- visita a tienda;
- negociación;
- nota;
- incidencia;
- venta;
- postventa;
- recuperación.


Cada actividad debe conservar:
- cliente;
- oportunidad;
- responsable;
- fecha/hora;
- resultado;
- comentario;
- próxima acción cuando corresponda.


Tareas/agenda:
- pendiente;
- completada;
- vencida;
- reprogramada;
- cancelada.


Regla no negociable:
“No contactar después” sin fecha. Todo seguimiento debe tener responsable y fecha.


Alertas configurables:
- cliente nuevo sin atender;
- seguimiento próximo;
- seguimiento vencido;
- oportunidad sin próxima acción;
- oportunidad demasiado tiempo en una etapa;
- cliente de prioridad alta sin gestión;
- cotización sin seguimiento.


Motivos iniciales de pérdida:
- Compró en otro lugar;
- Precio;
- Presupuesto insuficiente;
- Financiamiento;
- No respondió;
- Producto agotado;
- Producto no disponible;
- Fecha futura;
- Fuera de cobertura;
- Ya no está interesado;
- Información incorrecta;
- Otro.


“Otro” exige explicación.




============================================================
SECCIÓN 10 — CATÁLOGO, INVENTARIO Y PRODUCTOS
============================================================


El CRM no debe duplicar el inventario ni crear una segunda verdad de productos. Debe consumir el módulo actual de catálogo/inventario mediante ID.


Al buscar o seleccionar un producto, el vendedor debe poder consultar, según permisos:
- Product ID / SKU;
- nombre;
- categoría;
- marca/modelo;
- descripción;
- características;
- fotografías;
- videos cuando existan;
- garantía;
- stock total;
- stock disponible;
- stock reservado;
- ubicación cuando corresponda;
- estado de disponibilidad;
- precios autorizados provenientes de BP CODE.


Estados de disponibilidad recomendados:
- Disponible;
- Bajo stock;
- Reservado;
- Agotado;
- No disponible;
- Incidencia/Revisión.


El vendedor no debe poder presentar como disponible un producto que el sistema marque agotado o no disponible, salvo flujo especial autorizado.


Debe diferenciarse inventario físico de exhibición y almacén, aunque ambos puedan ser vendibles. El sistema debe saber dónde está físicamente la unidad o cantidad.


Productos reservados deben reducir el stock vendible para impedir doble venta.


============================================================
SECCIÓN 11 — INTEGRACIÓN CON BP CODE Y PRECIOS
============================================================


BP CODE es un módulo propietario separado. El CRM no debe duplicar su motor interno; debe consumir sus resultados y respetar sus permisos.


Cada producto posee un BP activo/versionado y una escalera de niveles de precio P1–P10. El CRM deberá solicitar al módulo BP CODE los niveles actualmente autorizados para ese producto, usuario y modalidad comercial.


Reglas de consumo relevantes para CRM/facturación:


1. El vendedor no crea precios arbitrarios. Selecciona uno de los P autorizados.
2. El precio seleccionado debe quedar guardado como snapshot en cotización y posteriormente en orden/factura.
3. Una modificación futura del costo, BP o configuración no puede alterar cotizaciones, órdenes ni facturas históricas.
4. Si existe una excepción de precio, debe requerir el permiso correspondiente y quedar auditada con cliente, producto, precio, P de referencia, motivo, autorizador, fecha y hora.
5. P1–P4 forman la banda comercial normal del vendedor según modalidad autorizada.
6. P5–P7 se utilizan principalmente en combos/condiciones autorizadas.
7. P8–P9 requieren autorización del Líder Operativo o Gerencia, salvo que un rol específico sea configurado con ese permiso.
8. P10 requiere autorización de Gerencia salvo cambio administrativo explícito.
9. Los permisos de niveles no deben quedar hardcodeados; deben poder configurarse por rol.
10. El vendedor no debe visualizar costos, fórmulas internas ni márgenes restringidos.


BP CODE actualmente posee perfiles configurables BP01–BP15. La apertura y cierre de esos perfiles no son valores permanentes: Gerencia puede versionarlos dentro del módulo BP. CRM solamente debe consumir la versión activa y conservar la versión utilizada en cada operación histórica.


Cuando BP CODE detecte una nueva versión de precio, CRM utilizará los nuevos precios únicamente para nuevas operaciones. Las cotizaciones ya emitidas conservan su snapshot.


============================================================
SECCIÓN 12 — ITBIS Y CONDICIÓN FISCAL
============================================================


El sistema NO debe asumir que todos los precios P1–P10 llevan ITBIS automáticamente.


Debe existir una condición fiscal controlada:
- ITBIS aplica: Sí/No;
- tasa configurada;
- usuario autorizado que define/modifica cuando corresponda.


Gerencia y el Líder Operativo, según permisos configurados, podrán determinar si una operación/producto lleva ITBIS. El vendedor no decide arbitrariamente la condición fiscal.


Funcionamiento:


Precio BP seleccionado
→ condición ITBIS
→ si NO aplica, precio final = precio BP;
→ si SÍ aplica, sistema calcula automáticamente el impuesto sobre el precio/base correspondiente según la regla fiscal configurada;
→ mostrar monto de ITBIS y total final.


El vendedor no calcula manualmente el impuesto.


Toda cotización/factura que lleve ITBIS debe conservar snapshot de:
- precio BP original;
- condición ITBIS;
- tasa utilizada;
- monto de ITBIS;
- precio/total final.


La tasa debe ser parametrizable para no depender de cambios de código.


============================================================
SECCIÓN 13 — CÁLCULO DE TRANSPORTE / MBX
============================================================


En la ficha de la oportunidad y en la cotización debe existir una acción visible:


CALCULAR TRANSPORTE


El CRM debe integrarse con el módulo/calculadora de MBX Express. Debe poder utilizar los datos disponibles:
- provincia;
- municipio/sector;
- dirección;
- ubicación geográfica;
- distancia;
- tiempo estimado;
- características de la entrega;
- tipo/volumen de mercancía cuando sea necesario;
- reglas internas de costo del módulo MBX.


Resultado mínimo:
- costo de transporte;
- método/regla utilizada;
- fecha/hora del cálculo;
- usuario;
- ubicación usada.


La cotización debe guardar el costo exacto de transporte ofrecido. Si la tarifa cambia posteriormente, la cotización histórica no cambia.


Debe ser posible recalcular transporte creando una nueva versión/actualización de la cotización antes de su aceptación, conservando historial si ya fue enviada.


============================================================
SECCIÓN 14 — COTIZACIONES
============================================================


14.1. Creación


Desde el cliente/oportunidad debe existir el botón CREAR COTIZACIÓN.


El vendedor selecciona uno o varios productos del inventario real. No debe escribir libremente productos que existan en catálogo salvo flujo especial controlado.


La cotización debe soportar:
- múltiples productos;
- cantidades;
- P/nivel autorizado por cada producto;
- precio unitario;
- subtotales;
- ITBIS cuando corresponda;
- transporte;
- descuentos/excepciones autorizadas;
- total;
- notas y condiciones.


14.2. Datos principales


- quotation_id / número visible;
- contact_id;
- opportunity_id;
- vendedor;
- nombre;
- teléfono;
- dirección/provincia/sector cuando corresponda;
- fecha;
- vigencia;
- estado;
- transporte;
- impuestos;
- total;
- observaciones.


14.3. Ítems


Cada item debe guardar snapshot de:
- product_id;
- descripción/nombre del momento;
- cantidad;
- BP/version cuando corresponda;
- nivel P;
- precio unitario;
- impuesto aplicado;
- subtotal;
- autorizaciones especiales.


14.4. Estados de cotización


- Borrador;
- Generada;
- Enviada;
- Aceptada;
- Rechazada;
- Vencida;
- Convertida en Orden.


No se debe borrar una cotización enviada/rechazada/vencida; queda histórica.


14.5. Conversión


Una cotización aceptada puede convertirse en orden de compra sin volver a introducir los datos. Debe heredar cliente, productos, precios, impuestos, transporte, modalidad, dirección y condiciones.


============================================================
SECCIÓN 15 — RESERVAS Y ABONOS
============================================================


Política operacional actual:
- un producto se considera reservado cuando existe un depósito mínimo del 10% del valor definido para la operación, salvo que Gerencia modifique esa política;
- la regla debe ser parametrizable.


Cuando se registra reserva, guardar:
- cliente;
- oportunidad;
- producto/unidad o cantidad;
- monto abonado;
- porcentaje;
- fecha;
- vendedor;
- Caja/usuario que validó;
- saldo;
- fecha de vencimiento si existe;
- estado.


Inventario debe pasar de disponible a reservado para impedir doble venta.


Estados de reserva posibles:
- Activa;
- Completada;
- Vencida;
- Cancelada;
- Convertida en venta.


El tratamiento financiero de depósitos/cancelaciones deberá respetar las políticas que Gerencia configure; no eliminar registros históricos.


============================================================
SECCIÓN 16 — ORDEN DE COMPRA DEL CLIENTE
============================================================


16.1. Concepto


La Orden de Compra es el documento que confirma que el proceso comercial está listo para pasar a Caja/operaciones. No es una factura.


El vendedor puede generar la orden desde una cotización aceptada. El vendedor NO factura.


16.2. Datos heredados


La orden debe heredar automáticamente:
- cliente;
- opportunity_id;
- quotation_id;
- vendedor;
- productos;
- cantidades;
- precios;
- BP/P utilizado;
- ITBIS;
- transporte;
- total;
- modalidad de pago;
- entrega/retiro;
- dirección;
- teléfono;
- contacto alternativo cuando exista;
- observaciones.


16.3. Información adicional


Debe permitir completar antes de enviar a Caja:
- fecha deseada;
- horario/ventana;
- forma de pago;
- monto pagado/abonado cuando corresponda;
- modalidad de entrega;
- instrucciones especiales.


16.4. Estados de orden comercial/operativa


La orden debe tener su propia máquina de estados. Como mínimo:
- Borrador;
- Pendiente de validación/Caja;
- Aprobada para facturar;
- Facturada;
- Cancelada;
- En proceso operativo;
- Completada.


Los estados operativos más detallados se manejan en la entidad de fulfillment/entrega, no mezclados con el estado comercial de la oportunidad.


============================================================
SECCIÓN 17 — PRINCIPIO Y FLUJO DE FACTURACIÓN
============================================================


Regla central:


EL VENDEDOR NO FACTURA.


El vendedor:
- atiende;
- identifica necesidad;
- presenta opciones;
- negocia dentro de precios autorizados;
- calcula transporte;
- cotiza;
- da seguimiento;
- confirma;
- crea Orden de Compra.


Caja:
- recibe la orden;
- valida información;
- valida condición de pago;
- cobra o confirma pago según corresponda;
- genera factura;
- libera el proceso a operaciones.


Esta separación existe para evitar facturas duplicadas, anulaciones innecesarias, cambios de precios no autorizados, inconsistencias de inventario y pérdida de control financiero.


Flujo:


Cotización aceptada
→ Orden de Compra
→ Cola de Caja “Pendiente de Facturar”
→ Validación de Caja
→ Validación/cobro según modalidad
→ Factura
→ Inventario/Almacén
→ Entrega.


============================================================
SECCIÓN 18 — VALIDACIONES DE CAJA
============================================================


Antes de facturar, Caja debe validar como mínimo:
- identidad/datos del cliente;
- teléfono;
- orden correcta;
- productos;
- SKU/modelo;
- cantidades;
- disponibilidad/stock;
- precio seleccionado;
- nivel BP/P;
- autorización cuando exista precio sensible o excepción;
- condición ITBIS;
- transporte;
- total;
- forma de pago;
- abono/reserva;
- saldo;
- modalidad de entrega/retiro;
- vendedor responsable.


Si encuentra discrepancia, debe existir acción:


DEVOLVER A VENDEDOR/LÍDER


con motivo obligatorio.


Caja no debe modificar silenciosamente la negociación para “hacerla cuadrar”.


============================================================
SECCIÓN 19 — FACTURA
============================================================


La factura debe estar vinculada obligatoriamente a la orden que la originó, excepto operaciones especiales autorizadas.


Datos mínimos:
- invoice_id / número fiscal/comercial correspondiente;
- purchase_order_id;
- contact_id;
- vendedor;
- Caja/usuario emisor;
- fecha/hora;
- productos;
- cantidades;
- precio snapshot;
- descuentos autorizados;
- impuestos;
- transporte si forma parte de la facturación;
- total;
- forma de pago;
- estado de pago;
- modalidad de entrega.


Estados de factura separados:
- Pendiente de facturar (cola previa, si se modela fuera de factura);
- Facturada;
- Anulada.


No usar estado de factura para representar que el pedido fue entregado o pagado. Esos estados pertenecen a otras entidades.


Una anulación debe exigir:
- usuario autorizado;
- motivo;
- fecha/hora;
- referencia a la factura original;
- efecto correspondiente sobre inventario/pago/orden según reglas del sistema.


Nunca eliminar una factura histórica.


============================================================
SECCIÓN 20 — PAGOS
============================================================


El estado financiero/pago debe estar separado de la factura y de la entrega.


Formas iniciales configurables:
- efectivo;
- transferencia;
- tarjeta cuando corresponda;
- financiamiento;
- contra entrega;
- combinación/split payment cuando se implemente.


Estados posibles:
- Sin pago;
- Reserva/Abono;
- Pago en validación;
- Pagado;
- Pendiente contra entrega;
- Rechazado;
- Reversado/Ajustado cuando corresponda.


Cada pago debe guardar:
- payment_id;
- cliente;
- orden/factura;
- monto;
- método;
- fecha/hora;
- usuario que registra;
- usuario que valida;
- referencia/comprobante cuando corresponda;
- cuenta autorizada si aplica;
- estado.


Transferencias:
- no debe bastar con una captura del cliente;
- Caja debe validar que los fondos ingresaron a una cuenta autorizada antes de liberar la mercancía cuando la política lo requiera.


Contra entrega:
- factura/pedido debe mostrar PENDIENTE DE PAGO — CONTRA ENTREGA;
- MBX recibe el monto exacto a cobrar;
- el cobro se registra;
- al regresar, Caja concilia dinero/documentos y cambia estado a Pagado cuando corresponda.


============================================================
SECCIÓN 21 — SNAPSHOTS E HISTÓRICO FINANCIERO
============================================================


Cotizaciones, órdenes y facturas deben conservar los valores del momento en que fueron creadas.


Cambios posteriores de:
- costo;
- BP;
- precio;
- ITBIS;
- transporte;
- descripción del producto;
- proveedor;


no pueden reescribir transacciones históricas.


El sistema debe poder reconstruir exactamente qué se ofreció, aprobó y facturó en una fecha determinada.


============================================================
SECCIÓN 22 — PIPELINE OPERATIVO DESPUÉS DE FACTURACIÓN
============================================================


El pipeline comercial termina su función principal cuando la operación está correctamente convertida. A partir de ahí debe existir un pipeline operativo separado.


Estados operativos iniciales:


01 PENDIENTE DE PREPARACIÓN
La factura/orden está lista para almacén.


02 EN PREPARACIÓN
Almacén localiza y revisa mercancía.


03 PREPARADO
Artículo inspeccionado y colocado en zona de pedidos preparados.


04 ASIGNADO A RUTA
Pedido vinculado a una ruta/vehículo.


05 DESPACHADO
Mercancía salió físicamente de almacén.


06 ENTREGADO
Cliente recibió.


07 PENDIENTE DE CUADRE
Existe dinero, documentación, devolución o evidencia que debe conciliarse.


08 CERRADO
Mercancía, pago, documentos e incidencias quedaron conciliados.


Estados/ramas excepcionales:
- No entregado;
- Reprogramado;
- Cancelado;
- Incidencia;
- Devuelto a almacén.


Regla: “Ruta terminada” no significa “operación cerrada”. El cierre ocurre únicamente después de conciliación.


============================================================
SECCIÓN 23 — ALMACÉN, PREPARACIÓN Y DESPACHO
============================================================


23.1. Validación previa


Antes de tocar/liberar mercancía, almacén debe validar:
- factura/orden;
- cliente;
- SKU/modelo;
- cantidad;
- estado de pago/condición;
- entrega o retiro;
- documentación correspondiente;
- autorizaciones necesarias.


No debe bastar una instrucción verbal para sacar mercancía.


23.2. Selección de unidad


Actualmente una unidad disponible puede seleccionarse entre unidades idénticas. La arquitectura debe permitir implementar FIFO u otra regla posteriormente sin rediseñar todo el módulo.


23.3. Inspección por categoría


Neveras:
- golpes;
- rayones;
- condición exterior;
- accesorios cuando aplique.


Lavadoras:
- golpes;
- rayones;
- controles;
- accesorios;
- funcionamiento cuando sea posible.


Muebles:
- costuras;
- estructura;
- piezas;
- condición general.


El checklist por categoría debe ser configurable/ampliable.


23.4. Certificación


El almacenista es responsable de certificar que el producto está correcto para salir.


Debe quedar registro de:
- usuario;
- fecha;
- hora;
- resultado del checklist.


Conceptualmente equivale al sello DESPACHADO/VALIDADO utilizado en el procedimiento físico.


23.5. Producto con desperfecto


Si se detecta daño:
- apartar unidad;
- registrar incidencia;
- cambiar su estado a Incidencia/Revisión;
- seleccionar otra unidad para el cliente cuando exista;
- Gerencia decide posteriormente destino de la unidad afectada.


La unidad dañada no debe volver automáticamente al stock normal.


23.6. Zona de pedidos preparados


Debe existir separación lógica y, cuando sea posible, física entre:
- inventario disponible;
- en preparación;
- preparado para cliente;
- cargado/despachado.


Esto evita doble venta de mercancía comprometida.


============================================================
SECCIÓN 24 — ENTREGA A MBX EXPRESS
============================================================


Al pasar pedido a MBX, la información debe viajar automáticamente desde la orden/factura. No volver a digitarla.


MBX debe recibir:
- delivery_order_id;
- cliente;
- teléfono principal;
- contacto alternativo;
- dirección;
- ubicación;
- provincia/sector;
- productos;
- cantidades;
- factura;
- garantía/documentación;
- monto pendiente;
- forma de pago;
- condición contra entrega;
- fecha;
- horario/ventana;
- ruta;
- observaciones.


El chofer debe validar contra hoja/manifiesto digital o físico los pedidos recibidos de almacén.


Doble control:
- almacén registra lo entregado;
- chofer confirma lo recibido.


============================================================
SECCIÓN 25 — RUTAS, CHECKLIST Y SALIDA
============================================================


Antes de salir debe existir checklist configurable con elementos como:


PEDIDOS
- pedido 1;
- pedido 2;
- etc.


DOCUMENTOS
- facturas;
- órdenes;
- garantías;
- hoja/manifiesto de ruta.


COBRO
- montos a cobrar;
- detector/controles definidos;
- información de cuentas autorizadas.


VEHÍCULO
- combustible;
- herramientas;
- documentación;
- condición general.


El sistema debe permitir asignar pedidos a una ruta, vehículo, chofer y ayudante.


La lógica futura de rutas podrá utilizar:
- zonas;
- proximidad;
- provincia;
- capacidad del vehículo;
- volumen/peso;
- prioridad;
- ventanas de entrega.


No hardcodear una única estructura geográfica.


============================================================
SECCIÓN 26 — PROTOCOLO DE ENTREGA
============================================================


Flujo esperado:


1. Chofer recibe ruta y pedidos.
2. Cliente puede ser contactado informando que su pedido está cargado y que se le avisará al aproximarse.
3. Al llegar, confirmar cliente/ubicación.
4. No liberar producto sin validar condición de pago correspondiente.
5. Entregar.
6. Registrar evidencia de entrega cuando la política lo exija.
7. Registrar resultado e incidencia si existe.


Evidencia posible:
- fotografía de entrega;
- firma/confirmación;
- nota;
- ubicación/fecha/hora;
- testimonio cuando el cliente autorice.


Preguntas comerciales de testimonio que pueden gestionarse operativamente:
- ¿Cómo fue la experiencia de compra?
- ¿El trato/información por WhatsApp fue claro?
- ¿Recomendaría CYP Comercial?


Estas evidencias deben respetar permisos y política de privacidad correspondiente.


============================================================
SECCIÓN 27 — COBRO DURANTE ENTREGA
============================================================


Efectivo:
- chofer conoce monto exacto;
- registra cobro;
- aplica controles definidos;
- devuelve dinero/documentación a Caja para conciliación.


Transferencia durante entrega:
- chofer no libera mercancía solo por una captura;
- debe existir validación de Caja o estado de pago validado en el sistema.


Contra entrega:
- estado previo: Pendiente contra entrega;
- al validar cobro, pago pasa a estado correspondiente;
- operación queda pendiente de cuadre hasta conciliación final si la política lo requiere.


============================================================
SECCIÓN 28 — CIERRE DE RUTA Y CONCILIACIÓN
============================================================


Al terminar ruta, el chofer debe entregar/registrar:
- dinero;
- facturas/órdenes cuando existan físicamente;
- comprobantes;
- productos no entregados;
- incidencias;
- fotografías/evidencias;
- resultado de cada pedido.


Caja/Operaciones concilia:
- entregas;
- montos cobrados;
- pagos validados;
- documentos;
- devoluciones;
- pedidos no entregados.


Solo después la ruta/pedido puede pasar a CERRADO.


============================================================
SECCIÓN 29 — PEDIDOS NO ENTREGADOS Y CANCELACIONES
============================================================


Pedido preparado que no salió o no se entregó debe requerir motivo.


Ejemplos:


Si no salió porque terminó el horario:
- mantener preparado/reservado;
- reprogramar siguiente día.


Si cliente canceló:
- cancelar mediante usuario autorizado;
- gestionar factura/pago según corresponda;
- devolver producto a stock disponible únicamente cuando proceda;
- conservar historial.


Si cliente ausente:
- registrar intentos/contactos;
- utilizar contacto alternativo cuando exista;
- continuar ruta si no se puede entregar;
- reprogramar.


Dirección incorrecta:
- registrar incidencia;
- ventas puede solicitar ubicación/foto/referencia;
- actualizar datos autorizados.


Retraso:
- notificar cliente mediante proceso comercial/logístico.


Avería de vehículo:
- registrar incidencia;
- informar afectados;
- reprogramar o reasignar vehículo/ruta cuando sea posible.


Producto equivocado:
- registrar incidencia;
- coordinar recuperación/cambio;
- validar condición del producto retornado.


Falta de stock detectada tarde:
- escalar a Líder/Gerencia;
- permitir solución con proveedor o sustitución únicamente bajo procedimiento autorizado;
- mantener trazabilidad de la compra/entrada/salida.


============================================================
SECCIÓN 30 — POSTVENTA, RETENCIÓN Y CYRODP
============================================================


30.1. Postventa


El sistema debe poder generar tareas automáticas configurables después de venta/entrega:
- 24 horas: confirmar recepción/estado;
- 7 días: satisfacción;
- 30 días: relación y futuras necesidades.


Los tiempos son configurables.


30.2. Necesidades futuras


Guardar:
- categoría;
- producto aproximado;
- presupuesto;
- fecha/horizonte probable;
- prioridad;
- observación.


Ejemplo:
Lavadora — 3 meses.
Mueble — 6 meses.
Aire acondicionado — 12 meses.


Esto permitirá segmentar posteriormente clientes por demanda futura.


30.3. CYRODP / recuperación


La arquitectura debe soportar casos de recuperación de oportunidades no convertidas.


Cada caso debe conservar:
- cliente;
- oportunidad original;
- vendedor original;
- producto;
- cotización/precio;
- motivo de pérdida;
- historial;
- agente de recuperación;
- intentos;
- solución presentada;
- resultado.


Resultados posibles:
- Venta recuperada;
- Agendado;
- Seguimiento;
- No contactado;
- No interesado;
- Remarketing;
- Descartado.


Una venta recuperada debe vincularse a la oportunidad original para medir ingresos recuperados.


============================================================
SECCIÓN 31 — DASHBOARD DEL VENDEDOR
============================================================


Debe mostrar como mínimo:
- clientes asignados hoy;
- nuevos;
- activos;
- prioridad alta;
- seguimientos de hoy;
- seguimientos vencidos;
- conversaciones pendientes;
- cotizaciones activas;
- órdenes creadas;
- ventas;
- pérdidas;
- monto vendido;
- conversión personal;
- ticket promedio cuando aplique.


El dashboard debe permitir entrar desde la métrica al listado de registros que la componen.


============================================================
SECCIÓN 32 — DASHBOARD DEL LÍDER OPERATIVO
============================================================


Debe permitir supervisar:
- clientes llegados hoy/semana/mes;
- sin asignar;
- asignados por vendedor;
- sin atender;
- primera respuesta;
- conversaciones abiertas;
- seguimientos pendientes/vencidos;
- oportunidades estancadas;
- cotizaciones;
- órdenes;
- ventas;
- conversión por vendedor;
- pérdidas;
- motivos de pérdida;
- reasignaciones;
- alertas.


Principio:
INDICADOR → DETALLE → CLIENTE → RESPONSABLE.


Ejemplo:
“17 clientes sin atender” debe poder abrirse y mostrar cuáles son y quién es responsable.


============================================================
SECCIÓN 33 — DASHBOARD DE GERENCIA
============================================================


Gerencia debe poder responder inmediatamente “¿Qué está pasando hoy?”


CLIENTES
- llegados hoy;
- semana;
- mes;
- nuevos;
- recurrentes.


FUENTES / PUBLICIDAD
- clientes por fuente;
- campaña;
- anuncio cuando exista;
- conversiones;
- ventas.


PRODUCTOS
- más consultados;
- más cotizados;
- más vendidos;
- consultas→cotización;
- cotización→venta;
- productos con alta consulta y baja conversión.


COTIZACIONES
- creadas;
- enviadas;
- aceptadas;
- rechazadas;
- vencidas;
- convertidas.


OPORTUNIDADES
- por etapa;
- abiertas;
- ganadas;
- perdidas;
- reactivadas.


VENDEDORES
- clientes asignados;
- atendidos;
- cotizaciones;
- ventas;
- conversión;
- seguimientos;
- velocidad de respuesta;
- ticket promedio;
- pérdidas.


VENTAS
- cantidad;
- monto;
- ticket promedio.


PÉRDIDAS
- cantidad;
- porcentaje;
- motivos;
- producto;
- vendedor;
- fuente.


CYRODP/RETENCIÓN
- casos;
- recuperados;
- ingresos recuperados;
- recompra;
- necesidades futuras.


============================================================
SECCIÓN 34 — MÉTRICAS DE EMBUDO Y PRODUCTO
============================================================


El sistema debe diferenciar eventos:
- consulta de producto;
- producto presentado;
- producto seleccionado;
- cotización;
- orden;
- factura;
- venta.


Ejemplo:
Producto A:
200 consultas
100 cotizaciones
30 ventas.


Embudo general:
Clientes entrantes
→ necesidad identificada
→ opciones presentadas
→ producto seleccionado
→ cotización
→ orden
→ factura
→ venta/cierre.


Esto debe permitir detectar dónde se pierden oportunidades.


Métricas temporales:
- hora primer mensaje;
- creación/identificación contacto;
- asignación;
- primera respuesta humana;
- primera cotización;
- orden;
- factura;
- cierre.


KPIs derivados:
- tiempo de asignación;
- tiempo de primera respuesta;
- tiempo de cotización;
- tiempo de cierre.


============================================================
SECCIÓN 35 — FILTROS, BÚSQUEDA Y SEGMENTACIÓN
============================================================


Búsqueda rápida por:
- teléfono;
- nombre;
- cédula;
- producto/SKU;
- cotización;
- orden;
- factura.


Filtros combinables:
- período;
- vendedor;
- fuente;
- campaña;
- categoría;
- producto;
- etapa;
- prioridad;
- intención;
- provincia;
- seguimiento;
- cotizado/no cotizado;
- comprado/no comprado;
- motivo de pérdida;
- nuevo/recurrente;
- estado de pago;
- estado operativo.


Debe contemplarse la posibilidad de listas/filtros guardados posteriormente.


Etiquetas son distintas de etapas. Ejemplos:
- Financiamiento;
- Quincena;
- Cliente recurrente;
- Oferta;
- Alta prioridad;
- Requiere líder;
- Mayorista;
- Reactivación.


Debe existir catálogo controlado para evitar etiquetas inconsistentes.


============================================================
SECCIÓN 36 — ROLES Y PERMISOS
============================================================


Roles iniciales:
- Gerente;
- Líder Operativo;
- Vendedor;
- Caja;
- Almacén;
- Chofer/Logística;
- Administrador técnico.


Principio de menor privilegio:


VENDEDOR
- gestiona sus oportunidades;
- responde chats asignados;
- consulta inventario/precios autorizados;
- cotiza;
- agenda;
- crea orden;
- no factura;
- no cambia costo/BP;
- no anula facturas;
- no borra histórico.


LÍDER OPERATIVO
- visualiza todo el flujo comercial;
- interviene/reasigna;
- supervisa;
- autoriza niveles/acciones configuradas;
- gestiona incidencias dentro de su permiso.


GERENTE
- acceso completo funcional;
- configura reglas/permisos;
- autoriza excepciones;
- consulta todos los indicadores.


CAJA
- valida órdenes;
- registra/valida pagos;
- factura/anula según permiso;
- no modifica BP arbitrariamente.


ALMACÉN
- prepara;
- inspecciona;
- marca estados operativos;
- registra incidencias;
- no cambia precios/facturas.


CHOFER/LOGÍSTICA
- visualiza pedidos/rutas asignados;
- registra entrega/cobro/incidencia;
- no modifica factura/precio.


ADMINISTRADOR TÉCNICO
- permisos técnicos según política, sin asumir automáticamente permisos comerciales/financieros.


La matriz exacta Rol × Acción debe entregarse antes de programar y quedar lo más parametrizable posible.


============================================================
SECCIÓN 37 — MODELO CONCEPTUAL DE DATOS
============================================================


Los nombres pueden adaptarse a la arquitectura existente, pero deben existir entidades equivalentes a:


SEGURIDAD
- users
- roles
- permissions
- user_roles


CLIENTES/CRM
- contacts
- contact_phones
- contact_addresses
- opportunities
- opportunity_products
- assignments
- stage_history
- sources
- campaigns
- tags
- contact_tags
- loss_reasons
- future_needs


WHATSAPP/CHATBOT
- conversations
- messages
- whatsapp_accounts
- chatbot_flows
- chatbot_versions
- chatbot_nodes
- chatbot_edges
- chatbot_sessions
- chatbot_events


GESTIÓN
- activities
- tasks
- appointments
- alerts


COMERCIAL
- quotations
- quotation_items
- quotation_versions/snapshots cuando corresponda
- transport_quotes
- purchase_orders
- purchase_order_items
- reservations


FACTURACIÓN/PAGOS
- invoices
- invoice_items
- invoice_status_history
- payments
- payment_allocations
- payment_status_history


OPERACIONES/LOGÍSTICA
- fulfillment_orders / operational_orders
- operational_status_history
- warehouse_checks
- inventory_incidents
- delivery_orders
- routes
- route_items
- delivery_events
- delivery_evidence


RECUPERACIÓN/POSTVENTA
- recovery_cases
- recovery_attempts
- post_sale_tasks


CONTROL
- audit_log
- system_configuration


No duplicar products/inventory/BP si ya existen en el sistema. Referenciarlos por ID.


Relación conceptual principal:
contact_id
→ opportunity_id
→ quotation_id
→ purchase_order_id
→ invoice_id
→ fulfillment/delivery_order_id.


Un contacto puede tener muchas oportunidades.
Una oportunidad puede tener varias cotizaciones/versiones.
Una cotización aceptada puede originar una orden.
Una orden puede originar una o más transacciones de pago según diseño.
La factura debe vincularse claramente a la orden.
La entrega debe vincularse a la orden/factura correspondiente.


============================================================
SECCIÓN 38 — EVENTOS INTERNOS Y AUTOMATIZACIONES
============================================================


La arquitectura debe permitir emitir/consumir eventos internos para desacoplar módulos y facilitar automatizaciones futuras.


Eventos sugeridos:
- contact_created
- contact_identified
- whatsapp_message_received
- whatsapp_message_sent
- chatbot_started
- chatbot_node_completed
- chatbot_handoff
- seller_assigned
- seller_reassigned
- opportunity_created
- opportunity_stage_changed
- need_identified
- product_consulted
- product_selected
- quotation_created
- quotation_sent
- quotation_accepted
- quotation_rejected
- followup_created
- followup_due
- followup_overdue
- purchase_order_created
- purchase_order_validated
- reservation_created
- payment_registered
- payment_validated
- invoice_created
- invoice_cancelled
- order_preparing
- order_prepared
- order_assigned_to_route
- order_dispatched
- order_delivered
- delivery_failed
- route_closed
- sale_closed
- opportunity_lost
- opportunity_reactivated
- recovery_case_created
- recovery_sale_closed


No es obligatorio utilizar exactamente estos nombres; lo importante es mantener un modelo de eventos coherente y documentado.


Ejemplos de automatización:
- al entrar nuevo cliente → crear/identificar contacto;
- al requerir humano → ejecutar Round Robin;
- al asignar vendedor → notificar/bandeja;
- seguimiento vencido → alerta;
- cotización aceptada → habilitar conversión a orden;
- orden creada → cola de Caja;
- factura creada → habilitar proceso operativo;
- pedido preparado → disponible para ruta;
- entrega confirmada → programar postventa;
- oportunidad perdida → habilitar futura recuperación.


============================================================
SECCIÓN 39 — CONFIGURACIÓN ADMINISTRABLE
============================================================


No se debe requerir intervención del programador para modificar parámetros operativos razonables.


Configuraciones esperadas, cuando técnicamente aplique:
- vendedores activos;
- turnos/disponibilidad;
- reglas Round Robin;
- etapas del pipeline;
- prioridades;
- fuentes;
- campañas manuales;
- etiquetas;
- motivos de pérdida;
- tipos de actividad;
- tiempos de alerta;
- tiempos de seguimiento/postventa;
- políticas de reserva;
- estados auxiliares;
- roles/permisos;
- flujos chatbot;
- horarios;
- plantillas/mensajes;
- reglas de autorización comercial;
- parámetros fiscales permitidos;
- parámetros de transporte expuestos por MBX.


Cuando una configuración cambie y afecte el significado histórico de transacciones, debe utilizarse versionamiento/snapshot en lugar de reescritura retroactiva.


============================================================
SECCIÓN 40 — AUDITORÍA
============================================================


Toda acción crítica debe quedar registrada en audit_log o mecanismo equivalente.


Campos mínimos:
- usuario;
- acción;
- entidad;
- entity_id;
- valor anterior cuando aplique;
- valor nuevo;
- fecha/hora;
- motivo cuando aplique;
- IP/dispositivo si la arquitectura lo contempla.


Auditar especialmente:
- creación/fusión de clientes;
- reasignaciones;
- cambios de etapa;
- precios/excepciones;
- autorizaciones BP sensibles;
- condición ITBIS;
- cotizaciones;
- aceptación/rechazo;
- creación/cancelación de órdenes;
- reservas;
- pagos;
- validaciones de transferencia;
- facturas/anulaciones;
- cambios operativos;
- entrega;
- cancelaciones;
- cambios de permisos/configuración.


Usuarios normales no deben poder borrar el historial de auditoría.


============================================================
SECCIÓN 41 — ELIMINACIÓN Y CONSERVACIÓN DE DATOS
============================================================


No utilizar eliminación física normal para información comercial/financiera histórica.


Usar según corresponda:
- archivado;
- soft delete;
- inactivación;
- anulación con motivo.


Una oportunidad perdida, cotización vencida, orden cancelada o factura anulada sigue formando parte del historial.


Las reglas de retención deberán respetar requerimientos legales y operativos aplicables; la arquitectura debe permitir políticas de retención sin destruir relaciones referenciales.


============================================================
SECCIÓN 42 — SEGURIDAD Y DISPONIBILIDAD
============================================================


Requisitos mínimos:
- cuentas individuales;
- autenticación segura;
- gestión de sesiones;
- control de acceso por rol/permiso;
- protección de secretos/API keys;
- separación de ambientes cuando corresponda;
- repositorios privados;
- logs de errores;
- respaldos periódicos;
- procedimiento de restauración;
- protección frente a eliminación accidental;
- control de acceso a datos sensibles;
- trazabilidad de cambios.


WhatsApp/API:
- tokens y secretos no deben estar expuestos en frontend;
- webhooks deben validarse;
- manejar idempotencia para evitar duplicar mensajes/eventos;
- registrar errores y reintentos de manera controlada.


Pagos/facturación:
- no almacenar información sensible innecesaria;
- mantener separación entre registrar comprobantes y validar dinero;
- acciones de alto impacto requieren permisos explícitos.


============================================================
SECCIÓN 43 — REQUISITOS DE INTEGRIDAD TÉCNICA
============================================================


1. Idempotencia: un webhook repetido no debe crear dos clientes, dos mensajes, dos órdenes ni dos pagos.
2. Transacciones: operaciones críticas multi-tabla deben ser atómicas cuando corresponda.
3. Integridad referencial: no crear huérfanos entre cliente, oportunidad, cotización, orden, factura y entrega.
4. Versionamiento/snapshot: precios y condiciones históricas no se reconstruyen desde valores actuales.
5. Estado consistente: cambios de estado deben validar transiciones permitidas.
6. Concurrencia: impedir doble asignación/doble facturación/doble reserva cuando dos usuarios actúan simultáneamente.
7. Tiempos: guardar timestamps consistentes y zona horaria adecuada para la operación.
8. Observabilidad: errores críticos deben poder diagnosticarse con logs sin exponer información confidencial al usuario final.
9. APIs internas: contratos claros y documentados entre CRM, inventario, BP, transporte, facturación y logística.
10. Exportación/reporte: la base debe permitir construir reportes sin destruir rendimiento transaccional.


============================================================
SECCIÓN 44 — EXPERIENCIA DE USUARIO
============================================================


Principio: menos clics, más claridad.


Un vendedor debe poder desde la ficha:
- responder WhatsApp;
- consultar contexto;
- buscar producto;
- ver disponibilidad/precio permitido;
- calcular transporte;
- crear cotización;
- agendar;
- registrar actividad;
- cambiar etapa;
- convertir a orden;
- marcar perdida;
- solicitar ayuda/autorización.


Acciones rápidas sugeridas:
RESPONDER WHATSAPP
CREAR COTIZACIÓN
CALCULAR TRANSPORTE
AGENDAR
REGISTRAR ACTIVIDAD
CAMBIAR ETAPA
CONVERTIR A ORDEN
MARCAR PERDIDA
SOLICITAR LÍDER


El sistema debe mostrar claramente quién tiene la responsabilidad de cada caso y cuál es la próxima acción.


============================================================
SECCIÓN 45 — PRINCIPIOS DE ESTADO
============================================================


No mezclar:


A. CONDICIÓN DEL CONTACTO
Prospecto / Cliente / Recurrente.


B. ETAPA DE OPORTUNIDAD
Nuevo / Necesidad / Cotizado / Seguimiento / Perdida / etc.


C. ESTADO DE COTIZACIÓN
Borrador / Enviada / Aceptada / etc.


D. ESTADO DE ORDEN
Pendiente / Validada / Facturada / Cancelada / etc.


E. ESTADO DE FACTURA
Facturada / Anulada.


F. ESTADO DE PAGO
Sin pago / Abono / Validación / Pagado / Contra entrega / etc.


G. ESTADO OPERATIVO
Preparación / Preparado / Despachado / Entregado / Cerrado.


Una sola columna genérica status para todo sería un error de arquitectura.


============================================================
SECCIÓN 46 — MVP RECOMENDADO
============================================================


FASE 1 / MVP operativo:
1. Integración WhatsApp central.
2. Recepción/envío de mensajes.
3. Contactos y deduplicación.
4. Constructor básico de chatbot.
5. Registro progresivo.
6. Oportunidades.
7. Round Robin.
8. Bandeja de vendedor.
9. Conversación desde CRM.
10. Pipeline comercial.
11. Actividades/agenda/alertas.
12. Catálogo e inventario integrado.
13. BP/precios integrado.
14. ITBIS según regla configurada.
15. Cálculo de transporte.
16. Cotizaciones.
17. Reservas/abonos básicos.
18. Orden de Compra.
19. Cola y validación de Caja.
20. Facturación.
21. Pagos/contra entrega.
22. Pipeline operativo básico.
23. Roles/permisos.
24. Dashboards esenciales.
25. Auditoría.


FASE 2:
- logística avanzada/rutas;
- postventa automatizada;
- necesidades futuras;
- CYRODP;
- reactivación/remarketing;
- dashboards avanzados;
- analítica profunda;
- automatizaciones adicionales.


No introducir complejidad predictiva o automatización avanzada antes de que el núcleo transaccional produzca datos confiables.


============================================================
SECCIÓN 47 — PRUEBAS DE ACEPTACIÓN OBLIGATORIAS
============================================================


CASO 1 — RECORRIDO COMPLETO DE VENTA


1. Cliente llega desde publicidad.
2. WhatsApp API recibe mensaje.
3. CRM crea o identifica contacto.
4. Chatbot inicia.
5. Bot recopila nombre/necesidad.
6. Se crea/actualiza oportunidad.
7. Sistema asigna vendedor por Round Robin.
8. Vendedor recibe conversación e historial del bot.
9. Responde desde CRM.
10. Consulta inventario.
11. Selecciona producto.
12. Selecciona precio autorizado.
13. Calcula transporte.
14. Genera cotización.
15. Cliente se retira.
16. Vendedor agenda seguimiento.
17. Cliente vuelve posteriormente.
18. Sistema reconoce mismo teléfono.
19. Vendedor recupera cotización, transporte e historial.
20. Cliente acepta.
21. Cotización se convierte en Orden de Compra.
22. Caja recibe orden.
23. Caja valida.
24. Caja registra/valida pago o condición.
25. Caja factura.
26. Almacén recibe.
27. Almacén prepara/inspecciona.
28. Pedido pasa a preparado.
29. Se asigna a MBX/ruta.
30. Se despacha.
31. Cliente recibe.
32. Pago se valida si quedaba pendiente.
33. Ruta se cuadra.
34. Operación se cierra.
35. Postventa se agenda.


CRITERIO: ningún paso debe exigir volver a escribir información que ya exista, salvo corrección justificada.


CASO 2 — CLIENTE PERDIDO
- cliente entra;
- bot/vendedor atiende;
- cotiza;
- seguimiento;
- no compra;
- oportunidad perdida exige motivo;
- contacto permanece en base;
- puede reactivarse posteriormente.


CASO 3 — CLIENTE RECURRENTE
- cliente comprado hace meses vuelve;
- número reconocido;
- historial visible;
- nueva oportunidad;
- no duplicar contacto.


CASO 4 — CONTRA ENTREGA
- orden/factura con estado de pago pendiente contra entrega;
- almacén prepara;
- MBX despacha;
- chofer cobra;
- registra cobro;
- Caja concilia;
- pago pasa a pagado;
- operación cierra.


CASO 5 — TRANSFERENCIA EN ENTREGA
- cliente transfiere;
- chofer no libera por simple captura;
- Caja valida fondos;
- sistema refleja validación;
- chofer entrega.


CASO 6 — CANCELACIÓN
- pedido preparado;
- cliente cancela;
- usuario autorizado procesa cancelación;
- factura/pago se gestiona según corresponda;
- producto retorna al estado correcto;
- historial permanece.


CASO 7 — DUPLICIDAD
- mismo webhook/mensaje llega dos veces;
- sistema no duplica contacto ni mensaje lógico/operación.


CASO 8 — CONCURRENCIA DE INVENTARIO
- dos vendedores intentan vender/reservar la última unidad;
- sistema impide que ambos confirmen la misma disponibilidad.


============================================================
SECCIÓN 48 — ENTREGABLES QUE EL PROGRAMADOR DEBE PRESENTAR ANTES DE CONSTRUIR
============================================================


Antes de comenzar programación extensa, el desarrollador debe presentar su interpretación técnica de este documento.


A. DIAGRAMA GENERAL DE ARQUITECTURA
Debe mostrar:
WhatsApp/API → Chatbot → CRM → Inventario/BP → Cotización → Orden → Caja/Factura/Pago → Almacén → MBX → Cierre.


B. MODELO ENTIDAD-RELACIÓN
Debe incluir las principales entidades, PK/FK, cardinalidades y relación con tablas ya existentes.


C. MÁQUINAS DE ESTADO
Separadas al menos para:
- oportunidad;
- cotización;
- orden;
- factura;
- pago;
- fulfillment/entrega;
- conversación bot/humano.


D. MATRIZ DE ROLES Y PERMISOS
Rol × acción, incluyendo lectura, creación, edición, aprobación, anulación y acceso a datos sensibles.


E. PANTALLAS
Listado/wireframe inicial de:
- bandeja CRM;
- conversación;
- ficha cliente 360;
- oportunidad;
- constructor chatbot;
- catálogo/product picker;
- cotización;
- transporte;
- orden;
- Caja;
- factura/pagos;
- almacén;
- logística;
- dashboards;
- configuración.


F. EVENTOS Y AUTOMATIZACIONES
Documentar qué evento dispara cada automatización.


G. CONTRATOS DE INTEGRACIÓN
Cómo se comunicará CRM con:
- productos/inventario;
- BP CODE;
- transporte MBX;
- facturación;
- pagos;
- almacén/logística.


H. ESTRATEGIA WHATSAPP
- recepción/envío;
- webhooks;
- idempotencia;
- asociación de mensajes;
- plantillas/ventanas si aplica;
- handoff bot/humano;
- manejo de errores/reintentos.


I. PLAN DE DESARROLLO
Fases, dependencias y criterios de aceptación por módulo.


No comenzar por diseño visual final sin validar primero arquitectura, datos, estados, permisos e integraciones.


============================================================
SECCIÓN 49 — PRINCIPIOS NO NEGOCIABLES DEL PROYECTO
============================================================


1. Un cliente existe una sola vez.
2. Un cliente puede tener múltiples oportunidades.
3. Todos los mensajes del número central deben quedar centralizados y asociados.
4. Cada oportunidad tiene responsable.
5. Bot y humano trabajan sobre el mismo expediente.
6. El vendedor no factura.
7. Caja valida y factura.
8. El dato no se vuelve a escribir entre módulos si ya existe.
9. Productos y stock provienen del inventario real.
10. Precios provienen de BP CODE.
11. ITBIS se aplica únicamente según configuración/autorización; el vendedor no lo improvisa.
12. Cotizaciones, órdenes y facturas conservan snapshot histórico.
13. Todo seguimiento tiene fecha.
14. Toda pérdida tiene motivo.
15. Toda acción crítica tiene auditoría.
16. Estados comerciales, fiscales, financieros y operativos permanecen separados.
17. Toda excepción sensible debe identificar quién la autorizó.
18. No borrar historial financiero/comercial.
19. La arquitectura debe ser modular y extensible.
20. Configurar cuando sea razonable; evitar hardcode innecesario.
21. El sistema debe saber quién hizo qué y cuándo.
22. La continuidad del dato comienza en el primer mensaje y termina después del cierre/postventa.


============================================================
SECCIÓN 50 — RESULTADO EMPRESARIAL ESPERADO
============================================================


El CRM no se considera exitoso porque “guarda contactos”. Se considera exitoso cuando CYP Comercial puede transformar conversaciones en información operacional y comercial medible.


Ejemplo de respuesta que el sistema debe poder ofrecer:


“Hoy llegaron 183 clientes. 72 llegaron de campaña A, 51 de campaña B y 60 de otras fuentes. 96 consultaron lavadoras, 41 neveras y 23 muebles. Se generaron 87 cotizaciones, 29 órdenes y 24 ventas. Existen 18 seguimientos programados y 14 oportunidades perdidas. Podemos identificar cada oportunidad, su vendedor, etapa, producto, última interacción y próxima acción. Las 24 ventas están vinculadas a sus órdenes, facturas, pagos y entregas.”


El propósito final es pasar de conversaciones dispersas a un proceso empresarial repetible:


CAPTAR
→ IDENTIFICAR
→ COMPRENDER
→ ASIGNAR
→ ATENDER
→ COTIZAR
→ SEGUIR
→ CONVERTIR
→ FACTURAR
→ PREPARAR
→ ENTREGAR
→ CONCILIAR
→ MEDIR
→ RETENER.


============================================================
SECCIÓN 51 — INSTRUCCIÓN FINAL AL DESARROLLADOR
============================================================


Este documento es una especificación funcional maestra. No debe interpretarse como autorización para improvisar reglas que no estén definidas.


Cuando exista una decisión técnica no especificada:
1. determinar si debe ser configurable;
2. identificar impacto sobre otras entidades/módulos;
3. documentar propuesta;
4. presentar la decisión antes de crear una dependencia difícil de revertir.


La arquitectura debe priorizar:
- una sola fuente de verdad;
- trazabilidad;
- integridad de datos;
- modularidad;
- seguridad;
- rendimiento suficiente;
- facilidad de uso;
- capacidad de auditoría;
- evolución futura.


Principio técnico rector:


“UNA SOLA FUENTE DE VERDAD, TRAZABILIDAD COMPLETA, CERO DUPLICACIÓN INNECESARIA Y CONTINUIDAD DEL DATO DESDE EL PRIMER MENSAJE DEL CLIENTE HASTA EL CIERRE FINAL DE LA OPERACIÓN.”


FIN DEL DOCUMENTO MAESTRO