# Shop Inventory & Counter Sales Application

## Functional and Product Requirements Document (PRD)

**Document status:** Draft for review\
**Version:** 0.1\
**Scope:** Version 1 (V1)\
**Date:** 10 December 2026

------------------------------------------------------------------------

## 1. Purpose

Build a simple, reliable, offline-first shop operations application for
small retail/trading shops that sell many low-value items in high
volumes.

The application replaces workers' need to memorize item prices and
manually track stock. Workers use Android phones to search items,
prepare counter orders, calculate the correct quantity-based price,
record collections, receive stock, and perform stock counts. The owner
and workers can also use a web application.

The system must remain easy for shop workers to use while retaining
enough transaction history and controls for the owner to understand
stock, pricing, sales, collections, and customer balances.

## 2. Product goals

1.  Make item and price lookup fast and reliable.
2.  Calculate the best configured price-pack combination automatically.
3.  Record every stock movement and preserve its history.
4.  Support multiple workers using multiple phones and multiple shops.
5.  Allow sales and other essential operations while a phone is offline.
6.  Keep customer balances accurate when customers pay partially, later,
    or in advance.
7.  Provide clear sales, collection, stock, purchase, and worker
    activity reports.
8.  Keep the product straightforward and extensible without introducing
    unnecessary ERP complexity.

### 2.1 Success criteria

-   A worker can find an item and add it to an order quickly without
    knowing its price.
-   An order can contain approximately 30 different item lines.
-   The app calculates and displays the price breakdown for each line.
-   A worker can complete a sale without internet access.
-   Offline transactions synchronize later without being lost or
    duplicated.
-   Current stock is visible and negative stock is clearly indicated.
-   Every stock change can be traced to a transaction, user, time, and
    device.
-   The owner can understand sales value separately from money collected
    and customer balances.

## 3. Product scope

### 3.1 V1 in scope

-   Organization/owner account and multiple independent shops.
-   User accounts and shop memberships.
-   Android application built with Flutter.
-   Web application built with React.
-   Node.js API/business services.
-   Supabase PostgreSQL database and Supabase Auth.
-   Offline-first Android operation with local database and
    synchronization.
-   Item master and item activation/deactivation.
-   Separate UOM master and item-specific UOM conversions.
-   Configurable price packs and cheapest-combination pricing.
-   Purchase/stock-in recording and purchase history.
-   Counter sales with multiple item lines.
-   Discounts and collected amount.
-   Customer master, customer ledger, outstanding balances, and
    advances.
-   Stock balance table (`SkuStock`).
-   Stock movement history and stock audit/adjustments.
-   Negative stock with warnings.
-   Price change approval workflow and owner-configurable auto-approval
    policy.
-   WhatsApp bill sharing by opening WhatsApp with a pre-filled message.
-   Reports and transaction history.
-   Immutable posted transactions; corrections through compensating
    entries or supported correction workflows.

### 3.2 Explicitly out of scope for V1

-   FIFO inventory costing and purchase-batch allocation.
-   Sales returns and purchase returns.
-   Barcode requirements or barcode scanning as a core workflow.
-   GST/accounting ledger, tax filing, statutory invoicing, or full
    accounting.
-   Automated WhatsApp Business API messaging.
-   Inter-shop stock transfers.
-   Multi-branch consolidated inventory.
-   Supplier management beyond capturing supplier details on a purchase
    where useful.
-   Complex warehouse/bin/location management.
-   Advanced credit limits, collections reminders, or debt recovery
    workflows.
-   Complex approval chains beyond price changes.
-   Deleting posted transactions.

These may be considered later without compromising the V1 data model.

## 4. Users, organization, and access

### 4.1 Organization model

The system supports multiple owners/organizations. Each organization can
have multiple shops.

-   One owner account may manage multiple shops.
-   Each shop has independent items, stock, customers, prices,
    purchases, sales, payments, and reports.
-   A worker may be a member of more than one shop under the same
    organization, subject to membership assignment.
-   A worker selects or switches the active shop.
-   Shop data must not be mixed accidentally.
-   Inter-shop stock transfers are not supported in V1.

Conceptual hierarchy:

``` text
Organization / Owner
├── Shop A
│   ├── Shop users
│   ├── Items and UOM configuration
│   ├── Prices
│   ├── Customers and customer ledger
│   ├── Purchases and stock movements
│   └── Orders, payments and reports
└── Shop B
    └── Independent shop data
```

### 4.2 Roles and permissions

The guiding principle is simplicity: workers should be able to perform
normal shop operations without waiting for the owner.

