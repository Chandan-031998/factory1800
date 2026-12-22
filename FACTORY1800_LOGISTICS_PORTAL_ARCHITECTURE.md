# Factory1800 Logistics Partner Portal architecture

The separate React and TypeScript portal is in the sibling factory1800-logistics directory. It shares Supabase Auth and PostgreSQL with fact18 and has its own browser session key. The intended public origin is https://logistics.shopfactory1800.com.

Migration 104 adds applications, invitations and application documents around the existing delivery_partners registry. Approved membership links a verified Auth user ID and server-read email to that registry. An approved new partner starts inactive for courier operations until Admin confirms setup. An email-bound invitation attaches an existing registry entry after verification. Admin review lives under **Logistics & Shipments → Delivery Partners**.

LP1 aggregates read-only parcel activity from core_manual_shipment_details and shipments. It leaves the shipment and inventory transition path, existing operational document buckets, returns, order access rules and settlement ledger under their current authorities. LP1 returns neither shipping addresses nor customer contact fields. Admin and warehouse keep their existing operations. Existing Cashfree configuration remains gated.

## Integration contract

| RPC | Caller | Result |
| --- | --- | --- |
| core_logistics_portal_profile | Verified non-staff Auth identity | Application status, applicant-owned registration or permitted partner summary. Optional argument saves a pending application. |
| core_logistics_portal_document | Verified applicant | Own linked application documents. Optional type and path link a privately uploaded object. |
| core_logistics_portal_accept_invite | Verified recipient of an active invitation | Approved membership linked to the indicated delivery partner. |
| core_logistics_portal_dashboard | Approved active partner at AAL2 | Assigned, awaiting pickup, active and completed parcel counts scoped by partner ID. |
| core_logistics_portal_review | AAL2 settings staff or Admin | Paged review, private application details, explicit status change, or generation of an eligible invitation link. |

Portal registration uses the authenticated account email. App data contains no password, shared SMTP credential or service-role key. Supabase Auth uses its existing no-reply@shopfactory1800.com SMTP sender. The portal sends the recipient email and its own allowlisted redirect through the official SDK. Recovery only accepts a recovery session obtained from the emailed link. [Supabase recovery API](https://supabase.com/docs/reference/javascript/auth-resetpasswordforemail) · [Custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp) · [Redirect allowlist](https://supabase.com/docs/guides/auth/redirect-urls)
