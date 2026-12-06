# Product

<!-- impeccable:product-schema 1 -->

## Platform and stack

Responsive React, TypeScript, Vite, React Router, TanStack Query, Zustand, Supabase Auth/PostgreSQL/Storage/Edge Functions, and Playwright.

## Purpose and users

factory1800 is a premium mobile-first saree and coordinated-accessories storefront for customers in India. Customers can discover live published products, choose variants, save pieces, build complete looks, place trusted COD orders when enabled, track fulfilment, download private invoices, and request returns.

Staff use a separate role-verified administration area for catalogue, inventory, orders, customers, content, promotions, reports, settings and staff management.

## Trust and operational principles

- Supabase is the source of truth for published catalogue, customer records, orders, stock, content and roles.
- The browser never decides prices, discounts, tax, stock, payment state, refunds or privileges.
- Guest cart and wishlist state may be local; authenticated state is merged and revalidated.
- Demonstration fixtures are permitted only in development/testing and must be labelled or removed before production.
- Razorpay, Shiprocket, email and SMS remain disabled until their trusted server integrations are configured and verified.
- Existing editorial design is preserved unless a measured accessibility, responsiveness or usability defect requires correction.

## Brand commitments

Name: factory1800. Primary focus: women’s sarees, supported by blouses, jewellery and saree essentials. The interface should feel premium, elegant, minimal and editorial, with burgundy, ivory and antique-gold cues. “Complete the Look” is the signature coordinated-outfit experience.

## Current release status

Database migrations 001–018 are applied, but the project is not production-ready. See `TEST_REPORT.md` for verified results and blockers, including isolated credentialed testing, admin CRUD gaps, demonstration catalogue records, legal/business configuration, external providers, performance and operations.

## Accessibility

Support semantic HTML, keyboard operation, visible focus, sufficient contrast, reduced motion, accessible forms/dialogs, and layouts from 320 px upward without horizontal overflow.
