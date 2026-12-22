import { Link } from 'react-router'
import { formatPrice } from '~/lib/format'
import type { CatalogProduct } from '~/lib/types'

export function ProductCard({
  product,
  priority = false,
}: {
  product: CatalogProduct
  priority?: boolean
}) {
  return (
    <Link to={`/product/${product.slug}`} prefetch="intent" className="group block">
      <div className="relative aspect-[3/4] overflow-hidden rounded-[20px] bg-card">
        <img
          src={product.image}
          alt={product.name}
          width={600}
          height={800}
          loading={priority ? 'eager' : 'lazy'}
          fetchPriority={priority ? 'high' : 'auto'}
          className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-[1.03]"
          style={{ objectPosition: product.imagePosition }}
        />
        {product.samplePhoto && (
          <span className="absolute bottom-3 left-3 rounded-full bg-white/85 px-2.5 py-1 font-mono text-[10px] uppercase tracking-[0.12em]">
            Фото для примера
          </span>
        )}
      </div>
      <div className="mt-3 px-1">
        <p className="text-[17px] font-bold">{formatPrice(product.priceMinor)}</p>
        <p className="font-mono text-[11px] tracking-[0.12em] text-muted uppercase">MOVLAEV</p>
        <p className="text-[14px] leading-snug sm:text-[15px]">{product.name}</p>
        {!product.inStock && <p className="mt-1 text-xs text-warn">Нет в наличии</p>}
      </div>
    </Link>
  )
}
