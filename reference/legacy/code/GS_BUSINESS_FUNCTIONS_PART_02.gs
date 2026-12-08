/* Reference only: extracted named functions from CYP Legacy GS. Not deployable as-is. No authorization to connect to production. */

function bpProfileDeleteSyntheticRowsV6_(bpIds) {
  return inventoryCatalogDeleteSyntheticRowsV3_(
    CYP.SHEETS.BP_PROFILES,
    'BP_ID',
    bpIds
  );
}



function bpEngineStrictPositiveNumberV7_(value, label) {
  const numeric = Number(value);

  if (!Number.isFinite(numeric) || numeric <= 0) {
    throw new Error((label || 'VALOR') + ' debe ser un número mayor que 0.');
  }

  return numeric;
}



function bpEngineRoundUpV7_(rawPrice, increment) {
  const raw = bpEngineStrictPositiveNumberV7_(rawPrice, 'RAW_PRICE');
  const step = Number(increment || CYP_BP_ENGINE_V7.ROUNDING_INCREMENT);

  if (!Number.isInteger(step) || step <= 0) {
    throw new Error('ROUNDING_INCREMENT debe ser un entero mayor que 0.');
  }

  /*
   * Protección contra pequeños residuos binarios.
   * Si el valor ya está exactamente en el múltiplo comercial,
   * no debe saltar al siguiente escalón por un error de coma flotante.
   */
  const quotient = raw / step;
  const nearestInteger = Math.round(quotient);
  const epsilon = 1e-10;
  const multiplier = Math.abs(quotient - nearestInteger) <= epsilon
    ? nearestInteger
    : Math.ceil(quotient - epsilon);

  return multiplier * step;
}



function bpEngineCommercialContextV7_(sequence) {
  const n = Number(sequence);

  if (n <= 2) {
    return 'FINANCIAMIENTO';
  }

  if (n <= 4) {
    return 'CONTADO';
  }

  if (n <= 7) {
    return 'COMBO';
  }

  return 'MAYOREO';
}



function bpEngineAuthorityV7_(sequence) {
  const n = Number(sequence);

  if (n <= 5) return CYP_ROLES.VENDEDOR;
  if (n <= 8) return CYP_ROLES.LIDER;
  return CYP_ROLES.ADMIN;
}



function bpEngineNormalizeProfileV7_(profile) {
  if (!profile || typeof profile !== 'object') {
    throw new Error('PERFIL BP es obligatorio para generar P1–P10.');
  }

  const opening = bpProfileStrictPctV6_(profile.openingPct, 'OPENING_PCT');
  const closing = bpProfileStrictPctV6_(profile.closingPct, 'CLOSING_PCT');

  if (opening < closing) {
    throw new Error('OPENING_PCT no puede ser menor que CLOSING_PCT.');
  }

  const roundingMode = normalizeHeader_(
    profile.roundingMode || CYP_BP_ENGINE_V7.ROUNDING_MODE
  );

  if (roundingMode !== CYP_BP_ENGINE_V7.ROUNDING_MODE) {
    throw new Error('ROUNDING_MODE no permitido. La política CYP actual exige CEILING.');
  }

  const roundingIncrement = bpProfileStrictPositiveIntegerV6_(
    profile.roundingIncrement || CYP_BP_ENGINE_V7.ROUNDING_INCREMENT,
    'ROUNDING_INCREMENT'
  );

  return {
    bpId: String(profile.bpId || '').trim().toUpperCase(),
    code: bpProfileNormalizeCodeV6_(profile.code),
    version: bpProfileStrictPositiveIntegerV6_(profile.version, 'VERSION'),
    openingPct: opening,
    closingPct: closing,
    roundingMode: roundingMode,
    roundingIncrement: roundingIncrement,
    active: profile.active !== false
  };
}



function bpEngineGetProfileV7_(input) {
  input = input || {};

  const bpId = String(input.bpId || '').trim().toUpperCase();

  if (bpId) {
    const row = bpProfileFindByIdV6_(bpId);
    if (!row) {
      throw new Error('No existe el BP_ID ' + bpId + '.');
    }
    return bpEngineNormalizeProfileV7_(bpProfilePublicV6_(row));
  }

  const code = bpProfileNormalizeCodeV6_(input.bpCode || input.code);
  const hasVersion = input.bpVersion !== undefined && input.bpVersion !== null && input.bpVersion !== '';

  const profile = getBpProfile_({
    code: code,
    version: hasVersion ? input.bpVersion : undefined,
    includeInactive: hasVersion === true
  });

  if (!profile) {
    throw new Error(
      hasVersion
        ? 'No existe ' + code + ' versión ' + input.bpVersion + '.'
        : 'No existe una versión activa de ' + code + '.'
    );
  }

  return bpEngineNormalizeProfileV7_(profile);
}



function bpEngineBuildLadderFromProfileV7_(profileInput, costInput) {
  const profile = bpEngineNormalizeProfileV7_(profileInput);
  const cost = bpEngineStrictPositiveNumberV7_(costInput, 'COSTO_BASE');

  const step = (
    profile.openingPct -
    profile.closingPct
  ) / CYP_BP_ENGINE_V7.INTERVAL_COUNT;

  const levels = [];

  for (let sequence = 1; sequence <= CYP_BP_ENGINE_V7.LEVEL_COUNT; sequence++) {
    let percentage = profile.openingPct - ((sequence - 1) * step);

    if (sequence === 1) percentage = profile.openingPct;
    if (sequence === CYP_BP_ENGINE_V7.LEVEL_COUNT) percentage = profile.closingPct;

    const rawPrice = cost * (1 + percentage);
    const finalPrice = bpEngineRoundUpV7_(
      rawPrice,
      profile.roundingIncrement
    );

    levels.push({
      priceLevel: 'P' + sequence,
      sequence: sequence,
      percentage: percentage,
      rawPrice: rawPrice,
      finalPrice: finalPrice,
      profitAmount: finalPrice - cost,
      commercialContext: bpEngineCommercialContextV7_(sequence),
      authorityRequired: bpEngineAuthorityV7_(sequence)
    });
  }

  return {
    bpId: profile.bpId,
    bpCode: profile.code,
    bpVersion: profile.version,
    costBase: cost,
    openingPct: profile.openingPct,
    closingPct: profile.closingPct,
    intervalStep: step,
    roundingMode: profile.roundingMode,
    roundingIncrement: profile.roundingIncrement,
    levels: levels
  };
}



function generatePriceLadder_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información para generar la escalera BP.');
  }

  const profile = input.profile
    ? bpEngineNormalizeProfileV7_(input.profile)
    : bpEngineGetProfileV7_(input);

  return bpEngineBuildLadderFromProfileV7_(
    profile,
    input.costBase !== undefined ? input.costBase : input.cost
  );
}



function bpEngineAssertLadderIntegrityV7_(ladder) {
  if (!ladder || !Array.isArray(ladder.levels) || ladder.levels.length !== 10) {
    throw new Error('INTEGRIDAD BP: la escalera debe contener exactamente P1–P10.');
  }

  for (let i = 0; i < ladder.levels.length; i++) {
    const level = ladder.levels[i];

    if (level.sequence !== i + 1 || level.priceLevel !== 'P' + (i + 1)) {
      throw new Error('INTEGRIDAD BP: secuencia P incorrecta.');
    }

    if (level.finalPrice % ladder.roundingIncrement !== 0) {
      throw new Error('INTEGRIDAD BP: FINAL_PRICE no respeta el múltiplo comercial.');
    }

    if (level.finalPrice + 1e-9 < level.rawPrice) {
      throw new Error('INTEGRIDAD BP: FINAL_PRICE quedó por debajo de RAW_PRICE.');
    }

    if (i > 0) {
      const previous = ladder.levels[i - 1];

      if (level.percentage > previous.percentage + 1e-12) {
        throw new Error('INTEGRIDAD BP: los porcentajes no son descendentes.');
      }

      if (level.rawPrice > previous.rawPrice + 1e-8) {
        throw new Error('INTEGRIDAD BP: los precios matemáticos no son descendentes.');
      }

      if (level.finalPrice > previous.finalPrice + 1e-8) {
        throw new Error('INTEGRIDAD BP: los precios comerciales no son descendentes.');
      }
    }
  }

  const first = ladder.levels[0];
  const last = ladder.levels[9];

  if (Math.abs(first.percentage - ladder.openingPct) > 1e-12) {
    throw new Error('INTEGRIDAD BP: P1 no coincide con apertura.');
  }

  if (Math.abs(last.percentage - ladder.closingPct) > 1e-12) {
    throw new Error('INTEGRIDAD BP: P10 no coincide con cierre.');
  }

  return true;
}



function bpAssignmentGenerateIdV8_(prefix) {
  return String(prefix || '') + Utilities.getUuid().replace(/-/g, '').toUpperCase();
}



function bpAssignmentRowsV8_() {
  return readSheetObjects_(CYP.SHEETS.BP_ASSIGNMENTS);
}



function bpAssignmentPriceRowsV8_() {
  return readSheetObjects_(CYP.SHEETS.BP_PRICE_LEVELS);
}



