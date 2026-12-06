/* 03 Purchasing. Run after 02_Inventory.sql. Safe to run again. Does not receive goods into stock. */
USE SolemateKicksDB;
GO
IF OBJECT_ID(N'dbo.Suppliers', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Suppliers (
        SupplierId    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Suppliers PRIMARY KEY,
        SupplierName  NVARCHAR(100) NOT NULL CONSTRAINT UQ_Suppliers_Name UNIQUE,
        ContactPerson NVARCHAR(100) NULL,
        Phone         NVARCHAR(30) NULL,
        Email         NVARCHAR(100) NULL,
        [Address]     NVARCHAR(200) NOT NULL CONSTRAINT DF_Suppliers_Address DEFAULT N'',
        IsActive      BIT NOT NULL CONSTRAINT DF_Suppliers_Active DEFAULT 1,
        DateCreated   DATETIME NOT NULL CONSTRAINT DF_Suppliers_Date DEFAULT GETDATE(),
        Country       NVARCHAR(50) NULL,
        PaymentTerms  NVARCHAR(100) NULL,
        LeadTimeDays  INT NULL
    );
END
GO
IF OBJECT_ID(N'dbo.SupplierPrices', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.SupplierPrices (
        SupplierId INT NOT NULL CONSTRAINT FK_SupPrices_Supplier REFERENCES dbo.Suppliers(SupplierId),
        ProductId  INT NOT NULL CONSTRAINT FK_SupPrices_Product REFERENCES dbo.Products(ProductId),
        UnitCost   DECIMAL(12,2) NOT NULL CONSTRAINT CK_SupPrices_Cost CHECK (UnitCost > 0),
        QuotedDate DATETIME NOT NULL CONSTRAINT DF_SupPrices_Date DEFAULT GETDATE(),
        QuotedById INT NULL,
        CONSTRAINT PK_SupplierPrices PRIMARY KEY (SupplierId, ProductId)
    );
END
GO
IF OBJECT_ID(N'dbo.PurchaseRequisitions', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.PurchaseRequisitions (
        PrId          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseRequisitions PRIMARY KEY,
        PrNo          NVARCHAR(30) NOT NULL CONSTRAINT UQ_PurchaseRequisitions_No UNIQUE,
        RequisitionId INT NOT NULL CONSTRAINT FK_PR_Requisition REFERENCES dbo.Requisitions(RequisitionId),
        [Status]      NVARCHAR(20) NOT NULL CONSTRAINT DF_PR_Status DEFAULT N'Pending'
                      CONSTRAINT CK_PR_Status CHECK ([Status] IN (N'Pending', N'Approved', N'Held', N'Ordered', N'Cancelled')),
        DateCreated   DATETIME NOT NULL CONSTRAINT DF_PR_Date DEFAULT GETDATE(),
        ReviewedById  INT NULL CONSTRAINT FK_PR_Reviewer REFERENCES dbo.AppUsers(UserId),
        DateReviewed  DATETIME NULL,
        ReviewNote    NVARCHAR(200) NULL
    );
END
GO
IF OBJECT_ID(N'dbo.PurchaseRequisitionItems', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.PurchaseRequisitionItems (
        Id                INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseRequisitionItems PRIMARY KEY,
        PrId              INT NOT NULL CONSTRAINT FK_PRItems_PR REFERENCES dbo.PurchaseRequisitions(PrId) ON DELETE CASCADE,
        RequisitionItemId INT NOT NULL,
        ProductId         INT NOT NULL CONSTRAINT FK_PRItems_Product REFERENCES dbo.Products(ProductId),
        RequestedQty      INT NOT NULL,
        FreeQty           INT NOT NULL,
        ShortQty          INT NOT NULL CONSTRAINT CK_PRItems_Short CHECK (ShortQty >= 1)
    );
END
GO
IF OBJECT_ID(N'dbo.PurchaseOrders', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.PurchaseOrders (
        PurchaseOrderId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseOrders PRIMARY KEY,
        PoNo            NVARCHAR(30) NOT NULL CONSTRAINT UQ_PurchaseOrders_PoNo UNIQUE,
        RequisitionId   INT NULL CONSTRAINT FK_PO_Req REFERENCES dbo.Requisitions(RequisitionId),
        Supplier        NVARCHAR(100) NOT NULL,
        SupplierId      INT NULL CONSTRAINT FK_PO_Supplier REFERENCES dbo.Suppliers(SupplierId),
        CreatedById     INT NOT NULL CONSTRAINT FK_PO_CreatedBy REFERENCES dbo.AppUsers(UserId),
        DateCreated     DATETIME NOT NULL CONSTRAINT DF_PO_Date DEFAULT GETDATE(),
        [Status]        NVARCHAR(20) NOT NULL CONSTRAINT DF_PO_Status DEFAULT N'Ordered'
                        CONSTRAINT CK_PO_Status CHECK ([Status] IN (N'PendingApproval', N'Approved', N'Rejected', N'Ordered', N'Received', N'Cancelled')),
        DateReceived    DATETIME NULL,
        ReceivedById    INT NULL CONSTRAINT FK_PO_ReceivedBy REFERENCES dbo.AppUsers(UserId),
        PaymentTerms    NVARCHAR(100) NULL,
        DateSent        DATETIME NULL,
        ExpectedDate    DATE NULL,
        PrId            INT NULL,
        ReviewedById    INT NULL,
        DateReviewed    DATETIME NULL,
        ReviewNote      NVARCHAR(200) NULL
    );
END
GO
-- FIX: usp_PurMarkSent writes SentById, but the table never had this column
IF COL_LENGTH(N'dbo.PurchaseOrders', N'SentById') IS NULL
    ALTER TABLE dbo.PurchaseOrders
        ADD SentById INT NULL CONSTRAINT FK_PO_SentBy REFERENCES dbo.AppUsers(UserId);
GO
IF OBJECT_ID(N'dbo.PurchaseOrderItems', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.PurchaseOrderItems (
        ItemId            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseOrderItems PRIMARY KEY,
        PurchaseOrderId   INT NOT NULL CONSTRAINT FK_POItems_PO REFERENCES dbo.PurchaseOrders(PurchaseOrderId) ON DELETE CASCADE,
        ProductId         INT NOT NULL CONSTRAINT FK_POItems_Product REFERENCES dbo.Products(ProductId),
        Quantity          INT NOT NULL CONSTRAINT CK_POItems_Qty CHECK (Quantity >= 1),
        UnitCost          DECIMAL(12,2) NOT NULL,
        RequisitionItemId INT NULL
    );
END
GO
DECLARE @col sysname =
    CASE WHEN COL_LENGTH(N'dbo.Products', N'ProductName') IS NOT NULL THEN N'ProductName'
         WHEN COL_LENGTH(N'dbo.Products', N'Name')        IS NOT NULL THEN N'Name'
         WHEN COL_LENGTH(N'dbo.Products', N'Description') IS NOT NULL THEN N'Description'
    END;
DECLARE @expr NVARCHAR(200) = CASE WHEN @col IS NULL THEN N'CAST(ProductId AS NVARCHAR(20))' ELSE QUOTENAME(@col) END;
DECLARE @sql NVARCHAR(MAX) =
    N'CREATE OR ALTER VIEW dbo.vw_PurProducts AS SELECT ProductId, CAST(' + @expr + N' AS NVARCHAR(150)) AS ProductName FROM dbo.Products';
EXEC (@sql);
GO
/* Purchasing: only APPROVED items of approved requisitions can be ordered */
CREATE OR ALTER VIEW dbo.vw_PurPendingItems
AS
SELECT ri.ItemId AS RequisitionItemId,
       ri.RequisitionId,
       r.RefNo,
       r.Branch,
       r.DateCreated,
       ri.ProductId,
       p.ProductName,
       ri.Quantity AS RequestedQty,
       CASE
           -- an old PO (made before item selection existed) covered the whole requisition
           WHEN EXISTS (SELECT 1 FROM dbo.PurchaseOrders po
                        WHERE po.RequisitionId = ri.RequisitionId AND po.[Status] <> N'Cancelled'
                          AND NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrderItems x
                                          WHERE x.PurchaseOrderId = po.PurchaseOrderId AND x.RequisitionItemId IS NOT NULL))
               THEN ri.Quantity
           ELSE ISNULL((SELECT SUM(x.Quantity)
                        FROM dbo.PurchaseOrderItems x
                        JOIN dbo.PurchaseOrders po ON po.PurchaseOrderId = x.PurchaseOrderId
                        WHERE x.RequisitionItemId = ri.ItemId AND po.[Status] <> N'Cancelled'), 0)
       END AS OrderedQty,
       pr.Price AS UnitPrice
FROM dbo.RequisitionItems ri
JOIN dbo.Requisitions r ON r.RequisitionId = ri.RequisitionId AND r.[Status] = N'Approved'
JOIN dbo.vw_PurProducts p ON p.ProductId = ri.ProductId
JOIN dbo.Products pr ON pr.ProductId = ri.ProductId
WHERE ri.ItemStatus = N'Approved';
GO
/* ---------- quotation comparison per purchase requisition: one row per supplier ---------- */
CREATE OR ALTER VIEW dbo.vw_PurPrQuote
AS
SELECT pr.PrId, s.SupplierId,
       COUNT(DISTINCT sp.ProductId) AS Quoted,
       COUNT(DISTINCT pi.Id)        AS Needed,
       CAST(ISNULL(SUM(sp.UnitCost * pi.ShortQty), 0) AS DECIMAL(12,2)) AS Total
FROM dbo.PurchaseRequisitions pr
CROSS JOIN dbo.Suppliers s
LEFT JOIN dbo.PurchaseRequisitionItems pi ON pi.PrId = pr.PrId
LEFT JOIN dbo.SupplierPrices sp ON sp.SupplierId = s.SupplierId AND sp.ProductId = pi.ProductId
WHERE s.IsActive = 1
GROUP BY pr.PrId, s.SupplierId;
GO
/* Items of the APPROVED purchase requisition of a requisition (same columns as fn_PurShortage) */
CREATE OR ALTER FUNCTION dbo.fn_PurPrItems (@RequisitionId INT)
RETURNS TABLE
AS
RETURN
    SELECT i.ProductId, i.RequestedQty AS Requested, i.FreeQty AS FreeStock, i.ShortQty AS Shortage
    FROM dbo.PurchaseRequisitions pr
    JOIN dbo.PurchaseRequisitionItems i ON i.PrId = pr.PrId
    WHERE pr.RequisitionId = @RequisitionId AND pr.[Status] = N'Approved';
GO
/* ---------------------------------------------------------------
   4. SHORTAGE = what must really be bought for a requisition
      need  = requested - already issued - already reserved
      free  = stock - reserved (never below 0)
      shortage = need - free (never below 0)
   --------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_PurShortage (@RequisitionId INT)
RETURNS TABLE
AS
RETURN
    SELECT i.ProductId, i.Quantity AS Requested, x.Free AS FreeStock,
           CASE WHEN x.Need > x.Free THEN x.Need - x.Free ELSE 0 END AS Shortage
    FROM dbo.RequisitionItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    CROSS APPLY (SELECT i.Quantity - i.IssuedQty - i.ReservedQty AS Need,
                        CASE WHEN p.StockQty - p.ReservedQty > 0 THEN p.StockQty - p.ReservedQty ELSE 0 END AS Free) x
    WHERE i.RequisitionId = @RequisitionId;
GO
CREATE OR ALTER TRIGGER dbo.trg_PurchaseOrders_Notify ON dbo.PurchaseOrders AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    -- PO sent to the supplier -> warehouse / manager expect the delivery
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT x.ToRole, NULL, N'Purchase order ' + i.PoNo + N' was sent to ' + i.Supplier + N'. Delivery expected on '
           + ISNULL(CONVERT(NVARCHAR(12), i.ExpectedDate, 107), N'a date to be confirmed') + N'.'
    FROM inserted i JOIN deleted d ON d.PurchaseOrderId = i.PurchaseOrderId
    CROSS JOIN (VALUES (N'Manager')) x (ToRole)
    WHERE i.[Status] = N'Ordered' AND d.[Status] <> N'Ordered';
END
GO
/* ---------------------------------------------------------------
   5. NOTIFICATIONS
   --------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_PurchaseRequisitions_Notify ON dbo.PurchaseRequisitions AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- new purchase requisition -> the Head checks the budget
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT N'Head', NULL, N'Purchase requisition ' + i.PrNo + N' (shortage of ' + r.RefNo + N') is waiting for your budget approval.'
    FROM inserted i
    JOIN dbo.Requisitions r ON r.RequisitionId = i.RequisitionId
    LEFT JOIN deleted d ON d.PrId = i.PrId
    WHERE i.[Status] = N'Pending' AND d.PrId IS NULL;

    -- budget approved -> the purchasing officer gets the quotations and creates the PO
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT N'Manager', NULL, N'Purchase requisition ' + i.PrNo + N' was approved by the Head. Compare the supplier quotations and create the purchase order.'
    FROM inserted i JOIN deleted d ON d.PrId = i.PrId
    WHERE i.[Status] = N'Approved' AND d.[Status] <> N'Approved';

    -- not approved -> the department is told that the request is held / to be revised
    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT x.ToRole, NULL, N'Purchase requisition ' + i.PrNo + N' was HELD by the Head. Reason: ' + ISNULL(i.ReviewNote, N'-')
    FROM inserted i JOIN deleted d ON d.PrId = i.PrId
    CROSS JOIN (VALUES (N'Manager')) x (ToRole)
    WHERE i.[Status] = N'Held' AND d.[Status] <> N'Held';

    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT NULL, r.RequestedById, N'The purchase for your requisition ' + r.RefNo + N' was held by the Head. Reason: ' + ISNULL(i.ReviewNote, N'-')
    FROM inserted i JOIN deleted d ON d.PrId = i.PrId
    JOIN dbo.Requisitions r ON r.RequisitionId = i.RequisitionId
    WHERE i.[Status] = N'Held' AND d.[Status] <> N'Held';
END
GO
/* Approved requisitions that still have something to issue (approved items only) */
CREATE OR ALTER PROCEDURE dbo.usp_IssGetRequisitions
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.RequisitionId, r.RefNo, r.Branch, r.DateCreated, u.FullName AS RequestedBy,
           SUM(i.Quantity) AS Requested, SUM(i.ReservedQty) AS Reserved, SUM(i.IssuedQty) AS Issued
    FROM dbo.Requisitions r
    JOIN dbo.AppUsers u ON u.UserId = r.RequestedById
    JOIN dbo.RequisitionItems i ON i.RequisitionId = r.RequisitionId AND i.ItemStatus = N'Approved'
    WHERE r.[Status] = N'Approved'
    GROUP BY r.RequisitionId, r.RefNo, r.Branch, r.DateCreated, u.FullName
    HAVING SUM(i.Quantity) > SUM(i.IssuedQty)
    ORDER BY r.DateCreated, r.RequisitionId;
END
GO
/* ---------- reserve free pairs, then a purchase requisition for the shortage ---------- */
CREATE OR ALTER PROCEDURE dbo.usp_IssReserve
    @RequisitionId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Manager')
        THROW 52001, 'Only the manager can reserve and issue stock.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId AND [Status] = N'Approved')
        THROW 52002, 'Only approved requisitions can be reserved.', 1;

    DECLARE @T TABLE (ItemId INT PRIMARY KEY, ProductId INT NOT NULL, Take INT NOT NULL);

    BEGIN TRAN;

        INSERT INTO @T (ItemId, ProductId, Take)
        SELECT i.ItemId, i.ProductId,
               CASE WHEN i.Quantity - i.IssuedQty - i.ReservedQty <= 0 OR p.StockQty - p.ReservedQty <= 0 THEN 0
                    WHEN i.Quantity - i.IssuedQty - i.ReservedQty < p.StockQty - p.ReservedQty
                         THEN i.Quantity - i.IssuedQty - i.ReservedQty
                    ELSE p.StockQty - p.ReservedQty END
        FROM dbo.RequisitionItems i
        JOIN dbo.Products p WITH (UPDLOCK, ROWLOCK) ON p.ProductId = i.ProductId
        WHERE i.RequisitionId = @RequisitionId AND i.ItemStatus = N'Approved';

        UPDATE p SET p.ReservedQty = p.ReservedQty + t.Take
        FROM dbo.Products p JOIN @T t ON t.ProductId = p.ProductId WHERE t.Take > 0;

        UPDATE i SET i.ReservedQty = i.ReservedQty + t.Take
        FROM dbo.RequisitionItems i JOIN @T t ON t.ItemId = i.ItemId WHERE t.Take > 0;

    COMMIT;

    -- paper 3.2 step 5: reserve what is available, identify the shortage, create the purchase requisition
    EXEC dbo.usp_PurEnsurePR @RequisitionId;

    SELECT ISNULL((SELECT SUM(Take) FROM @T), 0) AS Reserved,
           (SELECT COUNT(*) FROM dbo.RequisitionItems
            WHERE RequisitionId = @RequisitionId AND ItemStatus = N'Approved'
              AND Quantity - IssuedQty - ReservedQty > 0) AS ShortLines;
END
GO
/* Head: approve (budget) or reject a purchase order */
CREATE OR ALTER PROCEDURE dbo.usp_PurApprove
    @PurchaseOrderId INT, @UserId INT, @Approve BIT, @Note NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50030, N'Only the Head can approve or reject the budget of a purchase order.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE PurchaseOrderId = @PurchaseOrderId AND [Status] = N'PendingApproval')
        THROW 50031, N'Only purchase orders that are waiting for approval can be approved or rejected.', 1;

    SET @Note = NULLIF(LTRIM(RTRIM(ISNULL(@Note, N''))), N'');
    IF @Approve = 0 AND @Note IS NULL
        THROW 50032, N'Enter a reason when rejecting a purchase order.', 1;

    UPDATE dbo.PurchaseOrders
    SET [Status] = CASE WHEN @Approve = 1 THEN N'Approved' ELSE N'Rejected' END,
        ReviewedById = @UserId, DateReviewed = GETDATE(), ReviewNote = @Note
    WHERE PurchaseOrderId = @PurchaseOrderId AND [Status] = N'PendingApproval';
END
GO
/* Head only: cancel a PO that was NOT sent yet. The purchase requisition goes back to Approved so another supplier can be chosen. */
CREATE OR ALTER PROCEDURE dbo.usp_PurCancel
    @PurchaseOrderId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50080, N'Only the Head can cancel a purchase order.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE PurchaseOrderId = @PurchaseOrderId AND [Status] = N'Ordered')
        THROW 50081, N'Only a purchase order with status Ordered can be cancelled.', 1;
    IF EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE PurchaseOrderId = @PurchaseOrderId AND DateSent IS NOT NULL)
        THROW 50082, N'This purchase order was already sent to the supplier and cannot be cancelled here.', 1;

    BEGIN TRAN;
        UPDATE dbo.PurchaseOrders SET [Status] = N'Cancelled' WHERE PurchaseOrderId = @PurchaseOrderId;
        UPDATE dbo.PurchaseRequisitions SET [Status] = N'Approved'
        WHERE PrId = (SELECT PrId FROM dbo.PurchaseOrders WHERE PurchaseOrderId = @PurchaseOrderId) AND [Status] = N'Ordered';
    COMMIT;
END
GO
/* Manager: create the APPROVED purchase order from the budget-approved purchase requisition and the CHOSEN QUOTATION.
   Same flow as script 12, plus: at least two quotations are required; prices and payment terms come from the quotation. */
CREATE OR ALTER PROCEDURE dbo.usp_PurCreateOrder
    @RequisitionId INT,
    @SupplierId    INT,
    @UserId        INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Supplier NVARCHAR(100);
    SELECT @Supplier = SupplierName FROM dbo.Suppliers WHERE SupplierId = @SupplierId AND IsActive = 1;

    IF @Supplier IS NULL
        THROW 50001, N'Please choose an active supplier.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Manager')
        THROW 50006, N'Only the manager can create a purchase order. The Head approves the budget first.', 1;

    DECLARE @PrId INT, @PrReviewer INT, @PrDate DATETIME;
    SELECT @PrId = PrId, @PrReviewer = ReviewedById, @PrDate = DateReviewed
    FROM dbo.PurchaseRequisitions
    WHERE RequisitionId = @RequisitionId AND [Status] = N'Approved';

    IF @PrId IS NULL
        THROW 50053, N'This requisition has no purchase requisition approved by the Head yet.', 1;
    IF EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE RequisitionId = @RequisitionId
               AND [Status] IN (N'PendingApproval', N'Approved', N'Ordered'))
        THROW 50003, N'This requisition already has an active purchase order.', 1;
    IF (SELECT COUNT(*) FROM dbo.Quotations WHERE RequisitionId = @RequisitionId) < 2
        THROW 50066, N'Get quotations from at least two suppliers (the UK and Vietnam suppliers) before creating the purchase order.', 1;

    DECLARE @QuotationId INT, @Terms NVARCHAR(100);
    SELECT @QuotationId = QuotationId, @Terms = PaymentTerms
    FROM dbo.Quotations WHERE RequisitionId = @RequisitionId AND SupplierId = @SupplierId;

    IF @QuotationId IS NULL
        THROW 50067, N'This supplier has no quotation for the requisition.', 1;

    IF EXISTS (SELECT 1 FROM dbo.PurchaseRequisitionItems i
               WHERE i.PrId = @PrId
                 AND NOT EXISTS (SELECT 1 FROM dbo.QuotationItems qi WHERE qi.QuotationId = @QuotationId AND qi.ProductId = i.ProductId))
        THROW 50068, N'This quotation does not cover every item to buy. Update the quotation first.', 1;

    BEGIN TRAN;

        DECLARE @Prefix NVARCHAR(30) = N'PO-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
        DECLARE @Next INT = (SELECT COUNT(*) FROM dbo.PurchaseOrders WITH (UPDLOCK, HOLDLOCK) WHERE PoNo LIKE @Prefix + N'%') + 1;
        DECLARE @PoNo NVARCHAR(30) = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

        -- FIX: the column is PrId (there is no PurchaseRequisitionId column)
        INSERT INTO dbo.PurchaseOrders (PoNo, RequisitionId, Supplier, SupplierId, CreatedById, [Status], PaymentTerms,
                                        PrId, ReviewedById, DateReviewed)
        VALUES (@PoNo, @RequisitionId, @Supplier, @SupplierId, @UserId, N'Approved', @Terms, @PrId, @PrReviewer, @PrDate);

        DECLARE @PoId INT = SCOPE_IDENTITY();

        INSERT INTO dbo.PurchaseOrderItems (PurchaseOrderId, ProductId, Quantity, UnitCost)
        SELECT @PoId, i.ProductId, i.ShortQty, qi.UnitPrice
        FROM dbo.PurchaseRequisitionItems i
        JOIN dbo.QuotationItems qi ON qi.QuotationId = @QuotationId AND qi.ProductId = i.ProductId
        WHERE i.PrId = @PrId;

        UPDATE dbo.PurchaseRequisitions SET [Status] = N'Ordered' WHERE PrId = @PrId;

    COMMIT;
    SELECT @PoId;
END
GO
/* Head only: purchase order for the chosen supplier, from an APPROVED purchase requisition.
   Prices and payment terms come from the supplier. Returns the new PurchaseOrderId. */
CREATE OR ALTER PROCEDURE dbo.usp_PurCreateOrderFromPr
    @PrId INT, @SupplierId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50006, N'Only the Head can create a purchase order.', 1;

    DECLARE @ReqId INT;
    SELECT @ReqId = RequisitionId FROM dbo.PurchaseRequisitions WHERE PrId = @PrId AND [Status] = N'Approved';
    IF @ReqId IS NULL
        THROW 50060, N'The purchase requisition must be approved (budget) before a purchase order is created.', 1;

    DECLARE @Supplier NVARCHAR(100), @Terms NVARCHAR(100), @Lead INT;
    SELECT @Supplier = SupplierName, @Terms = NULLIF(PaymentTerms, N''), @Lead = ISNULL(LeadTimeDays, 0)
    FROM dbo.Suppliers WHERE SupplierId = @SupplierId AND IsActive = 1;
    IF @Supplier IS NULL
        THROW 50001, N'Please choose an active supplier.', 1;

    DECLARE @Missing INT =
        (SELECT COUNT(*) FROM dbo.PurchaseRequisitionItems pi
         WHERE pi.PrId = @PrId
           AND NOT EXISTS (SELECT 1 FROM dbo.SupplierPrices sp WHERE sp.SupplierId = @SupplierId AND sp.ProductId = pi.ProductId));
    IF @Missing > 0
        THROW 50061, N'This supplier has no price for some of the items. Add the prices in the SUPPLIERS tab or choose another supplier.', 1;

    BEGIN TRAN;

        DECLARE @seq INT = (SELECT COUNT(*) FROM dbo.PurchaseOrders WITH (UPDLOCK, HOLDLOCK)
                            WHERE CAST(DateCreated AS DATE) = CAST(GETDATE() AS DATE)) + 1;
        DECLARE @PoNo NVARCHAR(30) = N'PO-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-' + RIGHT(N'0000' + CAST(@seq AS NVARCHAR(10)), 4);

        INSERT INTO dbo.PurchaseOrders (PoNo, RequisitionId, Supplier, SupplierId, CreatedById, PaymentTerms, ExpectedDate, PrId)
        VALUES (@PoNo, @ReqId, @Supplier, @SupplierId, @UserId, @Terms, CAST(DATEADD(DAY, @Lead, GETDATE()) AS DATE), @PrId);

        DECLARE @PoId INT = SCOPE_IDENTITY();

        INSERT INTO dbo.PurchaseOrderItems (PurchaseOrderId, ProductId, Quantity, UnitCost, RequisitionItemId)
        SELECT @PoId, pi.ProductId, pi.ShortQty, sp.UnitCost, pi.RequisitionItemId
        FROM dbo.PurchaseRequisitionItems pi
        JOIN dbo.SupplierPrices sp ON sp.SupplierId = @SupplierId AND sp.ProductId = pi.ProductId
        WHERE pi.PrId = @PrId;

        UPDATE dbo.PurchaseRequisitions SET [Status] = N'Ordered' WHERE PrId = @PrId;

    COMMIT;

    SELECT @PoId;
END
GO
/* Creates the purchase requisition for the shortage of an approved requisition (no result set: also used by triggers) */
CREATE OR ALTER PROCEDURE dbo.usp_PurCreatePrCore
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId AND [Status] = N'Approved') RETURN;
    IF EXISTS (SELECT 1 FROM dbo.PurchaseRequisitions WHERE RequisitionId = @RequisitionId
               AND [Status] IN (N'Pending', N'Approved', N'Held')) RETURN;
    IF EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE RequisitionId = @RequisitionId
               AND [Status] IN (N'PendingApproval', N'Approved', N'Ordered')) RETURN;
    IF NOT EXISTS (SELECT 1 FROM dbo.fn_PurShortage(@RequisitionId) WHERE Shortage > 0) RETURN;

    BEGIN TRAN;

        DECLARE @Prefix NVARCHAR(30) = N'PR-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
        DECLARE @Next INT = (SELECT COUNT(*) FROM dbo.PurchaseRequisitions WITH (UPDLOCK, HOLDLOCK) WHERE PrNo LIKE @Prefix + N'%') + 1;
        DECLARE @PrNo NVARCHAR(30) = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

        INSERT INTO dbo.PurchaseRequisitions (PrNo, RequisitionId) VALUES (@PrNo, @RequisitionId);
        DECLARE @PrId INT = SCOPE_IDENTITY();

        INSERT INTO dbo.PurchaseRequisitionItems (PrId, ProductId, RequestedQty, FreeQty, ShortQty)
        SELECT @PrId, ProductId, Requested, FreeStock, Shortage
        FROM dbo.fn_PurShortage(@RequisitionId) WHERE Shortage > 0;

    COMMIT;
