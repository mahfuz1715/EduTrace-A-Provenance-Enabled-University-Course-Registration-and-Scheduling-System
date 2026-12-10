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