function bpAssignmentFindByIdV8_(assignmentId) {
  const id = String(assignmentId || '').trim().toUpperCase();
  if (!id) return null;

  return bpAssignmentRowsV8_().find(function(row) {
    return String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function bpAssignmentCurrentRowsForProductV8_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  return bpAssignmentRowsV8_().filter(function(row) {
    return (
      String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() === id &&
      String(firstValue_(row, ['VALID_TO'], '')).trim() === ''
    );
  });
}



function bpAssignmentAssertSingleCurrentV8_(productId) {
  const rows = bpAssignmentCurrentRowsForProductV8_(productId);

  if (rows.length > 1) {
    throw new Error('INTEGRIDAD BP: existe más de una asignación vigente para el producto ' + productId + '.');
  }

  return rows.length === 1 ? rows[0] : null;
}



function bpAssignmentNormalizeStatusV8_(value) {
  const status = normalizeHeader_(value || 'NUEVO');

  if (!CYP_BP_ASSIGNMENTS_V8.STATUS.includes(status)) {
    throw new Error('STATUS de asignación BP inválido: ' + status + '.');
  }

  return status;
}



function bpAssignmentCostLevelV8_(costValue) {
  const cost = bpEngineStrictPositiveNumberV7_(costValue, 'COSTO_BASE');

  if (cost >= 100 && cost < 10000) return 'A';
  if (cost >= 10000 && cost < 20000) return 'B';
  if (cost >= 20000) return 'C';

  /*
   * La arquitectura aprobada comienza la clasificación A en RD$100.
   * Costos positivos inferiores a RD$100 no son forzados dentro de una
   * categoría inexistente; Gerencia puede asignar un BP explícitamente.
   */
  return 'NO_CLASIFICADO';
}



function bpAssignmentRecommendationGroupsV8_(costLevel) {
  const level = String(costLevel || '').trim().toUpperCase();
  const definition = CYP_BP_ASSIGNMENTS_V8.COST_LEVELS[level];

  if (!definition) return {};

  const result = {};
  Object.keys(definition.groups).forEach(function(groupName) {
    result[groupName] = Array.from(definition.groups[groupName]);
  });
  return result;
}



function bpAssignmentFlattenRecommendationsV8_(groups) {
  const seen = {};
  const result = [];

  Object.keys(groups || {}).forEach(function(groupName) {
    (groups[groupName] || []).forEach(function(code) {
      if (!seen[code]) {
        seen[code] = true;
        result.push(code);
      }
    });
  });

  return result;
}



function bpAssignmentCurrentCostV8_(productId) {
  const currentRow = inventoryCostAssertSingleCurrentV5_(productId);

  if (!currentRow) {
    throw new Error('El producto no tiene un costo vigente. Debe registrar el costo antes de asignar BP.');
  }

  const cost = inventoryCostPublicV5_(currentRow);

  if (normalizeHeader_(cost.status) !== CYP_INVENTORY_COSTS_V5.STATUS.CURRENT || cost.isCurrent !== true) {
    throw new Error('INTEGRIDAD COSTO: el costo localizado no está marcado como vigente.');
  }

  return cost;
}



function bpAssignmentPreparationV8_(productId) {
  const productRow = inventoryCostRequireActiveProductV5_(productId);
  const product = inventoryProductPublicV4_(productRow);
  const currentCost = bpAssignmentCurrentCostV8_(productId);
  const costLevel = bpAssignmentCostLevelV8_(currentCost.unitCost);
  const recommendationGroups = bpAssignmentRecommendationGroupsV8_(costLevel);

  return {
    product: product,
    currentCost: currentCost,
    costLevel: costLevel,
    recommendationGroups: recommendationGroups,
    recommendedBpCodes: bpAssignmentFlattenRecommendationsV8_(recommendationGroups)
  };
}



function bpAssignmentPublicRowV8_(row, user) {
  if (!row) return null;

  const result = {
    assignmentId: String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim().toUpperCase(),
    productId: String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase(),
    bpId: String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase(),
    bpCode: String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase(),
    bpVersion: Number(firstValue_(row, ['BP_VERSION'], 0)),
    costLevel: String(firstValue_(row, ['COST_LEVEL'], '')).trim().toUpperCase(),
    commercialObjective: String(firstValue_(row, ['COMMERCIAL_OBJECTIVE'], '')).trim(),
    status: String(firstValue_(row, ['STATUS'], '')).trim().toUpperCase(),
    assignedBy: String(firstValue_(row, ['ASSIGNED_BY'], '')).trim().toUpperCase(),
    assignedAt: firstValue_(row, ['ASSIGNED_AT'], ''),
    validFrom: firstValue_(row, ['VALID_FROM'], ''),
    validTo: firstValue_(row, ['VALID_TO'], ''),
    createdAt: firstValue_(row, ['CREATED_AT'], '')
  };

  if (user && hasPermission_(user.userId, CYP_BP_ASSIGNMENTS_V8.COST_PERMISSION)) {
    result.costBase = number_(firstValue_(row, ['COST_BASE'], 0));
  }

  return result;
}



function bpAssignmentPublicLevelV8_(row, user) {
  const safe = {
    priceLevelId: String(firstValue_(row, ['PRICE_LEVEL_ID'], '')).trim().toUpperCase(),
    assignmentId: String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim().toUpperCase(),
    priceLevel: String(firstValue_(row, ['PRICE_LEVEL'], '')).trim().toUpperCase(),
    sequence: Number(firstValue_(row, ['SEQUENCE'], 0)),
    finalPrice: number_(firstValue_(row, ['FINAL_PRICE'], 0)),
    commercialContext: String(firstValue_(row, ['COMMERCIAL_CONTEXT'], '')).trim().toUpperCase(),
    authorityRequired: String(firstValue_(row, ['AUTHORITY_REQUIRED'], '')).trim().toUpperCase(),
    createdAt: firstValue_(row, ['CREATED_AT'], '')
  };

  /*
   * Solo quien posee BP_COSTOS_VER recibe campos con los que puede
   * reconstruirse costo/margen/beneficio. VENDEDOR nunca llega a esta API
   * porque BP_ASIGNACIONES_VER está denegado por la matriz actual.
   */
  if (user && hasPermission_(user.userId, CYP_BP_ASSIGNMENTS_V8.COST_PERMISSION)) {
    safe.percentage = percentage_(firstValue_(row, ['PERCENTAGE'], 0));
    safe.rawPrice = number_(firstValue_(row, ['RAW_PRICE'], 0));
    safe.profitAmount = number_(firstValue_(row, ['PROFIT_AMOUNT'], 0));
  }

  return safe;
}



function bpAssignmentLevelsForIdV8_(assignmentId) {
  const id = String(assignmentId || '').trim().toUpperCase();

  return bpAssignmentPriceRowsV8_()
    .filter(function(row) {
      return String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim().toUpperCase() === id;
    })
    .sort(function(a, b) {
      return Number(firstValue_(a, ['SEQUENCE'], 0)) - Number(firstValue_(b, ['SEQUENCE'], 0));
    });
}



function bpAssignmentAppendV8_(record) {
  return inventoryCatalogAppendV3_(CYP.SHEETS.BP_ASSIGNMENTS, record);
}



function bpAssignmentAppendLevelV8_(record) {
  return inventoryCatalogAppendV3_(CYP.SHEETS.BP_PRICE_LEVELS, record);
}



function bpAuthorizationGenerateIdV9_() {
  return 'BP-AUT-' + Utilities.getUuid().replace(/-/g, '').toUpperCase();
}



function bpAuthorizationRowsV9_() {
  return readSheetObjects_(CYP.SHEETS.BP_PRICE_AUTHORIZATIONS);
}



function bpAuthorizationFindByIdV9_(authorizationId) {
  const id = String(authorizationId || '').trim().toUpperCase();
  if (!id) return null;

  return bpAuthorizationRowsV9_().find(function(row) {
    return String(firstValue_(row, ['AUTHORIZATION_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function bpAuthorizationLevelNumberV9_(value) {
  const text = String(value || '').trim().toUpperCase();
  const match = /^P(10|[1-9])$/.exec(text);
  if (!match) throw new Error('PRICE_LEVEL inválido. Debe estar entre P1 y P10.');
  return Number(match[1]);
}



function bpAuthorizationRequiredRoleV9_(sequence) {
  const n = Number(sequence);
  if (n >= 1 && n <= 5) return 'VENDEDOR';
  if (n >= 6 && n <= 8) return 'LIDER';
  if (n >= 9 && n <= 10) return 'ADMIN';
  throw new Error('Secuencia de precio inválida.');
}



function bpAuthorizationRequiredPermissionV9_(sequence) {
  const n = Number(sequence);
  if (n >= 6 && n <= 8) return CYP_BP_AUTH_V9.LEADER_PERMISSION;
  if (n >= 9 && n <= 10) return CYP_BP_AUTH_V9.MANAGEMENT_PERMISSION;
  return '';
}



function bpAuthorizationCanonicalDateV9_(value, fieldName, allowBlank) {
  if (value === null || value === undefined || String(value).trim() === '') {
    if (allowBlank === true) return '';
    throw new Error(String(fieldName || 'FECHA') + ' es obligatoria.');
  }
  return inventoryCostStoredDateTimeKeyV5_(value, fieldName || 'FECHA');
}



function bpAuthorizationIsExpiredV9_(row) {
  const expiresAtRaw = firstValue_(row, ['EXPIRES_AT'], '');
  if (expiresAtRaw === null || expiresAtRaw === undefined || String(expiresAtRaw).trim() === '') return false;
  const expiresAt = bpAuthorizationCanonicalDateV9_(expiresAtRaw, 'EXPIRES_AT', false);
  return expiresAt < inventoryBpNowV2_();
}



function bpAuthorizationFindLevelV9_(productId, priceLevel) {
  const product = String(productId || '').trim().toUpperCase();
  if (!product) throw new Error('PRODUCT_ID es obligatorio.');

  const sequence = bpAuthorizationLevelNumberV9_(priceLevel);
  const assignment = bpAssignmentAssertSingleCurrentV8_(product);
  if (!assignment) throw new Error('El producto no tiene una asignación BP vigente.');

  const assignmentId = String(firstValue_(assignment, ['ASSIGNMENT_ID'], '')).trim().toUpperCase();
  const level = bpAssignmentLevelsForIdV8_(assignmentId).find(function(row) {
    return Number(firstValue_(row, ['SEQUENCE'], 0)) === sequence;
  });

  if (!level) throw new Error('No existe el nivel ' + String(priceLevel).toUpperCase() + ' para la asignación BP vigente.');

  return {
    assignment: assignment,
    assignmentId: assignmentId,
    level: level,
    sequence: sequence,
    priceLevel: 'P' + sequence,
    finalPrice: number_(firstValue_(level, ['FINAL_PRICE'], 0)),
    requiredRole: bpAuthorizationRequiredRoleV9_(sequence)
  };
}



function bpAuthorizationSafeRecordV9_(row) {
  if (!row) return null;
  return {
    authorizationId: String(firstValue_(row, ['AUTHORIZATION_ID'], '')).trim().toUpperCase(),
    productId: String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase(),
    assignmentId: String(firstValue_(row, ['ASSIGNMENT_ID'], '')).trim().toUpperCase(),
    bpId: String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase(),
    bpVersion: Number(firstValue_(row, ['BP_VERSION'], 0)),
    priceLevel: String(firstValue_(row, ['PRICE_LEVEL'], '')).trim().toUpperCase(),
    finalPrice: number_(firstValue_(row, ['FINAL_PRICE'], 0)),
    customerId: String(firstValue_(row, ['CUSTOMER_ID'], '')).trim(),
    sellerId: String(firstValue_(row, ['SELLER_ID'], '')).trim().toUpperCase(),
    quoteId: String(firstValue_(row, ['QUOTE_ID'], '')).trim(),
    saleId: String(firstValue_(row, ['SALE_ID'], '')).trim(),
    requestedBy: String(firstValue_(row, ['REQUESTED_BY'], '')).trim().toUpperCase(),
    requestedAt: firstValue_(row, ['REQUESTED_AT'], ''),
    requiredRole: String(firstValue_(row, ['REQUIRED_ROLE'], '')).trim().toUpperCase(),
    status: String(firstValue_(row, ['STATUS'], '')).trim().toUpperCase(),
    approvedBy: String(firstValue_(row, ['APPROVED_BY'], '')).trim().toUpperCase(),
    approvedAt: firstValue_(row, ['APPROVED_AT'], ''),
    rejectedBy: String(firstValue_(row, ['REJECTED_BY'], '')).trim().toUpperCase(),
    rejectedAt: firstValue_(row, ['REJECTED_AT'], ''),
    reason: String(firstValue_(row, ['REASON'], '')).trim(),
    expiresAt: firstValue_(row, ['EXPIRES_AT'], ''),
    usedAt: firstValue_(row, ['USED_AT'], ''),
    createdAt: firstValue_(row, ['CREATED_AT'], '')
  };
}



function bpAuthorizationExpireIfNeededV9_(row, actorUser) {
  if (!row) return null;
  const status = String(firstValue_(row, ['STATUS'], '')).trim().toUpperCase();
  if (![CYP_BP_AUTH_V9.STATUS.PENDING, CYP_BP_AUTH_V9.STATUS.APPROVED].includes(status)) return row;
  if (!bpAuthorizationIsExpiredV9_(row)) return row;

  const now = inventoryBpNowV2_();
  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
    row._row,
    { STATUS: CYP_BP_AUTH_V9.STATUS.EXPIRED }
  );

  const user = actorUser || { userId: 'SYSTEM', role: 'SYSTEM' };
  writeAuditLog_({
    userId: user.userId || 'SYSTEM',
    role: user.role || 'SYSTEM',
    action: 'EXPIRAR_AUTORIZACION_PRECIO_BP',
    entity: CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
    entityId: String(firstValue_(row, ['AUTHORIZATION_ID'], '')).trim().toUpperCase(),
    oldValue: status,
    newValue: CYP_BP_AUTH_V9.STATUS.EXPIRED,
    reason: 'Vencimiento de autorización',
    result: 'OK',
    detail: 'Autorización de precio marcada como EXPIRADA al superar EXPIRES_AT.'
  });

  return bpAuthorizationFindByIdV9_(firstValue_(row, ['AUTHORIZATION_ID'], ''));
}



function getCommercialPriceOptions_(input) {
  const data = input || {};
  const user = requirePermission_(data.userId, CYP_BP_AUTH_V9.VIEW_PERMISSION);
  requirePermission_(user.userId, CYP_BP_AUTH_V9.SELECT_PERMISSION);

  const productId = String(data.productId || '').trim().toUpperCase();
  const current = bpAuthorizationFindLevelV9_(productId, 'P1');
  const rows = bpAssignmentLevelsForIdV8_(current.assignmentId);

  const result = {
    productId: productId,
    levels: rows.map(function(row) {
      const sequence = Number(firstValue_(row, ['SEQUENCE'], 0));
      return {
        priceLevel: String(firstValue_(row, ['PRICE_LEVEL'], '')).trim().toUpperCase(),
        sequence: sequence,
        finalPrice: number_(firstValue_(row, ['FINAL_PRICE'], 0)),
        commercialContext: String(firstValue_(row, ['COMMERCIAL_CONTEXT'], '')).trim().toUpperCase(),
        directForSeller: sequence <= 5,
        authorizationRequired: sequence > 5,
        requiredRole: bpAuthorizationRequiredRoleV9_(sequence)
      };
    })
  };

  /* El vendedor no necesita conocer identificadores/versiones internas del BP. */
  if (String(user.role || '').trim().toUpperCase() !== 'VENDEDOR') {
    result.assignmentId = current.assignmentId;
    result.bpCode = String(firstValue_(current.assignment, ['BP_CODE'], '')).trim().toUpperCase();
    result.bpVersion = Number(firstValue_(current.assignment, ['BP_VERSION'], 0));
  }

  return result;
}



function validateBpPriceSelection_(input) {
  const data = input || {};
  const user = requirePermission_(data.userId, CYP_BP_AUTH_V9.SELECT_PERMISSION);
  const found = bpAuthorizationFindLevelV9_(data.productId, data.priceLevel);

  if (found.sequence <= 5) {
    return {
      success: true,
      authorized: true,
      direct: true,
      productId: String(data.productId || '').trim().toUpperCase(),
      assignmentId: found.assignmentId,
      priceLevel: found.priceLevel,
      finalPrice: found.finalPrice,
      authority: 'VENDEDOR'
    };
  }

  const authorizationId = String(data.authorizationId || '').trim().toUpperCase();
  if (!authorizationId) {
    throw new Error('El nivel ' + found.priceLevel + ' requiere una autorización vigente.');
  }

  let authRow = bpAuthorizationFindByIdV9_(authorizationId);
  if (!authRow) throw new Error('La autorización indicada no existe.');
  authRow = bpAuthorizationExpireIfNeededV9_(authRow, user);

  const auth = bpAuthorizationSafeRecordV9_(authRow);
  if (auth.status !== CYP_BP_AUTH_V9.STATUS.APPROVED) {
    throw new Error('La autorización no está APROBADA. Estado actual: ' + auth.status + '.');
  }
  if (auth.productId !== String(data.productId || '').trim().toUpperCase()) {
    throw new Error('La autorización no corresponde al producto indicado.');
  }
  if (auth.assignmentId !== found.assignmentId) {
    throw new Error('La autorización pertenece a una asignación BP distinta de la vigente.');
  }
  if (auth.priceLevel !== found.priceLevel) {
    throw new Error('La autorización no corresponde al nivel solicitado.');
  }
  if (Number(auth.finalPrice) !== Number(found.finalPrice)) {
    throw new Error('El precio autorizado no coincide con el nivel BP vigente.');
  }

  return {
    success: true,
    authorized: true,
    direct: false,
    authorizationId: auth.authorizationId,
    productId: auth.productId,
    assignmentId: auth.assignmentId,
    priceLevel: auth.priceLevel,
    finalPrice: auth.finalPrice,
    requiredRole: auth.requiredRole,
    approvedBy: auth.approvedBy,
    approvedAt: auth.approvedAt,
    expiresAt: auth.expiresAt
  };
}



function requestBpPriceAuthorization_(input) {
  const data = input || {};
  const user = requirePermission_(data.userId, CYP_BP_AUTH_V9.REQUEST_PERMISSION);
  requirePermission_(user.userId, CYP_BP_AUTH_V9.SELECT_PERMISSION);

  const found = bpAuthorizationFindLevelV9_(data.productId, data.priceLevel);
  if (found.sequence <= 5) {
    throw new Error(found.priceLevel + ' es de uso directo para VENDEDOR y no requiere autorización.');
  }

  const reason = String(data.reason || '').trim();
  if (!reason) throw new Error('REASON es obligatorio para solicitar una autorización de precio.');

  const now = inventoryBpNowV2_();
  const expiresAt = bpAuthorizationCanonicalDateV9_(data.expiresAt, 'EXPIRES_AT', true);
  const authorizationId = bpAuthorizationGenerateIdV9_();
  const requesterRole = String(user.role || '').trim().toUpperCase();
  const sellerId = requesterRole === 'VENDEDOR'
    ? String(user.userId || '').trim().toUpperCase()
    : String(data.sellerId || user.userId || '').trim().toUpperCase();

  const record = {
    AUTHORIZATION_ID: authorizationId,
    PRODUCT_ID: String(data.productId || '').trim().toUpperCase(),
    ASSIGNMENT_ID: found.assignmentId,
    BP_ID: String(firstValue_(found.assignment, ['BP_ID'], '')).trim().toUpperCase(),
    BP_VERSION: Number(firstValue_(found.assignment, ['BP_VERSION'], 0)),
    PRICE_LEVEL: found.priceLevel,
    FINAL_PRICE: found.finalPrice,
    CUSTOMER_ID: String(data.customerId || '').trim(),
    SELLER_ID: sellerId,
    QUOTE_ID: String(data.quoteId || '').trim(),
    SALE_ID: '',
    REQUESTED_BY: String(user.userId || '').trim().toUpperCase(),
    REQUESTED_AT: now,
    REQUIRED_ROLE: found.requiredRole,
    STATUS: CYP_BP_AUTH_V9.STATUS.PENDING,
    APPROVED_BY: '',
    APPROVED_AT: '',
    REJECTED_BY: '',
    REJECTED_AT: '',
    REASON: reason,
    EXPIRES_AT: expiresAt,
    USED_AT: '',
    CREATED_AT: now
  };

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  let created = false;

  try {
    const currentAgain = bpAuthorizationFindLevelV9_(record.PRODUCT_ID, record.PRICE_LEVEL);
    if (currentAgain.assignmentId !== found.assignmentId || Number(currentAgain.finalPrice) !== Number(found.finalPrice)) {
      throw new Error('La asignación o precio BP cambió durante la solicitud. Repita la operación.');
    }

    inventoryCatalogAppendV3_(CYP.SHEETS.BP_PRICE_AUTHORIZATIONS, record);
    created = true;

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'SOLICITAR_AUTORIZACION_PRECIO_BP',
      entity: CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
      entityId: authorizationId,
      oldValue: '',
      newValue: JSON.stringify(bpAuthorizationSafeRecordV9_(bpAuthorizationFindByIdV9_(authorizationId))),
      reason: reason,
      result: 'OK',
      detail: 'Solicitud creada para ' + found.priceLevel + ' con autoridad requerida ' + found.requiredRole + '.'
    });

    return {
      success: true,
      authorization: bpAuthorizationSafeRecordV9_(bpAuthorizationFindByIdV9_(authorizationId)),
      auditId: auditId
    };
  } catch (error) {
    if (created) {
      inventoryCatalogDeleteSyntheticRowsV3_(
        CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
        'AUTHORIZATION_ID',
        [authorizationId]
      );
    }
    throw error;
  } finally {
    lock.releaseLock();
  }
}



function decideBpPriceAuthorization_(input) {
  const data = input || {};
  const authorizationId = String(data.authorizationId || '').trim().toUpperCase();
  if (!authorizationId) throw new Error('AUTHORIZATION_ID es obligatorio.');

  let row = bpAuthorizationFindByIdV9_(authorizationId);
  if (!row) throw new Error('La autorización indicada no existe.');

  const sequence = bpAuthorizationLevelNumberV9_(firstValue_(row, ['PRICE_LEVEL'], ''));
  const permission = bpAuthorizationRequiredPermissionV9_(sequence);
  const user = requirePermission_(data.userId, permission);

  row = bpAuthorizationExpireIfNeededV9_(row, user);
  const currentStatus = String(firstValue_(row, ['STATUS'], '')).trim().toUpperCase();
  if (currentStatus !== CYP_BP_AUTH_V9.STATUS.PENDING) {
    throw new Error('Solo una autorización PENDIENTE puede decidirse. Estado actual: ' + currentStatus + '.');
  }

  const approve = data.approve === true;
  const decisionReason = String(data.decisionReason || '').trim();
  if (!approve && !decisionReason) throw new Error('DECISION_REASON es obligatorio al rechazar.');

  const now = inventoryBpNowV2_();
  const patch = approve
    ? {
        STATUS: CYP_BP_AUTH_V9.STATUS.APPROVED,
        APPROVED_BY: String(user.userId || '').trim().toUpperCase(),
        APPROVED_AT: now,
        REJECTED_BY: '',
        REJECTED_AT: ''
      }
    : {
        STATUS: CYP_BP_AUTH_V9.STATUS.REJECTED,
        REJECTED_BY: String(user.userId || '').trim().toUpperCase(),
        REJECTED_AT: now,
        APPROVED_BY: '',
        APPROVED_AT: ''
      };

  inventoryCatalogUpdateRowV3_(CYP.SHEETS.BP_PRICE_AUTHORIZATIONS, row._row, patch);
  const updated = bpAuthorizationFindByIdV9_(authorizationId);

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action: approve ? 'APROBAR_AUTORIZACION_PRECIO_BP' : 'RECHAZAR_AUTORIZACION_PRECIO_BP',
    entity: CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
    entityId: authorizationId,
    oldValue: JSON.stringify(bpAuthorizationSafeRecordV9_(row)),
    newValue: JSON.stringify(bpAuthorizationSafeRecordV9_(updated)),
    reason: decisionReason,
    result: 'OK',
    detail: approve ? 'Autorización de precio aprobada.' : 'Autorización de precio rechazada.'
  });

  return {
    success: true,
    authorization: bpAuthorizationSafeRecordV9_(updated),
    auditId: auditId
  };
}



function useBpPriceAuthorization_(input) {
  const data = input || {};
  const user = requirePermission_(data.userId, CYP_BP_AUTH_V9.SELECT_PERMISSION);
  const authorizationId = String(data.authorizationId || '').trim().toUpperCase();
  if (!authorizationId) throw new Error('AUTHORIZATION_ID es obligatorio.');

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    let row = bpAuthorizationFindByIdV9_(authorizationId);
    if (!row) throw new Error('La autorización indicada no existe.');
    row = bpAuthorizationExpireIfNeededV9_(row, user);

    const status = String(firstValue_(row, ['STATUS'], '')).trim().toUpperCase();
    if (status !== CYP_BP_AUTH_V9.STATUS.APPROVED) {
      throw new Error('Solo una autorización APROBADA puede utilizarse. Estado actual: ' + status + '.');
    }

    const productId = String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase();
    const priceLevel = String(firstValue_(row, ['PRICE_LEVEL'], '')).trim().toUpperCase();
    const valid = validateBpPriceSelection_({
      userId: user.userId,
      productId: productId,
      priceLevel: priceLevel,
      authorizationId: authorizationId
    });

    const now = inventoryBpNowV2_();
    inventoryCatalogUpdateRowV3_(
      CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
      row._row,
      {
        STATUS: CYP_BP_AUTH_V9.STATUS.USED,
        SALE_ID: String(data.saleId || '').trim(),
        USED_AT: now
      }
    );

    const updated = bpAuthorizationFindByIdV9_(authorizationId);
    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'UTILIZAR_AUTORIZACION_PRECIO_BP',
      entity: CYP.SHEETS.BP_PRICE_AUTHORIZATIONS,
      entityId: authorizationId,
      oldValue: JSON.stringify(bpAuthorizationSafeRecordV9_(row)),
      newValue: JSON.stringify(bpAuthorizationSafeRecordV9_(updated)),
      reason: String(data.reason || '').trim(),
      result: 'OK',
      detail: 'Autorización consumida una sola vez para ' + priceLevel + '.'
    });

    return {
      success: true,
      authorization: bpAuthorizationSafeRecordV9_(updated),
      validatedPrice: valid.finalPrice,
      auditId: auditId
    };
  } finally {
    lock.releaseLock();
  }
}



