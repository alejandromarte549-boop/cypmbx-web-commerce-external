/* Reference only: extracted named functions from CYP Legacy GS. Not deployable as-is. No authorization to connect to production. */

function inventoryTransferFindByIdempotencyV17_(key) {
  const normalized = String(key || '').trim().toUpperCase();
  if (!normalized) return null;
  return inventoryTransferRowsV17_().find(function(row) {
    return String(firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')).trim().toUpperCase() === normalized;
  }) || null;
}



function inventoryTransferDetailsForV17_(transferId) {
  const id = String(transferId || '').trim().toUpperCase();
  return inventoryTransferDetailRowsV17_().filter(function(row) {
    return String(firstValue_(row, ['TRANSFERENCIA_ID'], '')).trim().toUpperCase() === id;
  });
}



function inventoryTransferFindDetailV17_(detailId) {
  const id = String(detailId || '').trim().toUpperCase();
  if (!id) throw new Error('TRANSFERENCIA_DETALLE_ID es obligatorio.');
  return inventoryTransferDetailRowsV17_().find(function(row) {
    return String(firstValue_(row, ['TRANSFERENCIA_DETALLE_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function inventoryTransferAuthorizeViewV17_(userId) {
  const context = getUserContext_(userId);
  const user = context && context.user ? context.user : null;
  const permissions = context && context.permissions ? context.permissions : {};

  if (!user || !user.userId) throw new Error('Usuario no válido.');

  const allowed = permissions[normalizeHeader_(CYP_INVENTORY_TRANSFERS_V17.CREATE_PERMISSION)] === true ||
    permissions[normalizeHeader_(CYP_INVENTORY_TRANSFERS_V17.DISPATCH_PERMISSION)] === true ||
    permissions[normalizeHeader_(CYP_INVENTORY_TRANSFERS_V17.RECEIVE_PERMISSION)] === true;

  if (!allowed) throw new Error('ACCESO DENEGADO: sin permiso para consultar transferencias.');
  return user;
}



function inventoryTransferWarehouseV17_(warehouseId) {
  return inventoryMovementWarehouseV11_(warehouseId, 'PERMITE_TRANSFERENCIA');
}



function inventoryTransferProductV17_(productId) {
  return inventoryMovementProductV11_(productId);
}



function inventoryTransferAvailableV17_(productId, warehouseId) {
  const row = inventoryStockFindPairV12_(productId, warehouseId);
  if (!row) return 0;
  return inventoryStockRoundV12_(firstValue_(row, ['STOCK_DISPONIBLE'], 0));
}



function inventoryTransferInTransitV17_(productId, warehouseId) {
  const row = inventoryStockFindPairV12_(productId, warehouseId);
  if (!row) return 0;
  return inventoryStockRoundV12_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0));
}



function inventoryTransferOwnershipTotalV17_(productId) {
  const id = String(productId || '').trim().toUpperCase();
  return inventoryStockRoundV12_(inventoryStockRowsV12_().reduce(function(total, row) {
    if (String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() !== id) return total;
    return total + number_(firstValue_(row, ['STOCK_FISICO'], 0)) + number_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0));
  }, 0));
}



function inventoryTransferDetailPublicV17_(row) {
  return {
    transferDetailId: String(firstValue_(row, ['TRANSFERENCIA_DETALLE_ID'], '')).trim(),
    transferId: String(firstValue_(row, ['TRANSFERENCIA_ID'], '')).trim(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim(),
    lotId: String(firstValue_(row, ['LOTE_ID'], '')).trim(),
    requestedQuantity: inventoryStockRoundV12_(firstValue_(row, ['CANTIDAD_SOLICITADA'], 0)),
    dispatchedQuantity: inventoryStockRoundV12_(firstValue_(row, ['CANTIDAD_DESPACHADA'], 0)),
    receivedQuantity: inventoryStockRoundV12_(firstValue_(row, ['CANTIDAD_RECIBIDA'], 0)),
    pendingReceiptQuantity: inventoryStockRoundV12_(
      number_(firstValue_(row, ['CANTIDAD_DESPACHADA'], 0)) - number_(firstValue_(row, ['CANTIDAD_RECIBIDA'], 0))
    ),
    outboundMovementId: String(firstValue_(row, ['MOVIMIENTO_SALIDA_ID'], '')).trim(),
    inboundMovementId: String(firstValue_(row, ['MOVIMIENTO_ENTRADA_ID'], '')).trim(),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], ''))
  };
}



function inventoryTransferPublicV17_(row) {
  const id = String(firstValue_(row, ['TRANSFERENCIA_ID'], '')).trim().toUpperCase();
  return {
    transferId: id,
    originWarehouseId: String(firstValue_(row, ['ALMACEN_ORIGEN_ID'], '')).trim(),
    destinationWarehouseId: String(firstValue_(row, ['ALMACEN_DESTINO_ID'], '')).trim(),
    requestedAt: firstValue_(row, ['FECHA_SOLICITUD'], ''),
    dispatchedAt: firstValue_(row, ['FECHA_DESPACHO'], ''),
    receivedAt: firstValue_(row, ['FECHA_RECEPCION'], ''),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    reason: String(firstValue_(row, ['MOTIVO'], '')).trim(),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim(),
    requestedBy: String(firstValue_(row, ['SOLICITADO_POR'], '')).trim(),
    dispatchedBy: String(firstValue_(row, ['DESPACHADO_POR'], '')).trim(),
    receivedBy: String(firstValue_(row, ['RECIBIDO_POR'], '')).trim(),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    details: inventoryTransferDetailsForV17_(id).map(inventoryTransferDetailPublicV17_)
  };
}



function inventoryTransferValidateLotV17_(productRow, lotId, quantity) {
  const controlsLot = booleanValue_(firstValue_(productRow, ['CONTROL_LOTE'], false));
  const normalizedLotId = String(lotId || '').trim().toUpperCase();
  if (controlsLot && !normalizedLotId) throw new Error('LOTE_ID es obligatorio para transferir un producto con CONTROL_LOTE activo.');
  if (!controlsLot && normalizedLotId) throw new Error('No se puede indicar LOTE_ID en un producto sin CONTROL_LOTE activo.');
  if (!normalizedLotId) return '';
  inventoryLotValidateForMovementV14_(productRow, normalizedLotId, 'TRANSFERENCIA_SALIDA', -1, quantity);
  return normalizedLotId;
}



function inventoryTransferNormalizeDetailsV17_(details, originWarehouseId) {
  if (!Array.isArray(details) || !details.length) throw new Error('La transferencia requiere al menos un artículo.');
  const seen = {};
  return details.map(function(item) {
    if (!item || typeof item !== 'object') throw new Error('Detalle de transferencia inválido.');
    const product = inventoryTransferProductV17_(item.productId);
    const productId = String(firstValue_(product, ['PRODUCTO_ID'], '')).trim().toUpperCase();
    const quantity = inventoryMovementStrictPositiveV11_(item.quantity, 'CANTIDAD_SOLICITADA');
    const lotId = inventoryTransferValidateLotV17_(product, item.lotId, quantity);
    const key = productId + '|' + lotId;
    if (seen[key]) throw new Error('Producto/lote duplicado dentro de la transferencia.');
    seen[key] = true;
    const available = inventoryTransferAvailableV17_(productId, originWarehouseId);
    if (available + CYP_INVENTORY_TRANSFERS_V17.EPSILON < quantity) {
      throw new Error('Stock disponible insuficiente en el almacén de origen para ' + productId + '.');
    }
    return { productId: productId, lotId: lotId, quantity: quantity };
  });
}



function createInventoryTransfer_(input) {
  if (!input || typeof input !== 'object') throw new Error('Debe suministrarse la información de la transferencia.');
  const user = authorizeAction_(input.userId, CYP_INVENTORY_TRANSFERS_V17.CREATE_PERMISSION);
  const origin = inventoryTransferWarehouseV17_(input.originWarehouseId);
  const destination = inventoryTransferWarehouseV17_(input.destinationWarehouseId);
  const originId = String(firstValue_(origin, ['ALMACEN_ID'], '')).trim().toUpperCase();
  const destinationId = String(firstValue_(destination, ['ALMACEN_ID'], '')).trim().toUpperCase();
  if (originId === destinationId) throw new Error('El almacén de origen y destino no pueden ser el mismo.');
  const idempotencyKey = String(input.idempotencyKey || '').trim().toUpperCase();
  if (!idempotencyKey) throw new Error('CLAVE_IDEMPOTENCIA es obligatoria.');
  const existing = inventoryTransferFindByIdempotencyV17_(idempotencyKey);
  if (existing) return { success: true, idempotent: true, transferId: String(firstValue_(existing, ['TRANSFERENCIA_ID'], '')).trim(), auditId: '', transfer: inventoryTransferPublicV17_(existing) };
  const details = inventoryTransferNormalizeDetailsV17_(input.details, originId);
  const reason = String(input.reason || '').trim();
  if (!reason) throw new Error('MOTIVO es obligatorio.');

  const transferId = inventoryTransferGenerateIdV17_('TRF-');
  const now = inventoryTransferNowV17_();
  inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_TRANSFERS, {
    TRANSFERENCIA_ID: transferId,
    ALMACEN_ORIGEN_ID: originId,
    ALMACEN_DESTINO_ID: destinationId,
    FECHA_SOLICITUD: now,
    FECHA_DESPACHO: '',
    FECHA_RECEPCION: '',
    ESTADO: CYP_INVENTORY_TRANSFERS_V17.STATUS.DRAFT,
    MOTIVO: reason,
    OBSERVACION: String(input.observation || '').trim(),
    CLAVE_IDEMPOTENCIA: idempotencyKey,
    SOLICITADO_POR: user.userId,
    DESPACHADO_POR: '',
    RECIBIDO_POR: '',
    CREADO_EN: now,
    ACTUALIZADO_EN: now
  });
  const detailIds = [];
  details.forEach(function(item) {
    const detailId = inventoryTransferGenerateIdV17_('TRFD-');
    detailIds.push(detailId);
    inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_TRANSFER_DETAILS, {
      TRANSFERENCIA_DETALLE_ID: detailId,
      TRANSFERENCIA_ID: transferId,
      PRODUCTO_ID: item.productId,
      LOTE_ID: item.lotId,
      CANTIDAD_SOLICITADA: item.quantity,
      CANTIDAD_DESPACHADA: 0,
      CANTIDAD_RECIBIDA: 0,
      MOVIMIENTO_SALIDA_ID: '',
      MOVIMIENTO_ENTRADA_ID: '',
      ESTADO: CYP_INVENTORY_TRANSFERS_V17.STATUS.DRAFT
    });
  });
  const auditId = writeAuditLog_({ userId: user.userId, role: user.role, action: 'INVENTARIO_TRANSFERENCIA_CREAR', entity: CYP.SHEETS.INVENTORY_TRANSFERS, entityId: transferId, oldValue: '', newValue: JSON.stringify(inventoryTransferPublicV17_(inventoryTransferFindByIdV17_(transferId))), reason: reason, result: 'OK', detail: 'Transferencia creada sin alterar stock.' });
  return { success: true, idempotent: false, transferId: transferId, detailIds: detailIds, auditId: auditId, transfer: inventoryTransferPublicV17_(inventoryTransferFindByIdV17_(transferId)) };
}



