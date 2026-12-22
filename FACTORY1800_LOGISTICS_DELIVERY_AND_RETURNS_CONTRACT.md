# Factory1800 delivery and returns contract

| Workflow | Required sequence | Effect |
| --- | --- | --- |
| Delivery confirmation | Out for delivery → partner proof submitted → staff verifies, rejects or requests correction | Verification runs the canonical delivered transition. A correction or rejection can be followed by a new proof submission. |
| Delivery exception | Partner reports a timed attempt → staff investigates, approves reattempt or authorizes RTO | A report is private until staff publish a fixed update. Reattempts are tracked per attempt. |
| Return to origin | Staff authorize → partner acknowledges → return in transit → partner reports warehouse handover → staff verify receipt | Warehouse inspection can then record saleable, damaged, quarantined or missing units through the existing disposition transaction. |
| Reverse pickup | Approved return scheduled by staff → partner accepts or declines → optional availability → collection evidence → reverse transit → warehouse handover → staff verify receipt | Existing approved quantities, warehouse disposition and finance authorization govern subsequent action. |

For partner proof and exceptions, mutation targets are LP2 assignment IDs. Reverse operations target the LP3 reverse assignment ID. Staff reviews target the LP3 case ID. The mutation requires the current revision and a UUID operation identifier. An identical authorized retry returns the stored receipt. A conflicting or stale action fails and the interface refreshes its scoped record.

Partner uploads use `<account>/lp3/<kind>/<assignment-or-reverse-case>/<file-id>` in the private evidence bucket. Browser clients request a 120-second signed preview after Storage authorization. The owner-scoped storefront projection contains public statuses, references, timestamps and approved messages. Partner file paths, photographs, signatures, remarks, settlement details and bank information stay in their authorized operational scopes.

Cashfree activation and refunds remain in the existing finance workflow. There is no external OTP, SMS or shipment provider integration.
