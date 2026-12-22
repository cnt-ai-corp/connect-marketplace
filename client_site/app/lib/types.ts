export interface CatalogVariant {
  id: string
  size: string
  color: string
  colorCode: string
  priceMinor: number
  inStock: boolean
}

export interface CatalogProduct {
  id: string
  slug: string
  name: string
  description: string
  categorySlug: string
  categoryName: string
  image: string
  imagePosition: string
  images: string[]
  samplePhoto: boolean
  metaTitle: string | null
  metaDescription: string | null
  priceMinor: number
  inStock: boolean
  variants: CatalogVariant[]
}

export interface CatalogCategory {
  slug: string
  name: string
  description: string
  image: string
  count: number
  metaTitle: string | null
  metaDescription: string | null
}

export interface Catalog {
  products: CatalogProduct[]
  categories: CatalogCategory[]
}

export interface CartLine {
  variantId: string
  productSlug: string
  name: string
  image: string
  size: string
  color: string
  priceMinor: number
  quantity: number
}

export interface SiteConfig {
  siteUrl: string
  ownerWhatsapp: string
  ownerTelegram: string
}

export type SiteSettings = Partial<
  Record<
    | 'title'
    | 'description'
    | 'hero_title'
    | 'hero_text'
    | 'announcement'
    | 'whatsapp'
    | 'telegram'
    | 'instagram'
    | 'address'
    | 'working_hours',
    string
  >
>

export const SAMPLE_PHOTO_ALT = 'Фото для примера'