function approveInventoryTransfer_(input) {
  const user = authorizeAction_(input && input.userId, CYP_INVENTORY_TRANSFERS_V17.CREATE_PERMISSION);
  const row = inventoryTransferFindByIdV17_(input && input.transferId);
  if (!row) throw new Error('La transferencia indicada no existe.');
  const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
  if (status !== CYP_INVENTORY_TRANSFERS_V17.STATUS.PENDING) throw new Error('Solo una transferencia PENDIENTE puede aprobarse.');
  const originId = String(firstValue_(row, ['ALMACEN_ORIGEN_ID'], '')).trim().toUpperCase();
  inventoryTransferDetailsForV17_(input.transferId).forEach(function(detail) {
    const productId = String(firstValue_(detail, ['PRODUCTO_ID'], '')).trim().toUpperCase();
    const qty = number_(firstValue_(detail, ['CANTIDAD_SOLICITADA'], 0));
    if (inventoryTransferAvailableV17_(productId, originId) + CYP_INVENTORY_TRANSFERS_V17.EPSILON < qty) throw new Error('Stock insuficiente para aprobar la transferencia.');
  });
  inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_TRANSFERS, row._row, { ESTADO: CYP_INVENTORY_TRANSFERS_V17.STATUS.APPROVED, ACTUALIZADO_EN: inventoryTransferNowV17_() });
  inventoryTransferDetailsForV17_(input.transferId).forEach(function(detail) { inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_TRANSFER_DETAILS, detail._row, { ESTADO: CYP_INVENTORY_TRANSFERS_V17.STATUS.APPROVED }); });
  const auditId = writeAuditLog_({ userId: user.userId, role: user.role, action: 'INVENTARIO_TRANSFERENCIA_APROBAR', entity: CYP.SHEETS.INVENTORY_TRANSFERS, entityId: String(input.transferId).trim().toUpperCase(), oldValue: status, newValue: CYP_INVENTORY_TRANSFERS_V17.STATUS.APPROVED, reason: String(input.reason || '').trim(), result: 'OK', detail: 'Transferencia aprobada; todavía sin movimiento físico.' });
  return { success: true, auditId: auditId, transfer: inventoryTransferPublicV17_(inventoryTransferFindByIdV17_(input.transferId)) };
}



function cancelInventoryTransfer_(input) {
  const user = authorizeAction_(input && input.userId, CYP_INVENTORY_TRANSFERS_V17.CREATE_PERMISSION);
  const row = inventoryTransferFindByIdV17_(input && input.transferId);
  if (!row) throw new Error('La transferencia indicada no existe.');
  const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
  if (![CYP_INVENTORY_TRANSFERS_V17.STATUS.DRAFT, CYP_INVENTORY_TRANSFERS_V17.STATUS.PENDING, CYP_INVENTORY_TRANSFERS_V17.STATUS.APPROVED].includes(status)) throw new Error('No se puede cancelar una transferencia después del despacho.');
  inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_TRANSFERS, row._row, { ESTADO: CYP_INVENTORY_TRANSFERS_V17.STATUS.CANCELLED, ACTUALIZADO_EN: inventoryTransferNowV17_() });
  inventoryTransferDetailsForV17_(input.transferId).forEach(function(detail) { inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_TRANSFER_DETAILS, detail._row, { ESTADO: CYP_INVENTORY_TRANSFERS_V17.STATUS.CANCELLED }); });
  const auditId = writeAuditLog_({ userId: user.userId, role: user.role, action: 'INVENTARIO_TRANSFERENCIA_CANCELAR', entity: CYP.SHEETS.INVENTORY_TRANSFERS, entityId: String(input.transferId).trim().toUpperCase(), oldValue: status, newValue: CYP_INVENTORY_TRANSFERS_V17.STATUS.CANCELLED, reason: String(input.reason || '').trim(), result: 'OK', detail: 'Transferencia cancelada antes del despacho.' });
  return { success: true, auditId: auditId, transfer: inventoryTransferPublicV17_(inventoryTransferFindByIdV17_(input.transferId)) };
}



function getInventoryTransfer_(input) {
  inventoryTransferAuthorizeViewV17_(input && input.userId);
  const row = inventoryTransferFindByIdV17_(input && input.transferId);
  if (!row) throw new Error('La transferencia indicada no existe.');
  return inventoryTransferPublicV17_(row);
}



function createInventoryTransfer(input) { return createInventoryTransfer_(input || {}); }


function approveInventoryTransfer(input) { return approveInventoryTransfer_(input || {}); }


function cancelInventoryTransfer(input) { return cancelInventoryTransfer_(input || {}); }


function getInventoryTransfer(input) { return getInventoryTransfer_(input || {}); }


function inventoryStockQueryNormalizeTextV18_(value) {
  return normalizeHeader_(String(value == null ? '' : value));
}



function inventoryStockQueryAuthorizeV18_(userId) {
  const context = getUserContext_(userId);
  if (!context || !context.user || !context.user.userId) {
    throw new Error('Usuario no válido.');
  }
  if (!context.permissions || context.permissions[CYP_INVENTORY_STOCK_QUERY_V18.VIEW_PERMISSION] !== true) {
    throw new Error(
      'ACCESO DENEGADO. ' + context.user.name + ' (' + context.user.role +
      ') no posee el permiso ' + CYP_INVENTORY_STOCK_QUERY_V18.VIEW_PERMISSION + '.'
    );
  }
  return context;
}



function inventoryStockQueryCategoryMapV18_() {
  const map = {};
  readSheetObjects_(CYP.SHEETS.INVENTORY_CATEGORIES).forEach(function(row) {
    const category = inventoryCatalogPublicCategoryV3_(row);
    if (category && category.categoryId) map[category.categoryId] = category;
  });
  return map;
}



function inventoryStockQueryWarehouseMapV18_() {
  const map = {};
  readSheetObjects_(CYP.SHEETS.INVENTORY_WAREHOUSES).forEach(function(row) {
    const warehouse = inventoryCatalogPublicWarehouseV3_(row);
    if (warehouse && warehouse.warehouseId) map[warehouse.warehouseId] = warehouse;
  });
  return map;
}



function inventoryStockQueryAvailabilityV18_(physical, reserved, available, inTransit) {
  const p = inventoryStockRoundV12_(physical);
  const r = inventoryStockRoundV12_(reserved);
  const a = inventoryStockRoundV12_(available);
  const t = inventoryStockRoundV12_(inTransit);

  if (a > CYP_INVENTORY_STOCK_QUERY_V18.EPSILON) {
    return CYP_INVENTORY_STOCK_QUERY_V18.AVAILABILITY.AVAILABLE;
  }
  if (p > CYP_INVENTORY_STOCK_QUERY_V18.EPSILON && r > CYP_INVENTORY_STOCK_QUERY_V18.EPSILON) {
    return CYP_INVENTORY_STOCK_QUERY_V18.AVAILABILITY.RESERVED;
  }
  if (t > CYP_INVENTORY_STOCK_QUERY_V18.EPSILON) {
    return CYP_INVENTORY_STOCK_QUERY_V18.AVAILABILITY.IN_TRANSIT;
  }
  return CYP_INVENTORY_STOCK_QUERY_V18.AVAILABILITY.OUT;
}



function inventoryStockQueryMatchesAvailabilityV18_(row, filter) {
  const value = inventoryStockQueryNormalizeTextV18_(filter || '');
  if (!value) return true;
  if (CYP_INVENTORY_STOCK_QUERY_V18.ALLOWED_AVAILABILITY_FILTERS.indexOf(value) === -1) {
    throw new Error('Filtro de disponibilidad inválido: ' + String(filter || '') + '.');
  }
  if (value === 'SIN_DISPONIBILIDAD') return number_(row.availableStock) <= CYP_INVENTORY_STOCK_QUERY_V18.EPSILON;
  if (value === 'CON_FISICO') return number_(row.physicalStock) > CYP_INVENTORY_STOCK_QUERY_V18.EPSILON;
  return row.availabilityStatus === value;
}



