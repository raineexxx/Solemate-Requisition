/* 01 Requisition. Run this first. It replaces the database, so it is the only file that drops SolemateKicksDB.
   Brands and products are created here because a requisition line has to point at a shoe.
   Stock movements and sales are in 02_Inventory.sql. */
USE master;
GO
IF DB_ID(N'SolemateKicksDB') IS NOT NULL
BEGIN
    ALTER DATABASE SolemateKicksDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE SolemateKicksDB;
END
GO
CREATE DATABASE SolemateKicksDB;
GO
USE SolemateKicksDB;
GO

CREATE TABLE dbo.Brands (
    BrandId   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Brands PRIMARY KEY,
    BrandName NVARCHAR(50) NOT NULL CONSTRAINT UQ_Brands_Name UNIQUE
);
CREATE TABLE dbo.Products (
    ProductId    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Products PRIMARY KEY,
    BrandId      INT NOT NULL CONSTRAINT FK_Products_Brands REFERENCES dbo.Brands(BrandId),
    Sku          NVARCHAR(30) NOT NULL CONSTRAINT UQ_Products_Sku UNIQUE,
    ProductName  NVARCHAR(100) NOT NULL,
    Size         INT NOT NULL,
    Price        DECIMAL(10,2) NOT NULL CONSTRAINT CK_Products_Price CHECK (Price >= 0),
    StockQty     INT NOT NULL CONSTRAINT DF_Products_Stock DEFAULT 0 CONSTRAINT CK_Products_Stock CHECK (StockQty >= 0),
    ReorderLevel INT NOT NULL CONSTRAINT DF_Products_Reorder DEFAULT 3,
    ReservedQty  INT NOT NULL CONSTRAINT DF_Products_Reserved DEFAULT 0,
    CONSTRAINT CK_Products_Reserved CHECK (ReservedQty >= 0 AND ReservedQty <= StockQty)
);
CREATE INDEX IX_Products_Brand ON dbo.Products(BrandId);
CREATE TABLE dbo.AppUsers (
    UserId       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AppUsers PRIMARY KEY,
    Username     NVARCHAR(50) NOT NULL CONSTRAINT UQ_AppUsers_Username UNIQUE,
    PasswordHash NVARCHAR(200) NOT NULL,
    FullName     NVARCHAR(100) NOT NULL,
    [Role]       NVARCHAR(20) NOT NULL CONSTRAINT CK_AppUsers_Role CHECK ([Role] IN (N'Cashier', N'Head', N'Manager')),
    Branch       NVARCHAR(50) NOT NULL
);
CREATE TABLE dbo.Requisitions (
    RequisitionId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Requisitions PRIMARY KEY,
    RefNo         NVARCHAR(30) NOT NULL CONSTRAINT UQ_Requisitions_RefNo UNIQUE,
    RequestedById INT NOT NULL CONSTRAINT FK_Req_RequestedBy REFERENCES dbo.AppUsers(UserId),
    Branch        NVARCHAR(50) NOT NULL,
    DateCreated   DATETIME NOT NULL CONSTRAINT DF_Req_Date DEFAULT GETDATE(),
    [Status]      NVARCHAR(20) NOT NULL CONSTRAINT DF_Req_Status DEFAULT N'Pending'
                  CONSTRAINT CK_Req_Status CHECK ([Status] IN (N'Pending', N'Approved', N'Rejected', N'Cancelled', N'Closed')),
    Remarks       NVARCHAR(200) NULL,
    ReviewedById  INT NULL CONSTRAINT FK_Req_ReviewedBy REFERENCES dbo.AppUsers(UserId),
    DateReviewed  DATETIME NULL,
    RejectReason  NVARCHAR(200) NULL,
    StockCheck    NVARCHAR(200) NULL
);
CREATE INDEX IX_Requisitions_Status ON dbo.Requisitions([Status]);
CREATE INDEX IX_Requisitions_RequestedBy ON dbo.Requisitions(RequestedById);
CREATE TABLE dbo.RequisitionItems (
    ItemId           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_RequisitionItems PRIMARY KEY,
    RequisitionId    INT NOT NULL CONSTRAINT FK_Items_Req REFERENCES dbo.Requisitions(RequisitionId) ON DELETE CASCADE,
    ProductId        INT NOT NULL CONSTRAINT FK_Items_Product REFERENCES dbo.Products(ProductId),
    Quantity         INT NOT NULL CONSTRAINT CK_Items_Qty CHECK (Quantity >= 1),
    ReservedQty      INT NOT NULL CONSTRAINT DF_ReqItems_Reserved DEFAULT 0,
    IssuedQty        INT NOT NULL CONSTRAINT DF_ReqItems_Issued DEFAULT 0,
    ItemStatus       NVARCHAR(20) NOT NULL CONSTRAINT DF_ReqItems_Status DEFAULT N'Pending'
                     CONSTRAINT CK_ReqItems_Status CHECK (ItemStatus IN (N'Pending', N'Approved', N'Rejected')),
    ItemRejectReason NVARCHAR(200) NULL
);
CREATE INDEX IX_Items_Req ON dbo.RequisitionItems(RequisitionId);
CREATE TABLE dbo.Notifications (
    NotificationId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Notifications PRIMARY KEY,
    ToRole         NVARCHAR(20) NULL,
    ToUserId       INT NULL CONSTRAINT FK_Notif_User REFERENCES dbo.AppUsers(UserId),
    [Message]      NVARCHAR(300) NOT NULL,
    CreatedOn      DATETIME NOT NULL CONSTRAINT DF_Notif_Date DEFAULT GETDATE()
);
CREATE TABLE dbo.NotificationReads (
    NotificationId INT NOT NULL CONSTRAINT FK_NotifReads_Notif REFERENCES dbo.Notifications(NotificationId) ON DELETE CASCADE,
    UserId         INT NOT NULL CONSTRAINT FK_NotifReads_User REFERENCES dbo.AppUsers(UserId),
    CONSTRAINT PK_NotificationReads PRIMARY KEY (NotificationId, UserId)
);
GO
/* ---------------- SAMPLE DATA ---------------- */
INSERT INTO dbo.Brands (BrandName) VALUES
    (N'Nike'),
    (N'Adidas'),
    (N'Puma'),
    (N'Asics'),
    (N'New Balance'),
    (N'Fila'),
    (N'Crocs');

