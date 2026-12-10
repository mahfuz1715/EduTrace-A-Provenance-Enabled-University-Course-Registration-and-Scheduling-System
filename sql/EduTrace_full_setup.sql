SET SQLBLANKLINES ON
SET DEFINE OFF

-- Rebuild step: remove only the project's known objects; existing audit history is lost.

DECLARE
  -- Missing objects are tolerated so that the setup can start with an empty schema.
  PROCEDURE drop_it(p_sql IN VARCHAR2) IS
  BEGIN
    EXECUTE IMMEDIATE p_sql;
  EXCEPTION
    WHEN OTHERS THEN NULL;   
  END;
BEGIN
  
  FOR v IN (SELECT column_value AS n FROM TABLE(SYS.ODCIVARCHAR2LIST(
              'VW_STUDENT_ROUTINE','VW_FACULTY_SCHEDULE','VW_PROVENANCE_LOG',
              'VW_REGISTRATION_LATEST','VW_ENROLLMENT_CONSISTENCY'))) LOOP
    drop_it('DROP VIEW ' || v.n);
  END LOOP;

  
  FOR p IN (SELECT column_value AS n FROM TABLE(SYS.ODCIVARCHAR2LIST(
              'SP_REGISTER_STUDENT','SP_DROP_REGISTRATION','SP_ASSIGN_FACULTY',
              'SP_ADD_SCHEDULE','SP_MOVE_SCHEDULE','SP_DELETE_SCHEDULE',
              'SP_SET_ACTIVE_SEMESTER','SP_ADJUST_ENROLLMENT'))) LOOP
    drop_it('DROP PROCEDURE ' || p.n);
  END LOOP;
  FOR f IN (SELECT column_value AS n FROM TABLE(SYS.ODCIVARCHAR2LIST(
              'FN_ROOM_DESC','FN_SLOT_DESC','FN_STUDENT_ID','FN_FACULTY_ID',
              'FN_ROOM_ID','FN_SLOT_ID','FN_SECTION_ID','FN_REG_ID'))) LOOP
    drop_it('DROP FUNCTION ' || f.n);
  END LOOP;
  drop_it('DROP PACKAGE pkg_prov_ctx');

  
  FOR t IN (SELECT column_value AS n FROM TABLE(SYS.ODCIVARCHAR2LIST(
              'ENROLLMENT_AUDIT','REGISTRATION_AUDIT','FACULTY_ASSIGNMENT_AUDIT',
              'SCHEDULE_AUDIT','REGISTRATIONS','SCHEDULES','SECTIONS','STUDENTS',
              'FACULTIES','COURSES','TIMESLOTS','CLASSROOMS','SEMESTERS',
              'DEPARTMENTS','USERS'))) LOOP
    drop_it('DROP TABLE ' || t.n || ' CASCADE CONSTRAINTS PURGE');
  END LOOP;

  
  FOR s IN (SELECT column_value AS n FROM TABLE(SYS.ODCIVARCHAR2LIST(
              'SEQ_USERS','SEQ_DEPARTMENTS','SEQ_SEMESTERS','SEQ_CLASSROOMS',
              'SEQ_TIMESLOTS','SEQ_FACULTIES','SEQ_STUDENTS','SEQ_COURSES',
              'SEQ_SECTIONS','SEQ_SCHEDULES','SEQ_REGISTRATIONS','SEQ_AUDIT'))) LOOP
    drop_it('DROP SEQUENCE ' || s.n);
  END LOOP;
END;
/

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

SET SQLBLANKLINES ON
SET DEFINE OFF

-- Provenance layer: immutable audit history for selected core changes.

CREATE SEQUENCE seq_audit START WITH 10001 INCREMENT BY 1 NOCACHE;

CREATE TABLE registration_audit (
  audit_id        NUMBER(12)    NOT NULL,
  operation_type  VARCHAR2(10)  NOT NULL,
  source_table    VARCHAR2(30)  DEFAULT 'REGISTRATIONS' NOT NULL,
  record_id       NUMBER(10)    NOT NULL,           
  student_id      NUMBER(10),
  old_section_id  NUMBER(10),
  new_section_id  NUMBER(10),
  old_status      VARCHAR2(10),
  new_status      VARCHAR2(10),
  operation_time  TIMESTAMP     DEFAULT SYSTIMESTAMP NOT NULL,
  performed_by    VARCHAR2(100),                    
  db_user         VARCHAR2(30),
  client_host     VARCHAR2(100),
  ip_address      VARCHAR2(45),
  CONSTRAINT pk_registration_audit PRIMARY KEY (audit_id),
  CONSTRAINT ck_regaudit_op CHECK (operation_type IN ('INSERT','UPDATE','DELETE'))
);

CREATE TABLE faculty_assignment_audit (
  audit_id           NUMBER(12)   NOT NULL,
  operation_type     VARCHAR2(10) NOT NULL,
  source_table       VARCHAR2(30) DEFAULT 'SECTIONS' NOT NULL,
  record_id          NUMBER(10)   NOT NULL,         
  course_id          NUMBER(10),
  semester_id        NUMBER(10),
  old_faculty_id     NUMBER(10),
  new_faculty_id     NUMBER(10),
  old_section_name   VARCHAR2(10),
  new_section_name   VARCHAR2(10),
  old_seat_capacity  NUMBER(5),
  new_seat_capacity  NUMBER(5),
  operation_time     TIMESTAMP    DEFAULT SYSTIMESTAMP NOT NULL,
  performed_by       VARCHAR2(100),
  db_user            VARCHAR2(30),
  client_host        VARCHAR2(100),
  ip_address         VARCHAR2(45),
  CONSTRAINT pk_faculty_assignment_audit PRIMARY KEY (audit_id),
  CONSTRAINT ck_facaudit_op CHECK (operation_type IN ('INSERT','UPDATE','DELETE'))
);

CREATE TABLE schedule_audit (
  audit_id         NUMBER(12)   NOT NULL,
  operation_type   VARCHAR2(10) NOT NULL,
  source_table     VARCHAR2(30) DEFAULT 'SCHEDULES' NOT NULL,
  record_id        NUMBER(10)   NOT NULL,           
  old_section_id   NUMBER(10),
  new_section_id   NUMBER(10),
  old_classroom_id NUMBER(10),
  new_classroom_id NUMBER(10),
  old_timeslot_id  NUMBER(10),
  new_timeslot_id  NUMBER(10),
  old_room_desc    VARCHAR2(100),
  new_room_desc    VARCHAR2(100),
  old_slot_desc    VARCHAR2(60),
  new_slot_desc    VARCHAR2(60),
  operation_time   TIMESTAMP    DEFAULT SYSTIMESTAMP NOT NULL,
  performed_by     VARCHAR2(100),
  db_user          VARCHAR2(30),
  client_host      VARCHAR2(100),
  ip_address       VARCHAR2(45),
  CONSTRAINT pk_schedule_audit PRIMARY KEY (audit_id),
  CONSTRAINT ck_schaudit_op CHECK (operation_type IN ('INSERT','UPDATE','DELETE'))
);

