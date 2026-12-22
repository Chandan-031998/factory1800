# Factory1800 LP4 database manifest

[Migration 107](supabase/migrations/202612220107_logistics_reporting_and_notifications.sql) follows baseline 106 and preserves migrations 001–106.

| Object | Purpose |
| --- | --- |
| Existing settlement approval and payment records | Adds approval timestamps and recorded payment methods to the existing ledger. Historical approved statements use audited approval time when available, with statement creation as the legacy fallback. Existing methods without a classification display as bank-referenced records. |
| `core_lp4_statements` and `core_lp4_transactions` | Private projections over existing forward and reverse settlement lines and ledger payments. |
| `core_lp4_outcomes` and `core_lp4_report_rows` | Private, structured, non-contact reporting projections. |
| `core_lp4_dashboard`, `core_lp4_report` and `core_lp4_statement` | Authorized partner views using account-derived membership. List requests are paged at 25 records. |
| `core_lp4_admin_performance` | Existing Logistics & Shipments analytics with order-management authorization and MFA. |
| `core_lp4_notifications` and `core_lp4_notification_reads` | Private partner notifications and per-account read marks. A unique partner and event key prevents duplicate notice generation. |
| `core_lp4_inbox` and `core_lp4_mark_notification` | Partner-scoped inbox, reminder materialization and read-state mutations. Writes recheck live eligibility. |
| Existing finance and parcel RPCs | The finance entry point keeps the original calculation and validation function. The parcel entry point adds the current authorized warehouse pickup schedule. |

The migration adds no payment ledger, outbound notification provider or scheduler. The inbox creates pending pickup reminders when an eligible partner opens or refreshes the portal.
