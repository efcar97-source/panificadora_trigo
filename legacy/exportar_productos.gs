/**
 * Normaliza la pestaña "Products" SIN modificarla.
 *  - Convierte =IMAGE("https://...") en la URL pura
 *  - Limpia espacios, números y la disponibilidad (Show -> true)
 *  - Crea la pestaña "Products_normalizado"
 *  - Guarda products_normalizado.csv junto a esta hoja en Drive
 *
 * Cómo usarlo: Extensiones > Apps Script > pegar este archivo > Guardar >
 * elegir la función exportarProductosNormalizados > Ejecutar (acepta los permisos).
 */
function exportarProductosNormalizados() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  const src = ss.getSheetByName('Products');
  if (!src) throw new Error('No existe la pestaña "Products".');

  const range = src.getDataRange();
  const values = range.getValues();
  const formulas = range.getFormulas();
  const head = values[0].map(h => String(h).trim());

  const col = {
    name:   head.indexOf('Name'),
    cat:    head.indexOf('Category'),
    price:  head.indexOf('Price'),
    disc:   head.indexOf('Discounted Price'),
    weight: head.indexOf('Weight'),
    tag:    head.indexOf('Tag'),
    stock:  head.indexOf('Stock'),
    avail:  head.indexOf('Availability'),
    thumb:  head.indexOf('Thumbnail'),
    key:    head.indexOf('Key')
  };
  Object.keys(col).forEach(k => {
    if (col[k] < 0) throw new Error('No encuentro la columna: ' + k);
  });

  const num = v => {
    if (typeof v === 'number') return v;
    const n = parseFloat(String(v).replace(',', '.').replace(/[^0-9.\-]/g, ''));
    return isNaN(n) ? null : n;
  };

  const imageUrl = (formula, value) => {
    const f = String(formula || '');
    const m = f.match(/=IMAGE\s*\(\s*"([^"]+)"/i) || f.match(/=IMAGE\s*\(\s*'([^']+)'/i);
    if (m) return { url: m[1], note: '' };
    if (f) return { url: '', note: 'fórmula no reconocida: ' + f };
    const v = String(value || '').trim();
    if (/^https?:\/\//i.test(v)) return { url: v, note: '' };
    return { url: '', note: '' };
  };

  const header = ['key', 'name', 'category', 'price', 'discounted_price', 'size',
                  'tag', 'stock', 'image_url', 'available', 'sort_order', 'availability_original'];
  const rows = [header];
  const problems = [];
  const seenKeys = {};
  let conImagen = 0, conDescuento = 0, ocultos = 0;

  for (let r = 1; r < values.length; r++) {
    const v = values[r];
    const key = String(v[col.key]).trim();
    const name = String(v[col.name]).replace(/\s+/g, ' ').trim();
    if (!key && !name) continue;                       // fila vacía

    const fila = r + 1;
    if (!key)            problems.push('Fila ' + fila + ' (' + name + '): sin Key');
    if (seenKeys[key])   problems.push('Fila ' + fila + ' (' + name + '): Key ' + key + ' repetida con la fila ' + seenKeys[key]);
    seenKeys[key] = fila;

    const price = num(v[col.price]);
    if (!price) problems.push('Fila ' + fila + ' (' + name + '): precio vacío o 0');

    let disc = num(v[col.disc]);
    if (!disc) disc = '';
    else conDescuento++;

    const img = imageUrl(formulas[r][col.thumb], v[col.thumb]);
    if (img.note) problems.push('Fila ' + fila + ' (' + name + '): ' + img.note);
    if (img.url) conImagen++;

    const availOrig = String(v[col.avail]).trim();
    const available = availOrig.toLowerCase() === 'show';
    if (!available) ocultos++;

    const stockRaw = v[col.stock];
    const stock = (stockRaw === '' || stockRaw === null) ? '' : (num(stockRaw) === null ? '' : num(stockRaw));

    rows.push([
      key,
      name,
      String(v[col.cat]).trim() || 'Otros',
      price || 0,
      disc,
      String(v[col.weight]).trim(),
      String(v[col.tag]).trim(),
      stock,
      img.url,
      available,
      rows.length * 10,                                 // conserva el orden de la hoja
      availOrig
    ]);
  }

  // 1) Pestaña normalizada
  const out = ss.getSheetByName('Products_normalizado') || ss.insertSheet('Products_normalizado');
  out.clear();
  out.getRange(1, 1, rows.length, 1).setNumberFormat('@');   // key como texto
  out.getRange(1, 1, rows.length, header.length).setValues(rows);
  out.setFrozenRows(1);

  // 2) CSV en Drive (misma carpeta que esta hoja)
  const csv = rows.map(r => r.map(c => {
    const s = (c === null || c === undefined) ? '' : String(c);
    return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
  }).join(',')).join('\n');

  const parents = DriveApp.getFileById(ss.getId()).getParents();
  const folder = parents.hasNext() ? parents.next() : DriveApp.getRootFolder();
  const nombre = 'products_normalizado.csv';
  const previos = folder.getFilesByName(nombre);
  if (previos.hasNext()) previos.next().setContent(csv);
  else folder.createFile(nombre, csv, MimeType.CSV);

  const resumen =
    'Productos: ' + (rows.length - 1) +
    '\nCon imagen: ' + conImagen +
    '\nNo disponibles (se ocultan en la tienda): ' + ocultos +
    '\nCon precio de descuento: ' + conDescuento +
    '\nProblemas: ' + problems.length +
    (problems.length ? '\n\n' + problems.slice(0, 15).join('\n') : '');
  SpreadsheetApp.getUi().alert(resumen);
}
