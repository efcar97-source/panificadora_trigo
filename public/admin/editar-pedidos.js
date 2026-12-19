/* Modificar pedidos — complemento del panel.
 * Se carga DESPUÉS del script principal del panel (una línea script con src="editar-pedidos.js").
 * Usa lo que ya existe en el panel: db, $, esc, money, toast, ORDERS, loadOrders. */
(() => {
  const st = document.createElement('style');
  st.textContent = `
  #eo{position:fixed;inset:0;background:rgba(30,16,6,.55);display:none;z-index:60;align-items:center;justify-content:center;padding:12px}
  #eo.on{display:flex}
  #eo .eb{background:#fff;border-radius:16px;max-width:760px;width:100%;max-height:92vh;overflow:auto;padding:18px}
  #eo h2{font:700 18px Fraunces,Georgia,serif;color:var(--dark);margin-bottom:10px}
  #eo .tot{margin:12px 0;font-size:15px;text-align:right}
  #eo .row{display:flex;gap:8px;justify-content:flex-end;flex-wrap:wrap}
  #eo .hint{color:var(--mut);font-size:12px;margin-top:6px}
  @media print{#eo{display:none!important}}`;
  document.head.appendChild(st);

  const ov = document.createElement('div');
  ov.id = 'eo';
  ov.innerHTML = '<div class="eb"><h2 id="eoT"></h2><div id="eoB"></div></div>';
  document.body.appendChild(ov);

  let S = null; // { o, prods, lines: [{ line_no, key, name, qty, price, q0, p0 }] }

  // Agrega el botón "Modificar" junto a "Imprimir ticket" en cada pedido
  function inject() {
    document.querySelectorAll('#view button[data-tk]').forEach(b => {
      if (b.parentElement.querySelector('[data-edit]')) return;
      const e = document.createElement('button');
      e.className = 'btn'; e.dataset.edit = b.dataset.tk; e.textContent = 'Modificar';
      b.parentElement.insertBefore(e, b);
    });
  }
  new MutationObserver(inject).observe($('view'), { childList: true, subtree: true });
  inject();

  $('view').addEventListener('click', e => {
    const b = e.target.closest('[data-edit]'); if (b) openEdit(+b.dataset.edit);
  });

  async function openEdit(n) {
    const o = ORDERS.find(x => +x.order_no === n); if (!o) return;
    if (o.status === 'cancelado') return toast('Un pedido cancelado no se puede modificar', 'err');
    const [it, pr] = await Promise.all([
      db.from('order_items').select('line_no,product_key,product_name,qty,unit_price').eq('order_no', n).order('line_no'),
      db.from('products').select('key,name,price,discounted_price,available').order('sort_order')
    ]);
    if (it.error) return toast(it.error.message, 'err');
    S = { o, prods: pr.data || [], lines: it.data.map(i => ({ line_no: i.line_no, key: i.product_key, name: i.product_name,
      qty: i.qty, price: +i.unit_price, q0: i.qty, p0: +i.unit_price })) };
    draw(); ov.classList.add('on');
  }

  const total = () => S.lines.reduce((s, l) => s + l.qty * l.price, 0);
  const changed = () => S.lines.some(l => l.line_no == null || l.qty !== l.q0 || l.price !== l.p0);

  function draw() {
    const { o, lines, prods } = S;
    $('eoT').textContent = `Modificar pedido #${o.order_no} · ${o.customer_name}`;
    $('eoB').innerHTML = `<table><thead><tr><th>Producto</th><th class="r">Cant.</th><th class="r">Precio</th><th class="r">Importe</th><th></th></tr></thead><tbody>
      ${lines.map((l, i) => `<tr${l.qty === 0 ? ' style="opacity:.45"' : ''}>
        <td>${esc(l.name)}${l.line_no == null ? ' <small style="color:var(--ok)">(agregado)</small>' : ''}${l.qty === 0 ? ' <small style="color:#b3261e">(se quitará)</small>' : ''}</td>
        <td class="r"><input class="pe" data-i="${i}" data-f="qty" type="number" min="0" max="5000" step="1" value="${l.qty}"></td>
        <td class="r"><input class="pe" data-i="${i}" data-f="price" type="number" min="0" step="0.5" value="${l.price}"></td>
        <td class="r"><b>${money(l.qty * l.price)}</b></td>
        <td><button class="btn" data-rm="${i}" title="Quitar producto">×</button></td></tr>`).join('')}</tbody></table>
      <p class="hint">Cantidad en 0 = quitar el producto del pedido. El importe y el total se recalculan solos.</p>
      <div class="tools" style="margin-top:10px">
        <input class="fld" id="eoQ" list="eoL" placeholder="Agregar producto (nombre o código)…" style="flex:1;min-width:200px">
        <datalist id="eoL">${prods.map(p => `<option value="${esc(p.name)}">${esc(p.key)}${p.available ? '' : ' · oculto'}</option>`).join('')}</datalist>
        <input class="pe" id="eoN" type="number" min="1" step="1" value="1" title="Piezas">
        <button class="btn" id="eoA">Agregar</button>
      </div>
      <input class="fld" id="eoNote" style="width:100%;margin-top:8px" placeholder="Motivo (opcional): faltaron piezas, se envió producto extra…">
      <div class="tot">Total anterior: ${money(o.total)} → <b>Nuevo total: ${money(total())}</b></div>
      <div class="row"><button class="btn" id="eoC">Cancelar</button><button class="btn main" id="eoS">Guardar cambios</button></div>`;
  }

  ov.addEventListener('change', e => {
    const i = e.target.closest('[data-i]'); if (!i) return;
    const l = S.lines[+i.dataset.i], f = i.dataset.f, v = parseFloat(i.value);
    if (f === 'qty') l.qty = Number.isFinite(v) ? Math.max(0, Math.min(5000, Math.floor(v))) : l.q0;
    else l.price = Number.isFinite(v) ? Math.max(0, v) : l.p0;
    const note = $('eoNote') ? $('eoNote').value : ''; draw(); $('eoNote').value = note;
  });

  ov.addEventListener('click', async e => {
    if (e.target === ov || e.target.closest('#eoC')) return ov.classList.remove('on');
    const rm = e.target.closest('[data-rm]');
    if (rm) {
      const i = +rm.dataset.rm, l = S.lines[i];
      if (l.line_no == null) S.lines.splice(i, 1); else l.qty = 0;
      const note = $('eoNote').value; draw(); $('eoNote').value = note; return;
    }
    if (e.target.closest('#eoA')) {
      const q = $('eoQ').value.trim().toLowerCase(), n = Math.floor(+$('eoN').value);
      const p = S.prods.find(x => x.name.toLowerCase() === q || x.key.toLowerCase() === q);
      if (!p) return toast('Elige un producto de la lista', 'err');
      if (!(n >= 1)) return toast('Escribe cuántas piezas', 'err');
      const ex = S.lines.find(l => l.line_no == null && l.key === p.key);
      if (ex) ex.qty += n; else S.lines.push({ line_no: null, key: p.key, name: p.name, qty: n, price: +p.discounted_price || +p.price, q0: 0, p0: 0 });
      const note = $('eoNote').value; draw(); $('eoNote').value = note; return;
    }
    if (e.target.closest('#eoS')) {
      if (!changed()) return toast('No hay cambios que guardar', 'err');
      if (!S.lines.some(l => l.qty > 0)) return toast('El pedido no puede quedar sin productos. Para anularlo, cámbialo a cancelado.', 'err');
      const b = $('eoS'); b.disabled = true; b.textContent = 'Guardando…';
      const items = S.lines.map(l => l.line_no != null ? { line_no: l.line_no, qty: l.qty, price: l.price } : { key: l.key, qty: l.qty, price: l.price });
      const { error } = await db.rpc('update_order', { p_order_no: S.o.order_no, p_items: items, p_note: $('eoNote').value.trim() });
      if (error) { b.disabled = false; b.textContent = 'Guardar cambios'; return toast(error.message, 'err'); }
      ov.classList.remove('on'); toast('Pedido actualizado', 'ok'); loadOrders();
    }
  });
})();