function bpStrictExceptionBlockedV10_() {
  throw new Error(CYP_BP_STRICT_V10.BLOCK_MESSAGE);
}



function validateBpCommercialAmount_(input) {
  const data = input || {};
  requirePermission_(data.userId, CYP_BP_AUTH_V9.SELECT_PERMISSION);

  const productId = String(data.productId || '').trim().toUpperCase();
  const priceLevel = String(data.priceLevel || '').trim().toUpperCase();
  const requestedPrice = Number(data.requestedPrice);

  if (!productId) throw new Error('PRODUCT_ID es obligatorio.');
  if (!priceLevel) throw new Error('PRICE_LEVEL es obligatorio.');
  if (!Number.isFinite(requestedPrice) || requestedPrice <= 0) {
    throw new Error('REQUESTED_PRICE debe ser mayor que cero.');
  }

  const found = bpAuthorizationFindLevelV9_(productId, priceLevel);
  if (Math.abs(Number(found.finalPrice) - requestedPrice) > 0.000001) {
    throw new Error(CYP_BP_STRICT_V10.BLOCK_MESSAGE);
  }

  return validateBpPriceSelection_({
    userId: data.userId,
    productId: productId,
    priceLevel: found.priceLevel,
    authorizationId: data.authorizationId || ''
  });
}



