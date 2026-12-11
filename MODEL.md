# Akoma Fitness Studio: Data Model

This file holds the conceptual and logical model, the ambiguity log, and the design rationale
(section 5). The diagrams are Mermaid code: open this file in VS Code and press `Ctrl+Shift+V`.

## 1. What the spreadsheets get wrong

Found by loading the exports as they are (`sql/00_explore_raw.sql`):

| Finding | Evidence | Consequence |
|---|---|---|
| A class was booked past capacity | Strength, 2025-02-07 12:00: capacity 8, 9 bookings (ids 86 to 94) | The rule the owner fears most is already broken |
| The same booking was made twice | Kwame Owusu in Pilates on 2025-02-04, bookings 6 and 95 | Nothing stops duplicates |
| One person, two emails | `kwame.o@example.com` and `KWAME.O@example.com` | Case variants defeat a plain uniqueness check |
| Member facts repeated per row | Efua Sarpong's name, phone and plan are copied on 15 rows | Update anomaly: a missed copy leaves the data contradicting itself |
| Class facts repeated per row | Trainer and capacity are copied on every booking | The same anomaly for classes |
| Plan history overwritten | Kwame's bookings before 2025-02-10 show MONTHLY; he was on PAY_AS_YOU_GO | A disputed charge cannot be reconstructed |
| Two facts in one cell | `billing = "per 10 classes"` | Not 1NF: the unit and the quantity cannot be queried |
| Notes repeated on every booking | "Knee injury, avoid high-impact moves" appears 11 times | Notes belong to the member, not to the booking |
| Activity-less records cannot exist | A bookings export has no row for an unbooked class or a member who never booked | Q1 and Q3 need entities that exist without bookings |

## 2. Conceptual model

Scope only: what the business keeps records about and how those things relate. There are no
keys or types at this level.

```mermaid
erDiagram
    MEMBER ||--o{ BOOKING : makes
    CLASS_SESSION ||--o{ BOOKING : "is reserved by"
    CLASS_TYPE ||--o{ CLASS_SESSION : "is scheduled as"
    TRAINER ||--o{ CLASS_SESSION : leads
    MEMBER }o--o{ MEMBERSHIP_PLAN : "holds, over time"
    MEMBERSHIP_PLAN ||--|{ PLAN_PRICE : "is priced at, over time"
    MEMBER ||--o{ MEMBER_NOTE : "is described by"
    STAFF ||--o{ MEMBER_NOTE : writes
    STAFF ||--o{ MEMBERSHIP_PLAN : "changes a member's"
    STAFF ||--o{ AUDIT_ENTRY : "is accountable for"
```

- **Member to plan** is many-to-many *over time*: a member holds several plans in sequence, and
  a plan is held by many members. The logical model resolves it with `MEMBER_PLAN`.
- A **class session** is one scheduled occurrence ("Yoga, 2025-02-05 18:00"). A **class type**
  is the kind of class ("Yoga"). They are separate because capacity, time, trainer and delivery
  mode belong to the occurrence.
- An **audit entry** records who changed a price, a plan or a booking, and when.

## 3. Logical model

Vendor-neutral: keys, foreign keys on the "many" side, and many-to-many relationships resolved
through join tables.

