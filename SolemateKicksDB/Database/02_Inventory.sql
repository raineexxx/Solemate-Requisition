/* 02 Inventory and sales. Run after 01_Requisition.sql. Safe to run again. Does not drop the database. */
USE SolemateKicksDB;
GO
IF OBJECT_ID(N'dbo.StockMovements', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.StockMovements (
        MovementId  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StockMovements PRIMARY KEY,
        ProductId   INT NOT NULL CONSTRAINT FK_StockMovements_Products REFERENCES dbo.Products(ProductId),
        QtyChange   INT NOT NULL,
        StockAfter  INT NOT NULL,
        Reason      NVARCHAR(100) NOT NULL,
        CreatedById INT NULL CONSTRAINT FK_StockMovements_AppUsers REFERENCES dbo.AppUsers(UserId),
        DateCreated DATETIME NOT NULL CONSTRAINT DF_StockMovements_Date DEFAULT GETDATE()
    );
END
GO
IF OBJECT_ID(N'dbo.Sales', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Sales (
        SaleId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Sales PRIMARY KEY,
        SaleNo      NVARCHAR(30) NOT NULL CONSTRAINT UQ_Sales_SaleNo UNIQUE,
        CashierId   INT NOT NULL CONSTRAINT FK_Sales_Cashier REFERENCES dbo.AppUsers(UserId),
        Branch      NVARCHAR(50) NOT NULL,
        DateCreated DATETIME NOT NULL CONSTRAINT DF_Sales_Date DEFAULT GETDATE(),
        Total       DECIMAL(12,2) NOT NULL CONSTRAINT DF_Sales_Total DEFAULT 0,
        Remarks     NVARCHAR(200) NULL
    );
END
GO
IF OBJECT_ID(N'dbo.SaleItems', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.SaleItems (
        ItemId    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_SaleItems PRIMARY KEY,
        SaleId    INT NOT NULL CONSTRAINT FK_SaleItems_Sale REFERENCES dbo.Sales(SaleId) ON DELETE CASCADE,
        ProductId INT NOT NULL CONSTRAINT FK_SaleItems_Product REFERENCES dbo.Products(ProductId),
        Quantity  INT NOT NULL CONSTRAINT CK_SaleItems_Qty CHECK (Quantity >= 1),
        UnitPrice DECIMAL(10,2) NOT NULL
    );
END
GO
CREATE OR ALTER TRIGGER dbo.trg_Products_LowStock ON dbo.Products AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(StockQty) RETURN;

    INSERT INTO dbo.Notifications (ToRole, ToUserId, [Message])
    SELECT r.ToRole, NULL,
           N'Low stock: ' + i.Sku + N' has ' + CAST(i.StockQty AS NVARCHAR(10)) + N' left (reorder level ' + CAST(i.ReorderLevel AS NVARCHAR(10)) + N').'
    FROM inserted i
    JOIN deleted d ON d.ProductId = i.ProductId
    CROSS JOIN (VALUES (N'Manager'), (N'Head')) r (ToRole)
    WHERE i.StockQty <= i.ReorderLevel AND d.StockQty > d.ReorderLevel;
END
GO
/* Stock corrections can never go below what is reserved for requisitions. */
CREATE OR ALTER PROCEDURE dbo.usp_InvAdjustStock
    @ProductId INT, @QtyChange INT, @Reason NVARCHAR(100), @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Reason = LTRIM(RTRIM(ISNULL(@Reason, N'')));
    IF @QtyChange = 0 THROW 50111, 'Quantity cannot be zero.', 1;
    IF @Reason = N''  THROW 50112, 'A reason is required.', 1;

    DECLARE @Current INT, @Reserved INT;

    BEGIN TRAN;

    SELECT @Current = StockQty, @Reserved = ReservedQty
    FROM dbo.Products WITH (UPDLOCK, ROWLOCK) WHERE ProductId = @ProductId;

    IF @Current IS NULL THROW 50113, 'The product was not found.', 1;
    IF @Current + @QtyChange < 0
        THROW 50114, 'Not enough stock. You cannot remove more than the current stock.', 1;
    IF @Current + @QtyChange < @Reserved
        THROW 50115, 'That would take stock below the quantity reserved for approved requisitions.', 1;

    UPDATE dbo.Products SET StockQty = @Current + @QtyChange WHERE ProductId = @ProductId;

    INSERT INTO dbo.StockMovements (ProductId, QtyChange, StockAfter, Reason, CreatedById)
    VALUES (@ProductId, @QtyChange, @Current + @QtyChange, @Reason, @UserId);

    COMMIT TRAN;
    SELECT @Current + @QtyChange AS NewStock;
END
GO
-- ---------------------------------------------------------------------
--  Recent stock history (@ProductId = 0 -> all products)
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_InvGetMovements
    @ProductId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (300)
           m.MovementId,
           m.DateCreated,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           m.QtyChange,
           m.StockAfter,
           m.Reason,
           ISNULL(u.FullName, N'') AS ByUser
    FROM dbo.StockMovements m
    JOIN dbo.Products p ON p.ProductId = m.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    LEFT JOIN dbo.AppUsers u ON u.UserId = m.CreatedById
    WHERE @ProductId = 0 OR m.ProductId = @ProductId
    ORDER BY m.MovementId DESC;
END
GO
-- ---------------------------------------------------------------------
--  All products with brand and stock (screen filters by brand/status in the app)
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_InvGetStock
AS
BEGIN
    SET NOCOUNT ON;

    SELECT p.ProductId,
           p.BrandId,
           p.Sku,
           b.BrandName   AS Brand,
           p.ProductName AS Product,
           p.Size,
           p.Price,
           p.StockQty    AS Stock,
           p.ReorderLevel
    FROM dbo.Products p
    JOIN dbo.Brands   b ON b.BrandId = p.BrandId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
-- ---------------------------------------------------------------------
--  Add a new product (@ProductId = 0) or edit one. Stock is NOT edited here
--  (use usp_InvAdjustStock) except the opening stock of a brand-new product.
-- ---------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.usp_InvSaveProduct
    @ProductId    INT,
    @BrandId      INT,
    @Sku          NVARCHAR(30),
    @ProductName  NVARCHAR(100),
    @Size         INT,
    @Price        DECIMAL(10,2),
    @ReorderLevel INT,
    @OpeningStock INT,
    @UserId       INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Sku = LTRIM(RTRIM(ISNULL(@Sku, N'')));
    SET @ProductName = LTRIM(RTRIM(ISNULL(@ProductName, N'')));

    IF @Sku = N''          THROW 50101, 'SKU is required.', 1;
    IF @ProductName = N''  THROW 50102, 'Product name is required.', 1;
    IF @Size <= 0          THROW 50103, 'Size must be greater than zero.', 1;
    IF @Price < 0          THROW 50104, 'Price cannot be negative.', 1;
    IF @ReorderLevel < 0   THROW 50105, 'Reorder level cannot be negative.', 1;
    IF @OpeningStock < 0   THROW 50106, 'Opening stock cannot be negative.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Brands WHERE BrandId = @BrandId)
        THROW 50107, 'The selected brand was not found.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Products WHERE Sku = @Sku AND ProductId <> @ProductId)
        THROW 50108, 'Another product already uses this SKU.', 1;

    BEGIN TRAN;

    IF @ProductId = 0
    BEGIN
        INSERT INTO dbo.Products (BrandId, Sku, ProductName, Size, Price, StockQty, ReorderLevel)
        VALUES (@BrandId, @Sku, @ProductName, @Size, @Price, @OpeningStock, @ReorderLevel);

        SET @ProductId = CONVERT(INT, SCOPE_IDENTITY());

        IF @OpeningStock > 0
            INSERT INTO dbo.StockMovements (ProductId, QtyChange, StockAfter, Reason, CreatedById)
            VALUES (@ProductId, @OpeningStock, @OpeningStock, N'Opening stock', @UserId);
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Products WHERE ProductId = @ProductId)
            THROW 50109, 'The product was not found.', 1;

        UPDATE dbo.Products
        SET BrandId = @BrandId, Sku = @Sku, ProductName = @ProductName,
            Size = @Size, Price = @Price, ReorderLevel = @ReorderLevel
        WHERE ProductId = @ProductId;
    END

    COMMIT TRAN;

    SELECT @ProductId AS ProductId;
END
GO
/* ---------------------------------------------------------------
   Record a sale. @ItemsXml: <Items><Item ProductId="5" Quantity="2"/>...</Items>
   ONE transaction: check stock -> save sale -> deduct stock -> log movement.
   --------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_SalCreate
    @UserId   INT,
    @Remarks  NVARCHAR(200) = NULL,
    @ItemsXml NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Role NVARCHAR(20), @Branch NVARCHAR(50);
    SELECT @Role = [Role], @Branch = Branch FROM dbo.AppUsers WHERE UserId = @UserId;

    IF @Role IS NULL THROW 50201, 'User not found.', 1;
    IF @Role NOT IN (N'Cashier', N'Manager') THROW 50202, 'Only cashiers and managers can record sales.', 1;

    DECLARE @x XML = CAST(@ItemsXml AS XML);
    DECLARE @Items TABLE (ProductId INT NOT NULL PRIMARY KEY, Quantity INT NOT NULL);

    INSERT INTO @Items (ProductId, Quantity)
    SELECT ProductId, SUM(Quantity)
    FROM (SELECT t.i.value('@ProductId', 'int') AS ProductId,
                 t.i.value('@Quantity',  'int') AS Quantity
          FROM @x.nodes('/Items/Item') AS t(i)) s
    GROUP BY ProductId;

    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50203, 'Add at least one item to the sale.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Quantity < 1) THROW 50204, 'Every quantity must be at least 1.', 1;
    IF EXISTS (SELECT 1 FROM @Items i LEFT JOIN dbo.Products p ON p.ProductId = i.ProductId WHERE p.ProductId IS NULL)
        THROW 50205, 'One of the selected products no longer exists.', 1;

    BEGIN TRAN;

        -- lock the product rows, then make sure every item is really available (stock minus reserved)
        DECLARE @ShortSku NVARCHAR(30) = NULL, @msg NVARCHAR(200);
        SELECT TOP 1 @ShortSku = p.Sku
        FROM @Items i
        JOIN dbo.Products p WITH (UPDLOCK, ROWLOCK) ON p.ProductId = i.ProductId
        WHERE p.StockQty - p.ReservedQty < i.Quantity
        ORDER BY p.Sku;

        IF @ShortSku IS NOT NULL
        BEGIN
            SET @msg = N'Not enough available stock for ' + @ShortSku + N'. Reduce the quantity and try again.';
            THROW 50206, @msg, 1;
        END

        DECLARE @Prefix NVARCHAR(30) = N'SAL-' + CONVERT(NVARCHAR(8), GETDATE(), 112) + N'-';
        DECLARE @Next   INT = (SELECT COUNT(*) FROM dbo.Sales WITH (UPDLOCK, HOLDLOCK) WHERE SaleNo LIKE @Prefix + N'%') + 1;
        DECLARE @SaleNo NVARCHAR(30) = @Prefix + RIGHT(N'0000' + CAST(@Next AS NVARCHAR(10)), 4);

        INSERT INTO dbo.Sales (SaleNo, CashierId, Branch, Remarks)
        VALUES (@SaleNo, @UserId, @Branch, NULLIF(LTRIM(RTRIM(@Remarks)), N''));

        DECLARE @SaleId INT = SCOPE_IDENTITY();

        INSERT INTO dbo.SaleItems (SaleId, ProductId, Quantity, UnitPrice)
        SELECT @SaleId, i.ProductId, i.Quantity, p.Price
        FROM @Items i JOIN dbo.Products p ON p.ProductId = i.ProductId;

        -- real-time deduction
        UPDATE p SET p.StockQty = p.StockQty - i.Quantity
        FROM dbo.Products p JOIN @Items i ON i.ProductId = p.ProductId;

        INSERT INTO dbo.StockMovements (ProductId, QtyChange, StockAfter, Reason, CreatedById)
        SELECT i.ProductId, -i.Quantity, p.StockQty, N'Sale ' + @SaleNo, @UserId
        FROM @Items i JOIN dbo.Products p ON p.ProductId = i.ProductId;

        DECLARE @Total DECIMAL(12,2) = (SELECT SUM(Quantity * UnitPrice) FROM dbo.SaleItems WHERE SaleId = @SaleId);
        UPDATE dbo.Sales SET Total = @Total WHERE SaleId = @SaleId;

    COMMIT;

    SELECT @SaleNo AS SaleNo, @Total AS Total;
END
GO
/* Catalog for the Sales screen. "Stock" here = what can really be sold (stock minus reserved). */
CREATE OR ALTER PROCEDURE dbo.usp_SalGetCatalog
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.ProductId, b.BrandId, p.Sku, b.BrandName AS Brand, p.ProductName AS Product, p.Size, p.Price,
           p.StockQty - p.ReservedQty AS Stock, p.ReorderLevel
    FROM dbo.Products p
    JOIN dbo.Brands b ON b.BrandId = p.BrandId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_SalGetItems
    @SaleId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.Sku, b.BrandName AS Brand, p.ProductName AS Product, p.Size,
           i.Quantity, i.UnitPrice, CAST(i.Quantity * i.UnitPrice AS DECIMAL(12,2)) AS LineTotal
    FROM dbo.SaleItems i
    JOIN dbo.Products p ON p.ProductId = i.ProductId
    JOIN dbo.Brands   b ON b.BrandId   = p.BrandId
    WHERE i.SaleId = @SaleId
    ORDER BY b.BrandName, p.ProductName, p.Size;
END
GO
/* Sales history. Cashiers see only their own sales. */
CREATE OR ALTER PROCEDURE dbo.usp_SalGetRecent
    @ViewerId INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @OnlyMine BIT =
        CASE WHEN EXISTS (SELECT 1 FROM dbo.AppUsers WHERE UserId = @ViewerId AND [Role] = N'Cashier') THEN 1 ELSE 0 END;

    SELECT TOP (200)
           s.SaleId, s.SaleNo, s.DateCreated, u.FullName AS Cashier, s.Branch,
           ISNULL(t.Lines, 0) AS Lines, ISNULL(t.Qty, 0) AS Qty, s.Total
    FROM dbo.Sales s
    JOIN dbo.AppUsers u ON u.UserId = s.CashierId
    LEFT JOIN (SELECT SaleId, COUNT(*) AS Lines, SUM(Quantity) AS Qty FROM dbo.SaleItems GROUP BY SaleId) t
           ON t.SaleId = s.SaleId
    WHERE @OnlyMine = 0 OR s.CashierId = @ViewerId
    ORDER BY s.DateCreated DESC, s.SaleId DESC;
END
GO
