/** RegisterTenantPage — ONB-UI-02
 *
 * Collects onboarding inputs for a new tenant and submits to POST /api/v1/onboarding.
 * Role guard: redirects to /instances if session does not include platform-admin role.
 * On success navigates to the instance page of the started registration process (T-2704).
 */

import { useState, useEffect, useRef } from 'react'
import { Navigate, useNavigate, useLocation } from 'react-router-dom'
import { useAccess, AccessPending } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { PageTypeDeclaration } from '@/components/layout/pageType'
import {
  submitOnboarding,
  OnboardingApiError,
  fieldErrorConstraint,
  type OnboardingFormValues,
} from '@/api/onboarding'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { onboardingMessages, type OnboardingMessages } from './onboardingMessages'

// ── Types ──────────────────────────────────────────────────────────────────────

interface FormState {
  slug: string
  display_name: string
  admin_email: string
  hostname: string
  idp_realm_id: string
}

interface FormErrors {
  slug?: string
  display_name?: string
  admin_email?: string
  hostname?: string
  idp_realm_id?: string
}

// Client-side format HINT for the optional realm id (ISS-1030). The server
// re-validates, checks the realm with the identity provider and is
// authoritative; this only saves a round trip on an obvious typo.
const REALM_ID_FORMAT = /^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/

function realmServerMessages(m: OnboardingMessages): Record<string, string> {
  return {
    format: m.realmServerFormat,
    reserved: m.realmServerReserved,
    not_found: m.realmNotFound,
    not_blank: m.realmNotBlank,
  }
}

const EMPTY_FORM: FormState = {
  slug: '',
  display_name: '',
  admin_email: '',
  hostname: '',
  idp_realm_id: '',
}

// ── Validation ─────────────────────────────────────────────────────────────────

function validateForm(form: FormState, m: OnboardingMessages): FormErrors {
  const errors: FormErrors = {}

  if (!form.slug.trim()) {
    errors.slug = m.slugRequired
  } else if (form.slug.length < 3 || form.slug.length > 63) {
    errors.slug = m.slugLength
  } else if (!/^[a-z0-9-]+$/.test(form.slug)) {
    errors.slug = m.slugChars
  }

  if (!form.display_name.trim()) {
    errors.display_name = m.displayNameRequired
  }

  // ISS-1030: the admin e-mail is optional; a filled one must look like an address.
  const adminEmail = form.admin_email.trim()
  if (adminEmail && (!adminEmail.includes('@') || adminEmail.split('@')[1]?.length === 0)) {
    errors.admin_email = m.emailInvalid
  }

  const realm = form.idp_realm_id.trim()
  if (realm && !REALM_ID_FORMAT.test(realm)) {
    errors.idp_realm_id = m.realmFormat
  }

  if (!form.hostname.trim()) {
    errors.hostname = m.hostnameRequired
  } else if (/^https?:\/\//i.test(form.hostname) || form.hostname.includes('/')) {
    errors.hostname = m.hostnameOnly
  }

  return errors
}

// ── Error taxonomy banner message ──────────────────────────────────────────────

interface ApiErrorView {
  banner: string
  realmError?: string
  adminEmailError?: string
}

function resolveApiErrorMessage(
  err: OnboardingApiError,
  m: OnboardingMessages,
): ApiErrorView {
  const { httpStatus, body } = err

  if (httpStatus === 409) {
    // The 409s from the onboarding endpoint (slug, hostname and realm conflicts, and a tenant that
    // is not active). Error.conflict/1 sets title to the fixed "Conflict" and carries the specific
    // reason in detail, so detail is read first (GH 2438). Title is only a fallback.
    const detail = body['detail'] as string | undefined
    const title = body['title'] as string | undefined
    return { banner: detail ?? title ?? m.conflict }
  }

  if (httpStatus === 422) {
    const realmConstraint = fieldErrorConstraint(body, 'idp_realm_id')
    if (realmConstraint) {
      return {
        banner: m.serverValidation,
        realmError: realmServerMessages(m)[realmConstraint] ?? m.realmRejected,
      }
    }
    const adminEmailConstraint = fieldErrorConstraint(body, 'admin_email')
    if (adminEmailConstraint) {
      return {
        banner: m.serverValidation,
        adminEmailError: m.adminEmailRejected,
      }
    }
    return { banner: m.serverValidation }
  }

  if (httpStatus === 502) {
    return { banner: m.idpFailed }
  }

  if (httpStatus === 503) {
    return { banner: m.serviceUnavailable }
  }

  return { banner: m.unexpected }
}

