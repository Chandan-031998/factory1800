/** Trusted-backend provider contract. Resolve the registered number from the order before dispatch. */
type ParcelMessage = {orderId:string;shipmentId:string;registeredPhone:string}
export type DeliveryMessage =
  | (ParcelMessage & {kind:'delivery_otp';code:string;expiresAt:string})
  | (ParcelMessage & {kind:'out_for_delivery'|'delivery_confirmation'})
  | {kind:'order_confirmation';orderId:string;registeredPhone:string}
  | (ParcelMessage & {kind:'whatsapp_utility';template:'delivery_otp';code:string;expiresAt:string})
  | (ParcelMessage & {kind:'whatsapp_utility';template:'out_for_delivery'|'delivery_confirmation'})
  | {kind:'whatsapp_utility';template:'order_confirmation';orderId:string;registeredPhone:string}

export type MessagingReceipt = {status:'disabled'} | {status:'sent';providerReference:string}

export interface DeliveryMessagingProvider {
  send(message: DeliveryMessage): Promise<MessagingReceipt>
}

// This adapter has no endpoint, secret reads, network calls, logging or queue writes.
export const smsHorizonDeliveryMessaging: DeliveryMessagingProvider = {
  async send() {
    return {status:'disabled'}
  },
}
