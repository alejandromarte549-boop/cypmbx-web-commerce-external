/* Reference only: extracted named functions from CYP Legacy GS. Not deployable as-is. No authorization to connect to production. */

function inventoryBpInvalidateCacheV2_(sheetName) {
  if (
    CYP_REQUEST_CACHE_ &&
    CYP_REQUEST_CACHE_.sheetObjects
  ) {
    delete CYP_REQUEST_CACHE_.sheetObjects[String(sheetName || '').trim()];
  }

  if (
    sheetName === CYP.SHEETS.PERMISSIONS &&
    CYP_REQUEST_CACHE_
  ) {
    CYP_REQUEST_CACHE_.sessionContexts = {};
  }
}




function inventoryBpNowV2_() {
  return Utilities.formatDate(
    new Date(),
    CYP.TZ,
    'yyyy-MM-dd HH:mm:ss'
  );
}




function inventoryBpEnsureSheetSchemaV2_(definition) {
  const ss = getCypSpreadsheet_();
  let sheet = ss.getSheetByName(definition.name);
  let created = false;
  let headerRow = 1;
  let addedHeaders = [];

  if (!sheet) {
    sheet = ss.insertSheet(definition.name);
    created = true;
    sheet.getRange(1, 1, 1, definition.headers.length)
      .setValues([Array.from(definition.headers)]);
    sheet.setFrozenRows(1);
    headerRow = 1;
  } else {
    const values = sheet.getDataRange().getValues();
    const physicallyEmpty =
      values.length === 1 &&
      values[0].every(function(cell) {
        return cell === '' || cell === null;
      });

    if (physicallyEmpty) {
      sheet.getRange(1, 1, 1, definition.headers.length)
        .setValues([Array.from(definition.headers)]);
      sheet.setFrozenRows(1);
      headerRow = 1;
    } else {
      const headerIndex = findHeaderRow_(values);

      if (headerIndex === -1) {
        throw new Error(
          'INVENTORY_BP_SCHEMA_HEADER_NOT_FOUND:' + definition.name
        );
      }

      headerRow = headerIndex + 1;
      const existingHeaders = values[headerIndex].map(normalizeHeader_);
      const existingSet = {};

      existingHeaders.forEach(function(header) {
        if (header) existingSet[header] = true;
      });

      definition.headers.forEach(function(header) {
        if (!existingSet[header]) {
          addedHeaders.push(header);
        }
      });

      if (addedHeaders.length) {
        const startColumn = Math.max(sheet.getLastColumn(), existingHeaders.length) + 1;
        sheet.getRange(headerRow, startColumn, 1, addedHeaders.length)
          .setValues([addedHeaders]);
      }

      sheet.setFrozenRows(headerRow);
    }
  }

  SpreadsheetApp.flush();
  inventoryBpInvalidateCacheV2_(definition.name);

  const structure = getSheetHeaderMap_(definition.name);
  const missingAfter = definition.headers.filter(function(header) {
    return !structure.map[header];
  });

  if (missingAfter.length) {
    throw new Error(
      'INVENTORY_BP_SCHEMA_INCOMPLETE:' +
      definition.name + ':' +
      missingAfter.join(',')
    );
  }

  return {
    sheetName: definition.name,
    created: created,
    headerRow: structure.headerRow,
    headersAdded: addedHeaders,
    headerCount: definition.headers.length
  };
}




function inventoryBpAppendByHeadersV2_(sheetName, data) {
  const structure = getSheetHeaderMap_(sheetName);
  structure.sheet.appendRow(
    buildRowFromObject_(structure.headers, data)
  );
  SpreadsheetApp.flush();
  inventoryBpInvalidateCacheV2_(sheetName);
  return true;
}




function inventoryBpEnsureUnitsV2_() {
  const sheetName = CYP.SHEETS.INVENTORY_UNITS;
  let rows = readSheetObjects_(sheetName);
  const now = inventoryBpNowV2_();
  const inserted = [];

  CYP_INVENTORY_BP_SETUP_V2.INITIAL_UNITS.forEach(function(def) {
    const exists = rows.some(function(row) {
      return normalizeHeader_(firstValue_(row, ['CODIGO'], '')) === def.CODIGO;
    });

    if (exists) return;

    inventoryBpAppendByHeadersV2_(sheetName, {
      UNIDAD_ID: def.UNIDAD_ID,
      CODIGO: def.CODIGO,
      NOMBRE: def.NOMBRE,
      SIMBOLO: def.SIMBOLO,
      DECIMALES_PERMITIDOS: def.DECIMALES_PERMITIDOS,
      ESTADO: 'ACTIVO',
      CREADO_EN: now,
      CREADO_POR: 'SYSTEM_SETUP',
      ACTUALIZADO_EN: now,
      ACTUALIZADO_POR: 'SYSTEM_SETUP'
    });

    inserted.push(def.CODIGO);
    rows = readSheetObjects_(sheetName);
  });

  return {
    inserted: inserted,
    expected: CYP_INVENTORY_BP_SETUP_V2.INITIAL_UNITS.length,
    total: readSheetObjects_(sheetName).filter(function(row) {
      return !!String(firstValue_(row, ['CODIGO'], '')).trim();
    }).length
  };
}




function inventoryBpEnsureProfilesV2_() {
  const sheetName = CYP.SHEETS.BP_PROFILES;
  let rows = readSheetObjects_(sheetName);
  const now = inventoryBpNowV2_();
  const today = Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd');
  const inserted = [];

  CYP_INVENTORY_BP_SETUP_V2.INITIAL_BP_PROFILES.forEach(function(def) {
    const exists = rows.some(function(row) {
      return (
        normalizeHeader_(firstValue_(row, ['BP_CODE'], '')) === def.code &&
        Number(firstValue_(row, ['VERSION'], 0)) === 1
      );
    });

    if (exists) return;

    inventoryBpAppendByHeadersV2_(sheetName, {
      BP_ID: 'BP-' + def.code + '-V1',
      BP_CODE: def.code,
      VERSION: 1,
      OPENING_PCT: def.opening,
      CLOSING_PCT: def.closing,
      ROUNDING_MODE: 'CEILING',
      ROUNDING_INCREMENT: 50,
      ACTIVE: true,
      VALID_FROM: today,
      VALID_TO: '',
      CREATED_AT: now,
      CREATED_BY: 'SYSTEM_SETUP',
      UPDATED_AT: now,
      UPDATED_BY: 'SYSTEM_SETUP',
      CHANGE_REASON: 'CONFIGURACION INICIAL BP CODE'
    });

    inserted.push(def.code);
    rows = readSheetObjects_(sheetName);
  });

  return {
    inserted: inserted,
    expected: CYP_INVENTORY_BP_SETUP_V2.INITIAL_BP_PROFILES.length,
    totalInitialProfiles: readSheetObjects_(sheetName).filter(function(row) {
      const code = normalizeHeader_(firstValue_(row, ['BP_CODE'], ''));
      const version = Number(firstValue_(row, ['VERSION'], 0));
      return /^BP\d{2}$/.test(code) && version === 1;
    }).length
  };
}




function inventoryBpEnsureConfigV2_() {
  const sheetName = CYP.SHEETS.BP_CONFIG;
  let rows = readSheetObjects_(sheetName);
  const now = inventoryBpNowV2_();
  const inserted = [];

  CYP_INVENTORY_BP_SETUP_V2.INITIAL_BP_CONFIG.forEach(function(def) {
    const key = normalizeHeader_(def.key);
    const exists = rows.some(function(row) {
      return normalizeHeader_(firstValue_(row, ['CONFIG_KEY'], '')) === key;
    });

    if (exists) return;

    inventoryBpAppendByHeadersV2_(sheetName, {
      CONFIG_ID: 'BP-CFG-' + key,
      CONFIG_KEY: key,
      CONFIG_VALUE: def.value,
      DATA_TYPE: def.type,
      DESCRIPTION: def.description,
      ACTIVE: true,
      UPDATED_AT: now,
      UPDATED_BY: 'SYSTEM_SETUP'
    });

    inserted.push(key);
    rows = readSheetObjects_(sheetName);
  });

  return {
    inserted: inserted,
    expected: CYP_INVENTORY_BP_SETUP_V2.INITIAL_BP_CONFIG.length,
    totalRequiredPresent: CYP_INVENTORY_BP_SETUP_V2.INITIAL_BP_CONFIG.filter(function(def) {
      const key = normalizeHeader_(def.key);
      return readSheetObjects_(sheetName).some(function(row) {
        return normalizeHeader_(firstValue_(row, ['CONFIG_KEY'], '')) === key;
      });
    }).length
  };
}




function inventoryBpEnsurePermissionsV2_() {
  const structure = getSheetHeaderMap_(CYP.SHEETS.PERMISSIONS);

  ['PERMISO','VENDEDOR','LIDER','ADMIN'].forEach(function(header) {
    if (!structure.map[header]) {
      throw new Error('INVENTORY_BP_PERMISSION_SCHEMA_INVALID:' + header);
    }
  });

  let rows = readSheetObjects_(CYP.SHEETS.PERMISSIONS);
  const inserted = [];

  CYP_INVENTORY_BP_SETUP_V2.INITIAL_PERMISSIONS.forEach(function(def) {
    const permission = normalizeHeader_(def.PERMISO);
    const exists = rows.some(function(row) {
      return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === permission;
    });

    if (exists) return;

    inventoryBpAppendByHeadersV2_(CYP.SHEETS.PERMISSIONS, def);
    inserted.push(permission);
    rows = readSheetObjects_(CYP.SHEETS.PERMISSIONS);
  });

  return {
    inserted: inserted,
    expected: CYP_INVENTORY_BP_SETUP_V2.INITIAL_PERMISSIONS.length,
    totalRequiredPresent: CYP_INVENTORY_BP_SETUP_V2.INITIAL_PERMISSIONS.filter(function(def) {
      const permission = normalizeHeader_(def.PERMISO);
      return readSheetObjects_(CYP.SHEETS.PERMISSIONS).some(function(row) {
        return normalizeHeader_(firstValue_(row, ['PERMISO'], '')) === permission;
      });
    }).length
  };
}




function inventoryBpCountDuplicateKeysV2_(sheetName, keyBuilder) {
  const counts = {};

  readSheetObjects_(sheetName).forEach(function(row) {
    const key = String(keyBuilder(row) || '').trim();
    if (!key) return;
    counts[key] = (counts[key] || 0) + 1;
  });

  return Object.keys(counts).filter(function(key) {
    return counts[key] > 1;
  });
}




function inventoryBpSetupStateV2_() {
  const ss = getCypSpreadsheet_();
  const sheets = {};

  CYP_INVENTORY_BP_SETUP_V2.SHEET_DEFINITIONS.forEach(function(def) {
    const sheet = ss.getSheetByName(def.name);
    sheets[def.name] = sheet
      ? {
          exists: true,
          rows: sheet.getLastRow(),
          columns: sheet.getLastColumn()
        }
      : {
          exists: false,
          rows: 0,
          columns: 0
        };
  });

  const permissionRows = readSheetObjects_(CYP.SHEETS.PERMISSIONS);

  return {
    sheets: sheets,
    bpProfiles: ss.getSheetByName(CYP.SHEETS.BP_PROFILES)
      ? readSheetObjects_(CYP.SHEETS.BP_PROFILES).length
      : 0,
    bpConfig: ss.getSheetByName(CYP.SHEETS.BP_CONFIG)
      ? readSheetObjects_(CYP.SHEETS.BP_CONFIG).length
      : 0,
    units: ss.getSheetByName(CYP.SHEETS.INVENTORY_UNITS)
      ? readSheetObjects_(CYP.SHEETS.INVENTORY_UNITS).length
      : 0,
    inventoryBpPermissions: permissionRows.filter(function(row) {
      const permission = normalizeHeader_(firstValue_(row, ['PERMISO'], ''));
      return permission.indexOf('INVENTARIO_') === 0 || permission.indexOf('BP_') === 0;
    }).length
  };
}




