# Vendor approval workflow

Open **Vendor Management → Pending Approvals** and select **Review vendor**. The queue uses the linked database status and onboarding submission flag. Existing submissions that predate the migration have no reliable submitted-at timestamp and display a blank date.

1. Select **Start review**. The account moves from `pending_verification` to `under_review`. Seller-side evidence edits are locked during review.
2. Review the business and owner information, registered, pickup and return addresses, bank information, applicable tax evidence and the owner's agreement acceptance. Bank account numbers stay masked. Review the latest uploaded file for each document type using the private preview.
3. Verify valid documents and approve the requested active categories. The database checks configured category and parent category document requirements. Rejected or replaced documents keep their review records.
4. Select **Approve vendor** when all outstanding checks are cleared. Enter remarks and confirm that you reviewed the applicable evidence. The backend independently checks the current state and required records, locks the vendor row and atomically records approval, the admin identity, timestamps, remarks, a Seller Central notification and an audit entry.

Use **Request corrections or documents** with specific instructions to return the account to `draft` and reset the completion flag. After the vendor corrects its permitted onboarding information, it can submit again. Use **Reject vendor** with a reason for a rejected application. Existing evidence and review activity remain available. The system records new submissions with their own submission timestamp.

Approved sellers can submit products in approved categories. Suspension keeps historical records readable and blocks seller-side product and stock writes in the database. Reactivation requires prior recorded approval and current evidence checks. The existing vendor order policies allowed vendors to read assigned orders, and no vendor order write path was found in the linked schema.

The live pending registration has no linked onboarding evidence. Its completion flag does not satisfy approval checks.

For additional categories, review the category-specific document list and readiness in the Categories section. Request corrections there to notify the vendor without resetting its account or other approvals. Migration 028 applies these checks inside the database, including inherited requirements and document expiry. See the [Seller Central setup](VENDOR_SELLER_CENTRAL_SETUP.md).