All shop users can, by default: - View and search items. - Create and
edit items. - Activate and deactivate items. - Create and edit UOMs and
item conversions. - Create orders and complete sales. - Record
purchases/stock received. - Perform stock counts and submit
adjustments. - Create and edit customer profiles. - Record customer
payments. - View relevant transaction history and reports.

Owner capabilities include: - Create and manage shops. - Invite/manage
users and assign shop memberships. - Configure price approval
policies. - Approve or reject pending price changes. - View all shop
data and reports. - Configure shop settings.

The application must not provide a normal delete action for posted
transactions. Access to sensitive organization-level administration
remains owner-controlled.

**Open implementation detail:** The exact permissions for editing
completed orders, editing customer details, and viewing cost/profit
reports should be finalized in the technical design. The product
direction is otherwise intentionally permissive.

## 5. Core data concepts

### 5.1 Item

An item represents the product being sold or stocked. Item and UOM are
separate master data.

Suggested item attributes: - Internal immutable UUID. - Shop ID. -
Human-readable item code/SKU. - Item name (required). - Optional
description. - Base UOM. - Active/inactive status. - Optional image. -
Current/latest purchase cost. - Current approved selling price rules. -
Created/updated timestamps and user IDs.

Item codes should be human-friendly and generated by the system by
default. The internal UUID is the durable identifier and must not
change.

Items are shop-specific in V1. The same physical product may be
independently created in two shops.

### 5.2 Item lifecycle

-   New items can be created by shop workers.
-   Items can be edited by shop workers.
-   Items can be marked inactive rather than deleted.
-   Inactive items remain searchable in an appropriate inactive-item
    view/history.
-   If a worker finds an inactive item that is available again, the
    worker can reactivate it and enter or confirm its physical stock.
-   Reactivation must not silently overwrite stock. Any quantity change
    must create a stock adjustment/movement with user and timestamp.
-   Inactive items should not appear in the normal sale search by
    default, but workers should be able to find them when needed.

### 5.3 UOM master

UOM (unit of measure) is a separate master.

Examples: - PCS --- piece - DOZ --- dozen - BOX --- box - PKT ---
packet - KG --- kilogram - MTR --- meter - ROLL --- roll - SET --- set

UOM records should have a code, name/description, and status. UOMs can
be reused across items.

### 5.4 Item UOM conversion

Each item has a base UOM for stock accounting. Other UOMs can be
configured as conversions to the base UOM.

Example:

``` text
Item: Pen
Base UOM: PCS
1 DOZ = 12 PCS
1 BOX = 100 PCS
```

Conversions are item-specific because a box or packet may contain a
different quantity for different items.

The system must: - Convert purchase quantities into base UOM. - Convert
sales quantities into base UOM. - Show the entered/sold UOM and quantity
to the worker. - Maintain stock in the item's base UOM. - Validate that
conversion factors are positive. - Preserve the conversion factor used
on a posted transaction so later conversion edits do not rewrite
historical quantities.

### 5.5 Price packs / pricing rules

Pricing rules are separate from UOM conversion.

A price pack defines a quantity in a specified UOM and the total price
for that pack.

Example:

``` text
Item: Pen
Base UOM: PCS

Price packs:
1 PCS  = ₹17
3 PCS  = ₹50
10 PCS = ₹155
```

The system must convert price-pack quantities to base UOM for comparison
and calculation. The price pack's configured UOM is not necessarily the
item's base UOM.

Pricing rules: - Are configured per item and shop. - Have an
active/effective version. - Can be changed by workers subject to the
shop's approval policy. - Must preserve historical versions. - Must be
snapshotted into completed sale lines/breakdowns so historical bills do
not change when prices are edited later.

### 5.6 Pricing calculation

For a requested quantity, the system chooses the lowest total price
obtainable using whole configured packs, with single-unit packs used
where configured.

Example:

``` text
1 PCS = ₹17
3 PCS = ₹50

Requested quantity = 5 PCS

1 × 3-PCS pack = ₹50
2 × 1-PCS pack = ₹34
Total            = ₹84
```

Another example:

``` text
1 PCS = ₹17
3 PCS = ₹50
5 PCS = ₹80

Requested quantity = 6 PCS

5-PCS pack = ₹80
1-PCS pack = ₹17
Total      = ₹97
```

Requirements: - The pricing engine must find the cheapest valid
combination that exactly satisfies the requested base quantity. - The
engine must not assume that a larger pack is always cheaper. - The
system must show the selected pack combination and arithmetic to the
worker. - The sale must save the applied price rules, quantities,
unit/pack prices, and line total as a historical snapshot. - If no exact
combination is possible, the app must use a configured base-unit price
if available; otherwise it must clearly request a price decision rather
than inventing a price. - Currency calculations must use integer minor
units (paise) or an equivalent exact decimal representation, not
floating-point arithmetic. - Equal-price combinations may use a
deterministic tie-break rule, to be documented in technical design.

