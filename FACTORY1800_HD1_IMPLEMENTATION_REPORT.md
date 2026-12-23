# Factory1800 managed riders · HD1 implementation

HD1 adds **Rider Management** under **Admin → Logistics & Shipments** and a **Factory1800 delivery rider** application type in the existing Logistics Partner Portal. Rider operations use the existing Supabase identity, delivery partner, shipment, evidence, reporting and settlement workflows.

## Onboard and manage a rider

1. Create a city and a delivery zone with serviceable six-digit PINs. Add a pickup hub with a local address and daily opening and closing times in India time. A PIN can belong to one zone per city.
2. The rider creates and verifies a portal account, then chooses **Factory1800 delivery rider**. Admin can also create an email-bound rider invitation link from **Rider onboarding**. Accepting that invitation opens the rider application and leaves operational access subject to review.
3. The rider enters a personal name, mobile number, residential address, requested coverage and vehicle information. A company name and GSTIN are unnecessary. Photos are optional. Motor vehicle applications need a driving licence and vehicle document. Bicycle applications need identity evidence reviewed by Admin. Staff review the private files before approving the application.
4. Approval creates an inactive registry record and a unique **F18-R-…** Rider ID. Admin assigns a city and zone, can select a same-zone pickup hub, and then saves the rider as **Active** and **Available for new assignments**. The directory also shows joining date, verification state and suspension status.
5. If payouts require bank details, Admin enters the beneficiary, account and IFSC in the rider record. The directory displays only the account’s last four digits. Admin can replace or clear the saved details.
6. Approved active riders still require LP2 enrollment, the existing pilot switch and an MFA-verified session to access operational portal routes. Rider Management surfaces enrollment and pilot status alongside the rider record. HD1 makes no rollout changes automatically.

## Dispatch and history

New forward and reverse assignments validate an available, active, approved managed rider against the order’s city, state and PIN in the assigned zone. The existing shipping method, serviceability, inspected-package, return eligibility, inventory and payment checks still run. Where a method uses explicit partner coverage, add the applicable rider coverage through the existing **Serviceable Locations** screen. An HD1 zone does not publish checkout coverage or shipping rates.

Availability affects new assignments. A zone change preserves the rider’s existing assigned parcel and shipment reference. Suspension revokes operational access and the ability to request new document previews. Previously signed links expire on their existing timer. Historical courier records and the financial ledger retain their existing references.

Hub hours describe the daily local pickup window. Automated scheduling, routing, geolocation, payment initiation and SMS messaging are outside HD1.

## Rollout status

Implementation and testing were local. HD1 introduces no automatic pilot enablement, enrollments, payment-provider changes, SMS setup, or new COD behavior. Hosted data, Auth, Storage, email delivery and external access settings were not exercised.

- [Database manifest](FACTORY1800_HD1_DATABASE_MANIFEST.md)
- [Test results](FACTORY1800_HD1_TEST_RESULTS.md)