INSERT INTO dbo.Products (BrandId, Sku, ProductName, Size, Price, StockQty, ReorderLevel) VALUES
    (1, N'NIK-01-7', N'Air Force 1 Low', 7, 5495.00, 7, 3),
    (1, N'NIK-01-8', N'Air Force 1 Low', 8, 5495.00, 1, 3),
    (1, N'NIK-01-9', N'Air Force 1 Low', 9, 5495.00, 8, 3),
    (1, N'NIK-01-10', N'Air Force 1 Low', 10, 5495.00, 2, 3),
    (1, N'NIK-02-7', N'Dunk Low', 7, 5895.00, 9, 3),
    (1, N'NIK-02-8', N'Dunk Low', 8, 5895.00, 3, 3),
    (1, N'NIK-02-9', N'Dunk Low', 9, 5895.00, 10, 3),
    (1, N'NIK-02-10', N'Dunk Low', 10, 5895.00, 4, 3),
    (1, N'NIK-03-7', N'Air Max 90', 7, 5995.00, 11, 3),
    (1, N'NIK-03-8', N'Air Max 90', 8, 5995.00, 5, 3),
    (1, N'NIK-03-9', N'Air Max 90', 9, 5995.00, 12, 3),
    (1, N'NIK-03-10', N'Air Max 90', 10, 5995.00, 6, 3),
    (2, N'ADI-01-7', N'Superstar', 7, 4995.00, 0, 3),
    (2, N'ADI-01-8', N'Superstar', 8, 4995.00, 7, 3),
    (2, N'ADI-01-9', N'Superstar', 9, 4995.00, 1, 3),
    (2, N'ADI-01-10', N'Superstar', 10, 4995.00, 8, 3),
    (2, N'ADI-02-7', N'Samba OG', 7, 5495.00, 2, 3),
    (2, N'ADI-02-8', N'Samba OG', 8, 5495.00, 9, 3),
    (2, N'ADI-02-9', N'Samba OG', 9, 5495.00, 3, 3),
    (2, N'ADI-02-10', N'Samba OG', 10, 5495.00, 10, 3),
    (2, N'ADI-03-7', N'Stan Smith', 7, 4495.00, 4, 3),
    (2, N'ADI-03-8', N'Stan Smith', 8, 4495.00, 11, 3),
    (2, N'ADI-03-9', N'Stan Smith', 9, 4495.00, 5, 3),
    (2, N'ADI-03-10', N'Stan Smith', 10, 4495.00, 12, 3),
    (3, N'PUM-01-7', N'Suede Classic', 7, 3495.00, 6, 3),
    (3, N'PUM-01-8', N'Suede Classic', 8, 3495.00, 0, 3),
    (3, N'PUM-01-9', N'Suede Classic', 9, 3495.00, 7, 3),
    (3, N'PUM-01-10', N'Suede Classic', 10, 3495.00, 1, 3),
    (3, N'PUM-02-7', N'RS-X', 7, 4995.00, 8, 3),
    (3, N'PUM-02-8', N'RS-X', 8, 4995.00, 2, 3),
    (3, N'PUM-02-9', N'RS-X', 9, 4995.00, 9, 3),
    (3, N'PUM-02-10', N'RS-X', 10, 4995.00, 3, 3),
    (3, N'PUM-03-7', N'Speedcat', 7, 4295.00, 10, 3),
    (3, N'PUM-03-8', N'Speedcat', 8, 4295.00, 4, 3),
    (3, N'PUM-03-9', N'Speedcat', 9, 4295.00, 11, 3),
    (3, N'PUM-03-10', N'Speedcat', 10, 4295.00, 5, 3),
    (4, N'ASI-01-7', N'Gel-1130', 7, 4995.00, 12, 3),
    (4, N'ASI-01-8', N'Gel-1130', 8, 4995.00, 6, 3),
    (4, N'ASI-01-9', N'Gel-1130', 9, 4995.00, 0, 3),
    (4, N'ASI-01-10', N'Gel-1130', 10, 4995.00, 7, 3),
    (4, N'ASI-02-7', N'Gel-Lyte III', 7, 4495.00, 1, 3),
    (4, N'ASI-02-8', N'Gel-Lyte III', 8, 4495.00, 8, 3),
    (4, N'ASI-02-9', N'Gel-Lyte III', 9, 4495.00, 2, 3),
    (4, N'ASI-02-10', N'Gel-Lyte III', 10, 4495.00, 9, 3),
    (4, N'ASI-03-7', N'Gel-Kayano 14', 7, 5995.00, 3, 3),
    (4, N'ASI-03-8', N'Gel-Kayano 14', 8, 5995.00, 10, 3),
    (4, N'ASI-03-9', N'Gel-Kayano 14', 9, 5995.00, 4, 3),
    (4, N'ASI-03-10', N'Gel-Kayano 14', 10, 5995.00, 11, 3),
    (5, N'NEW-01-7', N'574', 7, 3995.00, 5, 3),
    (5, N'NEW-01-8', N'574', 8, 3995.00, 12, 3),
    (5, N'NEW-01-9', N'574', 9, 3995.00, 6, 3),
    (5, N'NEW-01-10', N'574', 10, 3995.00, 0, 3),
    (5, N'NEW-02-7', N'530', 7, 4995.00, 7, 3),
    (5, N'NEW-02-8', N'530', 8, 4995.00, 1, 3),
    (5, N'NEW-02-9', N'530', 9, 4995.00, 8, 3),
    (5, N'NEW-02-10', N'530', 10, 4995.00, 2, 3),
    (5, N'NEW-03-7', N'327', 7, 4695.00, 9, 3),
    (5, N'NEW-03-8', N'327', 8, 4695.00, 3, 3),
    (5, N'NEW-03-9', N'327', 9, 4695.00, 10, 3),
    (5, N'NEW-03-10', N'327', 10, 4695.00, 4, 3),
    (6, N'FIL-01-7', N'Disruptor II', 7, 3295.00, 11, 3),
    (6, N'FIL-01-8', N'Disruptor II', 8, 3295.00, 5, 3),
    (6, N'FIL-01-9', N'Disruptor II', 9, 3295.00, 12, 3),
    (6, N'FIL-01-10', N'Disruptor II', 10, 3295.00, 6, 3),
    (6, N'FIL-02-7', N'Ray Tracer', 7, 2995.00, 0, 3),
    (6, N'FIL-02-8', N'Ray Tracer', 8, 2995.00, 7, 3),
    (6, N'FIL-02-9', N'Ray Tracer', 9, 2995.00, 1, 3),
    (6, N'FIL-02-10', N'Ray Tracer', 10, 2995.00, 8, 3),
    (6, N'FIL-03-7', N'Oakmont', 7, 2495.00, 2, 3),
    (6, N'FIL-03-8', N'Oakmont', 8, 2495.00, 9, 3),
    (6, N'FIL-03-9', N'Oakmont', 9, 2495.00, 3, 3),
    (6, N'FIL-03-10', N'Oakmont', 10, 2495.00, 10, 3),
    (7, N'CRO-01-7', N'Classic Clog', 7, 2795.00, 4, 3),
    (7, N'CRO-01-8', N'Classic Clog', 8, 2795.00, 11, 3),
    (7, N'CRO-01-9', N'Classic Clog', 9, 2795.00, 5, 3),
    (7, N'CRO-01-10', N'Classic Clog', 10, 2795.00, 12, 3),
    (7, N'CRO-02-7', N'Classic Slide', 7, 1695.00, 6, 3),
    (7, N'CRO-02-8', N'Classic Slide', 8, 1695.00, 0, 3),
    (7, N'CRO-02-9', N'Classic Slide', 9, 1695.00, 7, 3),
    (7, N'CRO-02-10', N'Classic Slide', 10, 1695.00, 1, 3),
    (7, N'CRO-03-7', N'Echo Clog', 7, 3495.00, 8, 3),
    (7, N'CRO-03-8', N'Echo Clog', 8, 3495.00, 2, 3),
    (7, N'CRO-03-9', N'Echo Clog', 9, 3495.00, 9, 3),
    (7, N'CRO-03-10', N'Echo Clog', 10, 3495.00, 3, 3);