```mermaid
erDiagram
    STAFF {
        int staff_id PK
        string full_name UK
        string role "OWNER, FRONT_DESK or SYSTEM"
    }
    MEMBER {
        int member_id PK
        string full_name
        string email UK "stored lowercase"
        string phone
        datetime registered_at
    }
    MEMBERSHIP_PLAN {
        int plan_id PK
        string code UK "MONTHLY, CLASS_PACK, PAY_AS_YOU_GO"
        string billing_unit "MONTH or CLASS"
        int units_included "1 month, 10 classes, 1 class"
    }
    PLAN_PRICE {
        int plan_id PK, FK
        date valid_from PK
        decimal price_ghs
    }
    MEMBER_PLAN {
        int member_id PK, FK
        date valid_from PK
        int plan_id FK
        int changed_by_staff_id FK
    }
    TRAINER {
        int trainer_id PK
        string display_name UK
    }
    CLASS_TYPE {
        int class_type_id PK
        string name UK
    }
    CLASS_SESSION {
        int session_id PK
        int class_type_id FK
        int trainer_id FK
        datetime starts_at
        int capacity "greater than 0"
        string delivery_mode "IN_PERSON or VIRTUAL"
        string join_url "required only when VIRTUAL"
    }
    BOOKING {
        int booking_id PK
        int member_id FK
        int session_id FK
        datetime booked_at
        string status "BOOKED or CANCELLED"
        datetime cancelled_at
    }
    MEMBER_NOTE {
        int note_id PK
        int member_id FK
        string note_text
        datetime recorded_at
        int recorded_by_staff_id FK
    }
    AUDIT_LOG {
        int audit_id PK
        string table_name
        string operation "INSERT, UPDATE or DELETE"
        datetime changed_at
        string changed_by
        json old_values
        json new_values
    }

    MEMBER ||--o{ BOOKING : makes
    CLASS_SESSION ||--o{ BOOKING : "is reserved by"
    CLASS_TYPE ||--o{ CLASS_SESSION : "is scheduled as"
    TRAINER ||--o{ CLASS_SESSION : leads
    MEMBER ||--o{ MEMBER_PLAN : "has plan periods"
    MEMBERSHIP_PLAN ||--o{ MEMBER_PLAN : "is held in"
    STAFF ||--o{ MEMBER_PLAN : records
    MEMBERSHIP_PLAN ||--|{ PLAN_PRICE : "has price periods"
    MEMBER ||--o{ MEMBER_NOTE : "is described by"
    STAFF ||--o{ MEMBER_NOTE : writes
```

### Reading every relationship in both directions

| Relationship | Left to right | Right to left |
|---|---|---|
| MEMBER to BOOKING | A member makes zero or many bookings | A booking is made by exactly one member |
| CLASS_SESSION to BOOKING | A session is reserved by zero or many bookings (at most `capacity` active) | A booking reserves exactly one session |
| CLASS_TYPE to CLASS_SESSION | A class type is scheduled as zero or many sessions | A session is of exactly one class type |
| TRAINER to CLASS_SESSION | A trainer leads zero or many sessions | A session is led by exactly one trainer |
| MEMBER to MEMBER_PLAN | A member has zero or many plan periods | A plan period belongs to exactly one member |
| MEMBERSHIP_PLAN to MEMBER_PLAN | A plan is held in zero or many plan periods | A plan period is for exactly one plan |
| STAFF to MEMBER_PLAN | A staff member records zero or many plan periods | A plan period is recorded by exactly one staff member |
| MEMBERSHIP_PLAN to PLAN_PRICE | A plan has one or many price periods | A price period prices exactly one plan |
| MEMBER to MEMBER_NOTE | A member is described by zero or many notes | A note describes exactly one member |
| STAFF to MEMBER_NOTE | A staff member writes zero or many notes | A note is written by exactly one staff member |

`AUDIT_LOG` has no foreign keys on purpose. It records changes to several tables, and it must
survive even if the row it describes, or the person who made the change, is later changed.

### How history is kept

- **Which plan, on which date:** a member's plan on date D is the `MEMBER_PLAN` row with the
  latest `valid_from` on or before D. A plan change *adds* a row; nothing is overwritten. The key
  `(member_id, valid_from)` means a member cannot have two plans starting on the same day, so
  plan periods cannot overlap.
- **What a plan cost on a date:** the same pattern on `PLAN_PRICE (plan_id, valid_from)`.
- **What happened to a booking:** bookings are cancelled (`status`, `cancelled_at`), never
  deleted.