function inventoryCatalogNowV3_() {
  return Utilities.formatDate(
    new Date(),
    CYP.TZ,
    'yyyy-MM-dd HH:mm:ss'
  );
}




function inventoryCatalogGenerateIdV3_(prefix) {
  const normalizedPrefix = String(prefix || '').trim().toUpperCase();

  if (!normalizedPrefix) {
    throw new Error('CATALOG_ID_PREFIX_REQUIRED');
  }

  const timestamp = Utilities.formatDate(
    new Date(),
    CYP.TZ,
    'yyyyMMdd-HHmmss'
  );

  const suffix = Utilities
    .getUuid()
    .replace(/-/g, '')
    .substring(0, 8)
    .toUpperCase();

  return normalizedPrefix + timestamp + '-' + suffix;
}




function inventoryCatalogTextV3_(value, fieldName, options) {
  const opts = options || {};
  const label = String(fieldName || 'CAMPO').trim();
  const text = String(value === null || value === undefined ? '' : value).trim();

  if (opts.required === true && !text) {
    throw new Error(label + ' es obligatorio.');
  }

  if (
    opts.maxLength &&
    text.length > opts.maxLength
  ) {
    throw new Error(
      label + ' no puede superar ' + opts.maxLength + ' caracteres.'
    );
  }

  return opts.upper === true
    ? text.toUpperCase()
    : text;
}




function inventoryCatalogNonNegativeIntegerV3_(value, fieldName) {
  const label = String(fieldName || 'VALOR').trim();
  const numeric = Number(value);

  if (
    !Number.isFinite(numeric) ||
    numeric < 0 ||
    Math.floor(numeric) !== numeric
  ) {
    throw new Error(label + ' debe ser un entero mayor o igual que 0.');
  }

  return numeric;
}




function inventoryCatalogBooleanV3_(value) {
  return booleanValue_(value);
}




function inventoryCatalogNormalizeStatusV3_(value, defaultStatus) {
  const normalized = normalizeHeader_(
    value || defaultStatus || CYP_INVENTORY_CATALOGS_V3.STATUS.ACTIVE
  );

  if (
    normalized !== CYP_INVENTORY_CATALOGS_V3.STATUS.ACTIVE &&
    normalized !== CYP_INVENTORY_CATALOGS_V3.STATUS.INACTIVE
  ) {
    throw new Error('ESTADO inválido: ' + String(value || '') + '.');
  }

  return normalized;
}




function inventoryCatalogRequirePermissionV3_(userId, permission) {
  return authorizeAction_(
    String(userId || '').trim().toUpperCase(),
    permission
  );
}




function inventoryCatalogInvalidateV3_(sheetName) {
  inventoryBpInvalidateCacheV2_(sheetName);
}




function inventoryCatalogRowsV3_(sheetName) {
  return readSheetObjects_(sheetName);
}




function inventoryCatalogFindByIdV3_(sheetName, idHeader, idValue) {
  const id = String(idValue || '').trim().toUpperCase();

  if (!id) {
    throw new Error(idHeader + ' es obligatorio.');
  }

  return inventoryCatalogRowsV3_(sheetName).find(function(row) {
    return String(
      firstValue_(row, [idHeader], '')
    ).trim().toUpperCase() === id;
  }) || null;
}




function inventoryCatalogAssertUniqueV3_(sheetName, header, value, excludedRow) {
  const normalized = normalizeHeader_(value);

  if (!normalized) return true;

  const duplicate = inventoryCatalogRowsV3_(sheetName).find(function(row) {
    if (excludedRow && row._row === excludedRow) return false;
    return normalizeHeader_(firstValue_(row, [header], '')) === normalized;
  });

  if (duplicate) {
    throw new Error(
      header + ' duplicado en ' + sheetName + ': ' + String(value || '') + '.'
    );
  }

  return true;
}




function inventoryCatalogAppendV3_(sheetName, data) {
  const structure = getSheetHeaderMap_(sheetName);

  structure.sheet.appendRow(
    buildRowFromObject_(structure.headers, data)
  );

  SpreadsheetApp.flush();
  inventoryCatalogInvalidateV3_(sheetName);

  return structure.sheet.getLastRow();
}




function inventoryCatalogUpdateRowV3_(sheetName, rowNumber, changes) {
  const structure = getSheetHeaderMap_(sheetName);

  Object.keys(changes || {}).forEach(function(rawHeader) {
    const header = normalizeHeader_(rawHeader);
    const column = structure.map[header];

    if (!column) {
      throw new Error(
        'La columna "' + header + '" no existe en ' + sheetName + '.'
      );
    }

    structure.sheet
      .getRange(rowNumber, column)
      .setValue(changes[rawHeader]);
  });

  SpreadsheetApp.flush();
  inventoryCatalogInvalidateV3_(sheetName);
  return true;
}




function inventoryCatalogPublicCategoryV3_(row) {
  return {
    categoryId: String(firstValue_(row, ['CATEGORIA_ID'], '')).trim(),
    code: String(firstValue_(row, ['CODIGO'], '')).trim(),
    name: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    description: String(firstValue_(row, ['DESCRIPCION'], '')).trim(),
    parentCategoryId: String(firstValue_(row, ['CATEGORIA_PADRE_ID'], '')).trim(),
    level: number_(firstValue_(row, ['NIVEL'], 0)),
    order: number_(firstValue_(row, ['ORDEN'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: firstValue_(row, ['CREADO_POR'], ''),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    updatedBy: firstValue_(row, ['ACTUALIZADO_POR'], '')
  };
}




function inventoryCategoryLevelV3_(parentId) {
  const parent = String(parentId || '').trim().toUpperCase();
  if (!parent) return 0;

  const parentRow = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    'CATEGORIA_ID',
    parent
  );

  if (!parentRow) {
    throw new Error('La categoría padre no existe: ' + parent + '.');
  }

  if (
    normalizeHeader_(firstValue_(parentRow, ['ESTADO'], '')) !==
    CYP_INVENTORY_CATALOGS_V3.STATUS.ACTIVE
  ) {
    throw new Error('La categoría padre debe estar ACTIVA.');
  }

  return number_(firstValue_(parentRow, ['NIVEL'], 0)) + 1;
}




function inventoryCategoryAssertNoCycleV3_(categoryId, parentId) {
  const category = String(categoryId || '').trim().toUpperCase();
  let current = String(parentId || '').trim().toUpperCase();
  const visited = {};

  while (current) {
    if (current === category) {
      throw new Error('La categoría padre produciría un ciclo jerárquico.');
    }

    if (visited[current]) {
      throw new Error('Se detectó un ciclo existente en la jerarquía de categorías.');
    }

    visited[current] = true;

    const row = inventoryCatalogFindByIdV3_(
      CYP.SHEETS.INVENTORY_CATEGORIES,
      'CATEGORIA_ID',
      current
    );

    if (!row) {
      throw new Error('La categoría padre no existe: ' + current + '.');
    }

    current = String(
      firstValue_(row, ['CATEGORIA_PADRE_ID'], '')
    ).trim().toUpperCase();
  }

  return true;
}




function createInventoryCategory_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la categoría.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_CATALOGS
  );

  const code = inventoryCatalogTextV3_(input.code, 'CODIGO', {
    required: true,
    upper: true,
    maxLength: 40
  });

  const name = inventoryCatalogTextV3_(input.name, 'NOMBRE', {
    required: true,
    maxLength: 120
  });

  const description = inventoryCatalogTextV3_(input.description, 'DESCRIPCION', {
    maxLength: 500
  });

  const parentId = String(input.parentCategoryId || '').trim().toUpperCase();
  const order = inventoryCatalogNonNegativeIntegerV3_(input.order || 0, 'ORDEN');
  const status = inventoryCatalogNormalizeStatusV3_(input.status, 'ACTIVO');

  inventoryCatalogAssertUniqueV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    'CODIGO',
    code,
    null
  );

  const level = inventoryCategoryLevelV3_(parentId);
  const categoryId = inventoryCatalogGenerateIdV3_('CAT-');
  const now = inventoryCatalogNowV3_();

  const record = {
    CATEGORIA_ID: categoryId,
    CODIGO: code,
    NOMBRE: name,
    DESCRIPCION: description,
    CATEGORIA_PADRE_ID: parentId,
    NIVEL: level,
    ORDEN: order,
    ESTADO: status,
    CREADO_EN: now,
    CREADO_POR: user.userId,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  };

  inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_CATEGORIES, record);

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_CATEGORIA_CREAR',
    entity: CYP.SHEETS.INVENTORY_CATEGORIES,
    entityId: categoryId,
    oldValue: '',
    newValue: JSON.stringify(record),
    reason: '',
    result: 'OK',
    detail: 'Categoría de inventario creada.'
  });

  return {
    success: true,
    categoryId: categoryId,
    auditId: auditId,
    category: inventoryCatalogPublicCategoryV3_(
      inventoryCatalogFindByIdV3_(
        CYP.SHEETS.INVENTORY_CATEGORIES,
        'CATEGORIA_ID',
        categoryId
      )
    )
  };
}




function updateInventoryCategory_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la categoría.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_CATALOGS
  );

  const current = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    'CATEGORIA_ID',
    input.categoryId
  );

  if (!current) {
    throw new Error('La categoría indicada no existe.');
  }

  const currentPublic = inventoryCatalogPublicCategoryV3_(current);

  const code = input.code !== undefined
    ? inventoryCatalogTextV3_(input.code, 'CODIGO', {
        required: true,
        upper: true,
        maxLength: 40
      })
    : currentPublic.code;

  const name = input.name !== undefined
    ? inventoryCatalogTextV3_(input.name, 'NOMBRE', {
        required: true,
        maxLength: 120
      })
    : currentPublic.name;

  const description = input.description !== undefined
    ? inventoryCatalogTextV3_(input.description, 'DESCRIPCION', {
        maxLength: 500
      })
    : currentPublic.description;

  const parentId = input.parentCategoryId !== undefined
    ? String(input.parentCategoryId || '').trim().toUpperCase()
    : currentPublic.parentCategoryId;

  const order = input.order !== undefined
    ? inventoryCatalogNonNegativeIntegerV3_(input.order, 'ORDEN')
    : currentPublic.order;

  inventoryCatalogAssertUniqueV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    'CODIGO',
    code,
    current._row
  );

  inventoryCategoryAssertNoCycleV3_(currentPublic.categoryId, parentId);
  const level = inventoryCategoryLevelV3_(parentId);
  const now = inventoryCatalogNowV3_();

  const changes = {
    CODIGO: code,
    NOMBRE: name,
    DESCRIPCION: description,
    CATEGORIA_PADRE_ID: parentId,
    NIVEL: level,
    ORDEN: order,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  };

  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    current._row,
    changes
  );

  const updated = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    'CATEGORIA_ID',
    currentPublic.categoryId
  );

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_CATEGORIA_EDITAR',
    entity: CYP.SHEETS.INVENTORY_CATEGORIES,
    entityId: currentPublic.categoryId,
    oldValue: JSON.stringify(currentPublic),
    newValue: JSON.stringify(inventoryCatalogPublicCategoryV3_(updated)),
    reason: String(input.reason || '').trim(),
    result: 'OK',
    detail: 'Categoría de inventario actualizada.'
  });

  return {
    success: true,
    categoryId: currentPublic.categoryId,
    auditId: auditId,
    category: inventoryCatalogPublicCategoryV3_(updated)
  };
}




function inventoryCategoryActiveDependenciesV3_(categoryId) {
  const id = String(categoryId || '').trim().toUpperCase();

  const activeChildren = inventoryCatalogRowsV3_(CYP.SHEETS.INVENTORY_CATEGORIES)
    .filter(function(row) {
      return (
        String(firstValue_(row, ['CATEGORIA_PADRE_ID'], '')).trim().toUpperCase() === id &&
        normalizeHeader_(firstValue_(row, ['ESTADO'], '')) === 'ACTIVO'
      );
    }).length;

  const activeProducts = inventoryCatalogRowsV3_(CYP.SHEETS.INVENTORY_PRODUCTS)
    .filter(function(row) {
      return (
        String(firstValue_(row, ['CATEGORIA_ID'], '')).trim().toUpperCase() === id &&
        normalizeHeader_(firstValue_(row, ['ESTADO'], 'ACTIVO')) === 'ACTIVO'
      );
    }).length;

  return {
    activeChildren: activeChildren,
    activeProducts: activeProducts
  };
}