-- Demo logins: cashier/cashier123, manager/manager123, head/head123
INSERT INTO dbo.AppUsers (Username, PasswordHash, FullName, [Role], Branch) VALUES
    (N'cashier', N'b4c94003c562bb0d89535eca77f07284fe560fd48a7cc1ed99f0a56263d616ba', N'Maria Santos', N'Cashier', N'Main Store'),
    (N'manager', N'866485796cfa8d7c0cf7111640205b83076433547577511d81f8030ae99ecea5', N'Mark Dela Cruz', N'Manager', N'Main Store'),
    (N'head', N'7fb69d64d085e299af365f6783a4f0e3c77b6fd4bf14febdb3af8ba0416f777d', N'Henry Cruz', N'Head', N'Head Office');
GO

/* Optional sample requisitions so the screens are not empty on first run */
INSERT INTO dbo.Requisitions (RefNo, RequestedById, Branch, DateCreated, [Status], Remarks)
VALUES (N'REQ-SAMPLE-0001', 1, N'Main Store', GETDATE(), N'Pending', N'Restock low sizes');
INSERT INTO dbo.RequisitionItems (RequisitionId, ProductId, Quantity)
SELECT TOP 3 SCOPE_IDENTITY(), ProductId, 6 FROM dbo.Products WHERE StockQty <= ReorderLevel ORDER BY ProductId;
GO
GO
/* Requester notification: when only some items were approved, say which were not and why */
CREATE OR ALTER TRIGGER dbo.trg_Requisitions_Notify ON dbo.Requisitions AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- new / re-submitted requisition -> the Head
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT N'Head', NULL, N'Requisition ' + i.RefNo + N' from ' + u.FullName + N' is waiting for your approval.'
    FROM inserted i
    JOIN dbo.AppUsers u ON u.UserId = i.RequestedById
    LEFT JOIN deleted d ON d.RequisitionId = i.RequisitionId
    WHERE i.[Status] = N'Pending' AND (d.RequisitionId IS NULL OR d.[Status] <> N'Pending');

    -- decision -> the requester (partly approved: the rejected items and the reason are included)
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT NULL, i.RequestedById,
           LEFT(N'Your requisition ' + i.RefNo +
                CASE WHEN i.[Status] = N'Approved'
                     THEN N' was approved.' + CASE WHEN i.RejectReason IS NULL OR i.RejectReason = N''
                                                   THEN N'' ELSE N' Not approved: ' + i.RejectReason END
                     ELSE N' was rejected. Reason: ' + ISNULL(i.RejectReason, N'-') END, 300)
    FROM inserted i JOIN deleted d ON d.RequisitionId = i.RequisitionId
    WHERE i.[Status] IN (N'Approved', N'Rejected') AND d.[Status] <> i.[Status];

    -- approved -> the Manager prepares it
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT r.ToRole, NULL, N'Requisition ' + i.RefNo + N' (' + i.Branch + N') was approved. Available stock is reserved - prepare and issue it.'
    FROM inserted i JOIN deleted d ON d.RequisitionId = i.RequisitionId
    CROSS JOIN (VALUES (N'Manager')) r (ToRole)
    WHERE i.[Status] = N'Approved' AND d.[Status] <> N'Approved';
