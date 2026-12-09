import { Button } from '../../components/common/Button'
import { usePageMeta } from '../../hooks/usePageMeta'
import { studioPath } from './config'
import './studio.css'

export default function StudioConfirmation() {
  usePageMeta('Customisation request status', 'Factory1800 Custom Studio request submission status.', { noindex: true })
  return <section className="shell studio-status">
    <h1>Online submission opens in Phase 2</h1>
    <p>No request has been sent. You can use the studio to prepare and review a brief, or contact us to discuss your customisation.</p>
    <div className="studio-actions">
      <Button to={`${studioPath}/request`}>Open the request form</Button>
      <Button to="/contact" variant="outline">Contact us</Button>
    </div>
  </section>
}
