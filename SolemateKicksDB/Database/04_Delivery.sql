/* 04 Delivery and release. Run after 03_Purchasing.sql. Safe to run again.
   Issuance slips are not created. Release hands reserved pairs to the branch. */
USE SolemateKicksDB;
GO
IF OBJECT_ID(N'dbo.Deliveries', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Deliveries (
        DeliveryId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Deliveries PRIMARY KEY,
        DeliveryRef     NVARCHAR(30) NOT NULL CONSTRAINT UQ_Deliveries_Ref UNIQUE,
        PoRef           NVARCHAR(30) NULL,
        SupplierName    NVARCHAR(100) NOT NULL,
        SupplierId      INT NULL,
        PurchaseOrderId INT NULL,
        RequisitionId   INT NULL CONSTRAINT FK_Deliveries_Req REFERENCES dbo.Requisitions(RequisitionId),
        ExpectedDate    DATE NULL,
        [Status]        NVARCHAR(20) NOT NULL CONSTRAINT DF_Deliveries_Status DEFAULT N'Expected'
                        CONSTRAINT CK_Deliveries_Status CHECK ([Status] IN (N'Expected', N'Partial', N'Complete', N'Short')),
        DateCreated     DATETIME NOT NULL CONSTRAINT DF_Deliveries_Date DEFAULT GETDATE(),
        CreatedById     INT NOT NULL CONSTRAINT FK_Deliveries_CreatedBy REFERENCES dbo.AppUsers(UserId),
        DateReceived    DATETIME NULL,
        Remarks         NVARCHAR(200) NULL
    );
END
GO
IF OBJECT_ID(N'dbo.DeliveryItems', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DeliveryItems (
        ItemId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DeliveryItems PRIMARY KEY,
        DeliveryId  INT NOT NULL CONSTRAINT FK_DelItems_Delivery REFERENCES dbo.Deliveries(DeliveryId) ON DELETE CASCADE,
        ProductId   INT NOT NULL CONSTRAINT FK_DelItems_Product REFERENCES dbo.Products(ProductId),
        OrderedQty  INT NOT NULL CONSTRAINT CK_DelItems_Ordered CHECK (OrderedQty >= 1),
        AcceptedQty INT NOT NULL CONSTRAINT DF_DelItems_Accepted DEFAULT 0 CONSTRAINT CK_DelItems_Accepted CHECK (AcceptedQty >= 0),
        RejectedQty INT NOT NULL CONSTRAINT DF_DelItems_Rejected DEFAULT 0 CONSTRAINT CK_DelItems_Rejected CHECK (RejectedQty >= 0),
        UnitCost    DECIMAL(10,2) NULL,
        Note        NVARCHAR(200) NULL
    );
END
GO
IF OBJECT_ID(N'dbo.ReceivingReports', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ReceivingReports (
        ReportId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ReceivingReports PRIMARY KEY,
        ReportRef     NVARCHAR(30) NOT NULL CONSTRAINT UQ_ReceivingReports_Ref UNIQUE,
        DeliveryId    INT NOT NULL CONSTRAINT FK_RR_Delivery REFERENCES dbo.Deliveries(DeliveryId),
        DateReceived  DATETIME NOT NULL CONSTRAINT DF_RR_Date DEFAULT GETDATE(),
        ReceivedById  INT NOT NULL CONSTRAINT FK_RR_User REFERENCES dbo.AppUsers(UserId),
        TotalAccepted INT NOT NULL,
        TotalRejected INT NOT NULL,
        Remarks       NVARCHAR(200) NULL
    );
END
GO
IF OBJECT_ID(N'dbo.ReceivingReportItems', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ReceivingReportItems (
        Id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ReceivingReportItems PRIMARY KEY,
        ReportId    INT NOT NULL CONSTRAINT FK_RRItems_Report REFERENCES dbo.ReceivingReports(ReportId) ON DELETE CASCADE,
        ItemId      INT NOT NULL,
        ProductId   INT NOT NULL CONSTRAINT FK_RRItems_Product REFERENCES dbo.Products(ProductId),
        AcceptedQty INT NOT NULL,
        RejectedQty INT NOT NULL,
        Note        NVARCHAR(200) NULL
    );
END
GO
IF OBJECT_ID(N'dbo.DeliveryDiscrepancies', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DeliveryDiscrepancies (
        DiscrepancyId   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DeliveryDiscrepancies PRIMARY KEY,
        DeliveryId      INT NOT NULL CONSTRAINT FK_Disc_Delivery REFERENCES dbo.Deliveries(DeliveryId),
        ItemId          INT NOT NULL,
        ProductId       INT NOT NULL CONSTRAINT FK_Disc_Product REFERENCES dbo.Products(ProductId),
        DiscrepancyType NVARCHAR(20) NOT NULL CONSTRAINT CK_Disc_Type CHECK (DiscrepancyType IN (N'Rejected', N'Short')),
        Qty             INT NOT NULL,
        Note            NVARCHAR(200) NULL,
        DateLogged      DATETIME NOT NULL CONSTRAINT DF_Disc_Date DEFAULT GETDATE(),
        LoggedById      INT NULL CONSTRAINT FK_Disc_User REFERENCES dbo.AppUsers(UserId)
    );
END
GO
IF OBJECT_ID(N'dbo.DeliveryFollowUps', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DeliveryFollowUps (
        FollowUpId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DeliveryFollowUps PRIMARY KEY,
        DeliveryId INT NOT NULL CONSTRAINT FK_DelFollowUps_Delivery REFERENCES dbo.Deliveries(DeliveryId),
        Kind       NVARCHAR(40) NOT NULL,
        Summary    NVARCHAR(400) NOT NULL,
        SentById   INT NULL CONSTRAINT FK_DelFollowUps_User REFERENCES dbo.AppUsers(UserId),
        DateSent   DATETIME NOT NULL CONSTRAINT DF_DelFollowUps_Date DEFAULT GETDATE()
    );
END
GO
/* Deliveries entered by hand with a PO number are linked to that PO automatically */
CREATE OR ALTER TRIGGER dbo.trg_Deliveries_LinkPo ON dbo.Deliveries AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE d SET d.PurchaseOrderId = po.PurchaseOrderId
    FROM dbo.Deliveries d
    JOIN inserted i ON i.DeliveryId = d.DeliveryId
    JOIN dbo.PurchaseOrders po ON po.PoNo = d.PoRef
    WHERE d.PurchaseOrderId IS NULL;
END
GO
/* When goods are received: close the PO, RESERVE the accepted goods for the requisition (paper 3.4),
   and when a delivery is closed short, raise a new purchase requisition for what is still missing */
CREATE OR ALTER TRIGGER dbo.trg_Deliveries_Received ON dbo.Deliveries AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE([Status]) RETURN;

    UPDATE po SET po.[Status] = N'Received', po.DateReceived = GETDATE()
    FROM dbo.PurchaseOrders po
    JOIN inserted i ON i.PurchaseOrderId = po.PurchaseOrderId
    WHERE i.[Status] IN (N'Complete', N'Short') AND po.[Status] = N'Ordered';

    DECLARE @Req INT, @Res INT, @Short INT;
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT DISTINCT RequisitionId FROM inserted
        WHERE RequisitionId IS NOT NULL AND [Status] IN (N'Partial', N'Complete', N'Short');
    OPEN c;
    FETCH NEXT FROM c INTO @Req;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC dbo.usp_IssReserveCore @Req, @Res OUTPUT, @Short OUTPUT;

        IF @Res > 0
            INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
            SELECT x.ToRole, NULL,
                   N'Delivery ' + d.DeliveryRef + N' was received: ' + CAST(@Res AS NVARCHAR(10)) + N' pair(s) were reserved for requisition ' + r.RefNo + N'. Ready to release.'
            FROM dbo.Requisitions r
            JOIN inserted d ON d.RequisitionId = r.RequisitionId
            CROSS JOIN (VALUES (N'Manager')) x (ToRole)
            WHERE r.RequisitionId = @Req
              AND d.DeliveryId = (SELECT MIN(DeliveryId) FROM inserted WHERE RequisitionId = @Req);

        IF EXISTS (SELECT 1 FROM inserted WHERE RequisitionId = @Req AND [Status] = N'Short')
            EXEC dbo.usp_PurCreatePrCore @Req;

        FETCH NEXT FROM c INTO @Req;
    END
    CLOSE c;
    DEALLOCATE c;

    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT x.ToRole, NULL, N'Delivery ' + i.DeliveryRef + N' from ' + i.SupplierName + N' was closed SHORT. Follow up with the supplier.'
    FROM inserted i JOIN deleted d ON d.DeliveryId = i.DeliveryId
    CROSS JOIN (VALUES (N'Head'), (N'Manager')) x (ToRole)
    WHERE i.[Status] = N'Short' AND d.[Status] <> N'Short';
END
GO
/* ---------------------------------------------------------------
   1. EXISTING PROCEDURES (Manager does the warehouse and purchasing work)
      (restores the original Manager-only checks if an earlier version of this script widened them)
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_DelCreate
    @UserId        INT,
    @SupplierName  NVARCHAR(100),
    @PoRef         NVARCHAR(30),
    @RequisitionId INT,
    @Remarks       NVARCHAR(200),
    @ItemsXml      NVARCHAR(MAX),
    @ExpectedDate  DATE = NULL,
    @SupplierId    INT  = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Manager')
        THROW 51001, 'Only the manager can record deliveries.', 1;

    IF @SupplierId <> 0
    BEGIN
        SELECT @SupplierName = SupplierName FROM dbo.Suppliers WHERE SupplierId = @SupplierId AND IsActive = 1;
        IF @SupplierName IS NULL
            THROW 51007, 'The selected supplier was not found or is inactive.', 1;
    END

    SET @SupplierName = LTRIM(RTRIM(ISNULL(@SupplierName, N'')));
    IF @SupplierName = N''
        THROW 51002, 'Supplier is required.', 1;

    IF @ExpectedDate IS NOT NULL AND @ExpectedDate < CAST(GETDATE() AS DATE)
        THROW 51008, 'The expected delivery date cannot be in the past.', 1;

    IF @RequisitionId <> 0 AND NOT EXISTS (SELECT 1 FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId AND [Status] = N'Approved')
        THROW 51003, 'The linked requisition must be an approved requisition.', 1;

    DECLARE @x XML = CAST(@ItemsXml AS XML);
    DECLARE @Items TABLE (ProductId INT NOT NULL PRIMARY KEY, Quantity INT NOT NULL, UnitCost DECIMAL(10,2) NULL);

    INSERT INTO @Items (ProductId, Quantity, UnitCost)
    SELECT ProductId, SUM(Quantity), MAX(UnitCost)
    FROM (SELECT t.i.value('@ProductId', 'int')           AS ProductId,
                 t.i.value('@Quantity',  'int')           AS Quantity,
                 t.i.value('@UnitCost',  'decimal(10,2)') AS UnitCost
          FROM @x.nodes('/Items/Item') AS t(i)) s
    GROUP BY ProductId;

    IF NOT EXISTS (SELECT 1 FROM @Items)
        THROW 51004, 'Add at least one item to the delivery.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Quantity < 1)
        THROW 51005, 'Every ordered quantity must be at least 1.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE UnitCost < 0)
        THROW 51009, 'Unit cost cannot be negative.', 1;
    IF EXISTS (SELECT 1 FROM @Items i LEFT JOIN dbo.Products p ON p.ProductId = i.ProductId WHERE p.ProductId IS NULL)
        THROW 51006, 'One of the selected products no longer exists.', 1;

    BEGIN TRAN;

        -- free-text supplier: reuse the existing one with that name, or create it
        IF @SupplierId = 0
        BEGIN
            SELECT @SupplierId = SupplierId FROM dbo.Suppliers WHERE SupplierName = @SupplierName;
            IF @SupplierId IS NULL OR @SupplierId = 0
            BEGIN
                INSERT INTO dbo.Suppliers (SupplierName) VALUES (@SupplierName);
                SET @SupplierId = SCOPE_IDENTITY();
            END
        END

        DECLARE @Prefix NVARCHAR(30) = N'DEL-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
        DECLARE @Next   INT = (SELECT COUNT(*) FROM dbo.Deliveries WITH (UPDLOCK, HOLDLOCK)
                               WHERE DeliveryRef LIKE @Prefix + N'%') + 1;
        DECLARE @Ref    NVARCHAR(30) = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

        INSERT INTO dbo.Deliveries (DeliveryRef, PoRef, SupplierName, SupplierId, RequisitionId, ExpectedDate,
                                    [Status], DateCreated, CreatedById, Remarks)
        VALUES (@Ref, NULLIF(LTRIM(RTRIM(@PoRef)), N''), @SupplierName, @SupplierId, NULLIF(@RequisitionId, 0), @ExpectedDate,
                N'Expected', GETDATE(), @UserId, NULLIF(LTRIM(RTRIM(@Remarks)), N''));

        DECLARE @Id INT = SCOPE_IDENTITY();

        INSERT INTO dbo.DeliveryItems (DeliveryId, ProductId, OrderedQty, UnitCost)
        SELECT @Id, ProductId, Quantity, UnitCost FROM @Items;

    COMMIT;

    SELECT @Ref AS DeliveryRef;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_DelGetApprovedRequisitions
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.RequisitionId,
           r.RefNo,
           r.RefNo + N' - ' + u.FullName + N' (' + r.Branch + N')'
             + CASE WHEN EXISTS (SELECT 1 FROM dbo.RequisitionItems i
                                 JOIN dbo.Products p ON p.ProductId = i.ProductId
                                 WHERE i.RequisitionId = r.RequisitionId AND p.StockQty < i.Quantity)
                    THEN N'  [stock short]' ELSE N'' END AS Display,
           CASE WHEN EXISTS (SELECT 1 FROM dbo.RequisitionItems i
                             JOIN dbo.Products p ON p.ProductId = i.ProductId
                             WHERE i.RequisitionId = r.RequisitionId AND p.StockQty < i.Quantity)
                THEN 1 ELSE 0 END AS HasShortage
    FROM dbo.Requisitions r
    JOIN dbo.AppUsers u ON u.UserId = r.RequestedById
    WHERE r.[Status] = N'Approved'
    ORDER BY r.DateCreated DESC, r.RequisitionId DESC;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_DelGetDiscrepancies
    @DeliveryId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT d.DiscrepancyType,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           d.Qty,
           ISNULL(d.Note, N'')     AS Note,
           d.DateLogged,
           ISNULL(u.FullName, N'') AS ByUser
    FROM dbo.DeliveryDiscrepancies d
    JOIN dbo.Products p ON p.ProductId = d.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    LEFT JOIN dbo.AppUsers u ON u.UserId = d.LoggedById
    WHERE d.DeliveryId = @DeliveryId
    ORDER BY d.DiscrepancyId DESC;
END
GO
/* The requests already sent for one delivery, newest first */
CREATE OR ALTER PROCEDURE dbo.usp_DelGetFollowUps
    @DeliveryId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT f.Kind, f.Summary, f.DateSent, ISNULL(u.FullName, N'-') AS SentBy
    FROM dbo.DeliveryFollowUps f
    LEFT JOIN dbo.AppUsers u ON u.UserId = f.SentById
    WHERE f.DeliveryId = @DeliveryId
    ORDER BY f.DateSent DESC, f.FollowUpId DESC;
END
GO
-- ---------------------------------------------------------------------
--  5. Items of a delivery (UnitCost and LineValue added at the end)
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_DelGetItems
    @DeliveryId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT di.ItemId,
           di.ProductId,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           di.OrderedQty,
           di.AcceptedQty,
           di.RejectedQty,
           di.OrderedQty - di.AcceptedQty AS OutstandingQty,
           ISNULL(di.Note, N'') AS Note,
           ISNULL(di.UnitCost, 0)                AS UnitCost,
           di.OrderedQty * ISNULL(di.UnitCost, 0) AS LineValue
    FROM dbo.DeliveryItems di
    JOIN dbo.Products p ON p.ProductId = di.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE di.DeliveryId = @DeliveryId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
-- ---------------------------------------------------------------------
--  1 + 4 + 5. Delivery list with search, date range, overdue and value
--  @Status: All / Expected / Partial / Complete / Short / Overdue
--  @Search: matches delivery ref, PO ref, supplier or requisition ref
--  @DateFrom / @DateTo: filter on the date the delivery was recorded
--  New columns (SupplierId, ExpectedDate, IsOverdue, TotalValue) are at the end.
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_DelGetList
    @Status   NVARCHAR(20),
    @Search   NVARCHAR(100) = NULL,
    @DateFrom DATE = NULL,
    @DateTo   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), N'');

    SELECT d.DeliveryId,
           d.DeliveryRef,
           ISNULL(d.PoRef, N'')   AS PoRef,
           d.SupplierName,
           ISNULL(r.RefNo, N'')   AS RequisitionRef,
           d.[Status],
           d.DateCreated,
           d.DateReceived,
           ISNULL(t.Lines, 0)     AS Lines,
           ISNULL(t.Ordered, 0)   AS OrderedQty,
           ISNULL(t.Accepted, 0)  AS AcceptedQty,
           ISNULL(t.Rejected, 0)  AS RejectedQty,
           ISNULL(t.Ordered, 0) - ISNULL(t.Accepted, 0) AS OutstandingQty,
           u.FullName             AS CreatedBy,
           d.Remarks,
           d.SupplierId,
           d.ExpectedDate,
           CASE WHEN d.[Status] IN (N'Expected', N'Partial')
                 AND d.ExpectedDate IS NOT NULL
                 AND d.ExpectedDate < CAST(GETDATE() AS DATE)
                THEN 1 ELSE 0 END AS IsOverdue,
           ISNULL(t.Value, 0)     AS TotalValue
    FROM dbo.Deliveries d
    JOIN dbo.AppUsers u ON u.UserId = d.CreatedById
    LEFT JOIN dbo.Requisitions r ON r.RequisitionId = d.RequisitionId
    LEFT JOIN (SELECT DeliveryId, COUNT(*) AS Lines, SUM(OrderedQty) AS Ordered,
                      SUM(AcceptedQty) AS Accepted, SUM(RejectedQty) AS Rejected,
                      SUM(OrderedQty * ISNULL(UnitCost, 0)) AS Value
               FROM dbo.DeliveryItems GROUP BY DeliveryId) t ON t.DeliveryId = d.DeliveryId
    WHERE (   @Status IS NULL OR @Status = N'All' OR d.[Status] = @Status
           OR (@Status = N'Overdue' AND d.[Status] IN (N'Expected', N'Partial')
               AND d.ExpectedDate IS NOT NULL AND d.ExpectedDate < CAST(GETDATE() AS DATE)))
      AND (   @Search IS NULL
           OR d.DeliveryRef  LIKE N'%' + @Search + N'%'
           OR d.PoRef        LIKE N'%' + @Search + N'%'
           OR d.SupplierName LIKE N'%' + @Search + N'%'
           OR r.RefNo        LIKE N'%' + @Search + N'%')
      AND (@DateFrom IS NULL OR d.DateCreated >= @DateFrom)
      AND (@DateTo   IS NULL OR d.DateCreated <  DATEADD(DAY, 1, @DateTo))
    ORDER BY d.DateCreated DESC, d.DeliveryId DESC;
END
GO
-- ---------------------------------------------------------------------
--  Pick lists for the "New delivery" screen
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_DelGetProducts
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.ProductId,
           p.Sku,
           p.Sku + N' - ' + b.BrandName + N' ' + p.ProductName + N' (US ' + CAST(p.Size AS NVARCHAR(10)) + N')' AS Display,
           p.StockQty AS Stock
    FROM dbo.Products p
    JOIN dbo.Brands b ON b.BrandId = p.BrandId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
-- ---------------------------------------------------------------------
--  2. Printable receiving report: header + lines of one report
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_DelGetReportHeader
    @ReportRef NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT rr.ReportRef,
           rr.DateReceived,
           u.FullName              AS ReceivedBy,
           rr.TotalAccepted,
           rr.TotalRejected,
           ISNULL(rr.Remarks, N'') AS Remarks,
           d.DeliveryRef,
           ISNULL(d.PoRef, N'')    AS PoRef,
           d.SupplierName,
           ISNULL(req.RefNo, N'')  AS RequisitionRef
    FROM dbo.ReceivingReports rr
    JOIN dbo.Deliveries d ON d.DeliveryId = rr.DeliveryId
    JOIN dbo.AppUsers   u ON u.UserId     = rr.ReceivedById
    LEFT JOIN dbo.Requisitions req ON req.RequisitionId = d.RequisitionId
    WHERE rr.ReportRef = @ReportRef;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_DelGetReportLines
    @ReportRef NVARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           ri.AcceptedQty,
           ri.RejectedQty,
           ISNULL(ri.Note, N'')                      AS Note,
           ISNULL(di.UnitCost, 0)                    AS UnitCost,
           ri.AcceptedQty * ISNULL(di.UnitCost, 0)   AS LineValue
    FROM dbo.ReceivingReports rr
    JOIN dbo.ReceivingReportItems ri ON ri.ReportId  = rr.ReportId
    JOIN dbo.Products p ON p.ProductId = ri.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    LEFT JOIN dbo.DeliveryItems di ON di.ItemId = ri.ItemId
    WHERE rr.ReportRef = @ReportRef
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
-- ---------------------------------------------------------------------
--  Receiving reports and discrepancy log of one delivery
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_DelGetReports
    @DeliveryId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT rr.ReportRef,
           rr.DateReceived,
           u.FullName AS ReceivedBy,
           rr.TotalAccepted,
           rr.TotalRejected
    FROM dbo.ReceivingReports rr
    JOIN dbo.AppUsers u ON u.UserId = rr.ReceivedById
    WHERE rr.DeliveryId = @DeliveryId
    ORDER BY rr.ReportId DESC;
END
GO
-- Items of an approved requisition that stock cannot cover (requested - on hand)
CREATE OR ALTER PROCEDURE dbo.usp_DelGetShortage
    @RequisitionId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.ProductId,
           p.Sku,
           p.Sku + N' - ' + b.BrandName + N' ' + p.ProductName + N' (US ' + CAST(p.Size AS NVARCHAR(10)) + N')' AS Display,
           i.Quantity - p.StockQty AS Shortage,
           p.StockQty AS Stock
    FROM dbo.RequisitionItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE i.RequisitionId = @RequisitionId AND p.StockQty < i.Quantity
    ORDER BY p.Sku;
END
GO
-- ---------------------------------------------------------------------
--  3. Supplier procedures
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_DelGetSuppliers
    @ActiveOnly INT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SELECT SupplierId,
           SupplierName,
           ISNULL(ContactPerson, N'') AS ContactPerson,
           ISNULL(Phone, N'')         AS Phone,
           ISNULL(Email, N'')         AS Email,
           IsActive
    FROM dbo.Suppliers
    WHERE @ActiveOnly = 0 OR IsActive = 1
    ORDER BY SupplierName;
END
GO
/* Save one request to the supplier and tell the Head */
CREATE OR ALTER PROCEDURE dbo.usp_DelLogFollowUp
    @DeliveryId INT, @UserId INT, @Kind NVARCHAR(40), @Summary NVARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] IN (N'Manager', N'Head'))
        THROW 51030, 'Only the manager or the head can send a request to the supplier.', 1;

    DECLARE @Ref NVARCHAR(40);
    SELECT @Ref = DeliveryRef FROM dbo.Deliveries WHERE DeliveryId = @DeliveryId;
    IF @Ref IS NULL THROW 51031, 'The delivery was not found.', 1;

    BEGIN TRAN;
        INSERT INTO dbo.DeliveryFollowUps (DeliveryId, Kind, Summary, SentById)
        VALUES (@DeliveryId, LEFT(@Kind, 40), LEFT(@Summary, 400), @UserId);

        INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
        SELECT N'Head', NULL, LEFT(N'Delivery ' + @Ref + N': ' + u.FullName + N' sent the supplier a request (' + @Kind + N').', 300)
        FROM dbo.AppUsers u WHERE u.UserId = @UserId AND u.[Role] <> N'Head';
    COMMIT;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_DelReceive
    @DeliveryId INT,
    @UserId     INT,
    @LinesXml   NVARCHAR(MAX),
    @CloseShort INT,
    @Remarks    NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Manager')
        THROW 51001, 'Only the manager can record deliveries.', 1;

    DECLARE @Status NVARCHAR(20), @DelRef NVARCHAR(30), @ReqId INT;
    SELECT @Status = [Status], @DelRef = DeliveryRef, @ReqId = RequisitionId
    FROM dbo.Deliveries WHERE DeliveryId = @DeliveryId;

    IF @DelRef IS NULL
        THROW 51011, 'The delivery was not found.', 1;
    IF @Status NOT IN (N'Expected', N'Partial')
        THROW 51012, 'This delivery is already closed.', 1;

    DECLARE @x XML = CAST(@LinesXml AS XML);
    DECLARE @Lines TABLE (ItemId INT NOT NULL PRIMARY KEY, Accepted INT NOT NULL, Rejected INT NOT NULL, Note NVARCHAR(200) NULL);

    INSERT INTO @Lines (ItemId, Accepted, Rejected, Note)
    SELECT t.i.value('@ItemId',   'int'),
           t.i.value('@Accepted', 'int'),
           t.i.value('@Rejected', 'int'),
           NULLIF(LTRIM(RTRIM(t.i.value('@Note', 'nvarchar(200)'))), N'')
    FROM @x.nodes('/Lines/Line') AS t(i);

    IF EXISTS (SELECT 1 FROM @Lines WHERE Accepted < 0 OR Rejected < 0)
        THROW 51014, 'Quantities cannot be negative.', 1;
    IF EXISTS (SELECT 1 FROM @Lines l
               LEFT JOIN dbo.DeliveryItems di ON di.ItemId = l.ItemId AND di.DeliveryId = @DeliveryId
               WHERE di.ItemId IS NULL)
        THROW 51015, 'A line does not belong to this delivery.', 1;
    IF EXISTS (SELECT 1 FROM @Lines l
               JOIN dbo.DeliveryItems di ON di.ItemId = l.ItemId
               WHERE l.Accepted > di.OrderedQty - di.AcceptedQty)
        THROW 51016, 'Accepted quantity is more than the outstanding quantity.', 1;
    IF EXISTS (SELECT 1 FROM @Lines WHERE Rejected > 0 AND Note IS NULL)
        THROW 51017, 'Add a note (condition / reason) for every rejected item.', 1;

    DECLARE @TotalAccepted INT = (SELECT ISNULL(SUM(Accepted), 0) FROM @Lines);
    DECLARE @TotalRejected INT = (SELECT ISNULL(SUM(Rejected), 0) FROM @Lines);

    IF @TotalAccepted = 0 AND @TotalRejected = 0 AND @CloseShort = 0
        THROW 51013, 'Enter an accepted or rejected quantity for at least one item (or close the delivery as short).', 1;

    DECLARE @ReportRef NVARCHAR(30) = N'';
    DECLARE @Outstanding INT, @NewStatus NVARCHAR(20);

    BEGIN TRAN;

        -- 1) per-item totals
        UPDATE di
        SET di.AcceptedQty = di.AcceptedQty + l.Accepted,
            di.RejectedQty = di.RejectedQty + l.Rejected,
            di.Note        = ISNULL(l.Note, di.Note)
        FROM dbo.DeliveryItems di
        JOIN @Lines l ON l.ItemId = di.ItemId
        WHERE di.DeliveryId = @DeliveryId;

        -- 2) accepted goods go into stock (and are logged for the inventory history)
        UPDATE p
        SET p.StockQty = p.StockQty + l.Accepted
        FROM dbo.Products p
        JOIN dbo.DeliveryItems di ON di.ProductId = p.ProductId
        JOIN @Lines l ON l.ItemId = di.ItemId
        WHERE l.Accepted > 0 AND di.DeliveryId = @DeliveryId;

        INSERT INTO dbo.StockMovements (ProductId, QtyChange, StockAfter, Reason, CreatedById)
        SELECT di.ProductId, l.Accepted, p.StockQty, N'Delivery ' + @DelRef, @UserId
        FROM @Lines l
        JOIN dbo.DeliveryItems di ON di.ItemId = l.ItemId
        JOIN dbo.Products p ON p.ProductId = di.ProductId
        WHERE l.Accepted > 0;

        -- 3) rejected goods: logged, NOT added to stock
        INSERT INTO dbo.DeliveryDiscrepancies (DeliveryId, ItemId, ProductId, DiscrepancyType, Qty, Note, LoggedById)
        SELECT @DeliveryId, l.ItemId, di.ProductId, N'Rejected', l.Rejected, l.Note, @UserId
        FROM @Lines l
        JOIN dbo.DeliveryItems di ON di.ItemId = l.ItemId
        WHERE l.Rejected > 0;

        -- 4) receiving report (only when something was accepted)
        IF @TotalAccepted > 0
        BEGIN
            DECLARE @Prefix NVARCHAR(30) = N'RR-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
            DECLARE @Next   INT = (SELECT COUNT(*) FROM dbo.ReceivingReports WITH (UPDLOCK, HOLDLOCK)
                                   WHERE ReportRef LIKE @Prefix + N'%') + 1;
            SET @ReportRef = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

            INSERT INTO dbo.ReceivingReports (ReportRef, DeliveryId, DateReceived, ReceivedById, TotalAccepted, TotalRejected, Remarks)
            VALUES (@ReportRef, @DeliveryId, GETDATE(), @UserId, @TotalAccepted, @TotalRejected, NULLIF(LTRIM(RTRIM(@Remarks)), N''));

            DECLARE @ReportId INT = SCOPE_IDENTITY();

            INSERT INTO dbo.ReceivingReportItems (ReportId, ItemId, ProductId, AcceptedQty, RejectedQty, Note)
            SELECT @ReportId, l.ItemId, di.ProductId, l.Accepted, l.Rejected, l.Note
            FROM @Lines l
            JOIN dbo.DeliveryItems di ON di.ItemId = l.ItemId
            WHERE l.Accepted > 0 OR l.Rejected > 0;
        END

        -- 5) outstanding quantity and new status
        SET @Outstanding = (SELECT ISNULL(SUM(OrderedQty - AcceptedQty), 0) FROM dbo.DeliveryItems WHERE DeliveryId = @DeliveryId);
        SET @NewStatus = CASE WHEN @Outstanding = 0 THEN N'Complete'
                              WHEN @CloseShort = 1  THEN N'Short'
                              ELSE N'Partial' END;

        IF @NewStatus = N'Short'
            INSERT INTO dbo.DeliveryDiscrepancies (DeliveryId, ItemId, ProductId, DiscrepancyType, Qty, Note, LoggedById)
            SELECT @DeliveryId, di.ItemId, di.ProductId, N'Short', di.OrderedQty - di.AcceptedQty,
                   N'Supplier did not deliver the full quantity', @UserId
            FROM dbo.DeliveryItems di
            WHERE di.DeliveryId = @DeliveryId AND di.OrderedQty > di.AcceptedQty;

        UPDATE dbo.Deliveries
        SET [Status]     = @NewStatus,
            DateReceived = GETDATE(),
            Remarks      = ISNULL(NULLIF(LTRIM(RTRIM(@Remarks)), N''), Remarks)
        WHERE DeliveryId = @DeliveryId;

    COMMIT;

    SELECT @ReportRef      AS ReportRef,
           @TotalAccepted  AS TotalAccepted,
           @TotalRejected  AS TotalRejected,
           @Outstanding    AS Outstanding,
           @NewStatus      AS [Status],
           ISNULL((SELECT RefNo FROM dbo.Requisitions WHERE RequisitionId = @ReqId), N'') AS RequisitionRef,
           CASE WHEN @ReqId IS NOT NULL
                 AND NOT EXISTS (SELECT 1 FROM dbo.RequisitionItems i
                                 JOIN dbo.Products p ON p.ProductId = i.ProductId
                                 WHERE i.RequisitionId = @ReqId AND p.StockQty < i.Quantity)
                THEN 1 ELSE 0 END AS RequisitionReady;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_DelSaveSupplier
    @UserId        INT,
    @SupplierId    INT,
    @SupplierName  NVARCHAR(100),
    @ContactPerson NVARCHAR(100) = NULL,
    @Phone         NVARCHAR(30)  = NULL,
    @Email         NVARCHAR(100) = NULL,
    @IsActive      INT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Manager')
        THROW 51021, 'Only the manager can manage suppliers.', 1;

    SET @SupplierName = LTRIM(RTRIM(ISNULL(@SupplierName, N'')));
    IF @SupplierName = N''
        THROW 51022, 'Supplier name is required.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierName = @SupplierName AND SupplierId <> @SupplierId)
        THROW 51023, 'A supplier with this name already exists.', 1;

    IF @SupplierId = 0
    BEGIN
        INSERT INTO dbo.Suppliers (SupplierName, ContactPerson, Phone, Email, IsActive)
        VALUES (@SupplierName, NULLIF(LTRIM(RTRIM(@ContactPerson)), N''), NULLIF(LTRIM(RTRIM(@Phone)), N''),
                NULLIF(LTRIM(RTRIM(@Email)), N''), CASE WHEN @IsActive = 0 THEN 0 ELSE 1 END);
        SET @SupplierId = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
            THROW 51024, 'The supplier was not found.', 1;

        UPDATE dbo.Suppliers
        SET SupplierName  = @SupplierName,
            ContactPerson = NULLIF(LTRIM(RTRIM(@ContactPerson)), N''),
            Phone         = NULLIF(LTRIM(RTRIM(@Phone)), N''),
            Email         = NULLIF(LTRIM(RTRIM(@Email)), N''),
            IsActive      = CASE WHEN @IsActive = 0 THEN 0 ELSE 1 END
        WHERE SupplierId = @SupplierId;

        -- keep the name on existing deliveries in sync
        UPDATE dbo.Deliveries SET SupplierName = @SupplierName WHERE SupplierId = @SupplierId;
    END

    SELECT @SupplierId AS SupplierId;
