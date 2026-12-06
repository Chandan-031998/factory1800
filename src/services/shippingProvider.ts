export interface ShippingProvider{createShipment(orderId:string):Promise<{trackingNumber:string}>;cancelShipment(orderId:string):Promise<void>}
export const shiprocketProvider:ShippingProvider={async createShipment(){throw new Error('Shiprocket is not configured. Use manual shipment management.')},async cancelShipment(){throw new Error('Shiprocket is not configured.')}}