-- Each enrollment adjustment retains the registration audit ID that caused it.
CREATE TABLE enrollment_audit (
  audit_id             NUMBER(12)   NOT NULL,
  source_table         VARCHAR2(30) DEFAULT 'SECTIONS' NOT NULL,
  record_id            NUMBER(10)   NOT NULL,       
  old_enrolled_count   NUMBER(5)    NOT NULL,
  new_enrolled_count   NUMBER(5)    NOT NULL,
  delta                NUMBER(3)    NOT NULL,       
  caused_by_table      VARCHAR2(30) NOT NULL,       
  caused_by_record_id  NUMBER(10)   NOT NULL,       
  caused_by_audit_id   NUMBER(12)   NOT NULL,       
  trigger_operation    VARCHAR2(10) NOT NULL,       
  operation_time       TIMESTAMP    DEFAULT SYSTIMESTAMP NOT NULL,
  performed_by         VARCHAR2(100),
  db_user              VARCHAR2(30),
  client_host          VARCHAR2(100),
  ip_address           VARCHAR2(45),
  CONSTRAINT pk_enrollment_audit PRIMARY KEY (audit_id),
  CONSTRAINT fk_enraudit_regaudit FOREIGN KEY (caused_by_audit_id) REFERENCES registration_audit (audit_id)
);

CREATE INDEX ix_regaudit_student ON registration_audit (student_id);
CREATE INDEX ix_regaudit_record  ON registration_audit (record_id);
CREATE INDEX ix_facaudit_record  ON faculty_assignment_audit (record_id);
CREATE INDEX ix_schaudit_record  ON schedule_audit (record_id);
CREATE INDEX ix_enraudit_section ON enrollment_audit (record_id);
CREATE INDEX ix_enraudit_cause   ON enrollment_audit (caused_by_audit_id);

-- The unified log lets the GUI filter events across all four audit sources.
CREATE OR REPLACE VIEW vw_provenance_log AS
SELECT audit_id, 'REGISTRATIONS' AS source_table, record_id, operation_type, operation_time,
       performed_by, db_user,
       'section_id=' || old_section_id || ', status=' || old_status AS old_value,
       'section_id=' || new_section_id || ', status=' || new_status AS new_value
FROM registration_audit
UNION ALL
SELECT audit_id, 'SECTIONS', record_id, operation_type, operation_time,
       performed_by, db_user,
       'name=' || old_section_name || ', faculty_id=' || old_faculty_id || ', capacity=' || old_seat_capacity,
       'name=' || new_section_name || ', faculty_id=' || new_faculty_id || ', capacity=' || new_seat_capacity
FROM faculty_assignment_audit
UNION ALL
SELECT audit_id, 'SCHEDULES', record_id, operation_type, operation_time,
       performed_by, db_user,
       'room=' || old_room_desc || ', slot=' || old_slot_desc,
       'room=' || new_room_desc || ', slot=' || new_slot_desc
FROM schedule_audit
UNION ALL
SELECT audit_id, 'SECTIONS(enrolled_count)', record_id, 'UPDATE', operation_time,
       performed_by, db_user,
       'enrolled_count=' || old_enrolled_count,
       'enrolled_count=' || new_enrolled_count
FROM enrollment_audit;

CREATE OR REPLACE VIEW vw_registration_latest AS
SELECT r.reg_id, r.student_id, r.section_id, r.status,
       a.operation_type AS last_operation,
       a.operation_time AS last_operation_time,
       a.performed_by   AS last_performed_by
FROM registrations r
JOIN registration_audit a ON a.record_id = r.reg_id
WHERE a.audit_id = (SELECT MAX(x.audit_id) FROM registration_audit x WHERE x.record_id = r.reg_id);

CREATE OR REPLACE VIEW vw_enrollment_consistency AS
SELECT sec.section_id, co.course_code, sec.section_name,
       sec.enrolled_count AS stored_count,
       (SELECT COUNT(*) FROM registrations r
         WHERE r.section_id = sec.section_id AND r.status = 'active') AS actual_active_regs,
       (SELECT NVL(SUM(ea.delta), 0) FROM enrollment_audit ea
         WHERE ea.record_id = sec.section_id) AS audited_delta_sum,
       CASE
         WHEN sec.enrolled_count = (SELECT COUNT(*) FROM registrations r
                                     WHERE r.section_id = sec.section_id AND r.status = 'active')
          AND sec.enrolled_count = (SELECT NVL(SUM(ea.delta), 0) FROM enrollment_audit ea
                                     WHERE ea.record_id = sec.section_id)
         THEN 'OK' ELSE 'MISMATCH'
       END AS check_result
FROM sections sec
JOIN courses co ON co.course_id = sec.course_id;

SET SQLBLANKLINES ON
SET DEFINE OFF

-- Session context records the application actor separately from the Oracle DB login.

CREATE OR REPLACE PACKAGE pkg_prov_ctx AS
  PROCEDURE set_actor(p_actor IN VARCHAR2);
  PROCEDURE clear_actor;
  FUNCTION actor       RETURN VARCHAR2;
  FUNCTION db_user     RETURN VARCHAR2;
  FUNCTION client_host RETURN VARCHAR2;
  FUNCTION ip_address  RETURN VARCHAR2;
END pkg_prov_ctx;
/

CREATE OR REPLACE PACKAGE BODY pkg_prov_ctx AS
  PROCEDURE set_actor(p_actor IN VARCHAR2) IS
  BEGIN
    DBMS_SESSION.SET_IDENTIFIER(SUBSTR(p_actor, 1, 64));
  END set_actor;

  PROCEDURE clear_actor IS
  BEGIN
    DBMS_SESSION.CLEAR_IDENTIFIER;
  END clear_actor;

  FUNCTION actor RETURN VARCHAR2 IS
    v VARCHAR2(100);
  BEGIN
    v := SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER');
    IF v IS NULL THEN
      v := SYS_CONTEXT('USERENV', 'SESSION_USER');
    END IF;
    RETURN SUBSTR(v, 1, 100);
  END actor;

  FUNCTION db_user RETURN VARCHAR2 IS
  BEGIN
    RETURN SUBSTR(SYS_CONTEXT('USERENV', 'SESSION_USER'), 1, 30);
  END db_user;

  FUNCTION client_host RETURN VARCHAR2 IS
  BEGIN
    RETURN SUBSTR(SYS_CONTEXT('USERENV', 'HOST'), 1, 100);
  END client_host;

  FUNCTION ip_address RETURN VARCHAR2 IS
  BEGIN
    RETURN SUBSTR(SYS_CONTEXT('USERENV', 'IP_ADDRESS'), 1, 45);
  END ip_address;
END pkg_prov_ctx;
/

CREATE OR REPLACE FUNCTION fn_room_desc(p_classroom_id IN NUMBER) RETURN VARCHAR2 IS
  v VARCHAR2(100);
BEGIN
  IF p_classroom_id IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT building || ' / ' || room_number INTO v
    FROM classrooms WHERE classroom_id = p_classroom_id;
  RETURN v;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 'room#' || p_classroom_id;
END fn_room_desc;
/

CREATE OR REPLACE FUNCTION fn_slot_desc(p_timeslot_id IN NUMBER) RETURN VARCHAR2 IS
  v VARCHAR2(60);