END
GO
/* Hand reserved pairs to the branch. Stock drops, and the movement is named with the requisition.
   Pairs that are already released are refused.
   The requisition closes when every approved line has been handed over. */
CREATE OR ALTER PROCEDURE dbo.usp_RelRelease
    @RequisitionId INT, @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @UserId AND [Role] = N'Manager')
        THROW 52020, 'Only the manager can release stock to a branch.', 1;

    DECLARE @RefNo NVARCHAR(30), @Status NVARCHAR(20);
    SELECT @RefNo = RefNo, @Status = [Status] FROM dbo.Requisitions WHERE RequisitionId = @RequisitionId;
    IF @RefNo IS NULL THROW 52002, 'Requisition not found.', 1;
    IF @Status <> N'Approved' THROW 52002, 'Only an approved requisition can be released.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.RequisitionItems WHERE RequisitionId = @RequisitionId AND ItemStatus = N'Approved' AND ReservedQty > 0)
    BEGIN
        IF EXISTS (SELECT 1 FROM dbo.RequisitionItems WHERE RequisitionId = @RequisitionId AND ItemStatus = N'Approved' AND IssuedQty > 0)
            THROW 52021, 'These pairs were already issued or already released. They cannot be released again.', 1;
        THROW 52022, 'Nothing is reserved for this requisition. Reserve stock first.', 1;
    END

    DECLARE @Released INT, @Closed BIT = 0;

    BEGIN TRAN;

        SELECT @Released = SUM(ReservedQty)
        FROM dbo.RequisitionItems
        WHERE RequisitionId = @RequisitionId AND ItemStatus = N'Approved' AND ReservedQty > 0;

        UPDATE p SET p.StockQty = p.StockQty - i.ReservedQty, p.ReservedQty = p.ReservedQty - i.ReservedQty
        FROM dbo.Products p
        JOIN dbo.RequisitionItems i ON i.ProductId = p.ProductId
        WHERE i.RequisitionId = @RequisitionId AND i.ItemStatus = N'Approved' AND i.ReservedQty > 0;

        INSERT INTO dbo.StockMovements (ProductId, QtyChange, StockAfter, Reason, CreatedById)
        SELECT i.ProductId, -i.ReservedQty, p.StockQty, N'Released ' + @RefNo, @UserId
        FROM dbo.RequisitionItems i
        JOIN dbo.Products p ON p.ProductId = i.ProductId
        WHERE i.RequisitionId = @RequisitionId AND i.ItemStatus = N'Approved' AND i.ReservedQty > 0;

        UPDATE dbo.RequisitionItems SET IssuedQty = IssuedQty + ReservedQty, ReservedQty = 0
        WHERE RequisitionId = @RequisitionId AND ItemStatus = N'Approved' AND ReservedQty > 0;

        IF NOT EXISTS (SELECT 1 FROM dbo.RequisitionItems
                       WHERE RequisitionId = @RequisitionId AND ItemStatus = N'Approved' AND IssuedQty < Quantity)
        BEGIN
            UPDATE dbo.Requisitions SET [Status] = N'Closed' WHERE RequisitionId = @RequisitionId AND [Status] = N'Approved';
            IF @@ROWCOUNT > 0 SET @Closed = 1;
        END

    COMMIT;

    SELECT @Released AS Released, @Closed AS Closed, @RefNo AS RefNo;
END
GO
