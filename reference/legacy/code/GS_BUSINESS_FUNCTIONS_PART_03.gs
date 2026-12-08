/* Reference only: extracted named functions from CYP Legacy GS. Not deployable as-is. No authorization to connect to production. */

function inventoryLotRequireSupplierV14_(supplierId) {
  const id = String(supplierId || '').trim().toUpperCase();
  if (!id) return null;
  const row = inventoryCatalogFindByIdV3_(CYP.SHEETS.SUPPLIERS, 'PROVEEDOR_ID', id);
  if (!row) throw new Error('El proveedor indicado no existe.');
  if (normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== 'ACTIVO') {
    throw new Error('El proveedor indicado no está activo.');
  }
  return row;
}



function inventoryLotRequireOptionalReferenceV14_(sheetName, idHeader, value, label) {
  const id = String(value || '').trim().toUpperCase();
  if (!id) return null;
  const row = inventoryCatalogFindByIdV3_(sheetName, idHeader, id);
  if (!row) throw new Error((label || idHeader) + ' indicado no existe.');
  return row;
}



function inventoryLotEffectiveStatusV14_(row) {
  if (!row) return '';
  const stored = normalizeHeader_(firstValue_(row, ['ESTADO'], 'ACTIVO'));
  if (stored === CYP_INVENTORY_LOTS_V14.STATUS.BLOCKED) return stored;
  const expiry = String(firstValue_(row, ['FECHA_VENCIMIENTO'], '')).trim();
  if (expiry && expiry < inventoryLotTodayV14_()) return CYP_INVENTORY_LOTS_V14.STATUS.EXPIRED;
  const current = number_(firstValue_(row, ['CANTIDAD_ACTUAL'], 0));
  return current <= 0
    ? CYP_INVENTORY_LOTS_V14.STATUS.DEPLETED
    : CYP_INVENTORY_LOTS_V14.STATUS.ACTIVE;
}



function inventoryLotPublicV14_(row, includeCost) {
  if (!row) return null;
  const out = {
    lotId: String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase(),
    supplierId: String(firstValue_(row, ['PROVEEDOR_ID'], '')).trim().toUpperCase(),
    purchaseId: String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase(),
    receiptId: String(firstValue_(row, ['RECEPCION_ID'], '')).trim().toUpperCase(),
    supplierLotCode: String(firstValue_(row, ['CODIGO_LOTE_PROVEEDOR'], '')).trim(),
    receivedDate: String(firstValue_(row, ['FECHA_RECEPCION'], '')).trim(),
    expirationDate: String(firstValue_(row, ['FECHA_VENCIMIENTO'], '')).trim(),
    initialQuantity: number_(firstValue_(row, ['CANTIDAD_INICIAL'], 0)),
    currentQuantity: number_(firstValue_(row, ['CANTIDAD_ACTUAL'], 0)),
    status: inventoryLotEffectiveStatusV14_(row),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: String(firstValue_(row, ['CREADO_POR'], '')).trim().toUpperCase(),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], '')
  };
  if (includeCost === true) {
    out.unitCost = number_(firstValue_(row, ['COSTO_UNITARIO'], 0));
  }
  return out;
}



function inventoryLotBalanceFromMovementsV14_(lotId) {
  const id = String(lotId || '').trim().toUpperCase();
  return Math.round((inventoryMovementRowsV11_().reduce(function(total, row) {
    if (String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase() !== id) return total;
    const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
    if (!['APLICADO', 'REVERSADO'].includes(status)) return total;
    return total + (number_(firstValue_(row, ['CANTIDAD'], 0)) * number_(firstValue_(row, ['SIGNO'], 0)));
  }, 0) + Number.EPSILON) * 1000000) / 1000000;
}



function inventoryLotMovementRowsV14_(lotId) {
  const id = String(lotId || '').trim().toUpperCase();
  return inventoryMovementRowsV11_().filter(function(row) {
    return String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase() === id;
  });
}



function inventoryLotSyncFromMovementsV14_(lotId, lastMovementId) {
  const row = inventoryLotFindByIdV14_(lotId);
  if (!row) throw new Error('El lote indicado no existe.');
  const balance = inventoryLotBalanceFromMovementsV14_(lotId);
  if (balance < -0.000001) throw new Error('La operación produciría cantidad negativa en el lote.');

  const movements = inventoryLotMovementRowsV14_(lotId);
  let initial = number_(firstValue_(row, ['CANTIDAD_INICIAL'], 0));
  if (initial <= 0) {
    const firstPositive = movements.find(function(m) {
      return number_(firstValue_(m, ['SIGNO'], 0)) > 0 && normalizeHeader_(firstValue_(m, ['ESTADO'], '')) !== '';
    });
    if (firstPositive) initial = number_(firstValue_(firstPositive, ['CANTIDAD'], 0));
  }

  let cost = number_(firstValue_(row, ['COSTO_UNITARIO'], 0));
  if (cost <= 0 && lastMovementId) {
    const movement = inventoryMovementFindByIdV11_(lastMovementId);
    if (movement) cost = number_(firstValue_(movement, ['COSTO_UNITARIO_SNAPSHOT'], 0));
  }

  const stored = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
  const expiry = String(firstValue_(row, ['FECHA_VENCIMIENTO'], '')).trim();
  let status;
  if (stored === CYP_INVENTORY_LOTS_V14.STATUS.BLOCKED) status = stored;
  else if (expiry && expiry < inventoryLotTodayV14_()) status = CYP_INVENTORY_LOTS_V14.STATUS.EXPIRED;
  else status = balance <= 0 ? CYP_INVENTORY_LOTS_V14.STATUS.DEPLETED : CYP_INVENTORY_LOTS_V14.STATUS.ACTIVE;

  inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_LOTS, row._row, {
    CANTIDAD_INICIAL: initial,
    CANTIDAD_ACTUAL: balance,
    COSTO_UNITARIO: cost,
    ESTADO: status,
    ACTUALIZADO_EN: inventoryLotNowV14_()
  });
  return inventoryLotFindByIdV14_(lotId);
}



function inventoryLotValidateForMovementV14_(productRow, lotId, movementType, sign, quantity) {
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
  const status = inventoryLotEffectiveStatusV14_(lot);
  if (status === CYP_INVENTORY_LOTS_V14.STATUS.BLOCKED) throw new Error('El lote indicado está BLOQUEADO.');
  if (status === CYP_INVENTORY_LOTS_V14.STATUS.EXPIRED) throw new Error('El lote indicado está VENCIDO.');
  if (Number(sign) < 0) {
    const current = inventoryLotBalanceFromMovementsV14_(id);
    if (current + 0.000001 < Number(quantity)) {
      throw new Error('Cantidad insuficiente en el lote indicado.');
    }
  }
  return { lotId: id, lot: lot, movementType: movementType };
}



function inventoryLotValidateReverseV14_(lotId, productId, quantity, reverseSign) {
  const lot = inventoryLotFindByIdV14_(lotId);
  if (!lot) throw new Error('El lote indicado no existe.');
  if (String(firstValue_(lot, ['PRODUCTO_ID'], '')).trim().toUpperCase() !== String(productId || '').trim().toUpperCase()) {
    throw new Error('El lote indicado no pertenece al producto.');
  }
  if (Number(reverseSign) < 0) {
    const current = inventoryLotBalanceFromMovementsV14_(lotId);
    if (current + 0.000001 < Number(quantity)) {
      throw new Error('La reversa produciría cantidad negativa en el lote.');
    }
  }
  return true;
}



function inventoryLotRollbackCreatedV14_(lotId) {
  const id = String(lotId || '').trim().toUpperCase();
  if (!id) return 0;
  return inventoryCatalogDeleteSyntheticRowsV3_(CYP.SHEETS.INVENTORY_LOTS, 'LOTE_ID', [id]);
}



function createInventoryLot_(input) {
  if (!input || typeof input !== 'object') throw new Error('Debe suministrarse la información del lote.');
  const user = authorizeAction_(input.userId, CYP_INVENTORY_LOTS_V14.MUTATE_PERMISSION);
  const product = inventoryLotRequireProductV14_(input.productId);
  const productId = String(firstValue_(product, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const supplier = inventoryLotRequireSupplierV14_(input.supplierId);
  inventoryLotRequireOptionalReferenceV14_(CYP.SHEETS.PURCHASES, 'COMPRA_ID', input.purchaseId, 'La compra');
  inventoryLotRequireOptionalReferenceV14_(CYP.SHEETS.RECEIPTS, 'RECEPCION_ID', input.receiptId, 'La recepción');

  const warehouse = inventoryMovementWarehouseV11_(input.warehouseId, 'PERMITE_RECEPCION');
  const warehouseId = String(firstValue_(warehouse, ['ALMACEN_ID'], '')).trim().toUpperCase();
  const quantity = inventoryMovementStrictPositiveV11_(input.quantity, 'CANTIDAD');
  const idempotencyKey = String(input.idempotencyKey || '').trim().toUpperCase();
  if (!idempotencyKey) throw new Error('CLAVE_IDEMPOTENCIA es obligatoria para registrar un lote.');

  const supplierLotCode = String(input.supplierLotCode || '').trim();

  const receivedDate = inventoryLotNormalizeDateV14_(input.receivedDate || inventoryLotTodayV14_(), 'FECHA_RECEPCION', false);
  const expirationDate = inventoryLotNormalizeDateV14_(input.expirationDate, 'FECHA_VENCIMIENTO', true);
  if (expirationDate && expirationDate < receivedDate) {
    throw new Error('FECHA_VENCIMIENTO no puede ser anterior a FECHA_RECEPCION.');
  }
  if (expirationDate && expirationDate < inventoryLotTodayV14_()) {
    throw new Error('No se puede registrar entrada física en un lote ya VENCIDO.');
  }

  let unitCost = Number(input.unitCost);
  if (!Number.isFinite(unitCost) || unitCost <= 0) throw new Error('COSTO_UNITARIO debe ser mayor que cero.');
  unitCost = Math.round((unitCost + Number.EPSILON) * 10000) / 10000;

  const existingMovement = inventoryMovementFindByIdempotencyV11_(idempotencyKey);
  if (existingMovement) {
    const existingLotId = String(firstValue_(existingMovement, ['LOTE_ID'], '')).trim().toUpperCase();
    const existingLot = existingLotId ? inventoryLotFindByIdV14_(existingLotId) : null;
    const inputSupplierId = supplier ? String(firstValue_(supplier, ['PROVEEDOR_ID'], '')).trim().toUpperCase() : '';
    const existingSupplierId = existingLot ? String(firstValue_(existingLot, ['PROVEEDOR_ID'], '')).trim().toUpperCase() : '';
    const existingSupplierLotCode = existingLot ? String(firstValue_(existingLot, ['CODIGO_LOTE_PROVEEDOR'], '')).trim() : '';
    const existingUnitCost = existingLot ? number_(firstValue_(existingLot, ['COSTO_UNITARIO'], 0)) : 0;

    if (existingLot &&
        String(firstValue_(existingLot, ['PRODUCTO_ID'], '')).trim().toUpperCase() === productId &&
        String(firstValue_(existingMovement, ['ALMACEN_ID'], '')).trim().toUpperCase() === warehouseId &&
        number_(firstValue_(existingMovement, ['CANTIDAD'], 0)) === quantity &&
        normalizeHeader_(firstValue_(existingMovement, ['TIPO_MOVIMIENTO'], '')) === 'ENTRADA_RECEPCION' &&
        existingSupplierId === inputSupplierId &&
        normalizeHeader_(existingSupplierLotCode) === normalizeHeader_(supplierLotCode) &&
        existingUnitCost === unitCost) {
      return {
        success: true,
        idempotent: true,
        lotId: existingLotId,
        movementId: String(firstValue_(existingMovement, ['MOVIMIENTO_ID'], '')).trim(),
        auditId: '',
        lot: inventoryLotPublicV14_(existingLot, hasPermission_(user.userId, CYP_INVENTORY_LOTS_V14.COST_VIEW_PERMISSION))
      };
    }
    throw new Error('CLAVE_IDEMPOTENCIA ya utilizada por una operación diferente.');
  }

  let lotId = '';
  let movementResult = null;
  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    if (supplierLotCode) {
      const duplicateInsideLock = inventoryLotRowsV14_().find(function(row) {
        return String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === productId &&
          normalizeHeader_(firstValue_(row, ['CODIGO_LOTE_PROVEEDOR'], '')) === normalizeHeader_(supplierLotCode);
      });
      if (duplicateInsideLock) throw new Error('CODIGO_LOTE_PROVEEDOR duplicado para el producto.');
    }

    lotId = inventoryLotGenerateIdV14_();
    const now = inventoryLotNowV14_();
    inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_LOTS, {
      LOTE_ID: lotId,
      PRODUCTO_ID: productId,
      PROVEEDOR_ID: supplier ? String(firstValue_(supplier, ['PROVEEDOR_ID'], '')).trim().toUpperCase() : '',
      COMPRA_ID: String(input.purchaseId || '').trim().toUpperCase(),
      RECEPCION_ID: String(input.receiptId || '').trim().toUpperCase(),
      CODIGO_LOTE_PROVEEDOR: supplierLotCode,
      FECHA_RECEPCION: receivedDate,
      FECHA_VENCIMIENTO: expirationDate,
      CANTIDAD_INICIAL: 0,
      CANTIDAD_ACTUAL: 0,
      COSTO_UNITARIO: unitCost,
      ESTADO: 'AGOTADO',
      CREADO_EN: now,
      CREADO_POR: user.userId,
      ACTUALIZADO_EN: now
    });
  } finally {
    lock.releaseLock();
  }

  try {
    movementResult = registerInventoryMovement_({
      userId: user.userId,
      productId: productId,
      warehouseId: warehouseId,
      lotId: lotId,
      movementType: 'ENTRADA_RECEPCION',
      quantity: quantity,
      unitCostSnapshot: unitCost,
      originType: input.receiptId ? 'RECEPCION' : 'LOTE_RECEPCION',
      originId: String(input.receiptId || lotId).trim().toUpperCase(),
      reference: String(input.purchaseReference || input.reference || input.purchaseId || '').trim(),
      idempotencyKey: idempotencyKey,
      reason: String(input.reason || 'Registro de lote con entrada física').trim(),
      observation: String(input.observation || '').trim(),
      commercialDate: receivedDate
    });
  } catch (movementError) {
    try { inventoryLotRollbackCreatedV14_(lotId); } catch (rollbackError) {}
    throw movementError;
  }

  const storedLot = inventoryLotFindByIdV14_(lotId);
  const lotAuditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_LOTE_CREAR_CON_ENTRADA',
    entity: CYP.SHEETS.INVENTORY_LOTS,
    entityId: lotId,
    oldValue: '',
    newValue: JSON.stringify(inventoryLotPublicV14_(storedLot, true)),
    reason: String(input.reason || '').trim(),
    result: 'OK',
    detail: 'Lote confirmado con entrada física mediante movimiento ENTRADA_RECEPCION. Stock actualizado por Kardex, no por edición directa.'
  });

  return {
    success: true,
    idempotent: false,
    lotId: lotId,
    movementId: movementResult.movementId,
    movementAuditId: movementResult.auditId,
    auditId: lotAuditId,
    lot: inventoryLotPublicV14_(storedLot, hasPermission_(user.userId, CYP_INVENTORY_LOTS_V14.COST_VIEW_PERMISSION))
  };
}



