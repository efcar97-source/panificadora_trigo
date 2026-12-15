/**
 * PANIFICADORA TRIGO — Backend v2
 *
 * Cambios respecto a la versión anterior:
 *  1. Productos en caché (120 s): la tienda y cada pedido ya no releen toda la hoja.
 *  2. Los pedidos escriben DIRECTO en la hoja "Detalle" (una fila por producto),
 *     con el mismo formato que usan tus scripts de tickets y consultas.
 *  3. La fecha de Orders se guarda como fecha real (ya no texto "dd-MM-yyyy").
 *  4. Clientes: se busca por los últimos 10 dígitos del teléfono (sin duplicados 52...).
 *  5. ?action=seasonal ahora sí responde (antes nunca se llamaba).
 *  6. SiguienteOrderNo ya no se expone al navegador.
 *  7. Config se lee una sola vez por pedido.
 *
 * Las hojas Orders, Customers, Config, Products y Detalle conservan sus columnas.
 */

const SPREADSHEET_ID = '11MxGUEJf9o_cITDFfPDyNQpq9lKbxTSG7EOQoiCOkK0';

const SHEET_PRODUCTS = 'Products';
const SHEET_ORDERS = 'Orders';
const SHEET_CUSTOMERS = 'Customers';
const SHEET_CONFIG = 'Config';
const SHEET_DETALLE = 'Detalle';

const CACHE_PRODUCTS_KEY = 'products_v2';
const CACHE_SECONDS = 120;

let SS_ = null;
function ss_() {
  if (!SS_) SS_ = SpreadsheetApp.openById(SPREADSHEET_ID);
  return SS_;
}

function sheet_(name) {
  const sh = ss_().getSheetByName(name);
  if (!sh) throw new Error('No existe el tab "' + name + '". Revisa el nombre exacto.');
  return sh;
}

/* ---------------- Config helpers ---------------- */

function getConfig_() {
  const sh = sheet_(SHEET_CONFIG);
  const data = sh.getDataRange().getValues();
  const cfg = {};
  for (let i = 1; i < data.length; i++) {
    if (data[i][0]) cfg[data[i][0]] = data[i][1];
  }
  return cfg;
}

// Config que sí puede ver el navegador (sin el contador de folios)
function publicConfig_() {
  const cfg = getConfig_();
  delete cfg['SiguienteOrderNo'];
  return cfg;
}

function setConfigValue_(key, value) {
  const sh = sheet_(SHEET_CONFIG);
  const data = sh.getDataRange().getValues();
  for (let i = 1; i < data.length; i++) {
    if (data[i][0] === key) {
      sh.getRange(i + 1, 2).setValue(value);
      return;
    }
  }
  sh.appendRow([key, value]);
}

/* ---------------- Web entry points ---------------- */

function doGet(e) {
  const action = (e && e.parameter && e.parameter.action) || '';
  try {
    if (action === 'products') {
      return jsonOut_({ ok: true, products: getProducts_(), config: publicConfig_() });
    }
    if (action === 'seasonal') {
      return jsonOut_(seasonalPayload_());
    }
  } catch (err) {
    return jsonOut_({ ok: false, error: err.message });
  }
  return jsonOut_({ ok: true, message: 'API de Panificadora Trigo activa. Usa ?action=products' });
}

function doPost(e) {
  try {
    const body = JSON.parse(e.postData.contents);
    if (body.action === 'placeOrder') {
      const result = placeOrder_(body.order);
      return jsonOut_({ ok: true, order: result });
    }
    return jsonOut_({ ok: false, error: 'Acción desconocida' });
  } catch (err) {
    return jsonOut_({ ok: false, error: err.message });
  }
}

function jsonOut_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}

/* ---------------- Utilidades ---------------- */

// Misma normalización que usan los scripts de Detalle (minúsculas, sin acentos)
function normalizar_(t) {
  return String(t).toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
}

// Últimos 10 dígitos: iguala "522228242106" con "2228242106"
function last10_(p) {
  return String(p || '').replace(/\D/g, '').slice(-10);
}

/* ---------------- Products (con caché) ---------------- */

function pickCol_(idx, names, fallback) {
  for (let i = 0; i < names.length; i++) {
    if (idx[names[i]] !== undefined) return idx[names[i]];
  }
  return fallback;
}

function getProducts_() {
  const cache = CacheService.getScriptCache();
  const hit = cache.get(CACHE_PRODUCTS_KEY);
  if (hit) {
    try { return JSON.parse(hit); } catch (e) { /* si falla, relee la hoja */ }
  }
  const out = readProducts_();
  try {
    cache.put(CACHE_PRODUCTS_KEY, JSON.stringify(out), CACHE_SECONDS);
  } catch (e) {
    // Si excede el límite de caché (100 KB) simplemente no se guarda
  }
  return out;
}

// Ejecútala a mano si cambias precios y quieres verlos al instante
function limpiarCache() {
  CacheService.getScriptCache().remove(CACHE_PRODUCTS_KEY);
}

