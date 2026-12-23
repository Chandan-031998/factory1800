# Factory1800 delivery OTP · HD4

HD4 is implemented locally in the storefront, Admin delivery review and the existing Factory1800 Logistics Partner Portal. Migration 112 was tested on an isolated local database. The hosted applications and database were left untouched.

| Who | Workflow |
| --- | --- |
| Customer | In authenticated Order Details, request a six-digit code for an eligible out-for-delivery parcel. The code is shown on that response and expires after ten minutes. Requesting a replacement invalidates the previous code. |
| Managed rider | On the current out-for-delivery job, enter the code given by the customer at the doorstep. The portal displays the backend outcome and keeps the existing delivery proof and exception controls available. |
| Authorized staff | Review the code verification in the existing delivery proof queue. Approve, reject or request corrections. When the customer cannot use a code, review the existing private photo or signature proof, or handle the delivery exception. |

A verified code submits proof for staff review by default. Automatic confirmation has a private rollout setting that defaults to off. When explicitly enabled, consumption and the canonical delivery transition commit in one transaction. A mandatory photo or signature policy always takes precedence. The order completes only when the existing fulfilment rules say its parcels are complete.

The delivery challenge is scoped to the order owner, parcel, verified handover and current approved rider assignment. The database keeps keyed verification data and rate-limit records. The rider portal and Admin views receive outcomes and proof metadata. OTP verification uses the current shipment and payment gates without changing payment verification, COD collection, refunds, settlement approval or warehouse stock commitment.

The trusted-backend SmsHorizon adapter is disabled. It defines delivery OTP, order confirmation, out-for-delivery, delivery confirmation and WhatsApp utility messages. Its implementation makes no network calls and reads no provider credentials.

- [Migration 112](supabase/migrations/202612230112_hd4_delivery_otp.sql)
- [Security contract](FACTORY1800_HD4_OTP_SECURITY_CONTRACT.md)
- [Test results](FACTORY1800_HD4_OTP_TEST_RESULTS.md)
