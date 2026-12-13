# Factory1800 business and legal rollout

Implemented locally for the Factory1800 storefront operated by ARHA GROUPS (OPC) PRIVATE LIMITED. The business record uses the brand and company details supplied for this project. Production data and deployment were outside this local implementation.

## Changes

| Area | Files |
| --- | --- |
| Central business settings, legal content, seller displays, grievance UI and admin compliance | `src/features/business/{settings.ts,Identity.tsx,business.css,policies.ts,BusinessAdmin.tsx,grievance.ts,GrievanceForm.tsx,GrievanceAdmin.tsx}` |
| Public routes, footer, metadata, sitemap and contact form | `src/App.tsx`, `src/pages/InfoPage.tsx`, `src/components/layout/Footer.tsx`, `src/hooks/usePageMeta.ts`, `src/services/content.ts`, `scripts/generate-sitemap.mjs` |
| Admin integration and data types | `src/pages/admin/AdminSettings.tsx`, `src/components/admin/AdminLayout.tsx`, `src/lib/adminMfa.ts`, `src/types/database.types.ts` |
| Checkout, order tracking, invoices, refund records, receipts and transactional email | `src/pages/{Account,Checkout,TrackOrder}.tsx`, `src/pages/admin/vendors/VendorOperationalDetail.tsx`, `src/services/orders.ts`, `src/features/studio-commerce/api.ts`, `supabase/functions/generate-invoice/index.ts`, `supabase/functions/studio-documents/{document,index}.ts`, `supabase/functions/studio-email/index.ts` |
| Sponsored listings, country of origin, importer details and prior prices | `src/pages/admin/AdminProductEditor.tsx`, `src/pages/ProductDetails.tsx`, `src/components/products/{ProductCard,ProductQuickView,SearchOverlay}.tsx`, `src/services/product.ts`, `src/types/index.ts` |
| Grievance intake | `supabase/functions/submit-grievance/index.ts`, `supabase/config.toml` |