function requestBpPriceException_(input) {
  const data = input || {};
  /* Se valida identidad/permisos para evitar que un endpoint anónimo pueda usarse
     como canal alterno. Aun con permiso, la política de negocio bloquea siempre. */
  requirePermission_(data.userId, 'BP_EXCEPCIONES_SOLICITAR');
  return bpStrictExceptionBlockedV10_();
}



function decideBpPriceException_(input) {
  const data = input || {};
  requirePermission_(data.userId, 'BP_EXCEPCIONES_APROBAR');
  return bpStrictExceptionBlockedV10_();
}

/* Wrappers sin guion bajo para futuros consumidores del gateway/API. */


function requestBpPriceException(input) {
  return requestBpPriceException_(input || {});
}



function decideBpPriceException(input) {
  return decideBpPriceException_(input || {});
}



function inventoryMovementNowV11_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryMovementGenerateIdV11_() {
  return inventoryCatalogGenerateIdV3_('INV-MOV-');
}



function inventoryMovementRowsV11_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_MOVEMENTS);
}



function inventoryMovementFindByIdV11_(movementId) {
  const id = String(movementId || '').trim().toUpperCase();
  if (!id) throw new Error('MOVIMIENTO_ID es obligatorio.');
  return inventoryMovementRowsV11_().find(function(row) {
    return String(firstValue_(row, ['MOVIMIENTO_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function inventoryMovementFindByIdempotencyV11_(key) {
  const normalized = String(key || '').trim().toUpperCase();
  if (!normalized) return null;
  return inventoryMovementRowsV11_().find(function(row) {
    return String(firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')).trim().toUpperCase() === normalized;
  }) || null;
}



function inventoryMovementStrictPositiveV11_(value, fieldName) {
  const label = String(fieldName || 'CANTIDAD').trim();
  if (value === null || value === undefined || String(value).trim() === '') {
    throw new Error(label + ' es obligatorio.');
  }
  const cleaned = typeof value === 'number'
    ? value
    : Number(String(value).trim().replace(/,/g, ''));
  if (!Number.isFinite(cleaned)) throw new Error(label + ' debe ser numérico.');
  if (cleaned <= 0) throw new Error(label + ' debe ser mayor que cero.');
  return Math.round((cleaned + Number.EPSILON) * 1000000) / 1000000;
}



function inventoryMovementTypeV11_(type) {
  const normalized = normalizeHeader_(type);
  const definition = CYP_INVENTORY_MOVEMENTS_V11.TYPES[normalized];
  if (!definition || normalized === 'REVERSA') {
    throw new Error('TIPO_MOVIMIENTO inválido para registro directo: ' + normalized + '.');
  }
  return { type: normalized, definition: definition };
}



function inventoryMovementProductV11_(productId) {
  const row = inventoryProductFindByIdV4_(productId);
  if (!row) throw new Error('El producto indicado no existe.');
  if (normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== 'ACTIVO') {
    throw new Error('El producto indicado no está activo.');
  }
  if (!booleanValue_(firstValue_(row, ['INVENTARIABLE'], false))) {
    throw new Error('El producto indicado no es inventariable.');
  }
  return row;
}



function inventoryMovementWarehouseV11_(warehouseId, requiredFlag) {
  const row = inventoryCatalogFindByIdV3_(
    CYP.SHEETS.INVENTORY_WAREHOUSES,
    'ALMACEN_ID',
    warehouseId
  );
  if (!row) throw new Error('El almacén indicado no existe.');
  if (normalizeHeader_(firstValue_(row, ['ESTADO'], '')) !== 'ACTIVO') {
    throw new Error('El almacén indicado no está activo.');
  }
  if (requiredFlag && !booleanValue_(firstValue_(row, [requiredFlag], false))) {
    throw new Error('El almacén no permite la operación requerida: ' + requiredFlag + '.');
  }
  return row;
}



function inventoryMovementLotV11_(lotId, productId) {
  const id = String(lotId || '').trim().toUpperCase();
  if (!id) return null;
  const row = inventoryCatalogFindByIdV3_(CYP.SHEETS.INVENTORY_LOTS, 'LOTE_ID', id);
  if (!row) throw new Error('El lote indicado no existe.');
  const lotProductId = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  if (lotProductId !== String(productId || '').trim().toUpperCase()) {
    throw new Error('El lote indicado no pertenece al producto.');
  }
  const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
  if (status === 'BLOQUEADO' || status === 'VENCIDO') {
    throw new Error('El lote indicado no está disponible para movimientos.');
  }
  return row;
}



function inventoryMovementCurrentCostV11_(productId) {
  const currentRows = inventoryCostCurrentRowsForProductV5_(productId);
  if (!currentRows.length) return 0;
  return number_(firstValue_(currentRows[0], ['COSTO_UNITARIO'], 0));
}



function inventoryMovementBalanceV11_(productId, warehouseId) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  return Math.round((inventoryMovementRowsV11_().reduce(function(total, row) {
    const sameProduct = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === product;
    const sameWarehouse = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() === warehouse;
    const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
    if (!sameProduct || !sameWarehouse || !['APLICADO', 'REVERSADO'].includes(status)) return total;
    const quantity = number_(firstValue_(row, ['CANTIDAD'], 0));
    const sign = number_(firstValue_(row, ['SIGNO'], 0));
    return total + (quantity * sign);
  }, 0) + Number.EPSILON) * 1000000) / 1000000;
}



function inventoryMovementPublicV11_(row, includeCost) {
  const out = {
    movementId: String(firstValue_(row, ['MOVIMIENTO_ID'], '')).trim(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim(),
    warehouseId: String(firstValue_(row, ['ALMACEN_ID'], '')).trim(),
    lotId: String(firstValue_(row, ['LOTE_ID'], '')).trim(),
    movementType: normalizeHeader_(firstValue_(row, ['TIPO_MOVIMIENTO'], '')),
    quantity: number_(firstValue_(row, ['CANTIDAD'], 0)),
    sign: number_(firstValue_(row, ['SIGNO'], 0)),
    previousStock: number_(firstValue_(row, ['STOCK_ANTERIOR'], 0)),
    posteriorStock: number_(firstValue_(row, ['STOCK_POSTERIOR'], 0)),
    originType: String(firstValue_(row, ['ORIGEN_TIPO'], '')).trim(),
    originId: String(firstValue_(row, ['ORIGEN_ID'], '')).trim(),
    reference: String(firstValue_(row, ['REFERENCIA'], '')).trim(),
    originalMovementId: String(firstValue_(row, ['MOVIMIENTO_ORIGEN_ID'], '')).trim(),
    idempotencyKey: String(firstValue_(row, ['CLAVE_IDEMPOTENCIA'], '')).trim(),
    status: normalizeHeader_(firstValue_(row, ['ESTADO'], '')),
    reason: String(firstValue_(row, ['MOTIVO'], '')).trim(),
    observation: String(firstValue_(row, ['OBSERVACION'], '')).trim(),
    commercialDate: firstValue_(row, ['FECHA_COMERCIAL'], ''),
    registeredAt: firstValue_(row, ['FECHA_HORA_REGISTRO'], ''),
    registeredBy: String(firstValue_(row, ['REGISTRADO_POR'], '')).trim()
  };
  if (includeCost === true) {
    out.unitCostSnapshot = number_(firstValue_(row, ['COSTO_UNITARIO_SNAPSHOT'], 0));
    out.totalCostSnapshot = number_(firstValue_(row, ['COSTO_TOTAL_SNAPSHOT'], 0));
  }
  return out;
}



function inventoryMovementSameIdempotentRequestV11_(row, input, normalizedType, quantity) {
  return (
    String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === String(input.productId || '').trim().toUpperCase() &&
    String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() === String(input.warehouseId || '').trim().toUpperCase() &&
    normalizeHeader_(firstValue_(row, ['TIPO_MOVIMIENTO'], '')) === normalizedType &&
    Math.abs(number_(firstValue_(row, ['CANTIDAD'], 0)) - quantity) < 0.000001 &&
    String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase() === String(input.lotId || '').trim().toUpperCase() &&
    String(firstValue_(row, ['ORIGEN_ID'], '')).trim().toUpperCase() === String(input.originId || '').trim().toUpperCase()
  );
}



function registerInventoryMovement_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información del movimiento.');
  }

  const movementType = inventoryMovementTypeV11_(input.movementType || input.type);
  const user = authorizeAction_(input.userId, movementType.definition.permission);
  const quantity = inventoryMovementStrictPositiveV11_(input.quantity, 'CANTIDAD');
  const idempotencyKey = String(input.idempotencyKey || '').trim().toUpperCase();
  if (!idempotencyKey) throw new Error('CLAVE_IDEMPOTENCIA es obligatoria.');

  const existing = inventoryMovementFindByIdempotencyV11_(idempotencyKey);
  if (existing) {
    if (!inventoryMovementSameIdempotentRequestV11_(existing, input, movementType.type, quantity)) {
      throw new Error('CLAVE_IDEMPOTENCIA ya utilizada por una operación diferente.');
    }
    return {
      success: true,
      idempotent: true,
      movementId: String(firstValue_(existing, ['MOVIMIENTO_ID'], '')).trim(),
      auditId: '',
      movement: inventoryMovementPublicV11_(existing, hasPermission_(user.userId, CYP_INVENTORY_MOVEMENTS_V11.COST_VIEW_PERMISSION))
    };
  }

  const product = inventoryMovementProductV11_(input.productId);
  const productId = String(firstValue_(product, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const warehouse = inventoryMovementWarehouseV11_(input.warehouseId, movementType.definition.warehouseFlag || '');
  const warehouseId = String(firstValue_(warehouse, ['ALMACEN_ID'], '')).trim().toUpperCase();
  const lotContextV14 = input.returnWriteoffControlled === true
    ? inventoryReturnWriteoffValidateLotV22_(product, input.lotId, movementType.type, movementType.definition.sign, quantity)
    : inventoryLotValidateForMovementV14_(product, input.lotId, movementType.type, movementType.definition.sign, quantity);

  let unitCost = input.unitCostSnapshot !== undefined && String(input.unitCostSnapshot).trim() !== ''
    ? number_(input.unitCostSnapshot)
    : inventoryMovementCurrentCostV11_(productId);
  if (!Number.isFinite(unitCost) || unitCost < 0) throw new Error('COSTO_UNITARIO_SNAPSHOT inválido.');
  unitCost = Math.round((unitCost + Number.EPSILON) * 10000) / 10000;

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    const duplicateInsideLock = inventoryMovementFindByIdempotencyV11_(idempotencyKey);
    if (duplicateInsideLock) {
      if (!inventoryMovementSameIdempotentRequestV11_(duplicateInsideLock, input, movementType.type, quantity)) {
        throw new Error('CLAVE_IDEMPOTENCIA ya utilizada por una operación diferente.');
      }
      return {
        success: true,
        idempotent: true,
        movementId: String(firstValue_(duplicateInsideLock, ['MOVIMIENTO_ID'], '')).trim(),
        auditId: '',
        movement: inventoryMovementPublicV11_(duplicateInsideLock, hasPermission_(user.userId, CYP_INVENTORY_MOVEMENTS_V11.COST_VIEW_PERMISSION))
      };
    }

    if (movementType.type === 'INVENTARIO_INICIAL') {
      if (input.initialInventoryControlled !== true) {
        throw new Error('INVENTARIO_INICIAL solo puede registrarse mediante el flujo controlado de Inventario Inicial.');
      }
      const priorPhysicalHistory = inventoryMovementRowsV11_().filter(function(row) {
        const sameProduct = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === productId;
        const sameWarehouse = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() === warehouseId;
        const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
        return sameProduct && sameWarehouse && ['APLICADO', 'REVERSADO'].includes(status);
      });
      if (priorPhysicalHistory.length) {
        throw new Error('El producto ya tiene historial físico en este almacén. INVENTARIO_INICIAL solo puede aplicarse antes del primer movimiento.');
      }
    }

    const previousStock = inventoryMovementBalanceV11_(productId, warehouseId);
    const posteriorStock = Math.round((previousStock + (quantity * movementType.definition.sign) + Number.EPSILON) * 1000000) / 1000000;
    if (posteriorStock < -0.000001) {
      throw new Error('Stock insuficiente. El movimiento produciría stock negativo.');
    }

    // FASE 12: una salida física tampoco puede dejar disponibilidad negativa
    // frente a reservas ya materializadas. Se valida antes de escribir el movimiento.
    const stockProjectionBefore = inventoryStockFindPairV12_(productId, warehouseId);
    const reservedBefore = stockProjectionBefore
      ? number_(firstValue_(stockProjectionBefore, ['STOCK_RESERVADO'], 0))
      : 0;
    if (posteriorStock + 0.000001 < reservedBefore) {
      throw new Error('Stock insuficiente. El movimiento dejaría STOCK_DISPONIBLE negativo frente a reservas existentes.');
    }

    const movementId = inventoryMovementGenerateIdV11_();
    const now = inventoryMovementNowV11_();
    const record = {
      MOVIMIENTO_ID: movementId,
      PRODUCTO_ID: productId,
      ALMACEN_ID: warehouseId,
      LOTE_ID: String(input.lotId || '').trim().toUpperCase(),
      TIPO_MOVIMIENTO: movementType.type,
      CANTIDAD: quantity,
      SIGNO: movementType.definition.sign,
      STOCK_ANTERIOR: previousStock,
      STOCK_POSTERIOR: posteriorStock,
      COSTO_UNITARIO_SNAPSHOT: unitCost,
      COSTO_TOTAL_SNAPSHOT: Math.round((quantity * unitCost + Number.EPSILON) * 10000) / 10000,
      ORIGEN_TIPO: String(input.originType || '').trim().toUpperCase(),
      ORIGEN_ID: String(input.originId || '').trim(),
      REFERENCIA: String(input.reference || '').trim(),
      MOVIMIENTO_ORIGEN_ID: '',
      CLAVE_IDEMPOTENCIA: idempotencyKey,
      ESTADO: 'APLICADO',
      MOTIVO: String(input.reason || '').trim(),
      OBSERVACION: String(input.observation || '').trim(),
      FECHA_COMERCIAL: String(input.commercialDate || now.substring(0, 10)).trim(),
      FECHA_HORA_REGISTRO: now,
      REGISTRADO_POR: user.userId
    };

    inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_MOVEMENTS, record);

    // FASE 14: si el producto controla lotes, CANTIDAD_ACTUAL se deriva del Kardex del lote.
    if (lotContextV14 && lotContextV14.lotId) {
      inventoryLotSyncFromMovementsV14_(lotContextV14.lotId, movementId);
    }

    // FASE 12: INVENTARIO_EXISTENCIAS es una proyección materializada del Kardex.
    inventoryStockSyncPairV12_(productId, warehouseId, movementId);

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'INVENTARIO_MOVIMIENTO_APLICAR',
      entity: CYP.SHEETS.INVENTORY_MOVEMENTS,
      entityId: movementId,
      oldValue: '',
      newValue: JSON.stringify(record),
      reason: record.MOTIVO,
      result: 'OK',
      detail: 'Movimiento ' + movementType.type + ' aplicado sin edición directa de existencias.'
    });

    const stored = inventoryMovementFindByIdV11_(movementId);
    return {
      success: true,
      idempotent: false,
      movementId: movementId,
      auditId: auditId,
      movement: inventoryMovementPublicV11_(stored, hasPermission_(user.userId, CYP_INVENTORY_MOVEMENTS_V11.COST_VIEW_PERMISSION))
    };
  } finally {
    lock.releaseLock();
  }
}



function reverseInventoryMovement_(input) {
  if (!input || typeof input !== 'object') {
    throw new Error('Debe suministrarse la información de la reversa.');
  }
  const user = authorizeAction_(input.userId, 'INVENTARIO_AJUSTES_REGISTRAR');
  const original = inventoryMovementFindByIdV11_(input.movementId);
  if (!original) throw new Error('El movimiento original no existe.');
  if (normalizeHeader_(firstValue_(original, ['TIPO_MOVIMIENTO'], '')) === 'REVERSA') {
    throw new Error('No se puede reversar una reversa.');
  }
  if (normalizeHeader_(firstValue_(original, ['ESTADO'], '')) !== 'APLICADO') {
    throw new Error('El movimiento original ya no está disponible para reversa.');
  }
  const reason = String(input.reason || '').trim();
  if (!reason) throw new Error('MOTIVO es obligatorio para reversar un movimiento.');
  const idempotencyKey = String(input.idempotencyKey || '').trim().toUpperCase();
  if (!idempotencyKey) throw new Error('CLAVE_IDEMPOTENCIA es obligatoria.');

  const existingReverse = inventoryMovementRowsV11_().find(function(row) {
    return (
      normalizeHeader_(firstValue_(row, ['TIPO_MOVIMIENTO'], '')) === 'REVERSA' &&
      String(firstValue_(row, ['MOVIMIENTO_ORIGEN_ID'], '')).trim().toUpperCase() === String(input.movementId || '').trim().toUpperCase()
    );
  });
  if (existingReverse) throw new Error('El movimiento indicado ya fue reversado.');

  const productId = String(firstValue_(original, ['PRODUCTO_ID'], '')).trim().toUpperCase();
  const warehouseId = String(firstValue_(original, ['ALMACEN_ID'], '')).trim().toUpperCase();
  const quantity = number_(firstValue_(original, ['CANTIDAD'], 0));
  const originalSign = number_(firstValue_(original, ['SIGNO'], 0));
  const reverseSign = originalSign * -1;
  const unitCost = number_(firstValue_(original, ['COSTO_UNITARIO_SNAPSHOT'], 0));

  const lock = LockService.getScriptLock();
  lock.waitLock(30000);

  try {
    const currentOriginal = inventoryMovementFindByIdV11_(input.movementId);
    if (!currentOriginal || normalizeHeader_(firstValue_(currentOriginal, ['ESTADO'], '')) !== 'APLICADO') {
      throw new Error('El movimiento original ya no está disponible para reversa.');
    }
    if (inventoryMovementFindByIdempotencyV11_(idempotencyKey)) {
      throw new Error('CLAVE_IDEMPOTENCIA ya utilizada.');
    }

    const previousStock = inventoryMovementBalanceV11_(productId, warehouseId);
    const posteriorStock = Math.round((previousStock + (quantity * reverseSign) + Number.EPSILON) * 1000000) / 1000000;
    if (posteriorStock < -0.000001) {
      throw new Error('La reversa produciría stock negativo y fue bloqueada.');
    }

    const stockProjectionBefore = inventoryStockFindPairV12_(productId, warehouseId);
    const reservedBefore = stockProjectionBefore
      ? number_(firstValue_(stockProjectionBefore, ['STOCK_RESERVADO'], 0))
      : 0;
    if (posteriorStock + 0.000001 < reservedBefore) {
      throw new Error('La reversa dejaría STOCK_DISPONIBLE negativo frente a reservas existentes.');
    }

    // FASE 14: la reversa conserva el mismo lote y no puede producir cantidad negativa en él.
    const originalLotIdV14 = String(firstValue_(original, ['LOTE_ID'], '')).trim().toUpperCase();
    if (originalLotIdV14) {
      inventoryLotValidateReverseV14_(originalLotIdV14, productId, quantity, reverseSign);
    }

    const movementId = inventoryMovementGenerateIdV11_();
    const now = inventoryMovementNowV11_();
    const record = {
      MOVIMIENTO_ID: movementId,
      PRODUCTO_ID: productId,
      ALMACEN_ID: warehouseId,
      LOTE_ID: String(firstValue_(original, ['LOTE_ID'], '')).trim().toUpperCase(),
      TIPO_MOVIMIENTO: 'REVERSA',
      CANTIDAD: quantity,
      SIGNO: reverseSign,
      STOCK_ANTERIOR: previousStock,
      STOCK_POSTERIOR: posteriorStock,
      COSTO_UNITARIO_SNAPSHOT: unitCost,
      COSTO_TOTAL_SNAPSHOT: Math.round((quantity * unitCost + Number.EPSILON) * 10000) / 10000,
      ORIGEN_TIPO: 'REVERSA_MOVIMIENTO',
      ORIGEN_ID: String(input.movementId || '').trim().toUpperCase(),
      REFERENCIA: String(input.reference || '').trim(),
      MOVIMIENTO_ORIGEN_ID: String(input.movementId || '').trim().toUpperCase(),
      CLAVE_IDEMPOTENCIA: idempotencyKey,
      ESTADO: 'APLICADO',
      MOTIVO: reason,
      OBSERVACION: String(input.observation || '').trim(),
      FECHA_COMERCIAL: String(input.commercialDate || now.substring(0, 10)).trim(),
      FECHA_HORA_REGISTRO: now,
      REGISTRADO_POR: user.userId
    };

    inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_MOVEMENTS, record);
    inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_MOVEMENTS, currentOriginal._row, { ESTADO: 'REVERSADO' });

    if (originalLotIdV14) {
      inventoryLotSyncFromMovementsV14_(originalLotIdV14, movementId);
    }

    // FASE 12: toda reversa vuelve a sincronizar la proyección materializada.
    inventoryStockSyncPairV12_(productId, warehouseId, movementId);

    const auditId = writeAuditLog_({
      userId: user.userId,
      role: user.role,
      action: 'INVENTARIO_MOVIMIENTO_REVERSAR',
      entity: CYP.SHEETS.INVENTORY_MOVEMENTS,
      entityId: String(input.movementId || '').trim().toUpperCase(),
      oldValue: JSON.stringify(inventoryMovementPublicV11_(original, true)),
      newValue: JSON.stringify(record),
      reason: reason,
      result: 'OK',
      detail: 'Movimiento original conservado y compensado mediante REVERSA.'
    });

    return {
      success: true,
      movementId: movementId,
      originalMovementId: String(input.movementId || '').trim().toUpperCase(),
      auditId: auditId,
      movement: inventoryMovementPublicV11_(inventoryMovementFindByIdV11_(movementId), hasPermission_(user.userId, CYP_INVENTORY_MOVEMENTS_V11.COST_VIEW_PERMISSION))
    };
  } finally {
    lock.releaseLock();
  }
}