function inventoryCatalogPublicUnitV3_(row) {
  return {
    unitId: String(firstValue_(row, ['UNIDAD_ID'], '')).trim(),
    code: String(firstValue_(row, ['CODIGO'], '')).trim(),
    name: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    symbol: String(firstValue_(row, ['SIMBOLO'], '')).trim(),
    allowedDecimals: number_(firstValue_(row, ['DECIMALES_PERMITIDOS'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: firstValue_(row, ['CREADO_POR'], ''),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    updatedBy: firstValue_(row, ['ACTUALIZADO_POR'], '')
  };
}




function createInventoryUnit_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la unidad.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_CATALOGS
  );

  const code = inventoryCatalogTextV3_(input.code, 'CODIGO', {
    required: true,
    upper: true,
    maxLength: 20
  });

  const name = inventoryCatalogTextV3_(input.name, 'NOMBRE', {
    required: true,
    maxLength: 80
  });

  const symbol = inventoryCatalogTextV3_(input.symbol, 'SIMBOLO', {
    required: true,
    maxLength: 20
  });

  const allowedDecimals = inventoryCatalogNonNegativeIntegerV3_(
    input.allowedDecimals || 0,
    'DECIMALES_PERMITIDOS'
  );

  if (allowedDecimals > 6) {
    throw new Error('DECIMALES_PERMITIDOS no puede ser mayor que 6.');
  }

  inventoryCatalogAssertUniqueV3_(
    CYP.SHEETS.INVENTORY_UNITS,
    'CODIGO',
    code,
    null
  );

  const unitId = inventoryCatalogGenerateIdV3_('UND-');
  const now = inventoryCatalogNowV3_();

  const record = {
    UNIDAD_ID: unitId,
    CODIGO: code,
    NOMBRE: name,
    SIMBOLO: symbol,
    DECIMALES_PERMITIDOS: allowedDecimals,
    ESTADO: 'ACTIVO',
    CREADO_EN: now,
    CREADO_POR: user.userId,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  };

  inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_UNITS, record);

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_UNIDAD_CREAR',
    entity: CYP.SHEETS.INVENTORY_UNITS,
    entityId: unitId,
    oldValue: '',
    newValue: JSON.stringify(record),
    result: 'OK',
    detail: 'Unidad de inventario creada.'
  });

  return {
    success: true,
    unitId: unitId,
    auditId: auditId,
    unit: inventoryCatalogPublicUnitV3_(
      inventoryCatalogFindByIdV3_(CYP.SHEETS.INVENTORY_UNITS, 'UNIDAD_ID', unitId)
    )
  };
}




function updateInventoryUnit_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la unidad.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_CATALOGS
  );

  const current = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_UNITS,
    'UNIDAD_ID',
    input.unitId
  );

  if (!current) throw new Error('La unidad indicada no existe.');

  const before = inventoryCatalogPublicUnitV3_(current);

  const code = input.code !== undefined
    ? inventoryCatalogTextV3_(input.code, 'CODIGO', { required:true, upper:true, maxLength:20 })
    : before.code;

  const name = input.name !== undefined
    ? inventoryCatalogTextV3_(input.name, 'NOMBRE', { required:true, maxLength:80 })
    : before.name;

  const symbol = input.symbol !== undefined
    ? inventoryCatalogTextV3_(input.symbol, 'SIMBOLO', { required:true, maxLength:20 })
    : before.symbol;

  const allowedDecimals = input.allowedDecimals !== undefined
    ? inventoryCatalogNonNegativeIntegerV3_(input.allowedDecimals, 'DECIMALES_PERMITIDOS')
    : before.allowedDecimals;

  if (allowedDecimals > 6) {
    throw new Error('DECIMALES_PERMITIDOS no puede ser mayor que 6.');
  }

  inventoryCatalogAssertUniqueV3_(
    CYP.SHEETS.INVENTORY_UNITS,
    'CODIGO',
    code,
    current._row
  );

  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.INVENTORY_UNITS,
    current._row,
    {
      CODIGO: code,
      NOMBRE: name,
      SIMBOLO: symbol,
      DECIMALES_PERMITIDOS: allowedDecimals,
      ACTUALIZADO_EN: inventoryCatalogNowV3_(),
      ACTUALIZADO_POR: user.userId
    }
  );

  const updated = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_UNITS,
    'UNIDAD_ID',
    before.unitId
  );

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_UNIDAD_EDITAR',
    entity: CYP.SHEETS.INVENTORY_UNITS,
    entityId: before.unitId,
    oldValue: JSON.stringify(before),
    newValue: JSON.stringify(inventoryCatalogPublicUnitV3_(updated)),
    reason: String(input.reason || '').trim(),
    result: 'OK',
    detail: 'Unidad de inventario actualizada.'
  });

  return {
    success: true,
    unitId: before.unitId,
    auditId: auditId,
    unit: inventoryCatalogPublicUnitV3_(updated)
  };
}




function inventoryUnitActiveProductCountV3_(unitId) {
  const id = String(unitId || '').trim().toUpperCase();

  return inventoryCatalogRowsV3_(CYP.SHEETS.INVENTORY_PRODUCTS)
    .filter(function(row) {
      return (
        String(firstValue_(row, ['UNIDAD_ID'], '')).trim().toUpperCase() === id &&
        normalizeHeader_(firstValue_(row, ['ESTADO'], 'ACTIVO')) === 'ACTIVO'
      );
    }).length;
}




function inventoryCatalogPublicSupplierV3_(row) {
  return {
    supplierId: String(firstValue_(row, ['PROVEEDOR_ID'], '')).trim(),
    code: String(firstValue_(row, ['CODIGO'], '')).trim(),
    name: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    rnc: String(firstValue_(row, ['RNC'], '')).trim(),
    contact: String(firstValue_(row, ['CONTACTO'], '')).trim(),
    phone: String(firstValue_(row, ['TELEFONO'], '')).trim(),
    email: String(firstValue_(row, ['EMAIL'], '')).trim(),
    address: String(firstValue_(row, ['DIRECCION'], '')).trim(),
    paymentTerms: String(firstValue_(row, ['CONDICION_PAGO'], '')).trim(),
    creditDays: number_(firstValue_(row, ['DIAS_CREDITO'], 0)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: firstValue_(row, ['CREADO_POR'], ''),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    updatedBy: firstValue_(row, ['ACTUALIZADO_POR'], '')
  };
}




function createInventorySupplier_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del proveedor.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_SUPPLIERS
  );

  const code = inventoryCatalogTextV3_(input.code, 'CODIGO', {
    required:true, upper:true, maxLength:40
  });

  const name = inventoryCatalogTextV3_(input.name, 'NOMBRE', {
    required:true, maxLength:160
  });

  const creditDays = inventoryCatalogNonNegativeIntegerV3_(
    input.creditDays || 0,
    'DIAS_CREDITO'
  );

  inventoryCatalogAssertUniqueV3_(CYP.SHEETS.SUPPLIERS, 'CODIGO', code, null);

  const supplierId = inventoryCatalogGenerateIdV3_('PRV-');
  const now = inventoryCatalogNowV3_();

  const record = {
    PROVEEDOR_ID: supplierId,
    CODIGO: code,
    NOMBRE: name,
    RNC: inventoryCatalogTextV3_(input.rnc, 'RNC', { maxLength:30 }),
    CONTACTO: inventoryCatalogTextV3_(input.contact, 'CONTACTO', { maxLength:120 }),
    TELEFONO: inventoryCatalogTextV3_(input.phone, 'TELEFONO', { maxLength:40 }),
    EMAIL: inventoryCatalogTextV3_(input.email, 'EMAIL', { maxLength:160 }).toLowerCase(),
    DIRECCION: inventoryCatalogTextV3_(input.address, 'DIRECCION', { maxLength:300 }),
    CONDICION_PAGO: inventoryCatalogTextV3_(input.paymentTerms, 'CONDICION_PAGO', { maxLength:100 }),
    DIAS_CREDITO: creditDays,
    ESTADO: 'ACTIVO',
    CREADO_EN: now,
    CREADO_POR: user.userId,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  };

  inventoryCatalogAppendV3_(CYP.SHEETS.SUPPLIERS, record);

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_PROVEEDOR_CREAR',
    entity: CYP.SHEETS.SUPPLIERS,
    entityId: supplierId,
    oldValue: '',
    newValue: JSON.stringify(record),
    result: 'OK',
    detail: 'Proveedor de inventario creado.'
  });

  return {
    success: true,
    supplierId: supplierId,
    auditId: auditId,
    supplier: inventoryCatalogPublicSupplierV3_(
      inventoryCatalogFindByIdV3_(CYP.SHEETS.SUPPLIERS, 'PROVEEDOR_ID', supplierId)
    )
  };
}




function updateInventorySupplier_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del proveedor.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_SUPPLIERS
  );

  const current = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.SUPPLIERS,
    'PROVEEDOR_ID',
    input.supplierId
  );

  if (!current) throw new Error('El proveedor indicado no existe.');
  const before = inventoryCatalogPublicSupplierV3_(current);

  const code = input.code !== undefined
    ? inventoryCatalogTextV3_(input.code, 'CODIGO', { required:true, upper:true, maxLength:40 })
    : before.code;

  const name = input.name !== undefined
    ? inventoryCatalogTextV3_(input.name, 'NOMBRE', { required:true, maxLength:160 })
    : before.name;

  const creditDays = input.creditDays !== undefined
    ? inventoryCatalogNonNegativeIntegerV3_(input.creditDays, 'DIAS_CREDITO')
    : before.creditDays;

  inventoryCatalogAssertUniqueV3_(CYP.SHEETS.SUPPLIERS, 'CODIGO', code, current._row);

  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.SUPPLIERS,
    current._row,
    {
      CODIGO: code,
      NOMBRE: name,
      RNC: input.rnc !== undefined ? inventoryCatalogTextV3_(input.rnc, 'RNC', { maxLength:30 }) : before.rnc,
      CONTACTO: input.contact !== undefined ? inventoryCatalogTextV3_(input.contact, 'CONTACTO', { maxLength:120 }) : before.contact,
      TELEFONO: input.phone !== undefined ? inventoryCatalogTextV3_(input.phone, 'TELEFONO', { maxLength:40 }) : before.phone,
      EMAIL: input.email !== undefined ? inventoryCatalogTextV3_(input.email, 'EMAIL', { maxLength:160 }).toLowerCase() : before.email,
      DIRECCION: input.address !== undefined ? inventoryCatalogTextV3_(input.address, 'DIRECCION', { maxLength:300 }) : before.address,
      CONDICION_PAGO: input.paymentTerms !== undefined ? inventoryCatalogTextV3_(input.paymentTerms, 'CONDICION_PAGO', { maxLength:100 }) : before.paymentTerms,
      DIAS_CREDITO: creditDays,
      ACTUALIZADO_EN: inventoryCatalogNowV3_(),
      ACTUALIZADO_POR: user.userId
    }
  );

  const updated = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.SUPPLIERS,
    'PROVEEDOR_ID',
    before.supplierId
  );

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: 'INVENTARIO_PROVEEDOR_EDITAR',
    entity: CYP.SHEETS.SUPPLIERS,
    entityId: before.supplierId,
    oldValue: JSON.stringify(before),
    newValue: JSON.stringify(inventoryCatalogPublicSupplierV3_(updated)),
    reason: String(input.reason || '').trim(),
    result: 'OK',
    detail: 'Proveedor de inventario actualizado.'
  });

  return {
    success:true,
    supplierId: before.supplierId,
    auditId:auditId,
    supplier: inventoryCatalogPublicSupplierV3_(updated)
  };
}




