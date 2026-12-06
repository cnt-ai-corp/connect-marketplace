import { CheckIcon, CopyIcon, KeyRoundIcon, PlusIcon } from '@spree/dashboard-ui/icons'
import {
  Button,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
  Checkbox,
  CopyToClipboardButton,
  DatePicker,
  Dialog,
  DialogBody,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  Empty,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
  Field,
  FieldDescription,
  FieldError,
  FieldLabel,
  Input,
  Label,
  RelativeTime,
  Skeleton,
  StatusBadge,
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
  toastManager,
  useConfirm,
} from '@spree/seller-dashboard'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Controller, useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { type SellerApiKey, type SellerApiKeyScope, sellerApiKeysClient } from './api-keys-client'

const K = 'connect_market.api_keys'

type CreateForm = { name: string; scopes: string[]; expires_at: string | null }

const EMPTY_FORM: CreateForm = { name: '', scopes: [], expires_at: null }

const STATUS_TONE: Record<SellerApiKey['status'], 'success' | 'warning' | 'neutral'> = {
  active: 'success',
  expired: 'warning',
  revoked: 'neutral',
}

/** The seller's API keys, and how to connect to this seller with one. */
export function ConnectMarketApiKeysCard({ sellerId }: { sellerId: string }) {
  const { t } = useTranslation()
  const [createOpen, setCreateOpen] = useState(false)
  // The token lives only in this component, and only until the new-key dialog closes.
  const [newToken, setNewToken] = useState<string | null>(null)
  const queryClient = useQueryClient()

  const keys = useQuery({
    queryKey: ['connect-market', 'api-keys', sellerId],
    queryFn: () => sellerApiKeysClient.list(),
  })

  const scopes = useQuery({
    queryKey: ['connect-market', 'api-key-scopes', sellerId],
    queryFn: () => sellerApiKeysClient.scopes(),
  })

  const rows = keys.data?.data ?? []

  function closeNewKey() {
    setNewToken(null)
    void queryClient.invalidateQueries({ queryKey: ['connect-market', 'api-keys', sellerId] })
  }

  return (
    <Card>
      <CardHeader className="flex flex-row items-start justify-between gap-4">
        <div className="flex flex-col gap-1">
          <CardTitle>{t(`${K}.title`)}</CardTitle>
          <CardDescription>{t(`${K}.description`)}</CardDescription>
        </div>
        <Button size="sm" onClick={() => setCreateOpen(true)}>
          <PlusIcon className="size-4" />
          {t(`${K}.create_cta`)}
        </Button>
      </CardHeader>

      <CardContent className="p-0">
        {keys.isLoading ? (
          <div className="flex flex-col gap-3 p-4">
            <Skeleton className="h-10 w-full" />
          </div>
        ) : rows.length === 0 ? (
          <Empty>
            <EmptyHeader>
              <EmptyMedia variant="icon">
                <KeyRoundIcon />
              </EmptyMedia>
              <EmptyTitle>{t(`${K}.empty`)}</EmptyTitle>
              <EmptyDescription>{t(`${K}.empty_description`)}</EmptyDescription>
            </EmptyHeader>
          </Empty>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>{t(`${K}.columns.name`)}</TableHead>
                <TableHead>{t(`${K}.columns.key`)}</TableHead>
                <TableHead>{t(`${K}.columns.scopes`)}</TableHead>
                <TableHead>{t(`${K}.columns.created`)}</TableHead>
                <TableHead>{t(`${K}.columns.last_used`)}</TableHead>
                <TableHead>{t(`${K}.columns.status`)}</TableHead>
                <TableHead className="w-24" />
              </TableRow>
            </TableHeader>
            <TableBody>
              {rows.map((apiKey) => (
                <KeyRow key={apiKey.id} apiKey={apiKey} sellerId={sellerId} />
              ))}
            </TableBody>
          </Table>
        )}

        <ConnectSnippets sellerId={sellerId} />
      </CardContent>

      <CreateKeyDialog
        open={createOpen}
        onOpenChange={setCreateOpen}
        sellerId={sellerId}
        scopes={scopes.data?.data ?? []}
        onCreated={setNewToken}
      />
      <NewKeyDialog token={newToken} onClose={closeNewKey} />
    </Card>
  )
}

