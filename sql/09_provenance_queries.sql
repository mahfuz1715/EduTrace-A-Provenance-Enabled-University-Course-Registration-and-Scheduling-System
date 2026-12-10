SET SQLBLANKLINES ON
SET DEFINE OFF

-- Five question groups demonstrate Why, Where, and How lineage and reverse tracing.
SET LINESIZE 250
SET PAGESIZE 100
SET WRAP OFF
ALTER SESSION SET NLS_TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS.FF3';

COLUMN performed_by       FORMAT A24
COLUMN course_section     FORMAT A14
COLUMN old_status         FORMAT A10
COLUMN new_status         FORMAT A10
COLUMN lifecycle          FORMAT A60
COLUMN old_faculty        FORMAT A22
COLUMN new_faculty        FORMAT A22
COLUMN old_room_desc      FORMAT A22
COLUMN new_room_desc      FORMAT A22
COLUMN old_slot_desc      FORMAT A22
COLUMN new_slot_desc      FORMAT A22
COLUMN old_value          FORMAT A45
COLUMN new_value          FORMAT A45

PROMPT
-- HOW: reconstruct a student registration lifecycle from ordered audit records.
PROMPT === Q1a (HOW) full registration timeline of student 2020-1-60-001 ===

SELECT ra.audit_id,
       ra.operation_time,
       ra.operation_type,
       co.course_code || '-' || sec.section_name AS course_section,
       NVL(ra.old_status, '-')                   AS old_status,
       NVL(ra.new_status, '-')                   AS new_status,
       ra.performed_by
FROM   registration_audit ra
JOIN   students st        ON st.student_id  = ra.student_id
LEFT JOIN sections sec    ON sec.section_id = NVL(ra.new_section_id, ra.old_section_id)
LEFT JOIN courses  co     ON co.course_id   = sec.course_id
WHERE  st.student_id_no = '2020-1-60-001'
ORDER  BY ra.audit_id;

PROMPT
PROMPT === Q1b (HOW) status lifecycle of each registration of that student ===

SELECT ra.record_id AS reg_id,
       co.course_code || '-' || sec.section_name AS course_section,
       LISTAGG(NVL(ra.new_status, 'DELETED'), ' -> ')
         WITHIN GROUP (ORDER BY ra.audit_id) AS lifecycle
FROM   registration_audit ra
JOIN   students st     ON st.student_id  = ra.student_id
JOIN   sections sec    ON sec.section_id = NVL(ra.new_section_id, ra.old_section_id)
JOIN   courses  co     ON co.course_id   = sec.course_id
WHERE  st.student_id_no = '2020-1-60-001'
GROUP  BY ra.record_id, co.course_code, sec.section_name
ORDER  BY ra.record_id;

PROMPT
-- Reverse tracing locates the latest audit event explaining the current status.
PROMPT === Q1c (WHY - reverse query) why is CSE401-A shown as dropped for 2020-1-60-001? ===

SELECT r.status AS current_status,
       ra.operation_type, ra.old_status, ra.new_status,
       ra.operation_time AS changed_at,
       ra.performed_by   AS changed_by
FROM   registrations r
JOIN   registration_audit ra ON ra.record_id = r.reg_id
WHERE  r.reg_id = fn_reg_id('2020-1-60-001', 'CSE401', 'A')
  AND  ra.audit_id = (SELECT MAX(x.audit_id) FROM registration_audit x WHERE x.record_id = r.reg_id);

PROMPT
PROMPT === Q1d (lab style) current state of every registration + its most recent operation ===
SELECT v.reg_id, st.student_id_no, co.course_code || '-' || sec.section_name AS course_section,
       v.status, v.last_operation, v.last_operation_time, v.last_performed_by AS performed_by
FROM   vw_registration_latest v
JOIN   students st ON st.student_id  = v.student_id
JOIN   sections sec ON sec.section_id = v.section_id
JOIN   courses  co  ON co.course_id   = sec.course_id
ORDER  BY v.reg_id;

PROMPT
-- WHERE: identify responsible actors and the tables they changed.
PROMPT === Q2a (WHERE) how many changes did each user make, per table and operation ===
SELECT performed_by, source_table, operation_type, COUNT(*) AS changes
FROM   vw_provenance_log
GROUP  BY performed_by, source_table, operation_type
ORDER  BY performed_by, source_table, operation_type;

PROMPT
PROMPT === Q2b (WHERE) everything the actor 'admin' changed, in time order ===
SELECT audit_id, operation_time, source_table, record_id, operation_type, old_value, new_value
FROM   vw_provenance_log
WHERE  performed_by = 'admin'
ORDER  BY audit_id;

PROMPT
PROMPT === Q2c (WHERE) all changes in a date range (edit the dates) ===
SELECT audit_id, operation_time, performed_by, source_table, operation_type
FROM   vw_provenance_log
WHERE  operation_time >= TRUNC(SYSTIMESTAMP) - 1
  AND  operation_time <  TRUNC(SYSTIMESTAMP) + 1
ORDER  BY audit_id;

PROMPT
-- HOW/WHERE: inspect faculty assignments and their former values.
PROMPT === Q3a (HOW) complete faculty / capacity history of all sections ===
SELECT fa.audit_id, fa.operation_time, fa.operation_type,
       co.course_code || '-' || NVL(fa.new_section_name, fa.old_section_name) AS course_section,
       fo.faculty_name AS old_faculty,
       fnw.faculty_name AS new_faculty,
       fa.old_seat_capacity, fa.new_seat_capacity, fa.performed_by
