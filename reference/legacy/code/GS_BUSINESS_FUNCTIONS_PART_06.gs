/* Reference only: extracted named functions from CYP Legacy GS. Not deployable as-is. No authorization to connect to production. */

function bpCycleMetricsForProductV28_(productId, range) {
  const today = bpCycleTodayV28_();
  const effectiveEndDate = bpCycleMinDateV28_(range.endDate, today);

  if (effectiveEndDate < range.startDate) {
    throw new Error('El ciclo todavía no ha iniciado.');
  }

  const movements = bpCycleProductMovementsV28_(productId);
  const tracking = bpCycleTrackingRowsV28_(
    productId,
    range.startDate,
    effectiveEndDate
  );

  const commercial = bpCycleCommercialMetricsV28_(tracking);
  const initialStock = bpCyclePhysicalBalanceBeforeV28_(
    movements,
    range.startDate
  );
  const finalStock = bpCyclePhysicalBalanceThroughV28_(
    movements,
    effectiveEndDate
  );
  const purchasedUnits = bpCyclePurchasedUnitsV28_(
    movements,
    range.startDate,
    effectiveEndDate
  );

  const availableUnits = Math.max(
    0,
    Math.round(
      (
        finalStock +
        commercial.unitsSold +
        Number.EPSILON
      ) * 1000000
    ) / 1000000
  );

  const averageInventory = (initialStock + finalStock) / 2;

  const rotationRate =
    averageInventory > 0
      ? Math.round(
          (
            commercial.unitsSold /
            averageInventory +
            Number.EPSILON
          ) * 1000000
        ) / 1000000
      : 0;

  const conversionRate =
    availableUnits > 0
      ? Math.round(
          (
            commercial.unitsSold /
            availableUnits +
            Number.EPSILON
          ) * 1000000
        ) / 1000000
      : 0;

  const predominantBp = bpCyclePredominantBpV28_(
    tracking,
    productId,
    effectiveEndDate
  );

  return {
    effectiveEndDate: effectiveEndDate,
    status:
      range.endDate > today
        ? CYP_BP_CYCLES_V28.STATUS.PARTIAL
        : CYP_BP_CYCLES_V28.STATUS.CLOSED,
    bp: predominantBp,
    initialStock: initialStock,
    purchasedUnits: purchasedUnits,
    availableUnits: availableUnits,
    unitsSold: commercial.unitsSold,
    finalStock: finalStock,
    averageCost: bpCycleAverageCostV28_(tracking, predominantBp),
    revenue: commercial.revenue,
    profit: commercial.profit,
    averagePrice: commercial.averagePrice,
    averagePLevel: commercial.averagePLevel,
    rotationRate: rotationRate,
    conversionRate: conversionRate,
    inventoryDays: bpCycleInventoryDaysV28_(
      movements,
      range.startDate,
      effectiveEndDate
    )
  };
}



function bpCycleUpsertProductV28_(input) {
  const data = input || {};
  const range = data.range;
  const productId = String(data.productId || '').trim().toUpperCase();

  if (!productId) throw new Error('PRODUCT_ID es obligatorio.');

  const product = inventoryProductFindByIdV4_(productId);

  if (!product) throw new Error('Producto inexistente: ' + productId + '.');

  const metrics = bpCycleMetricsForProductV28_(productId, range);

  const cycleId = bpCycleIdV28_(
    range.cycleType,
    productId,
    range.startDate,
    range.endDate
  );

  const now = inventoryBpNowV2_();

  const record = {
    CYCLE_ID: cycleId,
    PRODUCT_ID: productId,
    BP_ID: metrics.bp.bpId,
    BP_CODE: metrics.bp.bpCode,
    BP_VERSION: metrics.bp.bpVersion,
    START_DATE: range.startDate,
    END_DATE: range.endDate,
    INITIAL_STOCK: metrics.initialStock,
    PURCHASED_UNITS: metrics.purchasedUnits,
    AVAILABLE_UNITS: metrics.availableUnits,
    UNITS_SOLD: metrics.unitsSold,
    FINAL_STOCK: metrics.finalStock,
    AVERAGE_COST: metrics.averageCost,
    REVENUE: metrics.revenue,
    PROFIT: metrics.profit,
    AVERAGE_PRICE: metrics.averagePrice,
    AVERAGE_P_LEVEL: metrics.averagePLevel,
    ROTATION_RATE: metrics.rotationRate,
    CONVERSION_RATE: metrics.conversionRate,
    INVENTORY_DAYS: metrics.inventoryDays,
    PERFORMANCE_SCORE: 0,
    CONFIDENCE: 0,
    STATUS: metrics.status,
    CREATED_AT: now,
    UPDATED_AT: now
  };

  const existing = bpCycleFindByIdV28_(cycleId);

  if (existing) {
    delete record.CREATED_AT;

    inventoryCatalogUpdateRowV3_(
      CYP.SHEETS.BP_MODEL_CYCLES,
      existing._row,
      record
    );

    return {
      created: false,
      refreshed: true,
      cycleId: cycleId
    };
  }

  inventoryBpAppendByHeadersV2_(
    CYP.SHEETS.BP_MODEL_CYCLES,
    record
  );

  return {
    created: true,
    refreshed: false,
    cycleId: cycleId
  };
}



function bpCyclePublicV28_(row) {
  return {
    cycleId: String(firstValue_(row, ['CYCLE_ID'], '')).trim(),
    cycleType: bpCycleInferTypeV28_(
      firstValue_(row, ['CYCLE_ID'], '')
    ),
    productId: String(firstValue_(row, ['PRODUCT_ID'], '')).trim(),
    bpId: String(firstValue_(row, ['BP_ID'], '')).trim(),
    bpCode: String(firstValue_(row, ['BP_CODE'], '')).trim(),
    bpVersion: Number(firstValue_(row, ['BP_VERSION'], 0)),
    startDate: String(firstValue_(row, ['START_DATE'], '')).trim(),
    endDate: String(firstValue_(row, ['END_DATE'], '')).trim(),
    initialStock: Number(firstValue_(row, ['INITIAL_STOCK'], 0)),
    purchasedUnits: Number(firstValue_(row, ['PURCHASED_UNITS'], 0)),
    availableUnits: Number(firstValue_(row, ['AVAILABLE_UNITS'], 0)),
    unitsSold: Number(firstValue_(row, ['UNITS_SOLD'], 0)),
    finalStock: Number(firstValue_(row, ['FINAL_STOCK'], 0)),
    averageCost: Number(firstValue_(row, ['AVERAGE_COST'], 0)),
    revenue: Number(firstValue_(row, ['REVENUE'], 0)),
    profit: Number(firstValue_(row, ['PROFIT'], 0)),
    averagePrice: Number(firstValue_(row, ['AVERAGE_PRICE'], 0)),
    averagePLevel: Number(firstValue_(row, ['AVERAGE_P_LEVEL'], 0)),
    rotationRate: Number(firstValue_(row, ['ROTATION_RATE'], 0)),
    conversionRate: Number(firstValue_(row, ['CONVERSION_RATE'], 0)),
    inventoryDays: Number(firstValue_(row, ['INVENTORY_DAYS'], 0)),
    performanceScore: Number(firstValue_(row, ['PERFORMANCE_SCORE'], 0)),
    confidence: Number(firstValue_(row, ['CONFIDENCE'], 0)),
    status: normalizeHeader_(firstValue_(row, ['STATUS'], '')),
    createdAt: firstValue_(row, ['CREATED_AT'], ''),
    updatedAt: firstValue_(row, ['UPDATED_AT'], '')
  };
}



function listBpCyclesV28_(input) {
  const data = input || {};
  authorizeAction_(
    data.userId,
    CYP_BP_CYCLES_V28.PERMISSIONS.VIEW
  );

  const productId = String(data.productId || '').trim().toUpperCase();
  const cycleType = data.cycleType
    ? bpCycleTypeV28_(data.cycleType)
    : '';

  return bpCycleRowsV28_()
    .filter(function(row) {
      if (
        productId &&
        String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() !==
          productId
      ) {
        return false;
      }

      if (
        cycleType &&
        bpCycleInferTypeV28_(
          firstValue_(row, ['CYCLE_ID'], '')
        ) !== cycleType
      ) {
        return false;
      }

      return true;
    })
    .map(bpCyclePublicV28_);
}



function listBpCyclesV28(input) {
  return listBpCyclesV28_(input);
}