function getInventoryMovement_(input) {
  const data = input || {};
  const user = authorizeAction_(data.userId, CYP_INVENTORY_MOVEMENTS_V11.VIEW_PERMISSION);
  const row = inventoryMovementFindByIdV11_(data.movementId);
  if (!row) throw new Error('El movimiento indicado no existe.');
  return inventoryMovementPublicV11_(row, hasPermission_(user.userId, CYP_INVENTORY_MOVEMENTS_V11.COST_VIEW_PERMISSION));
}



function getInventoryMovementBalance_(input) {
  const data = input || {};
  authorizeAction_(data.userId, 'INVENTARIO_VER');
  inventoryMovementProductV11_(data.productId);
  inventoryMovementWarehouseV11_(data.warehouseId, '');
  return {
    productId: String(data.productId || '').trim().toUpperCase(),
    warehouseId: String(data.warehouseId || '').trim().toUpperCase(),
    physicalBalanceFromMovements: inventoryMovementBalanceV11_(data.productId, data.warehouseId)
  };
}

/* Wrappers públicos sin guion bajo. */


function registerInventoryMovement(input) {
  const data = input || {};
  const type = normalizeHeader_(data.movementType || data.type || '');
  if (type === 'INVENTARIO_INICIAL') {
    throw new Error('INVENTARIO_INICIAL solo puede registrarse mediante registerInitialInventory().');
  }
  if (type === 'ENTRADA_RECEPCION') {
    throw new Error('ENTRADA_RECEPCION solo puede generarse mediante registerInventoryReceipt().');
  }
  if (type === 'TRANSFERENCIA_SALIDA' || type === 'TRANSFERENCIA_ENTRADA') {
    throw new Error(type + ' solo puede generarse mediante el flujo controlado de Transferencias.');
  }
  if (type === 'AJUSTE_POSITIVO' || type === 'AJUSTE_NEGATIVO') {
    throw new Error(type + ' solo puede registrarse mediante registerInventoryAdjustment().');
  }
  if (type === 'DEVOLUCION_CLIENTE' || type === 'DEVOLUCION_PROVEEDOR' || type === 'BAJA') {
    throw new Error(type + ' solo puede registrarse mediante registerInventoryReturnOrWriteoff().');
  }
  return registerInventoryMovement_(data);
}



