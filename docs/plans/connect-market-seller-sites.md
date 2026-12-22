# Seller sites: a seller's own website on Connect Market

## Why
A client may want their own website, with their own products, as well as (or instead of) a place in the marketplace. They must run it alone, from the seller panel, the Seller API or an AI agent. MOVLAEV is the first.

## Decisions
1. **A site is a sales channel.** Each site has its own `Spree::Channel` and a publishable key bound to it, so the server decides what the site can read. The marketplace is the store's default channel (`online`).
2. **The seller decides what is on their site. Staff decide what is on the marketplace.** A site product goes on sale without a review; a product also listed elsewhere, or one whose last review was a rejection, still waits for staff. The store-wide `auto_approve_seller_products` stays off.
3. **Sections are the seller's own.** A site has a private root category; its children are the site's sections. They are published on the site's channel only.
4. **Site texts and contacts live in the marketplace**, so the owner changes a phone number or a headline without a developer.
5. **Nothing in `spree/` or `packages/` changes.** The Store SDK gets a client extension (`defineStoreExtension`).

## Contract

### Table `connect_seller_sites` (migration `20261222100000_create_connect_seller_sites`)
`seller_id` (unique, FK `spree_sellers`), `channel_id` (unique, FK `spree_channels`), `root_category_id` (unique, FK `spree_categories`), `domain` string (unique, not null), `active` boolean default true, `marketplace_auto_publish` boolean default false (staff only, never writable through the Seller API), `settings` jsonb default `{}`, timestamps.

### Ruby
- `ConnectMarket::SellerSite`: prefix id `csite`; `belongs_to :seller, :channel, :root_category`; `scope :active`; `#sections` (children of the root, by `lft`); `#url_for(product)` → `https://<domain>/product/<slug>`; `.for_seller(seller)` → active site or nil; `.for_channel(channel)` → active site or nil.
- `ConnectMarket::SellerSite::SETTINGS` = `title description hero_title hero_text announcement whatsapp telegram instagram address working_hours`. Strings, at most 500 characters. `whatsapp`: 10–15 digits. `telegram`: `+` and 10–15 digits, or a username `[A-Za-z][A-Za-z0-9_]{4,31}`. Unknown keys are an error.
- `ConnectMarket::SellerSites::Provision.call(seller:, domain:, code:)` → the site. Finds or creates the channel (`name` = seller name, `code`), the root category (name = seller name, permalink = `code`), publishes the root on the channel, creates the site. Safe to repeat.
- `ConnectMarket::SellerSites::SaveSection.call(site:, name:, slug:, section: nil, description: nil, meta_title: nil, meta_description: nil)` → `Spree::Category`, a child of the root, published on the site's channel only.

### Seller API (session or `csk_` key)
| Request | Scope | Body and answer |
| --- | --- | --- |
| `GET /api/v3/seller/connect/site` | `read_seller_profile` | `{ data: { id, domain, url, active, marketplace_auto_publish, settings, sections: [Section] } }`; 404 without a site |
| `PATCH /api/v3/seller/connect/site` | `write_seller_profile` | `{ settings: { key: value or null } }`: merges, null removes a key |
| `POST /api/v3/seller/connect/site/sections` | `write_products` | `{ name, slug, description, meta_title, meta_description }` → `{ data: Section }` |
| `PATCH`, `DELETE /api/v3/seller/connect/site/sections/:id` | `write_products` | same fields; a deleted section keeps its products |
| `GET /api/v3/seller/connect/products/:id/placement` | `read_products` | `{ data: Placement }` |
| `PUT /api/v3/seller/connect/products/:id/placement` | `write_products` | `{ own_site, marketplace, section_ids }`, all optional |

`Section` = `{ id, name, slug, description, meta_title, meta_description, products_count, url }`, `slug` is the last part of the permalink, `url` is `https://<domain>/catalog/<slug>`.
`Placement` = `{ product_id, status, own_site, marketplace, section_ids, url }`.
`marketplace: true` for a product that is not on the default channel is a 422 `marketplace_needs_staff`, unless `marketplace_auto_publish`. `section_ids` replaces only this site's sections; an id from elsewhere is a 404.

### Store API
`GET /api/v3/store/connect/site` with a publishable key bound to the site's channel → `{ data: { domain, url, seller: { id, name }, root_category_id, settings } }`; 404 for any other key.

### Seller MCP (toolset in brackets)
Existing eight tools, plus `list_catalog_options`, `update_variant`, `create_photo_upload`, `add_photo`, `remove_photo` [`catalog`] and `get_site`, `update_site`, `save_section`, `place_product` [`site`].

## Constraints
- A seller without a site sees no change: their products still wait for a review.
- Products of a site never appear on market.cnt.me unless placed there.

## Заказы с сайта продавца

Кнопка мессенджера сразу открывает чат и параллельно создаёт заказ через `POST /api/v3/store/connect/orders`. Заказ настоящий: `placed`, остаток зарезервирован, продавец видит, отменяет и отгружает его. Код `M-XXXXXX` стоит и в сообщении, и в примечании заказа.

- Черновик не подходит: продавец черновики не видит.
- Один код — один заказ на сайт, поэтому двойной клик и отправка в оба мессенджера не создают дубль.
- Оплату получает продавец. Поэтому способ оплаты скрыт от витрины, а перевод продавцу для таких заказов заблокирован.
- Клик без отправленного сообщения тоже создаёт заказ. Продавец отменяет его, и остаток возвращается.