- **Who changed what:** every insert, update and delete on `PLAN_PRICE`, `MEMBER_PLAN` and
  `BOOKING` writes an `AUDIT_LOG` row with the old and new values, the time, and the staff member.

### How the rule "never past capacity" becomes impossible

A CHECK constraint sees only one row, so it cannot count the other bookings for a session.
Instead, a trigger on `BOOKING` runs inside the same transaction as the insert:

1. It locks the session row (`SELECT ... FOR UPDATE`), so two people booking the last place at the
   same moment are handled one after the other, never both.
2. It counts the session's active bookings.
3. It refuses the booking if the session is full.

A second trigger refuses lowering a session's capacity below its current bookings.

## 4. Ambiguity log

| # | What the brief or data left unclear | Decision | Why |
|---|---|---|---|
| 1 | Which of the 9 Strength bookings on 2025-02-07 is the one that overfilled it | Assume booking ids are in booking order. The 9th, **booking 94 (Esi Quaye)**, is not loaded, and it is reported for the front desk to resolve | First come, first served is how capacity works; the database must not hold an overbooked class |
| 2 | Booking 95 repeats booking 6 with an upper-case email | Same person (emails are case-insensitive), same session, so it is a **duplicate and is dropped** | One person cannot hold two places in one class |
| 3 | How to stop case-variant duplicate emails | Store email **lowercase** (CHECK) and UNIQUE | The rule lives in the database, not in every caller |
| 4 | When members joined, and when their first plan started | First plan period starts **2025-01-01**, the start of the records | The earliest evidence is 2025-01-20 (and a change on 2025-01-25), so this covers every booking without inventing a join date per person |
| 5 | Which plan a member held before any recorded change | Members in `plan_changes.csv` start on `old_plan`; everyone else on their current plan | The change log is the only history that exists |
| 6 | When a plan change takes effect | From the start of `changed_on` | The log has a date, not a time; Kwame's booking on 2025-02-10 counts as MONTHLY |
| 7 | When each booking was made; the export only has the class time | `booked_at` = the class start time for imported rows; new bookings record the real time | This is the closest evidence available, and it is used for "the plan he was on when he made it" |
| 8 | Do cancelled bookings use up capacity? | No. Only `BOOKED` counts | A cancelled place is free again; the row is kept for history |
| 9 | Trainers are recorded only as "Daniel K." and so on | Store `display_name` as given, UNIQUE | No full names exist; they can be added later without a redesign |
| 10 | Is capacity a property of the class type or of each session? | **Per session** | It is the same per type today, but rooms and virtual classes can differ per occurrence |
| 11 | Do virtual classes have a capacity? | Yes, and they need a `join_url` (CHECK: present if and only if VIRTUAL) | The owner still needs to say "full", and an online class without a link cannot be joined |
| 12 | Rooms and session length are not given | Not modelled; a trainer cannot lead two sessions at the same start time (UNIQUE) | YAGNI: no data and no question needs them; adding them later is a new column, not a rebuild |
| 13 | Is "Front desk (Esi)" the member Esi Quaye? | Not assumed. **Staff are separate from members** | A wrong merge would corrupt the audit trail; nothing in the data links them |
| 14 | The owner has no name | Staff row named "Owner", role OWNER | The audit needs a who, and the role is what is known |
| 15 | Who recorded the plans held before the database existed | A `SYSTEM` staff row ("Data import") | Keeps `changed_by_staff_id` NOT NULL, and is honest that the actor is unknown |
| 16 | Prices have no history yet | Current prices valid from 2025-01-01; later changes add rows | Disputes need the price that applied on the day |
| 17 | Charges and payments are mentioned but not given | Not modelled; plan and price history reconstruct what applied on any date | No data and no question needs a payments ledger; a `charge` table can reference these later |
| 18 | `billing = "per 10 classes"` | `billing_unit` (MONTH or CLASS) plus `units_included` (1, 10, 1) | 1NF: one fact per column, both queryable |
| 19 | Notes are copied onto every booking | One `MEMBER_NOTE` row per distinct note per member | A note describes the member, not a booking (the full reasoning is in the rationale) |
| 20 | "Last month", "last 30 days" and "today" | Today = 2025-02-28 as a fixed date in the queries; last month = February 2025; last 30 days = 2025-01-29 to 2025-02-28 | As stated in BUSINESS_QUESTIONS.md; using `CURRENT_DATE` would give different answers each day |
| 21 | Q1 and Q3 must show unbooked sessions and members who never booked, but a bookings export cannot contain them | Seed one clearly labelled unbooked **virtual** session (2025-02-28) and one member with no bookings | Proves the queries keep zero-activity rows; it also exercises the virtual-class design |
| 22 | Must every member always have a plan? | No: **zero or many** plan periods. A member can register before choosing a plan | A foreign key cannot force "at least one child row"; forcing it would need a deferred trigger for a rule the business never stated |