BEGIN
  IF p_timeslot_id IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT day_of_week || ' ' || start_time || '-' || end_time INTO v
    FROM timeslots WHERE timeslot_id = p_timeslot_id;
  RETURN v;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    RETURN 'slot#' || p_timeslot_id;
END fn_slot_desc;
/

CREATE OR REPLACE FUNCTION fn_student_id(p_student_id_no IN VARCHAR2) RETURN NUMBER IS
  v NUMBER;
BEGIN
  SELECT student_id INTO v FROM students WHERE student_id_no = p_student_id_no;
  RETURN v;
END fn_student_id;
/

CREATE OR REPLACE FUNCTION fn_faculty_id(p_email IN VARCHAR2) RETURN NUMBER IS
  v NUMBER;
BEGIN
  SELECT faculty_id INTO v FROM faculties WHERE email = p_email;
  RETURN v;
END fn_faculty_id;
/

CREATE OR REPLACE FUNCTION fn_room_id(p_room_number IN VARCHAR2) RETURN NUMBER IS
  v NUMBER;
BEGIN
  SELECT classroom_id INTO v FROM classrooms WHERE room_number = p_room_number;
  RETURN v;
END fn_room_id;
/

CREATE OR REPLACE FUNCTION fn_slot_id(p_day IN VARCHAR2, p_start IN VARCHAR2) RETURN NUMBER IS
  v NUMBER;
BEGIN
  SELECT timeslot_id INTO v FROM timeslots
   WHERE day_of_week = p_day AND start_time = p_start;
  RETURN v;
END fn_slot_id;
/

CREATE OR REPLACE FUNCTION fn_section_id(p_course_code IN VARCHAR2, p_section_name IN VARCHAR2) RETURN NUMBER IS
  v NUMBER;
BEGIN
  SELECT sec.section_id INTO v
    FROM sections sec
    JOIN courses co   ON co.course_id    = sec.course_id
    JOIN semesters se ON se.semester_id  = sec.semester_id
   WHERE co.course_code = p_course_code
     AND sec.section_name = p_section_name
     AND se.is_active = 1;
  RETURN v;
END fn_section_id;
/

CREATE OR REPLACE FUNCTION fn_reg_id(p_student_id_no IN VARCHAR2, p_course_code IN VARCHAR2, p_section_name IN VARCHAR2) RETURN NUMBER IS
  v NUMBER;
BEGIN
  SELECT r.reg_id INTO v
    FROM registrations r
   WHERE r.student_id = fn_student_id(p_student_id_no)
     AND r.section_id = fn_section_id(p_course_code, p_section_name);
  RETURN v;
END fn_reg_id;
/

-- Registration-trigger helper: update stored enrollment and log its causal audit ID.
CREATE OR REPLACE PROCEDURE sp_adjust_enrollment(
  p_section_id    IN NUMBER,
  p_delta         IN NUMBER,
  p_reg_id        IN NUMBER,
  p_reg_audit_id  IN NUMBER,
  p_trigger_op    IN VARCHAR2
) IS
  v_new NUMBER;
BEGIN
  UPDATE sections
     SET enrolled_count = enrolled_count + p_delta
   WHERE section_id = p_section_id
  RETURNING enrolled_count INTO v_new;

  IF SQL%ROWCOUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20020, 'sp_adjust_enrollment: section ' || p_section_id || ' not found');
  END IF;

  INSERT INTO enrollment_audit (
    audit_id, source_table, record_id, old_enrolled_count, new_enrolled_count, delta,
    caused_by_table, caused_by_record_id, caused_by_audit_id, trigger_operation,
    operation_time, performed_by, db_user, client_host, ip_address)
  VALUES (
    seq_audit.NEXTVAL, 'SECTIONS', p_section_id, v_new - p_delta, v_new, p_delta,
    'REGISTRATIONS', p_reg_id, p_reg_audit_id, p_trigger_op,
    SYSTIMESTAMP, pkg_prov_ctx.actor, pkg_prov_ctx.db_user,
    pkg_prov_ctx.client_host, pkg_prov_ctx.ip_address);
END sp_adjust_enrollment;
/

SET SQLBLANKLINES ON
SET DEFINE OFF

-- DML triggers enforce key rules and capture before/after provenance automatically.

CREATE OR REPLACE TRIGGER trg_registrations_validate
BEFORE INSERT OR UPDATE OF status, section_id ON registrations
FOR EACH ROW
DECLARE
  v_enrolled sections.enrolled_count%TYPE;
  v_capacity sections.seat_capacity%TYPE;
BEGIN
  IF :NEW.status = 'active'
     AND (INSERTING OR :OLD.status <> 'active' OR :OLD.section_id <> :NEW.section_id) THEN
    SELECT enrolled_count, seat_capacity
      INTO v_enrolled, v_capacity
      FROM sections
     WHERE section_id = :NEW.section_id;

    IF v_enrolled >= v_capacity THEN
      RAISE_APPLICATION_ERROR(-20001,
        'SECTION_FULL: section ' || :NEW.section_id || ' has no free seats');
    END IF;
  END IF;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    NULL;  
END trg_registrations_validate;
/

-- Registration changes also produce the linked enrollment-count audit event.
CREATE OR REPLACE TRIGGER trg_registrations_prov
AFTER INSERT OR UPDATE OR DELETE ON registrations
FOR EACH ROW
DECLARE
  v_op        VARCHAR2(10);
  v_audit_id  NUMBER;
BEGIN
  IF INSERTING THEN
    v_op := 'INSERT';
  ELSIF UPDATING THEN
    v_op := 'UPDATE';
  ELSE
    v_op := 'DELETE';
  END IF;

  
  v_audit_id := seq_audit.NEXTVAL;
  INSERT INTO registration_audit (
    audit_id, operation_type, source_table, record_id, student_id,
    old_section_id, new_section_id, old_status, new_status,
    operation_time, performed_by, db_user, client_host, ip_address)
  VALUES (
    v_audit_id, v_op, 'REGISTRATIONS', NVL(:NEW.reg_id, :OLD.reg_id),
    NVL(:NEW.student_id, :OLD.student_id),
    :OLD.section_id, :NEW.section_id, :OLD.status, :NEW.status,
    SYSTIMESTAMP, pkg_prov_ctx.actor, pkg_prov_ctx.db_user,
    pkg_prov_ctx.client_host, pkg_prov_ctx.ip_address);

  
  
  IF (UPDATING OR DELETING) AND :OLD.status = 'active' THEN
    IF NOT (UPDATING AND :NEW.status = 'active' AND :OLD.section_id = :NEW.section_id) THEN
      sp_adjust_enrollment(:OLD.section_id, -1, :OLD.reg_id, v_audit_id, v_op);
    END IF;
  END IF;

  
  IF (INSERTING OR UPDATING) AND :NEW.status = 'active' THEN
    IF NOT (UPDATING AND :OLD.status = 'active' AND :OLD.section_id = :NEW.section_id) THEN
      sp_adjust_enrollment(:NEW.section_id, 1, :NEW.reg_id, v_audit_id, v_op);
    END IF;
  END IF;
END trg_registrations_prov;
/

