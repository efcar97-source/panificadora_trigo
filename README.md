# Panificadora Trigo — Tienda en línea v2

Tienda y panel de administración. **Firebase Hosting** sirve las páginas y **Supabase** (PostgreSQL) guarda los datos.

## Estructura

| Ruta | Qué es |
|---|---|
| `public/index.html` | Tienda pública (los clientes compran sin iniciar sesión) |
| `public/admin/index.html` | Panel: pedidos, producción/tickets, productos (solo personal con sesión) |
| `supabase/01_schema.sql` | Tablas, seguridad (RLS), función `place_order` y vistas para Looker Studio |
| `legacy/` | Apps Script de la tienda anterior y script de exportación de productos |
| `firebase.json` / `.firebaserc` | Configuración de Hosting (sitio `panificadora-trigo-nueva`) |

## Cómo funciona

- La tienda lee `products` y `config` (lectura pública) y crea pedidos llamando a la función SQL `place_order`, que valida precios y asigna el folio.
- Pedidos, clientes y líneas de pedido **solo** los ve un administrador (correo registrado en la tabla `admins`).
- Looker Studio se conecta con el usuario `looker_ro` al esquema `reporting` (solo lectura).
- Las llaves en el código son la *publishable key* de Supabase, pensada para ser pública. **Nunca** pongas aquí la `service_role` ni contraseñas.

## Probar en local

```
npx serve public
```
(o la extensión Live Server de VS Code sobre `public/index.html`)

## Publicar

```
firebase hosting:sites:create panificadora-trigo-nueva
firebase deploy --only hosting
```
Sitio: https://panificadora-trigo-nueva.web.app — panel en `/admin/`.

En Supabase → Authentication → URL Configuration agrega `https://panificadora-trigo-nueva.web.app/**` en Redirect URLs.

## Pendiente

- Migrar pedidos y clientes históricos desde las hojas de Google.
- Panel: clientes, configuración (WhatsApp, promo) y reportes.
- Pasar las imágenes de `cdn.store.link` a Supabase Storage.
- Al hacer oficial el sitio, quitar el bloque `X-Robots-Tag` de `firebase.json`.