function inventoryStockQueryWarehouseRowsForProductV18_(productId, warehouseId, warehouseMap) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  let stockRows = inventoryStockFindPairsV12_(product, warehouse);

  if (warehouse) {
    const row = stockRows.length ? stockRows[0] : null;
    const warehouseInfo = warehouseMap[warehouse] || null;
    return [{
      stockId: row ? String(firstValue_(row, ['EXISTENCIA_ID'], '')).trim() : '',
      warehouseId: warehouse,
      warehouseCode: warehouseInfo ? warehouseInfo.code : '',
      warehouseName: warehouseInfo ? warehouseInfo.name : '',
      warehouseStatus: warehouseInfo ? warehouseInfo.status : '',
      physicalStock: row ? inventoryStockRoundV12_(firstValue_(row, ['STOCK_FISICO'], 0)) : 0,
      reservedStock: row ? inventoryStockRoundV12_(firstValue_(row, ['STOCK_RESERVADO'], 0)) : 0,
      availableStock: row ? inventoryStockRoundV12_(firstValue_(row, ['STOCK_DISPONIBLE'], 0)) : 0,
      inTransitStock: row ? inventoryStockRoundV12_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0)) : 0,
      lastMovementId: row ? String(firstValue_(row, ['ULTIMO_MOVIMIENTO_ID'], '')).trim() : '',
      updatedAt: row ? firstValue_(row, ['ACTUALIZADO_EN'], '') : ''
    }];
  }

  return stockRows.map(function(row) {
    const warehouseIdValue = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase();
    const warehouseInfo = warehouseMap[warehouseIdValue] || null;
    return {
      stockId: String(firstValue_(row, ['EXISTENCIA_ID'], '')).trim(),
      warehouseId: warehouseIdValue,
      warehouseCode: warehouseInfo ? warehouseInfo.code : '',
      warehouseName: warehouseInfo ? warehouseInfo.name : '',
      warehouseStatus: warehouseInfo ? warehouseInfo.status : '',
      physicalStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_FISICO'], 0)),
      reservedStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_RESERVADO'], 0)),
      availableStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_DISPONIBLE'], 0)),
      inTransitStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0)),
      lastMovementId: String(firstValue_(row, ['ULTIMO_MOVIMIENTO_ID'], '')).trim(),
      updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], '')
    };
  });
}



function inventoryStockQueryBuildProductRowV18_(product, warehouseId, categoryMap, warehouseMap) {
  const warehouseRows = inventoryStockQueryWarehouseRowsForProductV18_(product.productId, warehouseId, warehouseMap);
  const totals = warehouseRows.reduce(function(acc, row) {
    acc.physicalStock += number_(row.physicalStock);
    acc.reservedStock += number_(row.reservedStock);
    acc.availableStock += number_(row.availableStock);
    acc.inTransitStock += number_(row.inTransitStock);
    return acc;
  }, { physicalStock: 0, reservedStock: 0, availableStock: 0, inTransitStock: 0 });

  Object.keys(totals).forEach(function(key) {
    totals[key] = inventoryStockRoundV12_(totals[key]);
  });

  const category = categoryMap[product.categoryId] || null;
  return {
    productId: product.productId,
    sku: product.sku,
    barcode: product.barcode,
    name: product.name,
    brand: product.brand,
    model: product.model,
    categoryId: product.categoryId,
    categoryCode: category ? category.code : '',
    categoryName: category ? category.name : '',
    productStatus: product.status,
    inventoryItem: product.inventoryItem === true,
    sellable: product.sellable === true,
    minimumStock: inventoryStockRoundV12_(product.minimumStock),
    maximumStock: inventoryStockRoundV12_(product.maximumStock),
    physicalStock: totals.physicalStock,
    reservedStock: totals.reservedStock,
    availableStock: totals.availableStock,
    inTransitStock: totals.inTransitStock,
    availabilityStatus: inventoryStockQueryAvailabilityV18_(totals.physicalStock, totals.reservedStock, totals.availableStock, totals.inTransitStock),
    warehouseScopeId: String(warehouseId || '').trim().toUpperCase(),
    warehouseCount: warehouseRows.filter(function(row) {
      return number_(row.physicalStock) !== 0 || number_(row.reservedStock) !== 0 || number_(row.inTransitStock) !== 0 || !!row.stockId;
    }).length,
    warehouses: warehouseRows
  };
}



function inventoryStockQuerySortRowsV18_(rows) {
  return rows.sort(function(a, b) {
    const nameCompare = String(a.name || '').localeCompare(String(b.name || ''), 'es', { sensitivity: 'base' });
    if (nameCompare !== 0) return nameCompare;
    return String(a.sku || '').localeCompare(String(b.sku || ''), 'es', { sensitivity: 'base' });
  });
}



function getInventoryStockDetailView_(input) {
  const data = input || {};
  const productId = String(data.productId || '').trim().toUpperCase();
  if (!productId) throw new Error('PRODUCTO_ID es obligatorio.');
  const result = queryInventoryStock_(Object.assign({}, data, { productId: productId }));
  if (!result.rows.length) throw new Error('El producto indicado no existe o no está disponible para la consulta solicitada.');
  return {
    success: true,
    moduleVersion: CYP_INVENTORY_STOCK_QUERY_V18.MODULE_VERSION,
    scope: result.scope,
    product: result.rows[0]
  };
}

/* Wrappers públicos FASE 18. */


function getInventoryStockDetailView(input) {
  return getInventoryStockDetailView_(input || {});
}



function inventoryStockQueryHasForbiddenFinancialKeysV18_(value) {
  const forbidden = ['COST', 'COSTO', 'MARGIN', 'MARGEN', 'PROFIT', 'UTILIDAD', 'BENEFIT', 'BENEFICIO', 'CAPITAL', 'RAW_PRICE', 'PERCENTAGE', 'PORCENTAJE', 'BP_CODE', 'BP_VERSION'];
  function scan(node) {
    if (node == null) return false;
    if (Array.isArray(node)) return node.some(scan);
    if (typeof node !== 'object') return false;
    return Object.keys(node).some(function(key) {
      const normalized = inventoryStockQueryNormalizeTextV18_(key);
      if (forbidden.some(function(token) { return normalized.indexOf(token) !== -1; })) return true;
      return scan(node[key]);
    });
  }
  return scan(value);
}



function inventoryLowStockNormalizeV19_(value) {
  return normalizeHeader_(String(value == null ? '' : value));
}



function inventoryLowStockAuthorizeViewV19_(userId) {
  const context = getUserContext_(String(userId || '').trim().toUpperCase());
  if (!context || !context.user || !context.user.userId) throw new Error('Usuario no válido.');
  if (!context.permissions || context.permissions[CYP_INVENTORY_LOW_STOCK_V19.VIEW_PERMISSION] !== true) {
    throw new Error(
      'ACCESO DENEGADO. ' + context.user.name + ' (' + context.user.role +
      ') no posee el permiso ' + CYP_INVENTORY_LOW_STOCK_V19.VIEW_PERMISSION + '.'
    );
  }
  return context;
}



function inventoryLowStockAuthorizeConfigV19_(userId) {
  const context = getUserContext_(String(userId || '').trim().toUpperCase());
  if (!context || !context.user || !context.user.userId) throw new Error('Usuario no válido.');
  if (!context.permissions || context.permissions[CYP_INVENTORY_LOW_STOCK_V19.CONFIG_PERMISSION] !== true) {
    throw new Error(
      'ACCESO DENEGADO. ' + context.user.name + ' (' + context.user.role +
      ') no posee el permiso ' + CYP_INVENTORY_LOW_STOCK_V19.CONFIG_PERMISSION + '.'
    );
  }
  return context;
}



function inventoryLowStockConfigRowV19_() {
  const key = CYP_INVENTORY_LOW_STOCK_V19.CONFIG_KEY_CRITICAL_RATIO;
  return readSheetObjects_(CYP.SHEETS.BP_CONFIG).find(function(row) {
    return inventoryLowStockNormalizeV19_(firstValue_(row, ['CONFIG_KEY'], '')) === key;
  }) || null;
}



function inventoryLowStockEnsureConfigV19_() {
  let row = inventoryLowStockConfigRowV19_();
  if (row) return row;

  inventoryBpAppendByHeadersV2_(CYP.SHEETS.BP_CONFIG, {
    CONFIG_ID: 'BP-CFG-' + CYP_INVENTORY_LOW_STOCK_V19.CONFIG_KEY_CRITICAL_RATIO,
    CONFIG_KEY: CYP_INVENTORY_LOW_STOCK_V19.CONFIG_KEY_CRITICAL_RATIO,
    CONFIG_VALUE: CYP_INVENTORY_LOW_STOCK_V19.DEFAULT_CRITICAL_RATIO,
    DATA_TYPE: 'NUMBER',
    DESCRIPTION: 'Proporción del STOCK_MINIMO que define el límite superior de estado CRITICO. Ej.: 0.50 = 50%.',
    ACTIVE: true,
    UPDATED_AT: inventoryBpNowV2_(),
    UPDATED_BY: 'SYSTEM_F19'
  });

  row = inventoryLowStockConfigRowV19_();
  if (!row) throw new Error('No fue posible inicializar la configuración de existencias bajas.');
  return row;
}



function inventoryLowStockCriticalRatioV19_() {
  const row = inventoryLowStockEnsureConfigV19_();
  const ratio = number_(firstValue_(row, ['CONFIG_VALUE'], CYP_INVENTORY_LOW_STOCK_V19.DEFAULT_CRITICAL_RATIO));
  if (
    !isFinite(ratio) ||
    ratio < CYP_INVENTORY_LOW_STOCK_V19.MIN_CRITICAL_RATIO ||
    ratio > CYP_INVENTORY_LOW_STOCK_V19.MAX_CRITICAL_RATIO
  ) {
    throw new Error('INVENTORY_STOCK_CRITICAL_RATIO debe estar entre 0.01 y 0.99.');
  }
  return ratio;
}



