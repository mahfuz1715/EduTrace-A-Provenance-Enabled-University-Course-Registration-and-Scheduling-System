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