END
GO
/* Whole-request approve (old behaviour) - now also marks every item approved */
CREATE OR ALTER PROCEDURE dbo.usp_ApproveRequisition
    @RequisitionId INT,
    @HeadId        INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @HeadId AND [Role] = N'Head')
        THROW 50020, 'Only the head can approve or reject requisitions.', 1;

    DECLARE @Status NVARCHAR(20), @RefNo NVARCHAR(30);
    SELECT @Status = [Status], @RefNo = RefNo FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId;

    IF @RefNo IS NULL
        THROW 50010, 'Requisition not found.', 1;
    IF @Status <> N'Pending'
        THROW 50021, 'This requisition is no longer pending.', 1;

    DECLARE @Short INT =
        (SELECT COUNT(*)
         FROM dbo.RequisitionItems i
         JOIN dbo.Products p ON p.ProductId = i.ProductId
         WHERE i.RequisitionId = @RequisitionId AND p.StockQty < i.Quantity);

    DECLARE @Check NVARCHAR(200) =
        CASE WHEN @Short = 0 THEN N'Stock sufficient for all items'
             ELSE CAST(@Short AS NVARCHAR(10)) + N' item(s) short on stock - purchase requisition needed' END;

    BEGIN TRAN;

    UPDATE dbo.Requisitions
    SET [Status] = N'Approved', ReviewedById = @HeadId, DateReviewed = GETDATE(), StockCheck = @Check
    WHERE RequisitionId = @RequisitionId AND [Status] = N'Pending';

    IF @@ROWCOUNT = 0
        THROW 50021, 'This requisition is no longer pending.', 1;

    UPDATE dbo.RequisitionItems SET ItemStatus = N'Approved', ItemRejectReason = NULL
    WHERE RequisitionId = @RequisitionId;

    COMMIT;

    SELECT @RefNo AS RefNo,
           @Check AS StockCheck,
           p.Sku,
           p.ProductName,
           p.Size,
           i.Quantity AS Requested,
           p.StockQty AS Available
    FROM dbo.RequisitionItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    WHERE i.RequisitionId = @RequisitionId
    ORDER BY p.Sku;