function inventorySupplierOpenPurchasesV3_(supplierId) {
  const id = String(supplierId || '').trim().toUpperCase();
  const closed = ['RECIBIDA', 'CANCELADA'];

  return inventoryCatalogRowsV3_(CYP.SHEETS.PURCHASES)
    .filter(function(row) {
      const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
      return (
        String(firstValue_(row, ['PROVEEDOR_ID'], '')).trim().toUpperCase() === id &&
        status &&
        !closed.includes(status)
      );
    }).length;
}




function inventoryCatalogPublicWarehouseV3_(row) {
  return {
    warehouseId: String(firstValue_(row, ['ALMACEN_ID'], '')).trim(),
    code: String(firstValue_(row, ['CODIGO'], '')).trim(),
    name: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    type: normalizeHeader_(firstValue_(row, ['TIPO'], '')),
    description: String(firstValue_(row, ['DESCRIPCION'], '')).trim(),
    location: String(firstValue_(row, ['UBICACION'], '')).trim(),
    responsibleUserId: String(firstValue_(row, ['RESPONSABLE_USUARIO_ID'], '')).trim().toUpperCase(),
    allowsReceiving: booleanValue_(firstValue_(row, ['PERMITE_RECEPCION'], false)),
    allowsSales: booleanValue_(firstValue_(row, ['PERMITE_VENTA'], false)),
    allowsTransfer: booleanValue_(firstValue_(row, ['PERMITE_TRANSFERENCIA'], false)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: firstValue_(row, ['CREADO_POR'], ''),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    updatedBy: firstValue_(row, ['ACTUALIZADO_POR'], '')
  };
}




function inventoryWarehouseTypeV3_(value) {
  const type = normalizeHeader_(value || 'ALMACEN');

  if (!CYP_INVENTORY_CATALOGS_V3.WAREHOUSE_TYPES.includes(type)) {
    throw new Error('TIPO de almacén inválido: ' + String(value || '') + '.');
  }

  return type;
}




function inventoryWarehouseResponsibleV3_(userId) {
  const id = String(userId || '').trim().toUpperCase();
  if (!id) return '';

  getUserById_(id, false);
  return id;
}




function createInventoryWarehouse_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del almacén.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_WAREHOUSES
  );

  const code = inventoryCatalogTextV3_(input.code, 'CODIGO', {
    required:true, upper:true, maxLength:40
  });

  const name = inventoryCatalogTextV3_(input.name, 'NOMBRE', {
    required:true, maxLength:120
  });

  inventoryCatalogAssertUniqueV3_(
    CYP.SHEETS.INVENTORY_WAREHOUSES,
    'CODIGO',
    code,
    null
  );

  const warehouseId = inventoryCatalogGenerateIdV3_('ALM-');
  const now = inventoryCatalogNowV3_();

  const record = {
    ALMACEN_ID:warehouseId,
    CODIGO:code,
    NOMBRE:name,
    TIPO:inventoryWarehouseTypeV3_(input.type),
    DESCRIPCION:inventoryCatalogTextV3_(input.description, 'DESCRIPCION', { maxLength:500 }),
    UBICACION:inventoryCatalogTextV3_(input.location, 'UBICACION', { maxLength:300 }),
    RESPONSABLE_USUARIO_ID:inventoryWarehouseResponsibleV3_(input.responsibleUserId),
    PERMITE_RECEPCION:inventoryCatalogBooleanV3_(input.allowsReceiving),
    PERMITE_VENTA:inventoryCatalogBooleanV3_(input.allowsSales),
    PERMITE_TRANSFERENCIA:inventoryCatalogBooleanV3_(input.allowsTransfer),
    ESTADO:'ACTIVO',
    CREADO_EN:now,
    CREADO_POR:user.userId,
    ACTUALIZADO_EN:now,
    ACTUALIZADO_POR:user.userId
  };

  inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_WAREHOUSES, record);

  const auditId = writeAuditLog_({
    userId:user.userId,
    role:user.role,
    action:'INVENTARIO_ALMACEN_CREAR',
    entity:CYP.SHEETS.INVENTORY_WAREHOUSES,
    entityId:warehouseId,
    oldValue:'',
    newValue:JSON.stringify(record),
    result:'OK',
    detail:'Almacén creado.'
  });

  return {
    success:true,
    warehouseId:warehouseId,
    auditId:auditId,
    warehouse:inventoryCatalogPublicWarehouseV3_(
      inventoryCatalogFindByIdV3_(CYP.SHEETS.INVENTORY_WAREHOUSES, 'ALMACEN_ID', warehouseId)
    )
  };
}




function updateInventoryWarehouse_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del almacén.');
  }

  const user = inventoryCatalogRequirePermissionV3_(
    input.userId,
    CYP_INVENTORY_CATALOGS_V3.PERMISSIONS.MANAGE_WAREHOUSES
  );

  const current = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_WAREHOUSES,
    'ALMACEN_ID',
    input.warehouseId
  );

  if (!current) throw new Error('El almacén indicado no existe.');
  const before = inventoryCatalogPublicWarehouseV3_(current);

  const code = input.code !== undefined
    ? inventoryCatalogTextV3_(input.code, 'CODIGO', { required:true, upper:true, maxLength:40 })
    : before.code;

  const name = input.name !== undefined
    ? inventoryCatalogTextV3_(input.name, 'NOMBRE', { required:true, maxLength:120 })
    : before.name;

  inventoryCatalogAssertUniqueV3_(
    CYP.SHEETS.INVENTORY_WAREHOUSES,
    'CODIGO',
    code,
    current._row
  );

  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.INVENTORY_WAREHOUSES,
    current._row,
    {
      CODIGO:code,
      NOMBRE:name,
      TIPO:input.type !== undefined ? inventoryWarehouseTypeV3_(input.type) : before.type,
      DESCRIPCION:input.description !== undefined ? inventoryCatalogTextV3_(input.description, 'DESCRIPCION', { maxLength:500 }) : before.description,
      UBICACION:input.location !== undefined ? inventoryCatalogTextV3_(input.location, 'UBICACION', { maxLength:300 }) : before.location,
      RESPONSABLE_USUARIO_ID:input.responsibleUserId !== undefined ? inventoryWarehouseResponsibleV3_(input.responsibleUserId) : before.responsibleUserId,
      PERMITE_RECEPCION:input.allowsReceiving !== undefined ? inventoryCatalogBooleanV3_(input.allowsReceiving) : before.allowsReceiving,
      PERMITE_VENTA:input.allowsSales !== undefined ? inventoryCatalogBooleanV3_(input.allowsSales) : before.allowsSales,
      PERMITE_TRANSFERENCIA:input.allowsTransfer !== undefined ? inventoryCatalogBooleanV3_(input.allowsTransfer) : before.allowsTransfer,
      ACTUALIZADO_EN:inventoryCatalogNowV3_(),
      ACTUALIZADO_POR:user.userId
    }
  );

  const updated = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_WAREHOUSES,
    'ALMACEN_ID',
    before.warehouseId
  );

  const auditId = writeAuditLog_({
    userId:user.userId,
    role:user.role,
    action:'INVENTARIO_ALMACEN_EDITAR',
    entity:CYP.SHEETS.INVENTORY_WAREHOUSES,
    entityId:before.warehouseId,
    oldValue:JSON.stringify(before),
    newValue:JSON.stringify(inventoryCatalogPublicWarehouseV3_(updated)),
    reason:String(input.reason || '').trim(),
    result:'OK',
    detail:'Almacén actualizado.'
  });

  return {
    success:true,
    warehouseId:before.warehouseId,
    auditId:auditId,
    warehouse:inventoryCatalogPublicWarehouseV3_(updated)
  };
}




function inventoryWarehouseBlockingDependenciesV3_(warehouseId) {
  const id = String(warehouseId || '').trim().toUpperCase();

  const stockRows = inventoryCatalogRowsV3_(CYP.SHEETS.INVENTORY_STOCK)
    .filter(function(row) {
      if (String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() !== id) {
        return false;
      }

      return (
        Math.abs(number_(firstValue_(row, ['STOCK_FISICO'], 0))) > 0 ||
        Math.abs(number_(firstValue_(row, ['STOCK_RESERVADO'], 0))) > 0 ||
        Math.abs(number_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0))) > 0
      );
    }).length;

  const openTransferStatuses = [
    'BORRADOR',
    'PENDIENTE',
    'APROBADA',
    'EN_TRANSITO',
    'PARCIALMENTE_RECIBIDA'
  ];

  const openTransfers = inventoryCatalogRowsV3_(CYP.SHEETS.INVENTORY_TRANSFERS)
    .filter(function(row) {
      const origin = String(firstValue_(row, ['ALMACEN_ORIGEN_ID'], '')).trim().toUpperCase();
      const destination = String(firstValue_(row, ['ALMACEN_DESTINO_ID'], '')).trim().toUpperCase();
      const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));

      return (
        (origin === id || destination === id) &&
        openTransferStatuses.includes(status)
      );
    }).length;

  return {
    stockRows:stockRows,
    openTransfers:openTransfers
  };
}




function inventoryCatalogDeleteSyntheticRowsV3_(sheetName, idHeader, ids) {
  const wanted = {};
  (ids || []).forEach(function(id) {
    const normalized = String(id || '').trim().toUpperCase();
    if (normalized) wanted[normalized] = true;
  });

  if (!Object.keys(wanted).length) return 0;

  const structure = getSheetHeaderMap_(sheetName);
  const column = structure.map[normalizeHeader_(idHeader)];

  if (!column) {
    throw new Error('No existe columna ' + idHeader + ' en ' + sheetName + '.');
  }

  const values = structure.sheet.getDataRange().getValues();
  const rowsToDelete = [];

  for (
    let rowNumber = structure.headerRow + 1;
    rowNumber <= values.length;
    rowNumber++
  ) {
    const id = String(values[rowNumber - 1][column - 1] || '').trim().toUpperCase();
    if (wanted[id]) rowsToDelete.push(rowNumber);
  }

  rowsToDelete.sort(function(a, b) { return b - a; });
  rowsToDelete.forEach(function(rowNumber) {
    structure.sheet.deleteRow(rowNumber);
  });

  if (rowsToDelete.length) {
    SpreadsheetApp.flush();
    inventoryCatalogInvalidateV3_(sheetName);
  }

  return rowsToDelete.length;
}




function inventoryCatalogDeleteAuditRowsV3_(auditIds) {
  return inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.AUDIT,
    'AUDITORIA_ID',
    auditIds
  );
}




function inventoryProductNowV4_() {
  return Utilities.formatDate(
    new Date(),
    CYP.TZ,
    'yyyy-MM-dd HH:mm:ss'
  );
}




function inventoryProductGenerateIdV4_() {
  return inventoryCatalogGenerateIdV3_('PRD-');
}




function inventoryProductRequirePermissionV4_(userId, permission) {
  return authorizeAction_(
    String(userId || '').trim().toUpperCase(),
    permission
  );
}




function inventoryProductRowsV4_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_PRODUCTS);
}




