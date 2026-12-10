SET SQLBLANKLINES ON
SET DEFINE OFF

-- 38 repeatable checks of integrity, procedures, and audit provenance.
SET SERVEROUTPUT ON SIZE UNLIMITED

DECLARE
  v_pass  PLS_INTEGER := 0;
  v_fail  PLS_INTEGER := 0;
  v_res   VARCHAR2(40);
  v_code  NUMBER;
  v_a     NUMBER;
  v_b     NUMBER;
  v_c     NUMBER;
  v_cnt   NUMBER;
  s1 NUMBER; s2 NUMBER; s3 NUMBER; s4 NUMBER; s5 NUMBER;
  r1 NUMBER;

  PROCEDURE report(p_name VARCHAR2, p_ok BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      v_pass := v_pass + 1;
      DBMS_OUTPUT.PUT_LINE('PASS  ' || p_name);
    ELSE
      v_fail := v_fail + 1;
      DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name);
    END IF;
  END report;

  
  FUNCTION err_of(p_sql VARCHAR2) RETURN NUMBER IS
  BEGIN
    EXECUTE IMMEDIATE p_sql;
    RETURN 0;
  EXCEPTION
    WHEN OTHERS THEN
      RETURN SQLCODE;
  END err_of;

  FUNCTION reg(p_stu VARCHAR2, p_sec NUMBER) RETURN VARCHAR2 IS
    r VARCHAR2(40);
  BEGIN
    sp_register_student(fn_student_id(p_stu), p_sec, r);
    RETURN r;
  END reg;

  FUNCTION mk_sec(p_course VARCHAR2, p_name VARCHAR2, p_cap NUMBER) RETURN NUMBER IS
  BEGIN
    INSERT INTO sections (section_name, course_id, semester_id, seat_capacity)
    VALUES (p_name,
            (SELECT course_id   FROM courses   WHERE course_code = p_course),
            (SELECT semester_id FROM semesters WHERE is_active = 1),
            p_cap);
    RETURN fn_section_id(p_course, p_name);
  END mk_sec;