Legacy information paths redirect to the new public paths. The sitemap generator lists the canonical paths. The operator and storefront share one Schema.org organization identity with a distinct `Brand` entry. [Schema.org OnlineStore](https://schema.org/OnlineStore)

## Additive migrations

| Migration | Purpose |
| --- | --- |
| `202612130034_business_identity.sql` | Seeds known business identity, reserves public identity and private series settings, validates writes under existing MFA permissions and adds policy publishing and audit history. |
| `202612130035_grievances.sql` | Adds complaint records, deadlines, private evidence storage, status history and staff-only access. |
| `202612130036_business_invoices.sql` | Allocates sequential April–March invoice numbers with retry-safe reservations, preserves historical invoices, resolves linked vendor names, and adds an admin-managed seller GSTIN, and extends the existing transactional outbox. |
| `202612130037_listing_disclosures.sql` | Records published variant price history and serves sponsored, importer, origin and verified prior-price disclosures. Price reductions display once sufficient price history exists. |

## Readiness checklist

| Status | Items |
| --- | --- |
| Completed locally | Corporate disclosures, About and Contact pages, policy routes, operator structured data, authorised settings and policy approval, recorded complaint copy, deadline alerts and private evidence. |
| Missing verified business information | Registered office, principal business and return addresses. CIN and applicable GSTIN. Official and support emails, mobile and landline numbers, and support hours. Grievance officer name, designation, email, mobile and landline. Branch addresses, fax and social links if applicable. |
| Requires administrator action | Enter disclosures, approve and date policies after review, assign staff to monitor and contact complainants, configure the email relay and opt in to order confirmation emails, and populate verified listing data. The complaint workflow supplies a download on submission, and staff communicate and record acknowledgements and resolutions. |
| Requires legal or CA verification | Confirm the consumer-facing terms, grievance operation, privacy scope and retention, Legal Metrology declarations, actual seller and GST data, and tax invoice, credit note, receipt and refund issuance. Confirm which obligations apply to the platform as operated. |

Rule 26 specifies homepage disclosures including the registered office, CIN and contact details. The platform displays these in the footer as administrators enter verified data. [Companies Act 2013](https://www.mca.gov.in/content/dam/mca/pdf/CompaniesAct2013.pdf), [Companies (Incorporation) Third Amendment Rules](https://upload.indiacode.nic.in/showfile?actid=AC_CEN_22_29_00008_201318_1517807327856&filename=Companies+%28Incorporation%29+Third+Amendment+Rules%2C+2016.pdf&type=rule#page=10)

The complaint queue tracks acknowledgement within 48 hours and resolution within one calendar month of receipt in India. The 1 January 2027 amendment also covers complaint copies, sponsored listings, lowest prior 30-day price, imported goods, invoice seller prominence, National Consumer Helpline convergence and annual dark-pattern self-audit. Confirm marketplace ranking, seller disclosures, pricing promotions beyond listed prices and the operational obligations before launch. [E-Commerce Rules 2020](https://consumeraffairs.gov.in/public/upload/files/E%20commerce%20rules_1732703966.pdf#page=9), [E-Commerce Amendment Rules 2026](https://consumeraffairs.gov.in/public/upload/files/E%20Commerce%20Amendment%20Rules%202026_1789128659.pdf#page=5)

For linked marketplace orders the app shows the linked vendor’s business name and routes invoicing to the seller. An administrator can enter the vendor’s independently verified GSTIN under Seller invoice registration in the linked vendor order. Linked customers can see that seller GSTIN once configured. Seller-issued invoices need an agreed delivery process before marketplace launch. The direct-sales series uses stored business details and retains the existing GST calculations. Have a CA verify numbering, document content and timing against the applicable rules. [CBIC GST invoice rules](https://cbic-gst.gov.in/hindi/gst-invoice-rules.html)

Imported product information is editable in the product editor. Confirm which products are imported and complete the required declarations. The separate Legal Metrology searchable and sortable country-of-origin rule is effective 1 July 2027 and remains a follow-up. Review the DPDP commencement timeline and confirm retention, deletion, consent and third-party processing against actual operations. [Legal Metrology overview](https://consumeraffairs.gov.in/index.php/pages/legal-metrology-overview), [Legal Metrology 2026 amendment](https://consumeraffairs.gov.in/public/upload/files/2026.4.27%20PCR%202nd%20COO%20from%201.7.2027_1777348681.pdf#page=2), [DPDP Rules and enforcement timeline](https://www.meity.gov.in/documents/act-and-policies/digital-personal-data-protection-rules-2025-gDOxUjMtQWa?pageTitle=Digital-Personal-Data-Protection-Rules-2025686cadad39.pdf)

## Verification

- TypeScript production build and lint passed. The build emitted a bundle-size warning.
- All 10 existing unit tests passed.
- All four migrations ran against an isolated PostgreSQL/WASM fixture built from the repository’s base migrations with vendor and Custom Studio fixture tables. Checks exercised public versus private settings, MFA and role permissions, policy publishing, complaint reference and history, private bucket access, invoice retry and sequencing, recorded receipts and refunds, marketplace attribution and the prior-price calculation.
- Chromium passed at 320 px and 1440 px using the built storefront and mock Supabase responses. Checks covered corporate disclosures, parent link and favicon, legal navigation and redirects, structured data, complaint submission and download, unauthenticated admin and checkout redirects, authorised admin address preview and save, and customer receipt and refund downloads using mocked endpoints.
- The complaint Edge handler passed isolated checks for file signature validation, generated private paths, complaint copies and failed-submission cleanup.
- Storefront and Custom Studio receipt and refund documents use recorded transactions. Confirm CA-approved statutory refund and credit note procedures separately.
- Full integration against a deployed Supabase instance, signed-in live checkout and marketplace orders, live PDF delivery and transactional email delivery remain unverified. Use an isolated staging environment with verified business records for those checks.
