# Factory1800 Logistics Partner Portal LP4 implementation

Migration 107 connects the partner portal to the existing Admin logistics ledger, operational records and in-app notification events. The portal uses the LP2 enrollment switch, approved active membership, verified email and MFA.

- **Dashboard** offers Today, Last 7 Days, Last 30 Days and Custom Date Range in India time. It shows assignment activity, pickups, deliveries, exceptions, returns, approved statements, payments and outstanding amounts.
- **Settlements** shows draft and approved statements separately. Statement details list forward and reverse charges, approved adjustments, amounts paid, balances and parcel or return references. Eligible unallocated charges are shown as awaiting approval.
- **Transactions** shows recorded payments on approved statements with the date, amount, method and a masked reference. Admin records the method in the existing settlement ledger. Existing arithmetic, eligibility, approval and payment reference rules remain authoritative.
- **Reports** publishes filtered, paginated shipment, performance, exception, reattempt, RTO, reverse pickup and settlement activity. Charts reflect the filtered records. CSV export loads the full result set and protects text fields against spreadsheet formula interpretation.
- **Notifications** shows unread counts, read status and record links. Source operations generate stable events, and the inbox materializes upcoming pickup reminders within 24 hours. The portal loads the current authorized record when a link opens.

Admin performance uses verified delivery and warehouse-received return-to-origin outcomes. Submitted proof is excluded until staff verify delivery. The customer tracking, payment, Vendor and Custom Studio flows continue through their existing interfaces.

Implementation and verification took place locally. Hosted Supabase, external partner operations, production payment configuration and storefront COD were outside this phase.
