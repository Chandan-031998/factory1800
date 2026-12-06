export interface PaymentProvider{createPayment(orderId:string):Promise<{redirectUrl:string}>;verifyPayment(payload:unknown):Promise<void>}
export const razorpayProvider:PaymentProvider={async createPayment(){throw new Error('Razorpay is not configured. Online payment remains disabled.')},async verifyPayment(){throw new Error('Razorpay webhook verification is not configured.')}}
