import os
from datetime import datetime
from functools import wraps

import bcrypt
import oracledb
from flask import (Flask, flash, redirect, render_template, request,
                   session, url_for)

app = Flask(__name__)
app.secret_key = os.environ.get("SECRET_KEY", "edutrace-dev-secret")

ORA_USER = os.environ.get("ORA_USER", "edutrace")
ORA_PASSWORD = os.environ.get("ORA_PASSWORD", "edutrace123")
ORA_DSN = os.environ.get("ORA_DSN", "localhost:1521/FREEPDB1")

if os.environ.get("ORACLE_CLIENT_LIB"):
    oracledb.init_oracle_client(lib_dir=os.environ["ORACLE_CLIENT_LIB"])

SOURCE_TABLES = ["REGISTRATIONS", "SECTIONS", "SCHEDULES", "SECTIONS(enrolled_count)"]
OPERATIONS = ["INSERT", "UPDATE", "DELETE"]

def get_conn():
    return oracledb.connect(user=ORA_USER, password=ORA_PASSWORD, dsn=ORA_DSN)

def query(sql, params=None):

    with get_conn() as conn:
        cur = conn.cursor()
        cur.execute(sql, params or {})
        cols = [c[0].lower() for c in cur.description]
        return [dict(zip(cols, row)) for row in cur.fetchall()]

def call_proc(actor, proc, args):

    with get_conn() as conn:
        cur = conn.cursor()
        cur.callproc("pkg_prov_ctx.set_actor", [actor])
        out = cur.var(str)
        cur.callproc(proc, list(args) + [out])
        result = out.getvalue()
        if result == "SUCCESS":
            conn.commit()
        else:
            conn.rollback()
        return result

def login_required(view):
    @wraps(view)
    def wrapper(*a, **kw):
        if "user" not in session:
            return redirect(url_for("login"))
        return view(*a, **kw)
    return wrapper

@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        rows = query("SELECT password_hash, user_role FROM users WHERE username = :u",
                     {"u": username})
        ok = False
        if rows and rows[0]["user_role"] == "admin":
            stored = rows[0]["password_hash"].replace("$2y$", "$2b$", 1).encode()
            try:
                ok = bcrypt.checkpw(password.encode(), stored)
            except ValueError:
                ok = False
        if ok:
            session["user"] = username
            return redirect(url_for("dashboard"))
        flash("Invalid credentials, or the account is not an administrator.", "error")
    return render_template("login.html")

@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))

def parse_kv(text):

    result = {}
    if not text:
        return result
    for part in text.split(", "):
        if "=" in part:
            k, v = part.split("=", 1)
            result[k.strip()] = v.strip()
    return result

def diff_rows(old_text, new_text):

    old, new = parse_kv(old_text), parse_kv(new_text)
    keys = list(old.keys()) + [k for k in new.keys() if k not in old]
    return [{"field": k, "old": old.get(k, ""), "new": new.get(k, ""),
             "changed": old.get(k, "") != new.get(k, "")} for k in keys]

@app.template_filter("ts")
def fmt_ts(value):
    return value.strftime("%Y-%m-%d %H:%M:%S") if isinstance(value, datetime) else (value or "")

@app.route("/")
@login_required
def dashboard():
    counts = query("""
        SELECT 'registration_audit' AS name, COUNT(*) AS n FROM registration_audit
        UNION ALL SELECT 'faculty_assignment_audit', COUNT(*) FROM faculty_assignment_audit
        UNION ALL SELECT 'schedule_audit', COUNT(*) FROM schedule_audit
        UNION ALL SELECT 'enrollment_audit', COUNT(*) FROM enrollment_audit""")
    by_user = query("""
        SELECT performed_by, COUNT(*) AS changes, MAX(operation_time) AS last_change
        FROM vw_provenance_log GROUP BY performed_by ORDER BY changes DESC""")
    recent = query("""
        SELECT * FROM (SELECT audit_id, source_table, record_id, operation_type,
                              operation_time, performed_by
                       FROM vw_provenance_log ORDER BY audit_id DESC)
        WHERE ROWNUM <= 10""")
    consistency = query("SELECT * FROM vw_enrollment_consistency ORDER BY section_id")
    return render_template("dashboard.html", counts=counts, by_user=by_user,
                           recent=recent, consistency=consistency)

