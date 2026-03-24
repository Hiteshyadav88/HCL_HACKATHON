USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;

CREATE DATABASE IF NOT EXISTS my_db;
USE DATABASE my_db;

CREATE SCHEMA IF NOT EXISTS sch;
USE SCHEMA sch;
 
--  CREATE TABLE
CREATE OR REPLACE TABLE CDR_ROW_TELECOM_TABLE(
    CallID NUMBER(4),
    Caller NUMBER(10),
    Receiver NUMBER(10),
    Duration NUMBER(6,1),
    CallType STRING,
    TowerID STRING,
    Timestamp TIMESTAMP
);

--  FILE FORMAT
CREATE OR REPLACE FILE FORMAT CDR_ROW_TELECOM_FORMAT
TYPE = 'CSV'
FIELD_DELIMITER = ','
FIELD_OPTIONALLY_ENCLOSED_BY='"'
SKIP_HEADER = 1
NULL_IF=('NULL','null','')
EMPTY_FIELD_AS_NULL=TRUE
TRIM_SPACE=TRUE
;

--  STAGE

CREATE OR REPLACE STAGE CDR_ROW_TELECOM
FILE_FORMAT = 'CDR_ROW_TELECOM_FORMAT';
;


LIST @ok;

--  LOAD DATA
COPY INTO CDR_ROW_TELECOM_TABLE
FROM @ok/CDR_RAW_Telecom.csv
FILE_FORMAT = (FORMAT_NAME = 'CDR_ROW_TELECOM_FORMAT')
ON_ERROR = 'CONTINUE';


SELECT * FROM CDR_ROW_TELECOM_TABLE;

CREATE OR REPLACE TABLE CUSTOMER_MASTER_Telecom_table (
    PhoneNumber NUMBER(10),
    CustomerName STRING,
    PlanType STRING
);

COPY INTO CUSTOMER_MASTER_Telecom_table
FROM @ok/CUSTOMER_MASTER_Telecom.csv
FILE_FORMAT = (FORMAT_NAME = 'CDR_ROW_TELECOM_FORMAT')
ON_ERROR = 'CONTINUE';
SELECT * FROM CUSTOMER_MASTER_Telecom_table;

CREATE OR REPLACE TABLE TOWER_MASTER_Telecom_table (
    TowerID STRING,
    Region STRING,
    City STRING
);


COPY INTO TOWER_MASTER_Telecom_table
FROM @ok/TOWER_MASTER_Telecom.csv
FILE_FORMAT = (FORMAT_NAME = 'CDR_ROW_TELECOM_FORMAT')
ON_ERROR = 'CONTINUE';
SELECT * FROM TOWER_MASTER_Telecom_table;

CREATE OR REPLACE TABLE STG_CDR_TELECOM AS
SELECT
    CallID,
    Caller,
    Receiver,
    COALESCE(Duration, 0) AS Duration,
    UPPER(CallType) AS CallType,
    TowerID,
    Timestamp,
    ROW_NUMBER() OVER (PARTITION BY CallID ORDER BY Timestamp) AS RN
FROM CDR_ROW_TELECOM_TABLE;

-- select * from STG_CDR_TELECOM;


  -- REMOVE DUPLICATES
  
CREATE OR REPLACE TABLE STG_CDR_TELECOM_CLEAN AS
SELECT *
FROM STG_CDR_TELECOM
WHERE RN = 1;

select * from STG_CDR_TELECOM;


   -- FACT TABLE
 
CREATE OR REPLACE TABLE FACT_CDR_TELECOM (
    CallID NUMBER,
    Caller NUMBER,
    Receiver NUMBER,
    CustomerName STRING,
    PlanType STRING,
    Duration NUMBER,
    CallType STRING,
    TowerID STRING,
    Region STRING,
    City STRING,
    Timestamp TIMESTAMP,
    Revenue NUMBER(10,2),
    Is_International STRING
);
\    
-- select * from STG_CDR_TELECOM;

  
CREATE OR REPLACE TABLE TEMP_CDR AS
SELECT
    S.CallID,
    S.Caller,
    S.Receiver,
    C.CustomerName,
    C.PlanType,
    S.Duration,
    S.CallType,
    S.TowerID,
    T.Region,
    T.City,
    S.Timestamp,

    -- Simple CASE (separate logic)
    CASE 
        WHEN S.CallType = 'LOCAL' THEN S.Duration * 1
        WHEN S.CallType = 'STD'   THEN S.Duration * 2
        WHEN S.CallType = 'INT'   THEN S.Duration * 5
        ELSE 0
    END AS Revenue,

    CASE 
        WHEN S.CallType = 'INT' THEN '1'
        ELSE '0'
    END AS Is_International

FROM STG_CDR_TELECOM_CLEAN S
LEFT JOIN CUSTOMER_MASTER_Telecom_table C
    ON S.Caller = C.PhoneNumber
LEFT JOIN TOWER_MASTER_Telecom_table T
    ON S.TowerID = T.TowerID;

 --MERGE INTO FACT TABLE
    MERGE INTO FACT_CDR_TELECOM F
USING TEMP_CDR T
ON F.CallID = T.CallID

WHEN MATCHED THEN UPDATE SET
    F.Caller = T.Caller,
    F.Receiver = T.Receiver,
    F.CustomerName = T.CustomerName,
    F.PlanType = T.PlanType,
    F.Duration = T.Duration,
    F.CallType = T.CallType,
    F.TowerID = T.TowerID,
    F.Region = T.Region,
    F.City = T.City,
    F.Timestamp = T.Timestamp,
    F.Revenue = T.Revenue,
    F.Is_International = T.Is_International

WHEN NOT MATCHED THEN INSERT (
    CallID, Caller, Receiver, CustomerName, PlanType,
    Duration, CallType, TowerID, Region, City,
    Timestamp, Revenue, Is_International
)
VALUES (
    T.CallID, T.Caller, T.Receiver, T.CustomerName, T.PlanType,
    T.Duration, T.CallType, T.TowerID, T.Region, T.City,
    T.Timestamp, T.Revenue, T.Is_International
);
   -- VALIDATION
   

SELECT * FROM FACT_CDR_TELECOM;


--SELECT CallID, COUNT(*)FROM FACT_CDR_TELECOMGROUP BY CallIDHAVING COUNT(*) > 1;  --Check duplicates


-- SELECT * FROM FACT_CDR_TELECOM WHERE Duration = 0;  -- Check NULL handled



 
--SELECT SUM(Revenue) AS TOTAL_REVENUE FROM FACT_CDR_TELECOM; --Total Revenue


-- SELECT CallType, SUM(Revenue) AS REVENUE FROM FACT_CDR_TELECOM GROUP BY CallType; -- Revenue by Call Type


-- SELECT CustomerName, SUM(Revenue) AS TOTAL_SPEND FROM FACT_CDR_TELECOM
-- GROUP BY CustomerName
-- ORDER BY TOTAL_SPEND DESC;  -- Top Customers


-- SELECT Region, COUNT(*) AS TOTAL_CALLS FROM FACT_CDR_TELECOM
-- GROUP BY Region; -- Region-wise Calls