function createInventoryLot(input) {
  throw new Error('Los lotes no pueden registrarse directamente. Todo lote nuevo debe nacer de registerInventoryReceipt().');
}



function getInventoryLot_(input) {
  const data = input || {};
  const user = authorizeAction_(data.userId, CYP_INVENTORY_LOTS_V14.VIEW_PERMISSION);
  if (user.role === CYP_ROLES.VENDEDOR) throw new Error('ACCESO DENEGADO. El detalle interno de lotes no está disponible para VENDEDOR.');
  const row = inventoryLotFindByIdV14_(data.lotId);
  if (!row) throw new Error('El lote indicado no existe.');
  return inventoryLotPublicV14_(row, hasPermission_(user.userId, CYP_INVENTORY_LOTS_V14.COST_VIEW_PERMISSION));
}



function getInventoryLot(input) { return getInventoryLot_(input || {}); }



function getInventoryLotTrace_(input) {
  const data = input || {};
  const user = authorizeAction_(data.userId, CYP_INVENTORY_LOTS_V14.VIEW_PERMISSION);
  if (user.role === CYP_ROLES.VENDEDOR) throw new Error('ACCESO DENEGADO. La trazabilidad interna de lotes no está disponible para VENDEDOR.');
  const lot = inventoryLotFindByIdV14_(data.lotId);
  if (!lot) throw new Error('El lote indicado no existe.');
  const includeCost = hasPermission_(user.userId, CYP_INVENTORY_LOTS_V14.COST_VIEW_PERMISSION);
  return {
    lot: inventoryLotPublicV14_(lot, includeCost),
    movements: inventoryLotMovementRowsV14_(data.lotId).map(function(row) {
      return inventoryMovementPublicV11_(row, includeCost);
    })
  };
}



function getInventoryLotTrace(input) { return getInventoryLotTrace_(input || {}); }



function inventoryPurchaseNowV15_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryPurchaseTodayV15_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd');
}



function inventoryPurchaseMoneyV15_(value) {
  return Math.round((Number(value || 0) + Number.EPSILON) * 100) / 100;
}



function inventoryPurchaseQtyV15_(value, label) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) throw new Error((label || 'CANTIDAD') + ' debe ser mayor que cero.');
  return Math.round((n + Number.EPSILON) * 1000000) / 1000000;
}



function inventoryPurchaseDateV15_(value, label) {
  const fieldLabel = String(label || 'FECHA').trim();

  // Google Sheets puede devolver una celda de fecha como Date aunque haya sido
  // escrita originalmente como yyyy-MM-dd. Para preservar el día visible en la
  // hoja, se formatea con la zona horaria del Spreadsheet, no con Date.toString().
  if (Object.prototype.toString.call(value) === '[object Date]') {
    if (isNaN(value.getTime())) throw new Error(fieldLabel + ' no es válida.');
    const spreadsheetTimeZone = getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ;
    return Utilities.formatDate(value, spreadsheetTimeZone, 'yyyy-MM-dd');
  }

  const text = String(
    value === null || value === undefined || value === ''
      ? inventoryPurchaseTodayV15_()
      : value
  ).trim();

  if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) {
    throw new Error(fieldLabel + ' debe tener formato yyyy-MM-dd.');
  }

  const p = text.split('-').map(Number);
  // Validación de calendario sin depender de la zona horaria local del runtime.
  const d = new Date(Date.UTC(p[0], p[1] - 1, p[2]));
  if (d.getUTCFullYear() !== p[0] || d.getUTCMonth() !== p[1] - 1 || d.getUTCDate() !== p[2]) {
    throw new Error(fieldLabel + ' no es válida.');
  }
  return text;
}



function inventoryPurchaseCurrencyV15_(value) {
  const currency = String(value || 'DOP').trim().toUpperCase();
  if (!/^[A-Z]{3}$/.test(currency)) throw new Error('MONEDA debe usar un código de 3 letras.');
  return currency;
}



function inventoryPurchaseEnsureSchemaV15_() {
  return inventoryBpEnsureSheetSchemaV2_({
    name: CYP.SHEETS.PURCHASES,
    headers: CYP_INVENTORY_PURCHASES_V15.PURCHASE_HEADERS
  });
}



function inventoryPurchaseRowsV15_() {
  return readSheetObjects_(CYP.SHEETS.PURCHASES);
}



function inventoryPurchaseDetailRowsV15_() {
  return readSheetObjects_(CYP.SHEETS.PURCHASE_DETAILS);
}