function inventoryProductFindByIdV4_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  if (!id) {
    throw new Error('PRODUCTO_ID es obligatorio.');
  }

  return inventoryProductRowsV4_().find(function(row) {
    return String(
      firstValue_(row, ['PRODUCTO_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}




function inventoryProductStrictNumberV4_(value, fieldName, options) {
  const opts = options || {};
  const label = String(fieldName || 'VALOR').trim();

  if (
    value === null ||
    value === undefined ||
    String(value).trim() === ''
  ) {
    if (opts.required === true) {
      throw new Error(label + ' es obligatorio.');
    }
    return opts.defaultValue !== undefined
      ? Number(opts.defaultValue)
      : 0;
  }

  let numeric;

  if (typeof value === 'number') {
    numeric = value;
  } else {
    const cleaned = String(value)
      .trim()
      .replace(/RD\$/gi, '')
      .replace(/\$/g, '')
      .replace(/,/g, '')
      .trim();

    if (!/^-?\d+(\.\d+)?$/.test(cleaned)) {
      throw new Error(label + ' debe ser numérico.');
    }

    numeric = Number(cleaned);
  }

  if (!Number.isFinite(numeric)) {
    throw new Error(label + ' debe ser numérico.');
  }

  if (opts.min !== undefined && numeric < opts.min) {
    throw new Error(label + ' no puede ser menor que ' + opts.min + '.');
  }

  if (opts.max !== undefined && numeric > opts.max) {
    throw new Error(label + ' no puede ser mayor que ' + opts.max + '.');
  }

  if (opts.integer === true && Math.floor(numeric) !== numeric) {
    throw new Error(label + ' debe ser un número entero.');
  }

  return numeric;
}




function inventoryProductNormalizePctV4_(value, fieldName) {
  const label = String(fieldName || 'PORCENTAJE').trim();

  if (
    value === null ||
    value === undefined ||
    String(value).trim() === ''
  ) {
    return 0;
  }

  if (typeof value !== 'number') {
    const text = String(value).trim();
    const valid = /^\d+(\.\d+)?%?$/.test(text);
    if (!valid) {
      throw new Error(label + ' debe ser un porcentaje válido.');
    }
  }

  const pct = percentage_(value);

  if (!Number.isFinite(pct) || pct < 0 || pct > 1) {
    throw new Error(label + ' debe estar entre 0% y 100%.');
  }

  return pct;
}




function inventoryProductNormalizeTypeV4_(value) {
  const type = normalizeHeader_(value || 'PRODUCTO');

  if (!CYP_INVENTORY_PRODUCTS_V4.PRODUCT_TYPES.includes(type)) {
    throw new Error('TIPO de producto inválido: ' + String(value || '') + '.');
  }

  return type;
}




function inventoryProductNormalizeWarrantyUnitV4_(value, warrantyValue) {
  const raw = String(value || '').trim();

  if (!warrantyValue) {
    return '';
  }

  const normalized = normalizeHeader_(raw || 'MESES');

  if (!CYP_INVENTORY_PRODUCTS_V4.WARRANTY_UNITS.includes(normalized)) {
    throw new Error('GARANTIA_UNIDAD inválida: ' + raw + '.');
  }

  return normalized;
}




function inventoryProductAssertUniqueV4_(header, value, excludedRow) {
  const normalized = normalizeHeader_(value);

  if (!normalized) return true;

  const duplicate = inventoryProductRowsV4_().find(function(row) {
    if (excludedRow && row._row === excludedRow) return false;

    return normalizeHeader_(
      firstValue_(row, [header], '')
    ) === normalized;
  });

  if (duplicate) {
    throw new Error(
      header + ' duplicado en ' + CYP.SHEETS.INVENTORY_PRODUCTS + ': ' +
      String(value || '') + '.'
    );
  }

  return true;
}




function inventoryProductRequireActiveCategoryV4_(categoryId) {
  const row = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_CATEGORIES,
    'CATEGORIA_ID',
    categoryId
  );

  if (!row) {
    throw new Error('La categoría indicada no existe.');
  }

  const status = normalizeHeader_(
    firstValue_(row, ['ESTADO'], '')
  );

  if (status !== CYP_INVENTORY_PRODUCTS_V4.STATUS.ACTIVE) {
    throw new Error('La categoría indicada no está ACTIVA.');
  }

  return row;
}




function inventoryProductRequireActiveUnitV4_(unitId) {
  const row = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_UNITS,
    'UNIDAD_ID',
    unitId
  );

  if (!row) {
    throw new Error('La unidad indicada no existe.');
  }

  const status = normalizeHeader_(
    firstValue_(row, ['ESTADO'], '')
  );

  if (status !== CYP_INVENTORY_PRODUCTS_V4.STATUS.ACTIVE) {
    throw new Error('La unidad indicada no está ACTIVA.');
  }

  return row;
}




function inventoryProductPublicV4_(row) {
  if (!row) return null;

  return {
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase(),
    sku: String(firstValue_(row, ['SKU'], '')).trim().toUpperCase(),
    barcode: String(firstValue_(row, ['CODIGO_BARRAS'], '')).trim(),
    name: String(firstValue_(row, ['NOMBRE'], '')).trim(),
    description: String(firstValue_(row, ['DESCRIPCION'], '')).trim(),
    categoryId: String(firstValue_(row, ['CATEGORIA_ID'], '')).trim().toUpperCase(),
    brand: String(firstValue_(row, ['MARCA'], '')).trim(),
    model: String(firstValue_(row, ['MODELO'], '')).trim(),
    type: normalizeHeader_(firstValue_(row, ['TIPO'], 'PRODUCTO')),
    unitId: String(firstValue_(row, ['UNIDAD_ID'], '')).trim().toUpperCase(),
    appliesItbis: booleanValue_(firstValue_(row, ['APLICA_ITBIS'], false)),
    itbisRate: percentage_(firstValue_(row, ['TASA_ITBIS'], 0)),
    minimumStock: number_(firstValue_(row, ['STOCK_MINIMO'], 0)),
    maximumStock: number_(firstValue_(row, ['STOCK_MAXIMO'], 0)),
    inventoryItem: booleanValue_(firstValue_(row, ['INVENTARIABLE'], true)),
    sellable: booleanValue_(firstValue_(row, ['VENDIBLE'], true)),
    lotControl: booleanValue_(firstValue_(row, ['CONTROL_LOTE'], false)),
    serialControl: booleanValue_(firstValue_(row, ['CONTROL_SERIAL'], false)),
    warrantyValue: number_(firstValue_(row, ['GARANTIA_VALOR'], 0)),
    warrantyUnit: normalizeHeader_(firstValue_(row, ['GARANTIA_UNIDAD'], '')),
    imageUrl: String(firstValue_(row, ['IMAGEN_URL'], '')).trim(),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], 'ACTIVO')),
    version: Math.max(1, number_(firstValue_(row, ['VERSION'], 1))),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: String(firstValue_(row, ['CREADO_POR'], '')).trim().toUpperCase(),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], ''),
    updatedBy: String(firstValue_(row, ['ACTUALIZADO_POR'], '')).trim().toUpperCase()
  };
}




function inventoryProductSafeForRoleV4_(product, user) {
  if (!product) return null;

  /*
   * FASE 04 no expone costo, stock, margen, beneficio ni BP.
   * El contrato queda explícito para evitar que futuras ampliaciones
   * mezclen campos internos dentro del maestro de productos.
   */
  return Object.assign({}, product);
}




function getInventoryProduct_(input) {
  const data = input || {};
  const user = inventoryProductRequirePermissionV4_(
    data.userId,
    CYP_INVENTORY_PRODUCTS_V4.PERMISSIONS.VIEW
  );

  const row = inventoryProductFindByIdV4_(data.productId);

  if (!row) {
    throw new Error('El producto indicado no existe.');
  }

  return inventoryProductSafeForRoleV4_(
    inventoryProductPublicV4_(row),
    user
  );
}




function createInventoryProduct_(input) {
  const data = input || {};
  const user = inventoryProductRequirePermissionV4_(
    data.userId,
    CYP_INVENTORY_PRODUCTS_V4.PERMISSIONS.MANAGE
  );

  const sku = inventoryCatalogTextV3_(data.sku, 'SKU', {
    required: true,
    upper: true,
    maxLength: 60
  });

  const barcode = inventoryCatalogTextV3_(data.barcode, 'CODIGO_BARRAS', {
    required: false,
    maxLength: 100
  });

  const name = inventoryCatalogTextV3_(data.name, 'NOMBRE', {
    required: true,
    maxLength: 160
  });

  const description = inventoryCatalogTextV3_(data.description, 'DESCRIPCION', {
    required: false,
    maxLength: 1000
  });

  const categoryId = String(data.categoryId || '').trim().toUpperCase();
  const unitId = String(data.unitId || '').trim().toUpperCase();

  if (!categoryId) throw new Error('CATEGORIA_ID es obligatorio.');
  if (!unitId) throw new Error('UNIDAD_ID es obligatorio.');

  inventoryProductRequireActiveCategoryV4_(categoryId);
  inventoryProductRequireActiveUnitV4_(unitId);

  inventoryProductAssertUniqueV4_('SKU', sku, null);

  if (barcode) {
    inventoryProductAssertUniqueV4_('CODIGO_BARRAS', barcode, null);
  }

  const brand = inventoryCatalogTextV3_(data.brand, 'MARCA', {
    required: false,
    maxLength: 100
  });

  const model = inventoryCatalogTextV3_(data.model, 'MODELO', {
    required: false,
    maxLength: 100
  });

  const type = inventoryProductNormalizeTypeV4_(data.type || 'PRODUCTO');

  const appliesItbis = booleanValue_(data.appliesItbis);
  const itbisRate = appliesItbis
    ? inventoryProductNormalizePctV4_(data.itbisRate, 'TASA_ITBIS')
    : 0;

  const minimumStock = inventoryProductStrictNumberV4_(
    data.minimumStock,
    'STOCK_MINIMO',
    { min: 0, defaultValue: 0 }
  );

  const maximumStock = inventoryProductStrictNumberV4_(
    data.maximumStock,
    'STOCK_MAXIMO',
    { min: 0, defaultValue: 0 }
  );

  if (maximumStock > 0 && maximumStock < minimumStock) {
    throw new Error('STOCK_MAXIMO no puede ser menor que STOCK_MINIMO.');
  }

  const warrantyValue = inventoryProductStrictNumberV4_(
    data.warrantyValue,
    'GARANTIA_VALOR',
    { min: 0, defaultValue: 0 }
  );

  const warrantyUnit = inventoryProductNormalizeWarrantyUnitV4_(
    data.warrantyUnit,
    warrantyValue
  );

  const imageUrl = inventoryCatalogTextV3_(data.imageUrl, 'IMAGEN_URL', {
    required: false,
    maxLength: 1000
  });

  const status = inventoryCatalogNormalizeStatusV3_(data.status, 'ACTIVO');
  const productId = inventoryProductGenerateIdV4_();
  const now = inventoryProductNowV4_();

  const inventoryItem =
    data.inventoryItem === undefined
      ? true
      : booleanValue_(data.inventoryItem);

  const record = {
    PRODUCTO_ID: productId,
    SKU: sku,
    CODIGO_BARRAS: barcode,
    NOMBRE: name,
    DESCRIPCION: description,
    CATEGORIA_ID: categoryId,
    MARCA: brand,
    MODELO: model,
    TIPO: type,
    UNIDAD_ID: unitId,
    APLICA_ITBIS: appliesItbis,
    TASA_ITBIS: itbisRate,
    STOCK_MINIMO: minimumStock,
    STOCK_MAXIMO: maximumStock,
    INVENTARIABLE: inventoryItem,
    VENDIBLE: data.sellable === undefined ? true : booleanValue_(data.sellable),
    CONTROL_LOTE: booleanValue_(data.lotControl),
    CONTROL_SERIAL: inventoryItem ? true : booleanValue_(data.serialControl),
    GARANTIA_VALOR: warrantyValue,
    GARANTIA_UNIDAD: warrantyUnit,
    IMAGEN_URL: imageUrl,
    ESTADO: status,
    VERSION: 1,
    CREADO_EN: now,
    CREADO_POR: user.userId,
    ACTUALIZADO_EN: now,
    ACTUALIZADO_POR: user.userId
  };

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    /* Revalidar dentro del lock para evitar colisiones simultáneas. */
    inventoryProductAssertUniqueV4_('SKU', sku, null);
    if (barcode) inventoryProductAssertUniqueV4_('CODIGO_BARRAS', barcode, null);

    inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_PRODUCTS, record);

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'CREAR_PRODUCTO_INVENTARIO',
      entity: CYP.SHEETS.INVENTORY_PRODUCTS,
      entityId: productId,
      oldValue: '',
      newValue: JSON.stringify(record),
      reason: String(data.reason || '').trim(),
      result: 'OK',
      detail: 'Producto creado en el maestro de Inventario.'
    });

    return {
      success: true,
      productId: productId,
      auditId: auditId,
      product: inventoryProductPublicV4_(
        inventoryProductFindByIdV4_(productId)
      )
    };
  } finally {
    lock.releaseLock();
  }
}




