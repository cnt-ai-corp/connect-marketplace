import type { MetaDescriptor } from 'react-router'
import { pageMeta } from '~/lib/seo'
import type { loader as rootLoader } from '~/root'
import type { Route } from './+types/privacy'

type RootData = Awaited<ReturnType<typeof rootLoader>>

export function meta({ matches }: Route.MetaArgs): MetaDescriptor[] {
  const root = matches.find((match) => match?.id === 'root')?.loaderData as RootData | undefined
  return pageMeta({
    title: 'Политика конфиденциальности | MOVLAEV',
    description: 'Какие данные MOVLAEV получает при оформлении заказа и как их удалить.',
    url: `${root?.config.siteUrl ?? ''}/privacy`,
  })
}

export default function Privacy() {
  return (
    <section className="mx-auto max-w-3xl px-4 pt-10 pb-24 md:pt-16">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">
        Политика конфиденциальности
      </h1>

      <div className="mt-8 flex flex-col gap-8 leading-relaxed">
        <section>
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">
            Какие данные мы получаем
          </h2>
          <p className="mt-3">
            Когда вы оформляете покупку в рассрочку, мы просим имя, телефон, город и адрес, а также
            комментарий, если хотите что-то добавить. Ничего другого сайт не запрашивает.
          </p>
        </section>

        <section>
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">Зачем они нужны</h2>
          <p className="mt-3">
            Эти данные нужны, чтобы связаться с вами по заказу и доставить его.
          </p>
        </section>

        <section>
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">
            Кому они передаются
          </h2>
          <p className="mt-3">
            Данные видит продавец MOVLAEV. Заказ проходит через маркетплейс Connect Market, поэтому
            данные передаются и ему, в объёме, нужном для заказа.
          </p>
        </section>

        <section>
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">
            Как попросить удалить данные
          </h2>
          <p className="mt-3">
            Напишите продавцу в чат, который открывается на сайте. Он попросит маркетплейс удалить
            ваши данные и ответит, когда это будет сделано.
          </p>
        </section>

        <section>
          <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">
            Договор рассрочки
          </h2>
          <p className="mt-3">
            Договор рассрочки оформляется на странице Connect, и там действуют её правила. Сайт
            MOVLAEV не подписывает договор и не хранит его.
          </p>
        </section>
      </div>
    </section>
  )
}