END
GO
/* ---------------------------------------------------------------
   LOGIN
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_Authenticate
    @Username     NVARCHAR(50),
    @PasswordHash NVARCHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT UserId, Username, PasswordHash, FullName, [Role], Branch
    FROM dbo.AppUsers
    WHERE Username = @Username AND PasswordHash = @PasswordHash;
END
GO
/* ---------------------------------------------------------------
   CANCEL REQUISITION (requester only)
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_CancelRequisition
    @RequisitionId INT,
    @UserId        INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Owner INT, @Status NVARCHAR(20);
    SELECT @Owner = RequestedById, @Status = [Status]
    FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId;

    IF @Owner IS NULL
        THROW 50010, 'Requisition not found.', 1;
    IF @Owner <> @UserId
        THROW 50013, 'Only the requester can cancel this requisition.', 1;
    IF @Status NOT IN (N'Pending', N'Rejected')
        THROW 50014, 'Only pending or rejected requisitions can be cancelled.', 1;

    UPDATE dbo.Requisitions SET [Status] = N'Cancelled' WHERE RequisitionId = @RequisitionId;
END
GO
/* ---------------------------------------------------------------
   CREATE REQUISITION
   @ItemsXml looks like: <Items><Item ProductId="5" Quantity="3"/><Item .../></Items>
   Everything happens in ONE transaction. Returns the new reference number.
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_CreateRequisition
    @UserId   INT,
    @Remarks  NVARCHAR(200) = NULL,
    @ItemsXml NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;     -- any error rolls the whole transaction back

    DECLARE @Role NVARCHAR(20), @Branch NVARCHAR(50);
    SELECT @Role = [Role], @Branch = Branch FROM dbo.AppUsers WHERE UserId = @UserId;

    IF @Role IS NULL
        THROW 50001, 'User not found.', 1;
    IF @Role NOT IN (N'Cashier', N'Manager')
        THROW 50002, 'Only cashiers and managers can create requisitions.', 1;

    -- shred the XML; merge duplicate products
    DECLARE @x XML = CAST(@ItemsXml AS XML);
    DECLARE @Items TABLE (ProductId INT NOT NULL PRIMARY KEY, Quantity INT NOT NULL);

    INSERT INTO @Items (ProductId, Quantity)
    SELECT ProductId, SUM(Quantity)
    FROM (SELECT t.i.value('@ProductId', 'int') AS ProductId,
                 t.i.value('@Quantity',  'int') AS Quantity
          FROM @x.nodes('/Items/Item') AS t(i)) s
    GROUP BY ProductId;

    IF NOT EXISTS (SELECT 1 FROM @Items)
        THROW 50003, 'Add at least one item to the requisition.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Quantity < 1)
        THROW 50004, 'Every quantity must be at least 1.', 1;
    IF EXISTS (SELECT 1 FROM @Items i LEFT JOIN dbo.Products p ON p.ProductId = i.ProductId WHERE p.ProductId IS NULL)
        THROW 50005, 'One of the selected products no longer exists.', 1;

    BEGIN TRAN;

        -- reference number: REQ-yyyyMMdd-0001, 0002 ...
        DECLARE @Prefix NVARCHAR(30) = N'REQ-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
        DECLARE @Next   INT = (SELECT COUNT(*) FROM dbo.Requisitions WITH (UPDLOCK, HOLDLOCK)
                               WHERE RefNo LIKE @Prefix + N'%') + 1;
        DECLARE @RefNo  NVARCHAR(30) = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

        INSERT INTO dbo.Requisitions (RefNo, RequestedById, Branch, DateCreated, [Status], Remarks)
        VALUES (@RefNo, @UserId, @Branch, GETDATE(), N'Pending', NULLIF(LTRIM(RTRIM(@Remarks)), N''));

        DECLARE @Id INT = SCOPE_IDENTITY();

        INSERT INTO dbo.RequisitionItems (RequisitionId, ProductId, Quantity)
        SELECT @Id, ProductId, Quantity FROM @Items;

    COMMIT;

    SELECT @RefNo AS RefNo;
END
GO
/* ---------------------------------------------------------------
   CATALOG
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetBrands
AS
BEGIN
    SET NOCOUNT ON;
    SELECT BrandId, BrandName FROM dbo.Brands ORDER BY BrandName;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_GetCatalog
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.ProductId,
           b.BrandId,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           p.Price,
           p.StockQty    AS Stock,
           p.ReorderLevel
    FROM dbo.Products p
    JOIN dbo.Brands b ON b.BrandId = p.BrandId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* ---------------------------------------------------------------
   BANNER COUNTS (returned with RETURN so C# reads them as an int)
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetPendingCount
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @n INT = (SELECT COUNT(*) FROM dbo.Requisitions WHERE [Status] = N'Pending');
    RETURN @n;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_GetRejectedCount
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @n INT = (SELECT COUNT(*) FROM dbo.Requisitions WHERE RequestedById = @UserId AND [Status] = N'Rejected');
    RETURN @n;
END
GO
/* ---------------------------------------------------------------
   DATA FOR RE-OPENING A REQUISITION (revise)
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetRequisitionHeader
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT RefNo, Remarks, [Status] FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_GetRequisitionLines
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           i.Quantity,
           p.StockQty    AS Available
    FROM dbo.RequisitionItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE i.RequisitionId = @RequisitionId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* ---------------------------------------------------------------
   LISTS FOR THE MAIN SCREEN
   Cashiers only see their own requisitions (enforced here, not in C#).
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetRequisitions
    @ViewerId INT,
    @Status   NVARCHAR(20) = NULL      -- NULL or 'All' = every status
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @OnlyMine BIT =
        CASE WHEN EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @ViewerId AND [Role] = N'Cashier')
             THEN 1 ELSE 0 END;

    SELECT r.RequisitionId,
           r.RefNo,
           r.DateCreated,
           r.RequestedById,
           u.FullName          AS RequestedBy,
           r.Branch,
           r.[Status],
           ISNULL(t.Lines, 0)  AS Lines,
           ISNULL(t.Qty, 0)    AS TotalQty,
           rv.FullName         AS ReviewedBy,
           r.Remarks,
           r.RejectReason,
           r.StockCheck
    FROM dbo.Requisitions r
    JOIN dbo.AppUsers u       ON u.UserId  = r.RequestedById
    LEFT JOIN dbo.AppUsers rv ON rv.UserId = r.ReviewedById
    LEFT JOIN (SELECT RequisitionId, COUNT(*) AS Lines, SUM(Quantity) AS Qty
               FROM dbo.RequisitionItems GROUP BY RequisitionId) t
           ON t.RequisitionId = r.RequisitionId
    WHERE (@OnlyMine = 0 OR r.RequestedById = @ViewerId)
      AND (@Status IS NULL OR @Status = N'All' OR r.[Status] = @Status)
    ORDER BY r.DateCreated DESC, r.RequisitionId DESC;
END
GO
/* Items of one requisition with their decision (for the review window) */
CREATE OR ALTER PROCEDURE dbo.usp_GetReviewLines
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT i.ItemId AS RequisitionItemId,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           i.Quantity,
           p.StockQty    AS Available,
           i.ItemStatus,
           ISNULL(i.ItemRejectReason, N'') AS ItemRejectReason
    FROM dbo.RequisitionItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE i.RequisitionId = @RequisitionId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_GetRevisionLines
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.ProductId,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           p.StockQty    AS Stock,
           i.Quantity
    FROM dbo.RequisitionItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE i.RequisitionId = @RequisitionId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_GetUserForLogin
    @Username NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT UserId, Username, PasswordHash, FullName, [Role], Branch
    FROM dbo.AppUsers
    WHERE Username = @Username;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_NotCountUnread
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT COUNT(*)
    FROM dbo.Notifications n
    JOIN dbo.AppUsers u ON u.UserId = @UserId
    WHERE (n.ToUserId = @UserId OR (n.ToUserId IS NULL AND n.ToRole = u.[Role]))
      AND NOT EXISTS (SELECT 1 FROM dbo.NotificationReads r WHERE r.NotificationId = n.NotificationId AND r.UserId = @UserId);
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_NotGetMine
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (100) n.NotificationId, n.[Message], n.CreatedOn,
           CAST(CASE WHEN r.UserId IS NULL THEN 0 ELSE 1 END AS BIT) AS IsRead
    FROM dbo.Notifications n
    JOIN dbo.AppUsers u ON u.UserId = @UserId
    LEFT JOIN dbo.NotificationReads r ON r.NotificationId = n.NotificationId AND r.UserId = @UserId
    WHERE n.ToUserId = @UserId OR (n.ToUserId IS NULL AND n.ToRole = u.[Role])
    ORDER BY n.NotificationId DESC;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_NotMarkAllRead
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.NotificationReads (NotificationId, UserId)
    SELECT n.NotificationId, @UserId
    FROM dbo.Notifications n
    JOIN dbo.AppUsers u ON u.UserId = @UserId
    WHERE (n.ToUserId = @UserId OR (n.ToUserId IS NULL AND n.ToRole = u.[Role]))
      AND NOT EXISTS (SELECT 1 FROM dbo.NotificationReads r WHERE r.NotificationId = n.NotificationId AND r.UserId = @UserId);