FROM   faculty_assignment_audit fa
LEFT JOIN faculties fo  ON fo.faculty_id  = fa.old_faculty_id
LEFT JOIN faculties fnw ON fnw.faculty_id = fa.new_faculty_id
LEFT JOIN courses   co  ON co.course_id   = fa.course_id
ORDER  BY fa.audit_id;

PROMPT
PROMPT === Q3b (HOW) chain of faculty members of section CSE302-B ===
SELECT co.course_code || '-' || sec.section_name AS course_section,
       LISTAGG(f.faculty_name, ' -> ') WITHIN GROUP (ORDER BY fa.audit_id) AS lifecycle
FROM   faculty_assignment_audit fa
JOIN   sections sec ON sec.section_id = fa.record_id
JOIN   courses  co  ON co.course_id   = sec.course_id
JOIN   faculties f  ON f.faculty_id   = fa.new_faculty_id
WHERE  fa.record_id = fn_section_id('CSE302', 'B')
GROUP  BY co.course_code, sec.section_name;

PROMPT
PROMPT === Q3c (WHERE - reverse query) who was the ORIGINAL faculty of CSE302-B, and who changed it first? ===
SELECT f.faculty_name AS original_faculty, fa.operation_time, fa.performed_by
FROM   faculty_assignment_audit fa
JOIN   faculties f ON f.faculty_id = fa.new_faculty_id
WHERE  fa.record_id = fn_section_id('CSE302', 'B')
  AND  fa.operation_type = 'INSERT';

PROMPT
PROMPT === Q3d (WHERE) every section Prof. Kamal Ahmed has EVER been assigned to (even if no longer) ===
SELECT DISTINCT co.course_code || '-' || sec.section_name AS course_section,
       CASE WHEN sec.faculty_id = f.faculty_id THEN 'current' ELSE 'former' END AS assignment
FROM   faculties f
JOIN   faculty_assignment_audit fa ON fa.new_faculty_id = f.faculty_id OR fa.old_faculty_id = f.faculty_id
JOIN   sections sec ON sec.section_id = fa.record_id
JOIN   courses  co  ON co.course_id   = sec.course_id
WHERE  f.email = 'kahmed@ewu.edu.bd'
ORDER  BY 1;

PROMPT
-- HOW: reconstruct classroom and time-slot changes, including deletions.
PROMPT === Q4a (HOW) every room / time-slot change ===
SELECT sa.audit_id, sa.operation_time, sa.operation_type,
       co.course_code || '-' || sec.section_name AS course_section,
       sa.old_room_desc, sa.new_room_desc, sa.old_slot_desc, sa.new_slot_desc, sa.performed_by
FROM   schedule_audit sa
LEFT JOIN sections sec ON sec.section_id = NVL(sa.new_section_id, sa.old_section_id)
LEFT JOIN courses  co  ON co.course_id   = sec.course_id
ORDER  BY sa.audit_id;

PROMPT
PROMPT === Q4b (WHERE) who booked / changed Building B / 201 and when? ===
SELECT sa.audit_id, sa.operation_time, sa.operation_type, sa.performed_by,
       sa.old_room_desc, sa.new_room_desc, sa.new_slot_desc
FROM   schedule_audit sa
WHERE  sa.old_room_desc LIKE '%/ 201' OR sa.new_room_desc LIKE '%/ 201'
ORDER  BY sa.audit_id;

PROMPT
PROMPT === Q4c (WHY - reverse query) cancelled bookings: what was the last state before deletion? ===
SELECT sa.operation_time AS deleted_at, sa.performed_by AS deleted_by,
       co.course_code || '-' || sec.section_name AS course_section,
       sa.old_room_desc AS room_was, sa.old_slot_desc AS slot_was
FROM   schedule_audit sa
LEFT JOIN sections sec ON sec.section_id = sa.old_section_id
LEFT JOIN courses  co  ON co.course_id   = sec.course_id
WHERE  sa.operation_type = 'DELETE'
ORDER  BY sa.audit_id;

PROMPT
-- WHY/HOW: link a derived enrollment change to its originating registration event.
PROMPT === Q5a (HOW) lineage of enrolled_count of CSE302-A : which registration caused each change ===
SELECT ea.audit_id, ea.operation_time,
       ea.old_enrolled_count AS old_count, ea.new_enrolled_count AS new_count, ea.delta,
       st.student_id_no,
       ra.operation_type AS reg_operation, ra.old_status, ra.new_status,
       ra.performed_by
FROM   enrollment_audit ea
JOIN   registration_audit ra ON ra.audit_id  = ea.caused_by_audit_id
LEFT JOIN students st        ON st.student_id = ra.student_id
WHERE  ea.record_id = fn_section_id('CSE302', 'A')
ORDER  BY ea.audit_id;

PROMPT
PROMPT === Q5b (WHY) why is enrolled_count what it is? the registrations that currently hold a seat ===
SELECT co.course_code || '-' || sec.section_name AS course_section,
       sec.enrolled_count AS stored_count,
       st.student_id_no, st.student_name, r.status, r.reg_date
FROM   sections sec
JOIN   courses co        ON co.course_id  = sec.course_id
JOIN   registrations r   ON r.section_id  = sec.section_id AND r.status = 'active'
JOIN   students st       ON st.student_id = r.student_id
WHERE  sec.section_id = fn_section_id('CSE302', 'A')
ORDER  BY r.reg_id;

PROMPT
-- Cross-check stored counts, active registrations, and summed audited deltas.
PROMPT === Q5c (verification) stored count = real active registrations = sum of audited deltas ? ===
SELECT * FROM vw_enrollment_consistency ORDER BY section_id;
