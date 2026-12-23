import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { requireSupabase } from '../../lib/supabase'
import type { DeliveryPartner } from '../../services/localDelivery'

type Rollout = {
  pilot_enabled: boolean
  partner_enrolled: boolean | null
  partner_eligible: boolean | null
}

const queryKey = ['admin', 'logistics-portal-rollout']

async function rollout(args: { target?: string; desired?: boolean }) {
  const { data, error } = await requireSupabase().rpc('core_logistics_portal_rollout', args)
  if (error?.code === 'PGRST202') throw new Error('Portal access controls require migration 108.')
  if (error) throw new Error(error.message)
  return data as Rollout
}

export function LogisticsPortalAccess({ partner, showPilotControl = true }: {
  partner: Pick<DeliveryPartner,'id'|'name'> | null
  showPilotControl?: boolean
}) {
  const client = useQueryClient()
  const target = partner?.id
  const status = useQuery({
    queryKey: [...queryKey, target],
    queryFn: () => rollout(target ? { target } : {}),
    retry: false,
  })
  const save = useMutation({
    mutationFn: rollout,
    onSuccess: () => client.invalidateQueries({ queryKey }),
  })
  const current = status.data
  const error = save.error ?? status.error
  const busy = save.isPending || status.isFetching

  return <section className="admin-assignment-card" aria-label="Logistics Portal access">
    <h3>Logistics Portal access</h3>
    {error && <p role="alert" className="admin-error">{error.message}</p>}
    {status.isPending && <p role="status">Checking portal access…</p>}
    {current && <>
      <p>Portal pilot is <strong>{current.pilot_enabled ? 'enabled' : 'disabled'}</strong>.</p>
      {showPilotControl && <button type="button" className="admin-button" disabled={busy} onClick={() => {
        const desired = !current.pilot_enabled
        const prompt = desired
          ? 'Enable portal operations for all enrolled partners who meet the access requirements?'
          : 'Pause portal operations for all enrolled partners?'
        if (window.confirm(prompt)) save.mutate({ desired })
      }}>{current.pilot_enabled ? 'Disable portal pilot' : 'Enable portal pilot'}</button>}
      {partner ? <>
        <p><strong>{partner.name}</strong> {current.partner_enrolled ? 'is enrolled in the portal.' : 'is awaiting portal enrollment.'}</p>
        {!current.partner_eligible && <p>Enrollment requires an active partner with an approved application and a verified email.</p>}
        {current.partner_enrolled && current.partner_eligible && <p>{current.pilot_enabled
          ? 'The partner can use the portal after completing authenticator verification.'
          : 'This partner can use the portal once the pilot is enabled and their session passes authenticator verification.'}</p>}
        <button type="button" className="admin-button" disabled={busy || (!current.partner_enrolled && !current.partner_eligible)}
          onClick={() => {
            const desired = !current.partner_enrolled
            if (desired || window.confirm(`Remove portal access for ${partner.name}?`)) save.mutate({ target, desired })
          }}>{current.partner_enrolled ? 'Remove portal enrollment' : 'Enroll in portal'}</button>
      </> : <p>Select a delivery partner to manage their portal enrollment.</p>}
    </>}
  </section>
}