END
GO
/* Head only. @Approve = 1: the budget is approved. @Approve = 0: the purchase is HELD (a reason is required) and the branch is told. */
CREATE OR ALTER PROCEDURE dbo.usp_PurDecidePR
    @PrId INT, @UserId INT, @Approve INT, @Note NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Note = LTRIM(RTRIM(ISNULL(@Note, N'')));

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50050, N'Only the Head can approve or hold a purchase requisition.', 1;

    DECLARE @ReqId INT;
    SELECT @ReqId = RequisitionId FROM dbo.PurchaseRequisitions WHERE PrId = @PrId AND [Status] IN (N'Pending', N'Held');
    IF @ReqId IS NULL
        THROW 50051, N'Only a pending or held purchase requisition can be decided.', 1;

    IF @Approve = 0 AND @Note = N''
        THROW 50052, N'Enter the reason for holding the purchase.', 1;

    BEGIN TRAN;

        UPDATE dbo.PurchaseRequisitions
        SET [Status] = CASE WHEN @Approve = 1 THEN N'Approved' ELSE N'Held' END,
            ReviewedById = @UserId, DateReviewed = GETDATE(), ReviewNote = NULLIF(@Note, N'')
        WHERE PrId = @PrId;

        -- notify the branch: the note appears on the requisition (stock check text)
        IF @Approve = 0
            UPDATE dbo.Requisitions SET StockCheck = LEFT(N'Purchase on hold: ' + @Note, 120) WHERE RequisitionId = @ReqId;

    COMMIT;