function inventoryPurchaseFindByIdV15_(purchaseId) {
  const id = String(purchaseId || '').trim().toUpperCase();
  if (!id) throw new Error('COMPRA_ID es obligatorio.');
  return inventoryPurchaseRowsV15_().find(function(row) {
    return String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function inventoryPurchaseDetailRowsByPurchaseV15_(purchaseId) {
  const id = String(purchaseId || '').trim().toUpperCase();
  return inventoryPurchaseDetailRowsV15_().filter(function(row) {
    return String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase() === id;
  });
}



function inventoryPurchaseGenerateIdV15_() { return inventoryCatalogGenerateIdV3_('CMP-'); }


function inventoryPurchaseDetailGenerateIdV15_() { return inventoryCatalogGenerateIdV3_('CMPD-'); }



function inventoryPurchaseRequireSupplierV15_(supplierId) {
  const id = String(supplierId || '').trim().toUpperCase();
  if (!id) throw new Error('PROVEEDOR_ID es obligatorio.');
  const row = inventoryCatalogFindByIdV3_(CYP.SHEETS.SUPPLIERS, 'PROVEEDOR_ID', id);
  if (!row) throw new Error('El proveedor indicado no existe.');
  if (normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== 'ACTIVO') throw new Error('El proveedor indicado no está activo.');
  return row;
}



function inventoryPurchaseRequireProductV15_(productId) {
  const id = String(productId || '').trim().toUpperCase();
  if (!id) throw new Error('PRODUCTO_ID es obligatorio en cada detalle.');
  const row = inventoryProductRowsV4_().find(function(r) {
    return String(firstValue_(r, ['PRODUCTO_ID'], '')).trim().toUpperCase() === id;
  });
  if (!row) throw new Error('El producto indicado no existe.');
  if (normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== 'ACTIVO') throw new Error('El producto indicado no está activo.');
  return row;
}



function inventoryPurchaseValidateQuantityPrecisionV15_(productRow, quantity) {
  const unitId = String(firstValue_(productRow, ['UNIDAD_ID'], '')).trim().toUpperCase();
  const unit = inventoryCatalogFindByIdV3_(CYP.SHEETS.INVENTORY_UNITS, 'UNIDAD_ID', unitId);
  if (!unit) throw new Error('La unidad del producto no existe.');
  const decimals = Math.max(0, Math.floor(number_(firstValue_(unit, ['DECIMALES_PERMITIDOS'], 0))));
  const factor = Math.pow(10, decimals);
  const rounded = Math.round(quantity * factor) / factor;
  if (Math.abs(quantity - rounded) > 0.0000001) throw new Error('La cantidad excede la precisión permitida por la unidad del producto.');
  return rounded;
}



function inventoryPurchaseNormalizeItemsV15_(items) {
  if (!Array.isArray(items) || !items.length) {
    throw new Error('La compra debe contener al menos un producto.');
  }

  const seenProducts = {};
  const seenFactorySerials = {};

  return items.map(function(item, index) {
    if (!item || typeof item !== 'object') {
      throw new Error(
        'Detalle de compra inválido en posición ' +
        (index + 1) +
        '.'
      );
    }

    const product =
      inventoryPurchaseRequireProductV15_(
        item.productId
      );

    const productPublic =
      inventoryProductPublicV4_(
        product
      );

    const productId =
      String(
        firstValue_(
          product,
          ['PRODUCTO_ID'],
          ''
        )
      ).trim().toUpperCase();

    if (seenProducts[productId]) {
      throw new Error(
        'El producto ' +
        productId +
        ' está duplicado en la compra.'
      );
    }

    seenProducts[productId] = true;

    let quantity =
      inventoryPurchaseQtyV15_(
        item.quantity,
        'CANTIDAD_ORDENADA'
      );

    quantity =
      inventoryPurchaseValidateQuantityPrecisionV15_(
        product,
        quantity
      );

    if (
      productPublic.inventoryItem === true &&
      Math.abs(
        quantity -
        Math.round(quantity)
      ) > 0.0000001
    ) {
      throw new Error(
        'Un producto inventariable serializado debe comprarse en unidades enteras.'
      );
    }

    const unitCostRaw =
      Number(item.unitCost);

    if (
      !Number.isFinite(unitCostRaw) ||
      unitCostRaw <= 0
    ) {
      throw new Error(
        'COSTO_UNITARIO debe ser mayor que cero.'
      );
    }

    const unitCost =
      inventoryPurchaseMoneyV15_(
        unitCostRaw
      );

    const serialsRaw =
      Array.isArray(item.serials)
        ? item.serials
        : [];

    const serials = [];

    if (productPublic.inventoryItem === true) {
      if (
        productPublic.serialControl !== true
      ) {
        throw new Error(
          'El producto inventariable ' +
          productId +
          ' debe tener CONTROL_SERIAL activo.'
        );
      }

      if (
        serialsRaw.length !==
        Math.round(quantity)
      ) {
        throw new Error(
          'El producto ' +
          productId +
          ' requiere exactamente ' +
          Math.round(quantity) +
          ' serial(es) para la compra.'
        );
      }

      serialsRaw.forEach(
        function(serialInput, serialIndex) {
          const source =
            typeof serialInput === 'string'
              ? {
                  factorySerial:
                    serialInput
                }
              : (
                  serialInput &&
                  typeof serialInput === 'object'
                    ? serialInput
                    : {}
                );

          const factorySerial =
            serialIdentityNormalizeTextV351_(
              source.factorySerial
            );

          if (!factorySerial) {
            throw new Error(
              'SERIAL_FABRICA es obligatorio para la unidad ' +
              (serialIndex + 1) +
              ' del producto ' +
              productId +
              '.'
            );
          }

          const normalizedFactory =
            serialIdentityNormalizeSerialV351_(
              factorySerial
            );

          if (
            seenFactorySerials[
              normalizedFactory
            ]
          ) {
            throw new Error(
              'SERIAL_FABRICA duplicado dentro de la compra: ' +
              factorySerial +
              '.'
            );
          }

          if (
            serialIdentityFindByFactorySerialV351_(
              factorySerial
            )
          ) {
            throw new Error(
              'SERIAL_FABRICA ya existe en el sistema: ' +
              factorySerial +
              '.'
            );
          }

          seenFactorySerials[
            normalizedFactory
          ] = true;

          const internalSerial =
            serialIdentityNormalizeTextV351_(
              source.internalSerial
            );

          if (
            internalSerial &&
            serialIdentityFindByInternalV351_(
              internalSerial
            )
          ) {
            throw new Error(
              'SERIAL_INTERNO_CYP ya existe en el sistema: ' +
              internalSerial +
              '.'
            );
          }

          serials.push({
            factorySerial:
              factorySerial,
            internalSerial:
              internalSerial
          });
        }
      );
    } else if (serialsRaw.length) {
      throw new Error(
        'Un producto no inventariable no debe declarar seriales físicos.'
      );
    }

    /*
     * REGLA FISCAL VIGENTE DESDE F24 R1:
     * El producto NO activa ITBIS automáticamente.
     */
    const subtotal =
      inventoryPurchaseMoneyV15_(
        quantity * unitCost
      );

    return {
      productId:
        productId,
      inventoryItem:
        productPublic.inventoryItem === true,
      serialControl:
        productPublic.serialControl === true,
      serials:
        serials,
      quantityOrdered:
        quantity,
      quantityReceived:
        0,
      quantityPending:
        quantity,
      unitCost:
        unitCost,
      taxUnit:
        0,
      subtotal:
        subtotal,
      taxTotal:
        0,
      total:
        subtotal,
      status:
        CYP_INVENTORY_PURCHASES_V15
          .DETAIL_STATUS.PENDING
    };
  });
}


function inventoryPurchaseTotalsV15_(normalizedItems) {
  return normalizedItems.reduce(function(acc, item) {
    acc.subtotal = inventoryPurchaseMoneyV15_(acc.subtotal + item.subtotal);
    acc.tax = inventoryPurchaseMoneyV15_(acc.tax + item.taxTotal);
    acc.total = inventoryPurchaseMoneyV15_(acc.total + item.total);
    return acc;
  }, { subtotal: 0, tax: 0, total: 0 });
}



function inventoryPurchasePeriodV15_(value) {
  if (value === null || value === undefined || value === '') return '';
  if (Object.prototype.toString.call(value) === '[object Date]' && !isNaN(value.getTime())) {
    return Utilities.formatDate(value, getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ, 'yyyy-MM');
  }
  const text = String(value).trim();
  const direct = text.match(/^(\d{4})-(\d{2})(?:-(\d{2}))?$/);
  if (direct) return direct[1] + '-' + direct[2];
  const parsed = new Date(text);
  if (!isNaN(parsed.getTime())) {
    return Utilities.formatDate(parsed, getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ, 'yyyy-MM');
  }
  return text;
}



function inventoryPurchaseInvoiceMetaV15_(row) {
  const fileId = String(firstValue_(row, ['FACTURA_ARCHIVO_ID'], '')).trim();
  return {
    attached: !!fileId,
    fileId: fileId,
    url: String(firstValue_(row, ['FACTURA_ARCHIVO_URL'], '')).trim(),
    name: String(firstValue_(row, ['FACTURA_NOMBRE'], '')).trim(),
    mimeType: String(firstValue_(row, ['FACTURA_MIME_TYPE'], '')).trim(),
    period: inventoryPurchasePeriodV15_(firstValue_(row, ['FACTURA_PERIODO'], '')),
    folderId: String(firstValue_(row, ['FACTURA_CARPETA_ID'], '')).trim(),
    uploadedAt: firstValue_(row, ['FACTURA_CARGADA_EN'], ''),
    uploadedBy: String(firstValue_(row, ['FACTURA_CARGADA_POR'], '')).trim().toUpperCase()
  };
}



function inventoryPurchaseHeaderPublicV15_(row) {
  if (!row) return null;
  return {
    purchaseId: String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase(),
    supplierId: String(firstValue_(row, ['PROVEEDOR_ID'], '')).trim().toUpperCase(),
    purchaseDate: String(firstValue_(row, ['FECHA_COMPRA'], '')).trim(),
    supplierReference: String(firstValue_(row, ['REFERENCIA_PROVEEDOR'], '')).trim(),
    paymentTerms: String(firstValue_(row, ['CONDICION_PAGO'], '')).trim(),
    currency: String(firstValue_(row, ['MONEDA'], '')).trim().toUpperCase(),
    subtotal: number_(firstValue_(row, ['SUBTOTAL'], 0)),
    tax: number_(firstValue_(row, ['ITBIS'], 0)),
    total: number_(firstValue_(row, ['TOTAL'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim(),
    version: number_(firstValue_(row, ['VERSION'], 1)),
    invoice: inventoryPurchaseInvoiceMetaV15_(row),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: String(firstValue_(row, ['CREADO_POR'], '')).trim().toUpperCase(),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    updatedBy: String(firstValue_(row, ['ACTUALIZADO_POR'], '')).trim().toUpperCase()
  };
}



function inventoryPurchaseDetailPublicV15_(row) {
  return {
    purchaseDetailId: String(firstValue_(row, ['COMPRA_DETALLE_ID'], '')).trim().toUpperCase(),
    purchaseId: String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase(),
    quantityOrdered: number_(firstValue_(row, ['CANTIDAD_ORDENADA'], 0)),
    quantityReceived: number_(firstValue_(row, ['CANTIDAD_RECIBIDA'], 0)),
    quantityPending: number_(firstValue_(row, ['CANTIDAD_PENDIENTE'], 0)),
    unitCost: number_(firstValue_(row, ['COSTO_UNITARIO'], 0)),
    taxUnit: number_(firstValue_(row, ['ITBIS_UNITARIO'], 0)),
    subtotal: number_(firstValue_(row, ['SUBTOTAL'], 0)),
    total: number_(firstValue_(row, ['TOTAL'], 0)),
    supplierProductIdSnapshot:
      String(
        firstValue_(
          row,
          ['PROVEEDOR_PRODUCTO_ID_SNAPSHOT'],
          ''
        )
      ).trim().toUpperCase(),
    promisedLeadTimeDaysSnapshot:
      Math.max(
        0,
        Number(
          firstValue_(
            row,
            ['LEAD_TIME_PROMETIDO_DIAS_SNAPSHOT'],
            0
          )
        ) || 0
      ),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], ''))
  };
}



function inventoryPurchasePublicV15_(row) {
  if (!row) return null;
  const header = inventoryPurchaseHeaderPublicV15_(row);
  header.items = inventoryPurchaseDetailRowsByPurchaseV15_(header.purchaseId).map(inventoryPurchaseDetailPublicV15_);
  return header;
}



function inventoryPurchaseAppendDetailsV15_(
  purchaseId,
  normalizedItems,
  supplierId
) {
  const ids = [];

  normalizedItems.forEach(function(item) {
    const detailId =
      inventoryPurchaseDetailGenerateIdV15_();

    let supplierProductIdSnapshot =
      '';

    let promisedLeadTimeDaysSnapshot =
      0;

    if (supplierId) {
      const relation =
        supplierProductFindRelationV3516_(
          supplierId,
          item.productId
        );

      if (relation) {
        const relationPublic =
          supplierProductPublicV3516_(
            relation
          );

        supplierProductIdSnapshot =
          relationPublic.supplierProductId;

        promisedLeadTimeDaysSnapshot =
          relationPublic.promisedLeadTimeDays;
      }
    }

    inventoryCatalogAppendV3_(
      CYP.SHEETS.PURCHASE_DETAILS,
      {
        COMPRA_DETALLE_ID:
          detailId,
        COMPRA_ID:
          purchaseId,
        PRODUCTO_ID:
          item.productId,
        CANTIDAD_ORDENADA:
          item.quantityOrdered,
        CANTIDAD_RECIBIDA:
          0,
        CANTIDAD_PENDIENTE:
          item.quantityPending,
        COSTO_UNITARIO:
          item.unitCost,
        ITBIS_UNITARIO:
          item.taxUnit,
        SUBTOTAL:
          item.subtotal,
        TOTAL:
          item.total,
        PROVEEDOR_PRODUCTO_ID_SNAPSHOT:
          supplierProductIdSnapshot,
        LEAD_TIME_PROMETIDO_DIAS_SNAPSHOT:
          promisedLeadTimeDaysSnapshot,
        ESTADO:
          item.status
      }
    );

    ids.push(
      detailId
    );
  });

  return ids;
}



function inventoryPurchaseDeleteDetailsV15_(purchaseId) {
  const rows = inventoryPurchaseDetailRowsByPurchaseV15_(purchaseId);
  if (!rows.length) return 0;
  const sheet = getCypSheet_(CYP.SHEETS.PURCHASE_DETAILS);
  rows.sort(function(a, b) { return b._row - a._row; }).forEach(function(row) { sheet.deleteRow(row._row); });
  return rows.length;
}



function inventoryPurchaseGetOrCreateChildFolderV15_(parent, name) {
  const folders = parent.getFoldersByName(name);
  return folders.hasNext() ? folders.next() : parent.createFolder(name);
}



function inventoryPurchaseGetDriveRootV15_() {
  const props = PropertiesService.getScriptProperties();
  const key = CYP_INVENTORY_PURCHASES_V15.DRIVE_ROOT_PROPERTY;
  const storedId = String(props.getProperty(key) || '').trim();
  if (storedId) {
    try {
      return DriveApp.getFolderById(storedId);
    } catch (error) {
      props.deleteProperty(key);
    }
  }
  const matches = DriveApp.getFoldersByName(CYP_INVENTORY_PURCHASES_V15.DRIVE_ROOT_FOLDER_NAME);
  const root = matches.hasNext() ? matches.next() : DriveApp.createFolder(CYP_INVENTORY_PURCHASES_V15.DRIVE_ROOT_FOLDER_NAME);
  props.setProperty(key, root.getId());
  return root;
}



function inventoryPurchaseMonthNameV15_(month) {
  return ['Enero','Febrero','Marzo','Abril','Mayo','Junio','Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'][month - 1];
}



function inventoryPurchaseFolderForDateV15_(purchaseDate) {
  const date = inventoryPurchaseDateV15_(purchaseDate, 'FECHA_COMPRA');
  const parts = date.split('-');
  const year = parts[0];
  const month = Number(parts[1]);
  const root = inventoryPurchaseGetDriveRootV15_();
  const yearFolder = inventoryPurchaseGetOrCreateChildFolderV15_(root, year);
  const monthFolder = inventoryPurchaseGetOrCreateChildFolderV15_(yearFolder, parts[1] + ' - ' + inventoryPurchaseMonthNameV15_(month));
  return { root: root, yearFolder: yearFolder, monthFolder: monthFolder, period: year + '-' + parts[1] };
}



function inventoryPurchaseSanitizeFileNameV15_(name) {
  const cleaned = String(name || 'factura').trim().replace(/[\\/:*?"<>|\r\n]+/g, '_').replace(/\s+/g, ' ');
  return cleaned || 'factura';
}



function inventoryPurchaseDecodeInvoiceV15_(data) {
  const fileName = inventoryPurchaseSanitizeFileNameV15_(data.fileName);
  const mimeType = String(data.mimeType || '').trim().toLowerCase();
  if (CYP_INVENTORY_PURCHASES_V15.ALLOWED_INVOICE_MIME_TYPES.indexOf(mimeType) === -1) {
    throw new Error('La factura debe ser PDF o una imagen permitida (JPG, PNG, WEBP, HEIC/HEIF).');
  }
  let encoded = String(data.base64Data || '').trim();
  if (!encoded) throw new Error('El archivo de factura es obligatorio.');
  const commaIndex = encoded.indexOf(',');
  if (encoded.indexOf('data:') === 0 && commaIndex !== -1) encoded = encoded.substring(commaIndex + 1);
  let bytes;
  try { bytes = Utilities.base64Decode(encoded); }
  catch (error) { throw new Error('El archivo de factura no contiene Base64 válido.'); }
  if (!bytes.length) throw new Error('El archivo de factura está vacío.');
  if (bytes.length > CYP_INVENTORY_PURCHASES_V15.MAX_INVOICE_BYTES) throw new Error('La factura excede el límite de 10 MB.');
  return { fileName: fileName, mimeType: mimeType, bytes: bytes };
}



function inventoryPurchaseDriveFileExistsV15_(fileId) {
  if (!String(fileId || '').trim()) return false;
  try {
    const file = DriveApp.getFileById(String(fileId).trim());
    return !file.isTrashed();
  } catch (error) {
    return false;
  }
}



function inventoryPurchaseHasValidInvoiceV15_(row) {
  const meta = inventoryPurchaseInvoiceMetaV15_(row);
  return meta.attached && inventoryPurchaseDriveFileExistsV15_(meta.fileId);
}


/* ==========================================================================
 * FASE 35.2 — COMPRA CON SERIALES DECLARADOS
 * Version: INV-BP-35.20
 * ========================================================================== */

const CYP_PURCHASE_SERIALS_V352 = Object.freeze({
  MODULE_VERSION: 'INV-BP-35.20',

  MODALITIES: Object.freeze([
    'CONTADO',
    'CREDITO',
    'CONSIGNACION'
  ]),

  INITIAL_STATE: 'PENDIENTE_RECEPCION'
});



function purchaseSerialsNormalizeModalityV352_(value) {
  const modality =
    normalizeHeader_(
      value || 'CONTADO'
    );

  if (
    CYP_PURCHASE_SERIALS_V352.MODALITIES
      .indexOf(modality) === -1
  ) {
    throw new Error(
      'CONDICION_PAGO debe ser CONTADO, CREDITO o CONSIGNACION.'
    );
  }

  return modality;
}



function purchaseSerialsByPurchaseV352_(purchaseId) {
  const id =
    String(
      purchaseId || ''
    ).trim().toUpperCase();

  return serialIdentityRowsV351_()
    .filter(function(row) {
      return (
        String(
          firstValue_(
            row,
            ['COMPRA_ID'],
            ''
          )
        ).trim().toUpperCase() === id
      );
    });
}



function purchaseSerialsAppendUnitV352_(
  user,
  purchaseId,
  purchaseDetailId,
  supplierId,
  purchaseDate,
  modality,
  currency,
  item,
  serialInput
) {
  const serialId =
    serialIdentityGenerateIdV351_();

  const internalSerial =
    serialIdentityNormalizeTextV351_(
      serialInput.internalSerial ||
      serialIdentityGenerateInternalV351_()
    );

  serialIdentityAssertUniqueV351_(
    serialInput.factorySerial,
    internalSerial,
    ''
  );

  const now =
    serialIdentityNowV351_();

  inventoryBpAppendByHeadersV2_(
    CYP.SHEETS.INVENTORY_SERIALS,
    {
      SERIAL_ID:
        serialId,
      PRODUCTO_ID:
        item.productId,
      SERIAL_FABRICA:
        serialInput.factorySerial,
      SERIAL_INTERNO_CYP:
        internalSerial,
      ALMACEN_ID:
        '',
      ESTADO_SERIAL:
        CYP_PURCHASE_SERIALS_V352.INITIAL_STATE,
      FECHA_COMPRA:
        purchaseDate,
      FECHA_RECEPCION:
        '',
      ORDEN_FIFO:
        '',
      PROVEEDOR_ID:
        supplierId,
      COMPRA_ID:
        purchaseId,
      COMPRA_DETALLE_ID:
        purchaseDetailId,
      RECEPCION_ID:
        '',
      RECEPCION_DETALLE_ID:
        '',
      LOTE_ID:
        '',
      MODALIDAD_COMPRA:
        modality,
      COSTO_CONTRACTUAL:
        item.unitCost,
      MONEDA:
        currency,
      FACTURA_PROVEEDOR_ID:
        '',
      CXP_ID:
        '',
      RESERVA_ID:
        '',
      ORDEN_ID:
        '',
      FACTURA_CAJA_ID:
        '',
      CLIENTE_ID:
        '',
      GARANTIA_ID:
        '',
      SERIAL_ORIGEN_SUSTITUCION_ID:
        '',
      ES_STOCK_INICIAL:
        false,
      PROVEEDOR_IDENTIFICADO:
        true,
      ESTADO:
        CYP_SERIAL_IDENTITY_V351.STATUS.ACTIVE,
      VERSION:
        1,
      CREADO_EN:
        now,
      CREADO_POR:
        user.userId,
      ACTUALIZADO_EN:
        now,
      ACTUALIZADO_POR:
        user.userId
    }
  );

  const eventId =
    serialIdentityWriteEventV351_({
      serialId:
        serialId,
      productId:
        item.productId,
      eventType:
        CYP_SERIAL_IDENTITY_V351
          .EVENT_TYPES.CREATED,
      previousState:
        '',
      newState:
        CYP_PURCHASE_SERIALS_V352.INITIAL_STATE,
      originWarehouseId:
        '',
      destinationWarehouseId:
        '',
      originType:
        'COMPRA',
      originId:
        purchaseId,
      reference:
        serialInput.factorySerial,
      reason:
        'Serial declarado al registrar compra.',
      detail: {
        purchaseId:
          purchaseId,
        purchaseDetailId:
          purchaseDetailId,
        supplierId:
          supplierId,
        purchaseDate:
          purchaseDate,
        modality:
          modality,
        unitCost:
          item.unitCost
      },
      userId:
        user.userId
    });

  return {
    serialId:
      serialId,
    eventId:
      eventId,
    factorySerial:
      serialInput.factorySerial,
    internalSerial:
      internalSerial
  };
}



function purchaseSerialsCreateForPurchaseV352_(
  user,
  purchaseId,
  detailIds,
  supplierId,
  purchaseDate,
  modality,
  currency,
  items
) {
  const created = [];

  items.forEach(function(item, itemIndex) {
    if (item.inventoryItem !== true) {
      return;
    }

    const purchaseDetailId =
      detailIds[itemIndex];

    if (!purchaseDetailId) {
      throw new Error(
        'No se pudo vincular el detalle de compra con sus seriales.'
      );
    }

    item.serials.forEach(
      function(serialInput) {
        created.push(
          purchaseSerialsAppendUnitV352_(
            user,
            purchaseId,
            purchaseDetailId,
            supplierId,
            purchaseDate,
            modality,
            currency,
            item,
            serialInput
          )
        );
      }
    );
  });

  return created;
}



function purchaseSerialsDeleteSyntheticForPurchaseV352_(
  purchaseId
) {
  const rows =
    purchaseSerialsByPurchaseV352_(
      purchaseId
    );

  if (!rows.length) {
    return {
      serialIds: [],
      eventIds: []
    };
  }

  const serialIds =
    rows.map(function(row) {
      return String(
        firstValue_(
          row,
          ['SERIAL_ID'],
          ''
        )
      ).trim();
    });

  const eventIds =
    serialIdentityEventRowsV351_()
      .filter(function(row) {
        return (
          serialIds.indexOf(
            String(
              firstValue_(
                row,
                ['SERIAL_ID'],
                ''
              )
            ).trim()
          ) !== -1
        );
      })
      .map(function(row) {
        return String(
          firstValue_(
            row,
            ['EVENTO_SERIAL_ID'],
            ''
          )
        ).trim();
      });

  inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.INVENTORY_SERIAL_EVENTS,
    'EVENTO_SERIAL_ID',
    eventIds
  );

  inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.INVENTORY_SERIALS,
    'SERIAL_ID',
    serialIds
  );

  return {
    serialIds:
      serialIds,
    eventIds:
      eventIds
  };
}



function purchaseSerialsPublicV352_(purchaseId) {
  return purchaseSerialsByPurchaseV352_(
    purchaseId
  ).map(
    serialIdentityPublicV351_
  );
}



function getInventoryPurchaseSerialsV352_(input) {
  const data = input || {};

  authorizeAction_(
    data.userId,
    CYP_INVENTORY_PURCHASES_V15.PERMISSION
  );

  const purchaseId =
    String(
      data.purchaseId || ''
    ).trim().toUpperCase();

  if (
    !inventoryPurchaseFindByIdV15_(
      purchaseId
    )
  ) {
    throw new Error(
      'La compra indicada no existe.'
    );
  }

  return purchaseSerialsPublicV352_(
    purchaseId
  );
}



function getInventoryPurchaseSerialsV352(input) {
  return getInventoryPurchaseSerialsV352_(
    input
  );
}



function createInventoryPurchase_(input) {
  inventoryPurchaseEnsureSchemaV15_();

  const data = input || {};

  const user =
    authorizeAction_(
      data.userId,
      CYP_INVENTORY_PURCHASES_V15.PERMISSION
    );

  const supplier =
    inventoryPurchaseRequireSupplierV15_(
      data.supplierId
    );

  const supplierId =
    String(
      firstValue_(
        supplier,
        ['PROVEEDOR_ID'],
        ''
      )
    ).trim().toUpperCase();

  const items =
    inventoryPurchaseNormalizeItemsV15_(
      data.items
    );

  const totals =
    inventoryPurchaseTotalsV15_(
      items
    );

  const purchaseId =
    inventoryPurchaseGenerateIdV15_();

  const now =
    inventoryPurchaseNowV15_();

  const purchaseDate =
    inventoryPurchaseDateV15_(
      data.purchaseDate,
      'FECHA_COMPRA'
    );

  const currency =
    inventoryPurchaseCurrencyV15_(
      data.currency
    );

  if (currency !== 'DOP') {
    throw new Error(
      'FASE 35.2 opera compras en DOP.'
    );
  }

  const paymentTerms =
    purchaseSerialsNormalizeModalityV352_(
      data.paymentTerms ||
      firstValue_(
        supplier,
        ['CONDICION_PAGO'],
        ''
      ) ||
      'CONTADO'
    );

  /*
   * F35.18:
   * CONTADO deja de ser solo una etiqueta de CONDICION_PAGO y pasa a
   * validarse contra el contrato maestro del proveedor y la relación
   * proveedor-producto.
   */
  if (
    paymentTerms ===
      'CONTADO'
  ) {
    validateCashPurchaseContractV3518_({
      supplierId:
        supplierId,
      items:
        items
    });
  }

  /*
   * F35.19:
   * CREDITO exige que la modalidad esté habilitada en el maestro del
   * proveedor y que cada producto tenga relación proveedor-producto activa.
   */
  if (
    paymentTerms ===
      'CREDITO'
  ) {
    validateCreditPurchaseContractV3519_({
      supplierId:
        supplierId,
      items:
        items
    });
  }

  /*
   * F35.20:
   * CONSIGNACION exige modalidad habilitada en el proveedor y relación
   * proveedor-producto activa. La compra/recepción no generan deuda.
   */
  if (
    paymentTerms ===
      'CONSIGNACION'
  ) {
    validateConsignmentPurchaseContractV3520_({
      supplierId:
        supplierId,
      items:
        items
    });
  }

  const lock =
    LockService.getScriptLock();

  lock.waitLock(30000);

  let detailIds = [];
  let serialRecords = [];

  try {
    inventoryPurchaseRequireSupplierV15_(
      supplierId
    );

    /*
     * Se repite la validación de unicidad dentro del lock para impedir
     * que dos compras simultáneas registren el mismo serial.
     */
    items.forEach(function(item) {
      item.serials.forEach(
        function(serialInput) {
          serialIdentityAssertUniqueV351_(
            serialInput.factorySerial,
            serialInput.internalSerial,
            ''
          );
        }
      );
    });

    inventoryCatalogAppendV3_(
      CYP.SHEETS.PURCHASES,
      {
        COMPRA_ID:
          purchaseId,
        PROVEEDOR_ID:
          supplierId,
        FECHA_COMPRA:
          purchaseDate,
        REFERENCIA_PROVEEDOR:
          String(
            data.supplierReference || ''
          ).trim(),
        CONDICION_PAGO:
          paymentTerms,
        MONEDA:
          currency,
        SUBTOTAL:
          totals.subtotal,
        ITBIS:
          totals.tax,
        TOTAL:
          totals.total,
        ESTADO:
          CYP_INVENTORY_PURCHASES_V15
            .STATUS.DRAFT,
        OBSERVACION:
          String(
            data.observation || ''
          ).trim(),
        VERSION:
          1,
        CREADO_EN:
          now,
        CREADO_POR:
          user.userId,
        ACTUALIZADO_EN:
          now,
        ACTUALIZADO_POR:
          user.userId,
        FACTURA_ARCHIVO_ID:
          '',
        FACTURA_ARCHIVO_URL:
          '',
        FACTURA_NOMBRE:
          '',
        FACTURA_MIME_TYPE:
          '',
        FACTURA_PERIODO:
          '',
        FACTURA_CARPETA_ID:
          '',
        FACTURA_CARGADA_EN:
          '',
        FACTURA_CARGADA_POR:
          ''
      }
    );

    detailIds =
      inventoryPurchaseAppendDetailsV15_(
        purchaseId,
        items,
        supplierId
      );

    serialRecords =
      purchaseSerialsCreateForPurchaseV352_(
        user,
        purchaseId,
        detailIds,
        supplierId,
        purchaseDate,
        paymentTerms,
        currency,
        items
      );

  } catch (error) {
    try {
      purchaseSerialsDeleteSyntheticForPurchaseV352_(
        purchaseId
      );
    } catch (cleanupSerialError) {}

    try {
      inventoryPurchaseDeleteDetailsV15_(
        purchaseId
      );
    } catch (cleanupDetailError) {}

    try {
      inventoryCatalogDeleteSyntheticRowsV3_(
        CYP.SHEETS.PURCHASES,
        'COMPRA_ID',
        [purchaseId]
      );
    } catch (cleanupPurchaseError) {}

    throw error;

  } finally {
    lock.releaseLock();
  }

  const stored =
    inventoryPurchaseFindByIdV15_(
      purchaseId
    );

  const auditId =
    writeAuditLog_({
      userId:
        user.userId,
      role:
        user.role,
      action:
        'INVENTARIO_COMPRA_CREAR',
      entity:
        CYP.SHEETS.PURCHASES,
      entityId:
        purchaseId,
      oldValue:
        '',
      newValue:
        JSON.stringify({
          purchase:
            inventoryPurchasePublicV15_(
              stored
            ),
          serialsDeclared:
            serialRecords.map(
              function(item) {
                return {
                  serialId:
                    item.serialId,
                  factorySerial:
                    item.factorySerial,
                  internalSerial:
                    item.internalSerial
                };
              }
            )
        }),
      reason:
        String(
          data.reason || ''
        ).trim(),
      result:
        'OK',
      detail:
        'Compra creada en BORRADOR con seriales físicos declarados. Los seriales permanecen PENDIENTE_RECEPCION y no generan stock ni Kardex.'
    });

  return {
    success: true,
    purchaseId:
      purchaseId,
    detailIds:
      detailIds,
    declaredSerialCount:
      serialRecords.length,
    serials:
      purchaseSerialsPublicV352_(
        purchaseId
      ),
    auditId:
      auditId,
    purchase:
      inventoryPurchasePublicV15_(
        stored
      )
  };
}


function createInventoryPurchase(input) { return createInventoryPurchase_(input || {}); }



function updateInventoryPurchase_(input) {
  inventoryPurchaseEnsureSchemaV15_();

  const data = input || {};

  const user =
    authorizeAction_(
      data.userId,
      CYP_INVENTORY_PURCHASES_V15.PERMISSION
    );

  const row =
    inventoryPurchaseFindByIdV15_(
      data.purchaseId
    );

  if (!row) {
    throw new Error(
      'La compra indicada no existe.'
    );
  }

  const currentStatus =
    normalizeHeader_(
      firstValue_(
        row,
        ['ESTADO'],
        ''
      )
    );

  if (
    [
      CYP_INVENTORY_PURCHASES_V15.STATUS.DRAFT,
      CYP_INVENTORY_PURCHASES_V15.STATUS.PENDING_INVOICE
    ].indexOf(currentStatus) === -1
  ) {
    throw new Error(
      'Solo una compra en BORRADOR o PENDIENTE_FACTURA puede editarse.'
    );
  }

  const existingSerials =
    purchaseSerialsByPurchaseV352_(
      data.purchaseId
    );

  const hasReceivedSerial =
    existingSerials.some(
      function(serialRow) {
        return (
          normalizeHeader_(
            firstValue_(
              serialRow,
              ['ESTADO_SERIAL'],
              ''
            )
          ) !==
          CYP_PURCHASE_SERIALS_V352.INITIAL_STATE
        );
      }
    );

  if (hasReceivedSerial) {
    throw new Error(
      'La compra ya contiene seriales procesados fuera de PENDIENTE_RECEPCION y no puede editarse.'
    );
  }

  const before =
    inventoryPurchasePublicV15_(
      row
    );

  const supplierId =
    data.supplierId !== undefined
      ? String(
          firstValue_(
            inventoryPurchaseRequireSupplierV15_(
              data.supplierId
            ),
            ['PROVEEDOR_ID'],
            ''
          )
        ).trim().toUpperCase()
      : String(
          firstValue_(
            row,
            ['PROVEEDOR_ID'],
            ''
          )
        ).trim().toUpperCase();

  const supplier =
    inventoryPurchaseRequireSupplierV15_(
      supplierId
    );

  if (data.items === undefined) {
    throw new Error(
      'FASE 35.2 requiere reenviar ITEMS con todos sus seriales al editar una compra serializada.'
    );
  }

  const items =
    inventoryPurchaseNormalizeItemsV15_(
      data.items
    );

  const totals =
    inventoryPurchaseTotalsV15_(
      items
    );

  const currency =
    data.currency !== undefined
      ? inventoryPurchaseCurrencyV15_(
          data.currency
        )
      : inventoryPurchaseCurrencyV15_(
          firstValue_(
            row,
            ['MONEDA'],
            'DOP'
          )
        );

  if (currency !== 'DOP') {
    throw new Error(
      'FASE 35.2 opera compras en DOP.'
    );
  }

  const paymentTerms =
    purchaseSerialsNormalizeModalityV352_(
      data.paymentTerms !== undefined
        ? data.paymentTerms
        : firstValue_(
            row,
            ['CONDICION_PAGO'],
            firstValue_(
              supplier,
              ['CONDICION_PAGO'],
              'CONTADO'
            )
          )
    );

  if (
    paymentTerms ===
      'CONTADO'
  ) {
    validateCashPurchaseContractV3518_({
      supplierId:
        supplierId,
      items:
        items
    });
  }

  if (
    paymentTerms ===
      'CREDITO'
  ) {
    validateCreditPurchaseContractV3519_({
      supplierId:
        supplierId,
      items:
        items
    });
  }

  if (
    paymentTerms ===
      'CONSIGNACION'
  ) {
    validateConsignmentPurchaseContractV3520_({
      supplierId:
        supplierId,
      items:
        items
    });
  }

  const purchaseDate =
    data.purchaseDate !== undefined
      ? inventoryPurchaseDateV15_(
          data.purchaseDate,
          'FECHA_COMPRA'
        )
      : inventoryPurchaseDateV15_(
          firstValue_(
            row,
            ['FECHA_COMPRA'],
            inventoryPurchaseTodayV15_()
          ),
          'FECHA_COMPRA'
        );

  const version =
    Math.max(
      1,
      number_(
        firstValue_(
          row,
          ['VERSION'],
          1
        )
      )
    ) + 1;

  const now =
    inventoryPurchaseNowV15_();

  const oldSerialSnapshot =
    existingSerials.map(
      serialIdentityPublicV351_
    );

  const oldItems =
    before.items.map(function(item) {
      const serials =
        oldSerialSnapshot
          .filter(function(serial) {
            return (
              serial.productId ===
              item.productId
            );
          })
          .map(function(serial) {
            return {
              factorySerial:
                serial.factorySerial,
              internalSerial:
                serial.internalSerial
            };
          });

      return {
        productId:
          item.productId,
        quantity:
          item.quantityOrdered,
        unitCost:
          item.unitCost,
        serials:
          serials
      };
    });

  const lock =
    LockService.getScriptLock();

  lock.waitLock(30000);

  try {
    const current =
      inventoryPurchaseFindByIdV15_(
        data.purchaseId
      );

    const liveStatus =
      current
        ? normalizeHeader_(
            firstValue_(
              current,
              ['ESTADO'],
              ''
            )
          )
        : '';

    if (
      !current ||
      [
        CYP_INVENTORY_PURCHASES_V15.STATUS.DRAFT,
        CYP_INVENTORY_PURCHASES_V15.STATUS.PENDING_INVOICE
      ].indexOf(liveStatus) === -1
    ) {
      throw new Error(
        'La compra dejó de estar disponible para edición.'
      );
    }

    const liveSerials =
      purchaseSerialsByPurchaseV352_(
        data.purchaseId
      );

    if (
      liveSerials.some(function(serialRow) {
        return (
          normalizeHeader_(
            firstValue_(
              serialRow,
              ['ESTADO_SERIAL'],
              ''
            )
          ) !==
          CYP_PURCHASE_SERIALS_V352.INITIAL_STATE
        );
      })
    ) {
      throw new Error(
        'La compra recibió procesamiento de seriales durante la edición.'
      );
    }

    purchaseSerialsDeleteSyntheticForPurchaseV352_(
      data.purchaseId
    );

    inventoryPurchaseDeleteDetailsV15_(
      data.purchaseId
    );

    const detailIds =
      inventoryPurchaseAppendDetailsV15_(
        String(
          data.purchaseId
        ).trim().toUpperCase(),
        items,
        supplierId
      );

    purchaseSerialsCreateForPurchaseV352_(
      user,
      String(
        data.purchaseId
      ).trim().toUpperCase(),
      detailIds,
      supplierId,
      purchaseDate,
      paymentTerms,
      currency,
      items
    );

    inventoryCatalogUpdateRowV3_(
      CYP.SHEETS.PURCHASES,
      current._row,
      {
        PROVEEDOR_ID:
          supplierId,
        FECHA_COMPRA:
          purchaseDate,
        REFERENCIA_PROVEEDOR:
          data.supplierReference !== undefined
            ? String(
                data.supplierReference || ''
              ).trim()
            : firstValue_(
                current,
                ['REFERENCIA_PROVEEDOR'],
                ''
              ),
        CONDICION_PAGO:
          paymentTerms,
        MONEDA:
          currency,
        SUBTOTAL:
          totals.subtotal,
        ITBIS:
          totals.tax,
        TOTAL:
          totals.total,
        OBSERVACION:
          data.observation !== undefined
            ? String(
                data.observation || ''
              ).trim()
            : firstValue_(
                current,
                ['OBSERVACION'],
                ''
              ),
        VERSION:
          version,
        ACTUALIZADO_EN:
          now,
        ACTUALIZADO_POR:
          user.userId
      }
    );

  } catch (error) {
    /*
     * Si la nueva edición falla después de retirar las filas esperadas,
     * reconstruimos el snapshot anterior para no dejar la compra incompleta.
     */
    try {
      purchaseSerialsDeleteSyntheticForPurchaseV352_(
        data.purchaseId
      );

      inventoryPurchaseDeleteDetailsV15_(
        data.purchaseId
      );

      const restoredItems =
        inventoryPurchaseNormalizeItemsV15_(
          oldItems
        );

      const restoredDetailIds =
        inventoryPurchaseAppendDetailsV15_(
          String(
            data.purchaseId
          ).trim().toUpperCase(),
          restoredItems,
          String(
            firstValue_(
              row,
              ['PROVEEDOR_ID'],
              ''
            )
          ).trim().toUpperCase()
        );

      purchaseSerialsCreateForPurchaseV352_(
        user,
        String(
          data.purchaseId
        ).trim().toUpperCase(),
        restoredDetailIds,
        String(
          firstValue_(
            row,
            ['PROVEEDOR_ID'],
            ''
          )
        ).trim().toUpperCase(),
        inventoryPurchaseDateV15_(
          firstValue_(
            row,
            ['FECHA_COMPRA'],
            inventoryPurchaseTodayV15_()
          ),
          'FECHA_COMPRA'
        ),
        purchaseSerialsNormalizeModalityV352_(
          firstValue_(
            row,
            ['CONDICION_PAGO'],
            'CONTADO'
          )
        ),
        inventoryPurchaseCurrencyV15_(
          firstValue_(
            row,
            ['MONEDA'],
            'DOP'
          )
        ),
        restoredItems
      );
    } catch (restoreError) {}

    throw error;

  } finally {
    lock.releaseLock();
  }

  const updated =
    inventoryPurchaseFindByIdV15_(
      data.purchaseId
    );

  const auditId =
    writeAuditLog_({
      userId:
        user.userId,
      role:
        user.role,
      action:
        'INVENTARIO_COMPRA_EDITAR',
      entity:
        CYP.SHEETS.PURCHASES,
      entityId:
        String(
          data.purchaseId || ''
        ).trim().toUpperCase(),
      oldValue:
        JSON.stringify({
          purchase:
            before,
          serials:
            oldSerialSnapshot
        }),
      newValue:
        JSON.stringify({
          purchase:
            inventoryPurchasePublicV15_(
              updated
            ),
          serials:
            purchaseSerialsPublicV352_(
              data.purchaseId
            )
        }),
      reason:
        String(
          data.reason || ''
        ).trim(),
      result:
        'OK',
      detail:
        'Compra editable y seriales esperados actualizados. No genera stock.'
    });

  return {
    success: true,
    purchaseId:
      String(
        data.purchaseId || ''
      ).trim().toUpperCase(),
    declaredSerialCount:
      purchaseSerialsByPurchaseV352_(
        data.purchaseId
      ).length,
    serials:
      purchaseSerialsPublicV352_(
        data.purchaseId
      ),
    auditId:
      auditId,
    purchase:
      inventoryPurchasePublicV15_(
        updated
      )
  };
}


function updateInventoryPurchase(input) { return updateInventoryPurchase_(input || {}); }



function inventoryPurchaseChangeStatusV15_(input, expectedStatuses, newStatus, action) {
  inventoryPurchaseEnsureSchemaV15_();
  const data = input || {};
  const user = authorizeAction_(data.userId, CYP_INVENTORY_PURCHASES_V15.PERMISSION);
  const row = inventoryPurchaseFindByIdV15_(data.purchaseId);
  if (!row) throw new Error('La compra indicada no existe.');
  const currentStatus = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
  if (expectedStatuses.indexOf(currentStatus) === -1) throw new Error('Transición de estado no permitida desde ' + currentStatus + '.');
  const before = inventoryPurchasePublicV15_(row);
  const now = inventoryPurchaseNowV15_();
  inventoryCatalogUpdateRowV3_(CYP.SHEETS.PURCHASES, row._row, {
    ESTADO: newStatus,
    VERSION: Math.max(1, number_(firstValue_(row, ['VERSION'], 1))) + 1,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  });
  if (newStatus === CYP_INVENTORY_PURCHASES_V15.STATUS.CANCELLED) {
    inventoryPurchaseDetailRowsByPurchaseV15_(data.purchaseId).forEach(function(detail) {
      inventoryCatalogUpdateRowV3_(CYP.SHEETS.PURCHASE_DETAILS, detail._row, { ESTADO: CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.CANCELLED });
    });
  }
  const updated = inventoryPurchaseFindByIdV15_(data.purchaseId);
  const auditId = writeAuditLog_({
    userId: user.userId, role: user.role, action: action, entity: CYP.SHEETS.PURCHASES,
    entityId: String(data.purchaseId || '').trim().toUpperCase(), oldValue: JSON.stringify(before),
    newValue: JSON.stringify(inventoryPurchasePublicV15_(updated)), reason: String(data.reason || '').trim(), result: 'OK',
    detail: 'Cambio de estado de compra. No modifica stock; la recepción física se procesa en FASE 16.'
  });
  return { success: true, purchaseId: String(data.purchaseId || '').trim().toUpperCase(), status: newStatus, auditId: auditId, purchase: inventoryPurchasePublicV15_(updated) };
}



function approveInventoryPurchase_(input) {
  inventoryPurchaseEnsureSchemaV15_();
  const data = input || {};
  const user = authorizeAction_(data.userId, CYP_INVENTORY_PURCHASES_V15.PERMISSION);
  const row = inventoryPurchaseFindByIdV15_(data.purchaseId);
  if (!row) throw new Error('La compra indicada no existe.');
  if (normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== CYP_INVENTORY_PURCHASES_V15.STATUS.PENDING) {
    throw new Error('Solo una compra PENDIENTE con factura puede aprobarse.');
  }
  if (!inventoryPurchaseHasValidInvoiceV15_(row)) throw new Error('No se puede aprobar la compra sin factura válida del proveedor.');
  const approval =
    inventoryPurchaseChangeStatusV15_(
      {
        userId:
          user.userId,
        purchaseId:
          data.purchaseId,
        reason:
          data.reason
      },
      [
        CYP_INVENTORY_PURCHASES_V15.STATUS.PENDING
      ],
      CYP_INVENTORY_PURCHASES_V15.STATUS.APPROVED,
      'INVENTARIO_COMPRA_APROBAR'
    );

  /*
   * F35.19:
   * La aprobación convierte la compra CREDITO en obligación contractual
   * completa. La deuda nace por el TOTAL de la factura/compra, no por lo
   * recibido físicamente.
   */
  const creditEconomic =
    createCreditObligationForApprovedPurchaseV3519_({
      userId:
        user.userId,
      purchaseId:
        data.purchaseId,
      reason:
        data.reason
    });

  approval.creditEconomic =
    creditEconomic;

  /*
   * F35.20:
   * Una compra CONSIGNACION aprobada queda formalizada sin deuda.
   * La CxP nacerá únicamente cuando un serial se venda.
   */
  const consignmentEconomic =
    prepareConsignmentApprovedPurchaseV3520_({
      userId:
        user.userId,
      purchaseId:
        data.purchaseId,
      reason:
        data.reason
    });

  approval.consignmentEconomic =
    consignmentEconomic;

  return approval;
}


function approveInventoryPurchase(input) { return approveInventoryPurchase_(input || {}); }



function cancelInventoryPurchase_(input) {
  const data =
    input || {};

  /*
   * F35.19:
   * si la compra CREDITO ya está APROBADA, primero verificamos que su CxP
   * pueda anularse. Una obligación con pagos no puede desaparecer.
   */
  validateCreditPurchaseCancellationV3519_({
    userId:
      data.userId,
    purchaseId:
      data.purchaseId
  });

  const result =
    inventoryPurchaseChangeStatusV15_(
      data,
      [
        CYP_INVENTORY_PURCHASES_V15.STATUS.DRAFT,
        CYP_INVENTORY_PURCHASES_V15.STATUS.PENDING_INVOICE,
        CYP_INVENTORY_PURCHASES_V15.STATUS.PENDING,
        CYP_INVENTORY_PURCHASES_V15.STATUS.APPROVED
      ],
      CYP_INVENTORY_PURCHASES_V15.STATUS.CANCELLED,
      'INVENTARIO_COMPRA_CANCELAR'
    );

  result.creditEconomic =
    cancelCreditObligationByPurchaseV3519_({
      userId:
        data.userId,
      purchaseId:
        data.purchaseId,
      reason:
        data.reason
    });

  return result;
}


function cancelInventoryPurchase(input) { return cancelInventoryPurchase_(input || {}); }



function getInventoryPurchase_(input) {
  inventoryPurchaseEnsureSchemaV15_();
  const data = input || {};
  authorizeAction_(data.userId, CYP_INVENTORY_PURCHASES_V15.PERMISSION);
  const row = inventoryPurchaseFindByIdV15_(data.purchaseId);
  if (!row) throw new Error('La compra indicada no existe.');
  return inventoryPurchasePublicV15_(row);
}


function getInventoryPurchase(input) { return getInventoryPurchase_(input || {}); }



function inventoryPurchaseApplyReceiptProgressV15_(purchaseId, receivedByDetailId) {
  inventoryPurchaseEnsureSchemaV15_();
  const purchase = inventoryPurchaseFindByIdV15_(purchaseId);
  if (!purchase) throw new Error('La compra indicada no existe.');
  const purchaseStatus = normalizeHeader_(firstValue_(purchase, ['ESTADO'], ''));
  if (purchaseStatus !== CYP_INVENTORY_PURCHASES_V15.STATUS.APPROVED && purchaseStatus !== CYP_INVENTORY_PURCHASES_V15.STATUS.PARTIAL) {
    throw new Error('La compra no está disponible para recepción.');
  }
  const receivedMap = receivedByDetailId || {};
  let allReceived = true;
  let anyReceived = false;
  inventoryPurchaseDetailRowsByPurchaseV15_(purchaseId).forEach(function(detail) {
    const detailId = String(firstValue_(detail, ['COMPRA_DETALLE_ID'], '')).trim().toUpperCase();
    const add = Number(receivedMap[detailId] || 0);
    if (!Number.isFinite(add) || add < 0) throw new Error('Cantidad recibida inválida.');
    const ordered = number_(firstValue_(detail, ['CANTIDAD_ORDENADA'], 0));
    const already = number_(firstValue_(detail, ['CANTIDAD_RECIBIDA'], 0));
    const next = Math.round((already + add + Number.EPSILON) * 1000000) / 1000000;
    if (next > ordered + 0.000001) throw new Error('La recepción supera la cantidad ordenada.');
    const pending = Math.max(0, Math.round((ordered - next + Number.EPSILON) * 1000000) / 1000000);
    let status = CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.PENDING;
    if (next > 0 && pending > 0) status = CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.PARTIAL;
    if (pending <= 0) status = CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.RECEIVED;
    inventoryCatalogUpdateRowV3_(CYP.SHEETS.PURCHASE_DETAILS, detail._row, {
      CANTIDAD_RECIBIDA: next, CANTIDAD_PENDIENTE: pending, ESTADO: status
    });
    if (next > 0) anyReceived = true;
    if (pending > 0) allReceived = false;
  });
  const newStatus = allReceived ? CYP_INVENTORY_PURCHASES_V15.STATUS.RECEIVED
    : (anyReceived ? CYP_INVENTORY_PURCHASES_V15.STATUS.PARTIAL : CYP_INVENTORY_PURCHASES_V15.STATUS.APPROVED);
  inventoryCatalogUpdateRowV3_(CYP.SHEETS.PURCHASES, purchase._row, {
    ESTADO: newStatus,
    VERSION: Math.max(1, number_(firstValue_(purchase, ['VERSION'], 1))) + 1,
    ACTUALIZADO_EN: inventoryPurchaseNowV15_()
  });
  return inventoryPurchasePublicV15_(inventoryPurchaseFindByIdV15_(purchaseId));
}



function inventoryReceiptNowV16_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryReceiptTodayV16_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd');
}



function inventoryReceiptRowsV16_() { return readSheetObjects_(CYP.SHEETS.RECEIPTS); }


function inventoryReceiptDetailRowsV16_() { return readSheetObjects_(CYP.SHEETS.RECEIPT_DETAILS); }



function inventoryReceiptFindByIdV16_(receiptId) {
  const id = String(receiptId || '').trim().toUpperCase();
  if (!id) throw new Error('RECEPCION_ID es obligatorio.');
  return inventoryReceiptRowsV16_().find(function(row) {
    return String(firstValue_(row, ['RECEPCION_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function inventoryReceiptFindByIdempotencyV16_(key) {
  const normalized = String(key || '').trim().toUpperCase();
  if (!normalized) return null;
  return inventoryReceiptRowsV16_().find(function(row) {
    return String(firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')).trim().toUpperCase() === normalized;
  }) || null;
}



function inventoryReceiptDetailsByReceiptV16_(receiptId) {
  const id = String(receiptId || '').trim().toUpperCase();
  return inventoryReceiptDetailRowsV16_().filter(function(row) {
    return String(firstValue_(row, ['RECEPCION_ID'], '')).trim().toUpperCase() === id;
  });
}



function inventoryReceiptGenerateIdV16_() { return inventoryCatalogGenerateIdV3_('REC-'); }


function inventoryReceiptDetailGenerateIdV16_() { return inventoryCatalogGenerateIdV3_('RECD-'); }



function inventoryReceiptPublicV16_(row, includeDetails) {
  if (!row) return null;
  const out = {
    receiptId: String(firstValue_(row, ['RECEPCION_ID'], '')).trim().toUpperCase(),
    purchaseId: String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase(),
    warehouseId: String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase(),
    receivedDate: inventoryPurchaseDateV15_(firstValue_(row, ['FECHA_RECEPCION'], ''), 'FECHA_RECEPCION'),
    documentReference: String(firstValue_(row, ['DOCUMENTO_REFERENCIA'], '')).trim(),
    idempotencyKey: String(firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')).trim().toUpperCase(),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim(),
    receivedBy: String(firstValue_(row, ['RECIBIDO_POR'], '')).trim().toUpperCase(),
    createdAt: firstValue_(row, ['CREADO_EN'], '')
  };
  if (includeDetails === true) {
    out.items = inventoryReceiptDetailsByReceiptV16_(out.receiptId).map(function(d) {
      const receiptDetailId =
        String(
          firstValue_(
            d,
            ['RECEPCION_DETALLE_ID'],
            ''
          )
        ).trim().toUpperCase();

      return {
        receiptDetailId:
          receiptDetailId,
        purchaseDetailId:
          String(
            firstValue_(
              d,
              ['COMPRA_DETALLE_ID'],
              ''
            )
          ).trim().toUpperCase(),
        productId:
          String(
            firstValue_(
              d,
              ['PRODUCTO_ID'],
              ''
            )
          ).trim().toUpperCase(),
        lotId:
          String(
            firstValue_(
              d,
              ['LOTE_ID'],
              ''
            )
          ).trim().toUpperCase(),
        quantityReceived:
          number_(
            firstValue_(
              d,
              ['CANTIDAD_RECIBIDA'],
              0
            )
          ),
        unitCost:
          number_(
            firstValue_(
              d,
              ['COSTO_UNITARIO'],
              0
            )
          ),
        movementId:
          String(
            firstValue_(
              d,
              ['MOVIMIENTO_ID'],
              ''
            )
          ).trim().toUpperCase(),
        serials:
          serialIdentityRowsV351_()
            .filter(function(serialRow) {
              return (
                String(
                  firstValue_(
                    serialRow,
                    ['RECEPCION_DETALLE_ID'],
                    ''
                  )
                ).trim().toUpperCase() ===
                receiptDetailId
              );
            })
            .map(
              serialIdentityPublicV351_
            )
      };
    });
  }
  return out;
}



function inventoryReceiptValidateItemsV16_(purchaseId, items) {
  if (!Array.isArray(items) || !items.length) {
    throw new Error(
      'La recepción debe contener al menos un producto.'
    );
  }

  const details =
    inventoryPurchaseDetailRowsByPurchaseV15_(
      purchaseId
    );

  const byId = {};

  details.forEach(function(d) {
    byId[
      String(
        firstValue_(
          d,
          ['COMPRA_DETALLE_ID'],
          ''
        )
      ).trim().toUpperCase()
    ] = d;
  });

  const seen = {};
  const seenSerialIds = {};

  return items.map(function(item) {
    const detailId =
      String(
        item.purchaseDetailId || ''
      ).trim().toUpperCase();

    if (!detailId || !byId[detailId]) {
      throw new Error(
        'COMPRA_DETALLE_ID inválido para la compra.'
      );
    }

    if (seen[detailId]) {
      throw new Error(
        'COMPRA_DETALLE_ID duplicado dentro de la recepción.'
      );
    }

    seen[detailId] = true;

    const detail =
      byId[detailId];

    const quantity =
      inventoryMovementStrictPositiveV11_(
        item.quantityReceived,
        'CANTIDAD_RECIBIDA'
      );

    const pending =
      number_(
        firstValue_(
          detail,
          ['CANTIDAD_PENDIENTE'],
          0
        )
      );

    if (
      quantity >
      pending + 0.000001
    ) {
      throw new Error(
        'La recepción supera la cantidad pendiente de la compra.'
      );
    }

    if (
      Math.abs(
        quantity -
        Math.round(quantity)
      ) >
      0.0000001
    ) {
      throw new Error(
        'Una recepción serializada debe manejar unidades enteras.'
      );
    }

    const productId =
      String(
        firstValue_(
          detail,
          ['PRODUCTO_ID'],
          ''
        )
      ).trim().toUpperCase();

    const product =
      inventoryMovementProductV11_(
        productId
      );

    const productPublic =
      inventoryProductPublicV4_(
        product
      );

    const unitCost =
      number_(
        firstValue_(
          detail,
          ['COSTO_UNITARIO'],
          0
        )
      );

    if (!(unitCost > 0)) {
      throw new Error(
        'La línea de compra no tiene COSTO_UNITARIO válido.'
      );
    }

    const lotControlled =
      booleanValue_(
        firstValue_(
          product,
          ['CONTROL_LOTE'],
          false
        )
      );

    if (
      lotControlled &&
      !String(
        item.supplierLotCode || ''
      ).trim()
    ) {
      throw new Error(
        'CODIGO_LOTE_PROVEEDOR es obligatorio para productos con CONTROL_LOTE activo.'
      );
    }

    const serialInputs =
      Array.isArray(item.serials)
        ? item.serials
        : [];

    const matchedSerials = [];

    if (productPublic.inventoryItem === true) {
      if (
        productPublic.serialControl !==
        true
      ) {
        throw new Error(
          'El producto inventariable debe tener CONTROL_SERIAL activo.'
        );
      }

      if (
        serialInputs.length !==
        Math.round(quantity)
      ) {
        throw new Error(
          'La recepción requiere exactamente ' +
          Math.round(quantity) +
          ' serial(es) físicos para el producto ' +
          productId +
          '.'
        );
      }

      const declared =
        purchaseSerialsByPurchaseV352_(
          purchaseId
        ).filter(function(serialRow) {
          return (
            String(
              firstValue_(
                serialRow,
                ['COMPRA_DETALLE_ID'],
                ''
              )
            ).trim().toUpperCase() ===
              detailId &&
            normalizeHeader_(
              firstValue_(
                serialRow,
                ['ESTADO_SERIAL'],
                ''
              )
            ) ===
              CYP_PURCHASE_SERIALS_V352
                .INITIAL_STATE
          );
        });

      serialInputs.forEach(
        function(serialInput, serialIndex) {
          const source =
            typeof serialInput === 'string'
              ? {
                  factorySerial:
                    serialInput
                }
              : (
                  serialInput &&
                  typeof serialInput === 'object'
                    ? serialInput
                    : {}
                );

          const scanned =
            serialIdentityNormalizeSerialV351_(
              source.factorySerial
            );

          if (!scanned) {
            throw new Error(
              'SERIAL_FABRICA es obligatorio en recepción para la unidad ' +
              (serialIndex + 1) +
              '.'
            );
          }

          const matched =
            declared.find(
              function(serialRow) {
                return (
                  serialIdentityNormalizeSerialV351_(
                    firstValue_(
                      serialRow,
                      ['SERIAL_FABRICA'],
                      ''
                    )
                  ) ===
                  scanned
                );
              }
            );

          if (!matched) {
            throw new Error(
              'SERIAL_NO_DECLARADO_EN_COMPRA: ' +
              scanned +
              '. Debe coincidir con la compra o ser sustituido previamente por ADMIN.'
            );
          }

          const serialId =
            String(
              firstValue_(
                matched,
                ['SERIAL_ID'],
                ''
              )
            ).trim().toUpperCase();

          if (seenSerialIds[serialId]) {
            throw new Error(
              'El mismo serial fue escaneado más de una vez en la recepción.'
            );
          }

          seenSerialIds[serialId] =
            true;

          matchedSerials.push(
            matched
          );
        }
      );
    } else if (serialInputs.length) {
      throw new Error(
        'Un producto no inventariable no debe recibir seriales físicos.'
      );
    }

    return {
      purchaseDetailId:
        detailId,
      productId:
        productId,
      product:
        product,
      quantity:
        quantity,
      unitCost:
        unitCost,
      lotControlled:
        lotControlled,
      supplierLotCode:
        String(
          item.supplierLotCode || ''
        ).trim(),
      expirationDate:
        item.expirationDate
          ? inventoryLotNormalizeDateV14_(
              item.expirationDate,
              'FECHA_VENCIMIENTO',
              true
            )
          : '',
      serialRows:
        matchedSerials
    };
  });
}


function inventoryReceiptCreateLotV16_(context) {
  const supplierLotCode = String(context.supplierLotCode || '').trim();
  if (!context.receiptId) throw new Error('RECEPCION_ID es obligatorio para crear un lote.');
  const receipt = inventoryReceiptFindByIdV16_(context.receiptId);
  if (!receipt) throw new Error('No se puede crear un lote sin una recepción válida.');

  const duplicate = inventoryLotRowsV14_().find(function(row) {
    return String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === context.productId &&
      supplierLotCode && normalizeHeader_(firstValue_(row, ['CODIGO_LOTE_PROVEEDOR'], '')) === normalizeHeader_(supplierLotCode);
  });
  if (duplicate) throw new Error('CODIGO_LOTE_PROVEEDOR duplicado para el producto.');

  const lotId = inventoryLotGenerateIdV14_();
  const now = inventoryLotNowV14_();
  inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_LOTS, {
    LOTE_ID: lotId,
    PRODUCTO_ID: context.productId,
    PROVEEDOR_ID: context.supplierId,
    COMPRA_ID: context.purchaseId,
    RECEPCION_ID: context.receiptId,
    CODIGO_LOTE_PROVEEDOR: supplierLotCode,
    FECHA_RECEPCION: context.receivedDate,
    FECHA_VENCIMIENTO: context.expirationDate || '',
    CANTIDAD_INICIAL: 0,
    CANTIDAD_ACTUAL: 0,
    COSTO_UNITARIO: context.unitCost,
    ESTADO: 'AGOTADO',
    CREADO_EN: now,
    CREADO_POR: context.userId,
    ACTUALIZADO_EN: now
  });
  const auditId = writeAuditLog_({
    userId: context.userId,
    role: CYP_ROLES.ADMIN,
    action: 'INVENTARIO_LOTE_CREAR_DESDE_RECEPCION',
    entity: CYP.SHEETS.INVENTORY_LOTS,
    entityId: lotId,
    oldValue: '',
    newValue: JSON.stringify(inventoryLotPublicV14_(inventoryLotFindByIdV14_(lotId), true)),
    reason: 'Lote originado por recepción ' + context.receiptId,
    result: 'OK',
    detail: 'El lote no genera stock por sí mismo; la entrada física se registra mediante ENTRADA_RECEPCION.'
  });
  return { lotId: lotId, auditId: auditId };
}



function inventoryReceiptEnsureOfficialCostV16_(context) {
  const current = inventoryCostCurrentRowsForProductV5_(context.productId);
  const currentCost = current.length ? number_(firstValue_(current[0], ['COSTO_UNITARIO'], 0)) : 0;
  if (Math.abs(currentCost - context.unitCost) < 0.000001) {
    return { changed: false, costId: current.length ? String(firstValue_(current[0], ['COSTO_ID'], '')).trim().toUpperCase() : '', auditId: '' };
  }
  const result = registerInventoryCost_({
    userId: context.userId,
    productId: context.productId,
    unitCost: context.unitCost,
    currency: 'DOP',
    supplierId: context.supplierId,
    purchaseId: context.purchaseId,
    receiptId: context.receiptId,
    lotId: context.lotId || '',
    reason: 'Costo confirmado por recepción física ' + context.receiptId
  });
  return { changed: true, costId: result.costId, auditId: result.auditId || '' };
}



function inventoryReceiptRecomputePurchaseProgressV16_(purchaseId) {
  const purchase = inventoryPurchaseFindByIdV15_(purchaseId);
  if (!purchase) throw new Error('La compra indicada no existe.');
  const appliedReceiptIds = {};
  inventoryReceiptRowsV16_().forEach(function(r) {
    if (String(firstValue_(r, ['COMPRA_ID'], '')).trim().toUpperCase() === String(purchaseId).trim().toUpperCase() &&
        normalizeHeader_(firstValue_(r, ['ESTADO'], '')) === CYP_INVENTORY_RECEIPTS_V16.STATUS.APPLIED) {
      appliedReceiptIds[String(firstValue_(r, ['RECEPCION_ID'], '')).trim().toUpperCase()] = true;
    }
  });
  let anyReceived = false;
  let allReceived = true;
  inventoryPurchaseDetailRowsByPurchaseV15_(purchaseId).forEach(function(detail) {
    const detailId = String(firstValue_(detail, ['COMPRA_DETALLE_ID'], '')).trim().toUpperCase();
    const ordered = number_(firstValue_(detail, ['CANTIDAD_ORDENADA'], 0));
    let received = 0;
    inventoryReceiptDetailRowsV16_().forEach(function(rd) {
      const rid = String(firstValue_(rd, ['RECEPCION_ID'], '')).trim().toUpperCase();
      if (!appliedReceiptIds[rid]) return;
      if (String(firstValue_(rd, ['COMPRA_DETALLE_ID'], '')).trim().toUpperCase() !== detailId) return;
      received += number_(firstValue_(rd, ['CANTIDAD_RECIBIDA'], 0));
    });
    received = Math.round((received + Number.EPSILON) * 1000000) / 1000000;
    const pending = Math.max(0, Math.round((ordered - received + Number.EPSILON) * 1000000) / 1000000);
    let status = CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.PENDING;
    if (received > 0 && pending > 0) status = CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.PARTIAL;
    if (pending <= 0) status = CYP_INVENTORY_PURCHASES_V15.DETAIL_STATUS.RECEIVED;
    inventoryCatalogUpdateRowV3_(CYP.SHEETS.PURCHASE_DETAILS, detail._row, {
      CANTIDAD_RECIBIDA: received,
      CANTIDAD_PENDIENTE: pending,
      ESTADO: status
    });
    if (received > 0) anyReceived = true;
    if (pending > 0) allReceived = false;
  });
  const nextStatus = allReceived ? CYP_INVENTORY_PURCHASES_V15.STATUS.RECEIVED
    : (anyReceived ? CYP_INVENTORY_PURCHASES_V15.STATUS.PARTIAL : CYP_INVENTORY_PURCHASES_V15.STATUS.APPROVED);
  inventoryCatalogUpdateRowV3_(CYP.SHEETS.PURCHASES, purchase._row, {
    ESTADO: nextStatus,
    VERSION: Math.max(1, number_(firstValue_(purchase, ['VERSION'], 1))) + 1,
    ACTUALIZADO_EN: inventoryPurchaseNowV15_()
  });
  return inventoryPurchasePublicV15_(inventoryPurchaseFindByIdV15_(purchaseId));
}


/* ==========================================================================
 * FASE 35.3 — RECEPCIÓN Y VALIDACIÓN FÍSICA DEL SERIAL
 * Version: INV-BP-35.30
 * ========================================================================== */

const CYP_RECEIPT_SERIALS_V353 = Object.freeze({
  MODULE_VERSION: 'INV-BP-35.31',

  STATES: Object.freeze({
    PENDING:
      'PENDIENTE_RECEPCION',
    AVAILABLE:
      'DISPONIBLE'
  }),

  EVENTS: Object.freeze({
    RECEIVED:
      'SERIAL_RECEPCION_CONFIRMADA',
    RECEIPT_REVERSED:
      'SERIAL_RECEPCION_ANULADA',
    SUBSTITUTED:
      'SERIAL_SUSTITUCION_APROBADA'
  })
});



function registerInventoryReceipt_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error(
      'Debe suministrarse la información de la recepción.'
    );
  }

  const user =
    authorizeAction_(
      input.userId,
      CYP_INVENTORY_RECEIPTS_V16.PERMISSION
    );

  const purchaseId =
    String(
      input.purchaseId || ''
    ).trim().toUpperCase();

  const purchase =
    inventoryPurchaseFindByIdV15_(
      purchaseId
    );

  if (!purchase) {
    throw new Error(
      'La compra indicada no existe.'
    );
  }

  const warehouse =
    inventoryMovementWarehouseV11_(
      input.warehouseId,
      'PERMITE_RECEPCION'
    );

  const warehouseId =
    String(
      firstValue_(
        warehouse,
        ['ALMACEN_ID'],
        ''
      )
    ).trim().toUpperCase();

  const receivedDate =
    inventoryPurchaseDateV15_(
      input.receivedDate ||
      inventoryReceiptTodayV16_(),
      'FECHA_RECEPCION'
    );

  const idempotencyKey =
    String(
      input.idempotencyKey || ''
    ).trim().toUpperCase();

  if (!idempotencyKey) {
    throw new Error(
      'CLAVE_IDEMPOTENCIA es obligatoria.'
    );
  }

  /*
   * La idempotencia se resuelve ANTES de validar el estado actual de la compra.
   * Una recepción válida puede haber dejado la compra en RECIBIDA; un reintento
   * con la misma clave debe devolver la recepción original y no fallar por ese
   * cambio de estado posterior.
   */
  const existing =
    inventoryReceiptFindByIdempotencyV16_(
      idempotencyKey
    );

  if (existing) {
    if (
      String(
        firstValue_(
          existing,
          ['COMPRA_ID'],
          ''
        )
      ).trim().toUpperCase() !==
        purchaseId ||
      String(
        firstValue_(
          existing,
          ['ALMACEN_ID'],
          ''
        )
      ).trim().toUpperCase() !==
        warehouseId
    ) {
      throw new Error(
        'CLAVE_IDEMPOTENCIA ya utilizada por una recepción diferente.'
      );
    }

    if (
      normalizeHeader_(
        firstValue_(
          existing,
          ['ESTADO'],
          ''
        )
      ) !==
      CYP_INVENTORY_RECEIPTS_V16
        .STATUS.APPLIED
    ) {
      throw new Error(
        'La recepción asociada a esta CLAVE_IDEMPOTENCIA no está APLICADA.'
      );
    }

    return {
      success: true,
      idempotent: true,
      receiptId:
        String(
          firstValue_(
            existing,
            ['RECEPCION_ID'],
            ''
          )
        ).trim().toUpperCase(),
      receipt:
        inventoryReceiptPublicV16_(
          existing,
          true
        ),
      auditIds: []
    };
  }

  const purchaseStatus =
    normalizeHeader_(
      firstValue_(
        purchase,
        ['ESTADO'],
        ''
      )
    );

  if (
    [
      CYP_INVENTORY_PURCHASES_V15.STATUS.APPROVED,
      CYP_INVENTORY_PURCHASES_V15.STATUS.PARTIAL
    ].indexOf(purchaseStatus) === -1
  ) {
    throw new Error(
      'Solo una compra APROBADA o PARCIALMENTE_RECIBIDA puede recibirse.'
    );
  }

  if (
    !inventoryPurchaseHasValidInvoiceV15_(
      purchase
    )
  ) {
    throw new Error(
      'La compra no tiene una factura válida en Drive.'
    );
  }

  /*
   * Validamos absolutamente todos los seriales contra compra ANTES de
   * escribir recepción, stock o Kardex. Un serial diferente bloquea aquí.
   */
  const normalizedItems =
    inventoryReceiptValidateItemsV16_(
      purchaseId,
      input.items
    );

  const supplierId =
    String(
      firstValue_(
        purchase,
        ['PROVEEDOR_ID'],
        ''
      )
    ).trim().toUpperCase();

  const receiptId =
    inventoryReceiptGenerateIdV16_();

  const createdAt =
    inventoryReceiptNowV16_();

  const auditIds = [];
  const serialEventIds = [];

  inventoryCatalogAppendV3_(
    CYP.SHEETS.RECEIPTS,
    {
      RECEPCION_ID:
        receiptId,
      COMPRA_ID:
        purchaseId,
      ALMACEN_ID:
        warehouseId,
      FECHA_RECEPCION:
        receivedDate,
      DOCUMENTO_REFERENCIA:
        String(
          input.documentReference || ''
        ).trim(),
      CLAVE_IDEMPOTENCIA:
        idempotencyKey,
      ESTADO:
        CYP_INVENTORY_RECEIPTS_V16
          .STATUS.APPLIED,
      OBSERVACION:
        String(
          input.observation || ''
        ).trim(),
      RECIBIDO_POR:
        user.userId,
      CREADO_EN:
        createdAt
    }
  );

  try {
    let fifoOrder =
      receiptSerialNextFifoOrderV353_();

    normalizedItems.forEach(
      function(item, index) {
        let lotId = '';

        if (item.lotControlled) {
          const lot =
            inventoryReceiptCreateLotV16_({
              userId:
                user.userId,
              receiptId:
                receiptId,
              purchaseId:
                purchaseId,
              supplierId:
                supplierId,
              productId:
                item.productId,
              supplierLotCode:
                item.supplierLotCode,
              receivedDate:
                receivedDate,
              expirationDate:
                item.expirationDate,
              unitCost:
                item.unitCost
            });

          lotId =
            lot.lotId;

          if (lot.auditId) {
            auditIds.push(
              lot.auditId
            );
          }
        }

        const costResult =
          inventoryReceiptEnsureOfficialCostV16_({
            userId:
              user.userId,
            productId:
              item.productId,
            unitCost:
              item.unitCost,
            supplierId:
              supplierId,
            purchaseId:
              purchaseId,
            receiptId:
              receiptId,
            lotId:
              lotId
          });

        if (costResult.auditId) {
          auditIds.push(
            costResult.auditId
          );
        }

        const movement =
          registerInventoryMovement_({
            userId:
              user.userId,
            productId:
              item.productId,
            warehouseId:
              warehouseId,
            lotId:
              lotId,
            movementType:
              'ENTRADA_RECEPCION',
            quantity:
              item.quantity,
            unitCostSnapshot:
              item.unitCost,
            originType:
              'RECEPCION',
            originId:
              receiptId,
            reference:
              String(
                input.documentReference ||
                firstValue_(
                  purchase,
                  ['REFERENCIA_PROVEEDOR'],
                  ''
                ) ||
                ''
              ).trim(),
            idempotencyKey:
              idempotencyKey +
              '-ITEM-' +
              String(index + 1),
            reason:
              'Recepción física de compra ' +
              purchaseId,
            observation:
              String(
                input.observation || ''
              ).trim(),
            commercialDate:
              receivedDate,
            receiptControlled:
              true
          });

        if (movement.auditId) {
          auditIds.push(
            movement.auditId
          );
        }

        const receiptDetailId =
          inventoryReceiptDetailGenerateIdV16_();

        inventoryCatalogAppendV3_(
          CYP.SHEETS.RECEIPT_DETAILS,
          {
            RECEPCION_DETALLE_ID:
              receiptDetailId,
            RECEPCION_ID:
              receiptId,
            COMPRA_DETALLE_ID:
              item.purchaseDetailId,
            PRODUCTO_ID:
              item.productId,
            LOTE_ID:
              lotId,
            CANTIDAD_RECIBIDA:
              item.quantity,
            COSTO_UNITARIO:
              item.unitCost,
            MOVIMIENTO_ID:
              movement.movementId
          }
        );

        item.serialRows.forEach(
          function(serialRow) {
            const confirmed =
              receiptSerialConfirmUnitV353_(
                {
                  userId:
                    user.userId,
                  purchaseId:
                    purchaseId,
                  warehouseId:
                    warehouseId,
                  receivedDate:
                    receivedDate,
                  receiptId:
                    receiptId,
                  lotId:
                    lotId
                },
                serialRow,
                receiptDetailId,
                fifoOrder
              );

            serialEventIds.push(
              confirmed.eventId
            );

            fifoOrder++;
          }
        );
      }
    );

    const updatedPurchase =
      inventoryReceiptRecomputePurchaseProgressV16_(
        purchaseId
      );

    /*
     * F35.18:
     * En CONTADO la recepción física es también el punto de reconocimiento
     * económico. No se crea CxP: el costo recibido queda liquidado con
     * capital CYP en la misma recepción.
     */
    const cashEconomicResult =
      applyCashReceiptEconomicsV3518_({
        userId:
          user.userId,
        purchaseId:
          purchaseId,
        receiptId:
          receiptId
      });

    if (
      cashEconomicResult &&
      Array.isArray(
        cashEconomicResult.auditIds
      )
    ) {
      cashEconomicResult.auditIds.forEach(
        function(id) {
          if (id) {
            auditIds.push(
              id
            );
          }
        }
      );
    }

    const receiptAuditId =
      writeAuditLog_({
        userId:
          user.userId,
        role:
          user.role,
        action:
          'INVENTARIO_RECEPCION_APLICAR',
        entity:
          CYP.SHEETS.RECEIPTS,
        entityId:
          receiptId,
        oldValue:
          '',
        newValue:
          JSON.stringify(
            inventoryReceiptPublicV16_(
              inventoryReceiptFindByIdV16_(
                receiptId
              ),
              true
            )
          ),
        reason:
          String(
            input.reason ||
            'Recepción física de compra'
          ).trim(),
        result:
          'OK',
        detail:
          'Recepción aplicada. Cada serial fue validado contra compra, pasó a DISPONIBLE y recibió orden FIFO. El stock aumentó una sola vez mediante ENTRADA_RECEPCION.'
      });

    auditIds.push(
      receiptAuditId
    );

    let leadTimeLearning =
      null;

    try {
      leadTimeLearning =
        refreshSupplierLeadTimeForReceiptV3528_({
          userId:
            user.userId,
          receiptId:
            receiptId,
          reason:
            'Aprendizaje automático por recepción aplicada.'
        });

      if (
        leadTimeLearning &&
        Array.isArray(
          leadTimeLearning.auditIds
        )
      ) {
        leadTimeLearning.auditIds
          .forEach(function(id) {
            if (id) {
              auditIds.push(
                id
              );
            }
          });
      }
    } catch (leadTimeError) {
      /*
       * Inteligencia derivada: nunca debe romper una recepción física válida.
       * El snapshot puede reconstruirse desde compras/recepciones.
       */
      leadTimeLearning = {
        success:
          false,
        nonFatal:
          true,
        error:
          leadTimeError.message
      };
    }

    return {
      success: true,
      idempotent: false,
      receiptId:
        receiptId,
      receipt:
        inventoryReceiptPublicV16_(
          inventoryReceiptFindByIdV16_(
            receiptId
          ),
          true
        ),
      purchase:
        updatedPurchase,
      cashEconomic:
        cashEconomicResult,
      leadTimeLearning:
        leadTimeLearning,
      serialEventIds:
        serialEventIds,
      auditIds:
        auditIds
    };

  } catch (error) {
    const header =
      inventoryReceiptFindByIdV16_(
        receiptId
      );

    if (header) {
      inventoryCatalogUpdateRowV3_(
        CYP.SHEETS.RECEIPTS,
        header._row,
        {
          ESTADO:
            CYP_INVENTORY_RECEIPTS_V16
              .STATUS.CANCELLED,
          OBSERVACION:
            'ERROR AL APLICAR: ' +
            error.message
        }
      );
    }

    throw error;
  }
}


function registerInventoryReceipt(input) { return registerInventoryReceipt_(input || {}); }



function getInventoryReceipt_(input) {
  const data = input || {};
  const user = authorizeAction_(data.userId, CYP_INVENTORY_RECEIPTS_V16.VIEW_PERMISSION);
  if (user.role === CYP_ROLES.VENDEDOR) throw new Error('ACCESO DENEGADO.');
  const row = inventoryReceiptFindByIdV16_(data.receiptId);
  if (!row) throw new Error('La recepción indicada no existe.');
  return inventoryReceiptPublicV16_(row, true);
}


function getInventoryReceipt(input) { return getInventoryReceipt_(input || {}); }



function cancelInventoryReceipt_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error(
      'Debe suministrarse la información de la anulación.'
    );
  }

  const user =
    authorizeAction_(
      input.userId,
      CYP_INVENTORY_RECEIPTS_V16.PERMISSION
    );

  const receipt =
    inventoryReceiptFindByIdV16_(
      input.receiptId
    );

  if (!receipt) {
    throw new Error(
      'La recepción indicada no existe.'
    );
  }

  if (
    normalizeHeader_(
      firstValue_(
        receipt,
        ['ESTADO'],
        ''
      )
    ) !==
    CYP_INVENTORY_RECEIPTS_V16
      .STATUS.APPLIED
  ) {
    throw new Error(
      'Solo una recepción APLICADA puede anularse.'
    );
  }

  const reason =
    String(
      input.reason || ''
    ).trim();

  if (!reason) {
    throw new Error(
      'MOTIVO es obligatorio para anular una recepción.'
    );
  }

  /*
   * Primero verificamos que ninguna unidad serializada haya avanzado
   * operacionalmente. En F35.3 debe seguir DISPONIBLE.
   */
  const serialRows =
    receiptSerialsByReceiptV353_(
      input.receiptId
    );

  serialRows.forEach(
    function(serialRow) {
      const serial =
        serialIdentityPublicV351_(
          serialRow
        );

      if (
        serial.state !==
        CYP_RECEIPT_SERIALS_V353
          .STATES.AVAILABLE
      ) {
        throw new Error(
          'La recepción no puede anularse porque el serial ' +
          serial.factorySerial +
          ' ya no está DISPONIBLE.'
        );
      }
    }
  );

  const auditIds = [];
  const serialEventIds = [];

  inventoryReceiptDetailsByReceiptV16_(
    input.receiptId
  ).forEach(function(detail, index) {
    const movementId =
      String(
        firstValue_(
          detail,
          ['MOVIMIENTO_ID'],
          ''
        )
      ).trim().toUpperCase();

    const movement =
      inventoryMovementFindByIdV11_(
        movementId
      );

    if (
      !movement ||
      normalizeHeader_(
        firstValue_(
          movement,
          ['ESTADO'],
          ''
        )
      ) !==
      'APLICADO'
    ) {
      throw new Error(
        'La recepción contiene un movimiento que ya no puede reversarse.'
      );
    }

    const reversal =
      reverseInventoryMovement_({
        userId:
          user.userId,
        movementId:
          movementId,
        reason:
          'Anulación de recepción ' +
          String(
            input.receiptId || ''
          ).trim().toUpperCase() +
          ': ' +
          reason,
        idempotencyKey:
          'REV-REC-' +
          String(
            input.receiptId || ''
          ).trim().toUpperCase() +
          '-' +
          String(index + 1)
      });

    if (reversal.auditId) {
      auditIds.push(
        reversal.auditId
      );
    }
  });

  serialRows.forEach(
    function(serialRow) {
      const reverted =
        receiptSerialRevertUnitV353_(
          user,
          serialRow,
          reason
        );

      serialEventIds.push(
        reverted.eventId
      );
    }
  );

  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.RECEIPTS,
    receipt._row,
    {
      ESTADO:
        CYP_INVENTORY_RECEIPTS_V16
          .STATUS.CANCELLED,
      OBSERVACION:
        String(
          firstValue_(
            receipt,
            ['OBSERVACION'],
            ''
          )
        ).trim() +
        ' | ANULADA: ' +
        reason
    }
  );

  const purchaseId =
    String(
      firstValue_(
        receipt,
        ['COMPRA_ID'],
        ''
      )
    ).trim().toUpperCase();

  const purchase =
    inventoryReceiptRecomputePurchaseProgressV16_(
      purchaseId
    );

  /*
   * F35.18:
   * La anulación física revierte también la porción económica reconocida
   * por esa recepción. Se recalcula desde las recepciones que continúan
   * APLICADAS.
   */
  const cashEconomic =
    recomputeCashPurchaseEconomicsV3518_({
      userId:
        user.userId,
      purchaseId:
        purchaseId,
      reason:
        'Recomposición económica por anulación de recepción.'
    });

  if (
    cashEconomic &&
    Array.isArray(
      cashEconomic.auditIds
    )
  ) {
    cashEconomic.auditIds.forEach(
      function(id) {
        if (id) {
          auditIds.push(
            id
          );
        }
      }
    );
  }

  const auditId =
    writeAuditLog_({
      userId:
        user.userId,
      role:
        user.role,
      action:
        'INVENTARIO_RECEPCION_ANULAR',
      entity:
        CYP.SHEETS.RECEIPTS,
      entityId:
        String(
          input.receiptId || ''
        ).trim().toUpperCase(),
      oldValue:
        JSON.stringify(
          inventoryReceiptPublicV16_(
            receipt,
            true
          )
        ),
      newValue:
        JSON.stringify(
          inventoryReceiptPublicV16_(
            inventoryReceiptFindByIdV16_(
              input.receiptId
            ),
            true
          )
        ),
      reason:
        reason,
      result:
        'OK',
      detail:
        'Recepción anulada mediante reversas de movimientos. Los seriales regresaron a PENDIENTE_RECEPCION y perdieron asignación FIFO/almacén.'
    });

  auditIds.push(
    auditId
  );

  let leadTimeLearning =
    null;

  try {
    leadTimeLearning =
      refreshSupplierLeadTimeForReceiptV3528_({
        userId:
          user.userId,
        receiptId:
          String(
            input.receiptId || ''
          ).trim().toUpperCase(),
        reason:
          'Recomposición por anulación de recepción.'
      });

    if (
      leadTimeLearning &&
      Array.isArray(
        leadTimeLearning.auditIds
      )
    ) {
      leadTimeLearning.auditIds
        .forEach(function(id) {
          if (id) {
            auditIds.push(
              id
            );
          }
        });
    }
  } catch (leadTimeError) {
    leadTimeLearning = {
      success:
        false,
      nonFatal:
        true,
      error:
        leadTimeError.message
    };
  }

  return {
    success: true,
    receiptId:
      String(
        input.receiptId || ''
      ).trim().toUpperCase(),
    receipt:
      inventoryReceiptPublicV16_(
        inventoryReceiptFindByIdV16_(
          input.receiptId
        ),
        true
      ),
    purchase:
      purchase,
    cashEconomic:
      cashEconomic,
    leadTimeLearning:
      leadTimeLearning,
    serialEventIds:
      serialEventIds,
    auditIds:
      auditIds
  };
}


function cancelInventoryReceipt(input) { return cancelInventoryReceipt_(input || {}); }

/* FASE 16: restricciones públicas aplicadas en los wrappers originales. */



function inventoryTransferNowV17_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryTransferDateV17_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd');
}



function inventoryTransferGenerateIdV17_(prefix) {
  return inventoryCatalogGenerateIdV3_(prefix || 'TRF-');
}



function inventoryTransferRowsV17_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_TRANSFERS);
}



function inventoryTransferDetailRowsV17_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_TRANSFER_DETAILS);
}



function inventoryTransferFindByIdV17_(transferId) {
  const id = String(transferId || '').trim().toUpperCase();
  if (!id) throw new Error('TRANSFERENCIA_ID es obligatorio.');
  return inventoryTransferRowsV17_().find(function(row) {
    return String(firstValue_(row, ['TRANSFERENCIA_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}