function readProducts_() {
  const sh = sheet_(SHEET_PRODUCTS);
  const range = sh.getDataRange();
  const values = range.getValues();
  const formulas = range.getFormulas();
  const headers = values[0];
  const idx = {};
  headers.forEach((h, i) => (idx[h] = i));

  const colSize = pickCol_(idx, ['Tamaño', 'Tamano', 'Size'], 4);   // columna E
  const colTag  = pickCol_(idx, ['Etiqueta', 'Tag', 'Label'], 5);   // columna F

  const out = [];
  for (let r = 1; r < values.length; r++) {
    const row = values[r];
    const status = row[idx['Availability']];
    if (status !== 'Show') continue;

    let imageUrl = '';
    const formula = formulas[r][idx['Thumbnail']] || '';
    if (formula) {
      const match = formula.match(/=IMAGE\s*\(\s*["']([^"']+)["']\s*\)/i);
      if (match && match[1]) {
        imageUrl = match[1];
      }
    }
    if (!imageUrl && row[idx['Thumbnail']]) {
      imageUrl = String(row[idx['Thumbnail']]);
    }

    out.push({
      key: String(row[idx['Key']] || ''),
      name: row[idx['Name']] || 'Producto sin nombre',
      category: row[idx['Category']] || 'Otros',
      price: Number(row[idx['Price']]) || 0,
      discountedPrice: row[idx['DiscountedPrice']] ? Number(row[idx['DiscountedPrice']]) : null,
      stock: row[idx['Stock']],
      imageUrl: imageUrl,
      size: String(row[colSize] || '').trim(),
      tag: String(row[colTag] || '').trim()
    });
  }
  return out;
}

/* ---------------- Pedidos ---------------- */

/**
 * order = {
 *   name, phone, email, address, paymentMethod, shippingMethod, zipCode,
 *   items: [{key, qty}]   // nombre y precio se toman SIEMPRE de la hoja Products
 * }
 */
function placeOrder_(order) {
  if (!order || !order.items || !order.items.length) {
    throw new Error('El pedido no tiene productos.');
  }

  const byKey = {};
  const byName = {};
  getProducts_().forEach(p => {
    byKey[String(p.key)] = p;
    byName[p.name] = p;
  });

  const items = order.items.map(it => {
    const p = byKey[String(it.key)] || byName[it.name];
    if (!p) throw new Error('Producto no disponible: ' + (it.name || it.key));
    const qty = Math.floor(Number(it.qty));
    if (!(qty > 0)) throw new Error('Cantidad inválida para ' + p.name);
    return { key: p.key, name: p.name, qty: qty, price: p.discountedPrice || p.price };
  });

  const lock = LockService.getScriptLock();
  try {
    lock.waitLock(10000);
  } catch (e) {
    throw new Error('El sistema está ocupado procesando otro pedido, por favor intenta de nuevo en unos segundos.');
  }

  try {
    const cfg = getConfig_();                                   // una sola lectura
    const orderNo = Number(cfg['SiguienteOrderNo']) || 10001;
    setConfigValue_('SiguienteOrderNo', orderNo + 1);

    const now = new Date();
    const tz = Session.getScriptTimeZone();
    const dateStr = Utilities.formatDate(now, tz, 'dd-MM-yyyy');
    const day = new Date(now.getFullYear(), now.getMonth(), now.getDate()); // medianoche, fecha real

    const itemsText = items.map(it => it.qty + ' x ' + it.name).join('\n');
    const total = items.reduce((s, it) => s + it.qty * it.price, 0);

    // 1) Orders (mismas 12 columnas de siempre)
    const shOrders = sheet_(SHEET_ORDERS);
    shOrders.appendRow([
      orderNo,
      day,
      order.name || '',
      order.email || '',
      order.phone || '',
      order.paymentMethod || '',
      '',
      order.shippingMethod || '',
      order.address || '',
      order.zipCode || '',
      itemsText,
      total
    ]);
    shOrders.getRange(shOrders.getLastRow(), 2).setNumberFormat('dd/MM/yyyy');

    // 2) Detalle en vivo (si falla, el pedido NO se pierde: ya quedó en Orders)
    appendDetalle_(day, orderNo, order.name || '', items);

    // 3) Cliente
    upsertCustomer_(order, total, dateStr);

    return {
      orderNo: orderNo,
      date: dateStr,
      items: items,
      total: total,
      name: order.name || '',
      phone: order.phone || '',
      address: order.address || '',
      paymentMethod: order.paymentMethod || '',
      ticketText: buildTicketText_(cfg, orderNo, dateStr, order.name, items, total)
    };
  } finally {
    lock.releaseLock();
  }
}

/**
 * Una fila por producto, en el formato de tu hoja Detalle:
 * Fecha | Order No | Folio | Name | Artículo | Precio | Cantidad | Total | Hash
 */
