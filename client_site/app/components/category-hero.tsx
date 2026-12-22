import { plural } from '~/lib/format'

export function CategoryHero({
  title,
  count,
  image,
  position,
}: {
  title: string
  count: number
  image: string
  position: string
}) {
  return (
    <section className="relative isolate h-[220px] overflow-hidden rounded-[24px] bg-ink lg:h-[380px] lg:rounded-[32px]">
      <img
        src={image}
        alt=""
        className="absolute inset-0 -z-10 h-full w-full object-cover"
        style={{ objectPosition: position }}
      />
      <div className="absolute inset-0 -z-10 bg-gradient-to-t from-black/75 via-black/20 to-transparent" />
      <div className="absolute inset-x-5 bottom-5 lg:inset-x-10 lg:bottom-10">
        <p className="inline-block rounded-full bg-white/85 px-3 py-1 font-mono text-[11px] tracking-[0.12em] text-ink uppercase">
          {count} {plural(count, 'товар', 'товара', 'товаров')} в наличии
        </p>
        <h1 className="mt-3 font-display text-[clamp(2.25rem,7vw,6.5rem)] leading-[0.95] font-semibold tracking-[-0.04em] text-white [overflow-wrap:anywhere]">
          {title}
          <span aria-hidden="true" className="opacity-[0.45]">
            .
          </span>
        </h1>
      </div>
    </section>
  )
}