**Important:** The example rules are price packs, not quantity bands.
The system should not convert a 3-piece pack into a per-piece tier that
loses the pack calculation.

## 6. Purchase and stock-in

### 6.1 Purchase entry

A worker records stock received.

Suggested fields: - Purchase ID (UUID). - Shop. - Purchase date/time. -
Optional supplier name/reference. - One or more purchase lines. -
Item. - Quantity and entered UOM. - Conversion factor snapshot. - Base
quantity. - Purchase unit cost and/or line cost. - Optional notes. -
Created by and device ID. - Sync status.

A purchase can contain multiple items.

### 6.2 Purchase behavior

When a purchase is posted: 1. Validate item and UOM. 2. Convert the
received quantity into base UOM. 3. Create a purchase record and
purchase lines. 4. Create corresponding immutable stock-in movements. 5.
Increase `SkuStock`. 6. Update the item's latest purchase cost according
to the agreed latest-purchase rule. 7. Retain the purchase history.

The application does **not** allocate stock to purchase batches and does
**not** perform FIFO costing.

### 6.3 Latest purchase cost

Purchase history is retained, but the current item cost is the latest
recorded purchase cost. This is separate from selling-price rules.

The technical design must define how "latest" is determined when
multiple devices submit offline purchases later. The recommended rule is
based on the business purchase date/time supplied at entry, with a
deterministic tie-breaker and a visible correction path.

## 7. Sales and counter orders

### 7.1 Order model

One order contains multiple items. An order is expected to contain up to
approximately 30 item lines in normal use.

Order fields: - Order UUID. - Shop ID. - Human-readable order number. -
Customer (optional). - Status. - Created by/device. - Created and
completed timestamps. - Line items. - Calculated subtotal. - Discount. -
Final sale value. - Amount collected. - Outstanding/advance effect. -
Notes.

### 7.2 Order workflow

``` text
Start order
   ↓
Search/select items
   ↓
Enter quantity and UOM
   ↓
Pricing engine calculates best pack combination
   ↓
Add more items (typically up to ~30 lines)
   ↓
Review order and customer
   ↓
Enter discount / collected amount
   ↓
Complete sale
   ↓
Stock and customer ledger updated
   ↓
Bill can be shared through WhatsApp
```

### 7.3 Draft and completed orders

-   Draft orders do not affect stock or customer balances.
-   Completed orders post stock-out movements and financial/customer
    ledger entries.
-   A draft can be edited or abandoned.
-   A completed order cannot be deleted.
-   Corrections to completed orders must preserve the original and use
    an auditable compensating/correction mechanism.
-   The app should prevent accidental double completion, including
    during offline sync.

### 7.4 Sale line behavior

Each line stores: - Item ID and item name/code snapshot. - Entered
quantity and UOM. - Conversion factor snapshot. - Base quantity. -
Calculated line price. - Pricing breakdown (pack selections and
amounts). - Any line-level discount if supported. - Final line amount.

The sale summary must show the pricing calculation transparently.

Example:

``` text
Pen — 5 PCS — ₹84
  1 × 3 PCS @ ₹50 = ₹50
  2 × 1 PCS @ ₹17 = ₹34
                     ----
                     ₹84
```

### 7.5 Discounts and collected amount

The system separates: - Calculated sale value. - Discount. - Final
amount due for the order. - Amount collected. - Amount added to customer
outstanding or advance.

Example:

``` text
Calculated total: ₹84
Discount:          ₹4
Final sale value: ₹80
Collected:         ₹80
Outstanding:        ₹0
```

If the customer pays less than the final sale value, the unpaid amount
is recorded in the customer's ledger, subject to the customer
selection/credit policy.

The system must support a collected amount greater than the order
amount. The excess becomes customer advance/credit when a customer is
associated with the order. Handling over-collection for a walk-in sale
without a customer must be defined in the technical design/UI.

### 7.6 Negative stock

Sales must not be blocked because of insufficient stock, including when
online.

-   The app displays a clear warning when known stock is insufficient or
    becomes negative.
-   The sale can still be completed.
-   The stock balance may become negative.
-   Negative-stock items must be identifiable in stock views/reports.
-   Offline devices may have stale stock; warnings must be described as
    based on the device's last synchronized/local known balance.

## 8. Customers and customer ledger

### 8.1 Customer master