-- Compare nullable fields explicitly: no-op updates must not pollute audit history.
CREATE OR REPLACE TRIGGER trg_faculty_assign_prov
AFTER INSERT OR DELETE OR UPDATE OF faculty_id, seat_capacity, section_name ON sections
FOR EACH ROW
DECLARE
  v_op    VARCHAR2(10);
  v_skip  BOOLEAN := FALSE;
BEGIN
  IF INSERTING THEN
    v_op := 'INSERT';
  ELSIF DELETING THEN
    v_op := 'DELETE';
  ELSE
    v_op := 'UPDATE';
    
    IF ((:OLD.faculty_id = :NEW.faculty_id) OR (:OLD.faculty_id IS NULL AND :NEW.faculty_id IS NULL))
       AND ((:OLD.seat_capacity = :NEW.seat_capacity) OR (:OLD.seat_capacity IS NULL AND :NEW.seat_capacity IS NULL))
       AND ((:OLD.section_name = :NEW.section_name) OR (:OLD.section_name IS NULL AND :NEW.section_name IS NULL)) THEN
      v_skip := TRUE;
    END IF;
  END IF;

  IF NOT v_skip THEN
    INSERT INTO faculty_assignment_audit (
      audit_id, operation_type, source_table, record_id, course_id, semester_id,
      old_faculty_id, new_faculty_id, old_section_name, new_section_name,
      old_seat_capacity, new_seat_capacity,
      operation_time, performed_by, db_user, client_host, ip_address)
    VALUES (
      seq_audit.NEXTVAL, v_op, 'SECTIONS', NVL(:NEW.section_id, :OLD.section_id),
      NVL(:NEW.course_id, :OLD.course_id), NVL(:NEW.semester_id, :OLD.semester_id),
      :OLD.faculty_id, :NEW.faculty_id, :OLD.section_name, :NEW.section_name,
      :OLD.seat_capacity, :NEW.seat_capacity,
      SYSTIMESTAMP, pkg_prov_ctx.actor, pkg_prov_ctx.db_user,
      pkg_prov_ctx.client_host, pkg_prov_ctx.ip_address);
  END IF;
END trg_faculty_assign_prov;
/

-- Compound trigger checks overlapping faculty assignments after the statement.
CREATE OR REPLACE TRIGGER trg_sections_faculty_clash
FOR UPDATE ON sections
COMPOUND TRIGGER
  TYPE t_num_tab IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
  g_sections t_num_tab;

  AFTER EACH ROW IS
  BEGIN
    IF :NEW.faculty_id IS NOT NULL
       AND (:OLD.faculty_id IS NULL OR :OLD.faculty_id <> :NEW.faculty_id) THEN
      g_sections(g_sections.COUNT + 1) := :NEW.section_id;
    END IF;
  END AFTER EACH ROW;

  AFTER STATEMENT IS
    v_cnt NUMBER;
  BEGIN
    FOR i IN 1 .. g_sections.COUNT LOOP
      SELECT COUNT(*) INTO v_cnt
        FROM sections s
        JOIN schedules a  ON a.section_id   = s.section_id
        JOIN timeslots ta ON ta.timeslot_id = a.timeslot_id
        JOIN sections s2  ON s2.faculty_id  = s.faculty_id
                         AND s2.semester_id = s.semester_id
                         AND s2.section_id <> s.section_id
        JOIN schedules b  ON b.section_id   = s2.section_id
        JOIN timeslots tb ON tb.timeslot_id = b.timeslot_id
       WHERE s.section_id = g_sections(i)
         AND ta.day_of_week = tb.day_of_week
         AND ta.start_time < tb.end_time
         AND ta.end_time   > tb.start_time;
      IF v_cnt > 0 THEN
        RAISE_APPLICATION_ERROR(-20011,
          'FACULTY_CLASH: this faculty already teaches another section at an overlapping time (section '
          || g_sections(i) || ')');
      END IF;
    END LOOP;
  END AFTER STATEMENT;
END trg_sections_faculty_clash;
/

-- Capture old/new schedule snapshots only when the tracked values change.
CREATE OR REPLACE TRIGGER trg_schedules_prov
AFTER INSERT OR UPDATE OR DELETE ON schedules
FOR EACH ROW
DECLARE
  v_op    VARCHAR2(10);
  v_skip  BOOLEAN := FALSE;
BEGIN
  IF INSERTING THEN
    v_op := 'INSERT';
  ELSIF DELETING THEN
    v_op := 'DELETE';
  ELSE
    v_op := 'UPDATE';
    IF ((:OLD.section_id = :NEW.section_id) OR (:OLD.section_id IS NULL AND :NEW.section_id IS NULL))
       AND ((:OLD.classroom_id = :NEW.classroom_id) OR (:OLD.classroom_id IS NULL AND :NEW.classroom_id IS NULL))
       AND ((:OLD.timeslot_id = :NEW.timeslot_id) OR (:OLD.timeslot_id IS NULL AND :NEW.timeslot_id IS NULL)) THEN
      v_skip := TRUE;
    END IF;
  END IF;

  IF NOT v_skip THEN
    INSERT INTO schedule_audit (
      audit_id, operation_type, source_table, record_id,
      old_section_id, new_section_id, old_classroom_id, new_classroom_id,
      old_timeslot_id, new_timeslot_id,
      old_room_desc, new_room_desc, old_slot_desc, new_slot_desc,
      operation_time, performed_by, db_user, client_host, ip_address)
    VALUES (
      seq_audit.NEXTVAL, v_op, 'SCHEDULES', NVL(:NEW.schedule_id, :OLD.schedule_id),
      :OLD.section_id, :NEW.section_id, :OLD.classroom_id, :NEW.classroom_id,
      :OLD.timeslot_id, :NEW.timeslot_id,
      fn_room_desc(:OLD.classroom_id), fn_room_desc(:NEW.classroom_id),
      fn_slot_desc(:OLD.timeslot_id),  fn_slot_desc(:NEW.timeslot_id),
      SYSTIMESTAMP, pkg_prov_ctx.actor, pkg_prov_ctx.db_user,
      pkg_prov_ctx.client_host, pkg_prov_ctx.ip_address);
  END IF;
END trg_schedules_prov;
/

CREATE OR REPLACE TRIGGER trg_schedules_faculty_clash
FOR INSERT OR UPDATE ON schedules
COMPOUND TRIGGER
  TYPE t_num_tab IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
  g_schedules t_num_tab;

  AFTER EACH ROW IS
  BEGIN
    g_schedules(g_schedules.COUNT + 1) := :NEW.schedule_id;
  END AFTER EACH ROW;

  AFTER STATEMENT IS
    v_cnt NUMBER;
  BEGIN
    FOR i IN 1 .. g_schedules.COUNT LOOP
      SELECT COUNT(*) INTO v_cnt
        FROM schedules a
        JOIN sections  sa ON sa.section_id  = a.section_id
        JOIN timeslots ta ON ta.timeslot_id = a.timeslot_id
        JOIN sections  sb ON sb.faculty_id  = sa.faculty_id
                         AND sb.semester_id = sa.semester_id
        JOIN schedules b  ON b.section_id   = sb.section_id
                         AND b.schedule_id <> a.schedule_id
        JOIN timeslots tb ON tb.timeslot_id = b.timeslot_id
       WHERE a.schedule_id = g_schedules(i)
         AND sa.faculty_id IS NOT NULL
         AND ta.day_of_week = tb.day_of_week
         AND ta.start_time < tb.end_time
         AND ta.end_time   > tb.start_time;
      IF v_cnt > 0 THEN
        RAISE_APPLICATION_ERROR(-20010,
          'FACULTY_CLASH: the faculty of this section already teaches at an overlapping time (schedule '
          || g_schedules(i) || ')');
      END IF;
    END LOOP;
  END AFTER STATEMENT;