function updateInventoryProduct_(input) {
  const data = input || {};
  const user = inventoryProductRequirePermissionV4_(
    data.userId,
    CYP_INVENTORY_PRODUCTS_V4.PERMISSIONS.MANAGE
  );

  const current = inventoryProductFindByIdV4_(data.productId);

  if (!current) {
    throw new Error('El producto indicado no existe.');
  }

  const before = inventoryProductPublicV4_(current);

  const sku = data.sku !== undefined
    ? inventoryCatalogTextV3_(data.sku, 'SKU', { required: true, upper: true, maxLength: 60 })
    : before.sku;

  const barcode = data.barcode !== undefined
    ? inventoryCatalogTextV3_(data.barcode, 'CODIGO_BARRAS', { required: false, maxLength: 100 })
    : before.barcode;

  const name = data.name !== undefined
    ? inventoryCatalogTextV3_(data.name, 'NOMBRE', { required: true, maxLength: 160 })
    : before.name;

  const description = data.description !== undefined
    ? inventoryCatalogTextV3_(data.description, 'DESCRIPCION', { required: false, maxLength: 1000 })
    : before.description;

  const categoryId = data.categoryId !== undefined
    ? String(data.categoryId || '').trim().toUpperCase()
    : before.categoryId;

  const unitId = data.unitId !== undefined
    ? String(data.unitId || '').trim().toUpperCase()
    : before.unitId;

  if (!categoryId) throw new Error('CATEGORIA_ID es obligatorio.');
  if (!unitId) throw new Error('UNIDAD_ID es obligatorio.');

  inventoryProductRequireActiveCategoryV4_(categoryId);
  inventoryProductRequireActiveUnitV4_(unitId);

  inventoryProductAssertUniqueV4_('SKU', sku, current._row);
  if (barcode) inventoryProductAssertUniqueV4_('CODIGO_BARRAS', barcode, current._row);

  const brand = data.brand !== undefined
    ? inventoryCatalogTextV3_(data.brand, 'MARCA', { required: false, maxLength: 100 })
    : before.brand;

  const model = data.model !== undefined
    ? inventoryCatalogTextV3_(data.model, 'MODELO', { required: false, maxLength: 100 })
    : before.model;

  const type = data.type !== undefined
    ? inventoryProductNormalizeTypeV4_(data.type)
    : before.type;

  const appliesItbis = data.appliesItbis !== undefined
    ? booleanValue_(data.appliesItbis)
    : before.appliesItbis;

  const itbisRate = appliesItbis
    ? (data.itbisRate !== undefined
        ? inventoryProductNormalizePctV4_(data.itbisRate, 'TASA_ITBIS')
        : before.itbisRate)
    : 0;

  const minimumStock = data.minimumStock !== undefined
    ? inventoryProductStrictNumberV4_(data.minimumStock, 'STOCK_MINIMO', { min: 0 })
    : before.minimumStock;

  const maximumStock = data.maximumStock !== undefined
    ? inventoryProductStrictNumberV4_(data.maximumStock, 'STOCK_MAXIMO', { min: 0 })
    : before.maximumStock;

  if (maximumStock > 0 && maximumStock < minimumStock) {
    throw new Error('STOCK_MAXIMO no puede ser menor que STOCK_MINIMO.');
  }

  const warrantyValue = data.warrantyValue !== undefined
    ? inventoryProductStrictNumberV4_(data.warrantyValue, 'GARANTIA_VALOR', { min: 0 })
    : before.warrantyValue;

  const warrantyUnit = data.warrantyUnit !== undefined || data.warrantyValue !== undefined
    ? inventoryProductNormalizeWarrantyUnitV4_(
        data.warrantyUnit !== undefined ? data.warrantyUnit : before.warrantyUnit,
        warrantyValue
      )
    : before.warrantyUnit;

  const imageUrl = data.imageUrl !== undefined
    ? inventoryCatalogTextV3_(data.imageUrl, 'IMAGEN_URL', { required: false, maxLength: 1000 })
    : before.imageUrl;

  const inventoryItem =
    data.inventoryItem !== undefined
      ? booleanValue_(data.inventoryItem)
      : before.inventoryItem;

  const changes = {
    SKU: sku,
    CODIGO_BARRAS: barcode,
    NOMBRE: name,
    DESCRIPCION: description,
    CATEGORIA_ID: categoryId,
    MARCA: brand,
    MODELO: model,
    TIPO: type,
    UNIDAD_ID: unitId,
    APLICA_ITBIS: appliesItbis,
    TASA_ITBIS: itbisRate,
    STOCK_MINIMO: minimumStock,
    STOCK_MAXIMO: maximumStock,
    INVENTARIABLE: inventoryItem,
    VENDIBLE: data.sellable !== undefined ? booleanValue_(data.sellable) : before.sellable,
    CONTROL_LOTE: data.lotControl !== undefined ? booleanValue_(data.lotControl) : before.lotControl,
    CONTROL_SERIAL: inventoryItem
      ? true
      : (data.serialControl !== undefined ? booleanValue_(data.serialControl) : before.serialControl),
    GARANTIA_VALOR: warrantyValue,
    GARANTIA_UNIDAD: warrantyUnit,
    IMAGEN_URL: imageUrl,
    VERSION: before.version + 1,
    ACTUALIZADO_EN: inventoryProductNowV4_(),
    ACTUALIZADO_POR: user.userId
  };

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    const lockedCurrent = inventoryProductFindByIdV4_(before.productId);

    if (!lockedCurrent) {
      throw new Error('El producto dejó de estar disponible durante la actualización.');
    }

    inventoryProductAssertUniqueV4_('SKU', sku, lockedCurrent._row);
    if (barcode) inventoryProductAssertUniqueV4_('CODIGO_BARRAS', barcode, lockedCurrent._row);

    inventoryCatalogUpdateRowV3_(
      CYP.SHEETS.INVENTORY_PRODUCTS,
      lockedCurrent._row,
      changes
    );

    const updated = inventoryProductFindByIdV4_(before.productId);
    const after = inventoryProductPublicV4_(updated);

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'ACTUALIZAR_PRODUCTO_INVENTARIO',
      entity: CYP.SHEETS.INVENTORY_PRODUCTS,
      entityId: before.productId,
      oldValue: JSON.stringify(before),
      newValue: JSON.stringify(after),
      reason: String(data.reason || '').trim(),
      result: 'OK',
      detail: 'Producto actualizado. Versión ' + before.version + ' -> ' + after.version + '.'
    });

    return {
      success: true,
      productId: before.productId,
      auditId: auditId,
      previousVersion: before.version,
      currentVersion: after.version,
      product: after
    };
  } finally {
    lock.releaseLock();
  }
}




function inventoryProductDeleteSyntheticRowsV4_(ids) {
  return inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.INVENTORY_PRODUCTS,
    'PRODUCTO_ID',
    ids
  );
}




function inventoryCostNowV5_() {
  return formatCypDateTime_(new Date());
}




function inventoryCostGenerateIdV5_() {
  return inventoryCatalogGenerateIdV3_('CST-');
}




function inventoryCostRequirePermissionV5_(userId, permission) {
  return authorizeAction_(
    String(userId || '').trim().toUpperCase(),
    permission
  );
}




function inventoryCostRowsV5_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_COSTS);
}




