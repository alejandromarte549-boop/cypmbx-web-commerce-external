/* Reference only: extracted named functions from CYP Legacy GS. Not deployable as-is. No authorization to connect to production. */

function quoteApartadoEarlyPayoff(input) {
  return quoteApartadoEarlyPayoff_(input);
}



function fiscalNowV24R1_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function fiscalFormatDateTimeV24R1_(date) {
  return Utilities.formatDate(date, CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function fiscalParseDateTimeV24R1_(value) {
  if (value === null || value === undefined || String(value).trim() === '') {
    return null;
  }

  if (value instanceof Date && !isNaN(value.getTime())) {
    const sheetTimeZone = getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ;
    const wallClock = Utilities.formatDate(value, sheetTimeZone, 'yyyy-MM-dd HH:mm:ss');
    return Utilities.parseDate(wallClock, CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
  }

  return Utilities.parseDate(String(value).trim(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function fiscalMoneyV24R1_(value, fieldName) {
  const name = String(fieldName || 'MONTO').trim();
  const n = Number(value);

  if (!Number.isFinite(n) || n < 0) {
    throw new Error(name + ' debe ser un numero mayor o igual que cero.');
  }

  return Math.round((n + Number.EPSILON) * 100) / 100;
}



function fiscalRateV24R1_(value) {
  const n = Number(value);

  if (!Number.isFinite(n) || n < 0 || n > 1) {
    throw new Error('TASA_ITBIS debe estar entre 0 y 1.');
  }

  return n;
}



function fiscalTextRequiredV24R1_(value, fieldName, maxLength) {
  const text = String(value || '').trim();

  if (!text) {
    throw new Error(String(fieldName || 'CAMPO') + ' es obligatorio.');
  }

  const max = Number(maxLength || 180);
  return text.substring(0, max);
}



function fiscalEnsureSheetV24R1_(sheetName, headers) {
  return inventoryBpEnsureSheetSchemaV2_({
    name: sheetName,
    headers: headers
  });
}



function fiscalEnsurePermissionsV24R1_() {
  const structure = getSheetHeaderMap_(CYP.SHEETS.PERMISSIONS);

  ['PERMISO', 'VENDEDOR', 'LIDER', 'ADMIN'].forEach(function(header) {
    if (!structure.map[header]) {
      throw new Error('FISCAL_PERMISSION_SCHEMA_INVALID:' + header);
    }
  });

  const definitions = [
    { PERMISO: CYP_FISCAL_V24R1.PERMISSIONS.REQUEST, VENDEDOR: true, LIDER: true, ADMIN: true },
    { PERMISO: CYP_FISCAL_V24R1.PERMISSIONS.AUTHORIZE, VENDEDOR: false, LIDER: true, ADMIN: true },
    { PERMISO: CYP_FISCAL_V24R1.PERMISSIONS.CONFIGURE, VENDEDOR: false, LIDER: false, ADMIN: true },
    { PERMISO: CYP_FISCAL_V24R1.PERMISSIONS.VIEW_HISTORY, VENDEDOR: false, LIDER: true, ADMIN: true }
  ];

  definitions.forEach(function(definition) {
    const permission = normalizeHeader_(definition.PERMISO);

    const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS).some(function(row) {
      return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === permission;
    });

    if (!exists) {
      inventoryBpAppendByHeadersV2_(CYP.SHEETS.PERMISSIONS, definition);
    }
  });

  return true;
}



function fiscalRowsV24R1_(sheetName) {
  return readSheetObjects_(sheetName);
}



function fiscalTaxTypeByIdV24R1_(taxTypeId) {
  const id = String(taxTypeId || '').trim().toUpperCase();

  if (!id) return null;

  return fiscalRowsV24R1_(CYP_FISCAL_V24R1.SHEETS.TAX_TYPES).find(function(row) {
    return String(firstValue_(row, ['TIPO_FISCAL_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function fiscalAuthByIdV24R1_(requestId) {
  const id = String(requestId || '').trim().toUpperCase();

  if (!id) return null;

  return fiscalRowsV24R1_(CYP_FISCAL_V24R1.SHEETS.AUTHORIZATIONS).find(function(row) {
    return String(firstValue_(row, ['SOLICITUD_FISCAL_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function fiscalAuditV24R1_(user, action, entity, entityId, reason, detail) {
  return writeAuditLog_({
    userId: user && user.userId || 'SYSTEM',
    role: user && user.role || 'SYSTEM',
    action: action,
    entity: entity,
    entityId: entityId,
    reason: String(reason || ''),
    result: 'OK',
    detail: String(detail || '')
  });
}



function fiscalGenerateIdV24R1_(prefix) {
  return inventoryCatalogGenerateIdV3_(String(prefix || 'FSC-'));
}



function fiscalGenerateTokenV24R1_() {
  const activeStates = [
    CYP_FISCAL_V24R1.STATUS.PENDING,
    CYP_FISCAL_V24R1.STATUS.AUTHORIZED
  ];

  const existing = fiscalRowsV24R1_(CYP_FISCAL_V24R1.SHEETS.AUTHORIZATIONS)
    .filter(function(row) {
      return activeStates.indexOf(
        normalizeHeader_(firstValue_(row, ['ESTADO'], ''))
      ) !== -1;
    })
    .map(function(row) {
      return String(firstValue_(row, ['TOKEN_6_DIGITOS'], '')).trim();
    });

  for (let attempt = 0; attempt < 20; attempt += 1) {
    const seed = Utilities.getUuid() + '|' + new Date().getTime() + '|' + attempt;
    const digest = Utilities.computeDigest(
      Utilities.DigestAlgorithm.SHA_256,
      seed,
      Utilities.Charset.UTF_8
    );

    let accumulator = 0;

    digest.slice(0, 8).forEach(function(byteValue) {
      const normalized = byteValue < 0 ? byteValue + 256 : byteValue;
      accumulator = ((accumulator * 257) + normalized) >>> 0;
    });

    const tokenNumber =
      CYP_FISCAL_V24R1.TOKEN_MIN +
      (accumulator % CYP_FISCAL_V24R1.TOKEN_RANGE);

    const token = String(tokenNumber);

    if (existing.indexOf(token) === -1) {
      return token;
    }
  }

  throw new Error('No fue posible generar un token fiscal unico.');
}



function fiscalTaxTypePublicV24R1_(row) {
  return {
    taxTypeId: String(firstValue_(row, ['TIPO_FISCAL_ID'], '')).trim(),
    code: String(firstValue_(row, ['CODIGO'], '')).trim(),
    name: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    rate: Number(firstValue_(row, ['TASA_ITBIS'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    version: Number(firstValue_(row, ['VERSION'], 1))
  };
}



function fiscalExpireRowIfNeededV24R1_(row) {
  const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));

  if (
    status !== CYP_FISCAL_V24R1.STATUS.PENDING &&
    status !== CYP_FISCAL_V24R1.STATUS.AUTHORIZED
  ) {
    return row;
  }

  const expiresAt = fiscalParseDateTimeV24R1_(
    firstValue_(row, ['EXPIRA_EN'], '')
  );

  if (!expiresAt || expiresAt.getTime() > new Date().getTime()) {
    return row;
  }

  inventoryCatalogUpdateRowV3_(
    CYP_FISCAL_V24R1.SHEETS.AUTHORIZATIONS,
    row._row,
    {
      ESTADO: CYP_FISCAL_V24R1.STATUS.EXPIRED,
      VERSION: Math.max(1, Number(firstValue_(row, ['VERSION'], 1))) + 1,
      ACTUALIZADO_EN: fiscalNowV24R1_(),
      ACTUALIZADO_POR: 'SYSTEM'
    }
  );

  return fiscalAuthByIdV24R1_(
    firstValue_(row, ['SOLICITUD_FISCAL_ID'], '')
  );
}



function fiscalManagerUsersV24R1_() {
  return getUsers_({ includeInactive: false }).filter(function(user) {
    return (
      user.role === CYP_ROLES.LIDER ||
      user.role === CYP_ROLES.ADMIN
    ) && hasPermission_(
      user.userId,
      CYP_FISCAL_V24R1.PERMISSIONS.AUTHORIZE
    );
  });
}



function fiscalCreateManagerNotificationsV24R1_(requestRow, sellerUser) {
  const notificationIds = [];

  fiscalManagerUsersV24R1_().forEach(function(manager) {
    const notification = taskCreateNotification3_7D_(
      manager.userId,
      {
        type: 'FISCAL_AUTH_REQUEST',
        title: 'Solicitud de factura fiscal',
        message:
          sellerUser.name +
          ' solicita autorizacion fiscal para ' +
          String(firstValue_(requestRow, ['DOCUMENTO_TIPO'], '')).trim() +
          ' ' +
          String(firstValue_(requestRow, ['DOCUMENTO_ID'], '')).trim() +
          '.',
        module: 'FISCAL',
        referenceType: 'SOLICITUD_FISCAL_ID',
        referenceId: String(
          firstValue_(requestRow, ['SOLICITUD_FISCAL_ID'], '')
        ).trim(),
        actor: {
          userId: sellerUser.userId,
          name: sellerUser.name,
          role: sellerUser.role
        },
        data: {
          sellerId: sellerUser.sellerId || '',
          customerId: String(firstValue_(requestRow, ['CLIENTE_ID'], '')).trim(),
          documentType: String(firstValue_(requestRow, ['DOCUMENTO_TIPO'], '')).trim(),
          documentId: String(firstValue_(requestRow, ['DOCUMENTO_ID'], '')).trim(),
          taxTypeId: String(firstValue_(requestRow, ['TIPO_FISCAL_ID'], '')).trim(),
          expiresAt: String(firstValue_(requestRow, ['EXPIRA_EN'], '')).trim()
        }
      }
    );

    if (notification && notification.notificationId) {
      notificationIds.push(notification.notificationId);
    }
  });

  return notificationIds;
}



function fiscalSellerPublicRequestV24R1_(row) {
  return {
    requestId: String(firstValue_(row, ['SOLICITUD_FISCAL_ID'], '')).trim(),
    sellerUserId: String(firstValue_(row, ['VENDEDOR_USUARIO_ID'], '')).trim(),
    sellerId: String(firstValue_(row, ['VENDEDOR_ID'], '')).trim(),
    customerId: String(firstValue_(row, ['CLIENTE_ID'], '')).trim(),
    documentType: String(firstValue_(row, ['DOCUMENTO_TIPO'], '')).trim(),
    documentId: String(firstValue_(row, ['DOCUMENTO_ID'], '')).trim(),
    baseReferenceAmount: Number(firstValue_(row, ['MONTO_BASE_REFERENCIA'], 0)),
    taxTypeId: String(firstValue_(row, ['TIPO_FISCAL_ID'], '')).trim(),
    taxTypeCode: String(firstValue_(row, ['TIPO_FISCAL_CODIGO_SNAPSHOT'], '')).trim(),
    taxTypeName: String(firstValue_(row, ['TIPO_FISCAL_NOMBRE_SNAPSHOT'], '')).trim(),
    taxRate: Number(firstValue_(row, ['TASA_ITBIS_SNAPSHOT'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    requestedAt: String(firstValue_(row, ['SOLICITADA_EN'], '')).trim(),
    expiresAt: String(firstValue_(row, ['EXPIRA_EN'], '')).trim(),
    authorizedAt: String(firstValue_(row, ['AUTORIZADA_EN'], '')).trim(),
    consumedAt: String(firstValue_(row, ['CONSUMIDA_EN'], '')).trim(),
    reason: String(firstValue_(row, ['MOTIVO'], '')).trim(),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim()
  };
}



function fiscalManagerPublicRequestV24R1_(row) {
  const publicRow = fiscalSellerPublicRequestV24R1_(row);

  publicRow.token = String(
    firstValue_(row, ['TOKEN_6_DIGITOS'], '')
  ).trim();

  publicRow.authorizedBy = String(
    firstValue_(row, ['AUTORIZADA_POR'], '')
  ).trim();

  publicRow.rejectedAt = String(
    firstValue_(row, ['RECHAZADA_EN'], '')
  ).trim();

  publicRow.rejectedBy = String(
    firstValue_(row, ['RECHAZADA_POR'], '')
  ).trim();

  publicRow.consumedBy = String(
    firstValue_(row, ['CONSUMIDA_POR'], '')
  ).trim();

  return publicRow;
}



function fiscalCalculateBaseLinesV24R1_(lines, rate) {
  if (!Array.isArray(lines) || !lines.length) {
    throw new Error('El documento debe contener al menos una linea.');
  }

  const taxRate = fiscalRateV24R1_(rate);

  const normalized = lines.map(function(line, index) {
    if (!line || typeof line !== 'object') {
      throw new Error('Linea fiscal invalida en posicion ' + (index + 1) + '.');
    }

    const quantity = Number(line.quantity);

    if (!Number.isFinite(quantity) || quantity <= 0) {
      throw new Error('CANTIDAD debe ser mayor que cero.');
    }

    const unitBaseAmount = fiscalMoneyV24R1_(
      line.unitBaseAmount,
      'MONTO_BASE_UNITARIO'
    );

    const base = fiscalMoneyV24R1_(
      quantity * unitBaseAmount,
      'BASE'
    );

    const tax = fiscalMoneyV24R1_(base * taxRate, 'ITBIS');
    const total = fiscalMoneyV24R1_(base + tax, 'TOTAL');

    return {
      productId: String(line.productId || '').trim().toUpperCase(),
      quantity: quantity,
      unitBaseAmount: unitBaseAmount,
      base: base,
      tax: tax,
      total: total
    };
  });

  const totals = normalized.reduce(function(acc, line) {
    acc.base = fiscalMoneyV24R1_(acc.base + line.base, 'BASE');
    acc.tax = fiscalMoneyV24R1_(acc.tax + line.tax, 'ITBIS');
    acc.total = fiscalMoneyV24R1_(acc.total + line.total, 'TOTAL');
    return acc;
  }, { base: 0, tax: 0, total: 0 });

  return {
    lines: normalized,
    base: totals.base,
    tax: totals.tax,
    total: totals.total
  };
}



function bpQuoteNowV25_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function bpQuoteGenerateIdV25_(prefix) {
  return inventoryCatalogGenerateIdV3_(String(prefix || 'COT-'));
}



function bpQuoteEnsureSheetV25_(name, headers) {
  return inventoryBpEnsureSheetSchemaV2_({
    name: name,
    headers: headers
  });
}



function bpQuoteEnsurePermissionsV25_() {
  const structure = getSheetHeaderMap_(CYP.SHEETS.PERMISSIONS);

  ['PERMISO', 'VENDEDOR', 'LIDER', 'ADMIN'].forEach(function(header) {
    if (!structure.map[header]) {
      throw new Error('BP_QUOTE_PERMISSION_SCHEMA_INVALID:' + header);
    }
  });

  const definitions = [
    {
      PERMISO: CYP_BP_QUOTE_V25.PERMISSIONS.CREATE,
      VENDEDOR: true,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_QUOTE_V25.PERMISSIONS.VIEW,
      VENDEDOR: true,
      LIDER: true,
      ADMIN: true
    }
  ];

  definitions.forEach(function(definition) {
    const permission = normalizeHeader_(definition.PERMISO);

    const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS).some(function(row) {
      return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === permission;
    });

    if (!exists) {
      inventoryBpAppendByHeadersV2_(CYP.SHEETS.PERMISSIONS, definition);
    }
  });

  return true;
}



function bpQuoteMasterRowsV25_() {
  return readSheetObjects_(CYP_BP_QUOTE_V25.SHEETS.MASTER);
}



function bpQuoteDetailRowsV25_() {
  return readSheetObjects_(CYP_BP_QUOTE_V25.SHEETS.DETAIL);
}



function bpQuoteFindByIdV25_(quoteId) {
  const id = String(quoteId || '').trim().toUpperCase();

  if (!id) {
    throw new Error('COTIZACION_ID es obligatorio.');
  }

  return bpQuoteMasterRowsV25_().find(function(row) {
    return String(
      firstValue_(row, ['COTIZACION_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}



function bpQuoteDetailsForIdV25_(quoteId) {
  const id = String(quoteId || '').trim().toUpperCase();

  return bpQuoteDetailRowsV25_().filter(function(row) {
    return String(
      firstValue_(row, ['COTIZACION_ID'], '')
    ).trim().toUpperCase() === id;
  });
}



function bpQuoteNormalizeModeV25_(value) {
  const mode = normalizeHeader_(value || '');

  const allowed = [
    CYP_BP_QUOTE_V25.MODES.CASH,
    CYP_BP_QUOTE_V25.MODES.FINANCING,
    CYP_BP_QUOTE_V25.MODES.LAYAWAY
  ];

  if (allowed.indexOf(mode) === -1) {
    throw new Error(
      'MODALIDAD invalida. Use CONTADO, FINANCIAMIENTO o APARTADO.'
    );
  }

  return mode;
}



function bpQuoteMoneyV25_(value, label) {
  const n = Number(value);

  if (!Number.isFinite(n) || n < 0) {
    throw new Error((label || 'MONTO') + ' debe ser un numero mayor o igual que cero.');
  }

  return Math.round((n + Number.EPSILON) * 100) / 100;
}



function bpQuotePositiveQuantityV25_(value) {
  const n = Number(value);

  if (!Number.isFinite(n) || n <= 0) {
    throw new Error('CANTIDAD debe ser mayor que cero.');
  }

  return Math.round((n + Number.EPSILON) * 1000000) / 1000000;
}



function bpQuoteProductRowV25_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  if (!id) throw new Error('PRODUCTO_ID es obligatorio.');

  const row = inventoryProductFindByIdV4_(id);

  if (!row) {
    throw new Error('El producto indicado no existe.');
  }

  if (
    normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== 'ACTIVO'
  ) {
    throw new Error('El producto indicado no esta ACTIVO.');
  }

  if (!booleanValue_(firstValue_(row, ['VENDIBLE'], false))) {
    throw new Error('El producto indicado no esta habilitado para venta.');
  }

  return row;
}



function bpQuoteStockV25_(productId, warehouseId) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();

  if (!warehouse) {
    throw new Error('ALMACEN_ID es obligatorio.');
  }

  inventoryMovementWarehouseV11_(warehouse, '');

  const row = inventoryStockFindPairV12_(product, warehouse);

  if (!row) {
    return {
      physicalStock: 0,
      reservedStock: 0,
      availableStock: 0,
      inTransitStock: 0
    };
  }

  return inventoryStockPublicV12_(row);
}



function bpQuotePublicMasterV25_(row) {
  if (!row) return null;

  return {
    quoteId: String(firstValue_(row, ['COTIZACION_ID'], '')).trim(),
    customerId: String(firstValue_(row, ['CLIENTE_ID'], '')).trim(),
    sellerUserId: String(firstValue_(row, ['VENDEDOR_USUARIO_ID'], '')).trim(),
    sellerId: String(firstValue_(row, ['VENDEDOR_ID'], '')).trim(),
    mode: normalizeHeader_(firstValue_(row, ['MODALIDAD'], '')),
    currency: String(firstValue_(row, ['MONEDA'], 'DOP')).trim().toUpperCase(),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    fiscal: booleanValue_(firstValue_(row, ['ES_FISCAL'], false)),
    fiscalRequestId: String(firstValue_(row, ['SOLICITUD_FISCAL_ID'], '')).trim(),
    taxTypeId: String(firstValue_(row, ['TIPO_FISCAL_ID'], '')).trim(),
    taxTypeCode: String(firstValue_(row, ['TIPO_FISCAL_CODIGO_SNAPSHOT'], '')).trim(),
    taxTypeName: String(firstValue_(row, ['TIPO_FISCAL_NOMBRE_SNAPSHOT'], '')).trim(),
    taxRate: Number(firstValue_(row, ['TASA_ITBIS_SNAPSHOT'], 0)),
    subtotal: bpQuoteMoneyV25_(firstValue_(row, ['SUBTOTAL'], 0), 'SUBTOTAL'),
    tax: bpQuoteMoneyV25_(firstValue_(row, ['ITBIS'], 0), 'ITBIS'),
    total: bpQuoteMoneyV25_(firstValue_(row, ['TOTAL'], 0), 'TOTAL'),
    layaway: normalizeHeader_(firstValue_(row, ['MODALIDAD'], '')) ===
      CYP_BP_QUOTE_V25.MODES.LAYAWAY
      ? {
          initialPct: Number(
            firstValue_(row, ['APARTADO_INICIAL_PCT_SNAPSHOT'], 0)
          ),
          initialAmount: bpQuoteMoneyV25_(
            firstValue_(row, ['APARTADO_INICIAL_MONTO'], 0),
            'APARTADO_INICIAL_MONTO'
          ),
          financedCapital: bpQuoteMoneyV25_(
            firstValue_(row, ['APARTADO_CAPITAL_FINANCIADO'], 0),
            'APARTADO_CAPITAL_FINANCIADO'
          ),
          monthlyInterestPct: Number(
            firstValue_(row, ['APARTADO_INTERES_MENSUAL_PCT_SNAPSHOT'], 0)
          ),
          monthlyInterestAmount: bpQuoteMoneyV25_(
            firstValue_(row, ['APARTADO_INTERES_MENSUAL_MONTO'], 0),
            'APARTADO_INTERES_MENSUAL_MONTO'
          ),
          termMonths: Number(
            firstValue_(row, ['APARTADO_PLAZO_MESES'], 0)
          ),
          initialMonthlyInstallment: bpQuoteMoneyV25_(
            firstValue_(row, ['APARTADO_CUOTA_INICIAL'], 0),
            'APARTADO_CUOTA_INICIAL'
          )
        }
      : null,
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim(),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: String(firstValue_(row, ['CREADO_POR'], '')).trim(),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], '')
  };
}



function bpQuotePublicDetailV25_(row) {
  return {
    quoteDetailId: String(
      firstValue_(row, ['COTIZACION_DETALLE_ID'], '')
    ).trim(),
    quoteId: String(firstValue_(row, ['COTIZACION_ID'], '')).trim(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim(),
    productName: String(
      firstValue_(row, ['PRODUCTO_NOMBRE_SNAPSHOT'], '')
    ).trim(),
    warehouseId: String(firstValue_(row, ['ALMACEN_ID'], '')).trim(),
    quantity: Number(firstValue_(row, ['CANTIDAD'], 0)),
    availableStockSnapshot: Number(
      firstValue_(row, ['STOCK_DISPONIBLE_SNAPSHOT'], 0)
    ),
    priceLevel: String(firstValue_(row, ['PRICE_LEVEL'], '')).trim(),
    commercialContext: String(
      firstValue_(row, ['COMMERCIAL_CONTEXT_SNAPSHOT'], '')
    ).trim(),
    bpAuthorizationId: String(
      firstValue_(row, ['BP_AUTHORIZATION_ID'], '')
    ).trim(),
    unitBasePrice: bpQuoteMoneyV25_(
      firstValue_(row, ['PRECIO_UNITARIO_BASE'], 0),
      'PRECIO_UNITARIO_BASE'
    ),
    base: bpQuoteMoneyV25_(
      firstValue_(row, ['SUBTOTAL_BASE'], 0),
      'SUBTOTAL_BASE'
    ),
    tax: bpQuoteMoneyV25_(
      firstValue_(row, ['ITBIS'], 0),
      'ITBIS'
    ),
    total: bpQuoteMoneyV25_(
      firstValue_(row, ['TOTAL'], 0),
      'TOTAL'
    )
  };
}



function bpQuoteAssertSellerScopeV25_(user, row) {
  if (
    String(user.role || '').trim().toUpperCase() !== CYP_ROLES.VENDEDOR
  ) {
    return true;
  }

  const owner = String(
    firstValue_(row, ['VENDEDOR_USUARIO_ID'], '')
  ).trim().toUpperCase();

  if (owner !== String(user.userId || '').trim().toUpperCase()) {
    throw new Error(
      'ACCESO DENEGADO: VENDEDOR solo puede consultar sus propias cotizaciones.'
    );
  }

  return true;
}



function bpQuoteFindByIdV25Safe_(quoteId) {
  const id = String(quoteId || '').trim().toUpperCase();

  if (!id) return null;

  return bpQuoteMasterRowsV25_().find(function(row) {
    return String(
      firstValue_(row, ['COTIZACION_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}



function bpQuoteNormalizeItemsV25_(input, user, quoteId) {
  const items = Array.isArray(input.items) ? input.items : [];

  if (!items.length) {
    throw new Error('La cotizacion debe contener al menos un articulo.');
  }

  return items.map(function(item, index) {
    if (!item || typeof item !== 'object') {
      throw new Error(
        'Articulo invalido en posicion ' + (index + 1) + '.'
      );
    }

    const productRow = bpQuoteProductRowV25_(item.productId);
    const productId = String(
      firstValue_(productRow, ['PRODUCTO_ID'], '')
    ).trim().toUpperCase();

    const quantity = bpQuotePositiveQuantityV25_(item.quantity);
    const warehouseId = String(item.warehouseId || '')
      .trim()
      .toUpperCase();

    const stock = bpQuoteStockV25_(productId, warehouseId);

    if (stock.availableStock + 1e-9 < quantity) {
      throw new Error(
        'STOCK INSUFICIENTE para cotizar ' +
        productId +
        '. Disponible: ' +
        stock.availableStock +
        ', solicitado: ' +
        quantity +
        '.'
      );
    }

    const priceLevel = normalizeHeader_(item.priceLevel || '');
    const authorizationId = String(
      item.bpAuthorizationId || item.authorizationId || ''
    ).trim().toUpperCase();

    const validated = validateBpPriceSelection_({
      userId: user.userId,
      productId: productId,
      priceLevel: priceLevel,
      authorizationId: authorizationId
    });

    if (
      validated.authorizationId &&
      authorizationId !== validated.authorizationId
    ) {
      throw new Error(
        'La autorizacion BP validada no coincide con la suministrada.'
      );
    }

    if (authorizationId) {
      const auth = getBpPriceAuthorization_({
        userId: user.userId,
        authorizationId: authorizationId
      });

      if (auth.quoteId && auth.quoteId !== quoteId) {
        throw new Error(
          'La autorizacion BP pertenece a otra cotizacion.'
        );
      }

      if (
        auth.customerId &&
        String(input.customerId || '').trim() &&
        auth.customerId !== String(input.customerId || '').trim()
      ) {
        throw new Error(
          'La autorizacion BP pertenece a otro cliente.'
        );
      }
    }

    const options = getCommercialPriceOptions_({
      userId: user.userId,
      productId: productId
    });

    const option = options.levels.find(function(level) {
      return level.priceLevel === priceLevel;
    });

    if (!option) {
      throw new Error(
        'No se encontro el nivel BP ' +
        priceLevel +
        ' para el producto ' +
        productId +
        '.'
      );
    }

    const unitBasePrice = bpQuoteMoneyV25_(
      validated.finalPrice,
      'PRECIO_UNITARIO_BASE'
    );

    return {
      productId: productId,
      productName: String(
        firstValue_(productRow, ['NOMBRE'], '')
      ).trim(),
      warehouseId: warehouseId,
      quantity: quantity,
      availableStockSnapshot: stock.availableStock,
      priceLevel: priceLevel,
      commercialContext: option.commercialContext,
      bpAuthorizationId: authorizationId,
      unitBasePrice: unitBasePrice,
      base: bpQuoteMoneyV25_(
        quantity * unitBasePrice,
        'SUBTOTAL_BASE'
      )
    };
  });
}



function bpQuoteFiscalCalculationV25_(input, quoteId, normalizedItems) {
  const fiscalRequestId = String(
    input.fiscalRequestId || ''
  ).trim().toUpperCase();

  const lines = normalizedItems.map(function(item) {
    return {
      productId: item.productId,
      quantity: item.quantity,
      unitBaseAmount: item.unitBasePrice
    };
  });

  return calculateDocumentTotalsF24R1_({
    userId: input.userId,
    documentId: quoteId,
    fiscalRequestId: fiscalRequestId,
    lines: lines
  });
}



function bpQuoteLayawayPreviewV25_(input, total) {
  const mode = bpQuoteNormalizeModeV25_(input.mode);

  if (mode !== CYP_BP_QUOTE_V25.MODES.LAYAWAY) {
    return null;
  }

  const terms = input.layaway || {};

  return calculateApartadoFinancialPlan_({
    totalPrice: total,
    initialPct: terms.initialPct,
    termMonths: terms.termMonths,
    activationDate: terms.activationDate ||
      Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd')
  });
}



function bpQuoteFindByIdempotencyV25_(idempotencyKey) {
  const key = String(idempotencyKey || '').trim().toUpperCase();

  if (!key) return null;

  return bpQuoteMasterRowsV25_().find(function(row) {
    return String(
      firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')
    ).trim().toUpperCase() === key;
  }) || null;
}



function createBpQuoteV25_(input) {
  const data = input || {};
  const user = authorizeAction_(
    data.userId,
    CYP_BP_QUOTE_V25.PERMISSIONS.CREATE
  );

  if (user.role === CYP_ROLES.VENDEDOR) {
    validateUserSellerRelationship_(user);
  }

  const customerId = String(data.customerId || '').trim();

  if (!customerId) {
    throw new Error('CLIENTE_ID es obligatorio.');
  }

  const mode = bpQuoteNormalizeModeV25_(data.mode);
  const currency = normalizeHeader_(data.currency || 'DOP');

  if (currency !== 'DOP') {
    throw new Error('FASE 25 solo admite moneda DOP.');
  }

  const idempotencyKey = String(
    data.idempotencyKey || ''
  ).trim().toUpperCase();

  if (!idempotencyKey) {
    throw new Error('CLAVE_IDEMPOTENCIA es obligatoria.');
  }

  const quoteId = String(
    data.quoteId || bpQuoteGenerateIdV25_('COT-')
  ).trim().toUpperCase();

  const existingByKey = bpQuoteFindByIdempotencyV25_(idempotencyKey);

  if (existingByKey) {
    const existingQuoteId = String(
      firstValue_(existingByKey, ['COTIZACION_ID'], '')
    ).trim().toUpperCase();

    if (existingQuoteId !== quoteId) {
      throw new Error(
        'CLAVE_IDEMPOTENCIA ya utilizada por otra cotizacion.'
      );
    }

    bpQuoteAssertSellerScopeV25_(user, existingByKey);

    return {
      success: true,
      idempotent: true,
      quote: bpQuotePublicMasterV25_(existingByKey),
      items: bpQuoteDetailsForIdV25_(existingQuoteId)
        .map(bpQuotePublicDetailV25_)
    };
  }

  if (bpQuoteFindByIdV25Safe_(quoteId)) {
    throw new Error('COTIZACION_ID ya existe.');
  }

  const normalizedItems = bpQuoteNormalizeItemsV25_(
    data,
    user,
    quoteId
  );

  const fiscalCalculation = bpQuoteFiscalCalculationV25_(
    data,
    quoteId,
    normalizedItems
  );

  const fiscal = fiscalCalculation.fiscal === true;

  const layawayPlan = bpQuoteLayawayPreviewV25_(
    {
      mode: mode,
      layaway: data.layaway || {}
    },
    fiscalCalculation.total
  );

  const now = bpQuoteNowV25_();

  const masterRecord = {
    COTIZACION_ID: quoteId,
    CLIENTE_ID: customerId,
    VENDEDOR_USUARIO_ID: user.userId,
    VENDEDOR_ID: user.sellerId || '',
    MODALIDAD: mode,
    MONEDA: currency,
    ESTADO: CYP_BP_QUOTE_V25.STATUS.ISSUED,
    ES_FISCAL: fiscal,
    SOLICITUD_FISCAL_ID: fiscal
      ? String(fiscalCalculation.fiscalRequestId || '').trim()
      : '',
    TIPO_FISCAL_ID: fiscal
      ? String(fiscalCalculation.taxTypeId || '').trim()
      : '',
    TIPO_FISCAL_CODIGO_SNAPSHOT: fiscal
      ? String(fiscalCalculation.taxTypeCode || '').trim()
      : '',
    TIPO_FISCAL_NOMBRE_SNAPSHOT: fiscal
      ? String(fiscalCalculation.taxTypeName || '').trim()
      : '',
    TASA_ITBIS_SNAPSHOT: fiscal
      ? Number(fiscalCalculation.taxRate || 0)
      : 0,
    SUBTOTAL: fiscalCalculation.base,
    ITBIS: fiscalCalculation.tax,
    TOTAL: fiscalCalculation.total,
    APARTADO_INICIAL_PCT_SNAPSHOT: layawayPlan
      ? layawayPlan.initialPct
      : 0,
    APARTADO_INICIAL_MONTO: layawayPlan
      ? layawayPlan.initialAmount
      : 0,
    APARTADO_CAPITAL_FINANCIADO: layawayPlan
      ? layawayPlan.financedCapitalOriginal
      : 0,
    APARTADO_INTERES_MENSUAL_PCT_SNAPSHOT: layawayPlan
      ? layawayPlan.monthlyInterestPctSnapshot
      : 0,
    APARTADO_INTERES_MENSUAL_MONTO: layawayPlan
      ? layawayPlan.monthlyInterestAmountSnapshot
      : 0,
    APARTADO_PLAZO_MESES: layawayPlan
      ? layawayPlan.termMonths
      : 0,
    APARTADO_CUOTA_INICIAL: layawayPlan
      ? layawayPlan.initialMonthlyInstallment
      : 0,
    OBSERVACION: String(data.observation || '').trim().substring(0, 1000),
    CLAVE_IDEMPOTENCIA: idempotencyKey,
    CREADO_EN: now,
    CREADO_POR: user.userId,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  };

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  const createdDetailIds = [];
  let masterCreated = false;

  try {
    if (bpQuoteFindByIdV25Safe_(quoteId)) {
      throw new Error(
        'La cotizacion fue creada por otra operacion concurrente.'
      );
    }

    inventoryBpAppendByHeadersV2_(
      CYP_BP_QUOTE_V25.SHEETS.MASTER,
      masterRecord
    );
    masterCreated = true;

    normalizedItems.forEach(function(item, index) {
      const fiscalLine = fiscalCalculation.lines[index];

      if (
        fiscalLine.productId &&
        fiscalLine.productId !== item.productId
      ) {
        throw new Error(
          'INTEGRIDAD FISCAL: producto desalineado en la cotizacion.'
        );
      }

      const detailId = bpQuoteGenerateIdV25_('CQD-');
      createdDetailIds.push(detailId);

      inventoryBpAppendByHeadersV2_(
        CYP_BP_QUOTE_V25.SHEETS.DETAIL,
        {
          COTIZACION_DETALLE_ID: detailId,
          COTIZACION_ID: quoteId,
          PRODUCTO_ID: item.productId,
          PRODUCTO_NOMBRE_SNAPSHOT: item.productName,
          ALMACEN_ID: item.warehouseId,
          CANTIDAD: item.quantity,
          STOCK_DISPONIBLE_SNAPSHOT: item.availableStockSnapshot,
          PRICE_LEVEL: item.priceLevel,
          COMMERCIAL_CONTEXT_SNAPSHOT: item.commercialContext,
          BP_AUTHORIZATION_ID: item.bpAuthorizationId,
          PRECIO_UNITARIO_BASE: item.unitBasePrice,
          SUBTOTAL_BASE: fiscalLine.base,
          ITBIS: fiscalLine.tax,
          TOTAL: fiscalLine.total,
          CREADO_EN: now
        }
      );
    });

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'COTIZACION_BP_CREAR',
      entity: CYP_BP_QUOTE_V25.SHEETS.MASTER,
      entityId: quoteId,
      oldValue: '',
      newValue: JSON.stringify({
        customerId: customerId,
        mode: mode,
        fiscal: fiscal,
        subtotal: fiscalCalculation.base,
        tax: fiscalCalculation.tax,
        total: fiscalCalculation.total,
        itemCount: normalizedItems.length
      }),
      reason: String(data.reason || 'Cotizacion BP'),
      result: 'OK',
      detail:
        'Cotizacion emitida sin reservar inventario. Precios limitados a P1-P10.'
    });

    return {
      success: true,
      idempotent: false,
      auditId: auditId,
      quote: bpQuotePublicMasterV25_(
        bpQuoteFindByIdV25_(quoteId)
      ),
      items: bpQuoteDetailsForIdV25_(quoteId)
        .map(bpQuotePublicDetailV25_),
      layawayPreview: layawayPlan
        ? {
            initialPct: layawayPlan.initialPct,
            initialAmount: layawayPlan.initialAmount,
            financedCapital: layawayPlan.financedCapitalOriginal,
            monthlyInterestPct: layawayPlan.monthlyInterestPctSnapshot,
            monthlyInterestAmount: layawayPlan.monthlyInterestAmountSnapshot,
            scheduledInterestTotal: layawayPlan.scheduledInterestTotalInitial,
            programmedTotal: layawayPlan.scheduledTotalInitial,
            termMonths: layawayPlan.termMonths,
            initialMonthlyInstallment: layawayPlan.initialMonthlyInstallment
          }
        : null
    };
  } catch (error) {
    if (createdDetailIds.length) {
      inventoryCatalogDeleteSyntheticRowsV3_(
        CYP_BP_QUOTE_V25.SHEETS.DETAIL,
        'COTIZACION_DETALLE_ID',
        createdDetailIds
      );
    }

    if (masterCreated) {
      inventoryCatalogDeleteSyntheticRowsV3_(
        CYP_BP_QUOTE_V25.SHEETS.MASTER,
        'COTIZACION_ID',
        [quoteId]
      );
    }

    throw error;
  } finally {
    lock.releaseLock();
  }
}



function createBpQuoteV25(input) {
  return createBpQuoteV25_(input);
}



function listBpQuotesV25_(input) {
  const data = input || {};
  const user = authorizeAction_(
    data.userId,
    CYP_BP_QUOTE_V25.PERMISSIONS.VIEW
  );

  const sellerFilter = String(
    data.sellerUserId || ''
  ).trim().toUpperCase();

  const customerFilter = String(
    data.customerId || ''
  ).trim();

  return bpQuoteMasterRowsV25_()
    .filter(function(row) {
      const owner = String(
        firstValue_(row, ['VENDEDOR_USUARIO_ID'], '')
      ).trim().toUpperCase();

      if (
        user.role === CYP_ROLES.VENDEDOR &&
        owner !== String(user.userId || '').trim().toUpperCase()
      ) {
        return false;
      }

      if (
        user.role !== CYP_ROLES.VENDEDOR &&
        sellerFilter &&
        owner !== sellerFilter
      ) {
        return false;
      }

      if (
        customerFilter &&
        String(firstValue_(row, ['CLIENTE_ID'], '')).trim() !==
          customerFilter
      ) {
        return false;
      }

      return true;
    })
    .map(bpQuotePublicMasterV25_);
}



function listBpQuotesV25(input) {
  return listBpQuotesV25_(input);
}



function invoiceRowsV26R1_() {
  return readSheetObjects_(CYP_ORDER_CASH_V26R1.SHEETS.INVOICES);
}



function invoiceDetailRowsV26R1_() {
  return readSheetObjects_(CYP_ORDER_CASH_V26R1.SHEETS.INVOICE_DETAILS);
}



function cashierInvoiceOrderV26R1_(input) {
  setupSaleSerialF358_();

  const data = input || {};
  const user = authorizeAction_(
    data.userId,
    CYP_ORDER_CASH_V26R1.PERMISSIONS.CASHIER_PROCESS
  );

  const orderId = String(data.orderId || '').trim().toUpperCase();
  const orderRow = orderFindByIdV26R1_(orderId);

  if (!orderRow) throw new Error('La orden de compra no existe.');

  const status = normalizeHeader_(firstValue_(orderRow, ['ESTADO'], ''));

  if (
    status === CYP_ORDER_CASH_V26R1.ORDER_STATUS.INVOICED ||
    status === CYP_ORDER_CASH_V26R1.ORDER_STATUS.LAYAWAY_PENDING_FORMALIZATION
  ) {
    const invoiceId = String(firstValue_(orderRow, ['FACTURA_ID'], '')).trim();
    const tracking = bpTrackingTryInvoiceV27_({
      userId: user.userId,
      invoiceId: invoiceId
    });

    return {
      success: true,
      idempotent: true,
      order: orderPublicV26R1_(orderRow),
      invoiceId: invoiceId,
      invoiceSerials:
        saleSerialRowsForInvoiceV358_(
          invoiceId
        ).map(
          saleSerialPublicV358_
        ),
      warranties:
        automaticWarrantyRowsV3510_()
          .filter(function(row) {
            return String(firstValue_(row, ['FACTURA_CAJA_ID'], '')).trim().toUpperCase() ===
              String(invoiceId || '').trim().toUpperCase();
          })
          .map(
            automaticWarrantyPublicV3510_
          ),
      bpTracking: tracking
    };
  }

  if (status !== CYP_ORDER_CASH_V26R1.ORDER_STATUS.PENDING_CASHIER) {
    throw new Error('La orden no esta PENDIENTE_CAJA.');
  }

  const expiresAt = orderParseDateTimeV26R1_(
    firstValue_(orderRow, ['RESERVA_EXPIRA_EN'], '')
  );

  if (expiresAt && expiresAt.getTime() <= new Date().getTime()) {
    expirePurchaseOrdersV26R1_({
      userId: user.userId,
      orderId: orderId
    });
    throw new Error('La orden expiro antes de ser procesada por Caja.');
  }

  const mode = orderNormalizeModeV26R1_(
    firstValue_(orderRow, ['MODALIDAD'], '')
  );

  const details = orderDetailsForIdV26R1_(orderId);

  if (!details.length) throw new Error('La orden no contiene detalles.');

  if (
    mode !==
    CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
  ) {
    saleSerialRequireConfirmedDispatchV358_(
      orderId
    );
  }

  const paymentMethod = String(data.paymentMethod || '').trim();

  if (!paymentMethod) {
    throw new Error('FORMA_PAGO es obligatoria para Caja.');
  }

  const invoiceId = inventoryCatalogGenerateIdV3_('FAC-');
  const now = orderNowV26R1_();
  const createdInvoiceDetailIds = [];
  const movementIds = [];
  const consumedReservationIds = [];
  const consumedAuthorizationIds = [];
  const reservationBackups = [];
  const authorizationBackups = [];
  const serialSaleBackups = [];
  const createdInvoiceSerialIds = [];
  const createdSerialEventIds = [];
  const createdWarrantyIds = [];
  const createdWarrantyAuditIds = [];
  const createdConsignmentCxpIds = [];
  const createdConsignmentEventIds = [];
  const createdConsignmentAuditIds = [];
  const createdEconomicReserveMovementIds = [];
  const createdEconomicReserveAuditIds = [];

  try {
    // Validacion previa completa.
    details.forEach(function(detail) {
      const reservationId = String(firstValue_(detail, ['RESERVA_ID'], '')).trim();
      const reservation = inventoryReservationFindByIdV23_(reservationId);

      if (
        !reservation ||
        normalizeHeader_(firstValue_(reservation, ['ESTADO'], '')) !==
          CYP_INVENTORY_RESERVATIONS_V23.STATUS.ACTIVE
      ) {
        throw new Error(
          'La reserva ' + reservationId + ' ya no esta ACTIVA para facturar.'
        );
      }

      const productId = String(firstValue_(detail, ['PRODUCTO_ID'], '')).trim().toUpperCase();
      const warehouseId = String(firstValue_(detail, ['ALMACEN_ID'], '')).trim().toUpperCase();
      const quantity = Number(firstValue_(detail, ['CANTIDAD'], 0));

      const reservationProduct = String(
        firstValue_(reservation, ['PRODUCTO_ID'], '')
      ).trim().toUpperCase();

      const reservationWarehouse = String(
        firstValue_(reservation, ['ALMACEN_ID'], '')
      ).trim().toUpperCase();

      const reservationQuantity = Number(
        firstValue_(reservation, ['CANTIDAD'], 0)
      );

      if (
        reservationProduct !== productId ||
        reservationWarehouse !== warehouseId ||
        Math.abs(reservationQuantity - quantity) > 0.000001
      ) {
        throw new Error(
          'INTEGRIDAD: reserva y detalle de orden no coinciden.'
        );
      }

      if (
        mode !==
        CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
      ) {
        saleSerialValidateReservationV358_(
          orderId,
          detail
        );
      }

      const authId = String(
        firstValue_(detail, ['BP_AUTHORIZATION_ID'], '')
      ).trim().toUpperCase();

      if (authId) {
        const auth = bpAuthorizationFindByIdV9_(authId);
        if (!auth) throw new Error('Autorizacion BP no existe: ' + authId + '.');

        if (
          normalizeHeader_(firstValue_(auth, ['STATUS'], '')) !==
          CYP_BP_AUTH_V9.STATUS.APPROVED
        ) {
          throw new Error('Autorizacion BP ya no esta APPROVED: ' + authId + '.');
        }
      }
    });

    inventoryBpAppendByHeadersV2_(
      CYP_ORDER_CASH_V26R1.SHEETS.INVOICES,
      {
        FACTURA_ID: invoiceId,
        ORDEN_ID: orderId,
        COTIZACION_ID: String(firstValue_(orderRow, ['COTIZACION_ID'], '')).trim(),
        CLIENTE_ID: String(firstValue_(orderRow, ['CLIENTE_ID'], '')).trim(),
        VENDEDOR_USUARIO_ID: String(
          firstValue_(orderRow, ['VENDEDOR_USUARIO_ID'], '')
        ).trim(),
        VENDEDOR_ID: String(firstValue_(orderRow, ['VENDEDOR_ID'], '')).trim(),
        MODALIDAD: mode,
        ESTADO:
          mode === CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
            ? CYP_ORDER_CASH_V26R1.INVOICE_STATUS.LAYAWAY_WITHOUT_DELIVERY
            : CYP_ORDER_CASH_V26R1.INVOICE_STATUS.INVOICED,
        ES_FISCAL: Number(firstValue_(orderRow, ['ITBIS'], 0)) > 0,
        SOLICITUD_FISCAL_ID: String(
          firstValue_(orderRow, ['SOLICITUD_FISCAL_ID'], '')
        ).trim(),
        SUBTOTAL: Number(firstValue_(orderRow, ['SUBTOTAL'], 0)),
        ITBIS: Number(firstValue_(orderRow, ['ITBIS'], 0)),
        TOTAL: Number(firstValue_(orderRow, ['TOTAL'], 0)),
        FORMA_PAGO: paymentMethod,
        REFERENCIA_PAGO: String(data.paymentReference || '').trim(),
        AFECTA_STOCK:
          mode === CYP_ORDER_CASH_V26R1.MODES.LAYAWAY ? false : true,
        CREADO_EN: now,
        CREADO_POR: user.userId
      }
    );

    details.forEach(function(detail) {
      const reservationId = String(firstValue_(detail, ['RESERVA_ID'], '')).trim();
      const reservation = inventoryReservationFindByIdV23_(reservationId);

      reservationBackups.push({
        reservationId: reservationId,
        row: reservation._row,
        estado: firstValue_(reservation, ['ESTADO'], ''),
        expiraEn: firstValue_(reservation, ['EXPIRA_EN'], ''),
        actualizadoEn: firstValue_(reservation, ['ACTUALIZADO_EN'], ''),
        actualizadoPor: firstValue_(reservation, ['ACTUALIZADO_POR'], ''),
        consumidoEn: firstValue_(reservation, ['CONSUMIDO_EN'], ''),
        consumidoPor: firstValue_(reservation, ['CONSUMIDO_POR'], ''),
        motivo: firstValue_(reservation, ['MOTIVO'], ''),
        observacion: firstValue_(reservation, ['OBSERVACION'], ''),
        productId: String(firstValue_(reservation, ['PRODUCTO_ID'], '')).trim(),
        warehouseId: String(firstValue_(reservation, ['ALMACEN_ID'], '')).trim(),
        quantity: Number(firstValue_(reservation, ['CANTIDAD'], 0))
      });

      const authId = String(
        firstValue_(detail, ['BP_AUTHORIZATION_ID'], '')
      ).trim().toUpperCase();

      if (authId && consumedAuthorizationIds.indexOf(authId) === -1) {
        const auth = bpAuthorizationFindByIdV9_(authId);

        authorizationBackups.push({
          authorizationId: authId,
          row: auth._row,
          status: firstValue_(auth, ['STATUS'], ''),
          saleId: firstValue_(auth, ['SALE_ID'], ''),
          usedAt: firstValue_(auth, ['USED_AT'], '')
        });

        useBpPriceAuthorization_({
          userId: user.userId,
          authorizationId: authId,
          saleId: invoiceId,
          reason: 'Factura de Caja ' + invoiceId + ' / orden ' + orderId
        });

        consumedAuthorizationIds.push(authId);
      }

      let movementId = '';

      const customerId =
        String(
          firstValue_(
            orderRow,
            ['CLIENTE_ID'],
            ''
          )
        ).trim();

      const serialRowsForSale =
        mode ===
          CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
          ? []
          : saleSerialValidateReservationV358_(
              orderId,
              detail
            );

      if (mode === CYP_ORDER_CASH_V26R1.MODES.LAYAWAY) {
        // El pago/inicial de Apartado NO saca mercancia.
        // Se retiene la reserva sin expiracion para posterior handoff contractual.
        inventoryCatalogUpdateRowV3_(
          CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
          reservation._row,
          {
            EXPIRA_EN: '',
            ACTUALIZADO_EN: now,
            ACTUALIZADO_POR: user.userId,
            MOTIVO: 'CAJA_CONFIRMADA_APARTADO',
            OBSERVACION:
              'Reserva temporal retenida para formalizacion contractual del apartado. Orden ' +
              orderId + ', factura ' + invoiceId + '.'
          }
        );

        inventoryCatalogUpdateRowV3_(
          CYP_ORDER_CASH_V26R1.SHEETS.ORDER_DETAILS,
          detail._row,
          { ESTADO: 'RESERVA_RETENIDA_APARTADO' }
        );
      } else {
        consumeInventoryReservation_({
          userId: user.userId,
          reservationId: reservationId,
          reason: 'FACTURA_CAJA',
          observation:
            'Caja confirma orden ' + orderId + ' y factura ' + invoiceId + '.',
          consumptionReference:
            invoiceId + '|' + orderId + '|' +
            String(firstValue_(detail, ['ORDEN_DETALLE_ID'], '')).trim()
        });

        consumedReservationIds.push(reservationId);

        const movement = registerInventoryMovement_({
          userId: user.userId,
          productId: String(firstValue_(detail, ['PRODUCTO_ID'], '')).trim(),
          warehouseId: String(firstValue_(detail, ['ALMACEN_ID'], '')).trim(),
          movementType: 'SALIDA_VENTA',
          quantity: Number(firstValue_(detail, ['CANTIDAD'], 0)),
          originType: 'VENTA',
          originId: invoiceId,
          reference: orderId,
          reason: 'FACTURA_CAJA',
          observation:
            'Salida fisica autorizada exclusivamente por Caja. Factura ' +
            invoiceId + ', orden ' + orderId + '.',
          commercialDate:
            String(data.commercialDate || Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd')),
          idempotencyKey:
            ('CAJA|' + invoiceId + '|' +
             String(firstValue_(detail, ['ORDEN_DETALLE_ID'], '')).trim()
            ).toUpperCase()
        });

        movementId = movement.movementId;
        movementIds.push(movementId);

        inventoryCatalogUpdateRowV3_(
          CYP_ORDER_CASH_V26R1.SHEETS.ORDER_DETAILS,
          detail._row,
          { ESTADO: 'FACTURADO_SALIDA_EJECUTADA' }
        );
      }

      const invoiceDetailId = inventoryCatalogGenerateIdV3_('FDT-');
      createdInvoiceDetailIds.push(invoiceDetailId);

      inventoryBpAppendByHeadersV2_(
        CYP_ORDER_CASH_V26R1.SHEETS.INVOICE_DETAILS,
        {
          FACTURA_DETALLE_ID: invoiceDetailId,
          FACTURA_ID: invoiceId,
          ORDEN_DETALLE_ID: String(
            firstValue_(detail, ['ORDEN_DETALLE_ID'], '')
          ).trim(),
          PRODUCTO_ID: String(firstValue_(detail, ['PRODUCTO_ID'], '')).trim(),
          ALMACEN_ID: String(firstValue_(detail, ['ALMACEN_ID'], '')).trim(),
          CANTIDAD: Number(firstValue_(detail, ['CANTIDAD'], 0)),
          PRICE_LEVEL: String(firstValue_(detail, ['PRICE_LEVEL'], '')).trim(),
          BP_AUTHORIZATION_ID: authId,
          PRECIO_UNITARIO_BASE: Number(
            firstValue_(detail, ['PRECIO_UNITARIO_BASE'], 0)
          ),
          SUBTOTAL_BASE: Number(firstValue_(detail, ['SUBTOTAL_BASE'], 0)),
          ITBIS: Number(firstValue_(detail, ['ITBIS'], 0)),
          TOTAL: Number(firstValue_(detail, ['TOTAL'], 0)),
          MOVIMIENTO_ID: movementId,
          CREADO_EN: now
        }
      );

      if (
        mode !==
        CYP_ORDER_CASH_V26R1.MODES.LAYAWAY &&
        serialRowsForSale.length
      ) {
        const serialResult =
          saleSerialFinalizeV358_({
            serialRows:
              serialRowsForSale,
            invoiceId:
              invoiceId,
            invoiceDetailId:
              invoiceDetailId,
            orderId:
              orderId,
            orderDetailId:
              String(
                firstValue_(
                  detail,
                  ['ORDEN_DETALLE_ID'],
                  ''
                )
              ).trim().toUpperCase(),
            reservationId:
              reservationId,
            warehouseId:
              String(
                firstValue_(
                  detail,
                  ['ALMACEN_ID'],
                  ''
                )
              ).trim().toUpperCase(),
            movementId:
              movementId,
            customerId:
              customerId,
            soldAt:
              now,
            deliveryDate:
              String(
                data.commercialDate ||
                Utilities.formatDate(
                  new Date(),
                  CYP.TZ,
                  'yyyy-MM-dd'
                )
              ),
            sellerId:
              String(
                firstValue_(
                  orderRow,
                  ['VENDEDOR_ID'],
                  ''
                )
              ).trim().toUpperCase(),
            userId:
              user.userId,
            role:
              user.role
          });

        Array.prototype.push.apply(
          serialSaleBackups,
          serialResult.backups
        );

        Array.prototype.push.apply(
          createdInvoiceSerialIds,
          serialResult.invoiceSerialIds
        );

        Array.prototype.push.apply(
          createdSerialEventIds,
          serialResult.eventIds
        );

        Array.prototype.push.apply(
          createdWarrantyIds,
          serialResult.warrantyIds || []
        );

        Array.prototype.push.apply(
          createdWarrantyAuditIds,
          serialResult.warrantyAuditIds || []
        );

        const consignmentResult =
          createConsignmentObligationsForSoldSerialsV3520_({
            userId:
              user.userId,
            role:
              user.role,
            serialIds:
              serialRowsForSale.map(function(serialRow) {
                return String(
                  firstValue_(
                    serialRow,
                    ['SERIAL_ID'],
                    ''
                  )
                ).trim().toUpperCase();
              }),
            invoiceId:
              invoiceId,
            apartadoId:
              '',
            saleReference:
              orderId,
            soldAt:
              now,
            commercialDate:
              String(
                data.commercialDate ||
                Utilities.formatDate(
                  new Date(),
                  CYP.TZ,
                  'yyyy-MM-dd'
                )
              )
          });

        Array.prototype.push.apply(
          createdConsignmentCxpIds,
          consignmentResult.cxpIds || []
        );

        Array.prototype.push.apply(
          createdConsignmentEventIds,
          consignmentResult.eventIds || []
        );

        Array.prototype.push.apply(
          createdConsignmentAuditIds,
          consignmentResult.auditIds || []
        );

        const economicReserve =
          reserveSupplierFundsForSoldSerialsV3522_({
            userId:
              user.userId,
            serialIds:
              serialRowsForSale.map(function(serialRow) {
                return String(
                  firstValue_(
                    serialRow,
                    ['SERIAL_ID'],
                    ''
                  )
                ).trim().toUpperCase();
              }),
            invoiceId:
              invoiceId,
            apartadoId:
              '',
            saleReference:
              orderId,
            commercialDate:
              String(
                data.commercialDate ||
                Utilities.formatDate(
                  new Date(),
                  CYP.TZ,
                  'yyyy-MM-dd'
                )
              )
          });

        Array.prototype.push.apply(
          createdEconomicReserveMovementIds,
          economicReserve.movementIds || []
        );

        Array.prototype.push.apply(
          createdEconomicReserveAuditIds,
          economicReserve.auditIds || []
        );
      }
    });

    inventoryCatalogUpdateRowV3_(
      CYP_ORDER_CASH_V26R1.SHEETS.ORDERS,
      orderRow._row,
      {
        ESTADO:
          mode === CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
            ? CYP_ORDER_CASH_V26R1.ORDER_STATUS.LAYAWAY_PENDING_FORMALIZATION
            : CYP_ORDER_CASH_V26R1.ORDER_STATUS.INVOICED,
        FACTURA_ID: invoiceId,
        PROCESADO_CAJA_EN: now,
        PROCESADO_CAJA_POR: user.userId,
        ACTUALIZADO_EN: now,
        ACTUALIZADO_POR: user.userId
      }
    );

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'CAJA_FACTURAR_ORDEN_COMPRA',
      entity: CYP_ORDER_CASH_V26R1.SHEETS.INVOICES,
      entityId: invoiceId,
      oldValue: '',
      newValue: JSON.stringify({
        orderId: orderId,
        mode: mode,
        affectsStock: mode !== CYP_ORDER_CASH_V26R1.MODES.LAYAWAY,
        movementIds: movementIds
      }),
      reason: String(data.reason || 'Confirmacion economica de Caja'),
      result: 'OK',
      detail:
        mode === CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
          ? 'Apartado facturado por Caja sin salida fisica; reserva retenida para formalizacion.'
          : 'Caja confirma pago, exige despacho de almacén previamente CONFIRMADO, ejecuta SALIDA_VENTA y vincula los seriales físicos vendidos.'
    });

    const tracking = bpTrackingTryInvoiceV27_({
      userId: user.userId,
      invoiceId: invoiceId
    });

    return {
      success: true,
      idempotent: false,
      auditId: auditId,
      invoiceId: invoiceId,
      order: orderPublicV26R1_(orderFindByIdV26R1_(orderId)),
      mode: mode,
      affectsStock: mode !== CYP_ORDER_CASH_V26R1.MODES.LAYAWAY,
      movementIds: movementIds,
      consumedReservationIds: consumedReservationIds,
      retainedReservationIds:
        mode === CYP_ORDER_CASH_V26R1.MODES.LAYAWAY
          ? details.map(function(detail) {
              return String(firstValue_(detail, ['RESERVA_ID'], '')).trim();
            })
          : [],
      consumedBpAuthorizationIds: consumedAuthorizationIds,
      consignmentCxpIds:
        createdConsignmentCxpIds,
      invoiceSerialIds: createdInvoiceSerialIds,
      serialEventIds: createdSerialEventIds,
      warrantyIds: createdWarrantyIds,
      warranties:
        createdWarrantyIds.map(function(id) {
          return automaticWarrantyPublicV3510_(
            automaticWarrantyRowsV3510_().find(function(row) {
              return String(firstValue_(row, ['GARANTIA_ID'], '')).trim().toUpperCase() === id;
            })
          );
        }),
      invoiceSerials:
        saleSerialRowsForInvoiceV358_(
          invoiceId
        ).map(
          saleSerialPublicV358_
        ),
      bpTracking: tracking
    };
  } catch (error) {
    // Rollback conservador.
    movementIds.slice().reverse().forEach(function(movementId) {
      try {
        reverseInventoryMovement_({
          userId: user.userId,
          movementId: movementId,
          reason: 'ROLLBACK_CAJA_F26R1',
          reference: orderId,
          observation: 'Rollback automatico de facturacion fallida.',
          commercialDate:
            String(data.commercialDate || Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd')),
          idempotencyKey: ('ROLLBACK|' + invoiceId + '|' + movementId).toUpperCase()
        });
      } catch (ignored) {}
    });

    authorizationBackups.slice().reverse().forEach(function(backup) {
      try {
        inventoryCatalogUpdateRowV3_(
          CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
          backup.row,
          {
            STATUS: backup.status,
            SALE_ID: backup.saleId,
            USED_AT: backup.usedAt
          }
        );
      } catch (ignored) {}
    });

    reservationBackups.slice().reverse().forEach(function(backup) {
      try {
        const current = inventoryReservationFindByIdV23_(backup.reservationId);
        if (!current) return;

        const currentStatus = normalizeHeader_(firstValue_(current, ['ESTADO'], ''));

        if (
          currentStatus === CYP_INVENTORY_RESERVATIONS_V23.STATUS.CONSUMED
        ) {
          inventoryCatalogUpdateRowV3_(
            CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
            current._row,
            {
              ESTADO: backup.estado,
              EXPIRA_EN: backup.expiraEn,
              ACTUALIZADO_EN: backup.actualizadoEn,
              ACTUALIZADO_POR: backup.actualizadoPor,
              CONSUMIDO_EN: backup.consumidoEn,
              CONSUMIDO_POR: backup.consumidoPor,
              MOTIVO: backup.motivo,
              OBSERVACION: backup.observacion
            }
          );

          inventoryReservationApplyReservedDeltaV23_(
            backup.productId,
            backup.warehouseId,
            backup.quantity
          );
        } else {
          inventoryCatalogUpdateRowV3_(
            CYP_INVENTORY_RESERVATIONS_V23.SHEET_NAME,
            current._row,
            {
              EXPIRA_EN: backup.expiraEn,
              ACTUALIZADO_EN: backup.actualizadoEn,
              ACTUALIZADO_POR: backup.actualizadoPor,
              MOTIVO: backup.motivo,
              OBSERVACION: backup.observacion
            }
          );
        }
      } catch (ignored) {}
    });

    rollbackConsignmentObligationsV3520_(
      createdConsignmentCxpIds,
      createdConsignmentEventIds,
      createdConsignmentAuditIds,
      user.userId
    );

    saleSerialRollbackV358_(
      serialSaleBackups,
      createdInvoiceSerialIds,
      createdSerialEventIds,
      createdWarrantyIds,
      createdWarrantyAuditIds
    );

    inventoryCatalogDeleteSyntheticRowsV3_(
      CYP_ORDER_CASH_V26R1.SHEETS.INVOICE_DETAILS,
      'FACTURA_DETALLE_ID',
      createdInvoiceDetailIds
    );

    inventoryCatalogDeleteSyntheticRowsV3_(
      CYP_ORDER_CASH_V26R1.SHEETS.INVOICES,
      'FACTURA_ID',
      [invoiceId]
    );

    throw error;
  }
}



function cashierInvoiceOrderV26R1(input) {
  return cashierInvoiceOrderV26R1_(input);
}



function bpTrackingEnsurePermissionsV27_() {
  const definitions = [
    {
      PERMISO: CYP_BP_SALES_TRACKING_V27.PERMISSIONS.VIEW,
      VENDEDOR: true,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_SALES_TRACKING_V27.PERMISSIONS.SYNC,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    }
  ];

  definitions.forEach(function(definition) {
    const key = normalizeHeader_(definition.PERMISO);

    const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS).some(function(row) {
      return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === key;
    });

    if (!exists) {
      inventoryBpAppendByHeadersV2_(CYP.SHEETS.PERMISSIONS, definition);
    }
  });

  return true;
}



function bpTrackingRowsV27_() {
  return readSheetObjects_(CYP.SHEETS.BP_SALES_TRACKING);
}



function bpTrackingFindByIdV27_(trackingId) {
  const id = String(trackingId || '').trim().toUpperCase();

  return bpTrackingRowsV27_().find(function(row) {
    return String(firstValue_(row, ['TRACKING_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function bpTrackingMoneyV27_(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) throw new Error('Monto BP Tracking inválido.');
  return Math.round((n + Number.EPSILON) * 100) / 100;
}



function bpTrackingDateMsV27_(value) {
  if (value instanceof Date && !isNaN(value.getTime())) {
    return value.getTime();
  }

  const text = String(value || '').trim();
  if (!text) return null;

  const parsed = new Date(text.replace(' ', 'T'));
  if (!isNaN(parsed.getTime())) return parsed.getTime();

  return null;
}



function bpTrackingQuoteRowV27_(quoteId) {
  const row = bpQuoteFindByIdV25_(quoteId);
  if (!row) throw new Error('No existe la cotización vinculada al tracking.');
  return row;
}



function bpTrackingQuoteDetailV27_(quoteDetailId) {
  const id = String(quoteDetailId || '').trim().toUpperCase();

  return bpQuoteDetailRowsV25_().find(function(row) {
    return String(
      firstValue_(row, ['COTIZACION_DETALLE_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}



function bpTrackingAssignmentContextV27_(input) {
  const data = input || {};
  const productId = String(data.productId || '').trim().toUpperCase();
  const priceLevel = normalizeHeader_(data.priceLevel || '');
  const salePrice = bpTrackingMoneyV27_(data.salePrice);
  const authorizationId = String(data.authorizationId || '').trim().toUpperCase();

  if (!productId || !priceLevel) {
    throw new Error('PRODUCT_ID y PRICE_LEVEL son obligatorios para resolver BP histórico.');
  }

  let assignment = null;
  let level = null;

  if (authorizationId) {
    const auth = bpAuthorizationFindByIdV9_(authorizationId);

    if (!auth) {
      throw new Error('No existe la autorización BP histórica ' + authorizationId + '.');
    }

    const assignmentId = String(
      firstValue_(auth, ['ASSIGNMENT_ID'], '')
    ).trim().toUpperCase();

    assignment = bpAssignmentFindByIdV8_(assignmentId);

    if (!assignment) {
      throw new Error('No existe la asignación BP de la autorización histórica.');
    }

    level = bpAssignmentLevelsForIdV8_(assignmentId).find(function(row) {
      return normalizeHeader_(firstValue_(row, ['PRICE_LEVEL'], '')) === priceLevel;
    }) || null;
  } else {
    const candidates = [];

    bpAssignmentRowsV8_()
      .filter(function(row) {
        return String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() === productId;
      })
      .forEach(function(row) {
        const assignmentId = String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim().toUpperCase();

        const candidateLevel = bpAssignmentLevelsForIdV8_(assignmentId).find(function(levelRow) {
          return (
            normalizeHeader_(firstValue_(levelRow, ['PRICE_LEVEL'], '')) === priceLevel &&
            Math.abs(
              Number(firstValue_(levelRow, ['FINAL_PRICE'], 0)) - salePrice
            ) <= CYP_BP_SALES_TRACKING_V27.EPSILON
          );
        });

        if (candidateLevel) {
          candidates.push({
            assignment: row,
            level: candidateLevel
          });
        }
      });

    if (candidates.length === 1) {
      assignment = candidates[0].assignment;
      level = candidates[0].level;
    } else if (candidates.length > 1) {
      const saleMs = bpTrackingDateMsV27_(data.quoteCreatedAt || data.saleDate);

      const activeAtSale = candidates.filter(function(candidate) {
        if (saleMs === null) return false;

        const validFrom =
          bpTrackingDateMsV27_(firstValue_(candidate.assignment, ['VALID_FROM'], '')) ||
          bpTrackingDateMsV27_(firstValue_(candidate.assignment, ['ASSIGNED_AT'], '')) ||
          bpTrackingDateMsV27_(firstValue_(candidate.assignment, ['CREATED_AT'], ''));

        const validTo =
          bpTrackingDateMsV27_(firstValue_(candidate.assignment, ['VALID_TO'], ''));

        return (
          (validFrom === null || validFrom <= saleMs) &&
          (validTo === null || saleMs <= validTo)
        );
      });

      if (activeAtSale.length === 1) {
        assignment = activeAtSale[0].assignment;
        level = activeAtSale[0].level;
      } else {
        throw new Error(
          'INTEGRIDAD BP TRACKING: no es posible identificar de forma única la asignación histórica.'
        );
      }
    }
  }

  if (!assignment || !level) {
    throw new Error(
      'No fue posible resolver la asignación/nivel BP histórico para la venta.'
    );
  }

  const assignmentId = String(
    firstValue_(assignment, ['ASSIGNMENT_ID'], '')
  ).trim().toUpperCase();

  const p1 = bpAssignmentLevelsForIdV8_(assignmentId).find(function(row) {
    return normalizeHeader_(firstValue_(row, ['PRICE_LEVEL'], '')) === 'P1';
  });

  if (!p1) {
    throw new Error('La asignación BP histórica no contiene P1.');
  }

  return {
    assignmentId: assignmentId,
    bpId: String(firstValue_(assignment, ['BP_ID'], '')).trim().toUpperCase(),
    bpCode: String(firstValue_(assignment, ['BP_CODE'], '')).trim().toUpperCase(),
    bpVersion: Number(firstValue_(assignment, ['BP_VERSION'], 0)),
    costBase: Number(firstValue_(assignment, ['COST_BASE'], 0)),
    priceLevel: priceLevel,
    rawPrice: Number(firstValue_(level, ['RAW_PRICE'], 0)),
    finalPrice: Number(firstValue_(level, ['FINAL_PRICE'], 0)),
    commercialContext: String(
      firstValue_(level, ['COMMERCIAL_CONTEXT'], '')
    ).trim().toUpperCase(),
    p1FinalPrice: Number(firstValue_(p1, ['FINAL_PRICE'], 0))
  };
}



function bpTrackingProductContextV27_(productId) {
  const row = inventoryProductFindByIdV4_(productId);

  if (!row) {
    throw new Error('Producto inexistente en BP Tracking: ' + productId + '.');
  }

  return {
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase(),
    productName: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    categoryId: String(firstValue_(row, ['CATEGORIA_ID'], '')).trim().toUpperCase()
  };
}



function bpTrackingAppendV27_(record) {
  const trackingId = String(record.TRACKING_ID || '').trim().toUpperCase();

  const existing = bpTrackingFindByIdV27_(trackingId);
  if (existing) {
    return {
      created: false,
      trackingId: trackingId,
      row: existing
    };
  }

  inventoryBpAppendByHeadersV2_(
    CYP.SHEETS.BP_SALES_TRACKING,
    record
  );

  return {
    created: true,
    trackingId: trackingId,
    row: bpTrackingFindByIdV27_(trackingId)
  };
}



function bpTrackingFindApartadoInvoiceV27_(quoteId) {
  const id = String(quoteId || '').trim().toUpperCase();

  const candidates = invoiceRowsV26R1_().filter(function(row) {
    return (
      String(firstValue_(row, ['COTIZACION_ID'], '')).trim().toUpperCase() === id &&
      normalizeHeader_(firstValue_(row, ['MODALIDAD'], '')) === 'APARTADO'
    );
  });

  if (candidates.length > 1) {
    throw new Error('INTEGRIDAD: existe más de una factura APARTADO para la misma cotización.');
  }

  return candidates.length === 1 ? candidates[0] : null;
}



function bpTrackingResolveApartadoPriceContextV27_(detail, quoteRow) {
  const productId = String(firstValue_(detail, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const salePrice = bpTrackingMoneyV27_(
    firstValue_(detail, ['PRECIO_UNITARIO_SNAPSHOT'], 0)
  );

  const quoteId = quoteRow
    ? String(firstValue_(quoteRow, ['COTIZACION_ID'], '')).trim().toUpperCase()
    : '';

  const directQuoteMatches = quoteId
    ? bpQuoteDetailsForIdV25_(quoteId).filter(function(row) {
        return (
          String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === productId &&
          Math.abs(
            Number(firstValue_(row, ['PRECIO_UNITARIO_BASE'], 0)) - salePrice
          ) <= CYP_BP_SALES_TRACKING_V27.EPSILON
        );
      })
    : [];

  if (directQuoteMatches.length === 1) {
    return {
      priceLevel: normalizeHeader_(
        firstValue_(directQuoteMatches[0], ['PRICE_LEVEL'], '')
      ),
      authorizationId: String(
        firstValue_(directQuoteMatches[0], ['BP_AUTHORIZATION_ID'], '')
      ).trim().toUpperCase()
    };
  }

  const levelCandidates = [];

  bpAssignmentRowsV8_()
    .filter(function(row) {
      return String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() === productId;
    })
    .forEach(function(assignment) {
      const assignmentId = String(
        firstValue_(assignment, ['ASSIGNMENT_ID'], '')
      ).trim().toUpperCase();

      bpAssignmentLevelsForIdV8_(assignmentId).forEach(function(level) {
        if (
          Math.abs(
            Number(firstValue_(level, ['FINAL_PRICE'], 0)) - salePrice
          ) <= CYP_BP_SALES_TRACKING_V27.EPSILON
        ) {
          levelCandidates.push({
            priceLevel: normalizeHeader_(firstValue_(level, ['PRICE_LEVEL'], '')),
            assignmentId: assignmentId
          });
        }
      });
    });

  const uniqueLevels = {};
  levelCandidates.forEach(function(item) {
    uniqueLevels[item.priceLevel] = true;
  });

  const levels = Object.keys(uniqueLevels);

  if (levels.length !== 1) {
    throw new Error(
      'INTEGRIDAD BP TRACKING APARTADO: no es posible resolver un PRICE_LEVEL único.'
    );
  }

  return {
    priceLevel: levels[0],
    authorizationId: ''
  };
}



function bpTrackingTryInvoiceV27_(input) {
  try {
    return recordBpTrackingForInvoiceV27_(input);
  } catch (error) {
    Logger.log(
      'BP TRACKING F27 - factura pendiente de reconciliacion: ' +
      String(error.message || error)
    );

    return {
      success: false,
      pendingReconciliation: true,
      error: String(error.message || error)
    };
  }
}



function bpTrackingTryApartadoV27_(input) {
  try {
    return recordBpTrackingForDeliveredApartadoV27_(input);
  } catch (error) {
    Logger.log(
      'BP TRACKING F27 - apartado pendiente de reconciliacion: ' +
      String(error.message || error)
    );

    return {
      success: false,
      pendingReconciliation: true,
      error: String(error.message || error)
    };
  }
}



function bpTrackingQuantityV27_(row) {
  const trackingId = String(firstValue_(row, ['TRACKING_ID'], '')).trim().toUpperCase();
  const source = normalizeHeader_(firstValue_(row, ['SOURCE'], ''));

  if (source === CYP_BP_SALES_TRACKING_V27.SOURCE.CASHIER) {
    const sourceDetailId = trackingId.replace(
      CYP_BP_SALES_TRACKING_V27.TRACKING_PREFIX.INVOICE,
      ''
    );

    const detail = invoiceDetailRowsV26R1_().find(function(candidate) {
      return String(
        firstValue_(candidate, ['FACTURA_DETALLE_ID'], '')
      ).trim().toUpperCase() === sourceDetailId;
    });

    return detail ? Number(firstValue_(detail, ['CANTIDAD'], 0)) : 0;
  }

  if (source === CYP_BP_SALES_TRACKING_V27.SOURCE.LAYAWAY) {
    const detailId = trackingId.replace(
      CYP_BP_SALES_TRACKING_V27.TRACKING_PREFIX.LAYAWAY,
      ''
    );

    const detail = readSheetObjects_(CYP_APARTADOS_A1.SHEETS.DETAIL).find(function(candidate) {
      return String(
        firstValue_(candidate, ['APARTADO_DETALLE_ID'], '')
      ).trim().toUpperCase() === detailId;
    });

    return detail ? Number(firstValue_(detail, ['CANTIDAD'], 0)) : 0;
  }

  return 0;
}



function bpTrackingP1PriceV27_(row) {
  const assignmentId = String(
    firstValue_(row, ['ASSIGNMENT_ID'], '')
  ).trim().toUpperCase();

  const p1 = bpAssignmentLevelsForIdV8_(assignmentId).find(function(level) {
    return normalizeHeader_(firstValue_(level, ['PRICE_LEVEL'], '')) === 'P1';
  });

  return p1 ? Number(firstValue_(p1, ['FINAL_PRICE'], 0)) : 0;
}



function bpTrackingPublicV27_(row, user) {
  const salePrice = Number(firstValue_(row, ['SALE_PRICE'], 0));
  const quantity = bpTrackingQuantityV27_(row);

  const result = {
    trackingId: String(firstValue_(row, ['TRACKING_ID'], '')).trim(),
    saleId: String(firstValue_(row, ['SALE_ID'], '')).trim(),
    quoteId: String(firstValue_(row, ['QUOTE_ID'], '')).trim(),
    productId: String(firstValue_(row, ['PRODUCT_ID'], '')).trim(),
    productName: String(firstValue_(row, ['PRODUCT_NAME_SNAPSHOT'], '')).trim(),
    categoryId: String(firstValue_(row, ['CATEGORY_ID'], '')).trim(),
    bpCode: String(firstValue_(row, ['BP_CODE'], '')).trim(),
    bpVersion: Number(firstValue_(row, ['BP_VERSION'], 0)),
    priceLevel: String(firstValue_(row, ['PRICE_LEVEL'], '')).trim(),
    salePrice: salePrice,
    effectivePrice: salePrice,
    quantity: quantity,
    sellerId: String(firstValue_(row, ['SELLER_ID'], '')).trim(),
    customerId: String(firstValue_(row, ['CUSTOMER_ID'], '')).trim(),
    transactionType: String(firstValue_(row, ['TRANSACTION_TYPE'], '')).trim(),
    commercialModality: String(firstValue_(row, ['COMMERCIAL_MODALITY'], '')).trim(),
    source: String(firstValue_(row, ['SOURCE'], '')).trim(),
    campaign: String(firstValue_(row, ['CAMPAIGN'], '')).trim(),
    channel: String(firstValue_(row, ['CHANNEL'], '')).trim(),
    saleDate: firstValue_(row, ['SALE_DATE'], ''),
    createdAt: firstValue_(row, ['CREATED_AT'], '')
  };

  if (String(user.role || '').trim().toUpperCase() !== CYP_ROLES.VENDEDOR) {
    const cost = Number(firstValue_(row, ['COST_SNAPSHOT'], 0));
    const p1Price = bpTrackingP1PriceV27_(row);
    const discountAmount = bpTrackingMoneyV27_(
      Math.max(0, p1Price - salePrice)
    );

    result.assignmentId = String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim();
    result.bpId = String(firstValue_(row, ['BP_ID'], '')).trim();
    result.costSnapshot = cost;
    result.rawPriceSnapshot = Number(firstValue_(row, ['RAW_PRICE_SNAPSHOT'], 0));
    result.finalBpPrice = Number(firstValue_(row, ['FINAL_PRICE'], 0));
    result.unitProfit = bpTrackingMoneyV27_(salePrice - cost);
    result.totalProfit = Number(firstValue_(row, ['PROFIT_AMOUNT'], 0));
    result.p1ReferencePrice = p1Price;
    result.discountDepthAmount = discountAmount;
    result.discountDepthPct =
      p1Price > 0
        ? Math.round(((discountAmount / p1Price) * 100 + Number.EPSILON) * 100) / 100
        : 0;
  }

  return result;
}



function listBpSalesTrackingV27_(input) {
  const data = input || {};
  const user = authorizeAction_(
    data.userId,
    CYP_BP_SALES_TRACKING_V27.PERMISSIONS.VIEW
  );

  const sellerId = String(data.sellerId || '').trim().toUpperCase();
  const productId = String(data.productId || '').trim().toUpperCase();
  const saleId = String(data.saleId || '').trim().toUpperCase();

  return bpTrackingRowsV27_()
    .filter(function(row) {
      const rowSeller = String(firstValue_(row, ['SELLER_ID'], '')).trim().toUpperCase();

      if (
        user.role === CYP_ROLES.VENDEDOR &&
        rowSeller !== String(user.sellerId || '').trim().toUpperCase()
      ) {
        return false;
      }

      if (user.role !== CYP_ROLES.VENDEDOR && sellerId && rowSeller !== sellerId) {
        return false;
      }

      if (
        productId &&
        String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() !== productId
      ) {
        return false;
      }

      if (
        saleId &&
        String(firstValue_(row, ['SALE_ID'], '')).trim().toUpperCase() !== saleId
      ) {
        return false;
      }

      return true;
    })
    .map(function(row) {
      return bpTrackingPublicV27_(row, user);
    });
}



function listBpSalesTrackingV27(input) {
  return listBpSalesTrackingV27_(input);
}



function bpCycleEnsurePermissionsV28_() {
  const definitions = [
    {
      PERMISO: CYP_BP_CYCLES_V28.PERMISSIONS.VIEW,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_CYCLES_V28.PERMISSIONS.MANAGE,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    }
  ];

  definitions.forEach(function(definition) {
    const key = normalizeHeader_(definition.PERMISO);

    const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS).some(function(row) {
      return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === key;
    });

    if (!exists) {
      inventoryBpAppendByHeadersV2_(CYP.SHEETS.PERMISSIONS, definition);
    }
  });

  return true;
}



function bpCycleRowsV28_() {
  return readSheetObjects_(CYP.SHEETS.BP_MODEL_CYCLES);
}



function bpCycleDateV28_(value, fieldName) {
  const text = String(value || '').trim();

  if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) {
    throw new Error((fieldName || 'FECHA') + ' debe usar formato YYYY-MM-DD.');
  }

  const parsed = Utilities.parseDate(text, CYP.TZ, 'yyyy-MM-dd');

  if (
    Utilities.formatDate(parsed, CYP.TZ, 'yyyy-MM-dd') !== text
  ) {
    throw new Error((fieldName || 'FECHA') + ' no es una fecha valida.');
  }

  return text;
}



function bpCycleDateObjectV28_(text) {
  return Utilities.parseDate(
    bpCycleDateV28_(text, 'FECHA'),
    CYP.TZ,
    'yyyy-MM-dd'
  );
}



function bpCycleAddDaysV28_(dateText, days) {
  const date = bpCycleDateObjectV28_(dateText);
  date.setDate(date.getDate() + Number(days || 0));
  return Utilities.formatDate(date, CYP.TZ, 'yyyy-MM-dd');
}



function bpCycleTodayV28_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd');
}



function bpCycleMinDateV28_(a, b) {
  return a <= b ? a : b;
}



function bpCycleTypeV28_(value) {
  const type = normalizeHeader_(value || '');

  if (
    [
      CYP_BP_CYCLES_V28.TYPE.WEEKLY,
      CYP_BP_CYCLES_V28.TYPE.MONTHLY,
      CYP_BP_CYCLES_V28.TYPE.STRUCTURAL_90D
    ].indexOf(type) === -1
  ) {
    throw new Error(
      'CYCLE_TYPE invalido. Use SEMANAL_MONITOREO, MENSUAL_PRINCIPAL o ESTRUCTURAL_90D.'
    );
  }

  return type;
}



function bpCycleRangeV28_(input) {
  const data = input || {};
  const type = bpCycleTypeV28_(data.cycleType);

  if (type === CYP_BP_CYCLES_V28.TYPE.WEEKLY) {
    const startDate = bpCycleDateV28_(data.startDate, 'START_DATE');
    return {
      cycleType: type,
      startDate: startDate,
      endDate: bpCycleAddDaysV28_(startDate, 6)
    };
  }

  if (type === CYP_BP_CYCLES_V28.TYPE.MONTHLY) {
    const year = Number(data.year);
    const month = Number(data.month);

    if (
      !Number.isInteger(year) ||
      year < 2000 ||
      year > 2100 ||
      !Number.isInteger(month) ||
      month < 1 ||
      month > 12
    ) {
      throw new Error('YEAR/MONTH invalidos para ciclo mensual.');
    }

    const startDate =
      String(year).padStart(4, '0') +
      '-' +
      String(month).padStart(2, '0') +
      '-01';

    const nextMonth = month === 12 ? 1 : month + 1;
    const nextYear = month === 12 ? year + 1 : year;

    const nextStart =
      String(nextYear).padStart(4, '0') +
      '-' +
      String(nextMonth).padStart(2, '0') +
      '-01';

    return {
      cycleType: type,
      startDate: startDate,
      endDate: bpCycleAddDaysV28_(nextStart, -1)
    };
  }

  const endDate = bpCycleDateV28_(
    data.endDate || bpCycleTodayV28_(),
    'END_DATE'
  );

  return {
    cycleType: type,
    startDate: bpCycleAddDaysV28_(endDate, -89),
    endDate: endDate
  };
}



function bpCycleIdV28_(cycleType, productId, startDate, endDate) {
  const prefix = CYP_BP_CYCLES_V28.PREFIX[cycleType];

  if (!prefix) {
    throw new Error('No existe prefijo para el tipo de ciclo.');
  }

  return [
    prefix,
    String(productId || '').trim().toUpperCase(),
    String(startDate || '').replace(/-/g, ''),
    String(endDate || '').replace(/-/g, '')
  ].join('-');
}



function bpCycleFindByIdV28_(cycleId) {
  const id = String(cycleId || '').trim().toUpperCase();

  return bpCycleRowsV28_().find(function(row) {
    return String(firstValue_(row, ['CYCLE_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function bpCycleInferTypeV28_(cycleId) {
  const id = String(cycleId || '').trim().toUpperCase();

  if (id.indexOf('CYC-W-') === 0) return CYP_BP_CYCLES_V28.TYPE.WEEKLY;
  if (id.indexOf('CYC-M-') === 0) return CYP_BP_CYCLES_V28.TYPE.MONTHLY;
  if (id.indexOf('CYC-90-') === 0) return CYP_BP_CYCLES_V28.TYPE.STRUCTURAL_90D;

  return '';
}



function bpCycleProductRowsV28_() {
  return inventoryProductRowsV4_().filter(function(row) {
    return (
      normalizeHeader_(firstValue_(row, ['ESTADO'], '')) === 'ACTIVO' &&
      booleanValue_(firstValue_(row, ['INVENTARIABLE'], false)) === true &&
      booleanValue_(firstValue_(row, ['VENDIBLE'], false)) === true
    );
  });
}



function bpCycleNormalizeSheetDateV28_(value) {
  if (value === null || value === undefined || String(value).trim() === '') {
    return '';
  }

  if (value instanceof Date && !isNaN(value.getTime())) {
    const sheetTimeZone = getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ;

    return Utilities.formatDate(
      value,
      sheetTimeZone,
      'yyyy-MM-dd'
    );
  }

  const text = String(value).trim();

  if (/^\d{4}-\d{2}-\d{2}/.test(text)) {
    return text.substring(0, 10);
  }

  const parsed = new Date(text);

  if (!isNaN(parsed.getTime())) {
    return Utilities.formatDate(
      parsed,
      CYP.TZ,
      'yyyy-MM-dd'
    );
  }

  throw new Error(
    'Fecha no interpretable en ciclo BP: ' + text
  );
}



function bpCycleMovementDateV28_(row) {
  return bpCycleNormalizeSheetDateV28_(
    firstValue_(row, ['FECHA_COMERCIAL'], '')
  );
}



function bpCycleProductMovementsV28_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  return inventoryMovementRowsV11_().filter(function(row) {
    const sameProduct =
      String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === id;

    const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));

    return sameProduct && ['APLICADO', 'REVERSADO'].indexOf(status) !== -1;
  });
}



function bpCycleSignedMovementV28_(row) {
  return (
    Number(firstValue_(row, ['CANTIDAD'], 0)) *
    Number(firstValue_(row, ['SIGNO'], 0))
  );
}



function bpCyclePhysicalBalanceBeforeV28_(movements, dateText) {
  return Math.round(
    (
      movements.reduce(function(sum, row) {
        return bpCycleMovementDateV28_(row) < dateText
          ? sum + bpCycleSignedMovementV28_(row)
          : sum;
      }, 0) +
      Number.EPSILON
    ) * 1000000
  ) / 1000000;
}



function bpCyclePhysicalBalanceThroughV28_(movements, dateText) {
  return Math.round(
    (
      movements.reduce(function(sum, row) {
        return bpCycleMovementDateV28_(row) <= dateText
          ? sum + bpCycleSignedMovementV28_(row)
          : sum;
      }, 0) +
      Number.EPSILON
    ) * 1000000
  ) / 1000000;
}



function bpCyclePurchasedUnitsV28_(movements, startDate, endDate) {
  return Math.round(
    (
      movements.reduce(function(sum, row) {
        const date = bpCycleMovementDateV28_(row);
        const type = normalizeHeader_(
          firstValue_(row, ['TIPO_MOVIMIENTO'], '')
        );

        if (
          date >= startDate &&
          date <= endDate &&
          type === 'ENTRADA_RECEPCION'
        ) {
          return sum + Number(firstValue_(row, ['CANTIDAD'], 0));
        }

        return sum;
      }, 0) +
      Number.EPSILON
    ) * 1000000
  ) / 1000000;
}



function bpCycleInventoryDaysV28_(movements, startDate, effectiveEndDate) {
  if (effectiveEndDate < startDate) return 0;

  let date = startDate;
  let stock = bpCyclePhysicalBalanceBeforeV28_(movements, startDate);
  let availableDays = 0;

  while (date <= effectiveEndDate) {
    const opening = stock;

    movements.forEach(function(row) {
      if (bpCycleMovementDateV28_(row) === date) {
        stock += bpCycleSignedMovementV28_(row);
      }
    });

    if (opening > 0.000001 || stock > 0.000001) {
      availableDays += 1;
    }

    date = bpCycleAddDaysV28_(date, 1);
  }

  return availableDays;
}



function bpCycleTrackingRowsV28_(productId, startDate, effectiveEndDate) {
  const id = String(productId || '').trim().toUpperCase();

  return bpTrackingRowsV27_().filter(function(row) {
    const saleDate = bpCycleNormalizeSheetDateV28_(
      firstValue_(row, ['SALE_DATE'], '')
    );

    return (
      String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() === id &&
      saleDate >= startDate &&
      saleDate <= effectiveEndDate
    );
  });
}



function bpCyclePredominantBpV28_(trackingRows, productId, effectiveEndDate) {
  const groups = {};

  trackingRows.forEach(function(row) {
    const assignmentId = String(
      firstValue_(row, ['ASSIGNMENT_ID'], '')
    ).trim().toUpperCase();

    if (!assignmentId) return;

    const quantity = bpTrackingQuantityV27_(row);

    if (!groups[assignmentId]) {
      groups[assignmentId] = {
        assignmentId: assignmentId,
        units: 0,
        bpId: String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase(),
        bpCode: String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase(),
        bpVersion: Number(firstValue_(row, ['BP_VERSION'], 0))
      };
    }

    groups[assignmentId].units += quantity;
  });

  const candidates = Object.keys(groups).map(function(key) {
    return groups[key];
  });

  if (candidates.length) {
    candidates.sort(function(a, b) {
      if (b.units !== a.units) return b.units - a.units;
      return a.assignmentId.localeCompare(b.assignmentId);
    });

    return candidates[0];
  }

  const product = String(productId || '').trim().toUpperCase();

  const assignments = bpAssignmentRowsV8_()
    .filter(function(row) {
      if (
        String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() !== product
      ) {
        return false;
      }

      const validFromRaw = firstValue_(row, ['VALID_FROM'], '');
      const validToRaw = firstValue_(row, ['VALID_TO'], '');

      const validFrom = String(validFromRaw || '').trim()
        ? bpCycleNormalizeSheetDateV28_(validFromRaw)
        : '';

      const validTo = String(validToRaw || '').trim()
        ? bpCycleNormalizeSheetDateV28_(validToRaw)
        : '';

      return (
        (!validFrom || validFrom <= effectiveEndDate) &&
        (!validTo || effectiveEndDate <= validTo)
      );
    })
    .sort(function(a, b) {
      const aDate = String(
        firstValue_(a, ['VALID_FROM', 'ASSIGNED_AT', 'CREATED_AT'], '')
      );
      const bDate = String(
        firstValue_(b, ['VALID_FROM', 'ASSIGNED_AT', 'CREATED_AT'], '')
      );
      return bDate.localeCompare(aDate);
    });

  const assignment = assignments.length
    ? assignments[0]
    : bpAssignmentAssertSingleCurrentV8_(product);

  if (!assignment) {
    return {
      assignmentId: '',
      units: 0,
      bpId: '',
      bpCode: '',
      bpVersion: 0
    };
  }

  return {
    assignmentId: String(
      firstValue_(assignment, ['ASSIGNMENT_ID'], '')
    ).trim().toUpperCase(),
    units: 0,
    bpId: String(firstValue_(assignment, ['BP_ID'], '')).trim().toUpperCase(),
    bpCode: String(firstValue_(assignment, ['BP_CODE'], '')).trim().toUpperCase(),
    bpVersion: Number(firstValue_(assignment, ['BP_VERSION'], 0))
  };
}



function bpCycleAverageCostV28_(trackingRows, predominantBp) {
  let units = 0;
  let costTotal = 0;

  trackingRows.forEach(function(row) {
    const quantity = bpTrackingQuantityV27_(row);
    const cost = Number(firstValue_(row, ['COST_SNAPSHOT'], 0));

    units += quantity;
    costTotal += cost * quantity;
  });

  if (units > 0) {
    return bpTrackingMoneyV27_(costTotal / units);
  }

  if (predominantBp && predominantBp.assignmentId) {
    const assignment = bpAssignmentFindByIdV8_(predominantBp.assignmentId);
    if (assignment) {
      return bpTrackingMoneyV27_(
        Number(firstValue_(assignment, ['COST_BASE'], 0))
      );
    }
  }

  return 0;
}



function bpCycleCommercialMetricsV28_(trackingRows) {
  let units = 0;
  let revenue = 0;
  let profit = 0;
  let pWeighted = 0;

  trackingRows.forEach(function(row) {
    const quantity = bpTrackingQuantityV27_(row);
    const salePrice = Number(firstValue_(row, ['SALE_PRICE'], 0));
    const priceLevel = normalizeHeader_(
      firstValue_(row, ['PRICE_LEVEL'], '')
    );
    const pNumber = Number(priceLevel.replace(/^P/, ''));

    units += quantity;
    revenue += salePrice * quantity;
    profit += Number(firstValue_(row, ['PROFIT_AMOUNT'], 0));

    if (Number.isFinite(pNumber)) {
      pWeighted += pNumber * quantity;
    }
  });

  return {
    unitsSold: Math.round((units + Number.EPSILON) * 1000000) / 1000000,
    revenue: bpTrackingMoneyV27_(revenue),
    profit: bpTrackingMoneyV27_(profit),
    averagePrice:
      units > 0 ? bpTrackingMoneyV27_(revenue / units) : 0,
    averagePLevel:
      units > 0
        ? Math.round(((pWeighted / units) + Number.EPSILON) * 10000) / 10000
        : 0
  };
}