END
GO
/* ---------- internal: create / refresh the purchase requisition for the SHORTAGE of one requisition ----------
   shortage = approved quantity - issued - reserved - already on an active purchase order   (paper 3.6: purchase only the shortage) */
CREATE OR ALTER PROCEDURE dbo.usp_PurEnsurePR
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @S TABLE (RequisitionItemId INT PRIMARY KEY, ProductId INT NOT NULL, Requested INT NOT NULL, Reserved INT NOT NULL, Short INT NOT NULL);

    INSERT INTO @S (RequisitionItemId, ProductId, Requested, Reserved, Short)
    SELECT i.ItemId, i.ProductId, i.Quantity, i.ReservedQty + i.IssuedQty,
           i.Quantity - i.IssuedQty - i.ReservedQty
             - ISNULL((SELECT SUM(x.Quantity)
                       FROM dbo.PurchaseOrderItems x
                       JOIN dbo.PurchaseOrders po ON po.PurchaseOrderId = x.PurchaseOrderId
                       WHERE x.RequisitionItemId = i.ItemId AND po.[Status] = N'Ordered'), 0)
    FROM dbo.RequisitionItems i
    JOIN dbo.Requisitions r ON r.RequisitionId = i.RequisitionId AND r.[Status] = N'Approved'
    WHERE i.RequisitionId = @RequisitionId AND i.ItemStatus = N'Approved';

    DELETE FROM @S WHERE Short <= 0;

    DECLARE @PrId INT = (SELECT TOP 1 PrId FROM dbo.PurchaseRequisitions
                         WHERE RequisitionId = @RequisitionId AND [Status] IN (N'Pending', N'Approved', N'Held')
                         ORDER BY PrId DESC);

    BEGIN TRAN;

        IF NOT EXISTS (SELECT 1 FROM @S)
        BEGIN
            -- nothing is short any more (stock arrived, or the shortage is already on a PO)
            IF @PrId IS NOT NULL
                UPDATE dbo.PurchaseRequisitions SET [Status] = N'Cancelled', ReviewNote = N'No shortage left'
                WHERE PrId = @PrId;
        END
        ELSE
        BEGIN
            IF @PrId IS NULL
            BEGIN
                DECLARE @Prefix NVARCHAR(30) = N'PR-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
                DECLARE @Next INT = (SELECT COUNT(*) FROM dbo.PurchaseRequisitions WITH (UPDLOCK, HOLDLOCK) WHERE PrNo LIKE @Prefix + N'%') + 1;
                INSERT INTO dbo.PurchaseRequisitions (PrNo, RequisitionId)
                VALUES (@Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4), @RequisitionId);
                SET @PrId = SCOPE_IDENTITY();
            END
            ELSE
                DELETE FROM dbo.PurchaseRequisitionItems WHERE PrId = @PrId;

            INSERT INTO dbo.PurchaseRequisitionItems (PrId, RequisitionItemId, ProductId, RequestedQty, FreeQty, ShortQty)
            SELECT @PrId, RequisitionItemId, ProductId, Requested, Reserved, Short FROM @S;
        END

    COMMIT;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_PurGetApprovedRequisitions
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.RequisitionId, r.RefNo, r.Branch, r.DateCreated,
           (SELECT COUNT(*) FROM dbo.fn_PurPrItems(r.RequisitionId)) AS ItemCount
    FROM dbo.Requisitions r
    WHERE r.[Status] = N'Approved'
      AND EXISTS (SELECT 1 FROM dbo.PurchaseRequisitions pr WHERE pr.RequisitionId = r.RequisitionId AND pr.[Status] = N'Approved')
      AND NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrders po
                      WHERE po.RequisitionId = r.RequisitionId AND po.[Status] IN (N'PendingApproval', N'Approved', N'Ordered'))
    ORDER BY r.DateCreated;