END trg_schedules_faculty_clash;
/

-- The four audit tables are append-only; UPDATE and DELETE are rejected.
CREATE OR REPLACE TRIGGER trg_regaudit_immutable
BEFORE UPDATE OR DELETE ON registration_audit
BEGIN
  RAISE_APPLICATION_ERROR(-20099, 'registration_audit is append-only');
END;
/
CREATE OR REPLACE TRIGGER trg_facaudit_immutable
BEFORE UPDATE OR DELETE ON faculty_assignment_audit
BEGIN
  RAISE_APPLICATION_ERROR(-20099, 'faculty_assignment_audit is append-only');
END;
/
CREATE OR REPLACE TRIGGER trg_schaudit_immutable
BEFORE UPDATE OR DELETE ON schedule_audit
BEGIN
  RAISE_APPLICATION_ERROR(-20099, 'schedule_audit is append-only');
END;
/
CREATE OR REPLACE TRIGGER trg_enraudit_immutable
BEFORE UPDATE OR DELETE ON enrollment_audit
BEGIN
  RAISE_APPLICATION_ERROR(-20099, 'enrollment_audit is append-only');
END;
/

SET SQLBLANKLINES ON
SET DEFINE OFF

-- Database-backed operations used by the seed data, tests, and Flask GUI.

-- Registration validates eligibility and conflicts; triggers write provenance after DML.
CREATE OR REPLACE PROCEDURE sp_register_student(
  p_student_id IN  NUMBER,
  p_section_id IN  NUMBER,
  p_result     OUT VARCHAR2
) IS
  v_enrolled     NUMBER;
  v_capacity     NUMBER;
  v_course_id    NUMBER;
  v_semester_id  NUMBER;
  v_is_active    NUMBER;
  v_cnt          NUMBER;
  v_reg_id       NUMBER;
  v_status       VARCHAR2(10);
BEGIN
  SELECT COUNT(*) INTO v_cnt FROM students WHERE student_id = p_student_id;
  IF v_cnt = 0 THEN
    p_result := 'STUDENT_NOT_FOUND';
    RETURN;
  END IF;

  
  BEGIN
    SELECT s.enrolled_count, s.seat_capacity, s.course_id, s.semester_id, sem.is_active
      INTO v_enrolled, v_capacity, v_course_id, v_semester_id, v_is_active
      FROM sections s
      JOIN semesters sem ON sem.semester_id = s.semester_id
     WHERE s.section_id = p_section_id
       FOR UPDATE OF s.enrolled_count;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      p_result := 'SECTION_NOT_FOUND';
      RETURN;
  END;

  IF v_is_active <> 1 THEN
    p_result := 'SEMESTER_NOT_ACTIVE';
    RETURN;
  END IF;

  
  BEGIN
    SELECT reg_id, status INTO v_reg_id, v_status
      FROM registrations
     WHERE student_id = p_student_id AND section_id = p_section_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      v_reg_id := NULL;
      v_status := NULL;
  END;

  IF v_status = 'active' THEN
    p_result := 'ALREADY_REGISTERED';
    RETURN;
  END IF;

  
  SELECT COUNT(*) INTO v_cnt
    FROM registrations r
    JOIN sections s2 ON s2.section_id = r.section_id
   WHERE r.student_id = p_student_id
     AND r.status = 'active'
     AND s2.course_id = v_course_id
     AND s2.semester_id = v_semester_id
     AND s2.section_id <> p_section_id;
  IF v_cnt > 0 THEN
    p_result := 'COURSE_ALREADY_REGISTERED';
    RETURN;
  END IF;

  IF v_enrolled >= v_capacity THEN
    p_result := 'SECTION_FULL';
    RETURN;
  END IF;

  
  SELECT COUNT(*) INTO v_cnt
    FROM registrations r
    JOIN sections  s1 ON s1.section_id  = r.section_id AND s1.semester_id = v_semester_id
    JOIN schedules c1 ON c1.section_id  = s1.section_id
    JOIN timeslots t1 ON t1.timeslot_id = c1.timeslot_id
    JOIN schedules c2 ON c2.section_id  = p_section_id
    JOIN timeslots t2 ON t2.timeslot_id = c2.timeslot_id
   WHERE r.student_id = p_student_id
     AND r.status = 'active'
     AND r.section_id <> p_section_id
     AND t1.day_of_week = t2.day_of_week
     AND t2.start_time < t1.end_time
     AND t2.end_time   > t1.start_time;
  IF v_cnt > 0 THEN
    p_result := 'SCHEDULE_CONFLICT';
    RETURN;
  END IF;

  IF v_reg_id IS NOT NULL THEN
    
    UPDATE registrations
       SET status = 'active', reg_date = SYSTIMESTAMP
     WHERE reg_id = v_reg_id;
  ELSE
    INSERT INTO registrations (student_id, section_id, status)
    VALUES (p_student_id, p_section_id, 'active');
  END IF;
  p_result := 'SUCCESS';
EXCEPTION
  WHEN OTHERS THEN
    
    IF SQLCODE IN (-20001, -2290) THEN
      p_result := 'SECTION_FULL';
    ELSE
      RAISE;
    END IF;
END sp_register_student;
/

-- Dropping retains the registration row so later re-registration preserves its history.
CREATE OR REPLACE PROCEDURE sp_drop_registration(
  p_reg_id     IN  NUMBER,
  p_student_id IN  NUMBER,
  p_result     OUT VARCHAR2
) IS
BEGIN
  UPDATE registrations
     SET status = 'dropped'
   WHERE reg_id = p_reg_id
     AND status = 'active'
     AND (p_student_id IS NULL OR student_id = p_student_id);

  IF SQL%ROWCOUNT = 0 THEN
    p_result := 'CANNOT_DROP';
  ELSE
    p_result := 'SUCCESS';
  END IF;
END sp_drop_registration;
/

CREATE OR REPLACE PROCEDURE sp_assign_faculty(
  p_section_id IN  NUMBER,
  p_faculty_id IN  NUMBER,      
  p_result     OUT VARCHAR2
) IS
  e_clash  EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_clash, -20011);
  e_no_fk  EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_no_fk, -2291);
BEGIN
  UPDATE sections SET faculty_id = p_faculty_id WHERE section_id = p_section_id;
  IF SQL%ROWCOUNT = 0 THEN
    p_result := 'SECTION_NOT_FOUND';
  ELSE
    p_result := 'SUCCESS';
  END IF;
EXCEPTION
  WHEN e_clash THEN
    p_result := 'FACULTY_CLASH';
  WHEN e_no_fk THEN
    p_result := 'FACULTY_NOT_FOUND';
END sp_assign_faculty;
/

