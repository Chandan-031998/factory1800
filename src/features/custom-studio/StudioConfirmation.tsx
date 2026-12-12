import { useQuery } from '@tanstack/react-query'
import { Link, useLocation, useSearchParams } from 'react-router-dom'
import { Button } from '../../components/common/Button'
import { useAuth } from '../../context/AuthContext'
import { usePageMeta } from '../../hooks/usePageMeta'
import { loadStudioRequest, studioOrdersKey } from './api'
import { studioPath } from './config'
import { isStudioId } from './draft'
import './studio.css'

export default function StudioConfirmation() {
  const [params] = useSearchParams()
  const location = useLocation()
  const { user, loading } = useAuth()
  const id = params.get('request')
  const confirmation = useQuery({
    queryKey: [...studioOrdersKey, 'detail', user?.id, id],
    queryFn: () => loadStudioRequest(id!, user!.id),
    enabled: isStudioId(id) && Boolean(user),
    retry: false,
  })
  usePageMeta('Customisation request status', 'Factory1800 Custom Studio request submission status.', { noindex: true })
  if (isStudioId(id) && (loading || (user && confirmation.isPending))) {
    return <div className="shell studio-status" role="status">Checking your submission…</div>
  }
  if (isStudioId(id) && !user) return <section className="shell studio-status">
    <h1>Sign in to view your request</h1>
    <Link className="button button--primary" to="/login" state={{ from: location.pathname + location.search }}>Sign in</Link>
  </section>
  if (!confirmation.data?.reference || !confirmation.data.submitted_at) return <section className="shell studio-status">
    <h1>No confirmed submission to show</h1>
    <p>Check My Custom Orders to see your saved drafts and submitted requests.</p>
    <Button to={user ? '/account?tab=custom-orders' : studioPath}>{user ? 'My Custom Orders' : 'Custom Studio'}</Button>
  </section>
  return <section className="shell studio-status">
    <h1>Customisation request received</h1>
    <p>Your reference is <strong>{confirmation.data.reference}</strong>.</p>
    <div className="studio-actions">
      <Button to={`/account/custom-orders/${id}`}>View request</Button>
      <Button to="/account?tab=custom-orders" variant="outline">My Custom Orders</Button>
    </div>
  </section>
}
