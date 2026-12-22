# Logistics Partner Portal LP1 security matrix

| Identity | Application | Private documents | Dashboard | Review and invite | Dispatch, inventory and finance writes |
| --- | --- | --- | --- | --- | --- |
| Anonymous or unverified | Denied | Denied | Denied | Denied | Existing protection |
| Verified customer without membership | May start own application | Own linked files after application | Denied | Denied | Existing customer permissions |
| Pending applicant | Own registration and status | Own linked uploads | Denied | Denied | Denied |
| Applicant under review or rejected | Own status | Own eligible files, uploads closed | Denied | Denied | Denied |
| Approved partner at AAL1 | Status and MFA prompt | Denied | Denied | Denied | Denied |
| Approved active partner at AAL2 | Own partner summary | Own linked files | Own aggregate counts | Denied | Denied |
| Suspended partner | Suspended status | Denied | Denied | Denied | Denied |
| Warehouse staff | Existing warehouse workflow | Existing operational evidence only | Partner dashboard denied | Denied | Existing warehouse grants |
| AAL2 settings or Admin staff | Review application and membership | Scoped application evidence | Existing Admin dashboard | Allowed | Existing Admin and settings grants |

Invitations check the server-read verified email, expiry, prior acceptance and partner suspension. No role promotion occurs through registration. The shared generic customer role remains governed by storefront RLS. No application or portal tracking fields come from user-editable Auth metadata. No partner shipment mutation, customer contact data or settlement payment action is exposed in LP1.