function inventoryCostFindByIdV5_(costId) {
  const id = String(costId || '').trim().toUpperCase();

  if (!id) {
    throw new Error('COSTO_ID es obligatorio.');
  }

  return inventoryCostRowsV5_().find(function(row) {
    return String(
      firstValue_(row, ['COSTO_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}




function inventoryCostStrictPositiveV5_(value, fieldName) {
  const label = String(fieldName || 'COSTO_UNITARIO').trim();

  if (
    value === null ||
    value === undefined ||
    String(value).trim() === ''
  ) {
    throw new Error(label + ' es obligatorio.');
  }

  let numeric;

  if (typeof value === 'number') {
    numeric = value;
  } else {
    const cleaned = String(value)
      .trim()
      .replace(/RD\$/gi, '')
      .replace(/\$/g, '')
      .replace(/,/g, '')
      .trim();

    if (!/^\d+(\.\d+)?$/.test(cleaned)) {
      throw new Error(label + ' debe ser numérico.');
    }

    numeric = Number(cleaned);
  }

  if (!Number.isFinite(numeric) || numeric <= 0) {
    throw new Error(label + ' debe ser mayor que 0.');
  }

  return Math.round((numeric + Number.EPSILON) * 10000) / 10000;
}




function inventoryCostCurrencyV5_(value) {
  const currency = String(
    value || CYP_INVENTORY_COSTS_V5.DEFAULT_CURRENCY
  ).trim().toUpperCase();

  if (!/^[A-Z]{3}$/.test(currency)) {
    throw new Error('MONEDA debe utilizar un código de 3 letras, por ejemplo DOP o USD.');
  }

  return currency;
}




function inventoryCostDateTimeV5_(value, fieldName, defaultNow) {
  const label = String(fieldName || 'FECHA').trim();

  if (
    value === null ||
    value === undefined ||
    String(value).trim() === ''
  ) {
    if (defaultNow === true) {
      return inventoryCostNowV5_();
    }

    return '';
  }

  const parsed = parseSessionDateTime_(value);

  if (!parsed || isNaN(parsed)) {
    throw new Error(label + ' no contiene una fecha/hora válida.');
  }

  return formatCypDateTime_(parsed);
}


/*
 * Normaliza una fecha YA ALMACENADA en Google Sheets sin desplazar
 * su valor visible por diferencias entre la zona horaria de la hoja
 * y la zona horaria del proyecto de Apps Script.
 *
 * Si Sheets devuelve Date, reconstruimos el texto usando la zona horaria
 * propia del Spreadsheet. Si devuelve el texto canónico, lo conservamos.
 */


function inventoryCostStoredDateTimeKeyV5_(value, fieldName) {
  const label = String(fieldName || 'FECHA').trim();

  if (value === null || value === undefined || value === '') {
    return '';
  }

  if (value instanceof Date && !isNaN(value)) {
    const spreadsheetTimeZone =
      getCypSpreadsheet_().getSpreadsheetTimeZone() || CYP.TZ;

    return Utilities.formatDate(
      value,
      spreadsheetTimeZone,
      'yyyy-MM-dd HH:mm:ss'
    );
  }

  const text = String(value).trim();

  if (/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(text)) {
    return text;
  }

  const parsed = parseSessionDateTime_(value);

  if (!parsed || isNaN(parsed)) {
    throw new Error(label + ' no contiene una fecha/hora válida.');
  }

  return formatCypDateTime_(parsed);
}




function inventoryCostRequireActiveProductV5_(productId) {
  const row = inventoryProductFindByIdV4_(productId);

  if (!row) {
    throw new Error('El producto indicado no existe.');
  }

  const product = inventoryProductPublicV4_(row);

  if (product.status !== 'ACTIVO') {
    throw new Error('El producto indicado no está ACTIVO.');
  }

  if (!product.inventoryItem) {
    throw new Error('El producto indicado no está marcado como INVENTARIABLE.');
  }

  return row;
}




function inventoryCostOptionalReferenceV5_(sheetName, idHeader, value, label, options) {
  const id = String(value || '').trim().toUpperCase();
  const opts = options || {};

  if (!id) return '';

  const row = inventoryCatalogFindByIdV3_(
    sheetName,
    idHeader,
    id
  );

  if (!row) {
    throw new Error((label || idHeader) + ' no existe: ' + id + '.');
  }

  if (opts.requireActive === true) {
    const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));

    if (status !== 'ACTIVO') {
      throw new Error((label || idHeader) + ' no está ACTIVO: ' + id + '.');
    }
  }

  return id;
}




function inventoryCostPublicV5_(row) {
  if (!row) return null;

  return {
    costId: String(firstValue_(row, ['COSTO_ID'], '')).trim().toUpperCase(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase(),
    unitCost: number_(firstValue_(row, ['COSTO_UNITARIO'], 0)),
    currency: String(firstValue_(row, ['MONEDA'], '')).trim().toUpperCase(),
    supplierId: String(firstValue_(row, ['PROVEEDOR_ID'], '')).trim().toUpperCase(),
    purchaseId: String(firstValue_(row, ['COMPRA_ID'], '')).trim().toUpperCase(),
    receiptId: String(firstValue_(row, ['RECEPCION_ID'], '')).trim().toUpperCase(),
    lotId: String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase(),
    validFrom: firstValue_(row, ['VIGENTE_DESDE'], ''),
    validTo: firstValue_(row, ['VIGENTE_HASTA'], ''),
    isCurrent: booleanValue_(firstValue_(row, ['ES_COSTO_ACTUAL'], false)),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    createdAt: firstValue_(row, ['CREADO_EN'], ''),
    createdBy: String(firstValue_(row, ['CREADO_POR'], '')).trim().toUpperCase()
  };
}




function inventoryCostCurrentRowsForProductV5_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  return inventoryCostRowsV5_().filter(function(row) {
    const sameProduct = String(
      firstValue_(row, ['PRODUCTO_ID'], '')
    ).trim().toUpperCase() === id;

    const status = normalizeHeader_(
      firstValue_(row, ['ESTADO'], '')
    );

    const currentFlag = booleanValue_(
      firstValue_(row, ['ES_COSTO_ACTUAL'], false)
    );

    return sameProduct &&
      status === CYP_INVENTORY_COSTS_V5.STATUS.CURRENT &&
      currentFlag === true;
  });
}




function inventoryCostAssertSingleCurrentV5_(productId) {
  const currentRows = inventoryCostCurrentRowsForProductV5_(productId);

  if (currentRows.length > 1) {
    throw new Error(
      'INTEGRIDAD DE COSTOS: el producto ' +
      String(productId || '').trim().toUpperCase() +
      ' posee más de un costo vigente.'
    );
  }

  return currentRows.length === 1
    ? currentRows[0]
    : null;
}




function registerInventoryCost_(input) {
  const data = input || {};

  const user = inventoryCostRequirePermissionV5_(
    data.userId,
    CYP_INVENTORY_COSTS_V5.PERMISSIONS.MANAGE
  );

  const productId = String(data.productId || '').trim().toUpperCase();

  if (!productId) {
    throw new Error('PRODUCTO_ID es obligatorio.');
  }

  inventoryCostRequireActiveProductV5_(productId);

  const unitCost = inventoryCostStrictPositiveV5_(
    data.unitCost,
    'COSTO_UNITARIO'
  );

  const currency = inventoryCostCurrencyV5_(data.currency);
  const validFrom = inventoryCostDateTimeV5_(data.validFrom, 'VIGENTE_DESDE', true);

  const supplierId = inventoryCostOptionalReferenceV5_(
    CYP.SHEETS.SUPPLIERS,
    'PROVEEDOR_ID',
    data.supplierId,
    'PROVEEDOR_ID',
    { requireActive: true }
  );

  const purchaseId = inventoryCostOptionalReferenceV5_(
    CYP.SHEETS.PURCHASES,
    'COMPRA_ID',
    data.purchaseId,
    'COMPRA_ID'
  );

  const receiptId = inventoryCostOptionalReferenceV5_(
    CYP.SHEETS.RECEIPTS,
    'RECEPCION_ID',
    data.receiptId,
    'RECEPCION_ID'
  );

  const lotId = inventoryCostOptionalReferenceV5_(
    CYP.SHEETS.INVENTORY_LOTS,
    'LOTE_ID',
    data.lotId,
    'LOTE_ID'
  );

  const reason = String(data.reason || '').trim();
  const costId = inventoryCostGenerateIdV5_();
  const createdAt = inventoryCostNowV5_();

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  let previousRow = null;
  let previousSnapshot = null;
  let newRowNumber = 0;

  try {
    /* Revalidaciones críticas dentro del lock. */
    inventoryCostRequireActiveProductV5_(productId);
    previousRow = inventoryCostAssertSingleCurrentV5_(productId);

    if (previousRow) {
      previousSnapshot = {
        row: previousRow._row,
        VIGENTE_HASTA: firstValue_(previousRow, ['VIGENTE_HASTA'], ''),
        ES_COSTO_ACTUAL: firstValue_(previousRow, ['ES_COSTO_ACTUAL'], false),
        ESTADO: firstValue_(previousRow, ['ESTADO'], '')
      };

      const previousRawFrom = firstValue_(
        previousRow,
        ['VIGENTE_DESDE'],
        ''
      );

      const previousFromKey = inventoryCostStoredDateTimeKeyV5_(
        previousRawFrom,
        'VIGENTE_DESDE ACTUAL'
      );

      const newFromKey = validFrom;

      /*
       * COMPARACIÓN CANÓNICA SIN DESPLAZAMIENTO DE ZONA HORARIA.
       * El valor previo se reconstruye con la zona propia del Spreadsheet,
       * que preserva exactamente la fecha/hora visible que fue escrita.
       * El valor nuevo ya llega en formato canónico yyyy-MM-dd HH:mm:ss.
       */
      if (
        previousFromKey &&
        newFromKey &&
        newFromKey < previousFromKey
      ) {
        throw new Error(
          'VIGENTE_DESDE del nuevo costo no puede ser anterior al costo vigente actual.'
        );
      }

      inventoryCatalogUpdateRowV3_(
        CYP.SHEETS.INVENTORY_COSTS,
        previousRow._row,
        {
          VIGENTE_HASTA: validFrom,
          ES_COSTO_ACTUAL: false,
          ESTADO: CYP_INVENTORY_COSTS_V5.STATUS.HISTORICAL
        }
      );
    }

    const record = {
      COSTO_ID: costId,
      PRODUCTO_ID: productId,
      COSTO_UNITARIO: unitCost,
      MONEDA: currency,
      PROVEEDOR_ID: supplierId,
      COMPRA_ID: purchaseId,
      RECEPCION_ID: receiptId,
      LOTE_ID: lotId,
      VIGENTE_DESDE: validFrom,
      VIGENTE_HASTA: '',
      ES_COSTO_ACTUAL: true,
      ESTADO: CYP_INVENTORY_COSTS_V5.STATUS.CURRENT,
      CREADO_EN: createdAt,
      CREADO_POR: user.userId
    };

    newRowNumber = inventoryCatalogAppendV3_(
      CYP.SHEETS.INVENTORY_COSTS,
      record
    );

    const currentRows = inventoryCostCurrentRowsForProductV5_(productId);

    if (
      currentRows.length !== 1 ||
      String(firstValue_(currentRows[0], ['COSTO_ID'], '')).trim().toUpperCase() !== costId
    ) {
      throw new Error(
        'No fue posible verificar que el nuevo costo sea el único costo vigente.'
      );
    }

    const current = inventoryCostPublicV5_(currentRows[0]);

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: previousRow
        ? 'CAMBIAR_COSTO_INVENTARIO'
        : 'REGISTRAR_COSTO_INVENTARIO',
      entity: CYP.SHEETS.INVENTORY_COSTS,
      entityId: costId,
      oldValue: previousRow
        ? JSON.stringify(inventoryCostPublicV5_(previousRow))
        : '',
      newValue: JSON.stringify(current),
      reason: reason,
      result: 'OK',
      detail: previousRow
        ? 'Nuevo costo vigente creado y costo anterior cerrado como HISTORICO.'
        : 'Primer costo vigente creado para el producto.'
    });

    return {
      success: true,
      costId: costId,
      productId: productId,
      previousCostId: previousRow
        ? String(firstValue_(previousRow, ['COSTO_ID'], '')).trim().toUpperCase()
        : '',
      currentCost: current,
      auditId: auditId,
      bpImpactPending: true
    };

  } catch (error) {
    /*
     * Rollback técnico de una transacción que no logró completarse.
     * No representa eliminación de un histórico real confirmado.
     */
    try {
      if (newRowNumber > 0) {
        const created = inventoryCostFindByIdV5_(costId);
        if (created) {
          getCypSheet_(CYP.SHEETS.INVENTORY_COSTS).deleteRow(created._row);
          SpreadsheetApp.flush();
          inventoryCatalogInvalidateV3_(CYP.SHEETS.INVENTORY_COSTS);
        }
      }

      if (previousSnapshot) {
        inventoryCatalogUpdateRowV3_(
          CYP.SHEETS.INVENTORY_COSTS,
          previousSnapshot.row,
          {
            VIGENTE_HASTA: previousSnapshot.VIGENTE_HASTA,
            ES_COSTO_ACTUAL: previousSnapshot.ES_COSTO_ACTUAL,
            ESTADO: previousSnapshot.ESTADO
          }
        );
      }
    } catch (rollbackError) {
      throw new Error(
        'FALLO CRÍTICO DURANTE ROLLBACK DE COSTO. Error original: ' +
        error.message +
        ' | Error rollback: ' +
        rollbackError.message
      );
    }

    throw error;

  } finally {
    lock.releaseLock();
  }
}




function inventoryCostDeleteSyntheticRowsV5_(costIds) {
  return inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.INVENTORY_COSTS,
    'COSTO_ID',
    costIds
  );
}




function bpProfilesInvalidateV6_() {
  inventoryBpInvalidateCacheV2_(CYP.SHEETS.BP_PROFILES);
}



function bpProfilesRowsV6_() {
  return readSheetObjects_(CYP.SHEETS.BP_PROFILES);
}



function bpProfileNormalizeCodeV6_(value) {
  const code = String(value || '').trim().toUpperCase();
  if (!/^BP\d{2,}$/.test(code)) {
    throw new Error('BP_CODE inválido. Debe utilizar el formato BP seguido de al menos dos dígitos, por ejemplo BP16.');
  }
  return code;
}



function bpProfileStrictPctV6_(value, label) {
  if (value === null || value === undefined || value === '') {
    throw new Error(label + ' es obligatorio.');
  }

  let numeric;
  if (typeof value === 'number') {
    numeric = value;
  } else {
    const text = String(value).trim();
    numeric = text.indexOf('%') !== -1
      ? number_(text) / 100
      : number_(text);
    if (numeric > 1) numeric = numeric / 100;
  }

  if (!Number.isFinite(numeric) || numeric < 0 || numeric > 1) {
    throw new Error(label + ' debe estar entre 0% y 100%.');
  }

  return Math.round((numeric + Number.EPSILON) * 1000000) / 1000000;
}



function bpProfileStrictPositiveIntegerV6_(value, label) {
  const numeric = Number(value);
  if (!Number.isInteger(numeric) || numeric <= 0) {
    throw new Error(label + ' debe ser un entero mayor que 0.');
  }
  return numeric;
}



function bpProfilePublicV6_(row) {
  return {
    bpId: String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase(),
    code: String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase(),
    version: Number(firstValue_(row, ['VERSION'], 0)),
    openingPct: percentage_(firstValue_(row, ['OPENING_PCT'], 0)),
    closingPct: percentage_(firstValue_(row, ['CLOSING_PCT'], 0)),
    roundingMode: String(firstValue_(row, ['ROUNDING_MODE'], '')).trim().toUpperCase(),
    roundingIncrement: Number(firstValue_(row, ['ROUNDING_INCREMENT'], 0)),
    active: booleanValue_(firstValue_(row, ['ACTIVE'], false)),
    validFrom: firstValue_(row, ['VALID_FROM'], ''),
    validTo: firstValue_(row, ['VALID_TO'], ''),
    createdAt: firstValue_(row, ['CREATED_AT'], ''),
    createdBy: String(firstValue_(row, ['CREATED_BY'], '')).trim().toUpperCase(),
    updatedAt: firstValue_(row, ['UPDATED_AT'], ''),
    updatedBy: String(firstValue_(row, ['UPDATED_BY'], '')).trim().toUpperCase(),
    changeReason: String(firstValue_(row, ['CHANGE_REASON'], '')).trim()
  };
}



function bpProfileRowsByCodeV6_(code) {
  const normalized = bpProfileNormalizeCodeV6_(code);
  return bpProfilesRowsV6_()
    .filter(function(row) {
      return String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase() === normalized;
    })
    .sort(function(a, b) {
      return Number(firstValue_(a, ['VERSION'], 0)) - Number(firstValue_(b, ['VERSION'], 0));
    });
}



function bpProfileCurrentRowV6_(code, includeInactive) {
  const rows = bpProfileRowsByCodeV6_(code);
  if (!rows.length) return null;

  const activeRows = rows.filter(function(row) {
    return booleanValue_(firstValue_(row, ['ACTIVE'], false));
  });

  if (activeRows.length > 1) {
    throw new Error('INTEGRIDAD BP: existe más de una versión activa para ' + bpProfileNormalizeCodeV6_(code) + '.');
  }

  if (activeRows.length === 1) return activeRows[0];
  if (includeInactive === true) return rows[rows.length - 1];
  return null;
}



function bpProfileFindByIdV6_(bpId) {
  const id = String(bpId || '').trim().toUpperCase();
  if (!id) return null;
  return bpProfilesRowsV6_().find(function(row) {
    return String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function bpProfileIsVersionUsedV6_(row) {
  const bpId = String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase();
  const code = String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase();
  const version = Number(firstValue_(row, ['VERSION'], 0));

  const sheetChecks = [
    { sheet: CYP.SHEETS.BP_ASSIGNMENTS, id: ['BP_ID'], code: ['BP_CODE'], version: ['BP_VERSION'] },
    { sheet: CYP.SHEETS.BP_PRICE_LEVELS, id: ['BP_ID'], code: ['BP_CODE'], version: ['BP_VERSION'] },
    { sheet: CYP.SHEETS.BP_PRICE_AUTHORIZATIONS, id: ['BP_ID'], code: [], version: ['BP_VERSION'] },
    { sheet: CYP.SHEETS.BP_PRICE_EXCEPTIONS, id: ['BP_ID'], code: [], version: ['BP_VERSION'] },
    { sheet: CYP.SHEETS.BP_SALES_TRACKING, id: ['BP_ID'], code: ['BP_CODE'], version: ['BP_VERSION'] },
    { sheet: CYP.SHEETS.BP_MODEL_CYCLES, id: ['BP_ID'], code: ['BP_CODE'], version: ['BP_VERSION'] },
    { sheet: CYP.SHEETS.BP_COST_SIMULATIONS, id: ['CURRENT_BP_ID'], code: ['CURRENT_BP_CODE'], version: ['CURRENT_BP_VERSION'] }
  ];

  return sheetChecks.some(function(def) {
    const rows = readSheetObjects_(def.sheet);
    return rows.some(function(candidate) {
      const candidateId = def.id.length
        ? String(firstValue_(candidate, def.id, '')).trim().toUpperCase()
        : '';
      const candidateCode = def.code.length
        ? String(firstValue_(candidate, def.code, '')).trim().toUpperCase()
        : '';
      const candidateVersion = Number(firstValue_(candidate, def.version, 0));

      return (
        (candidateId && candidateId === bpId && candidateVersion === version) ||
        (candidateCode && candidateCode === code && candidateVersion === version)
      );
    });
  });
}



function bpProfileUpdatePhysicalRowV6_(rowNumber, patch) {
  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.BP_PROFILES,
    rowNumber,
    patch
  );
  bpProfilesInvalidateV6_();
}



function bpProfileAppendV6_(data) {
  inventoryBpAppendByHeadersV2_(CYP.SHEETS.BP_PROFILES, data);
  bpProfilesInvalidateV6_();
}



function listBpProfiles_(input) {
  input = input || {};
  const userId = String(input.userId || '').trim().toUpperCase();
  if (userId) {
    const user = getUserById_(userId, false);
    const canView = (
      user.role === CYP_ROLES.ADMIN ||
      hasPermission_(user.userId, CYP_BP_PROFILES_V6.VIEW_PERMISSION) ||
      hasPermission_(user.userId, 'BP_PRECIOS_VER')
    );
    if (!canView) throw new Error('ACCESO DENEGADO. No posee permiso para consultar el catálogo BP.');
  }

  const includeInactive = input.includeInactive === true;
  const codeFilter = input.code ? bpProfileNormalizeCodeV6_(input.code) : '';

  return bpProfilesRowsV6_()
    .filter(function(row) {
      if (codeFilter && String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase() !== codeFilter) return false;
      if (!includeInactive && !booleanValue_(firstValue_(row, ['ACTIVE'], false))) return false;
      return true;
    })
    .map(bpProfilePublicV6_)
    .sort(function(a, b) {
      if (a.code !== b.code) return a.code.localeCompare(b.code);
      return a.version - b.version;
    });
}



function createBpProfile_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del perfil BP.');
  }

  const user = requirePermission_(input.userId, CYP_BP_PROFILES_V6.MANAGE_PERMISSION);
  const code = bpProfileNormalizeCodeV6_(input.code);
  const opening = bpProfileStrictPctV6_(input.openingPct, 'OPENING_PCT');
  const closing = bpProfileStrictPctV6_(input.closingPct, 'CLOSING_PCT');
  const reason = String(input.reason || '').trim();

  if (opening < closing) {
    throw new Error('OPENING_PCT no puede ser menor que CLOSING_PCT.');
  }
  if (reason.length < 3) {
    throw new Error('Debe indicar el motivo de creación del perfil BP.');
  }

  const roundingMode = normalizeHeader_(input.roundingMode || CYP_BP_PROFILES_V6.DEFAULT_ROUNDING_MODE);
  if (roundingMode !== 'CEILING') {
    throw new Error('ROUNDING_MODE no permitido en la política CYP actual. Debe ser CEILING.');
  }

  const roundingIncrement = bpProfileStrictPositiveIntegerV6_(
    input.roundingIncrement || CYP_BP_PROFILES_V6.DEFAULT_ROUNDING_INCREMENT,
    'ROUNDING_INCREMENT'
  );

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    if (bpProfileRowsByCodeV6_(code).length) {
      throw new Error('Ya existe el perfil ' + code + '. Para cambiarlo debe crear una nueva versión.');
    }

    const now = inventoryBpNowV2_();
    const today = dateKey_(todayCyp_());
    const bpId = 'BP-' + code + '-V1';

    bpProfileAppendV6_({
      BP_ID: bpId,
      BP_CODE: code,
      VERSION: 1,
      OPENING_PCT: opening,
      CLOSING_PCT: closing,
      ROUNDING_MODE: roundingMode,
      ROUNDING_INCREMENT: roundingIncrement,
      ACTIVE: true,
      VALID_FROM: today,
      VALID_TO: '',
      CREATED_AT: now,
      CREATED_BY: user.userId,
      UPDATED_AT: now,
      UPDATED_BY: user.userId,
      CHANGE_REASON: reason
    });

    const created = bpProfileFindByIdV6_(bpId);
    if (!created) throw new Error('No fue posible verificar físicamente el nuevo perfil BP.');

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'CREAR_BP_PROFILE',
      entity: CYP.SHEETS.BP_PROFILES,
      entityId: bpId,
      oldValue: '',
      newValue: JSON.stringify(bpProfilePublicV6_(created)),
      reason: reason,
      result: 'OK',
      detail: 'Perfil BP dinámico creado.'
    });

    return {
      success: true,
      bpId: bpId,
      code: code,
      version: 1,
      profile: bpProfilePublicV6_(created),
      auditId: auditId
    };
  } finally {
    lock.releaseLock();
  }
}



