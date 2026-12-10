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