Customer profile fields: - Customer UUID. - Shop ID. - Name
(required). - Phone number (optional). - Address (optional). - Notes
(optional). - Active/inactive status. - Created/updated metadata.

Customer names need not be unique. Phone numbers should not be assumed
unique.

Customer records are shop-specific in V1. The same person may have
separate customer records and balances in different shops.

Workers can create and search customers. Search should support name and
phone as available.

### 8.2 Customer ledger

The customer ledger records financial obligations and payments
independently of stock movements.

It must support: - Amount due from completed sales. - Payments received
later without creating a sale. - Partial payments. - Customer
advances/overpayments. - Applying available advance to future orders. -
Viewing a chronological balance history.

Example:

``` text
Order total:       ₹1,000
Collected:           ₹500
Outstanding:         ₹500

Later payment:       ₹200
Remaining due:       ₹300
```

If a customer pays more than their outstanding balance, the excess is
stored as an advance/credit and can be applied to future orders.

The customer profile should display: - Current outstanding balance
(amount customer owes). - Available advance/credit (amount held for
customer). - Recent ledger entries. - Order/payment history.

The ledger must be auditable. Do not directly overwrite a customer
balance; derive it from ledger entries and/or maintain a safely
reconciled balance projection.

### 8.3 Payment without an order

Workers can record a payment against a customer without creating a sale.

Fields include customer, amount, payment date/time, optional payment
method/reference, notes, user, and device.

V1 only requires the collected amount; payment-method tracking may be
added if desired without changing the ledger model.

## 9. Stock balance and stock movements

### 9.1 `SkuStock`

A dedicated `SkuStock` table stores the current stock balance for each
shop/item.

Conceptual fields: - Shop ID. - Item ID. - Quantity in base UOM. -
Updated timestamp. - Version/revision or reconciliation metadata.

There should be one logical stock balance per shop/item.

### 9.2 Stock movement history

Stock movements are the auditable record of why stock changed.

Movement types include: - `PURCHASE_IN` - `SALE_OUT` -
`STOCK_ADJUSTMENT_IN` - `STOCK_ADJUSTMENT_OUT` - Other explicitly
supported correction movements.

Each movement should include: - Immutable UUID. - Shop ID and item ID. -
Signed base quantity. - Movement type. - Reference to
purchase/order/audit transaction. - Created by. - Device ID. - Business
event time and server-received time. - Sync/idempotency metadata.

### 9.3 Stock calculation and reconciliation

`SkuStock` is the fast current-state projection. Stock movements are the
audit history and reconciliation input.

-   Do not synchronize only a final stock number from a device.
-   Synchronize individual uniquely identified movements.
-   The server must apply each movement exactly once.
-   Repeated sync attempts must not duplicate stock changes.
-   Reconciliation must account for all accepted movements.
-   The system must preserve negative balances.
-   A rebuild/reconciliation process should be able to recompute a
    balance from the movement history.

For concurrent offline sales, each device records its own sale/movement.
Once synchronized, all movements are applied, even if the resulting
stock is negative.

## 10. Stock audit and adjustment

Workers can perform physical stock counts.

Example:

``` text
System quantity: 100 PCS
Physical count:   94 PCS
Difference:       -6 PCS
```

On submission: - Record the counted quantity. - Record the system
quantity observed at the time of count. - Calculate the difference. -
Create an adjustment movement. - Update `SkuStock`. - Record user,
device, timestamp, and optional reason.

Reason should be optional to keep the workflow quick.

The technical design must address counts taken offline while other
devices continue selling. A count must not silently overwrite movements
that occurred after the count's baseline. The recommended approach is to
store the count's baseline stock/version and reconcile the count
adjustment against movements since that baseline, or require a fresh
review when a conflict is detected.

## 11. Price change and approval

### 11.1 Price change proposal

Workers can initiate price changes. Whether the proposed price becomes
active depends on the shop's approval policy.

The system maintains: - Current active/approved price rules. - Proposed
price rules. - Approval status. - Who proposed the change and when. -
Who approved/rejected it and when. - Previous and new values. -
Reason/comment where provided.

### 11.2 Approval behavior

-   Owner can approve or reject a pending price change.
-   Owner can configure auto-approval rules, such as acceptable
    percentage/absolute change ranges.
-   Changes within configured acceptable limits may be auto-approved.
-   Changes outside those limits remain pending.
-   While a change is pending, the previous approved price remains
    active.
-   Conflicting offline price changes must not silently overwrite one
    another or an owner's newer change.
-   Conflicts are surfaced for owner resolution.
-   Historical price versions and completed sale price snapshots remain
    unchanged.