function inventoryLowStockSettingsV19_(userId) {
  const context = inventoryLowStockAuthorizeViewV19_(userId);
  const ratio = inventoryLowStockCriticalRatioV19_();
  return {
    success: true,
    moduleVersion: CYP_INVENTORY_LOW_STOCK_V19.MODULE_VERSION,
    editable: !!(context.permissions && context.permissions[CYP_INVENTORY_LOW_STOCK_V19.CONFIG_PERMISSION] === true),
    rules: {
      exhaustedAvailableMax: 0,
      criticalRatioOfMinimum: ratio,
      lowThresholdSource: 'PRODUCTO.STOCK_MINIMO',
      overstockThresholdSource: 'PRODUCTO.STOCK_MAXIMO',
      exhaustedRuleEditable: false,
      criticalRatioEditable: true,
      productMinimumMaximumEditable: normalizeHeader_(context.user.role || '') === 'ADMIN'
    }
  };
}



function updateInventoryLowStockSettings_(input) {
  const data = input || {};
  const context = inventoryLowStockAuthorizeConfigV19_(data.userId);
  const ratio = Number(data.criticalRatio);
  const reason = String(data.reason || '').trim();

  if (!isFinite(ratio)) throw new Error('criticalRatio es obligatorio y debe ser numérico.');
  if (ratio < CYP_INVENTORY_LOW_STOCK_V19.MIN_CRITICAL_RATIO || ratio > CYP_INVENTORY_LOW_STOCK_V19.MAX_CRITICAL_RATIO) {
    throw new Error('criticalRatio debe estar entre 0.01 y 0.99.');
  }
  if (!reason) throw new Error('El motivo del cambio de umbral crítico es obligatorio.');

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    const row = inventoryLowStockEnsureConfigV19_();
    const oldValue = number_(firstValue_(row, ['CONFIG_VALUE'], CYP_INVENTORY_LOW_STOCK_V19.DEFAULT_CRITICAL_RATIO));
    inventoryCatalogUpdateRowV3_(CYP.SHEETS.BP_CONFIG, row._row, {
      CONFIG_VALUE: ratio,
      DATA_TYPE: 'NUMBER',
      ACTIVE: true,
      UPDATED_AT: inventoryBpNowV2_(),
      UPDATED_BY: context.user.userId
    });

    const auditId = writeAuditLog_({
      userId: context.user.userId,
      role: context.user.role,
      action: 'INVENTARIO_UMBRAL_CRITICO_ACTUALIZAR',
      entity: CYP.SHEETS.BP_CONFIG,
      entityId: CYP_INVENTORY_LOW_STOCK_V19.CONFIG_KEY_CRITICAL_RATIO,
      oldValue: String(oldValue),
      newValue: String(ratio),
      reason: reason,
      result: 'OK',
      detail: 'Actualización administrativa del porcentaje crítico de existencias bajas.'
    });

    return {
      success: true,
      moduleVersion: CYP_INVENTORY_LOW_STOCK_V19.MODULE_VERSION,
      criticalRatio: ratio,
      auditId: auditId
    };
  } finally {
    lock.releaseLock();
  }
}



function inventoryLowStockClassifyV19_(availableStock, minimumStock, maximumStock, criticalRatio) {
  const available = inventoryStockRoundV12_(availableStock);
  const minimum = Math.max(0, inventoryStockRoundV12_(minimumStock));
  const maximum = Math.max(0, inventoryStockRoundV12_(maximumStock));
  const ratio = Number(criticalRatio);
  const criticalLimit = inventoryStockRoundV12_(minimum * ratio);

  let status = CYP_INVENTORY_LOW_STOCK_V19.STATUS.NORMAL;
  if (available <= CYP_INVENTORY_LOW_STOCK_V19.EPSILON) {
    status = CYP_INVENTORY_LOW_STOCK_V19.STATUS.OUT;
  } else if (maximum > CYP_INVENTORY_LOW_STOCK_V19.EPSILON && available - maximum > CYP_INVENTORY_LOW_STOCK_V19.EPSILON) {
    status = CYP_INVENTORY_LOW_STOCK_V19.STATUS.OVERSTOCK;
  } else if (minimum > CYP_INVENTORY_LOW_STOCK_V19.EPSILON && available - criticalLimit <= CYP_INVENTORY_LOW_STOCK_V19.EPSILON) {
    status = CYP_INVENTORY_LOW_STOCK_V19.STATUS.CRITICAL;
  } else if (minimum > CYP_INVENTORY_LOW_STOCK_V19.EPSILON && available - minimum <= CYP_INVENTORY_LOW_STOCK_V19.EPSILON) {
    status = CYP_INVENTORY_LOW_STOCK_V19.STATUS.LOW;
  }

  return {
    status: status,
    availableStock: available,
    minimumStock: minimum,
    maximumStock: maximum,
    criticalRatio: ratio,
    criticalUpperLimit: criticalLimit,
    lowUpperLimit: minimum,
    overstockAbove: maximum > CYP_INVENTORY_LOW_STOCK_V19.EPSILON ? maximum : null
  };
}



function getInventoryLowStockSettings(input) {
  const data = input || {};
  return inventoryLowStockSettingsV19_(data.userId);
}



function updateInventoryLowStockSettings(input) {
  return updateInventoryLowStockSettings_(input || {});
}



function inventoryLowStockHasForbiddenFinancialKeysV19_(value) {
  return inventoryStockQueryHasForbiddenFinancialKeysV18_(value);
}



function inventoryKardexAuthorizeViewV20_(userId) {
  const context = getUserContext_(userId);
  if (!context || !context.user) throw new Error('Usuario no válido.');
  if (!context.permissions || context.permissions[CYP_INVENTORY_KARDEX_V20.VIEW_PERMISSION] !== true) {
    throw new Error('ACCESO DENEGADO: el usuario no posee el permiso ' + CYP_INVENTORY_KARDEX_V20.VIEW_PERMISSION + '.');
  }
  return {
    user: context.user,
    permissions: context.permissions,
    includeCost: context.permissions[CYP_INVENTORY_KARDEX_V20.COST_VIEW_PERMISSION] === true
  };
}



function inventoryKardexAuthorizeExportV20_(userId) {
  const context = getUserContext_(userId);
  if (!context || !context.user) throw new Error('Usuario no válido.');
  if (!context.permissions || context.permissions[CYP_INVENTORY_KARDEX_V20.EXPORT_PERMISSION] !== true) {
    throw new Error('ACCESO DENEGADO: el usuario no posee el permiso ' + CYP_INVENTORY_KARDEX_V20.EXPORT_PERMISSION + '.');
  }
  return {
    user: context.user,
    permissions: context.permissions,
    includeCost: context.permissions[CYP_INVENTORY_KARDEX_V20.COST_VIEW_PERMISSION] === true
  };
}



function inventoryKardexSheetTimeZoneV20_() {
  try {
    const tz = getCypSpreadsheet_().getSpreadsheetTimeZone();
    return String(tz || CYP.TZ || 'America/Santo_Domingo').trim();
  } catch (e) {
    return CYP.TZ || 'America/Santo_Domingo';
  }
}



function inventoryKardexDateOnlyV20_(value, fieldName, allowBlank) {
  const label = String(fieldName || 'FECHA').trim();
  if (value === null || value === undefined || String(value).trim() === '') {
    if (allowBlank === true) return '';
    throw new Error(label + ' es obligatoria.');
  }

  if (Object.prototype.toString.call(value) === '[object Date]') {
    if (isNaN(value.getTime())) throw new Error(label + ' inválida.');
    return Utilities.formatDate(value, inventoryKardexSheetTimeZoneV20_(), 'yyyy-MM-dd');
  }

  const text = String(value).trim();
  const direct = text.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (!direct) throw new Error(label + ' debe tener formato yyyy-MM-dd.');

  const y = Number(direct[1]);
  const m = Number(direct[2]);
  const d = Number(direct[3]);
  const check = new Date(Date.UTC(y, m - 1, d));
  if (check.getUTCFullYear() !== y || check.getUTCMonth() !== m - 1 || check.getUTCDate() !== d) {
    throw new Error(label + ' contiene una fecha inválida.');
  }
  return direct[1] + '-' + direct[2] + '-' + direct[3];
}



function inventoryKardexDateTimeTextV20_(value) {
  if (value === null || value === undefined || String(value).trim() === '') return '';
  if (Object.prototype.toString.call(value) === '[object Date]') {
    if (isNaN(value.getTime())) return '';
    return Utilities.formatDate(value, inventoryKardexSheetTimeZoneV20_(), 'yyyy-MM-dd HH:mm:ss');
  }
  return String(value).trim();
}



function inventoryKardexDirectionV20_(row) {
  const sign = number_(firstValue_(row, ['SIGNO'], 0));
  if (sign > 0) return 'ENTRADA';
  if (sign < 0) return 'SALIDA';
  return '';
}



function inventoryKardexMapsV20_() {
  const products = {};
  readSheetObjects_(CYP.SHEETS.INVENTORY_PRODUCTS).forEach(function(row) {
    const id = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase();
    if (id) products[id] = row;
  });

  const warehouses = {};
  readSheetObjects_(CYP.SHEETS.INVENTORY_WAREHOUSES).forEach(function(row) {
    const id = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase();
    if (id) warehouses[id] = row;
  });

  const lots = {};
  readSheetObjects_(CYP.SHEETS.INVENTORY_LOTS).forEach(function(row) {
    const id = String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase();
    if (id) lots[id] = row;
  });

  const reversalsByOriginal = {};
  inventoryMovementRowsV11_().forEach(function(row) {
    if (normalizeHeader_(firstValue_(row, ['TIPO_MOVIMIENTO'], '')) !== 'REVERSA') return;
    const originalId = String(firstValue_(row, ['MOVIMIENTO_ORIGEN_ID'], '')).trim().toUpperCase();
    if (originalId && !reversalsByOriginal[originalId]) reversalsByOriginal[originalId] = row;
  });

  return { products: products, warehouses: warehouses, lots: lots, reversalsByOriginal: reversalsByOriginal };
}



