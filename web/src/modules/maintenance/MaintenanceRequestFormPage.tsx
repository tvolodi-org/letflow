/** MaintenanceRequestFormPage — GH 4802 / REQ-898. The form of a new maintenance work request: the equipment (set
 *  from the card action or chosen), the description (required, at most 2000 characters, counted), the urgency
 *  (normal preselected) and up to five photos. Save creates the request with an idempotency key and then uploads
 *  every photo; a refused photo is named with the server's reason, the created request stays and the screen opens
 *  it. The server stays the authority: a refusal of the request is shown in words, not as a code.
 *
 *  The form is the detail pane of the list of the requests (the rule 2a of the design system: one record is
 *  written in the pane of the list, never on a page of its own). The address `admin/maintenance/requests/new`
 *  opens it in that pane; the list stays on the screen while it is open. */
import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useAuth } from '@/auth/AuthContext'
import { entitiesApi } from '@/api/entities'
import { useToast } from '@/hooks/useToast'
import { useObjectUrl } from '@/hooks/useObjectUrl'
import { Button } from '@/components/ui/Button'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { PhotoUploadPicker } from '@/components/ui/PhotoUploadPicker'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, URGENCIES, type Urgency } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAX_DESCRIPTION, MAX_PHOTOS, codePoints, errorMessageId, photoErrorId } from './maintenanceModel'
import type { EntityRecord } from '@/types/api'
import { ASSET_CARD, cardText, useEquipmentLoader } from './maintenancePickers'

interface StagedPhoto {
  key: string
  name: string
  blob: Blob
}

/** The one equipment of the address: the form that opens with an equipment reads it by its id, so the field
 *  shows its number and its name and never the id. The hook lives here, in the screen that draws the state of
 *  the query (the `QueryStateBoundary` below), not in the file of the pickers. */
function useEquipmentCard(id: string): {
  card: EntityRecord | null
  error: unknown
  isError: boolean
  isPending: boolean
  refetch: () => void
} {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const query = useQuery({
    queryKey: maintenanceQueryKeys.equipment(tenantId, id),
    queryFn: async () => {
      const res = await entitiesApi.queryRecords(ASSET_CARD, {
        filters: [{ field: 'record_id', op: 'in' as const, value: [id] }],
        page_size: 1,
      })
      return res.items.find((r) => r.record_id === id) ?? null
    },
    enabled: id !== '',
    retry: false,
  })
  return {
    card: query.data ?? null,
    error: query.error,
    isError: query.isError,
    isPending: query.isPending,
    refetch: () => void query.refetch(),
  }
}

function newKey(): string {
  return globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
}

/** A chosen photo before it is uploaded: the picture, the name of the file and the way to take it away. The
 *  picture is the file itself (an object URL of the blob), so the row shows what the user picked. */
function StagedPhotoRow(props: { photo: StagedPhoto; onRemove: () => void }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const url = useObjectUrl(props.photo.blob)
  const [broken, setBroken] = useState(false)
  return (
    <li className="lf-staged" data-testid={`request-photo-${props.photo.name}`}>
      {url !== null && !broken ? (
        <img className="lf-staged__img" src={url} alt="" onError={() => setBroken(true)} />
      ) : (
        <span className="lf-staged__img lf-photo__ph" aria-hidden="true" />
      )}
      <span className="lf-staged__body">
        <span className="lf-staged__name">{props.photo.name}</span>
      </span>
      <span className="lf-btn-row">
        <Button
          variant="ghost"
          size="sm"
          onClick={props.onRemove}
          data-testid={`request-photo-remove-${props.photo.name}`}
        >
          {t('maintenance.requests.photosRemove')}
        </Button>
      </span>
    </li>
  )
}