END
GO
/* Whole-request reject (old behaviour) - now also marks every item rejected */
CREATE OR ALTER PROCEDURE dbo.usp_RejectRequisition
    @RequisitionId INT,
    @HeadId        INT,
    @Reason        NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @HeadId AND [Role] = N'Head')
        THROW 50020, 'Only the head can approve or reject requisitions.', 1;
    IF @Reason IS NULL OR LTRIM(RTRIM(@Reason)) = N''
        THROW 50022, 'A reason is required when rejecting a requisition.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId)
        THROW 50010, 'Requisition not found.', 1;

    BEGIN TRAN;

    UPDATE dbo.Requisitions
    SET [Status] = N'Rejected', ReviewedById = @HeadId, DateReviewed = GETDATE(),
        RejectReason = LTRIM(RTRIM(@Reason))
    WHERE RequisitionId = @RequisitionId AND [Status] = N'Pending';

    IF @@ROWCOUNT = 0
        THROW 50021, 'This requisition is no longer pending.', 1;

    UPDATE dbo.RequisitionItems SET ItemStatus = N'Rejected', ItemRejectReason = LTRIM(RTRIM(@Reason))
    WHERE RequisitionId = @RequisitionId;

    COMMIT;
END
GO
/* The Head saves the decision for every item of a pending requisition. Head only.
   @Decisions is XML text: <items><d i="ItemId" s="Approved|Rejected" r="reason"/>...</items>
   A rejected item needs a reason. Returns one row: RefNo, Status, ApprovedCount, RejectedCount, ShortCount. */
