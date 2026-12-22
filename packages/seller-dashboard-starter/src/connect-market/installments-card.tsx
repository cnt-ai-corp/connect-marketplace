import { CheckIcon } from '@spree/dashboard-ui/icons'
import {
  Button,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
  Label,
  Skeleton,
  StatusBadge,
  Switch,
  toastManager,
  useConfirm,
} from '@spree/seller-dashboard'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect } from 'react'
import { useTranslation } from 'react-i18next'
import {
  type InstallmentStatus,
  type InstallmentsState,
  installmentsClient,
} from './installments-client'

const K = 'connect_market.installments'

const STATUS_TONE: Record<InstallmentStatus, 'success' | 'warning' | 'neutral'> = {
  none: 'neutral',
  pending: 'warning',
  approved: 'success',
  suspended: 'warning',
}

const RESULTS = ['connected', 'denied', 'failed'] as const
type ConnectResult = (typeof RESULTS)[number]

// The partner sends the seller back with `?installments=…`. Read it once and remove it from the address.
function takeConnectResult(): ConnectResult | null {
  const url = new URL(window.location.href)
  const value = url.searchParams.get('installments')
  if (value === null) return null

  url.searchParams.delete('installments')
  window.history.replaceState(window.history.state, '', url.toString())
  return (RESULTS as readonly string[]).includes(value) ? (value as ConnectResult) : null
}

// The partner's redirect lands on the panel's first page, not on the team page. The result is read when the
// panel loads and kept until this card shows it, so the redirect does not lose it.
let pendingConnectResult: ConnectResult | null = takeConnectResult()

// Only an https address may be opened, so a bad answer cannot send the seller anywhere else.
function httpsUrl(value: string): string | null {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' ? url.href : null
  } catch {
    return null
  }
}

/** The seller's installment agreement: connection, on/off switch and the site's sections. */
export function ConnectMarketInstallmentsCard({ sellerId }: { sellerId: string }) {
  const { t } = useTranslation()
  const queryClient = useQueryClient()
  const confirm = useConfirm()

  const state = useQuery({
    queryKey: ['connect-market', 'installments', sellerId],
    queryFn: () => installmentsClient.get(),
  })

  useEffect(() => {
    const result = pendingConnectResult
    if (result === null) return
    pendingConnectResult = null
    toastManager.add({
      type: result === 'connected' ? 'success' : 'error',
      title: t(`${K}.results.${result}`),
    })
  }, [t])

  const data = state.data?.data

  function refresh() {
    void queryClient.invalidateQueries({ queryKey: ['connect-market', 'installments', sellerId] })
  }

  function showError(err: unknown) {
    toastManager.add({
      type: 'error',
      title: err instanceof Error ? err.message : t('common.error'),
    })
  }

  const connect = useMutation({
    mutationFn: () => installmentsClient.connect(),
    onSuccess: ({ data: result }) => {
      const target = httpsUrl(result.authorize_url)
      if (target === null) {
        toastManager.add({ type: 'error', title: t(`${K}.messages.invalid_url`) })
        return
      }
      window.location.assign(target)
    },
    onError: showError,
  })

  const setEnabled = useMutation({
    mutationFn: (enabled: boolean) => installmentsClient.setEnabled(enabled),
    onSuccess: (_result, enabled) => {
      toastManager.add({
        type: 'success',
        title: t(enabled ? `${K}.messages.enabled` : `${K}.messages.disabled`),
      })
    },
    onError: showError,
    onSettled: refresh,
  })

  const disconnect = useMutation({
    mutationFn: () => installmentsClient.disconnect(),
    onSuccess: () => toastManager.add({ type: 'success', title: t(`${K}.messages.disconnected`) }),
    onError: showError,
    // A refused disconnect still switches the agreement off on the server, so the card must reload either way.
    onSettled: refresh,
  })

  async function handleDisconnect() {
    const ok = await confirm({
      title: t(`${K}.disconnect.confirm_title`),
      message: t(`${K}.disconnect.confirm_message`),
      variant: 'destructive',
      confirmLabel: t(`${K}.disconnect.confirm_action`),
    })
    if (ok) disconnect.mutate()
  }

  return (
    <Card>
      <CardHeader className="flex flex-col gap-1">
        <CardTitle>{t(`${K}.title`)}</CardTitle>
        <CardDescription>{t(`${K}.description`)}</CardDescription>
      </CardHeader>

      <CardContent className="flex flex-col gap-6">
        {state.isError ? (
          <p className="text-destructive text-sm">{t('common.error')}</p>
        ) : state.isLoading || !data ? (
          <Skeleton className="h-10 w-full" />
        ) : (
          <InstallmentsBody
            data={data}
            isConnecting={connect.isPending}
            isSwitching={setEnabled.isPending}
            isDisconnecting={disconnect.isPending}
            onConnect={() => connect.mutate()}
            onToggle={(enabled) => setEnabled.mutate(enabled)}
            onDisconnect={handleDisconnect}
          />
        )}
      </CardContent>
    </Card>
  )
}