BEGIN
  pkg_prov_ctx.set_actor('TEST_RUNNER');

  
  INSERT INTO classrooms (room_number, building, capacity) VALUES ('T-1', 'Test Bldg', 10);
  INSERT INTO classrooms (room_number, building, capacity) VALUES ('T-2', 'Test Bldg', 10);
  INSERT INTO classrooms (room_number, building, capacity) VALUES ('T-3', 'Test Bldg', 10);
  INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Saturday', '08:00', '09:30');
  INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES ('Saturday', '09:00', '10:30');  

  s1 := mk_sec('CSE101', 'T1', 2);   
  s2 := mk_sec('CSE101', 'T2', 5);
  s3 := mk_sec('CSE201', 'T3', 5);
  s4 := mk_sec('CSE101', 'T4', 5);
  s5 := mk_sec('ENG101', 'T5', 5);

  
  report('T01 register student 1 -> SUCCESS',            reg('2020-1-60-001', s1) = 'SUCCESS');
  report('T02 same registration again -> ALREADY_REGISTERED', reg('2020-1-60-001', s1) = 'ALREADY_REGISTERED');
  report('T03 register student 2 -> SUCCESS',            reg('2020-1-60-002', s1) = 'SUCCESS');
  report('T04 third student, section full -> SECTION_FULL', reg('2020-1-60-003', s1) = 'SECTION_FULL');

  SELECT enrolled_count INTO v_a FROM sections WHERE section_id = s1;
  report('T05 enrolled_count maintained by trigger (=2)', v_a = 2);

  v_code := err_of('INSERT INTO registrations (student_id, section_id) VALUES (' || fn_student_id('2020-1-60-003') || ', ' || s1 || ')');
  report('T06 direct INSERT into full section blocked by trigger (-20001)', v_code = -20001);

  v_code := err_of('UPDATE sections SET seat_capacity = 1 WHERE section_id = ' || s1);
  report('T07 capacity below enrolled_count blocked by CHECK (-2290)', v_code = -2290);

  v_code := err_of('DELETE FROM sections WHERE section_id = ' || s1);
  report('T08 deleting a section that has registrations blocked by FK (-2292)', v_code = -2292);

  SELECT reg_id INTO r1 FROM registrations
   WHERE student_id = fn_student_id('2020-1-60-001') AND section_id = s1;
  sp_drop_registration(r1, fn_student_id('2020-1-60-001'), v_res);
  SELECT enrolled_count INTO v_a FROM sections WHERE section_id = s1;
  report('T09 drop frees a seat (SUCCESS, enrolled_count=1)', v_res = 'SUCCESS' AND v_a = 1);

  sp_drop_registration(r1, fn_student_id('2020-1-60-001'), v_res);
  report('T10 dropping twice -> CANNOT_DROP', v_res = 'CANNOT_DROP');

  report('T11 re-register after drop -> SUCCESS', reg('2020-1-60-001', s1) = 'SUCCESS');
  SELECT COUNT(*) INTO v_cnt FROM registrations
   WHERE student_id = fn_student_id('2020-1-60-001') AND section_id = s1;
  report('T12 re-register re-uses the same registration row', v_cnt = 1);

  
  report('T13 same course other section -> COURSE_ALREADY_REGISTERED', reg('2020-1-60-001', s4) = 'COURSE_ALREADY_REGISTERED');

  
  sp_add_schedule(s2, fn_room_id('T-1'), fn_slot_id('Saturday', '08:00'), v_res);
  report('T14 add schedule -> SUCCESS', v_res = 'SUCCESS');
  sp_add_schedule(s3, fn_room_id('T-2'), fn_slot_id('Saturday', '09:00'), v_res);
  report('T15 add overlapping slot, other room -> SUCCESS', v_res = 'SUCCESS');
  sp_add_schedule(s4, fn_room_id('T-1'), fn_slot_id('Saturday', '08:00'), v_res);
  report('T16 same room + same slot -> ROOM_CLASH', v_res = 'ROOM_CLASH');
  sp_add_schedule(s2, fn_room_id('T-3'), fn_slot_id('Saturday', '08:00'), v_res);
  report('T17 same section, same slot again -> DUPLICATE_SCHEDULE', v_res = 'DUPLICATE_SCHEDULE');

  v_code := err_of('INSERT INTO schedules (section_id, classroom_id, timeslot_id) VALUES ('
                   || s4 || ', ' || fn_room_id('T-1') || ', ' || fn_slot_id('Saturday', '08:00') || ')');
  report('T18 room clash blocked by UNIQUE constraint (-1)', v_code = -1);

  
  report('T19 student registers T2 -> SUCCESS', reg('2023-1-60-207', s2) = 'SUCCESS');
  report('T20 overlapping T3 -> SCHEDULE_CONFLICT', reg('2023-1-60-207', s3) = 'SCHEDULE_CONFLICT');

  
  sp_assign_faculty(s2, fn_faculty_id('skhan@ewu.edu.bd'), v_res);
  report('T21 assign faculty to T2 -> SUCCESS', v_res = 'SUCCESS');
  sp_assign_faculty(s3, fn_faculty_id('skhan@ewu.edu.bd'), v_res);
  report('T22 same faculty on overlapping T3 -> FACULTY_CLASH', v_res = 'FACULTY_CLASH');
  sp_assign_faculty(s4, fn_faculty_id('skhan@ewu.edu.bd'), v_res);
  report('T23 assign faculty to schedule-less T4 -> SUCCESS', v_res = 'SUCCESS');
  sp_add_schedule(s4, fn_room_id('T-3'), fn_slot_id('Saturday', '08:00'), v_res);
  report('T24 add schedule that makes faculty clash -> FACULTY_CLASH', v_res = 'FACULTY_CLASH');

  
  SELECT COUNT(*) INTO v_a FROM registration_audit;
  SELECT COUNT(*) INTO v_b FROM enrollment_audit;
  report('T25 register in new section -> SUCCESS', reg('2020-1-60-002', s5) = 'SUCCESS');
  SELECT COUNT(*) INTO v_cnt FROM registration_audit;
  report('T26 registration produced exactly 1 registration_audit row', v_cnt = v_a + 1);
  SELECT COUNT(*) INTO v_cnt FROM enrollment_audit;
  report('T27 ... and exactly 1 enrollment_audit row (cascade logged)', v_cnt = v_b + 1);

  SELECT COUNT(*) INTO v_cnt FROM registration_audit
   WHERE performed_by = 'TEST_RUNNER' AND db_user IS NOT NULL AND operation_time IS NOT NULL;
  report('T28 audit rows carry actor, db user and time', v_cnt > 0);

  SELECT COUNT(*) INTO v_cnt FROM faculty_assignment_audit
   WHERE record_id = s2 AND operation_type = 'UPDATE' AND old_faculty_id IS NULL
     AND new_faculty_id = fn_faculty_id('skhan@ewu.edu.bd');
  report('T29 faculty assignment logged with old (NULL) and new value', v_cnt = 1);

  SELECT COUNT(*) INTO v_cnt FROM schedule_audit
   WHERE record_id IN (SELECT schedule_id FROM schedules WHERE section_id = s2)
     AND operation_type = 'INSERT' AND new_room_desc = 'Test Bldg / T-1';
  report('T30 schedule insert logged with readable room snapshot', v_cnt = 1);

  SELECT COUNT(*) INTO v_cnt FROM vw_enrollment_consistency WHERE check_result <> 'OK';
  report('T31 stored count = active registrations = audited deltas (all sections)', v_cnt = 0);

  v_code := err_of('UPDATE registration_audit SET performed_by = ''hacker''');
  report('T32 audit table is append-only: UPDATE blocked (-20099)', v_code = -20099);
  v_code := err_of('DELETE FROM schedule_audit');
  report('T33 audit table is append-only: DELETE blocked (-20099)', v_code = -20099);

  
  v_code := err_of('UPDATE registrations SET status = ''bogus'' WHERE reg_id = ' || r1);
  report('T34 invalid registration status blocked (-2290)', v_code = -2290);
  v_code := err_of('INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES (''Funday'', ''08:00'', ''09:00'')');
  report('T35 invalid weekday blocked (-2290)', v_code = -2290);
  v_code := err_of('INSERT INTO timeslots (day_of_week, start_time, end_time) VALUES (''Friday'', ''10:00'', ''09:00'')');
  report('T36 end time before start time blocked (-2290)', v_code = -2290);
  v_code := err_of('INSERT INTO classrooms (room_number, building, capacity) VALUES (''X-9'', ''Bldg'', 0)');
  report('T37 classroom capacity 0 blocked (-2290)', v_code = -2290);
  v_code := err_of('UPDATE semesters SET is_active = 1 WHERE semester_name = ''Fall''');
  report('T38 two active semesters blocked by unique index (-1)', v_code = -1);

  
  DBMS_OUTPUT.PUT_LINE('------------------------------------------');
  DBMS_OUTPUT.PUT_LINE('PASS: ' || v_pass || '   FAIL: ' || v_fail);

  -- Undo test data and audit events; preserve the committed demonstration dataset.
  ROLLBACK;   
  pkg_prov_ctx.clear_actor;
END;
/

PROMPT After ROLLBACK: no test data must remain (expect 0)
SELECT COUNT(*) AS leftover_test_rows FROM sections WHERE section_name LIKE 'T_'
   AND section_name IN ('T1','T2','T3','T4','T5');
