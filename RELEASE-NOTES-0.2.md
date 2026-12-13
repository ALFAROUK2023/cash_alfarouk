# iOS 0.2 — Android parity and Jaib PDF

This branch restores the Android application's green/gold identity, Arabic fonts,
five-tab ordering, dashboard, daily movement grouping, advanced and quick filters,
account flows, balance checkpoints, spending comparisons and drill-downs.

It adds Jaib **text PDF** statement import and Arabic paginated PDF export. PDF
import reads visible cell rectangles instead of trusting page-wide extracted text;
some Quartz PDFs repeat hidden table text on every page. Seven-cell and eight-cell
grid variants are supported. Images, password-protected PDFs, unknown layouts and
ambiguous numeric data fail before saving. No OCR guesses are inserted into money
fields. Unsupported operation types/currencies are counted as excluded.

The preview explicitly shows new / existing or matched / excluded / review counts.
Reimporting a known reference cannot append it again. Pasted notification text has
a stable fingerprint; precise amount, direction, currency and balance signatures
allow a uniquely matching pasted message to be linked to a later statement while
keeping local organization. Conflicting references stop import.

Organization undo stores only organizational fields and changed rules. It preserves
transactions arriving later and refuses to overwrite a newer edit to an affected
field or rule. Bulk editing supports keeping either category or nutrition unchanged.

iOS does not read another app's notifications. Import PDF/Excel or paste a message.
PDF/Excel reports are exports, not encrypted backups; JSON backups can be encrypted.

Verification is run by `.github/workflows/build-ios.yml`: native XCTest on an iOS
simulator, clipped multipage synthetic PDF fixtures, reimport/cross-source duplicate
checks, undo preservation, PDF report pagination and light/dark UI attachments,
followed by an unsigned Release IPA. The real financial statement is NOT committed
or uploaded. Windows grammar checks alone do not establish runtime correctness.