The exact auto-approval rule format and default policy will be specified
in technical design.

## 12. Offline-first operation and synchronization

### 12.1 Mobile offline requirement

After initial shop configuration and synchronization, the Android app
must support essential operations without internet.

Offline-capable data: - Items and item status. - UOMs and item
conversions. - Active approved price rules. - Customer profiles and
relevant customer ledger snapshot. - Local `SkuStock` snapshot. -
Required shop/user configuration.

Offline-capable operations: - Search items. - Create/edit supported
local item data. - Create/search customers. - Create and complete
sales. - Record purchases/stock-in. - Perform stock
counts/adjustments. - Record customer payments. - View locally available
history and reports.

The app must clearly indicate online/offline state and pending
synchronization.

### 12.2 Local persistence

Flutter should use a durable local database (SQLite-based implementation
recommended). The app must not rely on in-memory state for pending
transactions.

Every locally created record must have a UUID generated on the device.
IDs must be globally unique and remain unchanged during sync.

### 12.3 Sync behavior

-   Sync runs when connectivity is available and can also be triggered
    manually.
-   Local transactions are queued durably.
-   Server accepts idempotent uploads.
-   Each transaction has a unique ID and device ID.
-   Sync status and last successful sync time are visible.
-   Failed records remain queued and retry safely.
-   A failed sync must not discard a locally completed sale.
-   Server acknowledgements are stored locally.
-   Reference/master data changes are downloaded to devices.
-   A device must not treat a transaction as synchronized until server
    acknowledgement is received.

### 12.4 Offline concurrency

Multiple devices may sell the same stock while offline. Sales must not
be blocked. Once synced, all valid unique sales are applied and stock
may become negative.

The app should warn based on locally known stock, but it cannot
guarantee that the stock is still available while disconnected.

### 12.5 Conflict resolution

-   Price changes: preserve both competing proposals/versions and
    require owner resolution when they conflict.
-   Transactions: immutable, UUID-based, idempotent; do not use
    last-write-wins for posted financial or stock transactions.
-   Master data: use versioning and explicit conflict handling for
    meaningful concurrent edits. The technical design should define
    field-level or record-level rules.
-   Customer/item creation offline: UUIDs allow independent records to
    sync; potential duplicate human names/codes should be flagged rather
    than merged automatically.
-   Stock balance: derived/reconciled from movements, not
    last-write-wins.
-   Draft orders: may use a simpler last-edited/version-conflict
    approach because they are not posted transactions.

### 12.6 Web offline behavior

V1's strict offline-first requirement applies to Android. The React web
application may require connectivity for writes in V1. It should still
provide clear connectivity/error feedback. A future web offline/PWA
capability can be considered separately.

## 13. WhatsApp bill sharing

V1 uses the device's WhatsApp share/open flow rather than the WhatsApp
Business API.

-   Generate a readable bill summary from a completed order.
-   Include shop details, order number/date, customer name when
    available, item lines, quantity/UOM, price breakdown or line total,
    discount, final amount, collected amount, and balance where
    appropriate.
-   Open WhatsApp with a pre-filled message and, where supported, a
    generated/shareable bill document.
-   Worker reviews and sends the message.
-   The application must not claim that a message was delivered merely
    because WhatsApp was opened.
-   The exact bill format (text, PDF/image, or both) can be finalized in
    UI design.

## 14. Reports and dashboards

V1 reports should include:

1.  Today's sales.
2.  Sales by date range/day/month.
3.  Item-wise sales and quantities.
4.  Current stock by item.
5.  Negative-stock items.
6.  Stock movement history.
7.  Purchase/inbound history.
8.  Latest purchase cost and purchase price history.
9.  Gross margin/profit estimate, based on the chosen current/latest
    cost methodology.
10. Stock valuation.
11. Customer outstanding balances.
12. Customer advances/credits.
13. Collections by date range.
14. Worker-wise transaction activity.

### 14.1 Financial definitions

Reports must distinguish: - **Gross sale value:** calculated price
before discount. - **Discount:** reduction given on the order. - **Net
sale value:** gross sale value less discount. - **Collected amount:**
money actually received for the order/payment. - **Outstanding:** amount
still owed by the customer. - **Advance:** amount held for the customer
after overpayment.

Sales value must not be reported as cash collected.

Profit and stock valuation are estimates in V1 because FIFO/batch
costing is explicitly out of scope. The technical design must state the
exact cost basis used (latest purchase cost is the proposed basis) and
avoid presenting it as FIFO/accounting-grade valuation.

## 15. User experience and screens

Both Android and web should support the same core business capabilities,
with layouts optimized for each device.