@app.route("/log")
@login_required
def log():
    f = {k: request.args.get(k, "").strip() for k in ("table", "user", "op", "dfrom", "dto")}
    where, params = [], {}
    if f["table"]:
        where.append("source_table = :tbl"); params["tbl"] = f["table"]
    if f["user"]:
        where.append("performed_by = :usr"); params["usr"] = f["user"]
    if f["op"]:
        where.append("operation_type = :op"); params["op"] = f["op"]
    if f["dfrom"]:
        where.append("operation_time >= TO_TIMESTAMP(:dfrom, 'YYYY-MM-DD')"); params["dfrom"] = f["dfrom"]
    if f["dto"]:
        where.append("operation_time < TO_TIMESTAMP(:dto, 'YYYY-MM-DD') + INTERVAL '1' DAY"); params["dto"] = f["dto"]
    sql = ("SELECT * FROM (SELECT audit_id, source_table, record_id, operation_type, operation_time, "
           "performed_by, db_user, old_value, new_value FROM vw_provenance_log "
           + ("WHERE " + " AND ".join(where) + " " if where else "")
           + "ORDER BY audit_id DESC) WHERE ROWNUM <= 500")
    rows = query(sql, params)
    for r in rows:
        r["diff"] = diff_rows(r["old_value"], r["new_value"])
    users = [r["performed_by"] for r in query(
        "SELECT DISTINCT performed_by FROM vw_provenance_log ORDER BY 1")]
    return render_template("log.html", rows=rows, f=f, users=users,
                           tables=SOURCE_TABLES, ops=OPERATIONS)

@app.route("/timeline/<table>/<int:record_id>")
@login_required
def timeline(table, record_id):
    tables = [table]
    if table == "SECTIONS":
        tables.append("SECTIONS(enrolled_count)")
    binds = {f"t{i}": t for i, t in enumerate(tables)}
    marks = ", ".join(f":t{i}" for i in range(len(tables)))
    binds["rid"] = record_id
    rows = query(f"""SELECT audit_id, source_table, operation_type, operation_time, performed_by,
                            old_value, new_value
                     FROM vw_provenance_log
                     WHERE source_table IN ({marks}) AND record_id = :rid
                     ORDER BY audit_id""", binds)
    for r in rows:
        r["diff"] = diff_rows(r["old_value"], r["new_value"])
    return render_template("timeline.html", table=table, record_id=record_id, rows=rows)

@app.route("/actions", methods=["GET", "POST"])
@login_required
def actions():

    actor = session["user"]
    if request.method == "POST":
        kind = request.form.get("kind")
        try:
            if kind == "register":
                res = call_proc(actor, "sp_register_student",
                                [int(request.form["student_id"]), int(request.form["section_id"])])
            elif kind == "drop":
                res = call_proc(actor, "sp_drop_registration",
                                [int(request.form["reg_id"]), None])
            elif kind == "assign":
                fac = request.form.get("faculty_id")
                res = call_proc(actor, "sp_assign_faculty",
                                [int(request.form["section_id"]), int(fac) if fac else None])
            else:
                res = "UNKNOWN_ACTION"
            flash(f"{kind}: {res}", "ok" if res == "SUCCESS" else "error")
        except Exception as exc:
            flash(f"{kind}: error - {exc}", "error")
        return redirect(url_for("actions"))

    students = query("SELECT student_id, student_id_no, student_name FROM students ORDER BY student_id_no")
    sections = query("""SELECT sec.section_id, co.course_code || '-' || sec.section_name AS label,
                               sec.enrolled_count, sec.seat_capacity
                        FROM sections sec JOIN courses co ON co.course_id = sec.course_id
                        JOIN semesters se ON se.semester_id = sec.semester_id AND se.is_active = 1
                        ORDER BY co.course_code, sec.section_name""")
    regs = query("""SELECT r.reg_id, st.student_id_no || ' - ' || co.course_code || '-' || sec.section_name AS label
                    FROM registrations r JOIN students st ON st.student_id = r.student_id
                    JOIN sections sec ON sec.section_id = r.section_id
                    JOIN courses co ON co.course_id = sec.course_id
                    WHERE r.status = 'active' ORDER BY st.student_id_no, co.course_code""")
    faculties = query("SELECT faculty_id, faculty_name FROM faculties ORDER BY faculty_name")
    return render_template("actions.html", students=students, sections=sections,
                           regs=regs, faculties=faculties, actor=actor)

if __name__ == "__main__":
    app.run(debug=True)
