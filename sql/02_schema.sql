SET SQLBLANKLINES ON
SET DEFINE OFF

-- Operational relational schema: keys, referential rules, and registration constraints.

CREATE SEQUENCE seq_users         START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_departments   START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_semesters     START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_classrooms    START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_timeslots     START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_faculties     START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_students      START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_courses       START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_sections      START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_schedules     START WITH 1 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_registrations START WITH 1 INCREMENT BY 1 NOCACHE;

CREATE TABLE users (
  user_id        NUMBER(10)    NOT NULL,
  username       VARCHAR2(50)  NOT NULL,
  password_hash  VARCHAR2(255) NOT NULL,
  user_role      VARCHAR2(10)  NOT NULL,
  created_at     TIMESTAMP     DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_users          PRIMARY KEY (user_id),
  CONSTRAINT uq_users_username UNIQUE (username),
  CONSTRAINT ck_users_role     CHECK (user_role IN ('admin','student','faculty'))
);

CREATE TABLE departments (
  dept_id     NUMBER(10)    NOT NULL,
  dept_name   VARCHAR2(100) NOT NULL,
  dept_code   VARCHAR2(10)  NOT NULL,
  created_at  TIMESTAMP     DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_departments  PRIMARY KEY (dept_id),
  CONSTRAINT uq_dept_name    UNIQUE (dept_name),
  CONSTRAINT uq_dept_code    UNIQUE (dept_code)
);

CREATE TABLE semesters (
  semester_id    NUMBER(10)   NOT NULL,
  semester_name  VARCHAR2(50) NOT NULL,
  semester_year  NUMBER(4)    NOT NULL,
  is_active      NUMBER(1)    DEFAULT 0 NOT NULL,
  CONSTRAINT pk_semesters   PRIMARY KEY (semester_id),
  CONSTRAINT uq_semester    UNIQUE (semester_name, semester_year),
  CONSTRAINT ck_sem_active  CHECK (is_active IN (0,1))
);

-- At most one semester can be marked active at any time.
CREATE UNIQUE INDEX ux_semesters_one_active
  ON semesters (CASE WHEN is_active = 1 THEN 1 END);

CREATE TABLE classrooms (
  classroom_id  NUMBER(10)   NOT NULL,
  room_number   VARCHAR2(20) NOT NULL,
  building      VARCHAR2(50) NOT NULL,
  capacity      NUMBER(5)    NOT NULL,
  CONSTRAINT pk_classrooms   PRIMARY KEY (classroom_id),
  CONSTRAINT uq_room_number  UNIQUE (room_number),
  CONSTRAINT ck_room_cap     CHECK (capacity > 0)
);

CREATE TABLE timeslots (
  timeslot_id  NUMBER(10)   NOT NULL,
  day_of_week  VARCHAR2(10) NOT NULL,
  start_time   VARCHAR2(5)  NOT NULL,   
  end_time     VARCHAR2(5)  NOT NULL,
  CONSTRAINT pk_timeslots  PRIMARY KEY (timeslot_id),
  CONSTRAINT uq_slot       UNIQUE (day_of_week, start_time, end_time),
  CONSTRAINT ck_slot_day   CHECK (day_of_week IN ('Sunday','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')),
  CONSTRAINT ck_slot_start CHECK (REGEXP_LIKE(start_time, '^([01][0-9]|2[0-3]):[0-5][0-9]$')),
  CONSTRAINT ck_slot_end   CHECK (REGEXP_LIKE(end_time,   '^([01][0-9]|2[0-3]):[0-5][0-9]$')),
  CONSTRAINT ck_slot_order CHECK (start_time < end_time)
);

CREATE TABLE faculties (
  faculty_id   NUMBER(10)    NOT NULL,
  user_id      NUMBER(10)    NOT NULL,
  faculty_name VARCHAR2(100) NOT NULL,
  email        VARCHAR2(100) NOT NULL,
  phone        VARCHAR2(20),
  dept_id      NUMBER(10)    NOT NULL,
  designation  VARCHAR2(50),
  CONSTRAINT pk_faculties      PRIMARY KEY (faculty_id),
  CONSTRAINT uq_fac_user       UNIQUE (user_id),
  CONSTRAINT uq_fac_email      UNIQUE (email),
  CONSTRAINT fk_fac_user       FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE,
  CONSTRAINT fk_fac_dept       FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);