CREATE OR ALTER PROCEDURE dbo.usp_ReviewRequisition
    @RequisitionId INT,
    @HeadId        INT,
    @Decisions     NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @HeadId AND [Role] = N'Head')
        THROW 50020, 'Only the head can approve or reject requisitions.', 1;

    DECLARE @Status NVARCHAR(20), @RefNo NVARCHAR(30);
    SELECT @Status = [Status], @RefNo = RefNo FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId;

    IF @RefNo IS NULL
        THROW 50010, 'Requisition not found.', 1;
    IF @Status <> N'Pending'
        THROW 50021, 'This requisition is no longer pending.', 1;

    DECLARE @d TABLE (ItemId INT NOT NULL PRIMARY KEY, Decision NVARCHAR(20) NOT NULL, Reason NVARCHAR(200) NULL);
    DECLARE @x XML = CAST(@Decisions AS XML);

    INSERT INTO @d (ItemId, Decision, Reason)
    SELECT n.value('@i', 'int'),
           n.value('@s', 'nvarchar(20)'),
           NULLIF(LTRIM(RTRIM(n.value('@r', 'nvarchar(200)'))), N'')
    FROM @x.nodes('/items/d') AS t(n);

    IF EXISTS (SELECT 1 FROM @d WHERE Decision NOT IN (N'Approved', N'Rejected'))
        THROW 50041, 'Each item must be approved or rejected.', 1;
    IF EXISTS (SELECT 1 FROM @d x WHERE NOT EXISTS (SELECT 1 FROM dbo.RequisitionItems ri
                                                    WHERE ri.ItemId = x.ItemId AND ri.RequisitionId = @RequisitionId))
        THROW 50042, 'An item does not belong to this requisition.', 1;
    IF EXISTS (SELECT 1 FROM dbo.RequisitionItems ri
               WHERE ri.RequisitionId = @RequisitionId
                 AND NOT EXISTS (SELECT 1 FROM @d x WHERE x.ItemId = ri.ItemId))
        THROW 50040, 'Decide every item of the requisition (approve or reject each one).', 1;
    IF EXISTS (SELECT 1 FROM @d WHERE Decision = N'Rejected' AND Reason IS NULL)
        THROW 50022, 'A reason is required for every rejected item.', 1;

    BEGIN TRAN;

    UPDATE ri
    SET ri.ItemStatus = x.Decision,
        ri.ItemRejectReason = CASE WHEN x.Decision = N'Rejected' THEN x.Reason ELSE NULL END
    FROM dbo.RequisitionItems ri
    JOIN @d x ON x.ItemId = ri.ItemId;

    DECLARE @Approved INT = (SELECT COUNT(*) FROM @d WHERE Decision = N'Approved');
    DECLARE @Rejected INT = (SELECT COUNT(*) FROM @d WHERE Decision = N'Rejected');
    DECLARE @Short INT =
        (SELECT COUNT(*)
         FROM dbo.RequisitionItems ri
         JOIN dbo.Products p ON p.ProductId = ri.ProductId
         WHERE ri.RequisitionId = @RequisitionId AND ri.ItemStatus = N'Approved' AND p.StockQty < ri.Quantity);

    DECLARE @NewStatus NVARCHAR(20) = CASE WHEN @Approved > 0 THEN N'Approved' ELSE N'Rejected' END;

    -- one line for the requester: "SKU: reason; SKU: reason"
    DECLARE @Reasons NVARCHAR(MAX) =
        STUFF((SELECT N'; ' + p.Sku + N': ' + x.Reason
               FROM @d x
               JOIN dbo.RequisitionItems ri ON ri.ItemId = x.ItemId
               JOIN dbo.Products p ON p.ProductId = ri.ProductId
               WHERE x.Decision = N'Rejected'
               ORDER BY p.Sku
               FOR XML PATH(N''), TYPE).value('.', 'nvarchar(max)'), 1, 2, N'');

    DECLARE @Check NVARCHAR(200) =
        CASE WHEN @Approved = 0 THEN NULL
             WHEN @Short = 0 THEN N'Stock sufficient for all approved items'
             ELSE CAST(@Short AS NVARCHAR(10)) + N' approved item(s) short on stock - purchase needed' END;
    IF @Approved > 0 AND @Rejected > 0
        SET @Check = LEFT(@Check + N' | ' + CAST(@Rejected AS NVARCHAR(10)) + N' item(s) rejected', 200);

    UPDATE dbo.Requisitions
    SET [Status] = @NewStatus,
        ReviewedById = @HeadId,
        DateReviewed = GETDATE(),
        RejectReason = LEFT(@Reasons, 200),
        StockCheck = @Check
    WHERE RequisitionId = @RequisitionId AND [Status] = N'Pending';

    IF @@ROWCOUNT = 0
        THROW 50021, 'This requisition is no longer pending.', 1;

    COMMIT;

    -- Once approved, reserve the free stock of the approved lines and open a purchase requisition
    -- for the shortage. The Manager can reserve again later for stock that arrives after this.
    IF @NewStatus = N'Approved'
       AND OBJECT_ID(N'dbo.usp_IssReserveCore') IS NOT NULL
       AND OBJECT_ID(N'dbo.usp_PurEnsurePR') IS NOT NULL
    BEGIN
        DECLARE @ResQty INT, @ShortLines INT;
        EXEC dbo.usp_IssReserveCore @RequisitionId, @ResQty OUTPUT, @ShortLines OUTPUT;
        EXEC dbo.usp_PurEnsurePR @RequisitionId;
    END

    SELECT @RefNo AS RefNo, @NewStatus AS [Status], @Approved AS ApprovedCount,
           @Rejected AS RejectedCount, @Short AS ShortCount;
