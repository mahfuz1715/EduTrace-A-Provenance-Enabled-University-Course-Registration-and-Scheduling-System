# EduTrace: A Provenance-Enabled University Course Registration Database

**Course:** CSE464 — Advanced Database Systems  
**Department:** Computer Science and Engineering, East West University  
**Project category:** Provenance-enabled relational database management system  
**Implementation:** Oracle SQL/PL/SQL with an optional Flask-based administrative web interface

---

> **Implementation status:** The database setup, provenance queries, and 38 automated tests were executed successfully on a local Oracle Free 26ai installation. The Flask application was also demonstrated against real Oracle records, including a successful registration and corresponding audit events. The subsequently redesigned HTML templates have been checked through template rendering and layout previews; a brief live GUI smoke test is still recommended after replacing the six templates. The separate academic report and schema diagram are prepared outside this repository.

### Contents

- [Abstract](#1-abstract)
- [Project objectives](#2-project-objectives)
- [System architecture](#3-system-architecture)
- [Relational data model](#4-relational-data-model)
- [Data provenance design](#5-data-provenance-design)
- [Repository organization](#6-repository-organization)
- [Oracle setup and verification](#7-database-setup-in-oracle-sql-developer)
- [Flask dashboard](#8-optional-flask-provenance-dashboard)
- [Demonstration and screenshot checklist](#9-files-for-demonstration-and-assessment)
- [Scope and limitations](#10-implementation-notes-and-scope-boundaries)
- [Reference materials](#11-reference-materials)

**Quick start (first installation only):** If the `EDUTRACE` schema does not yet exist, run `sql/00_create_user.sql` as `SYSTEM`. Initialize the schema once with `sql/EduTrace_full_setup.sql` as `EDUTRACE`, using **F5**. Verify `USER_ERRORS`, execute `09_provenance_queries.sql` and `10_tests.sql`, and start the Flask GUI. **For later demonstrations, do not rerun either initialization script:** start Oracle if needed, enter the `gui` folder, run `python app.py`, and browse to `http://127.0.0.1:5000`. Reinitialization deletes existing EduTrace demo data and provenance history; see Section 7.

## 1. Abstract

EduTrace is a course-registration database designed to make important data changes traceable. It manages students, faculty members, departments, courses, academic semesters, sections, classrooms, timetables, and registrations in an interconnected Oracle relational schema. In addition to maintaining current operational records, it records how and by whom selected records changed over time.

The provenance layer consists of audit tables, database triggers, stored procedures, metadata captured from database sessions, and queries for investigating previous values and the origins of current values. In particular, registration changes automatically update a section's enrollment count, and each enrollment adjustment retains a reference to the registration audit event that caused it. An optional Flask interface displays these records, supports filtering, presents record-level timelines, and executes several database-backed demonstration actions.

The project uses an educational university-registration scenario. Its objectives and provenance concepts correspond to the **CSE464 Lab 06: Data Provenance in Oracle** handout and the **Provenance-Enabled RDBMS** term-project brief.

## 2. Project Objectives

1. Design a relational schema with primary keys, foreign keys, uniqueness rules, and domain constraints.
2. Record critical insertions, modifications, and deletions using Oracle audit triggers.
3. Preserve prior values, new values, operation types, timestamps, responsible actors, and source-record identifiers.
4. Track the relationship between registration activity and derived enrollment counts.
5. Provide SQL queries that support why-, where-, and how-provenance investigations.
6. Demonstrate provenance records through a database-connected administrative interface.
7. Exercise the main constraints, stored procedures, and audit mechanisms through repeatable tests.

## 3. System Architecture

```text
Browser (HTML templates)
         |
         v
Flask application (gui/app.py)
  |-- Admin authentication against USERS
  |-- Dashboard, audit filters, timelines
  |-- Stored-procedure-backed demo actions
         |
         v
python-oracledb database connector
         |
         v
Oracle Database (EDUTRACE schema)
  |-- Operational tables and SQL constraints
  |-- Business stored procedures
  |-- Triggers and application-actor context
  |-- Four append-only provenance tables
  |-- Reporting views and provenance queries
```

**Frontend:** server-rendered HTML and CSS, with Jinja2 templates.  
**Web backend:** Python and Flask (`gui/app.py`).  
**Database backend:** Oracle SQL and PL/SQL, including triggers, packages, functions, and stored procedures.  
**Connection layer:** `python-oracledb` executes Oracle queries and stored procedures; no mock or static audit data is used by the web application.

The Flask interface is a **provenance administration dashboard**, not a port of the earlier CSE302 PHP student portal.

## 4. Relational Data Model

### 4.1 Core entities

| Table | Purpose and principal relationships |
|---|---|
| `USERS` | Application account details and roles; linked to students and faculty |
| `DEPARTMENTS` | Academic departments; referenced by courses, students, and faculty |
| `SEMESTERS` | Academic term and active-term indicator; referenced by sections |
| `CLASSROOMS` | Room, building, and physical capacity; referenced by schedules |
| `TIMESLOTS` | Weekday and start/end times; referenced by schedules |
| `FACULTIES` | Faculty profiles linked to users and departments |
| `STUDENTS` | Student profiles linked to users and departments |
| `COURSES` | Course catalog linked to departments |
| `SECTIONS` | Course offerings in a semester, with faculty, capacity, and enrollment count |
| `SCHEDULES` | Timetable assignments linking sections, classrooms, and timeslots |
| `REGISTRATIONS` | Student-to-section registration, including active/dropped status |

### 4.2 Relationship sketch

```mermaid
erDiagram
    USERS ||--o| STUDENTS : identifies
    USERS ||--o| FACULTIES : identifies
    DEPARTMENTS ||--o{ STUDENTS : enrolls
    DEPARTMENTS ||--o{ FACULTIES : employs
    DEPARTMENTS ||--o{ COURSES : offers
    COURSES ||--o{ SECTIONS : contains
    SEMESTERS ||--o{ SECTIONS : contains
    FACULTIES o|--o{ SECTIONS : teaches
    SECTIONS ||--o{ SCHEDULES : has
    CLASSROOMS ||--o{ SCHEDULES : hosts
    TIMESLOTS ||--o{ SCHEDULES : allocates
    STUDENTS ||--o{ REGISTRATIONS : makes
    SECTIONS ||--o{ REGISTRATIONS : receives
    REGISTRATION_AUDIT ||--o{ ENROLLMENT_AUDIT : causes
```

The sketch summarizes major relations; refer to `sql/02_schema.sql` and `sql/03_audit_tables.sql` for the authoritative columns and referential actions.

### 4.3 Integrity and business rules

- Primary, foreign, unique, and check constraints validate core entities and relationships.
- A function-based unique index allows at most one active semester.
- A registration record can be marked `dropped` and subsequently reactivated; its audit history is retained.
- A stored procedure prevents duplicate active registration for the same course in different sections of the same semester.
- Section capacity is enforced for active registrations; successful registration changes update enrollment counts.
- Student timetable conflicts are checked by the registration stored procedure.
- Faculty timetable conflicts are checked using compound triggers during faculty assignment and schedule changes.
- Identical classroom/timeslot allocations are blocked by a unique constraint. **Different but overlapping timeslots for the same room are not comprehensively blocked by the present code.**

## 5. Data Provenance Design

### 5.1 Audit tables

| Audit table | Source | Recorded information |
|---|---|---|
| `REGISTRATION_AUDIT` | `REGISTRATIONS` | Registration insertion/update/deletion; student and section identifiers; old/new statuses |
| `FACULTY_ASSIGNMENT_AUDIT` | `SECTIONS` | Section creation/deletion and changes to faculty, section name, or seat capacity |
| `SCHEDULE_AUDIT` | `SCHEDULES` | Room and timeslot creation/changes/deletion, including human-readable snapshots |
| `ENROLLMENT_AUDIT` | `SECTIONS.ENROLLED_COUNT` | Previous/new enrollment count, signed delta, and originating registration audit identifier |

Audit entries include the source record ID, an operation timestamp, an actor (`PERFORMED_BY`), the database user, and available host/IP metadata. The four audit tables have triggers that reject updates and deletions, making normal application-level audit records append-only. Enrollment audit entries refer to the registration audit event that caused the count change.

### 5.2 Why, where, and how provenance

**Why-provenance — justification:** Investigate which active registrations explain a section's stored enrollment count, or identify the change event responsible for a registration's present status.

**Where-provenance — origin:** Inspect the source table, record identifier, actor, database account, and timestamp associated with a modification. Trace recorded faculty assignment or classroom booking events to their origin.

**How-provenance — transformation:** Reconstruct status transitions such as `active → dropped → active`, faculty reassignments, classroom changes, and enrollment deltas caused by registration events.

**Illustrative lineage:** A successful registration generates a `REGISTRATION_AUDIT` entry. The registration trigger then calls `SP_ADJUST_ENROLLMENT`, which updates the section's count and records an `ENROLLMENT_AUDIT` entry with `CAUSED_BY_AUDIT_ID` pointing back to the registration audit record. This is an explicit parent-to-derived-change link.

### 5.3 Provenance query coverage

The separate `sql/09_provenance_queries.sql` script organizes **17 queries into five numbered groups**. Each group is identified by its provenance role in both the SQL annotations and the `PROMPT` headings:

| Group | Topic | Primary provenance addressed |
|---|---|---|
| Q1 (a–d) | Student registration history, lifecycle, current state, reverse tracing | How, why |
| Q2 (a–c) | Activity by user, source table, operation, and date range | Where |
| Q3 (a–d) | Faculty assignments, prior faculty, and assignment history | How, where |
| Q4 (a–c) | Classroom bookings, changes, and deleted schedules | How, where, why |
| Q5 (a–c) | Enrollment changes, originating registrations, and consistency | Why, how |

Run the actual SQL queries against a populated database to obtain report screenshots. **This repository does not contain captured query-result screenshots.**

## 6. Repository Organization

```text
EduTrace/
|-- README.md
|-- sql/
|   |-- 00_create_user.sql
|   |-- 01_drop_all.sql
|   |-- 02_schema.sql
|   |-- 03_audit_tables.sql
|   |-- 04_context_and_helpers.sql
|   |-- 05_triggers.sql
|   |-- 06_procedures.sql
|   |-- 07_seed_data.sql
|   |-- 08_activity_scenario.sql
|   |-- 09_provenance_queries.sql
|   |-- 10_tests.sql
|   `-- EduTrace_full_setup.sql
`-- gui/
    |-- app.py
    |-- requirements.txt
    `-- templates/
        |-- base.html
        |-- login.html
        |-- dashboard.html
        |-- log.html
        |-- timeline.html
        `-- actions.html
```

`EduTrace_full_setup.sql` contains the setup stages **01 through 08**, in that order. It is synchronized with those separate module files. **Do not execute both the combined setup and the separate setup modules during the same initialization.**

## 7. Database Setup in Oracle SQL Developer

### 7.1 Prerequisites

- An installed and running Oracle database and a database account authorized to create the project schema.
- Oracle SQL Developer (or a compatible Oracle SQL script runner).
- An Oracle pluggable database/service for the project user.
- Python and pip only if running the optional web interface.

On Oracle AI Database Free 26ai, the standard pluggable-database service is **`FREEPDB1`**. For Oracle XE 18c/21c, the usual service is **`XEPDB1`**; Oracle XE 11g commonly uses **`XE`**. Verify the actual service before connecting rather than relying on a different version's default.

### 7.2 Create the database owner

1. Start SQL Developer and connect as `SYSTEM` to the intended pluggable database (for the Free 26ai installation used here: host `localhost`, port `1521`, service `FREEPDB1`).
2. Open `sql/00_create_user.sql` using **File → Open**.
3. Confirm the worksheet is associated with the `SYSTEM` connection.
4. Execute with **F5 (Run Script)**.
5. Create a second SQL Developer connection using the project credentials below and the **same database service**.

| Setting | Demonstration value |
|---|---|
| Username | `edutrace` |
| Password | `edutrace123` |
| Host | `localhost` |
| Port | `1521` |
| Service name (Free 26ai) | `FREEPDB1` |

**Destructive operation:** `00_create_user.sql` first executes `DROP USER EDUTRACE CASCADE` if that schema exists. Use it only for initial creation or intentional complete replacement. It can delete previous project data. The hard-coded credentials are for a local academic demonstration and should be replaced outside a trusted environment.

### 7.3 Initialize the database

1. Open `sql/EduTrace_full_setup.sql`.
2. Select the **EDUTRACE** connection at the top-right of the worksheet; do **not** run the project setup as `SYSTEM`.
3. Optionally open **View → DBMS Output**, add the `EDUTRACE` connection, and enable output. The scripts also use `SET SERVEROUTPUT ON` where relevant.
4. Press **F5 (Run Script)**, not Ctrl+Enter.
5. Inspect **Script Output** from beginning to end. Check for `ORA-`, `PLS-`, and SQL script-runner errors as well as scenario results.
6. Verify that no stored program or trigger remains invalid:

```sql
SELECT name, type, line, position, text
FROM user_errors
ORDER BY name, sequence;
```

For an additional validity check:

```sql
SELECT object_name, object_type, status
FROM user_objects
WHERE status <> 'VALID'
ORDER BY object_type, object_name;
```

Successful creation messages and an empty `USER_ERRORS` result are expected, **not a substitute for executing and verifying the script on your own Oracle installation**.

**Reinitialization:** `EduTrace_full_setup.sql` begins by removing the project's known database objects and rebuilding them. Running it again resets the existing sample data and audit history. Back up any data you need to preserve.

### 7.4 Run provenance queries

Open `sql/09_provenance_queries.sql` under the `EDUTRACE` connection and press **F5**. Capture the output for the five query groups. The script includes separate `PROMPT` headings and runs SQL against the existing audit tables and reporting views.

### 7.5 Run the provided validation tests

Open `sql/10_tests.sql` under `EDUTRACE`, ensure DBMS Output is visible, and press **F5**. The test script defines 38 checks (`T01`–`T38`) for registration rules, enrollment counts, timetable rules, provenance, immutability, and constraints. Its intended final status is:

```text
PASS: 38   FAIL: 0
```

The test block ends with `ROLLBACK` to undo its test fixtures and audit events, and it displays a final query for leftover test sections. **Observed local run:** `PASS: 38   FAIL: 0`, followed by `LEFTOVER_TEST_ROWS = 0`. These are results from one demonstrated environment, not a guarantee for other installations. Confirm the output in the target environment; reaching the end of a script alone does not establish that all checks passed.

## 8. Optional Flask Provenance Dashboard

### 8.1 Installation and startup (Windows)

From the extracted `EduTrace` project root folder, use either Windows Command Prompt or PowerShell. Packages need installing only once per Python environment.

**Command Prompt (CMD):**

```cmd
cd gui
python -m pip install -r requirements.txt
set ORA_DSN=localhost:1521/FREEPDB1
python app.py
```

**PowerShell:**

```powershell
cd gui
python -m pip install -r requirements.txt
$env:ORA_DSN = "localhost:1521/FREEPDB1"
python app.py
```

In a browser, open **http://127.0.0.1:5000**. The supplied seed demonstration account is:

| Field | Local demonstration credential |
|---|---|
| Username | `admin` |
| Password | `password` |

Run the SQL initialization before starting the GUI. On Free 26ai, the application also defaults to `localhost:1521/FREEPDB1` when `ORA_DSN` is not set. For XE 21c, set `$env:ORA_DSN = "localhost:1521/XEPDB1"`; for other installations, use the appropriate service. The configuration environment variables are `ORA_USER`, `ORA_PASSWORD`, `ORA_DSN`, `ORACLE_CLIENT_LIB`, and `SECRET_KEY`. `ORA_DSN` can be omitted if the code default matches the running Oracle service.

### 8.2 What the web interface demonstrates

| Page | URL | Database-backed functionality |
|---|---|---|
| Administrator sign-in | `/login` | Checks the `USERS` table and bcrypt password hash |
| Dashboard | `/` | Counts audit records; summarizes user activity, recent changes, and enrollment consistency |
| Audit log | `/log` | Filters Oracle provenance records by source, actor, operation, and date range |
| Record timeline | `/timeline/<table>/<record_id>` | Shows a chronological history and old/new field differences |
| Demonstration actions | `/actions` | Calls registration, drop-registration, and faculty-assignment stored procedures |

**How frontend and backend are connected:** An administrator submits a form in the browser. Flask validates the session and calls an Oracle stored procedure through `python-oracledb`. The application first sets the session's actor using `PKG_PROV_CTX.SET_ACTOR`. On success, Flask commits the transaction; Oracle's triggers create the corresponding audit records. The Audit Log and Timeline pages then read those records from the same database. This is a real backend integration, not a static frontend illustration.

**Frontend presentation:** The six templates in `gui/templates/` form a coordinated, responsive administrative interface: shared layout/navigation (`base.html`), administrator sign-in, audit summary dashboard, filterable audit explorer, record-level history timeline, and database action forms. The revised design keeps styling in `base.html`, so it does not require a new standalone CSS asset. Presentation changes do not require database reinitialization; verify login, filters, timeline, and one stored-procedure-backed action after replacing the templates.

The GUI uses a development server and supplied demonstration passwords; it is suitable for a controlled local course demonstration, **not a production authentication or security deployment**. The optional GUI shows provenance administration rather than a complete multi-role student/faculty portal.

## 9. ## Team Members

| Name | Student ID |
|---|---|
| Mahfuz Uddin Ahmed | 2023-1-60-207 |
| Shawna Akter | 2023-1-60-071 |
| Nafisha Islam | 2023-3-60-510 |
