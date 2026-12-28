-------------------------------------Script 2: Historisk inladdning till WWI_DataWarehouse-------------------------------------

-- Detta script fyller de tomma tabellerna i WWI_DW baserat på vad som finns i källdatan.

-- PROFILER: Trace har spelats in med SQL Server Profiler under körning av detta script.
-- DATABASE TUNING ADVISOR: Analys genomfördes baserat på trace-filen.
-- Inga ytterligare indexrekommendationer genererades, vilket tyder på att befintliga index är tillräckliga.

-- TRANSACTION används för att säkra att allt körs korrekt, eller inte alls.

-- INNER JOIN används konsekvent i detta script eftersom vi endast vill inkludera rader där fullständig information finns i både källdatan och dimensionstabellerna.

-- CTE (Common Table Expressions) används i vissa delar av detta script för att förenkla och göra queries mer läsvänliga.

-- Innan data laddas in tas manuellt skapade index bort för att förbättra inläsningsprestanda.
-- Index skapas manuellt enligt föreläsningsråd: Kolumner som används i JOIN eller WHERE bör indexeras.

-- Använder databasen WWI_DW
USE WWI_DW
go
-----------------------------------------------------------------------------------------------------------------
-- 1. -- Fyller DimDate med historiska datum --------------------------------------------------------------------
BEGIN TRANSACTION		


-- Laddar in datum från första till sista order + framtida år
	EXEC usp_FillDimDate '2013-01-01', '2025-12-31'

-- TEST: Ogiltiga värden ska avbrytas av proceduren (validering)
--EXEC usp_FillDimDate '1832-01-01', '2025-12-31'   -- Startdatum för tidigt
--EXEC usp_FillDimDate '2020-01-01', '2125-12-31'   -- Slutdatum för långt fram

-- Test av inladdad data med Rollback:
--SELECT COUNT(*) AS AntalDatum FROM DimDate
--SELECT TOP 100 * FROM DimDate
--ROLLBACK TRANSACTION

		COMMIT TRANSACTION
-----------------------------------------------------------------------------------------------------------------
-- 2. Fyller DimCustomer  --------------------------------------------
BEGIN TRANSACTION

-- Tar bort index om det finns (före inladdning)
	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_DimCustomer_CustomerID')
		DROP INDEX IX_DimCustomer_CustomerID ON DimCustomer

-- Förbereder kunddata med en CTE
		;WITH CustomerCTE AS (
			SELECT DISTINCT																		-- Används för att undvika dubbletter i källdatan                                                                                     
				c.CustomerID,
				c.CustomerName,
				cc.CustomerCategoryName
			FROM WideWorldImporters.Sales.Customers c
			INNER JOIN WideWorldImporters.Sales.CustomerCategories cc							-- För att få med kundkategori från [CustomerCategories]
				ON c.CustomerCategoryID = cc.CustomerCategoryID
			)

-- Laddar in unika kunder från Sales.Customers i WideWorldImporters
				INSERT INTO DimCustomer (CustomerID, CustomerName, CustomerCategoryName)
				SELECT 
					c.CustomerID, 
					c.CustomerName, 
					c.CustomerCategoryName
				FROM CustomerCTE c
				WHERE c.CustomerID >															-- Används för att undvika dubbletter i DataWarehouse
				(
				SELECT ISNULL(MAX(CustomerID), 0) FROM DimCustomer								-- Sparar på prestanda då vi inte behöver söka i hela tabellen
				)

-- Skapar index efter inladdning
					CREATE INDEX IX_DimCustomer_CustomerID ON DimCustomer(CustomerID)

-- Test av inladdad data med Rollback:
--SELECT COUNT(*) AS Antal FROM DimCustomer
--SELECT TOP 100 * FROM DimCustomer
--ROLLBACK TRANSACTION
						COMMIT TRANSACTION

-----------------------------------------------------------------------------------------------------------------
-- 3. Fyller DimSalesPerson -----------------------------------------
BEGIN TRANSACTION

-- Tar bort manuellt skapat index innan inladdning (om det finns från tidigare körning)
	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_DimSalesPerson_PersonID')
		DROP INDEX IX_DimSalesPerson_PersonID ON DimSalesPerson

-- Förbereder anställningsdata med en CTE
		;WITH SalesPersonCTE AS (
			SELECT DISTINCT																			-- Används för att undvika dubbletter i källdatan
				PersonID,
				SUBSTRING(FullName, CHARINDEX(' ', FullName) + 1, LEN(FullName)) AS Lastname,		-- Extraherar efternamn från FullName (allt efter mellanslag i FullName)
				FullName
			FROM WideWorldImporters.[Application].People
			WHERE IsSalesperson = 1
		)

-- Laddar in unika säljare från [Application].People i WideWorldImporters
				INSERT INTO DimSalesPerson (SalespersonPersonID, Lastname, Fullname)
				SELECT 
					sp.PersonID, 
					sp.Lastname, 
					sp.FullName
				FROM SalesPersonCTE sp
				WHERE sp.PersonID >																	-- Används för att undvika dubbletter i DataWarehouse
				(
				SELECT ISNULL(MAX(SalespersonPersonID), 0) FROM DimSalesPerson						
				)

-- Skapar index efter inladdning
					CREATE INDEX IX_DimSalesPerson_PersonID ON DimSalesPerson(SalespersonPersonID)

-- Test av inladdad data med Rollback:
-- SELECT COUNT(*) AS Antal FROM DimSalesPerson
-- SELECT TOP 10 * FROM DimSalesPerson
-- ROLLBACK TRANSACTION
						COMMIT TRANSACTION