function InstallmentsBody({
  data,
  isConnecting,
  isSwitching,
  isDisconnecting,
  onConnect,
  onToggle,
  onDisconnect,
}: {
  data: InstallmentsState
  isConnecting: boolean
  isSwitching: boolean
  isDisconnecting: boolean
  onConnect: () => void
  onToggle: (enabled: boolean) => void
  onDisconnect: () => void
}) {
  const { t } = useTranslation()
  const connected = data.status !== 'none'
  // A switch-on needs an approved agreement. A switch-off is always allowed.
  const switchDisabled = isSwitching || (!data.enabled && data.status !== 'approved')

  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <StatusBadge
          status={data.status}
          label={t(`${K}.status.${data.status}`)}
          tone={STATUS_TONE[data.status]}
        />

        {connected ? (
          <Button variant="outline" size="sm" disabled={isDisconnecting} onClick={onDisconnect}>
            {t(`${K}.disconnect.button`)}
          </Button>
        ) : data.connectable ? (
          <Button size="sm" disabled={isConnecting} onClick={onConnect}>
            {t(`${K}.connect.button`)}
          </Button>
        ) : (
          <p className="text-muted-foreground text-sm">{t(`${K}.connect.unavailable`)}</p>
        )}
      </div>

      {!connected && data.connectable && (
        <p className="text-muted-foreground text-sm">{t(`${K}.connect.hint`)}</p>
      )}

      <div className="flex items-start justify-between gap-4">
        <div className="flex flex-col gap-1">
          <Label htmlFor="connect-market-installments-enabled">{t(`${K}.enabled.label`)}</Label>
          <p className="text-muted-foreground text-sm">{t(`${K}.enabled.help`)}</p>
        </div>
        <Switch
          id="connect-market-installments-enabled"
          checked={data.enabled}
          disabled={switchDisabled}
          onCheckedChange={(checked) => onToggle(checked)}
        />
      </div>

      <div className="flex flex-col gap-2">
        <h3 className="font-medium text-foreground">{t(`${K}.sections.title`)}</h3>
        {data.categories.length === 0 ? (
          <p className="text-muted-foreground text-sm">{t(`${K}.sections.empty`)}</p>
        ) : (
          <ul className="flex flex-col divide-y rounded-md border">
            {data.categories.map((category, index) => (
              <li
                key={`${index}-${category.name}`}
                className="flex items-center justify-between gap-4 px-3 py-2 text-sm"
              >
                <span className="text-foreground">{category.name}</span>
                {category.allowed ? (
                  <span className="flex items-center gap-1 text-muted-foreground">
                    <CheckIcon className="size-4" />
                    {t(`${K}.sections.allowed`)}
                  </span>
                ) : (
                  <span className="text-muted-foreground">{t(`${K}.sections.not_allowed`)}</span>
                )}
              </li>
            ))}
          </ul>
        )}
      </div>
    </>
  )
}