function KeyRow({ apiKey, sellerId }: { apiKey: SellerApiKey; sellerId: string }) {
  const { t } = useTranslation()
  const queryClient = useQueryClient()
  const confirm = useConfirm()

  const revoke = useMutation({
    mutationFn: (id: string) => sellerApiKeysClient.revoke(id),
    onSuccess: () => {
      toastManager.add({ type: 'success', title: t(`${K}.messages.revoked`) })
      void queryClient.invalidateQueries({ queryKey: ['connect-market', 'api-keys', sellerId] })
    },
    onError: (err) =>
      toastManager.add({
        type: 'error',
        title: err instanceof Error ? err.message : t('common.error'),
      }),
  })

  async function handleRevoke() {
    const ok = await confirm({
      title: t(`${K}.revoke_confirm.title`),
      message: t(`${K}.revoke_confirm.message`, { name: apiKey.name }),
      variant: 'destructive',
      confirmLabel: t(`${K}.revoke`),
    })
    if (ok) revoke.mutate(apiKey.id)
  }

  return (
    <TableRow>
      <TableCell className="font-medium text-foreground">{apiKey.name}</TableCell>
      <TableCell className="font-mono text-muted-foreground">{apiKey.token_prefix}…</TableCell>
      <TableCell className="max-w-56 truncate text-muted-foreground">
        {apiKey.scopes.join(', ')}
      </TableCell>
      <TableCell className="text-muted-foreground">
        <RelativeTime iso={apiKey.created_at} />
      </TableCell>
      <TableCell className="text-muted-foreground">
        {apiKey.last_used_at ? <RelativeTime iso={apiKey.last_used_at} /> : t(`${K}.never`)}
      </TableCell>
      <TableCell>
        <StatusBadge
          status={apiKey.status}
          label={t(`${K}.status.${apiKey.status}`)}
          tone={STATUS_TONE[apiKey.status]}
        />
      </TableCell>
      <TableCell className="text-right">
        {apiKey.status === 'active' && (
          <Button variant="outline" size="sm" disabled={revoke.isPending} onClick={handleRevoke}>
            {t(`${K}.revoke`)}
          </Button>
        )}
      </TableCell>
    </TableRow>
  )
}

function CreateKeyDialog({
  open,
  onOpenChange,
  sellerId,
  scopes,
  onCreated,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  sellerId: string
  scopes: SellerApiKeyScope[]
  onCreated: (token: string) => void
}) {
  const { t } = useTranslation()
  const queryClient = useQueryClient()
  const form = useForm<CreateForm>({ defaultValues: EMPTY_FORM })
  const { errors, isSubmitting } = form.formState

  // Not a mutation: the token must not sit in the mutation cache.
  async function onSubmit(values: CreateForm) {
    try {
      const { token } = await sellerApiKeysClient.create({
        name: values.name.trim(),
        scopes: values.scopes,
        expires_at: values.expires_at ?? undefined,
      })
      form.reset(EMPTY_FORM)
      onOpenChange(false)
      onCreated(token)
      toastManager.add({ type: 'success', title: t(`${K}.messages.created`) })
      void queryClient.invalidateQueries({ queryKey: ['connect-market', 'api-keys', sellerId] })
    } catch (err) {
      toastManager.add({
        type: 'error',
        title: err instanceof Error ? err.message : t('common.error'),
      })
    }
  }

  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        if (!next) form.reset(EMPTY_FORM)
        onOpenChange(next)
      }}
    >
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t(`${K}.create.title`)}</DialogTitle>
          <DialogDescription>{t(`${K}.create.description`)}</DialogDescription>
        </DialogHeader>

        <form onSubmit={form.handleSubmit(onSubmit)}>
          <DialogBody className="flex flex-col gap-4">
            <Field>
              <FieldLabel htmlFor="connect-market-api-key-name">{t(`${K}.create.name`)}</FieldLabel>
              <Input
                id="connect-market-api-key-name"
                autoFocus
                placeholder={t(`${K}.create.name_placeholder`)}
                aria-invalid={!!errors.name || undefined}
                {...form.register('name', {
                  validate: (value) => value.trim() !== '' || t(`${K}.create.name_required`),
                  maxLength: { value: 100, message: t(`${K}.create.name_too_long`) },
                })}
              />
              <FieldError errors={[errors.name]} />
            </Field>

            <Field>
              <FieldLabel>{t(`${K}.create.scopes`)}</FieldLabel>
              <Controller
                control={form.control}
                name="scopes"
                render={({ field }) => (
                  <div className="flex flex-col gap-2">
                    {scopes.map((scope) => (
                      <div key={scope.key} className="flex items-center gap-2">
                        <Checkbox
                          id={`connect-market-scope-${scope.key}`}
                          checked={field.value.includes(scope.key)}
                          onCheckedChange={(checked) =>
                            field.onChange(
                              checked
                                ? [...field.value, scope.key]
                                : field.value.filter((key) => key !== scope.key),
                            )
                          }
                        />
                        <Label
                          htmlFor={`connect-market-scope-${scope.key}`}
                          className="font-mono font-normal"
                        >
                          {scope.key}
                        </Label>
                      </div>
                    ))}
                  </div>
                )}
              />
            </Field>

            <Field>
              <FieldLabel htmlFor="connect-market-api-key-expires">
                {t(`${K}.create.expires`)}
              </FieldLabel>
              <Controller
                control={form.control}
                name="expires_at"
                render={({ field }) => (
                  <DatePicker
                    id="connect-market-api-key-expires"
                    value={field.value}
                    onChange={field.onChange}
                  />
                )}
              />
              <FieldDescription>{t(`${K}.create.expires_help`)}</FieldDescription>
            </Field>
          </DialogBody>

          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              {t('common.cancel')}
            </Button>
            <Button type="submit" disabled={isSubmitting}>
              {isSubmitting ? t(`${K}.create.submitting`) : t(`${K}.create.submit`)}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