// ── Shared input style ─────────────────────────────────────────────────────────

const inputStyle: React.CSSProperties = {
  display: 'block',
  width: '100%',
  padding: '.45rem .65rem',
  border: '1px solid var(--border-default)',
  borderRadius: 'var(--radius-sm)',
  fontSize: 'var(--text-base)',
  boxSizing: 'border-box',
}

const errorStyle: React.CSSProperties = {
  color: 'var(--color-error)',
  fontSize: '.8rem',
  marginTop: '.2rem',
}

const labelStyle: React.CSSProperties = {
  display: 'block',
  marginBottom: '.3rem',
  fontWeight: 600,
  fontSize: '.87rem',
  color: 'var(--text-primary)',
}

const fieldGroupStyle: React.CSSProperties = {
  marginBottom: '1rem',
}

// ── Helpers ────────────────────────────────────────────────────────────────────

// ── Component ──────────────────────────────────────────────────────────────────

export default function RegisterTenantPage() {
  const access = useAccess()
  const uiLocale = useUiLocale()
  const m = onboardingMessages[uiLocale]
  const navigate = useNavigate()
  const location = useLocation()

  const prefill = (location.state as { prefill?: Partial<FormState> } | null)?.prefill

  // All hooks must be called before any early return
  const [form, setForm] = useState<FormState>(() =>
    prefill ? { ...EMPTY_FORM, ...prefill } : { ...EMPTY_FORM },
  )
  const [errors, setErrors] = useState<FormErrors>({})
  const [submitting, setSubmitting] = useState(false)
  const [apiError, setApiError] = useState<ApiErrorView | null>(null)
  const formRef = useRef<HTMLFormElement>(null)

  // Clear API error when form changes
  useEffect(() => {
    setApiError(null)
  }, [form])

  // Role guard — after all hooks
  // T-5101: the type of the page is declared in EVERY state of the screen (this page has no header of its own).
  if (!access.isReady)
    return (
      <>
        <PageTypeDeclaration type="form" />
        <AccessPending access={access} />
      </>
    )
  if (!access.canManageTenants) {
    return (
      <>
        <PageTypeDeclaration type="form" />
        <Navigate to="/instances" replace />
      </>
    )
  }

  function setField<K extends keyof FormState>(key: K, value: FormState[K]) {
    setForm((prev) => ({ ...prev, [key]: value }))
    const draft = { ...form, [key]: value }
    const fieldErrors = validateForm(draft, m)
    setErrors((prev) => ({
      ...prev,
      [key]: fieldErrors[key as keyof FormErrors],
    }))
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault()
    const allErrors = validateForm(form, m)
    if (Object.keys(allErrors).length > 0) {
      setErrors(allErrors)
      return
    }

    setSubmitting(true)
    setApiError(null)

    const formValues: OnboardingFormValues = {
      slug: form.slug.trim(),
      display_name: form.display_name.trim(),
      admin_email: form.admin_email.trim(),
      hostname: form.hostname.trim(),
      idp_realm_id: form.idp_realm_id.trim(),
    }

    try {
      const started = await submitOnboarding(formValues)
      // The route starts the registration process and answers 202 with its instance id (T-2704):
      // the instance page shows the timeline of its steps.
      navigate(`/instances/${encodeURIComponent(started.instance_id)}`)
    } catch (err) {
      if (err instanceof OnboardingApiError) {
        const resolved = resolveApiErrorMessage(err, m)
        setApiError(resolved)
      } else {
        setApiError({ banner: m.unexpected })
      }
      setSubmitting(false)
    }
  }

  return (
    <div style={{ padding: '1.5rem', maxWidth: '680px' }}>
      <PageTypeDeclaration type="form" />
      <h2 style={{ margin: '0 0 1.5rem 0' }}>{m.registerTitle}</h2>

      {apiError && (
        <div
          role="alert"
          style={{
            marginBottom: '1.25rem',
            padding: '.75rem 1rem',
            borderRadius: 'var(--radius-sm)',
            border: '1px solid var(--color-error-border)',
            background: 'var(--color-error-tint)',
            color: 'var(--color-error-dark)',
            fontSize: '.88rem',
          }}
        >
          {apiError.banner}
        </div>
      )}

      <form ref={formRef} onSubmit={(e) => { void handleSubmit(e) }} noValidate>
        {/* Slug */}
        <div style={fieldGroupStyle}>
          <label style={labelStyle} htmlFor="slug">{m.fieldSlug}</label>
          <input
            id="slug"
            style={{ ...inputStyle, borderColor: errors.slug ? 'var(--border-error)' : 'var(--border-default)' }}
            value={form.slug}
            onChange={(e) => setField('slug', e.target.value)}
            autoComplete="off"
          />
          {errors.slug && <div style={errorStyle}>{errors.slug}</div>}
        </div>

        {/* Display name */}
        <div style={fieldGroupStyle}>
          <label style={labelStyle} htmlFor="display_name">{m.fieldDisplayName}</label>
          <input
            id="display_name"
            style={{ ...inputStyle, borderColor: errors.display_name ? 'var(--border-error)' : 'var(--border-default)' }}
            value={form.display_name}
            onChange={(e) => setField('display_name', e.target.value)}
          />
          {errors.display_name && <div style={errorStyle}>{errors.display_name}</div>}
        </div>

        <p
          style={{
            margin: '0 0 1rem 0',
            fontSize: '.85rem',
            color: 'var(--text-secondary)',
          }}
        >
          {m.adminEmailOptional}
        </p>

        {/* Admin email */}
        <div style={fieldGroupStyle}>
          <label style={labelStyle} htmlFor="admin_email">{m.fieldAdminEmail}</label>
          <input
            id="admin_email"
            type="email"
            style={{ ...inputStyle, borderColor: errors.admin_email ? 'var(--border-error)' : 'var(--border-default)' }}
            value={form.admin_email}
            onChange={(e) => setField('admin_email', e.target.value)}
            autoComplete="off"
            aria-describedby="admin_email_hint"
          />
          <div
            id="admin_email_hint"
            style={{ fontSize: '.8rem', color: 'var(--text-secondary)', marginTop: '.2rem' }}
          >
            {m.adminEmailHint}
          </div>
          {errors.admin_email && <div style={errorStyle}>{errors.admin_email}</div>}
          {apiError?.adminEmailError && <div style={errorStyle}>{apiError.adminEmailError}</div>}
        </div>

        {/* Hostname */}
        <div style={fieldGroupStyle}>
          <label style={labelStyle} htmlFor="hostname">{m.fieldHostname}</label>
          <input
            id="hostname"
            style={{ ...inputStyle, borderColor: errors.hostname ? 'var(--border-error)' : 'var(--border-default)' }}
            value={form.hostname}
            onChange={(e) => setField('hostname', e.target.value)}
            placeholder="tenant.example.com"
          />
          {errors.hostname && <div style={errorStyle}>{errors.hostname}</div>}
        </div>

        {/* Identity-provider realm id (optional, ISS-1030) */}
        <div style={fieldGroupStyle}>
          <label style={labelStyle} htmlFor="idp_realm_id">{m.fieldRealmId}</label>
          <input
            id="idp_realm_id"
            style={{
              ...inputStyle,
              borderColor:
                errors.idp_realm_id || apiError?.realmError
                  ? 'var(--border-error)'
                  : 'var(--border-default)',
            }}
            value={form.idp_realm_id}
            onChange={(e) => setField('idp_realm_id', e.target.value)}
            autoComplete="off"
            aria-describedby="idp_realm_id_hint"
          />
          <div
            id="idp_realm_id_hint"
            style={{ fontSize: '.8rem', color: 'var(--text-secondary)', marginTop: '.2rem' }}
          >
            {m.realmHint}
          </div>
          {errors.idp_realm_id && <div style={errorStyle}>{errors.idp_realm_id}</div>}
          {apiError?.realmError && <div style={errorStyle}>{apiError.realmError}</div>}
        </div>

        {/* ISS-1093 / GH 2463: realm and client are not collected here (ADR 0044 Phase 1). */}
        <p
          data-testid="realm-client-infra-note"
          style={{ margin: '0 0 1.5rem', fontSize: '.87rem', color: 'var(--text-secondary)' }}
        >
          {m.infraNote}
        </p>

        <Button
          variant="primary"
          size="md"
          loading={submitting}
          onClick={() => formRef.current?.requestSubmit()}
        >
          {submitting ? m.submitting : m.registerTitle}
        </Button>
      </form>
    </div>
  )
}