/** The form inside the module's own IntlProvider (the labels come from the module's catalog). */
export default function MaintenanceRequestFormPage({
  onCancel,
  onDirtyChange,
}: {
  /** The pane closes: the form is the pane of the list, so Cancel closes the pane and not a page. */
  onCancel?: () => void
  /** True while the form holds an unsaved change: the pane keeps the Escape key then (a close would drop
   *  what the user wrote). */
  onDirtyChange?: (dirty: boolean) => void
} = {}) {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceRequestForm onCancel={onCancel} onDirtyChange={onDirtyChange} />
    </MaintenanceIntlProvider>
  )
}

function MaintenanceRequestForm({
  onCancel,
  onDirtyChange,
}: {
  onCancel?: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const navigate = useNavigate()
  const [search] = useSearchParams()
  const queryClient = useQueryClient()
  const toast = useToast()

  const presetCard = search.get('card') ?? ''
  const [cardId, setCardId] = useState(presetCard)
  const [description, setDescription] = useState('')
  const [urgency, setUrgency] = useState<Urgency>('normal')
  const [photos, setPhotos] = useState<StagedPhoto[]>([])
  const [descriptionError, setDescriptionError] = useState<string | null>(null)
  const [cardError, setCardError] = useState<string | null>(null)
  const [serverError, setServerError] = useState<string | null>(null)

  // The equipment of the request (REQ-970): the shared search-and-choose picker. The list of the equipment is
  // not loaded by the screen, so the picker asks the server as the user types and says that the list it shows is
  // partial.
  const equipmentLoader = useEquipmentLoader(cardId)
  // The equipment the address preset: the field is read-only then, and the screen reads that one record.
  const preset = useEquipmentCard(presetCard)

  const save = useMutation({
    mutationFn: async () => {
      const key = newKey()
      const created = await maintenanceApi.create({ asset_card_id: cardId, description, urgency }, key)
      const refused: { name: string; reason: string }[] = []
      for (const photo of photos) {
        try {
          await maintenanceApi.uploadPhoto(created.id, photo.blob)
        } catch (err) {
          refused.push({ name: photo.name, reason: t(photoErrorId(err)) })
        }
      }
      return { created, refused }
    },
    onSuccess: async ({ created, refused }) => {
      await queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.all(tenantId) })
      toast.success(t('maintenance.requests.saved', { number: created.number ?? created.id }))
      navigate(`/admin/maintenance/requests/${created.id}`, {
        state: { photoErrors: refused },
      })
    },
    onError: (err) => setServerError(t(errorMessageId(err))),
  })

  const submit = () => {
    setServerError(null)
    const length = codePoints(description)
    if (cardId === '') {
      setCardError(t('maintenance.error.asset_card_not_found'))
      return
    }
    if (description.trim() === '') {
      setDescriptionError(t('maintenance.error.description_required'))
      return
    }
    if (length > MAX_DESCRIPTION) {
      setDescriptionError(t('maintenance.error.description_too_long', { max: MAX_DESCRIPTION }))
      return
    }
    setCardError(null)
    setDescriptionError(null)
    save.mutate()
  }

  const addPhotos = (files: File[]) => {
    if (files.length === 0) return
    const next = [...photos]
    for (const file of files) {
      if (next.length >= MAX_PHOTOS) break
      next.push({ key: `${file.name}-${next.length}-${file.size}`, name: file.name, blob: file })
    }
    setPhotos(next)
  }

  const chosenText = preset.card == null ? '' : cardText(preset.card)

  /** The form holds a change while a field differs from the value it started with: the pane of the list keeps
   *  the Escape key then, so a key pressed to leave a field does not drop what the user wrote. Every field the
   *  user can change counts, the dropdowns included: the equipment against the card the address preset (the
   *  field is read-only then), the urgency against its default and the description and the photos against the
   *  empty value they started with. */
  const dirty = cardId !== presetCard || description !== '' || photos.length > 0 || urgency !== 'normal'
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  /** Cancel closes the pane of the list; without a pane (the form on its own) it returns to the list. */
  const cancel = () => {
    if (onCancel != null) {
      onCancel()
      return
    }
    navigate('/admin/maintenance/requests')
  }

  return (
    <>
      <DetailHeader title={t('maintenance.requests.newTitle')} />
      <QueryStateBoundary
        state={presetCard !== '' && preset.isError ? classifyError(preset.error) : 'success'}
        onRetry={() => void preset.refetch()}
      >
        <form
            className="lf-form"
            aria-label={t('maintenance.requests.newTitle')}
          onSubmit={(e) => {
            e.preventDefault()
            submit()
          }}
        >
          {/* The pane carries the title (the header above): the section of the form does not repeat it. */}
          <FormSection>
            <p className="lf-hint">{t('maintenance.requests.newLede')}</p>
            {serverError != null && (
              <p className="lf-error" data-testid="request-form-error">
                {serverError}
              </p>
            )}
            {presetCard !== '' ? (
              <Field label={t('maintenance.requests.card')} readOnly data-testid="request-card-readonly">
                <input name="asset_card_id" value={chosenText} readOnly />
              </Field>
            ) : (
              <RefPicker
                name="asset_card_id"
                data-testid="request-equipment"
                label={t('maintenance.requests.card')}
                width="l"
                value={cardId}
                loadOptions={equipmentLoader}
                display="codeName"
                required
                onChange={(v) => {
                  setCardId(v ?? '')
                  setCardError(null)
                }}
              />
            )}
            {cardError != null && (
              <p className="lf-error" data-testid="request-card-error">
                {cardError}
              </p>
            )}
            <Field
              label={t('maintenance.requests.description')}
              hint={t('maintenance.requests.descriptionHint', { max: MAX_DESCRIPTION })}
              error={descriptionError ?? undefined}
              data-testid="request-description-field"
            >
              <textarea
                name="description"
                rows={5}
                value={description}
                onChange={(e) => {
                  setDescription(e.target.value)
                  if (descriptionError != null) setDescriptionError(null)
                }}
                data-testid="request-description"
              />
            </Field>
            <p className="caption lf-faint" data-testid="request-description-count">
              {t('maintenance.requests.descriptionCount', { count: codePoints(description), max: MAX_DESCRIPTION })}
            </p>
            <Select
              name="urgency"
              label={t('maintenance.requests.urgency')}
              width="s"
              value={urgency}
              options={URGENCIES.map((u) => ({ value: u, label: t(`maintenance.urgency.${u}`) }))}
              onChange={(v) => setUrgency(v as Urgency)}
            />
            <Field
              label={t('maintenance.requests.photos')}
              hint={t('maintenance.requests.photosHint', { max: MAX_PHOTOS })}
              optional
              group
              data-testid="request-photos-field"
            >
              <PhotoUploadPicker
                labels={{
                  choose: t('maintenance.requests.photosChoose'),
                  take: t('maintenance.requests.photosTake'),
                  drop: t('maintenance.requests.photosDrop'),
                  target: t('maintenance.requests.photosTarget'),
                }}
                onFiles={addPhotos}
                disabled={photos.length >= MAX_PHOTOS}
                disabledReason={t('maintenance.requests.photosCapReached', { max: MAX_PHOTOS })}
                inputTestId="request-photos-input"
              />
            </Field>
            {photos.length > 0 && (
              <ul className="lf-staged-list" data-testid="request-photos-list">
                {photos.map((p) => (
                  <StagedPhotoRow
                    key={p.key}
                    photo={p}
                    onRemove={() => setPhotos((all) => all.filter((x) => x.key !== p.key))}
                  />
                ))}
              </ul>
            )}
          </FormSection>
          <FormActions
            dirty={dirty}
            saving={save.isPending}
            primary={
              <Button variant="primary" size="md" type="submit" disabled={save.isPending} data-testid="request-save">
                {t('maintenance.common.save')}
              </Button>
            }
            secondary={
              <Button
                variant="ghost"
                size="md"
                onClick={cancel}
                data-testid="request-cancel"
              >
                {t('maintenance.common.cancel')}
              </Button>
            }
          />
        </form>
      </QueryStateBoundary>
    </>
  )
}