## 5. Design rationale

### 5.1 Key modelling decisions

- **Class type and class session are separate entities.** "Yoga" is a kind of class. "Yoga on
  5 Feb at 18:00 with Comfort A., 12 places" is one occurrence. Capacity, start time, trainer
  and delivery mode belong to the occurrence, so they live on `class_session`. That is what lets
  one Yoga class be in person with 12 places and another be virtual with 15.
- **A booking is an entity in its own right**, not just a link between member and session. It
  has its own facts (`booked_at`, `status`, `cancelled_at`) and its own history.
- **Staff, trainers and members are separate.** Staff record changes (the audit needs a "who"),
  trainers lead classes, and members book. Nothing in the data links them (ambiguity log #13), and
  merging people wrongly would corrupt the audit trail. If one person later holds two roles, a
  foreign key can link the rows without redesigning either table.
- **Surrogate keys with natural keys enforced as UNIQUE.** Every table has a database-generated
  identity key that never changes, so foreign keys never need `ON UPDATE` rules. The real-world
  identifiers stay unique by constraint: a member's email, a plan's code, a class type's name, a
  trainer's display name, and a trainer at a given start time.
- **The plan on a booking is looked up, not stored.** A member's plan on the day of a booking is
  fully determined by `member_plan` (member + date). Copying `plan_id` onto `booking` would store
  the same fact twice, and the copies could disagree. Plan history is insert-only for the
  application (grants) and every change to it is audited, so the looked-up answer cannot drift
  silently.

### 5.2 Normalisation, from the export to 3NF

| Normal form | What the export broke | What the schema does |
|---|---|---|
| **1NF**: one value per cell, rows identified by a key | `billing = "per 10 classes"` packs a unit and a quantity into one cell. Notes were repeated in every booking row | `membership_plan.billing_unit` + `units_included`. `member_note` holds one row per note. Every table has a primary key |
| **2NF**: no column depends on only part of a composite key | (The export has no composite keys.) | The composite-key tables `plan_price (plan_id, valid_from)` and `member_plan (member_id, valid_from)` hold only facts about *that plan or member on that date*: the price, the plan, who recorded it |
| **3NF**: no column depends on another non-key column | A booking row carried `member_email → name, phone, plan, notes` and `class + time → trainer, capacity`: transitive dependencies, so one fact was copied on many rows (Efua's details 15 times) | Members, plans, class types, trainers and sessions each have their own table. `booking` holds only its own facts plus `member_id` and `session_id`. Each fact is stored once, so it can be changed once |

Two deliberate choices that go beyond 3NF:

- **`audit_log` stores whole rows as `jsonb` snapshots.** An audit must preserve values *as they
  were*. Normalising it into references would make the past change whenever the present changes.
- **Places booked are counted, not stored.** A `booked_count` column with
  `CHECK (booked_count <= capacity)` would make the capacity rule a plain CHECK, but it duplicates
  a derivable fact (a 3NF violation) that must be kept in sync. Instead the count is computed when
  needed, and the improvement's index (5.6) keeps that cheap.

### 5.3 History and audit: what the brief implies, and how it is met

The brief names four needs without naming the mechanism: which plan a member was on at any past
date, the price that applied, what happened to a disputed booking, and who changed a price or
booking and when.

- **Versioned rows with `valid_from`** (`member_plan`, `plan_price`). A change *adds* a row and
  never overwrites one. "On date D" means the latest row with `valid_from <= D` (Q4 and Q5). The
  primary key `(…, valid_from)` makes overlapping periods impossible. The application role has
  INSERT but not UPDATE or DELETE on these tables, so history can grow but cannot be rewritten.
- **Bookings are never deleted.** They are cancelled (`status`, `cancelled_at`, with a CHECK
  that the two agree), and the application role has no DELETE on `booking`. A partial unique
  index still lets a member cancel and rebook the same class.
- **`audit_log` via triggers** on `plan_price`, `member_plan` and `booking`. Every insert, update
  and delete records the table, the operation, the time, the person, and the old and new rows.
  - Triggers cannot be bypassed by a client that forgets to log, whether that is Java, psql or a GUI.
  - "Who" comes from the session setting `akoma.staff_name`, set by the application per
    transaction; without it, the database login is recorded, so it is never empty.
  - The log is **append-only for everyone**: a trigger refuses UPDATE and DELETE, the owner included.
  - The application cannot write it directly; the trigger runs as `SECURITY DEFINER` with a fixed
    `search_path`.
- **Two answers to "who"**, both kept: `member_plan.changed_by_staff_id` records who made the
  change in real life (Esi, the owner), and `audit_log.changed_by` records who wrote it into the
  database (for imported history, the import).
- **Deliberately not audited:** changes to members and class sessions, because the brief asks
  about prices and bookings. Adding either is one `CREATE TRIGGER` line using the same function.

### 5.4 The change that is coming: virtual classes, without a rebuild

- **Schema:** `class_session` has `delivery_mode` (`IN_PERSON` or `VIRTUAL`, default `IN_PERSON`)
  and `join_url`, with CHECKs that a link is present *exactly* when the class is virtual and that
  it is `https`. If the studio had started without them, the change would be two
  `ALTER TABLE … ADD COLUMN` statements and two CHECKs. Existing classes take the default, and
  PostgreSQL adds a column with a constant default without rewriting the table. No data migration,
  no new tables, no change to any other table.
- **Everything else carries over unchanged.** A virtual class has a capacity, a trainer and
  bookings exactly like an in-person one, so the capacity trigger, the duplicate-booking rule, the
  history, the audit and all five queries work as they are. Q1 already lists the seeded virtual
  class at 0% full.
- **Java:** `Delivery` is a sealed type (`InPerson` or `Virtual(joinUrl)`), so a virtual class
  without a link cannot even be constructed. The DAO maps it with an exhaustive `switch` with no
  `default`.
- **What comes after that:** a "hybrid" class becomes one more allowed value in the CHECK and one
  more `Delivery` variant, and the compiler then lists every place that must handle it. If virtual
  classes grow their own details (platform, recording link), they go in new nullable columns, or in
  a one-to-one `virtual_session_detail` table if there are many.

### 5.5 Where the free-form notes belong: the relational database

**Decision: keep the notes in PostgreSQL, in the `member_note` table, one row per note.** Do not
introduce a document store.

- **Free-form is not the same as document-shaped.** The notes are short sentences ("Knee injury,
  avoid high-impact moves"). A `text` column stores free text perfectly well. A document store
  pays off for large, nested documents whose fields vary, and these notes are not that.
- **Every note belongs to exactly one member.** A foreign key guarantees that a note can never
  point at a member who doesn't exist.
- **They are safety-relevant.** An injury or pregnancy note matters *before a class*. In the same
  database, a trainer's class list can join bookings to notes in one consistent query. In a second
  system, that join happens in application code across two stores that can disagree.
- **They are sensitive health data.** One database means one access-control model, one backup and
  one place to erase from: `ON DELETE CASCADE` removes a member's notes when the member is erased.
  A second store doubles the surface to secure, back up and keep in sync.
- **Each note records who wrote it and when** (`recorded_at`, `recorded_by_staff_id`), and changes
  are not lost in a single overwritten blob. Volume is tiny: a few notes per member.
- **When to revisit:** if notes grew into structured documents with varying fields (for example
  full fitness assessments), the first step would be a `jsonb` column on `member_note` in
  PostgreSQL. That keeps the foreign key, transactions and access control. A separate document
  store would only be worth it at a scale this studio does not have.

### 5.6 The improvement beyond the brief: places left, kept fast as history grows

`sql/07_improvement.sql` adds the view `v_session_availability` (places booked, places left and
full or not, per class) and the partial index `booking_active_by_session (session_id) WHERE
status = 'BOOKED'`.

- **Value for the front desk and owner:** staff see availability before taking a booking, instead
  of discovering a full class when the database refuses it. The owner sees nearly-full classes
  (add a session) and empty ones (promote or cancel). The view reads live data, so it can never be
  out of date.
- **Value for the rule that must never break:** the capacity trigger counts a class's active
  bookings on every booking *while holding that class's lock*. Without the index the count reads the
  whole booking table, which grows forever. With 600 members and 12,000 bookings, `EXPLAIN ANALYZE`
  shows a **Seq Scan reading 12,093 rows (2.04 ms)** become an **Index Only Scan with one search
  (0.16 ms)**, so the lock is held for less time and concurrent bookings queue less.
- **Why the existing index was not enough:** the unique index `(member_id, session_id)` leads with
  the member. It can serve a per-class count only by skip-scanning once per member (PostgreSQL 18+),
  or not at all on older versions.
- **Alternatives considered:** a waitlist (the most visible, but the largest to build), class-pack
  usage tracking (needs an assumption about when packs start; no purchase data exists), and an
  early-warning retention list (overlaps Q3). I chose availability plus the index because it
  protects the one rule that must never break and its benefit is measurable.

### 5.7 Every business rule, how it is enforced, and the proof

| Rule | Enforced by | Proven by (`sql/05_rule_checks.sql`) |
|---|---|---|
| A class is never booked past capacity | Trigger `booking_within_session_capacity` (row lock + count) | Checks 1, 2; seed refused booking 94 |
| Capacity cannot be lowered below the places booked | Trigger `session_capacity_covers_bookings` | Check 3 |
| Capacity is positive | CHECK `class_session_capacity_positive` | Check 4 |
| One active place per member per class | Partial unique index `booking_one_active_per_member_session` | Check 5; seed refused booking 95 |
| One member per email, in any letter case | CHECK `member_email_lowercase` + UNIQUE `member_email_unique` | Checks 6, 7 |
| A trainer leads one class at a time | UNIQUE `class_session_trainer_not_double_booked` | Check 8 |
| Virtual classes need an https link; in-person classes have none | CHECKs `class_session_join_url_iff_virtual`, `class_session_join_url_https` | Checks 9, 10; Java tests |
| Plan periods never overlap | Primary key `member_plan_pk` | Check 11 |
| A class with bookings cannot be deleted; nor a member with history | `ON DELETE RESTRICT` foreign keys | Check 12; Java tests and demo |
| The audit trail cannot be edited | Trigger `audit_log_append_only` | Check 13 |
| Prices are not negative; phones keep the local format | CHECKs `plan_price_not_negative`, `member_phone_format` | Checks 14, 15 |
| The application cannot rewrite history or drop data | Grants for `akoma_app` (least privilege) | Permission-denied checks in step 6; Java runs as `akoma_app` |