-- Scheduling procedures report domain errors through their OUT result value.
CREATE OR REPLACE PROCEDURE sp_add_schedule(
  p_section_id   IN  NUMBER,
  p_classroom_id IN  NUMBER,
  p_timeslot_id  IN  NUMBER,
  p_result       OUT VARCHAR2
) IS
  v_cnt NUMBER;
  e_clash  EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_clash, -20010);
  e_no_fk  EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_no_fk, -2291);
BEGIN
  SELECT COUNT(*) INTO v_cnt FROM schedules
   WHERE classroom_id = p_classroom_id AND timeslot_id = p_timeslot_id;
  IF v_cnt > 0 THEN
    p_result := 'ROOM_CLASH';
    RETURN;
  END IF;

  SELECT COUNT(*) INTO v_cnt FROM schedules
   WHERE section_id = p_section_id AND timeslot_id = p_timeslot_id;
  IF v_cnt > 0 THEN
    p_result := 'DUPLICATE_SCHEDULE';
    RETURN;
  END IF;

  INSERT INTO schedules (section_id, classroom_id, timeslot_id)
  VALUES (p_section_id, p_classroom_id, p_timeslot_id);
  p_result := 'SUCCESS';
EXCEPTION
  WHEN e_clash THEN
    p_result := 'FACULTY_CLASH';
  WHEN e_no_fk THEN
    p_result := 'INVALID_REFERENCE';
END sp_add_schedule;
/

CREATE OR REPLACE PROCEDURE sp_move_schedule(
  p_schedule_id      IN  NUMBER,
  p_new_classroom_id IN  NUMBER,
  p_new_timeslot_id  IN  NUMBER,
  p_result           OUT VARCHAR2
) IS
  e_clash  EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_clash, -20010);
  e_no_fk  EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_no_fk, -2291);
BEGIN
  UPDATE schedules
     SET classroom_id = NVL(p_new_classroom_id, classroom_id),
         timeslot_id  = NVL(p_new_timeslot_id,  timeslot_id)
   WHERE schedule_id = p_schedule_id;
  IF SQL%ROWCOUNT = 0 THEN
    p_result := 'SCHEDULE_NOT_FOUND';
  ELSE
    p_result := 'SUCCESS';
  END IF;
EXCEPTION
  WHEN DUP_VAL_ON_INDEX THEN
    p_result := 'ROOM_OR_SLOT_CLASH';
  WHEN e_clash THEN
    p_result := 'FACULTY_CLASH';
  WHEN e_no_fk THEN
    p_result := 'INVALID_REFERENCE';
END sp_move_schedule;
/

CREATE OR REPLACE PROCEDURE sp_delete_schedule(
  p_schedule_id IN  NUMBER,
  p_result      OUT VARCHAR2
) IS
BEGIN
  DELETE FROM schedules WHERE schedule_id = p_schedule_id;
  IF SQL%ROWCOUNT = 0 THEN
    p_result := 'SCHEDULE_NOT_FOUND';
  ELSE
    p_result := 'SUCCESS';
  END IF;
END sp_delete_schedule;
/

CREATE OR REPLACE PROCEDURE sp_set_active_semester(
  p_semester_id IN  NUMBER,
  p_result      OUT VARCHAR2
) IS
  v_cnt NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_cnt FROM semesters WHERE semester_id = p_semester_id;
  IF v_cnt = 0 THEN
    p_result := 'SEMESTER_NOT_FOUND';
    RETURN;
  END IF;
  UPDATE semesters SET is_active = 0 WHERE is_active = 1;
  UPDATE semesters SET is_active = 1 WHERE semester_id = p_semester_id;
  p_result := 'SUCCESS';
END sp_set_active_semester;
/

SET SQLBLANKLINES ON
SET DEFINE OFF

-- Reproducible demonstration dataset; run after schema, helpers, and triggers exist.

BEGIN
  pkg_prov_ctx.set_actor('SEED_SCRIPT');
END;
/

INSERT INTO departments (dept_name, dept_code) VALUES ('Computer Science and Engineering', 'CSE');
INSERT INTO departments (dept_name, dept_code) VALUES ('Electronics and Communication Engineering', 'ECE');
INSERT INTO departments (dept_name, dept_code) VALUES ('Business Administration', 'BBA');
INSERT INTO departments (dept_name, dept_code) VALUES ('English', 'ENG');
INSERT INTO departments (dept_name, dept_code) VALUES ('Mathematics and Physics', 'MAP');

INSERT INTO semesters (semester_name, semester_year, is_active) VALUES ('Spring', 2025, 0);
INSERT INTO semesters (semester_name, semester_year, is_active) VALUES ('Summer', 2025, 1);
INSERT INTO semesters (semester_name, semester_year, is_active) VALUES ('Fall',   2025, 0);

INSERT INTO classrooms (room_number, building, capacity) VALUES ('101',   'Building A',   40);
INSERT INTO classrooms (room_number, building, capacity) VALUES ('102',   'Building A',   40);
INSERT INTO classrooms (room_number, building, capacity) VALUES ('201',   'Building B',   60);
INSERT INTO classrooms (room_number, building, capacity) VALUES ('202',   'Building B',   35);
INSERT INTO classrooms (room_number, building, capacity) VALUES ('Lab-1', 'Lab Building', 30);
INSERT INTO classrooms (room_number, building, capacity) VALUES ('Lab-2', 'Lab Building', 30);
INSERT INTO classrooms (room_number, building, capacity) VALUES ('301',   'Building C',   50);

INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Sunday', '08:00', '09:30');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Sunday', '09:45', '11:15');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Sunday', '11:30', '13:00');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Monday', '08:00', '09:30');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Monday', '09:45', '11:15');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Monday', '11:30', '13:00');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Tuesday', '08:00', '09:30');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Tuesday', '09:45', '11:15');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Tuesday', '11:30', '13:00');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Wednesday', '08:00', '09:30');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Wednesday', '09:45', '11:15');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Wednesday', '11:30', '13:00');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Thursday', '08:00', '09:30');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Thursday', '09:45', '11:15');
INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Thursday', '11:30', '13:00');

