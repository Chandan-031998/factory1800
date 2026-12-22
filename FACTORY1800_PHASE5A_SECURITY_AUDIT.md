# Factory1800 Phase 5A security audit

| Boundary | Result | Evidence |
| --- | --- | --- |
| Customer ownership | PASS / MOCKED | SQL denies another buyer’s order and payment status. Tracking exposes a sanitized projection. Browser coverage checks a foreign order denial and clears the previous cart when switching accounts. |
| Staff access | PASS / MOCKED | Scoped staff roles and AAL2 gates exercised in SQL. A browser MFA challenge resumes the requested Vendor route. |
| Private invoices and return evidence | PASS / BLOCKED | SQL verifies private buckets, invoice owner and authorized staff access, AAL1 and anonymous denials, plus scoped return evidence. Invoice Edge source checks the caller and issues five-minute signed URLs. Actual PDF generation and signed URL transport require the full staging runtime. |
| Payments | PASS / MOCKED | Redirect and manual status changes do not settle a payment. Tests cover signature rejection, duplicates, late captures, review holds and verified refund completion. |
| Shipping and inventory | PASS / MOCKED | Buyer cannot update parcels or read private partner fields. Qualified personnel record valid transitions. Concurrent handover commits stock once. |
| Client artifact | PASS | The generated JavaScript scan returned no Cashfree credential variables, service-role variable, Cashfree sandbox endpoint, retired carrier endpoint or credentials header. |
| Retired carrier | PASS | Runtime source and Edge configuration contain no active Shiprocket adapter, webhook, booking or configuration. Historical SQL and booking evidence remain. SQL verifies retired privileges and holds. |
| Hosted infrastructure | BLOCKED | Hosted grants, actual signed URL expiry, two-device revocation, SMTP, secrets, Edge routing and provider settings require separate isolated staging approval. |

The refund submission guard is service-role only. Customer and staff permissions were verified with local role and claim fixtures. Hosted JWT issuance and actual provider receipt delivery remain staging checks.
