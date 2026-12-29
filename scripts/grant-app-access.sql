-- Creates the one table the app reads, and lets the app do nothing but read it.
-- Safe to run more than once. $(AppIdentity) is filled in by sqlcmd.

IF OBJECT_ID(N'dbo.lab_status', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.lab_status (
        id INT IDENTITY(1, 1) PRIMARY KEY,
        message NVARCHAR(100) NOT NULL
    );
    INSERT INTO dbo.lab_status (message) VALUES (N'Hello from the data tier');
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$(AppIdentity)')
    CREATE USER [$(AppIdentity)] FROM EXTERNAL PROVIDER;
GO

GRANT SELECT ON OBJECT::dbo.lab_status TO [$(AppIdentity)];
GO
