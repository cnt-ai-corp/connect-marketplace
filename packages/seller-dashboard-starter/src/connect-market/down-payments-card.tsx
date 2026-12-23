import {
  Button,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
  StatusBadge,
} from '@spree/seller-dashboard'
import { useQuery } from '@tanstack/react-query'
import { useTranslation } from 'react-i18next'
import {
  type DownPaymentStatus,
  downPaymentStatus,
  formatKopecks,
  formatTotal,
  itemsText,
} from './down-payments-rules'
import { type DownPaymentRow, installmentsClient } from './installments-client'
import { httpsUrl } from './installments-rules'

const K = 'connect_market.down_payments'

const STATUS_TONE: Record<DownPaymentStatus, 'warning' | 'neutral'> = {
  not_received: 'warning',
  claimed: 'warning',
  overdue: 'neutral',
  waiting: 'neutral',
}

/** Purchases where the customer still owes the seller the first payment, with a link to answer. */
export function ConnectMarketDownPaymentsCard({ sellerId }: { sellerId: string }) {
  const { t } = useTranslation()

  const query = useQuery({
    queryKey: ['connect-market', 'down-payments', sellerId],
    queryFn: () => installmentsClient.downPayments(),
    refetchInterval: 60_000,
  })

  const rows = query.data?.data
  if (!rows || rows.length === 0) return null

  const now = Date.now()

  return (
    <Card>
      <CardHeader className="flex flex-col items-start gap-1">
        <CardTitle>{t(`${K}.title`)}</CardTitle>
        <CardDescription>{t(`${K}.description`)}</CardDescription>
      </CardHeader>

      <CardContent className="flex flex-col gap-4">
        {query.isError && <p className="text-muted-foreground text-sm">{t(`${K}.stale`)}</p>}
        <ul className="flex flex-col divide-y rounded-md border">
          {rows.map((row) => (
            <DownPaymentItem key={row.id} row={row} now={now} />
          ))}
        </ul>
      </CardContent>
    </Card>
  )
}

function DownPaymentItem({ row, now }: { row: DownPaymentRow; now: number }) {
  const { t, i18n } = useTranslation()
  const status = downPaymentStatus(row, now)
  const target = row.url ? httpsUrl(row.url) : null
  const deadline =
    status === 'waiting' && row.expires_at && !Number.isNaN(Date.parse(row.expires_at))
      ? new Intl.DateTimeFormat(i18n.language, {
          dateStyle: 'medium',
          timeStyle: 'short',
        }).format(new Date(row.expires_at))
      : null

  return (
    <li className="flex flex-col gap-3 px-3 py-3 text-sm sm:flex-row sm:items-center sm:justify-between">
      <div className="flex flex-col gap-1">
        <span className="text-foreground font-medium">{itemsText(row.items)}</span>
        <span className="text-muted-foreground">
          {t(`${K}.amount`, {
            amount: formatKopecks(row.amount, row.currency, i18n.language),
          })}
        </span>
        <span className="text-muted-foreground">
          {t(`${K}.total`, { amount: formatTotal(row.total, row.currency, i18n.language) })}
        </span>
        {deadline !== null && (
          <span className="text-muted-foreground">{t(`${K}.until`, { date: deadline })}</span>
        )}
      </div>

      <div className="flex flex-col items-start gap-2 sm:items-end">
        <StatusBadge
          status={status}
          label={t(`${K}.status.${status}`)}
          tone={STATUS_TONE[status]}
        />
        {target ? (
          <Button asChild size="sm">
            <a href={target} target="_blank" rel="noopener noreferrer">
              {t(`${K}.answer`)}
            </a>
          </Button>
        ) : (
          <p className="text-muted-foreground">{t(`${K}.no_link`)}</p>
        )}
      </div>
    </li>
  )
}