function reverseInventoryMovement(input) {
  return reverseInventoryMovement_(input || {});
}



function getInventoryMovement(input) {
  return getInventoryMovement_(input || {});
}



function getInventoryMovementBalance(input) {
  return getInventoryMovementBalance_(input || {});
}



function inventoryStockNowV12_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryStockRoundV12_(value) {
  return Math.round((number_(value) + Number.EPSILON) * 1000000) / 1000000;
}



function inventoryStockGenerateIdV12_() {
  return inventoryCatalogGenerateIdV3_('EXS-');
}



function inventoryStockRowsV12_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_STOCK);
}



function inventoryStockPairKeyV12_(productId, warehouseId) {
  return String(productId || '').trim().toUpperCase() + '|' + String(warehouseId || '').trim().toUpperCase();
}



function inventoryStockFindPairV12_(productId, warehouseId) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  return inventoryStockRowsV12_().find(function(row) {
    return String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() === product &&
      String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() === warehouse;
  }) || null;
}



function inventoryStockFindPairsV12_(productId, warehouseId) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  return inventoryStockRowsV12_().filter(function(row) {
    if (product && String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() !== product) return false;
    if (warehouse && String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() !== warehouse) return false;
    return true;
  });
}



function inventoryStockLastMovementIdV12_(productId, warehouseId) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  let last = null;
  inventoryMovementRowsV11_().forEach(function(row) {
    if (String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase() !== product) return;
    if (String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase() !== warehouse) return;
    const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
    if (!['APLICADO', 'REVERSADO'].includes(status)) return;
    if (!last || number_(firstValue_(row, ['_row'], row._row || 0)) > number_(last._row || 0)) last = row;
  });
  return last ? String(firstValue_(last, ['MOVIMIENTO_ID'], '')).trim() : '';
}



