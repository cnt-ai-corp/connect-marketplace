import type { Category, Product, Variant } from '@spree/sdk'
import { type DemoProduct, demoCategories, demoProducts } from '~/lib/demo-data.server'
import { SAMPLE_PHOTO_ALT } from '~/lib/types'

const PRODUCTS_PATH = '/api/v3/store/products'
const CATEGORIES_PATH = '/api/v3/store/categories'

function listMeta(count: number) {
  return {
    page: 1,
    limit: 100,
    count,
    pages: 1,
    from: 1,
    to: count,
    in: count,
    previous: null,
    next: null,
  }
}

function price(rub: number) {
  return {
    id: `price_demo_${rub}`,
    currency: 'RUB',
    amount: `${rub}.0`,
    compare_at_amount: null,
    amount_in_cents: null,
  }
}

function photoMedia(productId: string, name: string, position: number) {
  const url = `/photos/${name}.webp`
  return {
    id: `media_demo_${productId}_${position}`,
    product_id: productId,
    variant_ids: [],
    position,
    alt: SAMPLE_PHOTO_ALT,
    media_type: 'image',
    large_url: url,
    xlarge_url: url,
    medium_url: url,
    small_url: url,
    mini_url: url,
    original_url: url,
  }
}

function demoCategory(index: number): Category {
  const source = demoCategories[index]
  return {
    id: `ctg_demo_${index + 1}`,
    name: source.name,
    permalink: `clothing/${source.slug}`,
    position: index + 1,
    depth: 1,
    meta_title: null,
    meta_description: null,
    meta_keywords: null,
    children_count: 0,
    parent_id: null,
    description: source.description,
    description_html: `<p>${source.description}</p>`,
    image_url: `/photos/${source.photo}.webp`,
    square_image_url: `/photos/${source.photo}.webp`,
    is_root: false,
    is_child: false,
    is_leaf: true,
  } as unknown as Category
}

const uniqueColorNames = [...new Set(demoProducts.flatMap((p) => p.colors.map((c) => c.name)))]

function demoVariants(productId: string, product: DemoProduct, index: number): Variant[] {
  const variants: Variant[] = []
  let n = 0
  for (const color of product.colors) {
    const colorName = `color-${uniqueColorNames.indexOf(color.name) + 1}`
    for (const size of product.sizes) {
      n += 1
      const id = `variant_demo_${index + 1}_${n}`
      const sizeOption = {
        id: `ov_demo_size_${size}`,
        option_type_id: 'ot_demo_size',
        name: size.toLowerCase(),
        label: size,
        position: 1,
        color_code: null,
        option_type_name: 'size',
        option_type_label: 'Size',
        image_url: null,
      }
      const colorOption = {
        id: `ov_demo_color_${colorName}`,
        option_type_id: 'ot_demo_color',
        name: colorName,
        label: color.name,
        position: 2,
        color_code: color.code,
        option_type_name: 'color',
        option_type_label: 'Color',
        image_url: null,
      }
      variants.push({
        id,
        product_id: productId,
        sku: id,
        options_text: `${size} / ${color.name}`,
        in_stock: size !== product.unavailableSize,
        purchasable: size !== product.unavailableSize,
        backorderable: false,
        preorder: false,
        price: price(product.priceRub),
        original_price: null,
        seller_id: null,
        option_values: [sizeOption, colorOption],
      } as unknown as Variant)
    }
  }
  return variants
}

function demoProduct(product: DemoProduct, index: number): Product {
  const id = `prod_demo_${index + 1}`
  const variants = demoVariants(id, product, index)
  const media = product.photos.map((name, position) => photoMedia(id, name, position + 1))
  const categoryIndex = demoCategories.findIndex((c) => c.slug === product.category)
  return {
    id,
    name: product.name,
    slug: product.slug,
    description: product.description,
    description_html: `<p>${product.description}</p>`,
    price: price(product.priceRub),
    original_price: null,
    in_stock: variants.some((v) => v.in_stock),
    purchasable: true,
    available: true,
    seller_id: null,
    default_variant_id: variants[0].id,
    thumbnail_url: media[0].large_url,
    primary_media: media[0],
    media,
    variants,
    categories: [demoCategory(categoryIndex)],
    tags: [],
  } as unknown as Product
}

function json(body: unknown, status = 200): Response {
  return Response.json(body, { status })
}

export const demoFetch = (async (input: RequestInfo | URL) => {
  const raw = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url
  const { pathname } = new URL(raw, 'https://demo.invalid')

  if (pathname === PRODUCTS_PATH) {
    const data = demoProducts.map(demoProduct)
    return json({ data, meta: listMeta(data.length) })
  }
  if (pathname === CATEGORIES_PATH) {
    const data = demoCategories.map((_, i) => demoCategory(i))
    return json({ data, meta: listMeta(data.length) })
  }
  return json({ error: { code: 'not_found', message: 'Not found' } }, 404)
}) as typeof fetch