CREATE TABLE students (
  student_id     NUMBER(10)    NOT NULL,
  user_id        NUMBER(10)    NOT NULL,
  student_name   VARCHAR2(100) NOT NULL,
  student_id_no  VARCHAR2(20)  NOT NULL,
  email          VARCHAR2(100) NOT NULL,
  phone          VARCHAR2(20),
  dept_id        NUMBER(10)    NOT NULL,
  batch          VARCHAR2(20),
  CONSTRAINT pk_students       PRIMARY KEY (student_id),
  CONSTRAINT uq_stu_user       UNIQUE (user_id),
  CONSTRAINT uq_stu_idno       UNIQUE (student_id_no),
  CONSTRAINT uq_stu_email      UNIQUE (email),
  CONSTRAINT fk_stu_user       FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE,
  CONSTRAINT fk_stu_dept       FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);

CREATE TABLE courses (
  course_id     NUMBER(10)    NOT NULL,
  course_code   VARCHAR2(20)  NOT NULL,
  course_name   VARCHAR2(150) NOT NULL,
  credit_hours  NUMBER(3,1)   NOT NULL,
  dept_id       NUMBER(10)    NOT NULL,
  CONSTRAINT pk_courses       PRIMARY KEY (course_id),
  CONSTRAINT uq_course_code   UNIQUE (course_code),
  CONSTRAINT ck_course_credit CHECK (credit_hours > 0),
  CONSTRAINT fk_course_dept   FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);

CREATE TABLE sections (
  section_id      NUMBER(10)   NOT NULL,
  section_name    VARCHAR2(10) NOT NULL,
  course_id       NUMBER(10)   NOT NULL,
  semester_id     NUMBER(10)   NOT NULL,
  faculty_id      NUMBER(10),
  seat_capacity   NUMBER(5)    DEFAULT 40 NOT NULL,
  enrolled_count  NUMBER(5)    DEFAULT 0  NOT NULL,
  CONSTRAINT pk_sections        PRIMARY KEY (section_id),
  CONSTRAINT uq_section         UNIQUE (section_name, course_id, semester_id),
  CONSTRAINT ck_sec_capacity    CHECK (seat_capacity > 0),
  CONSTRAINT ck_sec_enrolled    CHECK (enrolled_count >= 0),
  CONSTRAINT ck_sec_enrolled_le CHECK (enrolled_count <= seat_capacity),
  CONSTRAINT fk_sec_course      FOREIGN KEY (course_id)   REFERENCES courses (course_id),
  CONSTRAINT fk_sec_semester    FOREIGN KEY (semester_id) REFERENCES semesters (semester_id),
  CONSTRAINT fk_sec_faculty     FOREIGN KEY (faculty_id)  REFERENCES faculties (faculty_id) ON DELETE SET NULL
);

CREATE TABLE schedules (
  schedule_id   NUMBER(10) NOT NULL,
  section_id    NUMBER(10) NOT NULL,
  classroom_id  NUMBER(10) NOT NULL,
  timeslot_id   NUMBER(10) NOT NULL,
  CONSTRAINT pk_schedules       PRIMARY KEY (schedule_id),
  CONSTRAINT uq_no_room_clash   UNIQUE (classroom_id, timeslot_id),
  CONSTRAINT uq_section_slot    UNIQUE (section_id, timeslot_id),
  CONSTRAINT fk_sch_section     FOREIGN KEY (section_id)   REFERENCES sections (section_id)   ON DELETE CASCADE,
  CONSTRAINT fk_sch_classroom   FOREIGN KEY (classroom_id) REFERENCES classrooms (classroom_id),
  CONSTRAINT fk_sch_timeslot    FOREIGN KEY (timeslot_id)  REFERENCES timeslots (timeslot_id)
);

CREATE TABLE registrations (
  reg_id      NUMBER(10)  NOT NULL,
  student_id  NUMBER(10)  NOT NULL,
  section_id  NUMBER(10)  NOT NULL,
  reg_date    TIMESTAMP   DEFAULT SYSTIMESTAMP NOT NULL,
  status      VARCHAR2(10) DEFAULT 'active' NOT NULL,
  CONSTRAINT pk_registrations  PRIMARY KEY (reg_id),
  CONSTRAINT uq_reg            UNIQUE (student_id, section_id),
  CONSTRAINT ck_reg_status     CHECK (status IN ('active','dropped')),
  CONSTRAINT fk_reg_student    FOREIGN KEY (student_id) REFERENCES students (student_id),
  CONSTRAINT fk_reg_section    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);

