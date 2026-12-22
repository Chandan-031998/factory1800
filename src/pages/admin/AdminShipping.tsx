import { CoreShippingSettings } from './CoreShippingSettings'
import { DeliveryPartners } from './DeliveryPartners'

export default function AdminShipping() {
  return <>
    <header className="admin-page-header"><div><h1>Shipping Management</h1></div></header>
    <CoreShippingSettings/>
    <DeliveryPartners/>
  </>
}