function createBpProfileVersion_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la nueva versión BP.');
  }

  const user = requirePermission_(input.userId, CYP_BP_PROFILES_V6.MANAGE_PERMISSION);
  const code = bpProfileNormalizeCodeV6_(input.code);
  const reason = String(input.reason || '').trim();

  if (reason.length < 3) {
    throw new Error('Debe indicar el motivo del cambio de versión BP.');
  }

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    const current = bpProfileCurrentRowV6_(code, true);
    if (!current) throw new Error('No existe el perfil ' + code + '.');

    const currentPublic = bpProfilePublicV6_(current);
    const opening = input.openingPct !== undefined
      ? bpProfileStrictPctV6_(input.openingPct, 'OPENING_PCT')
      : currentPublic.openingPct;
    const closing = input.closingPct !== undefined
      ? bpProfileStrictPctV6_(input.closingPct, 'CLOSING_PCT')
      : currentPublic.closingPct;

    if (opening < closing) {
      throw new Error('OPENING_PCT no puede ser menor que CLOSING_PCT.');
    }

    const roundingMode = normalizeHeader_(input.roundingMode || currentPublic.roundingMode || CYP_BP_PROFILES_V6.DEFAULT_ROUNDING_MODE);
    if (roundingMode !== 'CEILING') {
      throw new Error('ROUNDING_MODE no permitido en la política CYP actual. Debe ser CEILING.');
    }

    const roundingIncrement = input.roundingIncrement !== undefined
      ? bpProfileStrictPositiveIntegerV6_(input.roundingIncrement, 'ROUNDING_INCREMENT')
      : currentPublic.roundingIncrement;

    const nextVersion = currentPublic.version + 1;
    const nextBpId = 'BP-' + code + '-V' + nextVersion;

    if (bpProfileFindByIdV6_(nextBpId)) {
      throw new Error('La versión destino ya existe: ' + nextBpId + '.');
    }

    const now = inventoryBpNowV2_();
    const today = dateKey_(todayCyp_());

    if (currentPublic.active) {
      bpProfileUpdatePhysicalRowV6_(current._row, {
        ACTIVE: false,
        VALID_TO: today,
        UPDATED_AT: now,
        UPDATED_BY: user.userId
      });
    }

    try {
      bpProfileAppendV6_({
        BP_ID: nextBpId,
        BP_CODE: code,
        VERSION: nextVersion,
        OPENING_PCT: opening,
        CLOSING_PCT: closing,
        ROUNDING_MODE: roundingMode,
        ROUNDING_INCREMENT: roundingIncrement,
        ACTIVE: true,
        VALID_FROM: today,
        VALID_TO: '',
        CREATED_AT: now,
        CREATED_BY: user.userId,
        UPDATED_AT: now,
        UPDATED_BY: user.userId,
        CHANGE_REASON: reason
      });
    } catch (creationError) {
      if (currentPublic.active) {
        bpProfileUpdatePhysicalRowV6_(current._row, {
          ACTIVE: true,
          VALID_TO: currentPublic.validTo || '',
          UPDATED_AT: currentPublic.updatedAt || '',
          UPDATED_BY: currentPublic.updatedBy || ''
        });
      }
      throw creationError;
    }

    const created = bpProfileFindByIdV6_(nextBpId);
    if (!created) {
      throw new Error('No fue posible verificar físicamente la nueva versión BP.');
    }

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'VERSIONAR_BP_PROFILE',
      entity: CYP.SHEETS.BP_PROFILES,
      entityId: nextBpId,
      oldValue: JSON.stringify(currentPublic),
      newValue: JSON.stringify(bpProfilePublicV6_(created)),
      reason: reason,
      result: 'OK',
      detail: 'Se creó una nueva versión. La versión anterior permanece histórica e inmutable.'
    });

    return {
      success: true,
      previousBpId: currentPublic.bpId,
      previousVersion: currentPublic.version,
      newBpId: nextBpId,
      newVersion: nextVersion,
      previousVersionWasUsed: bpProfileIsVersionUsedV6_(current),
      profile: bpProfilePublicV6_(created),
      auditId: auditId
    };
  } finally {
    lock.releaseLock();
  }
}



function bpProfileDeleteSyntheticUsageV6_(assignmentIds) {
  return inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.BP_ASSIGNMENTS,
    'ASSIGNMENT_ID',
    assignmentIds
  );
}