### 15.1 Main navigation

Suggested modules: - Home/dashboard. - Item search and item master. -
Sales/orders. - Purchases/receive stock. - Customers. - Customer
payments/ledger. - Stock audit. - Transaction history. - Reports. -
Shop/users/settings (owner-focused).

### 15.2 Item search

-   Search by item name or item code.
-   Fast results for approximately 120--150 initial SKUs, with room to
    grow.
-   Show active/inactive state.
-   Show available/local stock and negative-stock warning.
-   Show current approved price packs.
-   Allow quick add to order.
-   Similar item names should be distinguishable, optionally using item
    photos.

### 15.3 Sale screen

-   Search and add multiple items.
-   Enter quantity and UOM.
-   Display price-pack calculation.
-   Allow quantity edits and line removal while draft.
-   Show order subtotal, discount, final amount, collected amount, and
    balance.
-   Select/create customer.
-   Complete sale.
-   Share bill through WhatsApp.

### 15.4 Purchase screen

-   Select item.
-   Enter quantity and UOM.
-   Enter purchase cost.
-   Optional supplier/reference and notes.
-   Review converted base quantity and total.
-   Post purchase and stock-in.

### 15.5 Customer screen

-   Search by name/phone.
-   Create/edit customer.
-   Show outstanding and advance.
-   Show order/payment ledger.
-   Record payment without an order.

### 15.6 Stock audit screen

-   Search/select item.
-   Show locally known system quantity.
-   Enter physical count.
-   Show difference.
-   Optional reason.
-   Submit adjustment and show sync status.

### 15.7 History screen

-   Search/filter by date, item, transaction type, worker, and customer
    where relevant.
-   Show who performed the action and on which device.
-   Show original pricing breakdown for sales.
-   No delete control for posted transactions.

## 16. Auditability and data integrity

-   Posted sales, purchases, payments, stock movements, and audit
    adjustments must not be physically deleted through the application.
-   Corrections must be represented by auditable compensating entries or
    controlled correction records.
-   Every important change should record actor, device, timestamp, and
    before/after values where applicable.
-   Price history must be retained.
-   Historical sale lines must preserve the exact pricing breakdown used
    at the time.
-   UOM conversion values used by historical transactions must be
    snapshotted.
-   Stock balances must be reconcilable from stock movements.
-   Customer balances must be reconcilable from customer ledger entries.
-   Server-side validation and database constraints must protect data
    even if a client is modified.

## 17. Proposed technical architecture

This is the agreed direction, subject to detailed technical design.

  -----------------------------------------------------------------------
  Layer                   Technology              Responsibility
  ----------------------- ----------------------- -----------------------
  Android                 Flutter                 Worker operations,
                                                  local database, offline
                                                  queue, sync

  Web                     React                   Full shop operations,
                                                  owner dashboard,
                                                  administration

  API/business services   Node.js                 Shared business rules,
                                                  validation, workflows,
                                                  sync endpoints

  Database                Supabase PostgreSQL     Central persistent data

  Authentication          Supabase Auth           User identity and
                                                  sessions

  Authorization           PostgreSQL RLS + API    Organization/shop data
                          authorization           isolation and access
                                                  control

  Mobile local storage    SQLite-based database   Offline master data,
                                                  drafts, transactions,
                                                  sync queue

  Hosting                 To be selected          Node API and React web
                                                  hosting
  -----------------------------------------------------------------------

### 17.1 Business logic boundary

Pricing, stock movement posting, customer ledger posting, approval, and
synchronization rules must have one authoritative implementation.

The Node.js API is the proposed shared business-service boundary for web
and online operations. Offline Flutter must be able to execute the
required deterministic local rules and queue events. Server validation
must revalidate synced events and apply them idempotently.

The technical design must explicitly avoid maintaining unrelated copies
of business rules in Flutter, React, and Node. Shared specifications,
test vectors, and compatible implementations are required for
offline-capable calculations.

### 17.2 Security

-   Supabase service-role credentials must never be embedded in Flutter
    or React clients.
-   Client access must use authenticated identities and least-privilege
    policies.
-   RLS must enforce organization/shop boundaries.
-   Node API must validate user membership and shop access.
-   Owner-only approval and organization management must be enforced
    server-side.
-   Local data should be protected using platform-appropriate secure
    storage for credentials and appropriate device data protection.
-   Logout/device removal behavior must be defined, including treatment
    of unsynced local transactions.

## 18. Non-functional requirements

### Reliability

-   No completed local transaction should be lost because the network is
    unavailable.
-   Sync retries must not duplicate stock or ledger effects.
-   The app must recover safely after a crash/restart with queued
    transactions.