END
GO
/* Header of one PO, for the written purchase order */
CREATE OR ALTER PROCEDURE dbo.usp_PurGetOrderHeader
    @PurchaseOrderId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT po.PoNo, po.DateCreated, po.Supplier,
           ISNULL(s.[Address], N'') AS SupplierAddress,
           ISNULL(s.Email, N'')     AS SupplierEmail,
           ISNULL(s.Country, N'')   AS SupplierCountry,
           ISNULL(po.PaymentTerms, N'') AS PaymentTerms,
           ISNULL(r.RefNo, N'')     AS RequisitionRef,
           ISNULL(r.Branch, N'')    AS Branch,
           po.[Status],
           CAST(ISNULL((SELECT SUM(Quantity * UnitCost) FROM dbo.PurchaseOrderItems
                        WHERE PurchaseOrderId = po.PurchaseOrderId), 0) AS DECIMAL(12,2)) AS Total
    FROM dbo.PurchaseOrders po
    LEFT JOIN dbo.Suppliers s ON s.SupplierId = po.SupplierId
    LEFT JOIN dbo.Requisitions r ON r.RequisitionId = po.RequisitionId
    WHERE po.PurchaseOrderId = @PurchaseOrderId;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_PurGetOrderItems
    @PurchaseOrderId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.Sku, b.BrandName AS Brand, p.ProductName AS Product, p.Size,
           i.Quantity, i.UnitCost, CAST(i.Quantity * i.UnitCost AS DECIMAL(12,2)) AS LineTotal
    FROM dbo.PurchaseOrderItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE i.PurchaseOrderId = @PurchaseOrderId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* ---------- purchase orders ---------- */
