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