### Performance

-   Item search should feel immediate for the initial 120--150 items.
-   Adding an item to an order and recalculating pricing should be
    responsive.
-   A typical order of around 30 lines should remain smooth.

### Usability

-   Common worker workflows should require minimal navigation and
    typing.
-   Price calculation must be visible and understandable.
-   Offline and pending-sync states must be obvious.
-   Warnings should inform rather than unnecessarily block business
    operations.

### Extensibility

-   Shop-specific data must be tenant-scoped from the beginning.
-   Item, UOM, conversion, price pack, order, stock movement, and
    customer ledger concepts must remain separate.
-   New payment methods, returns, transfers, supplier features, tax
    handling, and additional reports should be addable later.

### Maintainability

-   API contracts and database migrations must be version-controlled.
-   Automated tests must cover pricing, stock, ledger, approval, and
    synchronization behavior.
-   Development, staging, and production environments should be
    separated before production launch.

## 19. Key business rules summary

  -----------------------------------------------------------------------
  Area                                V1 rule
  ----------------------------------- -----------------------------------
  Shops                               Multiple independent shops per
                                      owner/organization

  Workers                             A worker may access multiple
                                      assigned shops

  Items                               Shop-specific;
                                      create/edit/activate/deactivate

  UOM                                 Separate reusable master

  Stock unit                          One base UOM per item

  Conversion                          Item-specific conversion to base
                                      UOM

  Pricing                             Configured price packs; cheapest
                                      exact combination

  Price transparency                  Save and show selected pack
                                      breakdown

  Purchase cost                       Retain purchase history; latest
                                      purchase cost is current cost

  FIFO                                Not supported

  Sales                               One order can contain multiple item
                                      lines, typically around 30

  Draft                               Does not affect stock or customer
                                      ledger

  Completed sale                      Posts stock-out and customer ledger
                                      effects

  Discount                            Supported

  Collection                          Separate from sale value

  Customer credit                     Partial payment creates outstanding

  Customer advance                    Overpayment is retained as advance

  Payment without sale                Supported

  Returns                             Out of scope for V1

  Negative stock                      Allowed with warning

  Stock balance                       `SkuStock` projection plus
                                      immutable stock movements

  Stock audit                         Physical count creates adjustment

  Transactions                        No physical deletion; corrections
                                      are auditable

  Offline                             Android essential operations work
                                      offline

  IDs                                 Device-generated UUIDs for
                                      offline-created records

  Sync                                Idempotent event/movement sync; no
                                      last-write-wins for posted
                                      transactions

  Price approval                      Owner approval policy with
                                      configurable auto-approval

  WhatsApp                            Pre-filled bill/share flow; worker
                                      sends

  Web                                 Full functionality; online-first in
                                      V1
  -----------------------------------------------------------------------

## 20. Risks and design points to resolve in technical design

These are not blockers to this PRD, but must be addressed before
implementation.

1.  **Offline stock audit concurrency:** How to reconcile a physical
    count against sales/purchases made by other devices after the count
    began.
2.  **Offline price approval:** How pending price changes are
    represented locally and how the old approved price remains active.
3.  **Latest purchase cost ordering:** How the system identifies the
    latest purchase when offline transactions arrive out of order.
4.  **Pricing algorithm:** Exact algorithm, supported quantity limits,
    tie-break rules, and behavior when no exact combination exists.
5.  **Offline customer balances:** How multiple offline payments/sales
    against the same customer are displayed and reconciled.
6.  **Over-collection without a customer:** Whether to require a
    customer, record an unapplied amount, or disallow excess collection
    for anonymous sales.
7.  **Order completion and sync:** Idempotency and protection against
    completing the same order twice.
8.  **Local data security:** What happens to unsynced records on logout,
    account removal, or device loss.
9.  **Shop access changes:** How revoked worker access is handled on a
    device that is currently offline.
10. **Profit/valuation:** Clearly define the latest-cost estimate and
    its limitations because FIFO is not implemented.
11. **Correction policy:** Define the exact supported
    correction/reversal flows for posted sales, purchases, payments, and
    adjustments.
12. **Price rule validity:** Define effective dates and how offline
    devices handle price changes that become active while they are
    disconnected.

## 21. Acceptance criteria for V1

V1 is ready for pilot use when the following scenarios pass:

1.  Owner creates an organization and two independent shops.
2.  Owner assigns a worker to one or more shops.
3.  Worker creates an item, UOM, conversion, and price packs.
4.  Worker receives stock in a non-base UOM and stock is converted
    correctly.