CREATE OR ALTER PROCEDURE dbo.usp_PurGetOrders
AS
BEGIN
    SET NOCOUNT ON;
    SELECT po.PurchaseOrderId, po.PoNo, po.DateCreated, po.Supplier, po.[Status],
           CAST(ISNULL((SELECT SUM(i.Quantity * i.UnitCost) FROM dbo.PurchaseOrderItems i WHERE i.PurchaseOrderId = po.PurchaseOrderId), 0) AS DECIMAL(12,2)) AS Total,
           ISNULL(r.RefNo, N'')          AS RequisitionRef,
           ISNULL(po.PaymentTerms, N'')  AS PaymentTerms,
           po.ExpectedDate,
           ISNULL(pr.ReviewNote, N'')    AS ReviewNote,
           ISNULL(u.FullName, N'')       AS CreatedBy,
           ISNULL(pr.PrNo, N'')          AS PrNo,
           po.DateSent
    FROM dbo.PurchaseOrders po
    LEFT JOIN dbo.PurchaseRequisitions pr ON pr.PrId = po.PrId
    LEFT JOIN dbo.Requisitions r ON r.RequisitionId = ISNULL(pr.RequisitionId, po.RequisitionId)
    LEFT JOIN dbo.AppUsers u ON u.UserId = po.CreatedById
    ORDER BY po.DateCreated DESC, po.PurchaseOrderId DESC;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_PurGetPendingCount
AS
BEGIN
    SET NOCOUNT ON;
    SELECT COUNT(*) FROM dbo.PurchaseRequisitions WHERE [Status] = N'Pending';
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_PurGetPrintHeader
    @PurchaseOrderId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT po.PoNo, po.DateCreated, po.[Status], po.Supplier,
           ISNULL(s.[Address], N'')      AS SupplierAddress,
           ISNULL(s.Email, N'')          AS SupplierEmail,
           ISNULL(s.Country, N'')        AS Country,
           ISNULL(po.PaymentTerms, N'')  AS PaymentTerms,
           po.ExpectedDate,
           ISNULL(u.FullName, N'')       AS CreatedBy,
           ISNULL(a.FullName, N'')       AS ApprovedBy,
           ISNULL(r.RefNo, N'')          AS RequisitionRef,
           ISNULL(r.Branch, N'')         AS DeliverTo,
           CAST(ISNULL((SELECT SUM(i.Quantity * i.UnitCost) FROM dbo.PurchaseOrderItems i WHERE i.PurchaseOrderId = po.PurchaseOrderId), 0) AS DECIMAL(12,2)) AS Total
    FROM dbo.PurchaseOrders po
    LEFT JOIN dbo.Suppliers s ON s.SupplierId = po.SupplierId
    LEFT JOIN dbo.PurchaseRequisitions pr ON pr.PrId = po.PrId
    LEFT JOIN dbo.Requisitions r ON r.RequisitionId = ISNULL(pr.RequisitionId, po.RequisitionId)
    LEFT JOIN dbo.AppUsers u ON u.UserId = po.CreatedById
    LEFT JOIN dbo.AppUsers a ON a.UserId = pr.ReviewedById
    WHERE po.PurchaseOrderId = @PurchaseOrderId;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_PurGetPRItems
    @PrId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.Sku, b.BrandName AS Brand, p.ProductName AS Product, p.Size,
           pi.RequestedQty, pi.FreeQty, pi.ShortQty
    FROM dbo.PurchaseRequisitionItems pi
    JOIN dbo.Products p ON p.ProductId = pi.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE pi.PrId = @PrId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* ---------- purchase requisition lists ---------- */
CREATE OR ALTER PROCEDURE dbo.usp_PurGetPRs
AS
BEGIN
    SET NOCOUNT ON;
    SELECT pr.PrId, pr.PrNo, pr.RequisitionId, r.RefNo AS RequisitionRef, r.Branch, pr.DateCreated, pr.[Status],
           (SELECT COUNT(*) FROM dbo.PurchaseRequisitionItems x WHERE x.PrId = pr.PrId) AS Items,
           ISNULL((SELECT SUM(x.ShortQty) FROM dbo.PurchaseRequisitionItems x WHERE x.PrId = pr.PrId), 0) AS Pairs,
           (SELECT MIN(q.Total) FROM dbo.vw_PurPrQuote q WHERE q.PrId = pr.PrId AND q.Needed > 0 AND q.Quoted = q.Needed) AS EstimatedBudget,
           ISNULL(pr.ReviewNote, N'') AS ReviewNote,
           ISNULL(u.FullName, N'')    AS ReviewedBy
    FROM dbo.PurchaseRequisitions pr
    JOIN dbo.Requisitions r ON r.RequisitionId = pr.RequisitionId
    LEFT JOIN dbo.AppUsers u ON u.UserId = pr.ReviewedById
    ORDER BY CASE pr.[Status] WHEN N'Pending' THEN 0 WHEN N'Approved' THEN 1 WHEN N'Held' THEN 2 ELSE 3 END,
             pr.DateCreated DESC, pr.PrId DESC;
