# Factory1800 Custom Studio Phase 4

## Workflow

1. Sign in with the account linked to an approved vendor. Open **My account → Seller Custom Orders**, or visit `/seller/custom-orders` directly. The vendor account owner enters capabilities, supported Studio categories, materials, services, capacity, minimum quantities, lead times and availability. Save the profile before uploading portfolio images. Changes to a saved profile return it to eligibility review.
2. An MFA-verified administrator opens **Custom Studio → Manufacturers** to review the profile and configure each category’s production stages and inspection requirement. The default template includes inspection. Confirmed orders keep a snapshot of the template in effect at confirmation.
3. Open a submitted request and select **Manufacturing**. For outsourced production, invite one or more eligible vendors with a deadline and manufacturing instructions. Select any measurements and individual files the vendors need. Vendors can accept, decline, ask for clarification and submit or revise their quotes. Compare the latest vendor quotes, capacity and recorded delivery performance, then select one manufacturer. Use **Factory1800 internal production** for an order made in-house.
4. Set the customer selling price in **Quotations**. After the customer accepts that quotation, approves the latest design and pays the required advance, verify the payment and use **Start production**. Outsourced release gives the selected vendor access to the order and opens their settlement at the agreed quote value.
5. Track production updates and evidence in **Production**. The vendor or admin submits inspection results and photos for review. An administrator records the inspection decision and approves changes to dates or manufacturing costs. Required inspections must pass before the order reaches dispatch. An approved vendor fulfiller requires a verified delivery address from the administrator before shipping. Factory1800 manages shipping by default.
6. Record courier, tracking and dispatch details. The customer can track their shipment in **My Custom Orders** or enter the Studio reference on **Track your order**. Confirm delivery before completing production. Record externally paid vendor advances and balances in the production settlement. Vendors see their payable, paid and outstanding balances.

Seller Central’s frontend is maintained outside this repository. Its navigation can link to the workspace on the storefront origin. That workspace uses the existing Supabase project and vendor membership and will prompt for sign-in if the browser has no session on that origin.

## Database and access

| Records | Purpose |
| --- | --- |
| `customisation_vendor_capabilities`, `customisation_vendor_capability_categories`, `customisation_production_templates` | Eligibility, availability, supported categories and stage templates. |
| `customisation_vendor_assignments`, `customisation_vendor_quotations`, `customisation_vendor_quotation_items` | Scoped invitations and immutable vendor quote versions. The customer quotation and its selling price remain in Phase 3 records. |
| `customisation_production_orders`, `customisation_production_updates`, `customisation_quality_inspections`, `customisation_shipments` | Release, progress, evidence, QA and delivery for the existing Studio production order. |
| `customisation_vendor_settlements`, `customisation_vendor_settlement_payments` | Agreed manufacturing cost, approved adjustments and verified external payout entries. Values use integer paise. |
| `customisation_manufacturing_files`, `customisation_workflow_events`, `audit_logs` | Private storage reservations and an audit history for capability review, configuration, assignments and production. |

Direct table access uses RLS and restricted grants. Scoped RPCs verify approved `vendor_users` membership or the existing MFA-backed Studio admin permission. Vendor cost and settlement data are available to the relevant vendor and authorised administrators. The customer tracking projection contains stage and shipment information. Only the selected vendor approved for fulfilment receives a verified recipient address and delivery phone.

Portfolio, production and inspection images use the private `customisation-manufacturing` bucket. Reference and approved design previews use the existing private Studio buckets. Access is limited by the related assignment and release state, and the portal generates short-lived signed links. Shipping and settlement actions record dispatch and payment data. Courier booking and payout initiation are handled externally. The comparison shows completed and on-time Studio orders. A verified vendor rating source was unavailable in this repo.

## Rollout and verification

Apply [migration 032](supabase/migrations/202612120032_custom_studio_vendor_production.sql) after the vendor foundation and Studio migrations 030 and 031, then deploy the frontend. Migration 032 uses the existing production records. Previously confirmed or active internal orders use the default production stages. Existing completed orders remain complete. Run the hosted smoke test with an admin, two approved vendor accounts and a customer before production rollout.

Run [the Phase 4 SQL regression](supabase/tests/custom_studio_phase4.test.sql) against a disposable database with the migrations applied. It covers individual and batch eligibility checks, batch rollback, bidding and isolation, internal and outsourced release, stage and inspection gates, shipment visibility, and vendor payables. [The Chromium regression](e2e/studio-manufacturing.spec.ts) covers the vendor entry point, private quote submission, membership gating, and customer tracking with mocked Supabase responses.

Five Phase 4 SQL scenarios and five Phase 3 regression scenarios passed in disposable PostgreSQL with simulated Supabase Auth and Storage. Twenty Chromium tests, eight unit tests, TypeScript, ESLint and the production build passed. Vite emitted its bundle-size warning. Hosted Storage, the external Seller Central navigation and the production rollout still need verification.