function inventoryStockPublicV12_(row) {
  return {
    stockId: String(firstValue_(row, ['EXISTENCIA_ID'], '')).trim(),
    productId: String(firstValue_(row, ['PRODUCTO_ID'], '')).trim(),
    warehouseId: String(firstValue_(row, ['ALMACEN_ID'], '')).trim(),
    physicalStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_FISICO'], 0)),
    reservedStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_RESERVADO'], 0)),
    availableStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_DISPONIBLE'], 0)),
    inTransitStock: inventoryStockRoundV12_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0)),
    lastMovementId: String(firstValue_(row, ['ULTIMO_MOVIMIENTO_ID'], '')).trim(),
    updatedAt: firstValue_(row, ['ACTUALIZADO_EN'], '')
  };
}



function inventoryStockValidateBucketsV12_(physical, reserved, inTransit) {
  const p = inventoryStockRoundV12_(physical);
  const r = inventoryStockRoundV12_(reserved);
  const t = inventoryStockRoundV12_(inTransit);
  if (p < -CYP_INVENTORY_STOCK_V12.EPSILON) throw new Error('STOCK_FISICO no puede ser negativo.');
  if (r < -CYP_INVENTORY_STOCK_V12.EPSILON) throw new Error('STOCK_RESERVADO no puede ser negativo.');
  if (t < -CYP_INVENTORY_STOCK_V12.EPSILON) throw new Error('STOCK_EN_TRANSITO no puede ser negativo.');
  if (r - p > CYP_INVENTORY_STOCK_V12.EPSILON) {
    throw new Error('STOCK_RESERVADO no puede superar STOCK_FISICO.');
  }
  return {
    physical: p,
    reserved: r,
    available: inventoryStockRoundV12_(p - r),
    inTransit: t
  };
}