function inventoryKardexRowV20_(row, maps, includeCost) {
  const movementId = String(firstValue_(row, ['MOVIMIENTO_ID'], '')).trim();
  const productId = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const warehouseId = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase();
  const lotId = String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase();
  const product = maps.products[productId] || null;
  const warehouse = maps.warehouses[warehouseId] || null;
  const lot = lotId ? (maps.lots[lotId] || null) : null;
  const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
  const movementType = normalizeHeader_(firstValue_(row, ['TIPO_MOVIMIENTO'], ''));
  const reversalRow = maps.reversalsByOriginal[String(movementId || '').trim().toUpperCase()] || null;
  const originalMovementId = String(firstValue_(row, ['MOVIMIENTO_ORIGEN_ID'], '')).trim().toUpperCase();

  const out = {
    movementId: movementId,
    productId: productId,
    sku: product ? String(firstValue_(product, ['SKU'], '')).trim() : '',
    productName: product ? String(firstValue_(product, ['NOMBRE'], '')).trim() : '',
    warehouseId: warehouseId,
    warehouseCode: warehouse ? String(firstValue_(warehouse, ['CODIGO'], '')).trim() : '',
    warehouseName: warehouse ? String(firstValue_(warehouse, ['NOMBRE'], '')).trim() : '',
    lotId: lotId,
    supplierLotCode: lot ? String(firstValue_(lot, ['CODIGO_LOTE_PROVEEDOR'], '')).trim() : '',
    movementType: movementType,
    direction: inventoryKardexDirectionV20_(row),
    quantity: number_(firstValue_(row, ['CANTIDAD'], 0)),
    previousStock: number_(firstValue_(row, ['STOCK_ANTERIOR'], 0)),
    posteriorStock: number_(firstValue_(row, ['STOCK_POSTERIOR'], 0)),
    originType: String(firstValue_(row, ['ORIGEN_TIPO'], '')).trim(),
    originId: String(firstValue_(row, ['ORIGEN_ID'], '')).trim(),
    reference: String(firstValue_(row, ['REFERENCIA'], '')).trim(),
    status: status,
    reason: String(firstValue_(row, ['MOTIVO'], '')).trim(),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim(),
    commercialDate: inventoryKardexDateOnlyV20_(firstValue_(row, ['FECHA_COMERCIAL'], ''), 'FECHA_COMERCIAL', true),
    registeredAt: inventoryKardexDateTimeTextV20_(firstValue_(row, ['FECHA_HORA_REGISTRO'], '')),
    registeredBy: String(firstValue_(row, ['REGISTRADO_POR'], '')).trim(),
    isReversalMovement: movementType === 'REVERSA',
    originalMovementId: originalMovementId,
    wasReversed: status === 'REVERSADO',
    reversalMovementId: reversalRow ? String(firstValue_(reversalRow, ['MOVIMIENTO_ID'], '')).trim() : ''
  };

  if (includeCost === true) {
    out.unitCostSnapshot = number_(firstValue_(row, ['COSTO_UNITARIO_SNAPSHOT'], 0));
    out.totalCostSnapshot = number_(firstValue_(row, ['COSTO_TOTAL_SNAPSHOT'], 0));
  }

  return out;
}



function inventoryKardexNormalizeDirectionV20_(value) {
  const direction = normalizeHeader_(value || '');
  if (!direction) return '';
  if (CYP_INVENTORY_KARDEX_V20.DIRECTIONS.indexOf(direction) === -1) {
    throw new Error('DIRECCION inválida. Use ENTRADA o SALIDA.');
  }
  return direction;
}



function inventoryKardexNormalizeStatusV20_(value) {
  const status = normalizeHeader_(value || '');
  if (!status) return '';
  if (CYP_INVENTORY_KARDEX_V20.STATUSES.indexOf(status) === -1) {
    throw new Error('ESTADO inválido para Kardex.');
  }
  return status;
}



function inventoryKardexValidateFilterIdsV20_(data, maps) {
  const productId = String(data.productId || '').trim().toUpperCase();
  const warehouseId = String(data.warehouseId || '').trim().toUpperCase();
  const lotId = String(data.lotId || '').trim().toUpperCase();
  if (productId && !maps.products[productId]) throw new Error('El producto indicado no existe.');
  if (warehouseId && !maps.warehouses[warehouseId]) throw new Error('El almacén indicado no existe.');
  if (lotId && !maps.lots[lotId]) throw new Error('El lote indicado no existe.');
}



function inventoryKardexMatchesSearchV20_(item, search) {
  if (!search) return true;
  const haystack = [
    item.movementId, item.productId, item.sku, item.productName,
    item.warehouseId, item.warehouseCode, item.warehouseName,
    item.lotId, item.supplierLotCode, item.movementType, item.direction,
    item.originType, item.originId, item.reference, item.registeredBy,
    item.reason, item.observation, item.status, item.originalMovementId,
    item.reversalMovementId
  ].join(' ').toUpperCase();
  return haystack.indexOf(search) !== -1;
}



