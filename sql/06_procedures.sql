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
