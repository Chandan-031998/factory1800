# Factory1800 Logistics & Shipments implementation

The expandable **Logistics & Shipments** sidebar group contains 12 pages for operations, configuration and finance. **Customer Orders** keeps a parcel summary and **View Shipment** opens the centralized workflow. The former shipping page redirects to Shipping Settings, and old return links preserve the selected case. Vendor Management keeps its separate shipment workspace.

## Admin operation

1. Create delivery partners and attach their private records under **Delivery Partners**. Set their operating type. Record capacity and commercial terms as partner details. View operational and settlement history from the partner links.
2. In **Serviceable Locations**, choose a method and register its pickup origin and confirmed destination routes. In **Shipping Rates**, configure the method, its verified PINs, base rate, free-shipping threshold and any location or weight override. Rates use rupee inputs and integer paise in PostgreSQL.
3. Use **Pending Dispatch** to prepare, pick, inspect and pack a verified order. Assign an eligible partner to each parcel. Record a pickup schedule, then the actual handover and tracking milestones. Optional uploaded handover and delivery evidence requirements live in **Shipping Settings**.
4. For an external courier, assign that courier and record its booking date, AWB, tracking URL, cost and ETA on the same parcel before recording handover. Record confirmation of an external cancellation before reassigning or voiding a booked parcel. Print parcel labels or export shipment data. Record private evidence and exception notes separately from the buyer-visible message.
5. Use **Returns & Reverse Pickup** to continue the existing approval, pickup, warehouse inspection, stock and refund workflow. Add reverse courier evidence and charges on the existing case. Use **Partner Settlements** to select eligible parcel and return charges, review and approve the statement, then record an actual bank payment reference. The application never initiates a transfer.

## Reporting and scope

The overview uses database-backed totals, periodically refreshed filters, city and partner breakdowns, status, daily and monthly volume, delivery outcome measures and outbound expenses. Operational reports export the filtered rows as CSV. The print action prints the current result page. Settlement history is bounded to the 100 most recent statements per selected partner, and each new statement takes up to 200 eligible lines. Commercial rate schedules, hours and capacity are staff-maintained reference information. Eligibility uses confirmation of coverage, an active partner, the delivery type and shipping rules. It does not automatically allocate capacity or apply per-kilometre commercial quotes.

The current design uses one dispatch origin per shipping method and an India checkout address. Current role mappings use AAL2 administrators for financial approval and payment recording. Milestone transitions, weight units and dimension units retain the existing controlled workflow and canonical grams and millimetres. Finance can document adjustments alongside source-linked charges. Accounting policy for additional charge categories, separate finance role provisioning if needed and invoice/retention rules are staging decisions.

## Validation and staging

See the [database dependencies](FACTORY1800_LOGISTICS_DATABASE_DEPENDENCIES.md) and [test results](FACTORY1800_LOGISTICS_TEST_RESULTS.md). Apply the backend changes to the isolated staging stack before testing the frontend. Verify genuine Supabase sign-in, uploaded-file transport, signed download expiry, printing on the warehouse device, partner capacity and actual pickup addresses. Validate real Mysuru/Bengaluru transit assumptions and reverse commercial terms using approved operating data. Run a separately approved Cashfree sandbox payment and refund exercise and compare statements and receipts with finance. Production migration, deployment, bank transfers and external courier bookings remain separate operational actions.