END
GO
/* Quotation comparison for a purchase requisition: complete quotations first, cheapest first */
CREATE OR ALTER PROCEDURE dbo.usp_PurGetQuotes
    @PrId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT s.SupplierId, s.SupplierName,
           ISNULL(s.Country, N'')      AS Country,
           ISNULL(s.PaymentTerms, N'') AS PaymentTerms,
           ISNULL(s.LeadTimeDays, 0)   AS LeadTimeDays,
           q.Quoted, q.Needed, q.Total
    FROM dbo.vw_PurPrQuote q
    JOIN dbo.Suppliers s ON s.SupplierId = q.SupplierId
    WHERE q.PrId = @PrId
    ORDER BY CASE WHEN q.Needed > 0 AND q.Quoted = q.Needed THEN 0 ELSE 1 END,
             CASE WHEN q.Quoted = q.Needed THEN q.Total END,
             q.Quoted DESC, s.SupplierName;
END
GO
/* ---------------------------------------------------------------
   3. PURCHASING PROCEDURES now work from the APPROVED purchase requisition
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_PurGetShortage
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT s.ProductId, p.Sku, b.BrandName AS Brand, p.ProductName AS Product, p.Size,
           s.Requested, s.FreeStock, s.Shortage
    FROM dbo.fn_PurPrItems(@RequisitionId) s
    JOIN dbo.Products p ON p.ProductId = s.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE s.Shortage > 0
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* Record that the written PO was sent to the supplier. Head only. */
CREATE OR ALTER PROCEDURE dbo.usp_PurMarkSent
    @PurchaseOrderId INT,
    @UserId          INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50028, N'Only the Head can send a purchase order to the supplier.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE PurchaseOrderId = @PurchaseOrderId AND [Status] = N'Ordered')
        THROW 50029, N'Only a purchase order with status Ordered can be sent.', 1;

    UPDATE dbo.PurchaseOrders
    SET DateSent = GETDATE(), SentById = @UserId
    WHERE PurchaseOrderId = @PurchaseOrderId;
END
GO
/* Goods are received ONLY through the Delivery module (inspection first). The old shortcut is blocked. */
CREATE OR ALTER PROCEDURE dbo.usp_PurReceiveOrder
    @PurchaseOrderId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50020, N'Purchase orders are received through the DELIVERY module, where the goods are inspected first.', 1;
END
GO
/* Head only: the written PO was sent to the supplier. Records the date and creates the EXPECTED DELIVERY
   (linked to the PO) that the Manager receives and inspects in the Delivery module. */
CREATE OR ALTER PROCEDURE dbo.usp_PurSend
    @PurchaseOrderId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50070, N'Only the Head can send a purchase order to the supplier.', 1;

    DECLARE @PoNo NVARCHAR(30), @Supplier NVARCHAR(100), @SupplierId INT, @ReqId INT, @Sent DATETIME;
    SELECT @PoNo = PoNo, @Supplier = Supplier, @SupplierId = SupplierId, @ReqId = RequisitionId, @Sent = DateSent
    FROM dbo.PurchaseOrders WHERE PurchaseOrderId = @PurchaseOrderId AND [Status] = N'Ordered';

    IF @PoNo IS NULL THROW 50071, N'Only a purchase order with status Ordered can be sent.', 1;
    IF @Sent IS NOT NULL THROW 50072, N'This purchase order was already sent to the supplier.', 1;

    DECLARE @Lead INT = ISNULL((SELECT LeadTimeDays FROM dbo.Suppliers WHERE SupplierId = @SupplierId), 0);
    DECLARE @Expected DATE = CAST(DATEADD(DAY, @Lead, GETDATE()) AS DATE);
    DECLARE @DelRef NVARCHAR(30), @DelId INT;

    BEGIN TRAN;

        UPDATE dbo.PurchaseOrders SET DateSent = GETDATE(), ExpectedDate = @Expected WHERE PurchaseOrderId = @PurchaseOrderId;

        DECLARE @Prefix NVARCHAR(30) = N'DEL-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
        DECLARE @Next INT = (SELECT COUNT(*) FROM dbo.Deliveries WITH (UPDLOCK, HOLDLOCK) WHERE DeliveryRef LIKE @Prefix + N'%') + 1;
        SET @DelRef = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

        INSERT INTO dbo.Deliveries (DeliveryRef, PoRef, SupplierName, RequisitionId, CreatedById)
        VALUES (@DelRef, @PoNo, @Supplier, @ReqId, @UserId);
        SET @DelId = SCOPE_IDENTITY();

        INSERT INTO dbo.DeliveryItems (DeliveryId, ProductId, OrderedQty)
        SELECT @DelId, ProductId, SUM(Quantity)
        FROM dbo.PurchaseOrderItems WHERE PurchaseOrderId = @PurchaseOrderId
        GROUP BY ProductId;

        -- optional columns that a newer Delivery script may have added
        IF COL_LENGTH(N'dbo.Deliveries', N'PurchaseOrderId') IS NOT NULL
            EXEC sp_executesql N'UPDATE dbo.Deliveries SET PurchaseOrderId = @p WHERE DeliveryId = @d',
                 N'@p INT, @d INT', @p = @PurchaseOrderId, @d = @DelId;
        IF COL_LENGTH(N'dbo.Deliveries', N'ExpectedDate') IS NOT NULL
            EXEC sp_executesql N'UPDATE dbo.Deliveries SET ExpectedDate = @e WHERE DeliveryId = @d',
                 N'@e DATE, @d INT', @e = @Expected, @d = @DelId;

    COMMIT;

    SELECT @DelRef AS DeliveryRef, CAST(@Expected AS DATETIME) AS ExpectedDate;
END
GO
/* Quotations of one requisition with their totals (shortage quantities x quoted prices); IsLowest = 1 for the cheapest total */
CREATE OR ALTER PROCEDURE dbo.usp_QuoGetForRequisition
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;

    WITH t AS (
        SELECT q.QuotationId, q.SupplierId, q.PaymentTerms, q.QuotationDate,
               CAST(SUM(f.Shortage * qi.UnitPrice) AS DECIMAL(12,2)) AS Total
        FROM dbo.Quotations q
        JOIN dbo.fn_PurPrItems(@RequisitionId) f ON f.Shortage > 0
        JOIN dbo.QuotationItems qi ON qi.QuotationId = q.QuotationId AND qi.ProductId = f.ProductId
        WHERE q.RequisitionId = @RequisitionId
        GROUP BY q.QuotationId, q.SupplierId, q.PaymentTerms, q.QuotationDate
    )
    SELECT t.QuotationId, t.SupplierId, s.SupplierName, ISNULL(s.Country, N'') AS Country,
           t.PaymentTerms, t.QuotationDate, t.Total,
           CAST(CASE WHEN t.Total = (SELECT MIN(Total) FROM t) THEN 1 ELSE 0 END AS BIT) AS IsLowest
    FROM t
    JOIN dbo.Suppliers s ON s.SupplierId = t.SupplierId
    ORDER BY t.Total, s.SupplierName;
END
GO
/* Items to buy (the shortage) with the price this supplier already quoted for this requisition.
   If there is no quotation yet, the supplier's price list (QUOTATIONS tab) is used as a suggestion; 0 when there is none. */
CREATE OR ALTER PROCEDURE dbo.usp_QuoGetItems
    @RequisitionId INT,
    @SupplierId    INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT f.ProductId,
           CAST(p.Sku + N'  ' + b.BrandName + N' ' + p.ProductName + N' (size ' + CAST(p.Size AS NVARCHAR(10)) + N')' AS NVARCHAR(150)) AS ProductName,
           f.Shortage AS Quantity,
           CAST(ISNULL(qi.UnitPrice, ISNULL(sp.UnitCost, 0)) AS DECIMAL(10,2)) AS UnitPrice
    FROM dbo.fn_PurPrItems(@RequisitionId) f
    JOIN dbo.Products p ON p.ProductId = f.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    LEFT JOIN dbo.Quotations q      ON q.RequisitionId = @RequisitionId AND q.SupplierId = @SupplierId
    LEFT JOIN dbo.QuotationItems qi ON qi.QuotationId = q.QuotationId AND qi.ProductId = f.ProductId
    LEFT JOIN dbo.SupplierPrices sp ON sp.SupplierId = @SupplierId AND sp.ProductId = f.ProductId
    WHERE f.Shortage > 0
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* Add or update the quotation of one supplier for one requisition. Manager (purchasing officer) or Head.
   @Items is XML text: <items><i p="ProductId" u="UnitPrice"/>...</items>. Returns the QuotationId. */
