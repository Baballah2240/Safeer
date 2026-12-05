# Company passenger checkout checkpoint

The company transfer controls build on migration 0046 and use migration 0054 in the standalone Safeer repository. The deployment source is separate from the older parent-project snapshot.

The payment integration suite passed all 12 cases. The final migration and delegated approval passed a separate isolated PostgreSQL run. The built browser suite covered QR rendering, PDF upload, queuing, rejection and an Arabic passenger’s rejection view. The check also covered counters, receipts, refunds and bilingual layouts. The site build, unit tests and translation checks passed.

The existing station ledger supplies the payment, ticket and receipt. A company owner publishes the receiving destination, and the approval queue uses the saved instruction revision. Opening a payment session remains necessary for a reviewer who posts an approval. Passenger Android release 0.28.3 adds the same checkout and an Android document picker.

Operating steps and transfer handling are in [Company bank transfers](../workflows/COMPANY_TRANSFERS.md). Production rollout and installation on a connected device are separate from source verification.