5.  Worker creates an order with multiple items and quantities.
6.  Pricing engine chooses the cheapest valid pack combination and
    displays the breakdown.
7.  Worker applies a discount and records a collected amount.
8.  A customer paying less receives an outstanding balance.
9.  A customer can make a later payment without a new sale.
10. Customer overpayment is retained as advance and applied according to
    the ledger rules.
11. Completed sale reduces `SkuStock` and creates immutable stock
    movement records.
12. Purchase increases `SkuStock` and updates latest purchase cost while
    preserving purchase history.
13. Sale is allowed when stock is insufficient and a negative-stock
    warning is shown.
14. Worker performs an audit and the system records the difference as an
    adjustment.
15. Worker changes a price; the configured approval policy is applied.
16. Two devices can complete sales offline and later sync without losing
    or duplicating transactions.
17. Repeated sync requests do not duplicate stock or customer ledger
    effects.
18. A worker can switch between assigned shops without data leakage.
19. Inactive items can be found and reactivated with an auditable stock
    update.
20. A completed bill can be shared through WhatsApp using a pre-filled
    message.
21. Reports distinguish sale value, discount, collected amount,
    outstanding, and advances.
22. No posted transaction can be physically deleted through the
    application.

## 22. Recommended next steps

The work should proceed in reviewable stages. Do not start full
application development until the product and technical design are
approved.

### Step 1 --- Review this PRD

-   Confirm the workflows and scope.
-   Correct any misunderstood business rule.
-   Mark requirements as V1, later phase, or not required.
-   Confirm the open design points in Section 20.

### Step 2 --- Technical architecture and data design

Produce: - Architecture diagram and deployment boundaries. - Entity
relationship diagram. - PostgreSQL schema and constraints. -
Organization/shop/user membership model. - RLS and API authorization
strategy. - `SkuStock`, stock movement, and customer ledger consistency
model. - Price-pack calculation algorithm and test cases. - Price
approval state machine. - Offline local database and synchronization
protocol. - Conflict resolution and idempotency strategy.

### Step 3 --- UX and workflow design

Produce screen flows and wireframes for: - Login/shop selection. - Item
and UOM management. - Price pack configuration. - Search and
sale/order. - Purchase/receive stock. - Customer profile and ledger. -
Stock audit. - Price approval. - History and reports. - Offline/sync
status.

### Step 4 --- API and implementation contracts

Define: - Node.js API endpoints. - Request/response examples. - Error
formats. - Authentication and authorization requirements. - Sync event
format. - Versioning and idempotency rules. - Shared pricing and
transaction test cases.

### Step 5 --- Build a narrow technical proof of concept

Before building all screens, validate the highest-risk capabilities: -
Flutter local database. - Offline sale creation. - UUID-based event
queue. - Sync to Node/PostgreSQL. - Idempotent stock movement
application. - Two-device concurrent offline sales. - Price-pack
calculation parity between local and server.

### Step 6 --- Implement V1 in modules

Suggested order: 1. Authentication, organization, shops, and
memberships. 2. Item, UOM, conversions, and price rules. 3. Local
database and master-data synchronization. 4. Purchase and stock
movements / `SkuStock`. 5. Sales, pricing breakdown, discounts, and
collection. 6. Customers and customer ledger. 7. Stock audit and price
approval. 8. Reports and WhatsApp bill sharing. 9. React web
application. 10. Hardening, testing, backups, monitoring, and
deployment.

### Step 7 --- Pilot in the shop

-   Load the initial 120--150 items.
-   Configure UOM conversions and prices.
-   Onboard a small number of workers/devices.
-   Run the app alongside the existing process initially.
-   Compare physical stock, sales, collections, and customer balances.
-   Fix workflow problems before relying on it as the primary system.

------------------------------------------------------------------------

## 23. Review checklist

Use this checklist during PRD review:

-   [ ] Organization and shop model is correct.
-   [ ] Worker access and permissions are correct.
-   [ ] Item and UOM separation is correct.
-   [ ] Item-specific UOM conversions are correct.
-   [ ] Price-pack calculation matches real shop pricing.
-   [ ] Purchase history/latest cost behavior is correct.
-   [ ] Order and sale workflow is correct.
-   [ ] Discount and collected amount behavior is correct.
-   [ ] Customer outstanding and advance behavior is correct.
-   [ ] Stock audit and negative stock behavior is correct.
-   [ ] Offline operation and synchronization expectations are correct.
-   [ ] Price approval workflow is correct.
-   [ ] Reports are sufficient for V1.
-   [ ] V1 exclusions are acceptable.
-   [ ] Open technical design points are acknowledged.

**End of document --- Draft PRD v0.1**
