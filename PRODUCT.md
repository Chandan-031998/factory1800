# Product

<!-- impeccable:product-schema 1 -->

## Platform and stack

Responsive React, TypeScript, Vite, React Router, TanStack Query, Zustand, Supabase Auth/PostgreSQL/Storage/Edge Functions, and Playwright.

## Purpose and users

factory1800 is a premium mobile-first saree and coordinated-accessories storefront for customers in India. Customers can discover live published products, choose variants, save pieces, build complete looks, place prepaid Cashfree orders for serviceable local destinations, track fulfilment, download private invoices, and request returns.

Staff use a separate role-verified administration area for catalogue, inventory, orders, customers, content, promotions, reports, settings and staff management.

## Trust and operational principles

- Supabase is the source of truth for published catalogue, customer records, orders, stock, content and roles.
- The browser never decides prices, discounts, tax, stock, payment state, refunds or privileges.
- Guest cart and wishlist state may be local; authenticated state is merged and revalidated.
- Demonstration fixtures are permitted only in development/testing and must be labelled or removed before production.
- Launch uses Cashfree prepaid checkout and staff-managed delivery partners. Storefront COD defaults to disabled.
- Existing editorial design is preserved unless a measured accessibility, responsiveness or usability defect requires correction.

## Brand commitments

Name: factory1800. Primary focus: women’s sarees, supported by blouses, jewellery and saree essentials. The interface should feel premium, elegant, minimal and editorial, with burgundy, ivory and antique-gold cues. “Complete the Look” is the signature coordinated-outfit experience.

## Current release status

The local migration chain reaches 096. Hosted staging, Cashfree sandbox acceptance and physical delivery partner operations are pending. See the [Phase 5 readiness plan](FACTORY1800_CORE_PHASE5_RELEASE_READINESS.md).

## Product launch checklist

- [ ] Confirm approved Cashfree coverage, migration parity and isolated Auth and MFA acceptance.
- [ ] Configure active delivery partners, supported cities and PINs, customer shipping charges, free-shipping thresholds and ETAs.
- [ ] Verify COD is disabled, confirm historical booking holds and exercise staff handover, customer tracking and manual returns.
- [ ] Approve production activation and deployment separately after staging evidence is reviewed.

## Accessibility

Support semantic HTML, keyboard operation, visible focus, sufficient contrast, reduced motion, accessible forms/dialogs, and layouts from 320 px upward without horizontal overflow.
