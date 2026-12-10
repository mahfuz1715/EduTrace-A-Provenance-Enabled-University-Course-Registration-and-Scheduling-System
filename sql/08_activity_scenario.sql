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