function inventoryStockSyncPairV12_(productId, warehouseId, lastMovementId) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  if (!product || !warehouse) throw new Error('PRODUCTO_ID y ALMACEN_ID son obligatorios para sincronizar existencia.');

  const matchingRows = inventoryStockFindPairsV12_(product, warehouse);
  if (matchingRows.length > 1) {
    throw new Error('Inconsistencia: existe más de una fila de EXISTENCIA para el mismo PRODUCTO_ID + ALMACEN_ID.');
  }
  const current = matchingRows.length ? matchingRows[0] : null;
  const physical = inventoryMovementBalanceV11_(product, warehouse);
  const reserved = current ? number_(firstValue_(current, ['STOCK_RESERVADO'], 0)) : 0;
  const inTransit = current ? number_(firstValue_(current, ['STOCK_EN_TRANSITO'], 0)) : 0;
  const buckets = inventoryStockValidateBucketsV12_(physical, reserved, inTransit);
  const now = inventoryStockNowV12_();
  const lastId = String(lastMovementId || inventoryStockLastMovementIdV12_(product, warehouse) || '').trim().toUpperCase();

  const data = {
    PRODUCTO_ID: product,
    ALMACEN_ID: warehouse,
    STOCK_FISICO: buckets.physical,
    STOCK_RESERVADO: buckets.reserved,
    STOCK_DISPONIBLE: buckets.available,
    STOCK_EN_TRANSITO: buckets.inTransit,
    ULTIMO_MOVIMIENTO_ID: lastId,
    ACTUALIZADO_EN: now
  };

  if (current) {
    inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_STOCK, current._row, data);
    return inventoryStockFindPairV12_(product, warehouse);
  }

  data.EXISTENCIA_ID = inventoryStockGenerateIdV12_();
  inventoryCatalogAppendV3_(CYP.SHEETS.INVENTORY_STOCK, data);
  return inventoryStockFindPairV12_(product, warehouse);
}

/* Helper interno para futuros motores de reservas/transferencias.
   No existe wrapper público: no permite tocar STOCK_FISICO. */


function inventoryStockSetOperationalBucketsV12_(productId, warehouseId, reserved, inTransit) {
  const product = String(productId || '').trim().toUpperCase();
  const warehouse = String(warehouseId || '').trim().toUpperCase();
  const current = inventoryStockFindPairV12_(product, warehouse) || inventoryStockSyncPairV12_(product, warehouse, '');
  const physical = number_(firstValue_(current, ['STOCK_FISICO'], 0));
  const buckets = inventoryStockValidateBucketsV12_(physical, reserved, inTransit);
  inventoryCatalogUpdateRowV3_(CYP.SHEETS.INVENTORY_STOCK, current._row, {
    STOCK_RESERVADO: buckets.reserved,
    STOCK_DISPONIBLE: buckets.available,
    STOCK_EN_TRANSITO: buckets.inTransit,
    ACTUALIZADO_EN: inventoryStockNowV12_()
  });
  return inventoryStockFindPairV12_(product, warehouse);
}



function inventoryStockMovementPairsV12_(filters) {
  const data = filters || {};
  const productFilter = String(data.productId || '').trim().toUpperCase();
  const warehouseFilter = String(data.warehouseId || '').trim().toUpperCase();
  const pairs = {};

  inventoryMovementRowsV11_().forEach(function(row) {
    const product = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase();
    const warehouse = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase();
    const status = normalizeHeader_(firstValue_(row, ['ESTADO'], ''));
    if (!product || !warehouse || !['APLICADO', 'REVERSADO'].includes(status)) return;
    if (productFilter && product !== productFilter) return;
    if (warehouseFilter && warehouse !== warehouseFilter) return;
    pairs[inventoryStockPairKeyV12_(product, warehouse)] = { productId: product, warehouseId: warehouse };
  });

  inventoryStockRowsV12_().forEach(function(row) {
    const product = String(firstValue_(row, ['PRODUCTO_ID'], '')).trim().toUpperCase();
    const warehouse = String(firstValue_(row, ['ALMACEN_ID'], '')).trim().toUpperCase();
    if (!product || !warehouse) return;
    if (productFilter && product !== productFilter) return;
    if (warehouseFilter && warehouse !== warehouseFilter) return;
    pairs[inventoryStockPairKeyV12_(product, warehouse)] = { productId: product, warehouseId: warehouse };
  });

  return Object.keys(pairs).sort().map(function(key) { return pairs[key]; });
}



function getInventoryStock_(input) {
  const data = input || {};
  authorizeAction_(data.userId, CYP_INVENTORY_STOCK_V12.VIEW_PERMISSION);
  inventoryMovementProductV11_(data.productId);
  inventoryMovementWarehouseV11_(data.warehouseId, '');
  const row = inventoryStockFindPairV12_(data.productId, data.warehouseId);
  if (!row) {
    return {
      stockId: '',
      productId: String(data.productId || '').trim().toUpperCase(),
      warehouseId: String(data.warehouseId || '').trim().toUpperCase(),
      physicalStock: 0,
      reservedStock: 0,
      availableStock: 0,
      inTransitStock: 0,
      lastMovementId: '',
      updatedAt: ''
    };
  }
  return inventoryStockPublicV12_(row);
}



function getInventoryProductStock_(input) {
  const data = input || {};
  authorizeAction_(data.userId, CYP_INVENTORY_STOCK_V12.VIEW_PERMISSION);
  inventoryMovementProductV11_(data.productId);
  const productId = String(data.productId || '').trim().toUpperCase();
  const rows = inventoryStockFindPairsV12_(productId, '');
  const totals = rows.reduce(function(acc, row) {
    acc.physicalStock += number_(firstValue_(row, ['STOCK_FISICO'], 0));
    acc.reservedStock += number_(firstValue_(row, ['STOCK_RESERVADO'], 0));
    acc.availableStock += number_(firstValue_(row, ['STOCK_DISPONIBLE'], 0));
    acc.inTransitStock += number_(firstValue_(row, ['STOCK_EN_TRANSITO'], 0));
    return acc;
  }, { physicalStock: 0, reservedStock: 0, availableStock: 0, inTransitStock: 0 });

  Object.keys(totals).forEach(function(key) { totals[key] = inventoryStockRoundV12_(totals[key]); });
  return {
    productId: productId,
    warehouseCount: rows.length,
    physicalStock: totals.physicalStock,
    reservedStock: totals.reservedStock,
    availableStock: totals.availableStock,
    inTransitStock: totals.inTransitStock,
    warehouses: rows.map(inventoryStockPublicV12_)
  };
}

/* Wrappers públicos sin guion bajo. */


function getInventoryStock(input) {
  return getInventoryStock_(input || {});
}



function getInventoryProductStock(input) {
  return getInventoryProductStock_(input || {});
}



function inventoryLotNowV14_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd HH:mm:ss');
}



function inventoryLotTodayV14_() {
  return Utilities.formatDate(new Date(), CYP.TZ, 'yyyy-MM-dd');
}



function inventoryLotRowsV14_() {
  return readSheetObjects_(CYP.SHEETS.INVENTORY_LOTS);
}



function inventoryLotFindByIdV14_(lotId) {
  const id = String(lotId || '').trim().toUpperCase();
  if (!id) throw new Error('LOTE_ID es obligatorio.');
  return inventoryLotRowsV14_().find(function(row) {
    return String(firstValue_(row, ['LOTE_ID'], '')).trim().toUpperCase() === id;
  }) || null;
}



function inventoryLotGenerateIdV14_() {
  return inventoryCatalogGenerateIdV3_('LOT-');
}



function inventoryLotNormalizeDateV14_(value, label, allowEmpty) {
  const text = String(value || '').trim();
  if (!text && allowEmpty === true) return '';
  if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) {
    throw new Error((label || 'FECHA') + ' debe tener formato yyyy-MM-dd.');
  }
  const parts = text.split('-').map(Number);
  const d = new Date(parts[0], parts[1] - 1, parts[2]);
  if (d.getFullYear() !== parts[0] || d.getMonth() !== parts[1] - 1 || d.getDate() !== parts[2]) {
    throw new Error((label || 'FECHA') + ' no es válida.');
  }
  return text;
}



function inventoryLotRequireProductV14_(productId) {
  const row = inventoryMovementProductV11_(productId);
  if (!booleanValue_(firstValue_(row, ['CONTROL_LOTE'], false))) {
    throw new Error('El producto indicado no tiene CONTROL_LOTE activo.');
  }
  return row;
}

