export const logisticsSections = [
  ['Shipment Overview','overview'],
  ['All Shipments','shipments'],
  ['Pending Dispatch','dispatch'],
  ['Delivery Partners','partners'],
  ['Rider Management','riders'],
  ['Same-day Delivery','same-day'],
  ['Courier Bookings','couriers'],
  ['Serviceable Locations','locations'],
  ['Shipping Rates','rates'],
  ['Proof of Delivery','proof'],
  ['Delivery Exceptions','exceptions'],
  ['Returns & Reverse Pickup','returns'],
  ['Partner Settlements','settlements'],
  ['Logistics Reports','reports'],
  ['Shipping Settings','settings'],
] as const

export type LogisticsSection=(typeof logisticsSections)[number][1]

export const logisticsRoot = '/admin/logistics'

export function logisticsOrderPath(orderId:string,parcel?:string|null) {
  return `${logisticsRoot}/orders/${orderId}${parcel ? `?parcel=${encodeURIComponent(parcel)}` : ''}`
}
