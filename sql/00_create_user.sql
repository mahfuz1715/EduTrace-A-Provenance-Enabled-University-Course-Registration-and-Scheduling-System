SET SQLBLANKLINES ON
SET DEFINE OFF

-- Run as SYSTEM in the intended PDB. WARNING: drops EDUTRACE and its data if present.

BEGIN
  EXECUTE IMMEDIATE 'DROP USER edutrace CASCADE';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -1918 THEN   
      RAISE;
    END IF;
END;
/

-- Create the isolated owner schema for all course-project objects.
CREATE USER edutrace IDENTIFIED BY edutrace123
  DEFAULT TABLESPACE users
  TEMPORARY TABLESPACE temp
  QUOTA UNLIMITED ON users;

GRANT CREATE SESSION   TO edutrace;
GRANT CREATE TABLE     TO edutrace;
GRANT CREATE VIEW      TO edutrace;
GRANT CREATE SEQUENCE  TO edutrace;
GRANT CREATE PROCEDURE TO edutrace;
GRANT CREATE TRIGGER   TO edutrace;