INSERT INTO users (username, password_hash, user_role) VALUES ('admin',          '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'admin');
INSERT INTO users (username, password_hash, user_role) VALUES ('dr.rahman',      '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'faculty');
INSERT INTO users (username, password_hash, user_role) VALUES ('prof.ahmed',     '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'faculty');
INSERT INTO users (username, password_hash, user_role) VALUES ('dr.khan',        '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'faculty');
INSERT INTO users (username, password_hash, user_role) VALUES ('antu.chowdhury', '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'faculty');
INSERT INTO users (username, password_hash, user_role) VALUES ('2020-1-60-001',  '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'student');
INSERT INTO users (username, password_hash, user_role) VALUES ('2020-1-60-002',  '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'student');
INSERT INTO users (username, password_hash, user_role) VALUES ('2020-1-60-003',  '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'student');
INSERT INTO users (username, password_hash, user_role) VALUES ('2023-1-60-071',  '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'student');
INSERT INTO users (username, password_hash, user_role) VALUES ('2023-1-60-207',  '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'student');
INSERT INTO users (username, password_hash, user_role) VALUES ('2024-1-60-260',  '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'student');

INSERT INTO faculties (user_id, faculty_name, email, phone, dept_id, designation)
VALUES ((SELECT user_id FROM users WHERE username = 'dr.rahman'), 'Dr. Mizanur Rahman', 'mrahman@ewu.edu.bd', '01711000001',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Associate Professor');
INSERT INTO faculties (user_id, faculty_name, email, phone, dept_id, designation)
VALUES ((SELECT user_id FROM users WHERE username = 'prof.ahmed'), 'Prof. Kamal Ahmed', 'kahmed@ewu.edu.bd', '01711000002',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Professor');
INSERT INTO faculties (user_id, faculty_name, email, phone, dept_id, designation)
VALUES ((SELECT user_id FROM users WHERE username = 'dr.khan'), 'Dr. Sabrina Khan', 'skhan@ewu.edu.bd', '01711000003',
        (SELECT dept_id FROM departments WHERE dept_code = 'BBA'), 'Assistant Professor');
INSERT INTO faculties (user_id, faculty_name, email, phone, dept_id, designation)
VALUES ((SELECT user_id FROM users WHERE username = 'antu.chowdhury'), 'Antu Chowdhury', 'antu@ewu.edu.bd', '01711000004',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Lecturer');

INSERT INTO students (user_id, student_name, student_id_no, email, phone, dept_id, batch)
VALUES ((SELECT user_id FROM users WHERE username = '2020-1-60-001'), 'Rahim Uddin', '2020-1-60-001', 'rahim@student.ewu.edu.bd', '01811000001',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Fall 2020');
INSERT INTO students (user_id, student_name, student_id_no, email, phone, dept_id, batch)
VALUES ((SELECT user_id FROM users WHERE username = '2020-1-60-002'), 'Nadia Akter', '2020-1-60-002', 'nadia@student.ewu.edu.bd', '01811000002',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Fall 2020');
INSERT INTO students (user_id, student_name, student_id_no, email, phone, dept_id, batch)
VALUES ((SELECT user_id FROM users WHERE username = '2020-1-60-003'), 'Tanvir Hossain', '2020-1-60-003', 'tanvir@student.ewu.edu.bd', '01811000003',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Fall 2020');
INSERT INTO students (user_id, student_name, student_id_no, email, phone, dept_id, batch)
VALUES ((SELECT user_id FROM users WHERE username = '2023-1-60-071'), 'Shawna Akter', '2023-1-60-071', 'shawna@student.ewu.edu.bd', '01811000004',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Spring 2023');
INSERT INTO students (user_id, student_name, student_id_no, email, phone, dept_id, batch)
VALUES ((SELECT user_id FROM users WHERE username = '2023-1-60-207'), 'Mahfuj', '2023-1-60-207', 'mahfuj@student.ewu.edu.bd', '01811000005',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Spring 2023');
INSERT INTO students (user_id, student_name, student_id_no, email, phone, dept_id, batch)
VALUES ((SELECT user_id FROM users WHERE username = '2024-1-60-260'), 'Israt Jahan Sumaiya', '2024-1-60-260', 'israt@student.ewu.edu.bd', '01811000006',
        (SELECT dept_id FROM departments WHERE dept_code = 'CSE'), 'Spring 2024');

INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('CSE302', 'Database Systems',               3.0, (SELECT dept_id FROM departments WHERE dept_code = 'CSE'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('CSE301', 'Data Structures and Algorithms', 3.0, (SELECT dept_id FROM departments WHERE dept_code = 'CSE'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('CSE401', 'Software Engineering',           3.0, (SELECT dept_id FROM departments WHERE dept_code = 'CSE'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('CSE201', 'Object Oriented Programming',    3.0, (SELECT dept_id FROM departments WHERE dept_code = 'CSE'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('CSE101', 'Introduction to Programming',    3.0, (SELECT dept_id FROM departments WHERE dept_code = 'CSE'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('CSE464', 'Advanced Database Systems',      3.0, (SELECT dept_id FROM departments WHERE dept_code = 'CSE'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('BBA201', 'Principles of Management',       3.0, (SELECT dept_id FROM departments WHERE dept_code = 'BBA'));
INSERT INTO courses (course_code, course_name, credit_hours, dept_id) VALUES ('ENG101', 'English Communication',          3.0, (SELECT dept_id FROM departments WHERE dept_code = 'ENG'));

DECLARE
  v_res VARCHAR2(40);

  PROCEDURE add_section(p_course VARCHAR2, p_sec VARCHAR2, p_fac_email VARCHAR2, p_cap NUMBER) IS
  BEGIN
    INSERT INTO sections (section_name, course_id, semester_id, faculty_id, seat_capacity)
    VALUES (p_sec,
            (SELECT course_id   FROM courses   WHERE course_code = p_course),
            (SELECT semester_id FROM semesters WHERE is_active = 1),
            fn_faculty_id(p_fac_email), p_cap);
  END add_section;

  PROCEDURE add_sched(p_course VARCHAR2, p_sec VARCHAR2, p_room VARCHAR2, p_day VARCHAR2, p_start VARCHAR2) IS
  BEGIN
    sp_add_schedule(fn_section_id(p_course, p_sec), fn_room_id(p_room), fn_slot_id(p_day, p_start), v_res);
    IF v_res <> 'SUCCESS' THEN
      RAISE_APPLICATION_ERROR(-20900, 'seed schedule failed: ' || p_course || '-' || p_sec || ' -> ' || v_res);
    END IF;
  END add_sched;

  PROCEDURE add_reg(p_stu VARCHAR2, p_course VARCHAR2, p_sec VARCHAR2) IS
  BEGIN
    sp_register_student(fn_student_id(p_stu), fn_section_id(p_course, p_sec), v_res);
    IF v_res <> 'SUCCESS' THEN
      RAISE_APPLICATION_ERROR(-20901, 'seed registration failed: ' || p_stu || ' ' || p_course || '-' || p_sec || ' -> ' || v_res);
    END IF;
  END add_reg;
BEGIN
  
  add_section('CSE302', 'A', 'mrahman@ewu.edu.bd', 35);
  add_section('CSE302', 'B', 'kahmed@ewu.edu.bd',  35);
  add_section('CSE301', 'A', 'kahmed@ewu.edu.bd',  40);
  add_section('CSE401', 'A', 'mrahman@ewu.edu.bd', 30);
  add_section('CSE201', 'A', 'skhan@ewu.edu.bd',   40);
  add_section('CSE101', 'A', 'kahmed@ewu.edu.bd',  45);

  
  add_sched('CSE302', 'A', '101',   'Sunday',    '08:00');
  add_sched('CSE302', 'A', '101',   'Tuesday',   '08:00');
  add_sched('CSE302', 'B', '102',   'Monday',    '08:00');
  add_sched('CSE302', 'B', '102',   'Wednesday', '08:00');
  add_sched('CSE301', 'A', '201',   'Sunday',    '09:45');
  add_sched('CSE301', 'A', '201',   'Tuesday',   '09:45');
  add_sched('CSE401', 'A', '202',   'Monday',    '09:45');
  add_sched('CSE201', 'A', 'Lab-1', 'Wednesday', '09:45');
  add_sched('CSE101', 'A', 'Lab-2', 'Monday',    '11:30');

  
  add_reg('2020-1-60-001', 'CSE302', 'A');
  add_reg('2020-1-60-001', 'CSE301', 'A');
  add_reg('2020-1-60-001', 'CSE401', 'A');
  add_reg('2020-1-60-002', 'CSE302', 'A');
  add_reg('2020-1-60-002', 'CSE201', 'A');
  add_reg('2020-1-60-003', 'CSE302', 'B');
  add_reg('2020-1-60-003', 'CSE301', 'A');
END;
/

-- Commit the successful sample population before the demonstration scenarios.
COMMIT;

BEGIN
  pkg_prov_ctx.clear_actor;
END;
/

SET SQLBLANKLINES ON
SET DEFINE OFF

-- Demonstrate register/drop, faculty reassignment, and schedule-history events.
SET SERVEROUTPUT ON

DECLARE
  v_res VARCHAR2(40);
BEGIN
  pkg_prov_ctx.set_actor('admin');

  INSERT INTO sections (section_name, course_id, semester_id, faculty_id, seat_capacity)
  VALUES ('A',
          (SELECT course_id   FROM courses   WHERE course_code = 'CSE464'),
          (SELECT semester_id FROM semesters WHERE is_active = 1),
          fn_faculty_id('antu@ewu.edu.bd'), 30);

  sp_add_schedule(fn_section_id('CSE464','A'), fn_room_id('301'), fn_slot_id('Sunday','11:30'),  v_res);
  DBMS_OUTPUT.PUT_LINE('1a add schedule CSE464-A Sun 11:30 room 301 : ' || v_res);
  sp_add_schedule(fn_section_id('CSE464','A'), fn_room_id('301'), fn_slot_id('Tuesday','11:30'), v_res);
  DBMS_OUTPUT.PUT_LINE('1b add schedule CSE464-A Tue 11:30 room 301 : ' || v_res);
  COMMIT;
END;
/

DECLARE
  v_res VARCHAR2(40);

  PROCEDURE reg(p_stu VARCHAR2, p_course VARCHAR2, p_sec VARCHAR2) IS
  BEGIN
    pkg_prov_ctx.set_actor('student:' || p_stu);
    sp_register_student(fn_student_id(p_stu), fn_section_id(p_course, p_sec), v_res);
    DBMS_OUTPUT.PUT_LINE('2  ' || p_stu || ' registers ' || p_course || '-' || p_sec || ' : ' || v_res);
    COMMIT;
  END reg;
BEGIN
  reg('2023-1-60-207', 'CSE464', 'A');   
  reg('2023-1-60-207', 'CSE302', 'A');
  reg('2023-1-60-071', 'CSE101', 'A');   
  reg('2023-1-60-071', 'CSE301', 'A');
  reg('2023-1-60-071', 'CSE302', 'A');
  reg('2023-1-60-071', 'CSE401', 'A');
  reg('2024-1-60-260', 'CSE302', 'B');   
  reg('2024-1-60-260', 'CSE464', 'A');
END;
/

DECLARE
  v_res    VARCHAR2(40);
  v_reg_id NUMBER;
BEGIN
  pkg_prov_ctx.set_actor('student:2020-1-60-001');
  v_reg_id := fn_reg_id('2020-1-60-001', 'CSE401', 'A');

  sp_drop_registration(v_reg_id, fn_student_id('2020-1-60-001'), v_res);
  DBMS_OUTPUT.PUT_LINE('3a drop CSE401-A         : ' || v_res);
  COMMIT;

  sp_register_student(fn_student_id('2020-1-60-001'), fn_section_id('CSE401','A'), v_res);
  DBMS_OUTPUT.PUT_LINE('3b re-register CSE401-A  : ' || v_res);
  COMMIT;

  sp_drop_registration(v_reg_id, fn_student_id('2020-1-60-001'), v_res);
  DBMS_OUTPUT.PUT_LINE('3c drop CSE401-A again   : ' || v_res);
  COMMIT;
END;
/

DECLARE
  v_res VARCHAR2(40);
  v_sec_id NUMBER;
BEGIN
  pkg_prov_ctx.set_actor('admin');

  
  sp_assign_faculty(fn_section_id('CSE302','B'), fn_faculty_id('mrahman@ewu.edu.bd'), v_res);
  DBMS_OUTPUT.PUT_LINE('4a CSE302-B -> Dr. Rahman     : ' || v_res);
  sp_assign_faculty(fn_section_id('CSE302','B'), fn_faculty_id('antu@ewu.edu.bd'), v_res);
  DBMS_OUTPUT.PUT_LINE('4b CSE302-B -> Antu Chowdhury : ' || v_res);

  
  v_sec_id := fn_section_id('CSE302','A');
  UPDATE sections SET seat_capacity = 40 WHERE section_id = v_sec_id;
  DBMS_OUTPUT.PUT_LINE('4c CSE302-A capacity 35 -> 40');
  COMMIT;
END;
/

DECLARE
  v_res    VARCHAR2(40);
  v_sch_id NUMBER;
BEGIN
  pkg_prov_ctx.set_actor('admin');

  
  SELECT schedule_id INTO v_sch_id FROM schedules
   WHERE section_id = fn_section_id('CSE302','A') AND timeslot_id = fn_slot_id('Sunday','08:00');
  sp_move_schedule(v_sch_id, fn_room_id('201'), NULL, v_res);
  DBMS_OUTPUT.PUT_LINE('5a CSE302-A Sun 08:00 room 101 -> 201 : ' || v_res);

  
  SELECT schedule_id INTO v_sch_id FROM schedules
   WHERE section_id = fn_section_id('CSE301','A') AND timeslot_id = fn_slot_id('Tuesday','09:45');
  sp_move_schedule(v_sch_id, NULL, fn_slot_id('Thursday','09:45'), v_res);
  DBMS_OUTPUT.PUT_LINE('5b CSE301-A Tue 09:45 -> Thu 09:45    : ' || v_res);

  
  SELECT schedule_id INTO v_sch_id FROM schedules
   WHERE section_id = fn_section_id('CSE101','A') AND timeslot_id = fn_slot_id('Monday','11:30');
  sp_delete_schedule(v_sch_id, v_res);
  DBMS_OUTPUT.PUT_LINE('5c CSE101-A Mon 11:30 deleted         : ' || v_res);
  sp_add_schedule(fn_section_id('CSE101','A'), fn_room_id('Lab-2'), fn_slot_id('Wednesday','11:30'), v_res);
  DBMS_OUTPUT.PUT_LINE('5d CSE101-A Wed 11:30 Lab-2 added     : ' || v_res);
  COMMIT;
END;
/

BEGIN
  pkg_prov_ctx.clear_actor;
END;
/

-- Audit counts provide an initial verification point for report screenshots.
PROMPT Audit rows created so far
SELECT 'registration_audit' AS audit_table, COUNT(*) AS row_count FROM registration_audit
UNION ALL SELECT 'faculty_assignment_audit', COUNT(*) FROM faculty_assignment_audit
UNION ALL SELECT 'schedule_audit', COUNT(*) FROM schedule_audit
UNION ALL SELECT 'enrollment_audit', COUNT(*) FROM enrollment_audit;
