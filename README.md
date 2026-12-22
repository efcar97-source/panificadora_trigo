# Panificadora Trigo — Tienda en línea v2

Tienda pública y panel de administración. **Firebase Hosting** sirve las páginas y **Supabase** (PostgreSQL) guarda los datos.

## Estructura

| Ruta | Qué es |
|---|---|
| `public/index.html` | Tienda pública (los clientes compran sin iniciar sesión; con sesión de cliente ven sus precios especiales) |
| `public/admin/index.html` | Panel: pedidos, producción y tickets, productos, clientes, listas de precios, usuarios y permisos |
| `public/admin/editar-pedidos.js` | Complemento del panel: botón **Modificar** en cada pedido (se carga con una línea `<script>` al final del panel) |
| `supabase/schema.sql` | Esquema completo de la base de datos de Supabase |
| `legacy/` | Apps Script de la tienda anterior y script de exportación de productos |
| `firebase.json`, `.firebaserc` | Configuración de Hosting (sitio `panificadora-trigo-nueva`, proyecto `panificadora-trigo`) |

## Cómo funciona

- La tienda lee `products` y `config` (lectura pública) y crea pedidos con la función SQL `place_order`: toma nombre y precio de la base de datos, aplica la lista de precios del cliente (identificado por su correo verificado), asigna el folio y actualiza al cliente.
- Pedidos, clientes y líneas de pedido solo los ve el personal con sesión y permiso por sección (`pedidos`, `produccion`, `productos`, `clientes`, `precios`, `costos`, `configuracion`, `usuarios`). Los permisos los aplica la base de datos (RLS), no solo la pantalla.
- Las modificaciones de pedidos pasan por `update_order`, que recalcula totales y guarda el antes y después en `order_edits`.
- Looker Studio se conecta con el usuario `looker_ro` al esquema `reporting` (solo lectura).
- La llave que aparece en el código es la clave pública `anon` de Supabase, pensada para ser pública. **Nunca** subas aquí la `service_role` ni contraseñas.

## Base de datos

`supabase/schema.sql` es el esquema **completo y actual** (tablas, seguridad por sección, funciones, vistas para Looker Studio, permisos y almacenamiento de fotos), generado desde el proyecto real. Sirve para reconstruir la base desde cero: Supabase → SQL Editor → pegar → Run. No incluye datos (productos, clientes, pedidos).

Cuando cambies algo directamente en Supabase, vuelve a exportar el esquema y actualiza este archivo.

## Probar en local

Extensión **Live Server** de VS Code sobre `public/index.html` o `public/admin/index.html`.

## Publicar

```
firebase deploy --only hosting
```
Sitio: https://panificadora-trigo-nueva.web.app — panel en `/admin/`.

En Supabase → Authentication → URL Configuration agrega la dirección del sitio (`https://panificadora-trigo-nueva.web.app/**`) y la de pruebas (`http://127.0.0.1:5500/**`, `http://localhost:5500/**`) en Redirect URLs.

## Pendiente

- Pantallas del panel: insumos y compras, recetas, gastos y vista de artículos con margen.
- Migrar pedidos y clientes históricos desde las hojas de Google.
- Pasar las imágenes de `cdn.store.link` a Supabase Storage.
- Al hacer oficial el sitio, quitar el bloque `X-Robots-Tag` de `firebase.json`.