function NewKeyDialog({ token, onClose }: { token: string | null; onClose: () => void }) {
  const { t } = useTranslation()

  return (
    <Dialog
      open={token !== null}
      onOpenChange={(next) => {
        if (!next) onClose()
      }}
    >
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t(`${K}.new_key.title`)}</DialogTitle>
        </DialogHeader>
        <DialogBody className="flex flex-col gap-3">
          <p className="font-medium text-destructive text-sm">{t(`${K}.new_key.warning`)}</p>
          <div className="flex items-center gap-2">
            <Input
              readOnly
              aria-label={t(`${K}.new_key.field_label`)}
              className="font-mono"
              value={token ?? ''}
              onFocus={(event) => event.currentTarget.select()}
            />
            <CopyToClipboardButton
              value={token ?? ''}
              aria-label={t(`${K}.new_key.copy`)}
              label={t(`${K}.new_key.copy`)}
              copiedLabel={t(`${K}.new_key.copied`)}
              icon={<CopyIcon className="size-4" />}
              copiedIcon={<CheckIcon className="size-4" />}
            />
          </div>
        </DialogBody>
        <DialogFooter>
          <Button onClick={onClose}>{t(`${K}.new_key.done`)}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

function ConnectSnippets({ sellerId }: { sellerId: string }) {
  const { t } = useTranslation()
  const origin = window.location.origin

  const sdk = [
    'pnpm add @spree/seller-sdk@npm:@cnt-ai/market-seller-sdk',
    '',
    "import { createSellerClient } from '@spree/seller-sdk'",
    `const client = createSellerClient({ baseUrl: '${origin}', jwtToken: process.env.CONNECT_MARKET_KEY, sellerId: '${sellerId}' })`,
  ].join('\n')

  const mcp = `claude mcp add --transport http connect-market-seller ${origin}/api/v3/seller/mcp --header "Authorization: Bearer $CONNECT_MARKET_KEY" --header "X-Spree-Seller-Id: ${sellerId}"`

  return (
    <div className="flex flex-col gap-4 border-t p-4">
      <div className="flex flex-col gap-1">
        <h3 className="font-medium text-foreground">{t(`${K}.connect.title`)}</h3>
        <p className="text-muted-foreground text-sm">{t(`${K}.connect.description`)}</p>
      </div>
      <Snippet label={t(`${K}.connect.sdk`)} code={sdk} />
      <Snippet label={t(`${K}.connect.mcp`)} code={mcp} />
    </div>
  )
}

function Snippet({ label, code }: { label: string; code: string }) {
  const { t } = useTranslation()

  return (
    <div className="flex flex-col gap-2">
      <div className="flex items-center justify-between gap-2">
        <span className="text-muted-foreground text-sm">{label}</span>
        <CopyToClipboardButton
          value={code}
          aria-label={t(`${K}.connect.copy`)}
          label={t(`${K}.connect.copy`)}
          copiedLabel={t(`${K}.connect.copied`)}
        />
      </div>
      <pre className="overflow-x-auto rounded-md bg-muted p-3 font-mono text-xs">
        <code>{code}</code>
      </pre>
    </div>
  )
}