function inventoryKardexCsvEscapeV20_(value) {
  if (value === null || value === undefined) return '';
  const text = String(value);
  if (/[",\n\r]/.test(text)) return '"' + text.replace(/"/g, '""') + '"';
  return text;
}



function inventoryAdjustmentNormalizeTypeV21_(value) {
  const normalized = normalizeHeader_(value || '');
  const movementType = CYP_INVENTORY_ADJUSTMENTS_V21.TYPES[normalized];
  if (!movementType) {
    throw new Error('TIPO_AJUSTE inválido. Use POSITIVO o NEGATIVO.');
  }
  return movementType;
}



function inventoryAdjustmentRequiredTextV21_(value, label) {
  const text = String(value === null || value === undefined ? '' : value).trim();
  if (!text) throw new Error(String(label || 'CAMPO') + ' es obligatorio.');
  return text;
}



function inventoryAdjustmentReferenceV21_(input) {
  return String(
    input.evidenceReference ||
    input.reference ||
    input.evidenceUrl ||
    input.evidenceFileId ||
    ''
  ).trim();
}



function inventoryAdjustmentPublicV21_(movementResult) {
  const movement = movementResult && movementResult.movement ? movementResult.movement : {};
  return {
    success: movementResult && movementResult.success === true,
    idempotent: movementResult && movementResult.idempotent === true,
    movementId: String((movementResult && movementResult.movementId) || '').trim(),
    auditId: String((movementResult && movementResult.auditId) || '').trim(),
    adjustment: {
      adjustmentType: movement.movementType === 'AJUSTE_POSITIVO' ? 'POSITIVO' : 'NEGATIVO',
      movementType: movement.movementType || '',
      productId: movement.productId || '',
      warehouseId: movement.warehouseId || '',
      lotId: movement.lotId || '',
      quantity: number_(movement.quantity || 0),
      previousStock: number_(movement.previousStock || 0),
      posteriorStock: number_(movement.posteriorStock || 0),
      reason: movement.reason || '',
      observation: movement.observation || '',
      evidenceReference: movement.reference || '',
      commercialDate: movement.commercialDate || '',
      registeredAt: movement.registeredAt || '',
      registeredBy: movement.registeredBy || ''
    }
  };
}



function registerInventoryAdjustment_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del ajuste.');
  }

  const user = authorizeAction_(input.userId, CYP_INVENTORY_ADJUSTMENTS_V21.MUTATION_PERMISSION);
  const movementType = inventoryAdjustmentNormalizeTypeV21_(input.adjustmentType || input.type || input.movementType);
  const reason = inventoryAdjustmentRequiredTextV21_(input.reason, 'MOTIVO');
  const observation = inventoryAdjustmentRequiredTextV21_(input.observation, 'OBSERVACION');
  const idempotencyKey = inventoryAdjustmentRequiredTextV21_(input.idempotencyKey, 'CLAVE_IDEMPOTENCIA').toUpperCase();
  const quantity = inventoryMovementStrictPositiveV11_(input.quantity, 'CANTIDAD');
  const reference = inventoryAdjustmentReferenceV21_(input);

  // Validaciones explícitas de contexto antes de delegar al motor físico.
  const product = inventoryMovementProductV11_(input.productId);
  const warehouse = inventoryMovementWarehouseV11_(input.warehouseId, '');
  const productId = String(firstValue_(product, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const warehouseId = String(firstValue_(warehouse, ['ALMACEN_ID'], '')).trim().toUpperCase();

  const result = registerInventoryMovement_({
    userId: user.userId,
    productId: productId,
    warehouseId: warehouseId,
    lotId: String(input.lotId || '').trim().toUpperCase(),
    movementType: movementType,
    quantity: quantity,
    originType: 'AJUSTE_INVENTARIO',
    originId: String(input.originId || '').trim(),
    reference: reference,
    idempotencyKey: idempotencyKey,
    reason: reason,
    observation: observation,
    commercialDate: String(input.commercialDate || '').trim(),
    unitCostSnapshot: input.unitCostSnapshot
  });

  return inventoryAdjustmentPublicV21_(result);
}



function registerInventoryAdjustment(input) {
  return registerInventoryAdjustment_(input || {});
}



function inventoryReturnWriteoffOperationV22_(value) {
  const normalized = normalizeHeader_(value);
  const op = CYP_INVENTORY_RETURNS_WRITEOFFS_V22.OPERATIONS[normalized];
  if (!op) {
    throw new Error('TIPO_OPERACION inválido. Use DEVOLUCION_CLIENTE, DEVOLUCION_PROVEEDOR, PRODUCTO_DEFECTUOSO, DANO, PERDIDA, VENCIMIENTO o BAJA_ADMINISTRATIVA.');
  }
  return { code: normalized, definition: op };
}



function inventoryReturnWriteoffValidateLotV22_(productRow, lotId, movementType, sign, quantity) {
  const controlsLot = booleanValue_(firstValue_(productRow, ['CONTROL_LOTE'], false));
  const id = String(lotId || '').trim().toUpperCase();

  if (controlsLot && !id) {
    throw new Error('LOTE_ID es obligatorio para productos con CONTROL_LOTE activo.');
  }
  if (!controlsLot && id) {
    throw new Error('No se puede indicar LOTE_ID en un producto sin CONTROL_LOTE activo.');
  }
  if (!id) return null;

  const lot = inventoryLotFindByIdV14_(id);
  if (!lot) throw new Error('El lote indicado no existe.');
  const productId = String(firstValue_(productRow, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  if (String(firstValue_(lot, ['PRODUCTO_ID'], '')).trim().toUpperCase() !== productId) {
    throw new Error('El lote indicado no pertenece al producto.');
  }

  // Para entradas por devolución de cliente se conserva la validación ordinaria.
  // Para salidas por devolución/baja se permite retirar mercancía aun si el lote
  // está BLOQUEADO o VENCIDO, siempre respetando su cantidad física disponible.
  if (Number(sign) > 0) {
    return inventoryLotValidateForMovementV14_(productRow, id, movementType, sign, quantity);
  }

  const current = inventoryLotBalanceFromMovementsV14_(id);
  if (current + 0.000001 < Number(quantity)) {
    throw new Error('Cantidad insuficiente en el lote indicado.');
  }
  return { lotId: id, lot: lot, movementType: movementType };
}



function inventoryReturnWriteoffPublicV22_(operation, result, input) {
  return {
    success: result.success === true,
    idempotent: result.idempotent === true,
    operationType: operation.code,
    stockEffect: operation.definition.stockEffect,
    movementId: result.movementId,
    auditId: result.auditId || '',
    movement: result.movement,
    sourceReference: String(input.sourceReference || '').trim(),
    evidenceReference: String(input.evidenceReference || '').trim()
  };
}



function registerInventoryReturnOrWriteoff_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la devolución o baja.');
  }

  const user = authorizeAction_(input.userId, CYP_INVENTORY_RETURNS_WRITEOFFS_V22.MUTATION_PERMISSION);
  const operation = inventoryReturnWriteoffOperationV22_(input.operationType || input.type);
  const quantity = inventoryMovementStrictPositiveV11_(input.quantity, 'CANTIDAD');
  const reason = String(input.reason || '').trim();
  const observation = String(input.observation || '').trim();
  const sourceReference = String(input.sourceReference || '').trim();
  const evidenceReference = String(input.evidenceReference || '').trim();
  const idempotencyKey = String(input.idempotencyKey || '').trim().toUpperCase();

  if (!reason) throw new Error('MOTIVO es obligatorio.');
  if (!observation) throw new Error('OBSERVACION es obligatoria.');
  if (!idempotencyKey) throw new Error('CLAVE_IDEMPOTENCIA es obligatoria.');
  if (operation.definition.sourceReferenceRequired && !sourceReference) {
    throw new Error('REFERENCIA_DOCUMENTAL es obligatoria para devoluciones.');
  }
  if (operation.definition.evidenceRequired && !evidenceReference) {
    throw new Error('EVIDENCIA es obligatoria para este tipo de baja.');
  }

  const originId = String(input.originId || sourceReference || evidenceReference || (operation.code + '-' + idempotencyKey)).trim();
  const referenceParts = [];
  if (sourceReference) referenceParts.push('DOC=' + sourceReference);
  if (evidenceReference) referenceParts.push('EVID=' + evidenceReference);
  if (input.reference) referenceParts.push(String(input.reference).trim());

  const movementResult = registerInventoryMovement_({
    userId: user.userId,
    productId: input.productId,
    warehouseId: input.warehouseId,
    lotId: input.lotId,
    movementType: operation.definition.movementType,
    quantity: quantity,
    unitCostSnapshot: input.unitCostSnapshot,
    originType: operation.code,
    originId: originId,
    reference: referenceParts.join(' | '),
    idempotencyKey: idempotencyKey,
    reason: reason,
    observation: observation,
    commercialDate: input.commercialDate,
    returnWriteoffControlled: true
  });

  return inventoryReturnWriteoffPublicV22_(operation, movementResult, {
    sourceReference: sourceReference,
    evidenceReference: evidenceReference
  });
}



function registerInventoryReturnOrWriteoff(input) {
  return registerInventoryReturnOrWriteoff_(input || {});
}



function getInventoryReturnWriteoffRules(input) {
  const data = input || {};
  authorizeAction_(data.userId, 'INVENTARIO_KARDEX_VER');
  return {
    moduleVersion: CYP_INVENTORY_RETURNS_WRITEOFFS_V22.MODULE_VERSION,
    mutationPermission: CYP_INVENTORY_RETURNS_WRITEOFFS_V22.MUTATION_PERMISSION,
    operations: Object.keys(CYP_INVENTORY_RETURNS_WRITEOFFS_V22.OPERATIONS).map(function(code) {
      const d = CYP_INVENTORY_RETURNS_WRITEOFFS_V22.OPERATIONS[code];
      return {
        operationType: code,
        movementType: d.movementType,
        stockEffect: d.stockEffect,
        sourceReferenceRequired: d.sourceReferenceRequired,
        evidenceRequired: d.evidenceRequired
      };
    })
  };
}



function inventoryReservationNowV23_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryReservationRoundV23_(value) {
  return Math.round((number_(value) + Number.EPSILON) * 1000000) / 1000000;
}



function inventoryReservationGenerateIdV23_() {
  return inventoryCatalogGenerateIdV3_('RSV-');
}



function inventoryReservationEnsureSheetV23_() {
  return inventoryBpEnsureSheetSchemaV2_({
    name: CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
    headers: CYP_INVENTORY_RESERVATIONS_V23.HEADERS
  });
}



function inventoryReservationEnsurePermissionV23_() {
  const structure = getSheetHeaderMap_(CYP.SHEETS.PERMISSIONS);
  ['PERMISO','VENDEDOR','LIDER','ADMIN'].forEach(function(header) {
    if (!structure.map[header]) {
      throw new Error('INVENTORY_RESERVATION_PERMISSION_SCHEMA_INVALID:' + header);
    }
  });

  const permission = CYP_INVENTORY_RESERVATIONS_V23.PERMISSION;
  const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS).some(function(row) {
    return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === permission;
  });

  if (!exists) {
    inventoryBpAppendByHeadersV2_(CYP.SHEETS.PERMISSIONS, {
      PERMISO: permission,
      VENDEDOR: true,
      LIDER: true,
      ADMIN: true
    });
  }

  return true;
}



function inventoryReservationEnsureInfrastructureV23_() {
  const sheet = inventoryReservationEnsureSheetV23_();
  inventoryReservationEnsurePermissionV23_();
  return {
    sheetName: CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
    sheetCreated: sheet.created === true,
    permission: CYP_INVENTORY_RESERVATIONS_V23.PERMISSION,
    permissionReady: true
  };
}



function inventoryReservationRowsV23_() {
  inventoryReservationEnsureSheetV23_();
  return readSheetObjects_(CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME);
}



function inventoryReservationFindByIdV23_(reservationId) {
  const id = String(reservationId || '').trim().toUpperCase();
  if (!id) return null;
  return inventoryReservationRowsV23_().find(function(row) {
    return String(firstValue_(row, ['RESERVA_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function inventoryReservationFindByIdempotencyV23_(key) {
  const normalized = String(key || '').trim().toUpperCase();
  if (!normalized) return null;
  return inventoryReservationRowsV23_().find(function(row) {
    return String(firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')).trim().toUpperCase() === normalized;
  }) || null;
}



function inventoryReservationOriginTypeV23_(value) {
  const type = normalizeHeader_(value || '');
  if (CYP_INVENTORY_RESERVATIONS_V23.ORIGIN_TYPES.indexOf(type) === -1) {
    throw new Error('ORIGEN_TIPO inválido. Use COTIZACION, PEDIDO, VENTA, FINANCIAMIENTO o APARTADO.');
  }
  return type;
}



function inventoryReservationParseDateTimeV23_(value) {
  if (value === null || value === undefined || String(value).trim() === '') return null;

  if (value instanceof Date && !isNaN(value.getTime())) {
    const sheetTimeZone = getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ;
    const wallClock = Utilities.formatDate(value, sheetTimeZone, 'yyyy-MM-dd HH:mm:ss');
    const parsedDate = Utilities.parseDate(wallClock, CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
    if (parsedDate && !isNaN(parsedDate.getTime())) return parsedDate;
  }

  const text = String(value || '').trim();

  try {
    const parsed = Utilities.parseDate(text, CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
    if (parsed && !isNaN(parsed.getTime())) return parsed;
  } catch (ignored) {}

  throw new Error('EXPIRA_EN no contiene una fecha/hora válida.');
}



function inventoryReservationFormatDateTimeV23_(date) {
  return Utilities.formatDate(date, CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryReservationPublicV23_(row) {
  if (!row) return null;
  return {
    reservationId: String(firstValue_(row, ['RESERVA_ID'], '')).trim(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim(),
    warehouseId: String(firstValue_(row, ['ALMACEN_ID'], '')).trim(),
    lotId: String(firstValue_(row, ['LOTE_ID'], '')).trim(),
    quantity: inventoryReservationRoundV23_(firstValue_(row, ['CANTIDAD'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    originType: normalizeHeader_(firstValue_(row, ['ORIGEN_TIPO'], '')),
    originId: String(firstValue_(row, ['ORIGEN_ID'], '')).trim(),
    customerId: String(firstValue_(row, ['CLIENTE_ID'], '')).trim(),
    sellerId: String(firstValue_(row, ['VENDEDOR_ID'], '')).trim(),
    expiresAt: String(firstValue_(row, ['EXPIRA_EN'], '')).trim(),
    createdAt: String(firstValue_(row, ['CREADO_EN'], '')).trim(),
    createdBy: String(firstValue_(row, ['CREADO_POR'], '')).trim(),
    updatedAt: String(firstValue_(row, ['ACTUALIZADO_EN'], '')).trim(),
    updatedBy: String(firstValue_(row, ['ACTUALIZADO_POR'], '')).trim(),
    releasedAt: String(firstValue_(row, ['LIBERADO_EN'], '')).trim(),
    releasedBy: String(firstValue_(row, ['LIBERADO_POR'], '')).trim(),
    consumedAt: String(firstValue_(row, ['CONSUMIDO_EN'], '')).trim(),
    consumedBy: String(firstValue_(row, ['CONSUMIDO_POR'], '')).trim(),
    expiredAt: String(firstValue_(row, ['EXPIRADO_EN'], '')).trim(),
    reason: String(firstValue_(row, ['MOTIVO'], '')).trim(),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim()
  };
}



function inventoryReservationAuthorizeV23_(userId) {
  inventoryReservationEnsureInfrastructureV23_();
  const context = getUserContext_(userId);
  const user = context.user;
  if (!context.permissions[CYP_INVENTORY_RESERVATIONS_V23.PERMISSION]) {
    throw new Error(
      'ACCESO DENEGADO. ' + user.name + ' (' + user.role + ') no posee el permiso ' +
      CYP_INVENTORY_RESERVATIONS_V23.PERMISSION + '.'
    );
  }
  return { user: user, permissions: context.permissions };
}



function inventoryReservationSellerIdV23_(authorization, requestedSellerId) {
  const user = authorization.user;
  if (user.role === CYP_ROLES.VENDEDOR) {
    if (!user.sellerId) throw new Error('El usuario vendedor no tiene VENDEDOR_ID asociado.');
    return String(user.sellerId).trim().toUpperCase();
  }
  return String(requestedSellerId || '').trim().toUpperCase();
}



function inventoryReservationValidateScopeV23_(authorization, row) {
  if (!row) throw new Error('La reserva indicada no existe.');
  if (authorization.user.role !== CYP_ROLES.VENDEDOR) return true;
  const sellerId = String(firstValue_(row, ['VENDEDOR_ID'], '')).trim().toUpperCase();
  if (!sellerId || sellerId !== String(authorization.user.sellerId || '').trim().toUpperCase()) {
    throw new Error('ACCESO DENEGADO. El vendedor solo puede operar sus propias reservas.');
  }
  return true;
}



function inventoryReservationValidateLotV23_(productRow, lotId) {
  const controlsLot = booleanValue_(firstValue_(productRow, ['CONTROL_LOTE'], false));
  const id = String(lotId || '').trim().toUpperCase();
  if (controlsLot && !id) throw new Error('LOTE_ID es obligatorio para productos con CONTROL_LOTE activo.');
  if (!controlsLot && id) throw new Error('No se puede indicar LOTE_ID en un producto sin CONTROL_LOTE activo.');
  if (!id) return '';

  const lot = inventoryLotFindByIdV14_(id);
  if (!lot) throw new Error('El lote indicado no existe.');
  const productId = String(firstValue_(productRow, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  if (String(firstValue_(lot, ['PRODUCTO_ID'], '')).trim().toUpperCase() !== productId) {
    throw new Error('El lote indicado no pertenece al producto.');
  }
  const state = normalizeHeader_(firstValue_(lot, ['ESTADO'], ''));
  if (state !== 'ACTIVO') throw new Error('El lote indicado no está ACTIVO y no puede reservarse.');
  return id;
}



function inventoryReservationCurrentStockV23_(productId, warehouseId) {
  const row = inventoryStockFindPairV12_(productId, warehouseId);
  if (!row) {
    return { row: null, physical: 0, reserved: 0, available: 0, inTransit: 0 };
  }
  return {
    row: row,
    physical: inventoryReservationRoundV23_(firstValue_(row, ['STOCK_FISICO'], 0)),
    reserved: inventoryReservationRoundV23_(firstValue_(row, ['STOCK_RESERVADO'], 0)),
    available: inventoryReservationRoundV23_(firstValue_(row, ['STOCK_DISPONIBLE'], 0)),
    inTransit: inventoryReservationRoundV23_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0))
  };
}



function inventoryReservationApplyReservedDeltaV23_(productId, warehouseId, delta) {
  const stock = inventoryReservationCurrentStockV23_(productId, warehouseId);
  const nextReserved = inventoryReservationRoundV23_(stock.reserved + number_(delta));
  if (nextReserved < -CYP_INVENTORY_RESERVATIONS_V23.EPSILON) {
    throw new Error('STOCK_RESERVADO no puede quedar negativo.');
  }
  if (nextReserved > stock.physical + CYP_INVENTORY_RESERVATIONS_V23.EPSILON) {
    throw new Error('Stock disponible insuficiente para completar la reserva.');
  }
  return inventoryStockSetOperationalBucketsV12_(
    productId,
    warehouseId,
    Math.max(0, nextReserved),
    stock.inTransit
  );
}



function createInventoryReservation_(input) {
  if (!input || typeof input !== 'object') throw new Error('Debe suministrarse la información de la reserva.');
  const authorization = inventoryReservationAuthorizeV23_(input.userId);
  const user = authorization.user;
  const quantity = inventoryMovementStrictPositiveV11_(input.quantity, 'CANTIDAD');
  const product = inventoryMovementProductV11_(input.productId);
  const warehouse = inventoryMovementWarehouseV11_(input.warehouseId, 'PERMITE_VENTA');
  const productId = String(firstValue_(product, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const warehouseId = String(firstValue_(warehouse, ['ALMACEN_ID'], '')).trim().toUpperCase();
  const lotId = inventoryReservationValidateLotV23_(product, input.lotId);
  const originType = inventoryReservationOriginTypeV23_(input.originType);
  const originId = String(input.originId || '').trim();
  const idempotencyKey = String(input.idempotencyKey || '').trim().toUpperCase();
  const sellerId = inventoryReservationSellerIdV23_(authorization, input.sellerId);
  const customerId = String(input.customerId || '').trim();
  const observation = String(input.observation || '').trim();

  if (!originId) throw new Error('ORIGEN_ID es obligatorio para asociar la reserva al documento comercial.');
  if (!idempotencyKey) throw new Error('CLAVE_IDEMPOTENCIA es obligatoria.');

  let expiresAt = '';
  const expiration = inventoryReservationParseDateTimeV23_(input.expiresAt);
  if (expiration) {
    if (expiration.getTime() <= new Date().getTime()) {
      throw new Error('EXPIRA_EN debe ser una fecha/hora futura al crear la reserva.');
    }
    expiresAt = inventoryReservationFormatDateTimeV23_(expiration);
  }

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    const existing = inventoryReservationFindByIdempotencyV23_(idempotencyKey);
    if (existing) {
      const same =
        String(firstValue_(existing, ['PRODUCTO_ID'], '')).trim().toUpperCase() === productId &&
        String(firstValue_(existing, ['ALMACEN_ID'], '')).trim().toUpperCase() === warehouseId &&
        String(firstValue_(existing, ['LOTE_ID'], '')).trim().toUpperCase() === lotId &&
        Math.abs(number_(firstValue_(existing, ['CANTIDAD'], 0)) - quantity) <= CYP_INVENTORY_RESERVATIONS_V23.EPSILON &&
        normalizeHeader_(firstValue_(existing, ['ORIGEN_TIPO'], '')) === originType &&
        String(firstValue_(existing, ['ORIGEN_ID'], '')).trim() === originId;
      if (!same) throw new Error('CLAVE_IDEMPOTENCIA ya utilizada con datos distintos.');
      inventoryReservationValidateScopeV23_(authorization, existing);
      return { success: true, idempotent: true, reservationId: String(firstValue_(existing, ['RESERVA_ID'], '')).trim(), reservation: inventoryReservationPublicV23_(existing) };
    }

    const stockBefore = inventoryReservationCurrentStockV23_(productId, warehouseId);
    if (stockBefore.available + CYP_INVENTORY_RESERVATIONS_V23.EPSILON < quantity) {
      throw new Error('Stock disponible insuficiente para completar la reserva.');
    }

    const reservationId = inventoryReservationGenerateIdV23_();
    const now = inventoryReservationNowV23_();
    const record = {
      RESERVA_ID: reservationId,
      PRODUCTO_ID: productId,
      ALMACEN_ID: warehouseId,
      LOTE_ID: lotId,
      CANTIDAD: quantity,
      ESTADO: CYP_INVENTORY_RESERVATIONS_V23.STATUS.ACTIVE,
      ORIGEN_TIPO: originType,
      ORIGEN_ID: originId,
      CLIENTE_ID: customerId,
      VENDEDOR_ID: sellerId,
      CLAVE_IDEMPOTENCIA: idempotencyKey,
      EXPIRA_EN: expiresAt,
      CREADO_EN: now,
      CREADO_POR: user.userId,
      ACTUALIZADO_EN: now,
      ACTUALIZADO_POR: user.userId,
      LIBERADO_EN: '', LIBERADO_POR: '', CONSUMIDO_EN: '', CONSUMIDO_POR: '', EXPIRADO_EN: '',
      MOTIVO: '',
      OBSERVACION: observation
    };

    inventoryCatalogAppendV3_(CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME, record);
    try {
      inventoryReservationApplyReservedDeltaV23_(productId, warehouseId, quantity);
    } catch (bucketError) {
      inventoryCatalogDeleteSyntheticRowsV3_(CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME, 'RESERVA_ID', [reservationId]);
      throw bucketError;
    }

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'INVENTARIO_RESERVA_CREAR',
      entity: CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
      entityId: reservationId,
      oldValue: '',
      newValue: JSON.stringify(record),
      reason: '',
      result: 'OK',
      detail: 'Reserva creada. STOCK_FISICO permanece intacto; aumenta STOCK_RESERVADO.'
    });

    return { success: true, idempotent: false, reservationId: reservationId, auditId: auditId, reservation: inventoryReservationPublicV23_(inventoryReservationFindByIdV23_(reservationId)) };
  } finally {
    lock.releaseLock();
  }
}



function inventoryReservationFinalizeV23_(input, targetStatus) {
  if (!input || typeof input !== 'object') throw new Error('Debe suministrarse la información de la reserva.');
  const authorization = inventoryReservationAuthorizeV23_(input.userId);
  const user = authorization.user;
  const reservationId = String(input.reservationId || '').trim().toUpperCase();
  const reason = String(input.reason || '').trim();
  const observation = String(input.observation || '').trim();
  if (!reservationId) throw new Error('RESERVA_ID es obligatorio.');
  if (!reason) throw new Error('MOTIVO es obligatorio.');

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    const row = inventoryReservationFindByIdV23_(reservationId);
    inventoryReservationValidateScopeV23_(authorization, row);
    const currentStatus = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));

    if (currentStatus === targetStatus) {
      return { success: true, idempotent: true, reservationId: reservationId, reservation: inventoryReservationPublicV23_(row) };
    }
    if (currentStatus !== CYP_INVENTORY_RESERVATIONS_V23.STATUS.ACTIVE) {
      throw new Error('Solo una reserva ACTIVA puede cambiar de estado. Estado actual: ' + currentStatus + '.');
    }

    if (targetStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.CONSUMED) {
      const consumptionReference = String(input.consumptionReference || '').trim();
      if (!consumptionReference) throw new Error('CONSUMPTION_REFERENCE es obligatoria para consumir una reserva.');
    }

    const productId = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase();
    const warehouseId = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase();
    const quantity = number_(firstValue_(row, ['CANTIDAD'], 0));
    const stockBefore = inventoryReservationCurrentStockV23_(productId, warehouseId);
    if (stockBefore.reserved + CYP_INVENTORY_RESERVATIONS_V23.EPSILON < quantity) {
      throw new Error('Inconsistencia: STOCK_RESERVADO es menor que la reserva activa.');
    }

    const now = inventoryReservationNowV23_();
    const patch = {
      ESTADO: targetStatus,
      ACTUALIZADO_EN: now,
      ACTUALIZADO_POR: user.userId,
      MOTIVO: reason,
      OBSERVACION: observation
    };
    if (targetStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.RELEASED) {
      patch.LIBERADO_EN = now;
      patch.LIBERADO_POR = user.userId;
    }
    if (targetStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.CONSUMED) {
      patch.CONSUMIDO_EN = now;
      patch.CONSUMIDO_POR = user.userId;
      const ref = String(input.consumptionReference || '').trim();
      patch.OBSERVACION = [observation, ref ? ('CONSUMPTION_REFERENCE=' + ref) : ''].filter(Boolean).join(' | ');
    }
    if (targetStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.EXPIRED) {
      patch.EXPIRADO_EN = now;
    }

    inventoryCatalogUpdateRowV3_(CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME, row._row, patch);
    try {
      inventoryReservationApplyReservedDeltaV23_(productId, warehouseId, -quantity);
    } catch (bucketError) {
      inventoryCatalogUpdateRowV3_(CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME, row._row, {
        ESTADO: currentStatus,
        ACTUALIZADO_EN: firstValue_(row, ['ACTUALIZADO_EN'], ''),
        ACTUALIZADO_POR: firstValue_(row, ['ACTUALIZADO_POR'], ''),
        LIBERADO_EN: firstValue_(row, ['LIBERADO_EN'], ''),
        LIBERADO_POR: firstValue_(row, ['LIBERADO_POR'], ''),
        CONSUMIDO_EN: firstValue_(row, ['CONSUMIDO_EN'], ''),
        CONSUMIDO_POR: firstValue_(row, ['CONSUMIDO_POR'], ''),
        EXPIRADO_EN: firstValue_(row, ['EXPIRADO_EN'], ''),
        MOTIVO: firstValue_(row, ['MOTIVO'], ''),
        OBSERVACION: firstValue_(row, ['OBSERVACION'], '')
      });
      throw bucketError;
    }

    /*
     * F35.5:
     * LIBERADA / EXPIRADA devuelven cualquier serial FIFO vinculado a
     * DISPONIBLE, preservando ORDEN_FIFO original.
     * CONSUMIDA no libera el serial: queda reservado para el handoff de
     * salida física/factura que se completa en fases posteriores.
     */
    if (
      targetStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.RELEASED ||
      targetStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.EXPIRED
    ) {
      try {
        orderFifoReleaseSerialsV355_(
          reservationId,
          user.userId,
          targetStatus,
          reason
        );
      } catch (serialError) {
        /*
         * Rollback lógico completo: restaurar bucket y reserva si el serial
         * no pudo liberarse. No se deja una reserva finalizada con serial
         * todavía comprometido.
         */
        inventoryReservationApplyReservedDeltaV23_(
          productId,
          warehouseId,
          quantity
        );

        inventoryCatalogUpdateRowV3_(
          CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
          row._row,
          {
            ESTADO: currentStatus,
            ACTUALIZADO_EN: firstValue_(row, ['ACTUALIZADO_EN'], ''),
            ACTUALIZADO_POR: firstValue_(row, ['ACTUALIZADO_POR'], ''),
            LIBERADO_EN: firstValue_(row, ['LIBERADO_EN'], ''),
            LIBERADO_POR: firstValue_(row, ['LIBERADO_POR'], ''),
            CONSUMIDO_EN: firstValue_(row, ['CONSUMIDO_EN'], ''),
            CONSUMIDO_POR: firstValue_(row, ['CONSUMIDO_POR'], ''),
            EXPIRADO_EN: firstValue_(row, ['EXPIRADO_EN'], ''),
            MOTIVO: firstValue_(row, ['MOTIVO'], ''),
            OBSERVACION: firstValue_(row, ['OBSERVACION'], '')
          }
        );

        throw serialError;
      }
    }

    const updated = inventoryReservationFindByIdV23_(reservationId);
    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: targetStatus === 'LIBERADA' ? 'INVENTARIO_RESERVA_LIBERAR' : targetStatus === 'CONSUMIDA' ? 'INVENTARIO_RESERVA_CONSUMIR' : 'INVENTARIO_RESERVA_EXPIRAR',
      entity: CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
      entityId: reservationId,
      oldValue: JSON.stringify(inventoryReservationPublicV23_(row)),
      newValue: JSON.stringify(inventoryReservationPublicV23_(updated)),
      reason: reason,
      result: 'OK',
      detail: 'Reserva finalizada sin modificar STOCK_FISICO.'
    });

    return { success: true, idempotent: false, reservationId: reservationId, auditId: auditId, reservation: inventoryReservationPublicV23_(updated) };
  } finally {
    lock.releaseLock();
  }
}



function getInventoryReservation_(input) {
  const data = input || {};
  const authorization = inventoryReservationAuthorizeV23_(data.userId);
  const row = inventoryReservationFindByIdV23_(data.reservationId);
  inventoryReservationValidateScopeV23_(authorization, row);
  return inventoryReservationPublicV23_(row);
}



function createInventoryReservation(input) { return createInventoryReservation_(input || {}); }


function getInventoryReservation(input) { return getInventoryReservation_(input || {}); }


function quoteApartadoEarlyPayoff_(input) {
  const data = input || {};
  const authorization = apartadosA3Authorize_(data.userId, 'APARTADOS_VER');
  const apartadoRow = apartadosA3FindById_(data.apartadoId);
  if (!apartadoRow) throw new Error('El apartado indicado no existe.');
  apartadosA3ValidateScope_(authorization, apartadoRow);

  const state = normalizeHeader_(firstValue_(apartadoRow, ['ESTADO'], ''));
  if (state !== CYP_APARTADOS_A8.ACTIVE_STATE && state !== CYP_APARTADOS_A8.PAID_STATE) {
    throw new Error('Solo un apartado ACTIVO o SALDADO puede consultarse para liquidación.');
  }

  const principalOutstanding = apartadosA2Money_(firstValue_(apartadoRow, ['SALDO_CAPITAL'], 0));
  const context = apartadosA8CurrentPayoffContext_(apartadoRow);

  const amount = state === CYP_APARTADOS_A8.PAID_STATE
    ? 0
    : apartadosA2Money_(principalOutstanding + context.pendingInterest);

  return {
    success: true,
    moduleVersion: CYP_APARTADOS_A8.MODULE_VERSION,
    apartadoId: String(firstValue_(apartadoRow, ['APARTADO_ID'], '')).trim(),
    state: state,
    principalOutstanding: principalOutstanding,
    currentInstallmentId: context.installmentId,
    currentInstallmentNumber: context.installmentNumber,
    consumedInterestPending: context.pendingInterest,
    futureUnearnedInterest: 0,
    earlyPayoffPenalty: 0,
    payoffAmount: amount
  };
}