END
GO
/* ---------------------------------------------------------------
   REVISE REQUISITION (requester only; Pending or Rejected -> back to Pending)
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_ReviseRequisition
    @RequisitionId INT,
    @UserId        INT,
    @Remarks       NVARCHAR(200) = NULL,
    @ItemsXml      NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Owner INT, @Status NVARCHAR(20);
    SELECT @Owner = RequestedById, @Status = [Status]
    FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId;

    IF @Owner IS NULL
        THROW 50010, 'Requisition not found.', 1;
    IF @Owner <> @UserId
        THROW 50011, 'Only the requester can revise this requisition.', 1;
    IF @Status NOT IN (N'Pending', N'Rejected')
        THROW 50012, 'Only pending or rejected requisitions can be revised.', 1;

    DECLARE @x XML = CAST(@ItemsXml AS XML);
    DECLARE @Items TABLE (ProductId INT NOT NULL PRIMARY KEY, Quantity INT NOT NULL);

    INSERT INTO @Items (ProductId, Quantity)
    SELECT ProductId, SUM(Quantity)
    FROM (SELECT t.i.value('@ProductId', 'int') AS ProductId,
                 t.i.value('@Quantity',  'int') AS Quantity
          FROM @x.nodes('/Items/Item') AS t(i)) s
    GROUP BY ProductId;

    IF NOT EXISTS (SELECT 1 FROM @Items)
        THROW 50003, 'Add at least one item to the requisition.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Quantity < 1)
        THROW 50004, 'Every quantity must be at least 1.', 1;
    IF EXISTS (SELECT 1 FROM @Items i LEFT JOIN dbo.Products p ON p.ProductId = i.ProductId WHERE p.ProductId IS NULL)
        THROW 50005, 'One of the selected products no longer exists.', 1;

    BEGIN TRAN;

        DELETE FROM dbo.RequisitionItems WHERE RequisitionId = @RequisitionId;

        INSERT INTO dbo.RequisitionItems (RequisitionId, ProductId, Quantity)
        SELECT @RequisitionId, ProductId, Quantity FROM @Items;

        UPDATE dbo.Requisitions
        SET [Status]     = N'Pending',
            Remarks      = NULLIF(LTRIM(RTRIM(@Remarks)), N''),
            RejectReason = NULL,
            ReviewedById = NULL,
            DateReviewed = NULL,
            StockCheck   = NULL
        WHERE RequisitionId = @RequisitionId;

    COMMIT;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SetPasswordHash
    @UserId INT, @PasswordHash NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.AppUsers SET PasswordHash = @PasswordHash WHERE UserId = @UserId;
END
GO
