import { useAuth } from '@spree/dashboard-core'
import { Button, Field, FieldError, FieldGroup, FieldLabel, Input } from '@spree/dashboard-ui'
import type { AuthProvider } from '@spree/seller-sdk'
import { useQuery } from '@tanstack/react-query'
import { Link } from '@tanstack/react-router'
import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { sellerClient } from '../api-client'

interface LoginValues {
  email: string
  password: string
}

/**
 * Sign-in for sellers.
 *
 * Its own surface rather than the admin login: the two read different
 * strategy registries against the same user class, so a marketplace can
 * require SSO for its own staff while sellers still use a password.
 */
export function LoginPage() {
  const { t } = useTranslation()
  const { login } = useAuth()
  const [error, setError] = useState<string | null>(null)
  const form = useForm<LoginValues>({ defaultValues: { email: '', password: '' } })

  async function onSubmit(values: LoginValues) {
    setError(null)
    try {
      await login(values.email, values.password)
      // Where to go next is the index route's decision — it already knows how
      // to skip the picker for a seller who runs exactly one seller, and
      // duplicating that here would leave two rules to keep in step.
    } catch {
      // The API refuses a staff member who runs no seller with the same
      // status as a bad password, so the panel says the same thing: it must
      // not become a way to discover which accounts exist.
      setError(t('login.failed'))
    }
  }

  const { errors, isSubmitting } = form.formState

  // Which sign-in methods this marketplace allows. A failed lookup keeps the
  // password form, the panel's historic behaviour, rather than a blank page.
  const providersQuery = useQuery({
    queryKey: ['seller', 'auth', 'providers'],
    queryFn: () => sellerClient().auth.providers(),
    retry: false,
    staleTime: 5 * 60 * 1000,
  })
  const providers: AuthProvider[] = providersQuery.data?.providers ?? []
  const showPasswordForm =
    providersQuery.isError || providers.some((provider) => provider.kind === 'password')
  const redirectProviders = providers.filter(
    (provider) => provider.kind === 'redirect' && !!provider.authorization_url,
  )
  // A redirect sign-in that failed comes back as /login?error=<code>.
  const callbackError = new URLSearchParams(window.location.search).get('error')

  return (
    <div className="flex min-h-screen items-center justify-center p-6">
      <div className="w-full max-w-sm">
        <h1 className="font-medium text-xl">{t('login.title')}</h1>
        <p className="mt-1 mb-6 text-muted-foreground text-base">{t('login.subtitle')}</p>

        {callbackError && (
          <p className="mb-4 text-destructive text-base" role="alert">
            {t(`login.sso_error.${callbackError}`, {
              defaultValue: t('login.sso_failed', {
                defaultValue: 'Sign-in did not complete. Try again.',
              }),
            })}
          </p>
        )}

        {redirectProviders.length > 0 && (
          <div className="flex flex-col gap-3">
            {redirectProviders.map((provider) => (
              <Button
                key={provider.key}
                type="button"
                variant="outline"
                // A full page navigation: the identity provider owns the next screen.
                onClick={() => {
                  if (provider.authorization_url) window.location.href = provider.authorization_url
                }}
              >
                {t('login.sso_button', {
                  provider: provider.label ?? provider.key,
                  defaultValue: 'Continue with {{provider}}',
                })}
              </Button>
            ))}
          </div>
        )}

        {showPasswordForm && (
          <form
            className={redirectProviders.length > 0 ? 'mt-6' : undefined}
            onSubmit={form.handleSubmit(onSubmit)}
          >
            <FieldGroup>
              {error && (
                <p className="text-destructive text-base" role="alert">
                  {error}
                </p>
              )}

              <Field>
                <FieldLabel htmlFor="email">{t('login.email')}</FieldLabel>
                <Input
                  id="email"
                  type="email"
                  autoComplete="email"
                  autoFocus
                  aria-invalid={!!errors.email || undefined}
                  {...form.register('email', { required: true })}
                />
                <FieldError errors={[errors.email]} />
              </Field>

              <Field>
                <FieldLabel htmlFor="password">{t('login.password')}</FieldLabel>
                <Input
                  id="password"
                  type="password"
                  autoComplete="current-password"
                  aria-invalid={!!errors.password || undefined}
                  {...form.register('password', { required: true })}
                />
                <FieldError errors={[errors.password]} />
              </Field>

              <Button type="submit" disabled={isSubmitting}>
                {isSubmitting ? t('login.submitting') : t('login.submit')}
              </Button>

              <Link to="/forgot-password" className="text-base underline underline-offset-4">
                {t('login.forgot_password')}
              </Link>
            </FieldGroup>
          </form>
        )}
      </div>
    </div>
  )
}
