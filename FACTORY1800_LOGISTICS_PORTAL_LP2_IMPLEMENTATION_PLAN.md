# Logistics Partner Portal LP2 plan

Start after LP1 staging review and explicit approval of the operational access rules.

1. Add a paged, assignment-scoped parcel projection. Show the minimum address/contact fields for a parcel only during its active assignment. Define retention and redaction after completion, reassignment or suspension.
2. Add narrowly scoped, idempotent pickup acknowledgement and milestone proposals. Reuse the existing parcel state machine and audit records. Define which changes need Admin or warehouse approval, especially stock commitment at physical handover.
3. Add partner evidence uploads with assignment-bound object policies and short-lived signed links. Verify loss of access when an assignment ends.
4. Build delivery, exceptions and reverse pickup views using existing order and return records. Preserve warehouse inspection and verified cash refund controls.
5. Expose partner-owned statements and payment history as read-only. Keep approval, bank payment recording and inventory mutation with their existing authorized roles.
6. Verify isolation between two partner identities, stale claims and suspensions, reassignment races, retry semantics, customer contact minimization and multi-parcel dispatch. Validate the real Auth sender, redirect allowlist and Mailpit or approved staging inbox, then complete an operational review.