CREATE OR ALTER PROCEDURE dbo.usp_QuoSave
    @RequisitionId INT,
    @SupplierId    INT,
    @PaymentTerms  NVARCHAR(100),
    @Items         NVARCHAR(MAX),
    @UserId        INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @PaymentTerms = LTRIM(RTRIM(ISNULL(@PaymentTerms, N'')));

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] IN (N'Manager', N'Head'))
        THROW 50060, N'Only the Manager or the Head can record supplier quotations.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.fn_PurPrItems(@RequisitionId) WHERE Shortage > 0)
        THROW 50061, N'Quotations can only be recorded for a requisition whose purchase requisition was approved by the Head.', 1;
    IF EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE RequisitionId = @RequisitionId
               AND [Status] IN (N'PendingApproval', N'Approved', N'Ordered', N'Received'))
        THROW 50062, N'This requisition already has a purchase order, so its quotations can no longer be changed.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId AND IsActive = 1)
        THROW 50063, N'Please choose an active supplier.', 1;
    IF @PaymentTerms = N''
        THROW 50064, N'Payment terms are required (for example: 30 days, 50% advance).', 1;

    DECLARE @it TABLE (ProductId INT NOT NULL PRIMARY KEY, UnitPrice DECIMAL(10,2) NOT NULL);
    DECLARE @x XML = CAST(@Items AS XML);

    INSERT INTO @it (ProductId, UnitPrice)
    SELECT n.value('@p', 'int'), n.value('@u', 'decimal(10,2)')
    FROM @x.nodes('/items/i') AS t(n);

    IF EXISTS (SELECT 1 FROM dbo.fn_PurPrItems(@RequisitionId) f
               WHERE f.Shortage > 0
                 AND NOT EXISTS (SELECT 1 FROM @it i WHERE i.ProductId = f.ProductId AND i.UnitPrice > 0))
        THROW 50065, N'Enter a price greater than zero for every item to buy.', 1;

    BEGIN TRAN;

        DECLARE @QuotationId INT =
            (SELECT QuotationId FROM dbo.Quotations WHERE RequisitionId = @RequisitionId AND SupplierId = @SupplierId);

        IF @QuotationId IS NULL
        BEGIN
            INSERT INTO dbo.Quotations (RequisitionId, SupplierId, PaymentTerms, CreatedById)
            VALUES (@RequisitionId, @SupplierId, @PaymentTerms, @UserId);
            SET @QuotationId = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            UPDATE dbo.Quotations
            SET PaymentTerms = @PaymentTerms, QuotationDate = GETDATE(), CreatedById = @UserId
            WHERE QuotationId = @QuotationId;

            DELETE FROM dbo.QuotationItems WHERE QuotationId = @QuotationId;
        END

        INSERT INTO dbo.QuotationItems (QuotationId, ProductId, UnitPrice)
        SELECT @QuotationId, i.ProductId, i.UnitPrice
        FROM @it i
        WHERE i.ProductId IN (SELECT ProductId FROM dbo.fn_PurPrItems(@RequisitionId) WHERE Shortage > 0);

        /* keep the supplier's price list up to date (prices are preserved for future supplier comparison) */
        UPDATE sp SET UnitCost = qi.UnitPrice, QuotedDate = GETDATE()
        FROM dbo.SupplierPrices sp
        JOIN dbo.QuotationItems qi ON qi.ProductId = sp.ProductId
        WHERE sp.SupplierId = @SupplierId AND qi.QuotationId = @QuotationId;

        INSERT INTO dbo.SupplierPrices (SupplierId, ProductId, UnitCost)
        SELECT @SupplierId, qi.ProductId, qi.UnitPrice
        FROM dbo.QuotationItems qi
        WHERE qi.QuotationId = @QuotationId
          AND NOT EXISTS (SELECT 1 FROM dbo.SupplierPrices x WHERE x.SupplierId = @SupplierId AND x.ProductId = qi.ProductId);

    COMMIT;
    SELECT @QuotationId;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SupDelete
    @SupplierId INT,
    @UserId     INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] IN (N'Head', N'Manager'))
        THROW 50014, N'Only the Head or a Manager can delete suppliers.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
        THROW 50013, N'Supplier not found.', 1;

    BEGIN TRY
        DELETE FROM dbo.Suppliers WHERE SupplierId = @SupplierId;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 547   -- foreign key: purchase orders or deliveries use this supplier
            THROW 50015, N'This supplier is used by purchase orders or deliveries, so it cannot be deleted.', 1;
        THROW;
    END CATCH
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SupGetAll
    @ActiveOnly INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT SupplierId,
           SupplierName,
           ISNULL([Address], N'') AS [Address],
           ISNULL(Email, N'')     AS Email,
           ISNULL(Country, N'')   AS Country,
           ISNULL(PaymentTerms, N'') AS PaymentTerms,
           ISNULL(LeadTimeDays, 0)   AS LeadTimeDays
    FROM dbo.Suppliers
    WHERE @ActiveOnly = 0 OR IsActive = 1
    ORDER BY SupplierName;
END
GO
/* Order history of one supplier (kept for future price and supplier comparison) */
CREATE OR ALTER PROCEDURE dbo.usp_SupOrderHistory
    @SupplierId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Name NVARCHAR(100) = (SELECT SupplierName FROM dbo.Suppliers WHERE SupplierId = @SupplierId);

    SELECT po.PurchaseOrderId, po.PoNo, po.DateCreated, po.Supplier, po.[Status],
           CAST(ISNULL(SUM(i.Quantity * i.UnitCost), 0) AS DECIMAL(12,2)) AS Total,
           ISNULL(r.RefNo, N'') AS RequisitionRef,
           ISNULL(po.PaymentTerms, N'') AS PaymentTerms,
           po.DateSent
    FROM dbo.PurchaseOrders po
    LEFT JOIN dbo.PurchaseOrderItems i ON i.PurchaseOrderId = po.PurchaseOrderId
    LEFT JOIN dbo.Requisitions r ON r.RequisitionId = po.RequisitionId
    WHERE po.SupplierId = @SupplierId
       OR (po.SupplierId IS NULL AND po.Supplier = @Name)
    GROUP BY po.PurchaseOrderId, po.PoNo, po.DateCreated, po.Supplier, po.[Status], r.RefNo, po.PaymentTerms, po.DateSent
    ORDER BY po.DateCreated DESC, po.PurchaseOrderId DESC;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SupPriceDelete
    @SupplierId INT, @ProductId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50040, N'Only the Head can change supplier prices.', 1;
    DELETE FROM dbo.SupplierPrices WHERE SupplierId = @SupplierId AND ProductId = @ProductId;
END
GO
/* ---------- supplier price list procedures (used by the QUOTATIONS tab) ----------
   @SupplierId = 0 lists every supplier. The screen's "All suppliers" row sends 0.
   A real supplier id lists only that supplier. */