CREATE INDEX ix_fac_dept     ON faculties (dept_id);
CREATE INDEX ix_stu_dept     ON students (dept_id);
CREATE INDEX ix_course_dept  ON courses (dept_id);
CREATE INDEX ix_sec_course   ON sections (course_id);
CREATE INDEX ix_sec_semester ON sections (semester_id);
CREATE INDEX ix_sec_faculty  ON sections (faculty_id);
CREATE INDEX ix_sch_section  ON schedules (section_id);
CREATE INDEX ix_sch_slot     ON schedules (timeslot_id);
CREATE INDEX ix_reg_section  ON registrations (section_id);

-- Sequences plus BEFORE INSERT triggers provide Oracle-generated surrogate IDs.
CREATE OR REPLACE TRIGGER trg_users_bi BEFORE INSERT ON users FOR EACH ROW
BEGIN IF :NEW.user_id IS NULL THEN :NEW.user_id := seq_users.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_departments_bi BEFORE INSERT ON departments FOR EACH ROW
BEGIN IF :NEW.dept_id IS NULL THEN :NEW.dept_id := seq_departments.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_semesters_bi BEFORE INSERT ON semesters FOR EACH ROW
BEGIN IF :NEW.semester_id IS NULL THEN :NEW.semester_id := seq_semesters.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_classrooms_bi BEFORE INSERT ON classrooms FOR EACH ROW
BEGIN IF :NEW.classroom_id IS NULL THEN :NEW.classroom_id := seq_classrooms.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_timeslots_bi BEFORE INSERT ON timeslots FOR EACH ROW
BEGIN IF :NEW.timeslot_id IS NULL THEN :NEW.timeslot_id := seq_timeslots.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_faculties_bi BEFORE INSERT ON faculties FOR EACH ROW
BEGIN IF :NEW.faculty_id IS NULL THEN :NEW.faculty_id := seq_faculties.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_students_bi BEFORE INSERT ON students FOR EACH ROW
BEGIN IF :NEW.student_id IS NULL THEN :NEW.student_id := seq_students.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_courses_bi BEFORE INSERT ON courses FOR EACH ROW
BEGIN IF :NEW.course_id IS NULL THEN :NEW.course_id := seq_courses.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_sections_bi BEFORE INSERT ON sections FOR EACH ROW
BEGIN IF :NEW.section_id IS NULL THEN :NEW.section_id := seq_sections.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_schedules_bi BEFORE INSERT ON schedules FOR EACH ROW
BEGIN IF :NEW.schedule_id IS NULL THEN :NEW.schedule_id := seq_schedules.NEXTVAL; END IF; END;
/
CREATE OR REPLACE TRIGGER trg_registrations_bi BEFORE INSERT ON registrations FOR EACH ROW
BEGIN IF :NEW.reg_id IS NULL THEN :NEW.reg_id := seq_registrations.NEXTVAL; END IF; END;
/

-- Derived read-only views for student and faculty scheduling summaries.
CREATE OR REPLACE VIEW vw_student_routine AS
SELECT r.student_id, s.student_name, s.student_id_no,
       co.course_code, co.course_name, sec.section_name,
       sem.semester_name, sem.semester_year,
       f.faculty_name, cr.room_number, cr.building,
       ts.day_of_week, ts.start_time, ts.end_time, r.status
FROM registrations r
JOIN students  s   ON s.student_id   = r.student_id
JOIN sections  sec ON sec.section_id = r.section_id
JOIN courses   co  ON co.course_id   = sec.course_id
JOIN semesters sem ON sem.semester_id = sec.semester_id
LEFT JOIN faculties  f   ON f.faculty_id    = sec.faculty_id
LEFT JOIN schedules  sch ON sch.section_id  = sec.section_id
LEFT JOIN classrooms cr  ON cr.classroom_id = sch.classroom_id
LEFT JOIN timeslots  ts  ON ts.timeslot_id  = sch.timeslot_id
WHERE r.status = 'active';

CREATE OR REPLACE VIEW vw_faculty_schedule AS
SELECT f.faculty_id, f.faculty_name, co.course_code, co.course_name,
       sec.section_name, sem.semester_name, sem.semester_year,
       cr.room_number, cr.building, ts.day_of_week, ts.start_time, ts.end_time
FROM sections sec
JOIN faculties f   ON f.faculty_id   = sec.faculty_id
JOIN courses   co  ON co.course_id   = sec.course_id
JOIN semesters sem ON sem.semester_id = sec.semester_id
LEFT JOIN schedules  sch ON sch.section_id  = sec.section_id
LEFT JOIN classrooms cr  ON cr.classroom_id = sch.classroom_id
LEFT JOIN timeslots  ts  ON ts.timeslot_id  = sch.timeslot_id;
