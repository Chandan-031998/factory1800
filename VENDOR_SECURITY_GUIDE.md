# Vendor admin security

The admin UI uses the current Factory1800 Admin role and existing MFA flow. Data access and review mutations also check Admin membership and `aal2` inside each Supabase RPC. An admin who owns or is a member of a vendor account cannot moderate that account or its product submissions. Anonymous RPC access is revoked, and existing vendor row-level security remains enabled.

Account and document review metadata, category approvals and marketplace price are protected by database triggers. The approval transaction records the actor and outcome in `audit_logs` and writes the vendor notification together with the status update. Evidence related to an account under review is locked against member changes. Reviewed document rows are retained when a vendor submits a replacement. Support replies carry the signed-in author's ID, and a vendor cannot edit an admin reply.

The profile RPC projects bank metadata and an account-on-file indicator. It does not return the stored account number or bank verification path. The private asset RPCs only resolve existing records to configured private buckets. They enforce vendor-scoped object paths, and Storage policies permit authorised reads for signed URLs with a 60-second lifetime. Reviewed documents and locked product files cannot be changed through authenticated member Storage operations. The main shop's public media buckets are excluded from these read paths.

Seller product writes and the stock adjustment RPC check vendor approval. New product submissions also require an active, approved category. Price and approval changes run through the admin RPC. Marketplace publication, checkout allocation and payout execution are outside the implemented paths.

The test harness exercised the migrations against a fixture reconstructed from linked PostgreSQL metadata and used synthetic identities and objects. It did not exercise the live Storage service, real Seller Central authentication refresh, or deployed function permissions. Verify the bucket policies, signed preview, same-project seller access and reversibility in the isolated Supabase deployment before production review.
