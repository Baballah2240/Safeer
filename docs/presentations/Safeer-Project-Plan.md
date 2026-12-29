# Safeer Project Plan and Technology Stack

**Status as of 22 November 2026** · Safeer is in active development. The current focus is the **Global section**. This plan uses Global to mean the platform-wide administrator workspace. Confirm the remaining screens and reports before treating the proposed tasks below as release commitments.

Safeer supports passenger transport across multiple bus companies. Passengers search for trips, reserve seats, and view tickets. Company staff manage routes, vehicles, trips, counter payments, refunds, luggage, and shipments according to their roles. Drivers work with assigned trips and validate boarding. Staff record payments through the counter workflow.

## Current project scope

| Area | Current baseline |
| --- | --- |
| Passenger website and Android app | Trip search, seat reservations, and booking or ticket access. The website and Android app have distinct feature sets. |
| Company staff website | Company setup, routes, fleet, trip scheduling, bookings, ticketing, counter payments, refunds, luggage, shipments, and reports. |
| Driver Android app | Assigned-trip workflows and ticket checks for boarding. |
| Global administration | The documented baseline includes a Super Administrator overview, company and account counts, booking and departure figures, collections by currency, company management links, and bilingual public notices. Further Global work is in progress. |

The public Android release used as the technology baseline is v0.27.0. A previous local verification run passed 28 unit tests, 153 PostgreSQL integration tests, and 32 browser suites on an older workspace checkout. A fresh run is part of the plan for Global changes. [Public release](https://github.com/Baballah2240/Safeer/releases/tag/v0.27.0) · [Platform administration workflow](https://github.com/Baballah2240/Safeer/blob/v0.27.0/docs/workflows/PLATFORM_ADMINISTRATION.md)

## Global section plan

| Step | Work | Acceptance check |
| --- | --- | --- |
| 1. Confirm scope | List the remaining Global screens, actions, and reports. Agree on which figures and filters each screen needs and which roles can use it. | Every item has an agreed definition and permission rule. |
| 2. Finish the overview | Review company status, account totals, bookings, scheduled departures, payments, and refunds. Add or refine the agreed reports and navigation. | Totals match test records. Global dates follow UTC, currencies stay separate, and scheduled departures are labeled accurately. |
| 3. Verify administrator access | Connect approved actions to existing company, account, role, notice, and audit workflows. Enforce permissions on the API as well as in the interface. | Authorized administrators can finish each workflow. Company staff and support users cannot open platform-wide reports or settings. Sensitive actions are audited. |
| 4. Check both interface languages | Review English and Arabic on desktop and mobile-sized browsers, including filters, dates, finance labels, and empty or error states. | English reads left to right and Arabic reads right to left. Both layouts remain usable with long labels and realistic figures. |
| 5. Verify and prepare handover | Run unit, PostgreSQL integration, and browser tests on the Global change set with fictional records. Record the commit, results, and remaining issues. | Report figures, role boundaries, and existing booking, payment, refund, and boarding flows pass regression checks. Verify the deployed revision separately after release. |

## Languages and technologies

| Layer | Languages and tools | Purpose |
| --- | --- | --- |
| Web interface | HTML, CSS, JavaScript | Passenger-facing website, staff workspace, Global administration, and shared browser UI. |
| Backend API | TypeScript, NestJS, Node.js | Authentication, permission checks, and endpoints for booking, staff, and driver workflows. |
| Web server and tooling | JavaScript on Node.js, npm | Public asset serving, API proxy, builds, and test scripts. |
| Database | SQL and PL/pgSQL on PostgreSQL | Migrations, constraints, database functions, permissions, and transactional booking and payment records. |
| Android apps | Dart and Flutter, with Kotlin and Gradle Kotlin DSL for Android integration and builds | Separate Passenger and Driver apps that use the Safeer API. |
| Deployment and automation | YAML, Render, and GitHub Actions | Hosting configuration and automated checks. |
| Interface languages | English and Arabic | English left-to-right and Arabic right-to-left layouts. |

[Web and API source](https://github.com/Baballah2240/Safeer/tree/v0.27.0) · [Flutter source](https://github.com/Baballah2240/Safeer/tree/v0.27.0/mobile/flutter) · [Database migrations](https://github.com/Baballah2240/Safeer/tree/v0.27.0/database/migrations)
