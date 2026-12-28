-- ------------------------------------- Script 3: Påfyllning av nytillkomna poster till WWI_DW -------------------------------------

-- Detta script laddar in nya rader till datalagret baserat på vad som har tillkommit i källdatan sedan förra körningen.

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
-- 1. DimCustomer: Påfyllning av nytillkomna poster ----------------------------------------------------
BEGIN TRANSACTION

-- Tar bort index om det finns från tidigare körning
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

-- Laddar endast nya kunder som ännu inte finns i DimCustomer
				INSERT INTO DimCustomer (CustomerID, CustomerName, CustomerCategoryName)
				SELECT 
					c.CustomerID, 
					c.CustomerName, 
					c.CustomerCategoryName
				FROM CustomerCTE c
				WHERE NOT EXISTS (																-- Används för att undvika dubbletter i DataWarehouse. Garanterar att inga rader dupliceras, oavsett ID-sekvens
					SELECT * FROM DimCustomer d
					WHERE d.CustomerID = c.CustomerID
				)

-- Återskapar index efter inladdning
					CREATE INDEX IX_DimCustomer_CustomerID ON DimCustomer(CustomerID)

-- Kontrollera resultat vid behov:
-- SELECT COUNT(*) FROM DimCustomer
-- SELECT TOP 10 * FROM DimCustomer

--ROLLBACK TRANSACTION
						COMMIT TRANSACTION

-----------------------------------------------------------------------------------------------------------------
-- 2. DimSalesPerson: Påfyllning av nytillkomna poster ----------------------------------------------------
BEGIN TRANSACTION

-- CTE används här för att strukturera upp säljardatan innan INSERT.
-- Detta följer föreläsningspraxis (Dag 6 och 8) och gör koden mer läsbar.
-- Inget datumfält finns i källan, så endast NOT EXISTS används för att undvika dubletter.

-- Tar bort index om det finns från tidigare körning
	IF EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_DimSalesPerson_PersonID')
		DROP INDEX IX_DimSalesPerson_PersonID ON DimSalesPerson

-- Förbereder anställningsdata med en CTE
		;WITH SalesPersonCTE AS (
			SELECT DISTINCT																			-- Används för att undvika dubbletter i källdatan
				PersonID,
				RIGHT(FullName, LEN(FullName) - CHARINDEX(' ', FullName)) AS Lastname,				-- Extraherar efternamn (allt efter mellanslag i FullName)
				FullName
			FROM WideWorldImporters.Application.People
			WHERE IsSalesperson = 1
		)

-- Laddar endast nya säljare som ännu inte finns i DimSalesPerson
				INSERT INTO DimSalesPerson (SalespersonPersonID, Lastname, Fullname)
				SELECT 
					sp.PersonID, 
					sp.Lastname, 
					sp.FullName
				FROM SalesPersonCTE sp
				WHERE NOT EXISTS (																	-- Används för att undvika dubbletter i DataWarehouse. Garanterar att inga rader dupliceras, oavsett ID-sekvens
					SELECT * FROM DimSalesPerson d
					WHERE d.SalespersonPersonID = sp.PersonID
				)

-- Återskapar index efter inladdning
					CREATE INDEX IX_DimSalesPerson_PersonID ON DimSalesPerson(SalespersonPersonID)

-- Kontrollera vid behov:
-- SELECT COUNT(*) FROM DimSalesPerson
-- SELECT TOP 10 * FROM DimSalesPerson

--ROLLBACK TRANSACTION
						COMMIT TRANSACTION

-----------------------------------------------------------------------------------------------------------------
-- 3. DimProduct: Påfyllning av nytillkomna poster ----------------------------------------------------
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
			WHERE NOT EXISTS (																-- Används för att undvika dubbletter i DataWarehouse. Garanterar att inga rader dupliceras, oavsett ID-sekvens
				SELECT * FROM DimProduct d
				WHERE d.SKUNumber = p.StockItemID
			)

-- Skapar index efter inladdning
				CREATE INDEX IX_DimProduct_SKUNumber ON DimProduct(SKUNumber)

-- Test av inladdad data med Rollback:
-- SELECT COUNT(*) AS Antal FROM DimProduct
-- SELECT TOP 100 * FROM DimProduct
--ROLLBACK TRANSACTION
					COMMIT TRANSACTION
-----------------------------------------------------------------------------------------------------------------
-- 4. FactSales: Påfyllning av nytillkomna poster ----------------------------------------------------
BEGIN TRANSACTION

-- Tar bort eventuellt index innan inladdning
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
		;WITH NewSalesCTE AS (
			SELECT																									-- Vanlig SELECT räcker här eftersom vi utgår från att OrderLines är unik per rad
				ol.OrderLineID AS SourceOrderLineID,																-- Källnyckel från källdatan. Möjliggör snabb och exakt filtrering utan NOT EXISTS
				dc.CustomerKey,
				dsp.SalespersonKey,
				dp.ProductKey,
				CAST(FORMAT(o.OrderDate, 'yyyyMMdd') AS INT) AS OrderDateKey,
				ol.Quantity,
				ol.UnitPrice
			FROM WideWorldImporters.Sales.Orders o
			INNER JOIN WideWorldImporters.Sales.OrderLines ol		ON o.OrderID		 	    = ol.OrderID		-- Kopplar en order till enskilda orderrader
			INNER JOIN WideWorldImporters.Sales.Customers c			ON o.CustomerID			    = c.CustomerID		-- Hämtar CustomerID 
			INNER JOIN WideWorldImporters.[Application].People p	ON o.SalespersonPersonID	= p.PersonID		-- Hämtar SalespersonPersonID 
			INNER JOIN WideWorldImporters.Warehouse.StockItems s	ON ol.StockItemID			= s.StockItemID		-- Hämtar StockItemID (SKUNumber)

			-- JOIN mot DW-tabeller för att hämta surrogatnycklar
			INNER JOIN DimCustomer dc								ON dc.CustomerID			= c.CustomerID		-- Hämtar CustomerKey (surrogatnyckel) utifrån källdatans CustomerID
			INNER JOIN DimSalesPerson dsp							ON dsp.SalespersonPersonID	= p.PersonID		-- Hämtar SalespersonKey från surrogattabellen baserat på PersonID
			INNER JOIN DimProduct dp								ON dp.SKUNumber			    = s.StockItemID		-- Hämtar ProductKey utifrån SKUNumber (StockItemID)

			-- Endast nya försäljningar (filtrering med källnyckel)
			WHERE ol.OrderLineID > (SELECT ISNULL(MAX(SourceOrderLineID), 0) FROM FactSales)						-- Endast nya försäljningar, missar inte ordrar gjorda på samma dag som skulle kunna hända med OrderDateKey.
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
			FROM NewSalesCTE s

-- Återskapar index efter inladdning
					CREATE INDEX IX_FactSales_SourceOrderLineID  ON FactSales(SourceOrderLineID)
					CREATE INDEX IX_FactSales_CustomerKey		 ON FactSales(CustomerKey)
					CREATE INDEX IX_FactSales_SalespersonKey	 ON FactSales(SalespersonKey)
					CREATE INDEX IX_FactSales_ProductKey		 ON FactSales(ProductKey)
					CREATE INDEX IX_FactSales_OrderDateKey		 ON FactSales(OrderDateKey)

-- Kontrollera inladdningen:
--SELECT COUNT(*) FROM FactSales
--SELECT TOP 10 * FROM FactSales
--ROLLBACK TRANSACTION
						COMMIT TRANSACTION