function bpModelEnsurePermissionsV29_() {
  const definitions = [
    {
      PERMISO: CYP_BP_MODELING_V29.PERMISSIONS.VIEW,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_MODELING_V29.PERMISSIONS.MANAGE,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_MODELING_V29.PERMISSIONS.CONFIGURE,
      VENDEDOR: false,
      LIDER: false,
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



function bpModelConfigRowV29_(configKey) {
  const key = normalizeHeader_(configKey);

  return readSheetObjects_(CYP.SHEETS.BP_CONFIG).find(function(row) {
    return normalizeHeader_(firstValue_(row, ['CONFIG_KEY'], '')) === key;
  }) || null;
}



function bpModelEnsureWeightConfigV29_() {
  CYP_BP_MODELING_V29.VARIABLES.forEach(function(variable) {
    if (bpModelConfigRowV29_(variable.configKey)) return;

    inventoryBpAppendByHeadersV2_(CYP.SHEETS.BP_CONFIG, {
      CONFIG_ID: 'BP-CFG-' + variable.configKey,
      CONFIG_KEY: variable.configKey,
      CONFIG_VALUE: CYP_BP_MODELING_V29.DEFAULT_WEIGHT,
      DATA_TYPE: 'NUMBER',
      DESCRIPTION:
        'Ponderacion configurable F29 para ' + variable.key +
        '. Valor relativo; el motor normaliza automaticamente.',
      ACTIVE: true,
      UPDATED_AT: inventoryBpNowV2_(),
      UPDATED_BY: 'SYSTEM'
    });
  });

  return true;
}



function bpModelWeightValueV29_(value, label) {
  const n = Number(value);

  if (!Number.isFinite(n) || n < 0) {
    throw new Error(
      String(label || 'PONDERACION') +
      ' debe ser un numero mayor o igual que 0.'
    );
  }

  return Math.round((n + Number.EPSILON) * 1000000) / 1000000;
}



function bpModelCycleDaysV29_(row) {
  const start = bpCycleNormalizeSheetDateV28_(
    firstValue_(row, ['START_DATE'], '')
  );

  const end = bpCycleNormalizeSheetDateV28_(
    firstValue_(row, ['END_DATE'], '')
  );

  if (!start || !end) return 0;

  const startDate = bpCycleDateObjectV28_(start);
  const endDate = bpCycleDateObjectV28_(end);

  return Math.max(
    0,
    Math.floor(
      (endDate.getTime() - startDate.getTime()) / (24 * 60 * 60 * 1000)
    ) + 1
  );
}



function bpModelP1ReferenceV29_(cycleRow) {
  const productId = String(
    firstValue_(cycleRow, ['PRODUCT_ID'], '')
  ).trim().toUpperCase();

  const bpId = String(
    firstValue_(cycleRow, ['BP_ID'], '')
  ).trim().toUpperCase();

  const bpCode = String(
    firstValue_(cycleRow, ['BP_CODE'], '')
  ).trim().toUpperCase();

  const bpVersion = Number(
    firstValue_(cycleRow, ['BP_VERSION'], 0)
  );

  const candidates = bpAssignmentRowsV8_().filter(function(row) {
    return (
      String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() ===
        productId &&
      String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase() ===
        bpId &&
      String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase() ===
        bpCode &&
      Number(firstValue_(row, ['BP_VERSION'], 0)) === bpVersion
    );
  });

  if (!candidates.length) return 0;

  const assignmentId = String(
    firstValue_(candidates[0], ['ASSIGNMENT_ID'], '')
  ).trim().toUpperCase();

  const p1 = bpAssignmentLevelsForIdV8_(assignmentId).find(function(level) {
    return normalizeHeader_(
      firstValue_(level, ['PRICE_LEVEL'], '')
    ) === 'P1';
  });

  return p1
    ? Number(firstValue_(p1, ['FINAL_PRICE'], 0))
    : 0;
}



function bpModelHistoricalCyclesV29_(cycleRow) {
  const currentCycleId = String(
    firstValue_(cycleRow, ['CYCLE_ID'], '')
  ).trim().toUpperCase();

  const productId = String(
    firstValue_(cycleRow, ['PRODUCT_ID'], '')
  ).trim().toUpperCase();

  const currentType = bpCycleInferTypeV28_(currentCycleId);
  const currentStart = bpCycleNormalizeSheetDateV28_(
    firstValue_(cycleRow, ['START_DATE'], '')
  );

  return bpCycleRowsV28_().filter(function(row) {
    const candidateId = String(
      firstValue_(row, ['CYCLE_ID'], '')
    ).trim().toUpperCase();

    const candidateEnd = bpCycleNormalizeSheetDateV28_(
      firstValue_(row, ['END_DATE'], '')
    );

    return (
      candidateId !== currentCycleId &&
      String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() ===
        productId &&
      bpCycleInferTypeV28_(candidateId) === currentType &&
      candidateEnd &&
      candidateEnd < currentStart
    );
  });
}



function bpModelCoefficientVariationV29_(values) {
  const numeric = (Array.isArray(values) ? values : [])
    .map(Number)
    .filter(function(value) {
      return Number.isFinite(value);
    });

  if (numeric.length < 2) return 0;

  const mean =
    numeric.reduce(function(sum, value) {
      return sum + value;
    }, 0) / numeric.length;

  if (Math.abs(mean) <= CYP_BP_MODELING_V29.EPSILON) {
    return numeric.every(function(value) {
      return Math.abs(value) <= CYP_BP_MODELING_V29.EPSILON;
    })
      ? 0
      : 1;
  }

  const variance =
    numeric.reduce(function(sum, value) {
      return sum + Math.pow(value - mean, 2);
    }, 0) / numeric.length;

  return Math.sqrt(variance) / Math.abs(mean);
}



function bpModelStabilityRawV29_(cycleRow) {
  const historical = bpModelHistoricalCyclesV29_(cycleRow);

  if (historical.length < 2) {
    return 0.5;
  }

  const priceCv = bpModelCoefficientVariationV29_(
    historical.map(function(row) {
      return Number(firstValue_(row, ['AVERAGE_PRICE'], 0));
    })
  );

  const rotationCv = bpModelCoefficientVariationV29_(
    historical.map(function(row) {
      return Number(firstValue_(row, ['ROTATION_RATE'], 0));
    })
  );

  const combinedCv = (priceCv + rotationCv) / 2;

  return Math.round(
    (
      1 / (1 + Math.max(0, combinedCv)) +
      Number.EPSILON
    ) * 1000000
  ) / 1000000;
}



function bpModelRawMetricsV29_(cycleRow) {
  const unitsSold = Number(
    firstValue_(cycleRow, ['UNITS_SOLD'], 0)
  );

  const inventoryDays = Number(
    firstValue_(cycleRow, ['INVENTORY_DAYS'], 0)
  );

  const revenue = Number(
    firstValue_(cycleRow, ['REVENUE'], 0)
  );

  const profit = Number(
    firstValue_(cycleRow, ['PROFIT'], 0)
  );

  const averagePrice = Number(
    firstValue_(cycleRow, ['AVERAGE_PRICE'], 0)
  );

  const averageP = Number(
    firstValue_(cycleRow, ['AVERAGE_P_LEVEL'], 0)
  );

  const finalStock = Number(
    firstValue_(cycleRow, ['FINAL_STOCK'], 0)
  );

  const averageCost = Number(
    firstValue_(cycleRow, ['AVERAGE_COST'], 0)
  );

  const p1 = bpModelP1ReferenceV29_(cycleRow);
  const cycleDays = bpModelCycleDaysV29_(cycleRow);

  const discountDepth =
    p1 > 0
      ? Math.max(0, (p1 - averagePrice) / p1)
      : 0;

  const effectivePriceRatio =
    p1 > 0
      ? averagePrice / p1
      : 0;

  const inventorySellThrough =
    unitsSold + finalStock > 0
      ? unitsSold / (unitsSold + finalStock)
      : 0;

  const availabilityRatio =
    cycleDays > 0
      ? Math.min(1, inventoryDays / cycleDays)
      : 0;

  const historical = bpModelHistoricalCyclesV29_(cycleRow);

  return {
    ROTATION: Number(
      firstValue_(cycleRow, ['ROTATION_RATE'], 0)
    ),
    VELOCITY:
      inventoryDays > 0
        ? unitsSold / inventoryDays
        : 0,
    MARGIN:
      revenue > 0
        ? profit / revenue
        : 0,
    PROFIT: profit,
    REVENUE: revenue,
    CONVERSION: Number(
      firstValue_(cycleRow, ['CONVERSION_RATE'], 0)
    ),
    EFFECTIVE_PRICE: effectivePriceRatio,
    AVERAGE_P:
      averageP > 0
        ? averageP
        : 10,
    DISCOUNT: discountDepth,
    IMMOBILIZED_CAPITAL:
      Math.max(0, finalStock * averageCost),
    INVENTORY: inventorySellThrough,
    STABILITY: bpModelStabilityRawV29_(cycleRow),
    AVAILABILITY: availabilityRatio,
    HISTORY: historical.length
  };
}



function bpModelNormalizeMetricV29_(value, cohortValues, direction) {
  const numeric = cohortValues
    .map(Number)
    .filter(function(item) {
      return Number.isFinite(item);
    });

  if (!numeric.length) return 50;

  const min = Math.min.apply(null, numeric);
  const max = Math.max.apply(null, numeric);

  if (
    Math.abs(max - min) <= CYP_BP_MODELING_V29.EPSILON
  ) {
    return 50;
  }

  let score =
    ((Number(value) - min) / (max - min)) * 100;

  if (direction === 'LOW') {
    score = 100 - score;
  }

  score = Math.max(0, Math.min(100, score));

  return Math.round(
    (score + Number.EPSILON) * 100
  ) / 100;
}



function bpModelCohortRowsV29_(cycleRow) {
  const cycleType = bpCycleInferTypeV28_(
    firstValue_(cycleRow, ['CYCLE_ID'], '')
  );

  const startDate = bpCycleNormalizeSheetDateV28_(
    firstValue_(cycleRow, ['START_DATE'], '')
  );

  const endDate = bpCycleNormalizeSheetDateV28_(
    firstValue_(cycleRow, ['END_DATE'], '')
  );

  return bpCycleRowsV28_().filter(function(row) {
    return (
      bpCycleInferTypeV28_(
        firstValue_(row, ['CYCLE_ID'], '')
      ) === cycleType &&
      bpCycleNormalizeSheetDateV28_(
        firstValue_(row, ['START_DATE'], '')
      ) === startDate &&
      bpCycleNormalizeSheetDateV28_(
        firstValue_(row, ['END_DATE'], '')
      ) === endDate
    );
  });
}



function bpModelScoreCycleV29_(cycleRow, weightConfig) {
  const cohort = bpModelCohortRowsV29_(cycleRow);

  if (!cohort.length) {
    throw new Error(
      'No existe cohorte para modelar el ciclo.'
    );
  }

  const rawByCycle = cohort.map(function(row) {
    return {
      row: row,
      raw: bpModelRawMetricsV29_(row)
    };
  });

  const currentId = String(
    firstValue_(cycleRow, ['CYCLE_ID'], '')
  ).trim().toUpperCase();

  const current = rawByCycle.find(function(item) {
    return String(
      firstValue_(item.row, ['CYCLE_ID'], '')
    ).trim().toUpperCase() === currentId;
  });

  if (!current) {
    throw new Error(
      'El ciclo no pudo localizarse dentro de su propia cohorte.'
    );
  }

  const componentScores = {};
  let weightedSum = 0;
  let usedWeight = 0;

  CYP_BP_MODELING_V29.VARIABLES.forEach(function(variable) {
    const weight = Number(
      weightConfig.weights[variable.key] || 0
    );

    const values = rawByCycle.map(function(item) {
      return item.raw[variable.key];
    });

    const score = bpModelNormalizeMetricV29_(
      current.raw[variable.key],
      values,
      variable.direction
    );

    componentScores[variable.key] = score;

    if (weight > 0) {
      weightedSum += score * weight;
      usedWeight += weight;
    }
  });

  if (usedWeight <= 0) {
    throw new Error(
      'No existen ponderaciones activas para calcular el score.'
    );
  }

  const performanceScore = Math.round(
    (
      weightedSum / usedWeight +
      Number.EPSILON
    ) * 100
  ) / 100;

  return {
    cycleId: currentId,
    cohortSize: cohort.length,
    rawMetrics: current.raw,
    componentScores: componentScores,
    performanceScore: performanceScore
  };
}



function bpConfidenceEnsurePermissionsV30_() {
  const definitions = [
    {
      PERMISO: CYP_BP_CONFIDENCE_V30.PERMISSIONS.VIEW,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_CONFIDENCE_V30.PERMISSIONS.MANAGE,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_CONFIDENCE_V30.PERMISSIONS.CONFIGURE,
      VENDEDOR: false,
      LIDER: false,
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



function bpConfidenceConfigDefinitionsV30_() {
  const C = CYP_BP_CONFIDENCE_V30.CONFIG;
  const D = CYP_BP_CONFIDENCE_V30.DEFAULTS;

  return [
    [C.CONF_WEIGHT_SALES, D.CONF_WEIGHT_SALES, 'Peso confianza: cantidad de ventas.'],
    [C.CONF_WEIGHT_CYCLES, D.CONF_WEIGHT_CYCLES, 'Peso confianza: cantidad de ciclos.'],
    [C.CONF_WEIGHT_STABILITY, D.CONF_WEIGHT_STABILITY, 'Peso confianza: estabilidad.'],
    [C.CONF_WEIGHT_SIMILARITY, D.CONF_WEIGHT_SIMILARITY, 'Peso confianza: similitud/comparables.'],

    [C.SALES_TARGET, D.SALES_TARGET, 'Cantidad de transacciones objetivo para 100 puntos en muestra de ventas.'],
    [C.CYCLES_TARGET, D.CYCLES_TARGET, 'Cantidad de ciclos objetivo para 100 puntos en profundidad historica.'],
    [C.TOP_COMPARABLES, D.TOP_COMPARABLES, 'Cantidad maxima de comparables usados para similitud.'],
    [C.MIN_COMPARABLE_SCORE, D.MIN_COMPARABLE_SCORE, 'Score minimo 0-100 para aceptar un comparable.'],

    [C.COMP_WEIGHT_CATEGORY, D.COMP_WEIGHT_CATEGORY, 'Peso comparable: categoria.'],
    [C.COMP_WEIGHT_COST, D.COMP_WEIGHT_COST, 'Peso comparable: cercania de costo.'],
    [C.COMP_WEIGHT_BRAND, D.COMP_WEIGHT_BRAND, 'Peso comparable: marca.'],
    [C.COMP_WEIGHT_TYPE, D.COMP_WEIGHT_TYPE, 'Peso comparable: tipo/atributo estructurado.'],
    [C.COMP_WEIGHT_MODEL, D.COMP_WEIGHT_MODEL, 'Peso comparable: modelo/atributo estructurado.'],
    [C.COMP_WEIGHT_COMMERCIAL_RANGE, D.COMP_WEIGHT_COMMERCIAL_RANGE, 'Peso comparable: rango comercial P1.']
  ];
}



function bpConfidenceConfigRowV30_(key) {
  const normalized = normalizeHeader_(key);

  return readSheetObjects_(CYP.SHEETS.BP_CONFIG).find(function(row) {
    return normalizeHeader_(firstValue_(row, ['CONFIG_KEY'], '')) === normalized;
  }) || null;
}



function bpConfidenceEnsureConfigV30_() {
  bpConfidenceConfigDefinitionsV30_().forEach(function(definition) {
    const key = definition[0];

    if (bpConfidenceConfigRowV30_(key)) return;

    inventoryBpAppendByHeadersV2_(CYP.SHEETS.BP_CONFIG, {
      CONFIG_ID: 'BP-CFG-' + key,
      CONFIG_KEY: key,
      CONFIG_VALUE: definition[1],
      DATA_TYPE: 'NUMBER',
      DESCRIPTION: definition[2],
      ACTIVE: true,
      UPDATED_AT: inventoryBpNowV2_(),
      UPDATED_BY: 'SYSTEM'
    });
  });

  return true;
}



function bpConfidenceNumberV30_(value, label, min, max) {
  const n = Number(value);

  if (!Number.isFinite(n)) {
    throw new Error(String(label || 'VALOR') + ' debe ser numerico.');
  }

  if (min !== undefined && n < min) {
    throw new Error(String(label || 'VALOR') + ' no puede ser menor que ' + min + '.');
  }

  if (max !== undefined && n > max) {
    throw new Error(String(label || 'VALOR') + ' no puede ser mayor que ' + max + '.');
  }

  return Math.round((n + Number.EPSILON) * 1000000) / 1000000;
}



function bpConfidenceClamp100V30_(value) {
  return Math.round(
    (
      Math.max(0, Math.min(100, Number(value) || 0)) +
      Number.EPSILON
    ) * 100
  ) / 100;
}



function bpComparableRatioSimilarityV30_(a, b) {
  const x = Number(a);
  const y = Number(b);

  if (!Number.isFinite(x) || !Number.isFinite(y) || x < 0 || y < 0) {
    return null;
  }

  if (
    Math.abs(x) <= CYP_BP_CONFIDENCE_V30.EPSILON &&
    Math.abs(y) <= CYP_BP_CONFIDENCE_V30.EPSILON
  ) {
    return 100;
  }

  const denominator = Math.max(Math.abs(x), Math.abs(y));

  if (denominator <= CYP_BP_CONFIDENCE_V30.EPSILON) {
    return 0;
  }

  return bpConfidenceClamp100V30_(
    (1 - Math.abs(x - y) / denominator) * 100
  );
}



function bpComparableTextEqualityV30_(a, b) {
  const x = normalizeHeader_(a || '');
  const y = normalizeHeader_(b || '');

  if (!x || !y) return null;

  return x === y ? 100 : 0;
}



function bpComparableCurrentCostV30_(productId) {
  try {
    return Number(
      bpAssignmentCurrentCostV8_(productId).unitCost || 0
    );
  } catch (error) {
    return null;
  }
}



function bpComparableCurrentAssignmentV30_(productId) {
  try {
    return bpAssignmentAssertSingleCurrentV8_(productId);
  } catch (error) {
    return null;
  }
}



function bpComparableP1V30_(productId) {
  const assignment = bpComparableCurrentAssignmentV30_(productId);

  if (!assignment) return null;

  const assignmentId = String(
    firstValue_(assignment, ['ASSIGNMENT_ID'], '')
  ).trim().toUpperCase();

  const p1 = bpAssignmentLevelsForIdV8_(assignmentId).find(function(row) {
    return normalizeHeader_(firstValue_(row, ['PRICE_LEVEL'], '')) === 'P1';
  });

  return p1
    ? Number(firstValue_(p1, ['FINAL_PRICE'], 0))
    : null;
}



function bpComparableLatestCycleV30_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  const rows = bpCycleRowsV28_()
    .filter(function(row) {
      return String(
        firstValue_(row, ['PRODUCT_ID'], '')
      ).trim().toUpperCase() === id;
    })
    .sort(function(a, b) {
      const aEnd = bpCycleNormalizeSheetDateV28_(
        firstValue_(a, ['END_DATE'], '')
      );

      const bEnd = bpCycleNormalizeSheetDateV28_(
        firstValue_(b, ['END_DATE'], '')
      );

      if (bEnd !== aEnd) return bEnd.localeCompare(aEnd);

      return String(
        firstValue_(b, ['UPDATED_AT'], '')
      ).localeCompare(
        String(firstValue_(a, ['UPDATED_AT'], ''))
      );
    });

  return rows.length ? rows[0] : null;
}



function bpComparableContextV30_(productId) {
  const row = inventoryProductFindByIdV4_(productId);

  if (!row) {
    throw new Error('Producto inexistente: ' + productId + '.');
  }

  const product = inventoryProductPublicV4_(row);

  return {
    productId: product.productId,
    name: product.name,
    categoryId: product.categoryId,
    brand: product.brand,
    type: product.type,
    model: product.model,
    currentCost: bpComparableCurrentCostV30_(product.productId),
    p1Price: bpComparableP1V30_(product.productId),
    latestCycle: bpComparableLatestCycleV30_(product.productId)
  };
}



function bpComparableWeightsV30_(config) {
  const C = CYP_BP_CONFIDENCE_V30.CONFIG;

  return {
    CATEGORY: Number(config[C.COMP_WEIGHT_CATEGORY] || 0),
    COST: Number(config[C.COMP_WEIGHT_COST] || 0),
    BRAND: Number(config[C.COMP_WEIGHT_BRAND] || 0),
    TYPE: Number(config[C.COMP_WEIGHT_TYPE] || 0),
    MODEL: Number(config[C.COMP_WEIGHT_MODEL] || 0),
    COMMERCIAL_RANGE: Number(config[C.COMP_WEIGHT_COMMERCIAL_RANGE] || 0)
  };
}



function bpComparableScoreV30_(target, candidate, config) {
  const weights = bpComparableWeightsV30_(config);

  const dimensions = {
    CATEGORY:
      target.categoryId && candidate.categoryId
        ? (target.categoryId === candidate.categoryId ? 100 : 0)
        : null,

    COST: bpComparableRatioSimilarityV30_(
      target.currentCost,
      candidate.currentCost
    ),

    BRAND: bpComparableTextEqualityV30_(
      target.brand,
      candidate.brand
    ),

    TYPE: bpComparableTextEqualityV30_(
      target.type,
      candidate.type
    ),

    MODEL: bpComparableTextEqualityV30_(
      target.model,
      candidate.model
    ),

    COMMERCIAL_RANGE: bpComparableRatioSimilarityV30_(
      target.p1Price,
      candidate.p1Price
    ),

    SIZE: null
  };

  let weighted = 0;
  let totalWeight = 0;

  Object.keys(weights).forEach(function(key) {
    if (dimensions[key] === null || dimensions[key] === undefined) return;

    const weight = Number(weights[key] || 0);

    if (weight <= 0) return;

    weighted += dimensions[key] * weight;
    totalWeight += weight;
  });

  const score =
    totalWeight > 0
      ? bpConfidenceClamp100V30_(weighted / totalWeight)
      : 0;

  return {
    score: score,
    dimensions: dimensions,
    usedWeight: totalWeight,
    sizeDimensionAvailable: false
  };
}



function bpConfidenceTrackingForCycleV30_(cycleRow) {
  const productId = String(
    firstValue_(cycleRow, ['PRODUCT_ID'], '')
  ).trim().toUpperCase();

  const startDate = bpCycleNormalizeSheetDateV28_(
    firstValue_(cycleRow, ['START_DATE'], '')
  );

  const endDate = bpCycleNormalizeSheetDateV28_(
    firstValue_(cycleRow, ['END_DATE'], '')
  );

  return bpTrackingRowsV27_().filter(function(row) {
    const date = bpCycleNormalizeSheetDateV28_(
      firstValue_(row, ['SALE_DATE'], '')
    );

    return (
      String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() ===
        productId &&
      date >= startDate &&
      date <= endDate
    );
  });
}



function bpConfidenceTransactionCountV30_(cycleRow) {
  const seen = {};

  bpConfidenceTrackingForCycleV30_(cycleRow).forEach(function(row) {
    const saleId = String(firstValue_(row, ['SALE_ID'], '')).trim().toUpperCase();

    if (saleId) seen[saleId] = true;
  });

  return Object.keys(seen).length;
}



function bpConfidenceHistoricalCycleCountV30_(cycleRow) {
  const productId = String(
    firstValue_(cycleRow, ['PRODUCT_ID'], '')
  ).trim().toUpperCase();

  const currentType = bpCycleInferTypeV28_(
    firstValue_(cycleRow, ['CYCLE_ID'], '')
  );

  const currentEnd = bpCycleNormalizeSheetDateV28_(
    firstValue_(cycleRow, ['END_DATE'], '')
  );

  return bpCycleRowsV28_().filter(function(row) {
    const end = bpCycleNormalizeSheetDateV28_(
      firstValue_(row, ['END_DATE'], '')
    );

    return (
      String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() ===
        productId &&
      bpCycleInferTypeV28_(firstValue_(row, ['CYCLE_ID'], '')) === currentType &&
      end <= currentEnd
    );
  }).length;
}



function bpConfidenceSimilarityComponentV30_(userId, productId, config) {
  const result = findBpComparablesV30_({
    userId: userId,
    productId: productId,
    limit: config[CYP_BP_CONFIDENCE_V30.CONFIG.TOP_COMPARABLES],
    minScore: config[CYP_BP_CONFIDENCE_V30.CONFIG.MIN_COMPARABLE_SCORE]
  });

  if (!result.comparables.length) {
    return {
      score: 0,
      comparableCount: 0,
      comparables: []
    };
  }

  const weighted = result.comparables.reduce(function(sum, item) {
    const support =
      item.latestConfidence > 0
        ? item.latestConfidence / 100
        : 0.5;

    return sum + item.similarityScore * support;
  }, 0);

  const supportTotal = result.comparables.reduce(function(sum, item) {
    return sum + (
      item.latestConfidence > 0
        ? item.latestConfidence / 100
        : 0.5
    );
  }, 0);

  return {
    score:
      supportTotal > 0
        ? bpConfidenceClamp100V30_(weighted / supportTotal)
        : 0,
    comparableCount: result.comparables.length,
    comparables: result.comparables
  };
}



function bpRecommendationEnsurePermissionsV31_() {
  const definitions = [
    {
      PERMISO: CYP_BP_RECOMMENDATIONS_V31.PERMISSIONS.VIEW,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_RECOMMENDATIONS_V31.PERMISSIONS.GENERATE,
      VENDEDOR: false,
      LIDER: true,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_RECOMMENDATIONS_V31.PERMISSIONS.DECIDE,
      VENDEDOR: false,
      LIDER: false,
      ADMIN: true
    },
    {
      PERMISO: CYP_BP_RECOMMENDATIONS_V31.PERMISSIONS.CONFIGURE,
      VENDEDOR: false,
      LIDER: false,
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



function bpRecommendationConfigDefinitionsV31_() {
  const C = CYP_BP_RECOMMENDATIONS_V31.CONFIG;
  const D = CYP_BP_RECOMMENDATIONS_V31.DEFAULTS;

  return [
    [C.MIN_CONFIDENCE, D.MIN_CONFIDENCE, 'Confianza minima para emitir una recomendacion accionable.'],
    [C.HIGH_PERFORMANCE, D.HIGH_PERFORMANCE, 'Performance Score desde el cual se considera desempeno alto.'],
    [C.LOW_PERFORMANCE, D.LOW_PERFORMANCE, 'Performance Score hasta el cual se considera desempeno bajo.'],
    [C.DEEP_P_LEVEL, D.DEEP_P_LEVEL, 'P promedio desde el cual se considera venta con descuento profundo.'],
    [C.HIGH_PRICE_P_LEVEL, D.HIGH_PRICE_P_LEVEL, 'P promedio maximo considerado venta cercana al extremo alto del precio.'],
    [C.MIN_COMPARABLE_SCORE, D.MIN_COMPARABLE_SCORE, 'Similitud minima para usar un comparable en CAMBIAR_BP.'],
    [C.CHANGE_BP_PERFORMANCE_DELTA, D.CHANGE_BP_PERFORMANCE_DELTA, 'Diferencia minima de performance para sugerir otro BP desde comparables.']
  ];
}



function bpRecommendationConfigRowV31_(key) {
  const normalized = normalizeHeader_(key);

  return readSheetObjects_(CYP.SHEETS.BP_CONFIG).find(function(row) {
    return normalizeHeader_(firstValue_(row, ['CONFIG_KEY'], '')) === normalized;
  }) || null;
}



function bpRecommendationEnsureConfigV31_() {
  bpRecommendationConfigDefinitionsV31_().forEach(function(definition) {
    if (bpRecommendationConfigRowV31_(definition[0])) return;

    inventoryBpAppendByHeadersV2_(CYP.SHEETS.BP_CONFIG, {
      CONFIG_ID: 'BP-CFG-' + definition[0],
      CONFIG_KEY: definition[0],
      CONFIG_VALUE: definition[1],
      DATA_TYPE: 'NUMBER',
      DESCRIPTION: definition[2],
      ACTIVE: true,
      UPDATED_AT: inventoryBpNowV2_(),
      UPDATED_BY: 'SYSTEM'
    });
  });

  return true;
}



function bpRecommendationRowsV31_() {
  return readSheetObjects_(CYP.SHEETS.BP_RECOMMENDATIONS);
}



function bpRecommendationFindByIdV31_(recommendationId) {
  const id = String(recommendationId || '').trim().toUpperCase();

  return bpRecommendationRowsV31_().find(function(row) {
    return String(
      firstValue_(row, ['RECOMMENDATION_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}



function bpRecommendationFindByCycleV31_(cycleId) {
  const id = String(cycleId || '').trim().toUpperCase();

  return bpRecommendationRowsV31_().find(function(row) {
    return String(
      firstValue_(row, ['SOURCE_CYCLE_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}



function bpRecommendationIdV31_(cycleId) {
  return 'REC-' + String(cycleId || '').trim().toUpperCase();
}



function bpRecommendationProfileForCycleV31_(cycleRow) {
  const bpId = String(firstValue_(cycleRow, ['BP_ID'], '')).trim().toUpperCase();

  if (bpId) {
    const row = bpProfileFindByIdV6_(bpId);

    if (row) {
      return bpProfilePublicV6_(row);
    }
  }

  const code = String(
    firstValue_(cycleRow, ['BP_CODE'], '')
  ).trim().toUpperCase();

  const version = Number(
    firstValue_(cycleRow, ['BP_VERSION'], 0)
  );

  const match = bpProfilesRowsV6_().find(function(row) {
    return (
      String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase() === code &&
      Number(firstValue_(row, ['VERSION'], 0)) === version
    );
  });

  return match ? bpProfilePublicV6_(match) : null;
}



function bpRecommendationComparableCandidateV31_(userId, cycleRow, config) {
  const productId = String(
    firstValue_(cycleRow, ['PRODUCT_ID'], '')
  ).trim().toUpperCase();

  const currentBpCode = String(
    firstValue_(cycleRow, ['BP_CODE'], '')
  ).trim().toUpperCase();

  const currentPerformance = Number(
    firstValue_(cycleRow, ['PERFORMANCE_SCORE'], 0)
  );

  const comparableResult = findBpComparablesV30_({
    userId: userId,
    productId: productId,
    limit: 10,
    minScore:
      config[
        CYP_BP_RECOMMENDATIONS_V31.CONFIG.MIN_COMPARABLE_SCORE
      ]
  });

  const candidates = comparableResult.comparables
    .map(function(item) {
      const cycle = item.latestCycleId
        ? bpCycleFindByIdV28_(item.latestCycleId)
        : null;

      if (!cycle) return null;

      const candidateBpCode = String(
        firstValue_(cycle, ['BP_CODE'], '')
      ).trim().toUpperCase();

      if (!candidateBpCode || candidateBpCode === currentBpCode) {
        return null;
      }

      const performance = Number(
        firstValue_(cycle, ['PERFORMANCE_SCORE'], 0)
      );

      const confidence = Number(
        firstValue_(cycle, ['CONFIDENCE'], 0)
      );

      const delta = performance - currentPerformance;

      if (
        delta <
        config[
          CYP_BP_RECOMMENDATIONS_V31.CONFIG.CHANGE_BP_PERFORMANCE_DELTA
        ]
      ) {
        return null;
      }

      if (
        confidence <
        config[
          CYP_BP_RECOMMENDATIONS_V31.CONFIG.MIN_CONFIDENCE
        ]
      ) {
        return null;
      }

      return {
        productId: item.productId,
        similarityScore: item.similarityScore,
        cycleId: item.latestCycleId,
        performanceScore: performance,
        confidence: confidence,
        performanceDelta: delta,
        bpId: String(firstValue_(cycle, ['BP_ID'], '')).trim().toUpperCase(),
        bpCode: candidateBpCode,
        bpVersion: Number(firstValue_(cycle, ['BP_VERSION'], 0))
      };
    })
    .filter(Boolean)
    .sort(function(a, b) {
      if (b.performanceDelta !== a.performanceDelta) {
        return b.performanceDelta - a.performanceDelta;
      }

      if (b.similarityScore !== a.similarityScore) {
        return b.similarityScore - a.similarityScore;
      }

      return b.confidence - a.confidence;
    });

  return candidates.length ? candidates[0] : null;
}



function bpRecommendationDecisionV31_(userId, cycleRow) {
  const config = getBpRecommendationConfigV31_();
  const C = CYP_BP_RECOMMENDATIONS_V31.CONFIG;

  const performance = Number(
    firstValue_(cycleRow, ['PERFORMANCE_SCORE'], 0)
  );

  const confidence = Number(
    firstValue_(cycleRow, ['CONFIDENCE'], 0)
  );

  const averageP = Number(
    firstValue_(cycleRow, ['AVERAGE_P_LEVEL'], 0)
  );

  const currentProfile = bpRecommendationProfileForCycleV31_(cycleRow);

  if (!currentProfile) {
    throw new Error('No se pudo resolver el BP actual del ciclo.');
  }

  const base = {
    currentBpId: currentProfile.bpId,
    currentBpCode: currentProfile.code,
    currentBpVersion: currentProfile.version,
    recommendedBpId: currentProfile.bpId,
    recommendedBpCode: currentProfile.code,
    performanceScore: performance,
    confidence: confidence,
    averagePLevel: averageP
  };

  if (confidence < config[C.MIN_CONFIDENCE]) {
    return Object.assign(base, {
      type: CYP_BP_RECOMMENDATIONS_V31.TYPE.REVIEW_STRATEGY,
      reason:
        'Confianza insuficiente (' + confidence +
        ') para emitir una recomendacion accionable. Se requiere mas evidencia antes de modificar BP o precio.'
    });
  }

  const comparable = bpRecommendationComparableCandidateV31_(
    userId,
    cycleRow,
    config
  );

  if (comparable) {
    return Object.assign(base, {
      type: CYP_BP_RECOMMENDATIONS_V31.TYPE.CHANGE_BP,
      recommendedBpId: comparable.bpId,
      recommendedBpCode: comparable.bpCode,
      comparable: comparable,
      reason:
        'Comparable de alta similitud (' + comparable.similarityScore +
        ') opera con ' + comparable.bpCode +
        ' y supera el performance actual por ' +
        comparable.performanceDelta +
        ' puntos con confianza ' + comparable.confidence + '.'
    });
  }

  if (
    performance >= config[C.HIGH_PERFORMANCE] &&
    averageP >= config[C.DEEP_P_LEVEL]
  ) {
    return Object.assign(base, {
      type: CYP_BP_RECOMMENDATIONS_V31.TYPE.RAISE_PRICE,
      reason:
        'Desempeno alto (' + performance +
        ') aun operando con P promedio ' + averageP +
        '. Existe evidencia para revisar una estrategia de precio mas alto dentro del BP actual.'
    });
  }

  if (
    performance <= config[C.LOW_PERFORMANCE] &&
    averageP > 0 &&
    averageP <= config[C.HIGH_PRICE_P_LEVEL]
  ) {
    return Object.assign(base, {
      type: CYP_BP_RECOMMENDATIONS_V31.TYPE.LOWER_PRICE,
      reason:
        'Desempeno bajo (' + performance +
        ') con P promedio ' + averageP +
        ', cercano al extremo alto de precio. Se recomienda evaluar una posicion de precio mas competitiva dentro del BP actual.'
    });
  }

  return Object.assign(base, {
    type: CYP_BP_RECOMMENDATIONS_V31.TYPE.KEEP_BP,
    reason:
      'El comportamiento observado no justifica cambiar BP ni orientar un movimiento de precio. Se recomienda mantener el BP actual y continuar monitoreo.'
  });
}



function bpRecommendationPublicV31_(row) {
  return {
    recommendationId: String(
      firstValue_(row, ['RECOMMENDATION_ID'], '')
    ).trim(),
    productId: String(firstValue_(row, ['PRODUCT_ID'], '')).trim(),
    currentBpId: String(firstValue_(row, ['CURRENT_BP_ID'], '')).trim(),
    currentBpCode: String(firstValue_(row, ['CURRENT_BP_CODE'], '')).trim(),
    currentBpVersion: Number(firstValue_(row, ['CURRENT_BP_VERSION'], 0)),
    recommendedBpId: String(
      firstValue_(row, ['RECOMMENDED_BP_ID'], '')
    ).trim(),
    recommendedBpCode: String(
      firstValue_(row, ['RECOMMENDED_BP_CODE'], '')
    ).trim(),
    recommendationType: normalizeHeader_(
      firstValue_(row, ['RECOMMENDATION_TYPE'], '')
    ),
    confidence: Number(firstValue_(row, ['CONFIDENCE'], 0)),
    reason: String(firstValue_(row, ['REASON'], '')).trim(),
    sourceCycleId: String(
      firstValue_(row, ['SOURCE_CYCLE_ID'], '')
    ).trim(),
    status: normalizeHeader_(firstValue_(row, ['STATUS'], '')),
    createdAt: firstValue_(row, ['CREATED_AT'], ''),
    approvedBy: String(firstValue_(row, ['APPROVED_BY'], '')).trim(),
    approvedAt: firstValue_(row, ['APPROVED_AT'], ''),
    rejectedBy: String(firstValue_(row, ['REJECTED_BY'], '')).trim(),
    rejectedAt: firstValue_(row, ['REJECTED_AT'], ''),
    decisionReason: String(
      firstValue_(row, ['DECISION_REASON'], '')
    ).trim()
  };
}



function decideBpRecommendationV31_(input) {
  const data = input || {};
  const user = authorizeAction_(
    data.userId,
    CYP_BP_RECOMMENDATIONS_V31.PERMISSIONS.DECIDE
  );

  if (user.role !== CYP_ROLES.ADMIN) {
    throw new Error(
      'La decision F31 queda reservada a ADMIN hasta que exista rol tecnico GERENCIA.'
    );
  }

  const recommendationId = String(
    data.recommendationId || ''
  ).trim().toUpperCase();

  const decision = normalizeHeader_(data.decision || '');
  const reason = String(data.reason || '').trim();

  if (!recommendationId) {
    throw new Error('RECOMMENDATION_ID es obligatorio.');
  }

  if (
    [
      CYP_BP_RECOMMENDATIONS_V31.STATUS.APPROVED,
      CYP_BP_RECOMMENDATIONS_V31.STATUS.REJECTED
    ].indexOf(decision) === -1
  ) {
    throw new Error('DECISION debe ser APROBADA o RECHAZADA.');
  }

  if (!reason) {
    throw new Error('DECISION_REASON es obligatorio.');
  }

  const row = bpRecommendationFindByIdV31_(recommendationId);

  if (!row) throw new Error('La recomendacion no existe.');

  const currentStatus = normalizeHeader_(
    firstValue_(row, ['STATUS'], '')
  );

  if (currentStatus !== CYP_BP_RECOMMENDATIONS_V31.STATUS.PENDING) {
    if (currentStatus === decision) {
      return {
        success: true,
        idempotent: true,
        recommendation: bpRecommendationPublicV31_(row),
        bpAppliedAutomatically: false
      };
    }

    throw new Error(
      'La recomendacion ya posee una decision definitiva: ' +
      currentStatus + '.'
    );
  }

  const now = inventoryBpNowV2_();

  const patch = {
    STATUS: decision,
    DECISION_REASON: reason
  };

  if (decision === CYP_BP_RECOMMENDATIONS_V31.STATUS.APPROVED) {
    patch.APPROVED_BY = user.userId;
    patch.APPROVED_AT = now;
    patch.REJECTED_BY = '';
    patch.REJECTED_AT = '';
  } else {
    patch.REJECTED_BY = user.userId;
    patch.REJECTED_AT = now;
    patch.APPROVED_BY = '';
    patch.APPROVED_AT = '';
  }

  inventoryCatalogUpdateRowV3_(
    CYP.SHEETS.BP_RECOMMENDATIONS,
    row._row,
    patch
  );

  const auditId = writeAuditLog_({
    userId: user.userId,
    role: user.role,
    action:
      decision === CYP_BP_RECOMMENDATIONS_V31.STATUS.APPROVED
        ? 'BP_RECOMENDACION_APROBAR'
        : 'BP_RECOMENDACION_RECHAZAR',
    entity: CYP.SHEETS.BP_RECOMMENDATIONS,
    entityId: recommendationId,
    oldValue: JSON.stringify(bpRecommendationPublicV31_(row)),
    newValue: JSON.stringify(
      bpRecommendationPublicV31_(
        bpRecommendationFindByIdV31_(recommendationId)
      )
    ),
    reason: reason,
    result: 'OK',
    detail:
      'Decision registrada. F31 no aplica automaticamente ningun cambio de BP o precio.'
  });

  return {
    success: true,
    idempotent: false,
    auditId: auditId,
    recommendation: bpRecommendationPublicV31_(
      bpRecommendationFindByIdV31_(recommendationId)
    ),
    bpAppliedAutomatically: false
  };
}



function decideBpRecommendationV31(input) {
  return decideBpRecommendationV31_(input);
}



function listBpRecommendationsV31_(input) {
  const data = input || {};
  authorizeAction_(
    data.userId,
    CYP_BP_RECOMMENDATIONS_V31.PERMISSIONS.VIEW
  );

  const productId = String(data.productId || '').trim().toUpperCase();
  const status = data.status
    ? normalizeHeader_(data.status)
    : '';
  const type = data.recommendationType
    ? normalizeHeader_(data.recommendationType)
    : '';

  return bpRecommendationRowsV31_()
    .filter(function(row) {
      if (
        productId &&
        String(firstValue_(row, ['PRODUCT_ID'], '')).trim().toUpperCase() !==
          productId
      ) {
        return false;
      }

      if (
        status &&
        normalizeHeader_(firstValue_(row, ['STATUS'], '')) !== status
      ) {
        return false;
      }

      if (
        type &&
        normalizeHeader_(firstValue_(row, ['RECOMMENDATION_TYPE'], '')) !== type
      ) {
        return false;
      }

      return true;
    })
    .map(bpRecommendationPublicV31_);
}



function listBpRecommendationsV31(input) {
  return listBpRecommendationsV31_(input);
}



function bpCostSimulatorConfigDefinitionsV32_() {
  const C = CYP_BP_COST_SIMULATOR_V32.CONFIG;
  const D = CYP_BP_COST_SIMULATOR_V32.DEFAULTS;

  return [
    [
      C.LOW_RISK_GAP_PCT,
      D.LOW_RISK_GAP_PCT,
      'Brecha maxima contra precio efectivo historico para riesgo BAJO.'
    ],
    [
      C.MEDIUM_RISK_GAP_PCT,
      D.MEDIUM_RISK_GAP_PCT,
      'Brecha maxima contra precio efectivo historico para riesgo MEDIO.'
    ]
  ];
}



function bpCostSimulatorConfigRowV32_(key) {
  const normalized = normalizeHeader_(key);

  return readSheetObjects_(CYP.SHEETS.BP_CONFIG).find(function(row) {
    return normalizeHeader_(firstValue_(row, ['CONFIG_KEY'], '')) === normalized;
  }) || null;
}



function bpCostSimulatorEnsureConfigV32_() {
  bpCostSimulatorConfigDefinitionsV32_().forEach(function(definition) {
    if (bpCostSimulatorConfigRowV32_(definition[0])) return;

    inventoryBpAppendByHeadersV2_(CYP.SHEETS.BP_CONFIG, {
      CONFIG_ID: 'BP-CFG-' + definition[0],
      CONFIG_KEY: definition[0],
      CONFIG_VALUE: definition[1],
      DATA_TYPE: 'NUMBER',
      DESCRIPTION: definition[2],
      ACTIVE: true,
      UPDATED_AT: inventoryBpNowV2_(),
      UPDATED_BY: 'SYSTEM'
    });
  });

  return true;
}



function bpCostSimulationRowsV32_() {
  return readSheetObjects_(CYP.SHEETS.BP_COST_SIMULATIONS);
}



function bpCostSimulationFindByIdV32_(simulationId) {
  const id = String(simulationId || '').trim().toUpperCase();

  return bpCostSimulationRowsV32_().find(function(row) {
    return String(
      firstValue_(row, ['SIMULATION_ID'], '')
    ).trim().toUpperCase() === id;
  }) || null;
}



function bpCostSimulationIdV32_() {
  return (
    'SIM-' +
    Utilities.formatDate(new Date(), CYP.TZ, 'yyyyMMddHHmmss') +
    '-' +
    Utilities.getUuid().substring(0, 8).toUpperCase()
  );
}



function bpCostSimulatorActiveProfilesV32_() {
  const byCode = {};

  bpProfilesRowsV6_().forEach(function(row) {
    const profile = bpProfilePublicV6_(row);

    if (!profile.active) return;

    if (!/^BP(0[1-9]|1[0-5])$/.test(profile.code)) return;

    if (byCode[profile.code]) {
      throw new Error(
        'INTEGRIDAD BP: existe mas de una version activa para ' +
        profile.code + '.'
      );
    }

    byCode[profile.code] = profile;
  });

  return Object.keys(byCode)
    .sort()
    .slice(0, CYP_BP_COST_SIMULATOR_V32.MAX_BP_CODES)
    .map(function(code) {
      return byCode[code];
    });
}



function bpCostSimulatorCurrentAssignmentV32_(productId) {
  const row = bpAssignmentAssertSingleCurrentV8_(productId);

  if (!row) {
    throw new Error(
      'El producto no posee un BP vigente validado.'
    );
  }

  return {
    assignmentId: String(
      firstValue_(row, ['ASSIGNMENT_ID'], '')
    ).trim().toUpperCase(),
    bpId: String(firstValue_(row, ['BP_ID'], '')).trim().toUpperCase(),
    bpCode: String(firstValue_(row, ['BP_CODE'], '')).trim().toUpperCase(),
    bpVersion: Number(firstValue_(row, ['BP_VERSION'], 0)),
    costBase: Number(firstValue_(row, ['COST_BASE'], 0))
  };
}



function bpCostSimulatorHistoricalSnapshotV32_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  const cycles = bpCycleRowsV28_()
    .filter(function(row) {
      return String(
        firstValue_(row, ['PRODUCT_ID'], '')
      ).trim().toUpperCase() === id;
    })
    .sort(function(a, b) {
      const aEnd = bpCycleNormalizeSheetDateV28_(
        firstValue_(a, ['END_DATE'], '')
      );

      const bEnd = bpCycleNormalizeSheetDateV28_(
        firstValue_(b, ['END_DATE'], '')
      );

      if (bEnd !== aEnd) return bEnd.localeCompare(aEnd);

      return String(
        firstValue_(b, ['UPDATED_AT'], '')
      ).localeCompare(
        String(firstValue_(a, ['UPDATED_AT'], ''))
      );
    });

  const latest = cycles.length ? cycles[0] : null;

  if (!latest) {
    return {
      cycleId: '',
      effectivePrice: 0,
      averagePLevel: 0,
      rotationRate: 0,
      historicalMargin: 0,
      revenue: 0,
      profit: 0,
      performanceScore: 0,
      confidence: 0
    };
  }

  const revenue = Number(firstValue_(latest, ['REVENUE'], 0));
  const profit = Number(firstValue_(latest, ['PROFIT'], 0));

  return {
    cycleId: String(firstValue_(latest, ['CYCLE_ID'], '')).trim(),
    effectivePrice: Number(firstValue_(latest, ['AVERAGE_PRICE'], 0)),
    averagePLevel: Number(firstValue_(latest, ['AVERAGE_P_LEVEL'], 0)),
    rotationRate: Number(firstValue_(latest, ['ROTATION_RATE'], 0)),
    historicalMargin:
      revenue > 0
        ? profit / revenue
        : 0,
    revenue: revenue,
    profit: profit,
    performanceScore: Number(
      firstValue_(latest, ['PERFORMANCE_SCORE'], 0)
    ),
    confidence: Number(
      firstValue_(latest, ['CONFIDENCE'], 0)
    )
  };
}



function bpCostSimulatorComparableSnapshotV32_(userId, productId) {
  try {
    const result = findBpComparablesV30_({
      userId: userId,
      productId: productId,
      limit: 3
    });

    return result.comparables.map(function(item) {
      const cycle = item.latestCycleId
        ? bpCycleFindByIdV28_(item.latestCycleId)
        : null;

      return {
        productId: item.productId,
        productName: item.productName,
        similarityScore: item.similarityScore,
        latestCycleId: item.latestCycleId,
        bpCode: cycle
          ? String(firstValue_(cycle, ['BP_CODE'], '')).trim().toUpperCase()
          : '',
        effectivePrice: cycle
          ? Number(firstValue_(cycle, ['AVERAGE_PRICE'], 0))
          : 0,
        averagePLevel: cycle
          ? Number(firstValue_(cycle, ['AVERAGE_P_LEVEL'], 0))
          : 0,
        rotationRate: cycle
          ? Number(firstValue_(cycle, ['ROTATION_RATE'], 0))
          : 0,
        performanceScore: item.latestPerformanceScore,
        confidence: item.latestConfidence
      };
    });
  } catch (error) {
    return [];
  }
}



function bpCostSimulatorCombinationV32_(
  profile,
  level,
  currentAssignment,
  historical,
  proposedCost
) {
  const historicalPrice = Number(historical.effectivePrice || 0);
  const historicalP = Number(historical.averagePLevel || 0);

  const priceGapPct =
    historicalPrice > 0
      ? (level.finalPrice - historicalPrice) / historicalPrice
      : null;

  const pDistance =
    historicalP > 0
      ? Math.abs(level.sequence - historicalP)
      : null;

  return {
    bpId: profile.bpId,
    bpCode: profile.code,
    bpVersion: profile.version,
    priceLevel: level.priceLevel,
    sequence: level.sequence,
    percentage: level.percentage,
    rawPrice: level.rawPrice,
    finalPrice: level.finalPrice,
    profitAmount: level.finalPrice - proposedCost,
    marginOnSale:
      level.finalPrice > 0
        ? (level.finalPrice - proposedCost) / level.finalPrice
        : 0,
    priceGapPct: priceGapPct,
    absolutePriceGap:
      historicalPrice > 0
        ? Math.abs(level.finalPrice - historicalPrice)
        : null,
    pDistance: pDistance,
    sameAsCurrentBp:
      profile.bpId === currentAssignment.bpId &&
      profile.code === currentAssignment.bpCode &&
      Number(profile.version) === Number(currentAssignment.bpVersion)
  };
}



function bpCostSimulatorBestFitV32_(combinations, historical) {
  const historyPrice = Number(historical.effectivePrice || 0);
  const historyP = Number(historical.averagePLevel || 0);

  const ranked = combinations.slice().sort(function(a, b) {
    if (historyPrice > 0) {
      const aGap = Math.abs(a.finalPrice - historyPrice);
      const bGap = Math.abs(b.finalPrice - historyPrice);

      if (aGap !== bGap) return aGap - bGap;
    }

    if (historyP > 0) {
      const aP = Math.abs(a.sequence - historyP);
      const bP = Math.abs(b.sequence - historyP);

      if (aP !== bP) return aP - bP;
    }

    if (b.profitAmount !== a.profitAmount) {
      return b.profitAmount - a.profitAmount;
    }

    if (a.bpCode !== b.bpCode) {
      return a.bpCode.localeCompare(b.bpCode);
    }

    return a.sequence - b.sequence;
  });

  return ranked.length ? ranked[0] : null;
}



function bpCostSimulatorRiskV32_(
  currentCost,
  proposedCost,
  historical,
  bestFit,
  config
) {
  const C = CYP_BP_COST_SIMULATOR_V32.CONFIG;

  if (!bestFit || bestFit.profitAmount <= 0) {
    return {
      level: CYP_BP_COST_SIMULATOR_V32.RISK.HIGH,
      reason:
        'No existe combinacion simulada con beneficio positivo suficiente para sostener el nuevo costo.'
    };
  }

  const historicalPrice = Number(historical.effectivePrice || 0);

  if (historicalPrice <= 0) {
    return {
      level:
        proposedCost <= currentCost
          ? CYP_BP_COST_SIMULATOR_V32.RISK.LOW
          : CYP_BP_COST_SIMULATOR_V32.RISK.MEDIUM,
      reason:
        'No existe precio efectivo historico; el riesgo se clasifica de forma conservadora usando la variacion de costo.'
    };
  }

  const positiveGap = Math.max(
    0,
    (bestFit.finalPrice - historicalPrice) / historicalPrice
  );

  if (positiveGap <= config[C.LOW_RISK_GAP_PCT]) {
    return {
      level: CYP_BP_COST_SIMULATOR_V32.RISK.LOW,
      reason:
        'El mejor ajuste mantiene la brecha de precio dentro del umbral de riesgo bajo.'
    };
  }

  if (positiveGap <= config[C.MEDIUM_RISK_GAP_PCT]) {
    return {
      level: CYP_BP_COST_SIMULATOR_V32.RISK.MEDIUM,
      reason:
        'El mejor ajuste exige una variacion de precio relevante pero dentro del umbral medio.'
    };
  }

  return {
    level: CYP_BP_COST_SIMULATOR_V32.RISK.HIGH,
    reason:
      'El nuevo costo exige una variacion de precio superior al umbral comercial configurado.'
  };
}



function listBpCostSimulationsV32_(input) {
  const data = input || {};
  authorizeAction_(
    data.userId,
    CYP_BP_COST_SIMULATOR_V32.PERMISSION
  );

  const productId = String(
    data.productId || ''
  ).trim().toUpperCase();

  return bpCostSimulationRowsV32_()
    .filter(function(row) {
      return (
        !productId ||
        String(
          firstValue_(row, ['PRODUCT_ID'], '')
        ).trim().toUpperCase() === productId
      );
    })
    .map(function(row) {
      return getBpCostSimulationV32_({
        userId: data.userId,
        simulationId: firstValue_(
          row,
          ['SIMULATION_ID'],
          ''
        )
      });
    });
}



function listBpCostSimulationsV32(input) {
  return listBpCostSimulationsV32_(input);
}



function bpViableCostEnsurePermissionV33_() {
  const permission = normalizeHeader_(
    CYP_BP_VIABLE_COST_V33.PERMISSION
  );

  const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS)
    .some(function(row) {
      return normalizeHeader_(
        firstValue_(row, ['PERMISO'], '')
      ) === permission;
    });

  if (!exists) {
    inventoryBpAppendByHeadersV2_(
      CYP.SHEETS.PERMISSIONS,
      {
        PERMISO: CYP_BP_VIABLE_COST_V33.PERMISSION,
        VENDEDOR: false,
        LIDER: false,
        ADMIN: true
      }
    );
  }

  return true;
}



function bpViableCostConfigDefinitionsV33_() {
  const C = CYP_BP_VIABLE_COST_V33.CONFIG;
  const D = CYP_BP_VIABLE_COST_V33.DEFAULTS;

  return [
    [
      C.LOW_RISK_UTILIZATION,
      D.LOW_RISK_UTILIZATION,
      'Proporción máxima costo-oferta/costo-viable para clasificar riesgo BAJO.'
    ],
    [
      C.MIN_ROTATION_LOW_RISK,
      D.MIN_ROTATION_LOW_RISK,
      'Rotación histórica mínima requerida para clasificar riesgo BAJO.'
    ],
    [
      C.MIN_CONFIDENCE_LOW_RISK,
      D.MIN_CONFIDENCE_LOW_RISK,
      'Confianza histórica mínima requerida para clasificar riesgo BAJO.'
    ]
  ];
}



function bpViableCostConfigRowV33_(key) {
  const normalized = normalizeHeader_(key);

  return readSheetObjects_(CYP.SHEETS.BP_CONFIG)
    .find(function(row) {
      return normalizeHeader_(
        firstValue_(row, ['CONFIG_KEY'], '')
      ) === normalized;
    }) || null;
}



function bpViableCostEnsureConfigV33_() {
  bpViableCostConfigDefinitionsV33_()
    .forEach(function(definition) {
      if (bpViableCostConfigRowV33_(definition[0])) return;

      inventoryBpAppendByHeadersV2_(
        CYP.SHEETS.BP_CONFIG,
        {
          CONFIG_ID: 'BP-CFG-' + definition[0],
          CONFIG_KEY: definition[0],
          CONFIG_VALUE: definition[1],
          DATA_TYPE: 'NUMBER',
          DESCRIPTION: definition[2],
          ACTIVE: true,
          UPDATED_AT: inventoryBpNowV2_(),
          UPDATED_BY: 'SYSTEM'
        }
      );
    });

  return true;
}



function bpViableCostStrictMarginV33_(value) {
  const margin = Number(value);

  if (
    !Number.isFinite(margin) ||
    margin < 0 ||
    margin >= 1
  ) {
    throw new Error(
      'MINIMUM_MARGIN debe ser un número entre 0 y menor que 1.'
    );
  }

  return margin;
}



function bpViableCostPriceLevelV33_(value) {
  const level = normalizeHeader_(value);

  if (!/^P([1-9]|10)$/.test(level)) {
    throw new Error(
      'PRICE_LEVEL debe estar entre P1 y P10.'
    );
  }

  return level;
}



function bpViableCostProfileV33_(
  bpCode,
  bpVersion
) {
  const input = {
    bpCode: String(
      bpCode || ''
    ).trim().toUpperCase()
  };

  if (!input.bpCode) {
    throw new Error(
      'BP_CODE es obligatorio.'
    );
  }

  if (
    bpVersion !== undefined &&
    bpVersion !== null &&
    bpVersion !== ''
  ) {
    input.bpVersion = Number(bpVersion);
  }

  return bpEngineGetProfileV7_(input);
}



function bpViableCostPercentageForLevelV33_(
  profile,
  priceLevel
) {
  const ladder =
    bpEngineBuildLadderFromProfileV7_(
      profile,
      1
    );

  const level = ladder.levels.find(
    function(item) {
      return item.priceLevel === priceLevel;
    }
  );

  if (!level) {
    throw new Error(
      'No se pudo resolver el nivel ' +
      priceLevel +
      ' dentro del BP indicado.'
    );
  }

  return {
    percentage: Number(level.percentage),
    sequence: Number(level.sequence)
  };
}



function bpViableCostFloorMoneyV33_(value) {
  return (
    Math.floor(
      (Number(value) + 1e-9) * 100
    ) / 100
  );
}



function bpViableCostHistoricalV33_(
  simulation
) {
  const stored =
    simulation &&
    simulation.result &&
    simulation.result.historical
      ? simulation.result.historical
      : {};

  const productId = String(
    simulation.productId || ''
  ).trim().toUpperCase();

  const fallback =
    productId
      ? bpCostSimulatorHistoricalSnapshotV32_(
          productId
        )
      : {};

  return {
    cycleId:
      String(
        stored.cycleId ||
        fallback.cycleId ||
        ''
      ).trim(),

    effectivePrice:
      Number(
        stored.effectivePrice !== undefined
          ? stored.effectivePrice
          : fallback.effectivePrice || 0
      ),

    averagePLevel:
      Number(
        stored.averagePLevel !== undefined
          ? stored.averagePLevel
          : fallback.averagePLevel || 0
      ),

    rotationRate:
      Number(
        stored.rotationRate !== undefined
          ? stored.rotationRate
          : fallback.rotationRate || 0
      ),

    historicalMargin:
      Number(
        stored.historicalMargin !== undefined
          ? stored.historicalMargin
          : fallback.historicalMargin || 0
      ),

    performanceScore:
      Number(
        stored.performanceScore !== undefined
          ? stored.performanceScore
          : fallback.performanceScore || 0
      ),

    confidence:
      Number(
        stored.confidence !== undefined
          ? stored.confidence
          : fallback.confidence || 0
      )
  };
}



function bpViableCostRiskV33_(
  supplierOffer,
  viableCost,
  historical,
  config
) {
  const C =
    CYP_BP_VIABLE_COST_V33.CONFIG;

  const utilization =
    viableCost > 0
      ? supplierOffer / viableCost
      : Infinity;

  if (
    !Number.isFinite(utilization) ||
    supplierOffer > viableCost
  ) {
    return {
      level:
        CYP_BP_VIABLE_COST_V33.RISK.HIGH,
      utilization: utilization,
      reason:
        'La oferta del proveedor supera el costo máximo viable.'
    };
  }

  const rotation = Number(
    historical.rotationRate || 0
  );

  const confidence = Number(
    historical.confidence || 0
  );

  const lowRiskEvidence =
    utilization <=
      Number(
        config[
          C.LOW_RISK_UTILIZATION
        ]
      ) &&
    rotation >=
      Number(
        config[
          C.MIN_ROTATION_LOW_RISK
        ]
      ) &&
    confidence >=
      Number(
        config[
          C.MIN_CONFIDENCE_LOW_RISK
        ]
      );

  if (lowRiskEvidence) {
    return {
      level:
        CYP_BP_VIABLE_COST_V33.RISK.LOW,
      utilization: utilization,
      reason:
        'La oferta se mantiene con holgura bajo el costo viable y posee respaldo suficiente de rotación y confianza histórica.'
    };
  }

  return {
    level:
      CYP_BP_VIABLE_COST_V33.RISK.MEDIUM,
    utilization: utilization,
    reason:
      'La oferta cabe dentro del costo viable, pero está cerca del techo o la evidencia histórica todavía no alcanza los umbrales de riesgo bajo.'
  };
}



function purchaseIntelligenceEnsurePermissionV34_() {
  const permission = normalizeHeader_(
    CYP_PURCHASE_INTELLIGENCE_V34.PERMISSION
  );

  const exists = readSheetObjects_(CYP.SHEETS.PERMISSIONS)
    .some(function(row) {
      return normalizeHeader_(
        firstValue_(row, ['PERMISO'], '')
      ) === permission;
    });

  if (!exists) {
    inventoryBpAppendByHeadersV2_(
      CYP.SHEETS.PERMISSIONS,
      {
        PERMISO: CYP_PURCHASE_INTELLIGENCE_V34.PERMISSION,
        VENDEDOR: false,
        LIDER: false,
        ADMIN: true
      }
    );
  }

  return true;
}



function purchaseIntelligenceConfigDefinitionsV34_() {
  const C = CYP_PURCHASE_INTELLIGENCE_V34.CONFIG;
  const D = CYP_PURCHASE_INTELLIGENCE_V34.DEFAULTS;

  return [
    [C.COVERAGE_DAYS, D.COVERAGE_DAYS, 'Días adicionales de cobertura objetivo para compra.'],
    [C.DEFAULT_LEAD_TIME_DAYS, D.DEFAULT_LEAD_TIME_DAYS, 'Lead time usado cuando no existe histórico suficiente.'],
    [C.MIN_PROFITABILITY, D.MIN_PROFITABILITY, 'Rentabilidad histórica mínima para compra normal.'],
    [C.SLOW_ROTATION_THRESHOLD, D.SLOW_ROTATION_THRESHOLD, 'Rotación igual o inferior considerada lenta para liquidación sin ventas.'],
    [C.BUY_LESS_FACTOR, D.BUY_LESS_FACTOR, 'Factor aplicado a cantidad base cuando corresponde COMPRAR_MENOS.'],
    [C.MAX_VIABLE_COST_UTILIZATION, D.MAX_VIABLE_COST_UTILIZATION, 'Utilización máxima oferta/costo viable antes de COMPRAR_MENOS.'],
    [C.WEEKLY_GENERATION_HOUR, D.WEEKLY_GENERATION_HOUR, 'Hora local dominical para generar borradores semanales de reabastecimiento (0-23).']
  ];
}



function purchaseIntelligenceConfigRowV34_(key) {
  const normalized = normalizeHeader_(key);

  return readSheetObjects_(CYP.SHEETS.BP_CONFIG)
    .find(function(row) {
      return normalizeHeader_(
        firstValue_(row, ['CONFIG_KEY'], '')
      ) === normalized;
    }) || null;
}



function purchaseIntelligenceEnsureConfigV34_() {
  purchaseIntelligenceConfigDefinitionsV34_()
    .forEach(function(definition) {
      if (purchaseIntelligenceConfigRowV34_(definition[0])) return;

      inventoryBpAppendByHeadersV2_(
        CYP.SHEETS.BP_CONFIG,
        {
          CONFIG_ID: 'BP-CFG-' + definition[0],
          CONFIG_KEY: definition[0],
          CONFIG_VALUE: definition[1],
          DATA_TYPE: 'NUMBER',
          DESCRIPTION: definition[2],
          ACTIVE: true,
          UPDATED_AT: inventoryBpNowV2_(),
          UPDATED_BY: 'SYSTEM'
        }
      );
    });

  return true;
}



function purchaseIntelligenceStockV34_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  return readSheetObjects_(CYP.SHEETS.INVENTORY_STOCK)
    .filter(function(row) {
      return String(
        firstValue_(row, ['PRODUCTO_ID'], '')
      ).trim().toUpperCase() === id;
    })
    .reduce(function(acc, row) {
      acc.physical += Number(
        firstValue_(row, ['STOCK_FISICO'], 0)
      );
      acc.reserved += Number(
        firstValue_(row, ['STOCK_RESERVADO'], 0)
      );
      acc.available += Number(
        firstValue_(row, ['STOCK_DISPONIBLE'], 0)
      );
      acc.inTransit += Number(
        firstValue_(row, ['STOCK_EN_TRANSITO'], 0)
      );
      return acc;
    }, {
      physical: 0,
      reserved: 0,
      available: 0,
      inTransit: 0
    });
}



function purchaseIntelligenceSales30V34_(productId) {
  const id = String(productId || '').trim().toUpperCase();
  const end = bpCycleTodayV28_();
  const start = bpCycleAddDaysV28_(end, -29);

  let units = 0;
  let revenue = 0;
  let profit = 0;
  const sales = {};

  bpTrackingRowsV27_()
    .forEach(function(row) {
      const rowProductId = String(
        firstValue_(row, ['PRODUCT_ID'], '')
      ).trim().toUpperCase();

      if (rowProductId !== id) return;

      const saleDate =
        bpCycleNormalizeSheetDateV28_(
          firstValue_(row, ['SALE_DATE'], '')
        );

      if (
        !saleDate ||
        saleDate < start ||
        saleDate > end
      ) {
        return;
      }

      const saleId = String(
        firstValue_(row, ['SALE_ID'], '')
      ).trim().toUpperCase();

      const quantity =
        Number(
          firstValue_(
            row,
            ['QUANTITY', 'CANTIDAD'],
            1
          )
        ) || 1;

      const salePrice =
        Number(
          firstValue_(
            row,
            ['SALE_PRICE'],
            0
          )
        );

      units += quantity;
      revenue += salePrice * quantity;
      profit += Number(
        firstValue_(
          row,
          ['PROFIT_AMOUNT'],
          0
        )
      );

      if (saleId) sales[saleId] = true;
    });

  return {
    startDate: start,
    endDate: end,
    units: units,
    transactionCount:
      Object.keys(sales).length,
    revenue: revenue,
    profit: profit,
    profitability:
      revenue > 0
        ? profit / revenue
        : 0
  };
}



function purchaseIntelligenceLatestCycleV34_(productId) {
  const id = String(productId || '').trim().toUpperCase();

  const rows = bpCycleRowsV28_()
    .filter(function(row) {
      return String(
        firstValue_(row, ['PRODUCT_ID'], '')
      ).trim().toUpperCase() === id;
    })
    .sort(function(a, b) {
      const aEnd =
        bpCycleNormalizeSheetDateV28_(
          firstValue_(a, ['END_DATE'], '')
        );

      const bEnd =
        bpCycleNormalizeSheetDateV28_(
          firstValue_(b, ['END_DATE'], '')
        );

      return bEnd.localeCompare(aEnd);
    });

  return rows.length ? rows[0] : null;
}



function purchaseIntelligenceLatestSupplierCostV34_(
  productId,
  supplierId
) {
  const product = String(productId || '').trim().toUpperCase();
  const supplier = String(supplierId || '').trim().toUpperCase();

  const purchaseMap = {};

  inventoryPurchaseRowsV15_()
    .forEach(function(row) {
      const purchaseId = String(
        firstValue_(row, ['COMPRA_ID'], '')
      ).trim().toUpperCase();

      if (!purchaseId) return;

      purchaseMap[purchaseId] = {
        supplierId: String(
          firstValue_(row, ['PROVEEDOR_ID'], '')
        ).trim().toUpperCase(),
        purchaseDate:
          bpCycleNormalizeSheetDateV28_(
            firstValue_(row, ['FECHA_COMPRA'], '')
          )
      };
    });

  const candidates =
    inventoryPurchaseDetailRowsV15_()
      .map(function(row) {
        const rowProduct = String(
          firstValue_(row, ['PRODUCTO_ID'], '')
        ).trim().toUpperCase();

        if (rowProduct !== product) return null;

        const purchaseId = String(
          firstValue_(row, ['COMPRA_ID'], '')
        ).trim().toUpperCase();

        const purchase = purchaseMap[purchaseId];

        if (!purchase) return null;

        if (
          supplier &&
          purchase.supplierId !== supplier
        ) {
          return null;
        }

        return {
          purchaseId: purchaseId,
          supplierId: purchase.supplierId,
          purchaseDate: purchase.purchaseDate,
          unitCost: Number(
            firstValue_(row, ['COSTO_UNITARIO'], 0)
          )
        };
      })
      .filter(Boolean)
      .sort(function(a, b) {
        return b.purchaseDate.localeCompare(a.purchaseDate);
      });

  return candidates.length
    ? candidates[0]
    : null;
}



function purchaseIntelligenceLatestViableCostV34_(
  productId
) {
  const id = String(productId || '').trim().toUpperCase();

  const rows =
    bpCostSimulationRowsV32_()
      .filter(function(row) {
        return (
          String(
            firstValue_(
              row,
              ['PRODUCT_ID'],
              ''
            )
          ).trim().toUpperCase() === id &&
          Number(
            firstValue_(
              row,
              ['VIABLE_COST'],
              0
            )
          ) > 0
        );
      })
      .sort(function(a, b) {
        return String(
          firstValue_(b, ['CREATED_AT'], '')
        ).localeCompare(
          String(
            firstValue_(a, ['CREATED_AT'], '')
          )
        );
      });

  if (!rows.length) return null;

  return {
    simulationId: String(
      firstValue_(
        rows[0],
        ['SIMULATION_ID'],
        ''
      )
    ).trim(),
    viableCost: Number(
      firstValue_(
        rows[0],
        ['VIABLE_COST'],
        0
      )
    ),
    supplierOffer: Number(
      firstValue_(
        rows[0],
        ['PROPOSED_COST'],
        0
      )
    ),
    riskLevel: normalizeHeader_(
      firstValue_(
        rows[0],
        ['RISK_LEVEL'],
        ''
      )
    )
  };
}



function purchaseIntelligenceLeadTimeV34_(
  productId,
  supplierId,
  fallbackDays
) {
  const product = String(productId || '').trim().toUpperCase();
  const supplier = String(supplierId || '').trim().toUpperCase();

  const purchases = {};

  inventoryPurchaseRowsV15_()
    .forEach(function(row) {
      const purchaseId = String(
        firstValue_(row, ['COMPRA_ID'], '')
      ).trim().toUpperCase();

      if (!purchaseId) return;

      const rowSupplier = String(
        firstValue_(row, ['PROVEEDOR_ID'], '')
      ).trim().toUpperCase();

      if (
        supplier &&
        rowSupplier !== supplier
      ) {
        return;
      }

      purchases[purchaseId] = {
        supplierId: rowSupplier,
        purchaseDate:
          bpCycleNormalizeSheetDateV28_(
            firstValue_(row, ['FECHA_COMPRA'], '')
          )
      };
    });

  const relevantPurchases = {};

  inventoryPurchaseDetailRowsV15_()
    .forEach(function(row) {
      const rowProduct = String(
        firstValue_(row, ['PRODUCTO_ID'], '')
      ).trim().toUpperCase();

      if (rowProduct !== product) return;

      const purchaseId = String(
        firstValue_(row, ['COMPRA_ID'], '')
      ).trim().toUpperCase();

      if (purchases[purchaseId]) {
        relevantPurchases[purchaseId] = true;
      }
    });

  const receiptById = {};

  inventoryReceiptRowsV16_()
    .forEach(function(row) {
      const receiptId = String(
        firstValue_(row, ['RECEPCION_ID'], '')
      ).trim().toUpperCase();

      if (!receiptId) return;

      receiptById[receiptId] = {
        purchaseId: String(
          firstValue_(row, ['COMPRA_ID'], '')
        ).trim().toUpperCase(),
        receiptDate:
          bpCycleNormalizeSheetDateV28_(
            firstValue_(row, ['FECHA_RECEPCION'], '')
          )
      };
    });

  const samples = [];

  inventoryReceiptDetailRowsV16_()
    .forEach(function(row) {
      const rowProduct = String(
        firstValue_(row, ['PRODUCTO_ID'], '')
      ).trim().toUpperCase();

      if (rowProduct !== product) return;

      const receiptId = String(
        firstValue_(row, ['RECEPCION_ID'], '')
      ).trim().toUpperCase();

      const receipt = receiptById[receiptId];

      if (
        !receipt ||
        !relevantPurchases[receipt.purchaseId]
      ) {
        return;
      }

      const purchase =
        purchases[receipt.purchaseId];

      if (
        !purchase ||
        !purchase.purchaseDate ||
        !receipt.receiptDate
      ) {
        return;
      }

      const start =
        bpCycleDateObjectV28_(
          purchase.purchaseDate
        );

      const end =
        bpCycleDateObjectV28_(
          receipt.receiptDate
        );

      const days =
        Math.max(
          0,
          Math.round(
            (
              end.getTime() -
              start.getTime()
            ) /
            (24 * 60 * 60 * 1000)
          )
        );

      samples.push(days);
    });

  if (!samples.length) {
    return {
      days: Number(fallbackDays),
      source: 'CONFIG_FALLBACK',
      sampleCount: 0
    };
  }

  const average =
    samples.reduce(function(sum, value) {
      return sum + value;
    }, 0) / samples.length;

  return {
    days:
      Math.round(
        (average + Number.EPSILON) * 100
      ) / 100,
    source: 'HISTORICO_COMPRA_RECEPCION',
    sampleCount: samples.length
  };
}



function purchaseIntelligenceDecisionV34_(context, config) {
  const C = CYP_PURCHASE_INTELLIGENCE_V34.CONFIG;
  const A = CYP_PURCHASE_INTELLIGENCE_V34.ACTION;

  const stockAvailable =
    Number(context.stock.available || 0);

  const sales30 =
    Number(context.sales30.units || 0);

  const rotation =
    Number(context.rotationRate || 0);

  const profitability =
    Number(context.profitability || 0);

  const supplierCost =
    Number(context.supplierCost || 0);

  const viableCost =
    Number(context.viableCost || 0);

  const leadTime =
    Number(context.leadTime.days || 0);

  const dailyVelocity =
    sales30 / 30;

  const coverageDays =
    dailyVelocity > 0
      ? stockAvailable / dailyVelocity
      : null;

  const demandTarget =
    dailyVelocity *
    (
      leadTime +
      Number(config[C.COVERAGE_DAYS])
    );

  const baseSuggestedQty =
    Math.max(
      0,
      Math.ceil(
        demandTarget -
        stockAvailable -
        Number(context.stock.inTransit || 0)
      )
    );

  const viableUtilization =
    viableCost > 0
      ? supplierCost / viableCost
      : null;

  let action = A.DO_NOT_BUY;
  let suggestedQty = 0;
  let reason =
    'La cobertura actual no requiere una nueva compra.';

  if (
    stockAvailable > 0 &&
    sales30 === 0 &&
    rotation <=
      Number(
        config[C.SLOW_ROTATION_THRESHOLD]
      )
  ) {
    action = A.LIQUIDATE;
    suggestedQty = 0;
    reason =
      'Existe stock sin ventas en 30 días y rotación lenta; no conviene reponer y debe evaluarse liquidación.';
  } else if (
    viableCost > 0 &&
    supplierCost > viableCost
  ) {
    action = A.DO_NOT_BUY;
    suggestedQty = 0;
    reason =
      'El costo proveedor supera el costo máximo viable calculado.';
  } else if (
    baseSuggestedQty <= 0
  ) {
    action = A.DO_NOT_BUY;
    suggestedQty = 0;
    reason =
      'El stock disponible y en tránsito cubre la demanda objetivo.';
  } else if (
    profitability <
      Number(config[C.MIN_PROFITABILITY]) ||
    (
      viableUtilization !== null &&
      viableUtilization >
        Number(
          config[
            C.MAX_VIABLE_COST_UTILIZATION
          ]
        )
    )
  ) {
    action = A.BUY_LESS;
    suggestedQty = Math.max(
      1,
      Math.ceil(
        baseSuggestedQty *
        Number(
          config[C.BUY_LESS_FACTOR]
        )
      )
    );
    reason =
      'Existe necesidad de reposición, pero la rentabilidad o la utilización del costo viable aconseja reducir la compra.';
  } else if (
    coverageDays !== null &&
    coverageDays <= leadTime
  ) {
    action = A.PRIORITY_REPLENISH;
    suggestedQty = baseSuggestedQty;
    reason =
      'La cobertura disponible es igual o menor al lead time y la operación comercial permite reponer.';
  } else {
    action = A.REPLENISH;
    suggestedQty = baseSuggestedQty;
    reason =
      'Existe necesidad de reposición y las condiciones comerciales permanecen aceptables.';
  }

  return {
    action: action,
    suggestedQuantity: suggestedQty,
    baseSuggestedQuantity: baseSuggestedQty,
    dailyVelocity: dailyVelocity,
    coverageDays: coverageDays,
    targetDemandUnits: demandTarget,
    viableCostUtilization: viableUtilization,
    reason: reason
  };
}



function purchaseIntelligenceIsoWeekV34_(dateText) {
  const value = bpCycleDateV28_(dateText, 'FECHA_CORTE');
  const parts = value.split('-').map(Number);
  const d = new Date(Date.UTC(parts[0], parts[1] - 1, parts[2]));
  const day = d.getUTCDay() || 7;

  d.setUTCDate(d.getUTCDate() + 4 - day);

  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const week = Math.ceil(
    (
      (
        d.getTime() -
        yearStart.getTime()
      ) /
      86400000 +
      1
    ) /
    7
  );

  return {
    isoYear: d.getUTCFullYear(),
    isoWeek: week,
    key:
      String(d.getUTCFullYear()) +
      '-W' +
      String(week).padStart(2, '0')
  };
}



function purchaseIntelligenceWeeklyReferenceV34_(dateText) {
  const week = purchaseIntelligenceIsoWeekV34_(dateText);

  return (
    'REABASTECIMIENTO_SEMANAL_' +
    week.key
  );
}



function purchaseIntelligenceScheduledAdminV34_() {
  const candidates = getUsers_()
    .filter(function(user) {
      return (
        user.active === true &&
        user.role === CYP_ROLES.ADMIN &&
        hasPermission_(
          user.userId,
          CYP_PURCHASE_INTELLIGENCE_V34.PERMISSION
        ) &&
        hasPermission_(
          user.userId,
          CYP_INVENTORY_PURCHASES_V15.PERMISSION
        )
      );
    })
    .sort(function(a, b) {
      return a.userId.localeCompare(b.userId);
    });

  if (!candidates.length) {
    throw new Error(
      'No existe un ADMIN activo con permisos de inteligencia y compras para ejecutar el corte semanal.'
    );
  }

  return candidates[0];
}



function purchaseIntelligenceExistingWeeklyDraftV34_(
  supplierId,
  weeklyReference
) {
  const supplier = String(
    supplierId || ''
  ).trim().toUpperCase();

  const reference = String(
    weeklyReference || ''
  ).trim().toUpperCase();

  return inventoryPurchaseRowsV15_()
    .find(function(row) {
      return (
        String(
          firstValue_(
            row,
            ['PROVEEDOR_ID'],
            ''
          )
        ).trim().toUpperCase() === supplier &&
        String(
          firstValue_(
            row,
            ['REFERENCIA_PROVEEDOR'],
            ''
          )
        ).trim().toUpperCase() === reference
      );
    }) || null;
}