CREATE OR ALTER PROCEDURE dbo.usp_SupPriceList
    @SupplierId INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT sp.SupplierId, s.SupplierName, sp.ProductId, p.Sku, b.BrandName AS Brand, p.ProductName AS Product, p.Size,
           CAST(p.Price AS DECIMAL(12,2)) AS SellingPrice, sp.UnitCost, sp.QuotedDate
    FROM dbo.SupplierPrices sp
    JOIN dbo.Suppliers s ON s.SupplierId = sp.SupplierId
    JOIN dbo.Products p  ON p.ProductId  = sp.ProductId
    JOIN dbo.Brands b    ON b.BrandId    = p.BrandId
    WHERE @SupplierId = 0 OR sp.SupplierId = @SupplierId
    ORDER BY s.SupplierName, b.BrandName, p.ProductName, p.Size;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SupPriceSave
    @SupplierId INT, @ProductId INT, @UnitCost DECIMAL(12,2), @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Head')
        THROW 50040, N'Only the Head can change supplier prices.', 1;
    IF @UnitCost IS NULL OR @UnitCost <= 0
        THROW 50041, N'The supplier price must be more than 0.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
        THROW 50042, N'Supplier not found.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Products WHERE ProductId = @ProductId)
        THROW 50043, N'Product not found.', 1;

    UPDATE dbo.SupplierPrices SET UnitCost = @UnitCost, QuotedDate = GETDATE(), QuotedById = @UserId
    WHERE SupplierId = @SupplierId AND ProductId = @ProductId;
    IF @@ROWCOUNT = 0
        INSERT INTO dbo.SupplierPrices (SupplierId, ProductId, UnitCost, QuotedById)
        VALUES (@SupplierId, @ProductId, @UnitCost, @UserId);
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SupSave
    @SupplierId   INT,
    @SupplierName NVARCHAR(100),
    @Address      NVARCHAR(200),
    @Email        NVARCHAR(100),
    @UserId       INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @SupplierName = LTRIM(RTRIM(ISNULL(@SupplierName, N'')));
    SET @Address      = LTRIM(RTRIM(ISNULL(@Address, N'')));
    SET @Email        = LTRIM(RTRIM(ISNULL(@Email, N'')));

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] IN (N'Head', N'Manager'))
        THROW 50010, N'Only the Head or a Manager can add or edit suppliers.', 1;

    IF @SupplierName = N''
        THROW 50011, N'Supplier name is required.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierName = @SupplierName AND SupplierId <> @SupplierId)
        THROW 50012, N'A supplier with this name already exists.', 1;

    IF @SupplierId = 0
    BEGIN
        INSERT INTO dbo.Suppliers (SupplierName, [Address], Email)
        VALUES (@SupplierName, @Address, NULLIF(@Email, N''));

        SET @SupplierId = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
            THROW 50013, N'Supplier not found.', 1;

        UPDATE dbo.Suppliers
        SET SupplierName = @SupplierName, [Address] = @Address, Email = NULLIF(@Email, N'')
        WHERE SupplierId = @SupplierId;

        -- keep the supplier name on existing purchase orders up to date
        UPDATE dbo.PurchaseOrders SET Supplier = @SupplierName WHERE SupplierId = @SupplierId;

        -- ...and on existing deliveries, when the Delivery module is installed
        IF OBJECT_ID(N'dbo.Deliveries') IS NOT NULL AND COL_LENGTH(N'dbo.Deliveries', N'SupplierId') IS NOT NULL
            EXEC sp_executesql
                N'UPDATE dbo.Deliveries SET SupplierName = @n WHERE SupplierId = @id',
                N'@n NVARCHAR(100), @id INT',
                @n = @SupplierName, @id = @SupplierId;
    END

    SELECT @SupplierId;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SupSaveTerms
    @SupplierId INT, @Country NVARCHAR(50), @PaymentTerms NVARCHAR(100), @LeadTimeDays INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] IN (N'Head', N'Manager'))
        THROW 50040, N'Only the Head or the Manager can edit supplier terms.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
        THROW 50013, N'Supplier not found.', 1;
    IF @LeadTimeDays < 0 OR @LeadTimeDays > 365
        THROW 50041, N'Lead time must be between 0 and 365 days.', 1;

    UPDATE dbo.Suppliers
    SET Country = NULLIF(LTRIM(RTRIM(@Country)), N''),
        PaymentTerms = NULLIF(LTRIM(RTRIM(@PaymentTerms)), N''),
        LeadTimeDays = NULLIF(@LeadTimeDays, 0)
    WHERE SupplierId = @SupplierId;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_IssReserveCore
    @RequisitionId INT,
    @Reserved      INT OUTPUT,
    @ShortLines    INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Reserved = 0;
    SET @ShortLines = 0;

    IF NOT EXISTS (SELECT 1 FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId AND [Status] = N'Approved')
        RETURN;

    DECLARE @T TABLE (ItemId INT PRIMARY KEY, ProductId INT NOT NULL, Take INT NOT NULL);

    BEGIN TRAN;

        INSERT INTO @T (ItemId, ProductId, Take)
        SELECT i.ItemId, i.ProductId,
               CASE WHEN i.Quantity - i.IssuedQty - i.ReservedQty <= 0 OR p.StockQty - p.ReservedQty <= 0 THEN 0
                    WHEN i.Quantity - i.IssuedQty - i.ReservedQty < p.StockQty - p.ReservedQty
                         THEN i.Quantity - i.IssuedQty - i.ReservedQty
                    ELSE p.StockQty - p.ReservedQty END
        FROM dbo.RequisitionItems i
        JOIN dbo.Products p WITH (UPDLOCK, ROWLOCK) ON p.ProductId = i.ProductId
        WHERE i.RequisitionId = @RequisitionId AND i.ItemStatus = N'Approved';

        UPDATE p SET p.ReservedQty = p.ReservedQty + t.Take
        FROM dbo.Products p JOIN @T t ON t.ProductId = p.ProductId WHERE t.Take > 0;

        UPDATE i SET i.ReservedQty = i.ReservedQty + t.Take
        FROM dbo.RequisitionItems i JOIN @T t ON t.ItemId = i.ItemId WHERE t.Take > 0;

    COMMIT;

    SET @Reserved = ISNULL((SELECT SUM(Take) FROM @T), 0);
    SET @ShortLines = (SELECT COUNT(*) FROM dbo.RequisitionItems AS ri
                       WHERE ri.RequisitionId = @RequisitionId
                         AND ri.ItemStatus = N'Approved'
                         AND ri.Quantity - ri.IssuedQty - ri.ReservedQty > 0);
END
GO
INSERT INTO dbo.Suppliers (SupplierName, [Address], Email)
SELECT v.SupplierName, v.[Address], v.Email
FROM (VALUES
    (N'Olem Shoe Corp', N'800 NW 21st Street, Miami, FL 33127, USA', N'customer.service@olemshoe.com'),
    (N'Dong Hung Industry Joint Stock Company (DHI)', N'667 Dien Bien Phu Street, Ward 22, Binh Thanh District, Ho Chi Minh City, Vietnam', N'contact@donghungfootwear.com'),
    (N'Clarco Shoes (Jinjiang Clarco Footwear Co., Ltd.)', N'7th Floor, Business Bldg No. 234-1, Qiguang East Rd, Handai, Chendai, Jinjiang, Fujian, China', N'sales01@clarco.com')
) AS v (SupplierName, [Address], Email)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Suppliers s WHERE s.SupplierName = v.SupplierName);
GO
UPDATE dbo.Suppliers SET Country = N'USA', PaymentTerms = N'Net 30', LeadTimeDays = 21 WHERE SupplierName = N'Olem Shoe Corp' AND Country IS NULL;
UPDATE dbo.Suppliers SET Country = N'Vietnam', PaymentTerms = N'50% advance, 50% on delivery', LeadTimeDays = 30 WHERE SupplierName LIKE N'Dong Hung%' AND Country IS NULL;
UPDATE dbo.Suppliers SET Country = N'China', PaymentTerms = N'Net 45', LeadTimeDays = 35 WHERE SupplierName LIKE N'Clarco%' AND Country IS NULL;
GO
INSERT INTO dbo.SupplierPrices (SupplierId, ProductId, UnitCost)
SELECT s.SupplierId, p.ProductId,
       CAST(ROUND(p.Price * CASE WHEN s.SupplierName = N'Olem Shoe Corp' THEN 0.58
                                 WHEN s.SupplierName LIKE N'Dong Hung%' THEN 0.52
                                 ELSE 0.55 END, 2) AS DECIMAL(12,2))
FROM dbo.Suppliers s
CROSS JOIN dbo.Products p
WHERE (s.SupplierName = N'Olem Shoe Corp' OR s.SupplierName LIKE N'Dong Hung%' OR s.SupplierName LIKE N'Clarco%')
  AND p.Price > 0
  AND NOT EXISTS (SELECT 1 FROM dbo.SupplierPrices x WHERE x.SupplierId = s.SupplierId AND x.ProductId = p.ProductId);
GO