function appendDetalle_(day, orderNo, customerName, items) {
  try {
    const sh = sheet_(SHEET_DETALLE);
    const rows = items.map((it, i) => [
      day,
      orderNo,
      orderNo + '-' + (i + 1),
      customerName,
      it.key,
      it.price,
      it.qty,
      it.qty * it.price,
      day.getTime() + '|' + orderNo + '|' + normalizar_(it.name) + '|' + it.qty
    ]);
    sh.getRange(sh.getLastRow() + 1, 1, rows.length, 9).setValues(rows);
  } catch (err) {
    console.error('No se pudo escribir en Detalle: ' + err.message);
  }
}

function upsertCustomer_(order, total, dateStr) {
  const key = last10_(order.phone);
  if (!key) return;
  const sh = sheet_(SHEET_CUSTOMERS);
  const data = sh.getDataRange().getValues();
  for (let i = 1; i < data.length; i++) {
    if (last10_(data[i][0]) === key) {
      const row = i + 1;
      sh.getRange(row, 5, 1, 3).setValues([[
        (Number(data[i][4]) || 0) + 1,
        (Number(data[i][5]) || 0) + total,
        dateStr
      ]]);
      if (order.name) sh.getRange(row, 2).setValue(order.name);
      if (order.email) sh.getRange(row, 3).setValue(order.email);
      if (order.address) sh.getRange(row, 4).setValue(order.address);
      return;
    }
  }
  sh.appendRow([order.phone, order.name || '', order.email || '', order.address || '', 1, total, dateStr]);
}

function buildTicketText_(cfg, orderNo, dateStr, customerName, items, total) {
  const lines = [];
  lines.push(cfg['NombreTienda'] || 'Panificadora Trigo');
  lines.push('Ticket #' + orderNo);
  lines.push(dateStr);
  lines.push('Cliente: ' + (customerName || ''));
  lines.push('--------------------------------');
  items.forEach(it => {
    lines.push(it.qty + ' x ' + it.name + '  $' + (it.qty * it.price).toFixed(2));
  });
  lines.push('--------------------------------');
  lines.push('TOTAL: $' + total.toFixed(2));
  lines.push('');
  lines.push('¡Gracias por tu compra!');
  return lines.join('\n');
}

/* ============================================================
   MENSAJE DE TEMPORADA
   Claves en Config: PromoActivo ("true"/"false"), PromoKeys ("86,88,87"),
   PromoTitulo, PromoSubtitulo
   ============================================================ */

function getPromoConfig_() {
  const cfg = getConfig_();
  return {
    activo: String(cfg['PromoActivo'] || '').toLowerCase() === 'true',
    keys: String(cfg['PromoKeys'] || '').split(',').map(k => k.trim()).filter(Boolean),
    titulo: cfg['PromoTitulo'] || '🌾 ¡Productos de temporada!',
    subtitulo: cfg['PromoSubtitulo'] || 'Pide nuestros productos especiales, disponibles por tiempo limitado.'
  };
}

function seasonalPayload_() {
  const promo = getPromoConfig_();
  let products = [];
  if (promo.activo && promo.keys.length) {
    products = getProducts_()
      .filter(p => promo.keys.indexOf(String(p.key)) !== -1)
      .map(p => ({
        key: p.key,
        name: p.name,
        price: p.discountedPrice || p.price,
        imageUrl: p.imageUrl
      }));
  }
  return {
    ok: true,
    activo: promo.activo,
    titulo: promo.titulo,
    subtitulo: promo.subtitulo,
    products: products
  };
}

// Uso interno desde el editor: setPromoConfig(true, '86,88,87', 'Título', 'Subtítulo')
function setPromoConfig(activo, keys, titulo, subtitulo) {
  setConfigValue_('PromoActivo', activo === true || String(activo).toLowerCase() === 'true' ? 'true' : 'false');
  if (keys !== undefined && keys !== null) setConfigValue_('PromoKeys', String(keys));
  if (titulo) setConfigValue_('PromoTitulo', titulo);
  if (subtitulo) setConfigValue_('PromoSubtitulo', subtitulo);
  limpiarCache();
}

/* ============================================================
   MANTENIMIENTO (ejecutar a mano, una sola vez)
   ============================================================ */

// Corrige los encabezados de Customers, que estaban corridos una columna.
function repararEncabezadosCustomers() {
  sheet_(SHEET_CUSTOMERS)
    .getRange(1, 1, 1, 7)
    .setValues([['Phone', 'Name', 'Email', 'Address', 'TotalOrders', 'TotalSpent', 'LastOrderDate']]);
}

// OPCIONAL: la columna I de Orders guarda la dirección pero se llama "Thumbnail".
// Si usas ese campo en Looker Studio, vuelve a mapearlo después de ejecutar esto.
function renombrarColumnaDireccionOrders() {
  sheet_(SHEET_ORDERS).getRange('I1').setValue('Address');
}