-----------------------------------------------------------------------------------------------------------------
-- 4. Fyller DimProduct -----------------------------------------------
BEGIN TRANSACTION

-- Tar bort manuellt skapat index innan inladdning (om det finns från tidigare körning)
	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_DimProduct_SKUNumber')
		DROP INDEX IX_DimProduct_SKUNumber ON DimProduct

-- Förbereder produktdata med en CTE
		;WITH ProductCTE AS (
			SELECT DISTINCT																	-- Används för att undvika dubbletter i källdatan
				StockItemID,
				StockItemName
			FROM WideWorldImporters.Warehouse.StockItems
		)

-- Laddar in nya produkter som ännu inte finns i DimProduct
			INSERT INTO DimProduct (SKUNumber, ProductName)
			SELECT 
				p.StockItemID, 
				p.StockItemName
			FROM ProductCTE p
			WHERE p.StockItemID >															-- Används för att undvika dubbletter i DataWarehouse
			(
			SELECT ISNULL(MAX(SKUNumber), 0) FROM DimProduct								
			)

-- Skapar index efter inladdning
				CREATE INDEX IX_DimProduct_SKUNumber ON DimProduct(SKUNumber)

-- Test av inladdad data med Rollback:
-- SELECT COUNT(*) AS Antal FROM DimProduct
-- SELECT TOP 100 * FROM DimProduct
-- ROLLBACK TRANSACTION
					COMMIT TRANSACTION

-----------------------------------------------------------------------------------------------------------------
-- 5. Fyller FactSales -----------------------------------------------
BEGIN TRANSACTION

-- Tar bort manuellt skapat index innan inladdning (om det finns från tidigare körning)
	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_FactSales_SourceOrderLineID')
		DROP INDEX IX_FactSales_SourceOrderLineID ON FactSales

	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_FactSales_CustomerKey')
		DROP INDEX IX_FactSales_CustomerKey ON FactSales

	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_FactSales_SalespersonKey')
		DROP INDEX IX_FactSales_SalespersonKey ON FactSales

	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_FactSales_ProductKey')
		DROP INDEX IX_FactSales_ProductKey ON FactSales

	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_FactSales_OrderDateKey')
		DROP INDEX IX_FactSales_OrderDateKey ON FactSales

-- Förbereder försäljningsdata med en CTE
		;WITH SalesCTE AS (
			SELECT																		-- Vanlig SELECT räcker här eftersom vi utgår från att OrderLines är unik per rad
				ol.OrderLineID AS SourceOrderLineID,									-- Källnyckel från källdatan. Möjliggör snabb och exakt filtrering utan NOT EXISTS
				dc.CustomerKey,
				dsp.SalespersonKey,
				dp.ProductKey,
				CAST(FORMAT(o.OrderDate, 'yyyyMMdd') AS INT) AS OrderDateKey,			-- Skapar nyckel i rätt format (yyyyMMdd) och datatyp (INT) så att OrderDateKey laddar snabbare
				ol.Quantity,
				ol.UnitPrice
			FROM WideWorldImporters.Sales.OrderLines ol
				INNER JOIN WideWorldImporters.Sales.Orders o	ON ol.OrderID				= o.OrderID							-- INNER JOIN för att komma åt CustomerID, SalespersonPersonID, OrderDate
				INNER JOIN DimCustomer dc						ON dc.CustomerID			= o.CustomerID						-- INNER JOIN mot DimCustomer med CustomerID för att hämta surrogatnyckeln CustomerKey
				INNER JOIN DimSalesPerson dsp					ON dsp.SalespersonPersonID	= o.SalespersonPersonID				-- INNER JOIN mot DimSalesPerson med SalespersonPersonID för att hämta surrogatnyckeln SalespersonKey
				INNER JOIN DimProduct dp						ON dp.SKUNumber				= ol.StockItemID					-- INNER JOIN mot DimProduct med SKUNumber som motsvarar StockItemID i WideWorldImporters

				WHERE ol.OrderLineID > (SELECT ISNULL(MAX(SourceOrderLineID), 0) FROM FactSales)								-- Källnyckel används: Endast nya försäljningar, missar inte ordrar gjorda på samma dag som skulle kunna hända med OrderDateKey.
		)

-- Laddar in försäljningsrader som ännu inte finns i FactSales
				INSERT INTO FactSales (OrderDateKey, SourceOrderLineID, CustomerKey, SalespersonKey, ProductKey, Quantity, UnitPrice)
				SELECT 
					s.OrderDateKey, 
					s.SourceOrderLineID, 
					s.CustomerKey, 
					s.SalespersonKey, 
					s.ProductKey, 
					s.Quantity, 
					s.UnitPrice
				FROM SalesCTE s

-- Skapar index efter inladdning		
					CREATE INDEX IX_FactSales_SourceOrderLineID ON FactSales(SourceOrderLineID)
					CREATE INDEX IX_FactSales_CustomerKey		ON FactSales(CustomerKey)
					CREATE INDEX IX_FactSales_SalespersonKey	ON FactSales(SalespersonKey)
					CREATE INDEX IX_FactSales_ProductKey	    ON FactSales(ProductKey)
					CREATE INDEX IX_FactSales_OrderDateKey		ON FactSales(OrderDateKey)

-- Test av inladdad data med Rollback:
--SELECT COUNT(*) AS AntalRader FROM FactSales
--SELECT TOP 1000 * FROM FactSales
--ROLLBACK TRANSACTION
						COMMIT TRANSACTION
