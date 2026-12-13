import { useQuery } from '@tanstack/react-query'
import { orderService } from '../../services/orders'
import { Link } from 'react-router-dom'
import { companyConstitution, type BusinessIdentity } from './settings'
import { telephoneHref } from './support-contact'
import './business.css'

export function ParentLink({ identity, children }: { identity: BusinessIdentity; children?: React.ReactNode }) {
  return <a href={identity.parent_website} target="_blank" rel="noopener noreferrer">{children ?? identity.parent_brand}</a>
}

export function CompanyName({ identity }: { identity: BusinessIdentity }) {
  return <><strong>{identity.legal_name}</strong><br />({companyConstitution(identity)})</>
}

export function CorporateDetails({ identity, mode = 'full', showSupportMobile = true }: {
  identity: BusinessIdentity; mode?: 'full' | 'grievance' | 'seller'; showSupportMobile?: boolean
}) {
  const fields = [
    ['Registered Office', identity.registered_office],
    ...(mode === 'full' ? [
      ['Principal Business Address', identity.principal_address], ['Branch Addresses', identity.branch_addresses],
      ['Email', identity.business_email, 'mailto:'], ['Telephone', identity.telephone, 'tel:'], ['Fax', identity.fax],
    ] : []),
    ...(mode !== 'grievance' ? [['CIN', identity.cin], ['GSTIN', identity.gstin],
      ['Customer Support Email', identity.support_email, 'mailto:'],
      ...(showSupportMobile ? [['Customer Support Mobile', identity.support_mobile, 'tel:']] : [])] : []),
    ...(mode !== 'seller' ? [
      ['Grievance Contact', [identity.grievance_name, identity.grievance_designation].filter(Boolean).join(' · ')],
      ['Grievance Email', identity.grievance_email, 'mailto:'], ['Grievance Mobile', identity.grievance_mobile, 'tel:'],
      ['Grievance Telephone', identity.grievance_telephone, 'tel:'], ['Customer Support Hours', identity.support_hours],
    ] : []),
  ].filter(([, value]) => value)
  return fields.length ? <dl className="business-details">{fields.map(([label, value, scheme]) =>
    <div key={label}><dt>{label}</dt><dd>{scheme ? <a href={scheme === 'tel:' ? telephoneHref(value) : scheme+value}>{value}</a> : value}</dd></div>)}</dl> : null
}

export function DirectSeller({ identity }: { identity: BusinessIdentity }) {
  return <section className="business-seller" aria-label="Seller information">
    <p><strong>{identity.brand_name}</strong><br />A Venture of <ParentLink identity={identity} /></p>
    <p>Sold by<br /><CompanyName identity={identity} /></p>
    <CorporateDetails identity={identity} mode="seller" />
    <Link to="/legal-information">Legal information</Link>
  </section>
}

export function OrderSeller({ orderId, identity }: { orderId: string; identity: BusinessIdentity }) {
  const seller = useQuery({ queryKey:['order-sellers',orderId], queryFn:() => orderService.sellers(orderId), retry:false })
  if (!seller.data) return seller.isError ? <p>Seller details are temporarily unavailable.</p> : null
  if (!seller.data.length) return <DirectSeller identity={identity}/>
  return <section className="business-seller" aria-label="Seller information">
    <h3>Sold by</h3>
    {seller.data.map((item, index) => <p key={index}><strong>{item.name}</strong>
      {item.storeName && item.storeName !== item.name && <><br/>{item.storeName}</>}
      {item.gstin && <><br/>GSTIN {item.gstin}</>}</p>)}
    <Link to="/contact-us">Request seller details</Link>
  </section>
}
