# Akoma Fitness Studio: Data Model

This file holds the conceptual and logical model, the ambiguity log, and (later) the design
rationale. The diagrams are Mermaid code: open this file in VS Code and press `Ctrl+Shift+V`.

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
