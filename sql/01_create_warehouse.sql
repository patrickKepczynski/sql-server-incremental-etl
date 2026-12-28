
-------------------------------------Script 1: Skapa databas WWI_DataWarehouse med tabeller-------------------------------------


--	Skapandet av WWI_DataWarehouse görs här enkelt med CREATE DATABASE.
--	I detta inlämningsprojekt nöjer vi oss med en enkel CREATE DATABASE-sats, 
--	eftersom vi fokuserar på datamodell, ETL-logik och BI-struktur, 
--	datamängderna är små, prestandan är inte kritisk, och vi kör lokalt.
--	WideWorldImporters är en statisk databas och ingen ny data kommer att tillkomma.

--	I produktion hade man istället högerklickat på Databases
--	och skapat databasen med följande inställningar:

--	Databasstorlek:
--	Kollat upp vad varje datatyp (inklusive längden av t.e.x. VARCHAR() ) skulle kunna ha för storlek i bytes.
--	Summerat alla kolumners storlek som TotalBytesPerTabell_NameX
--	Räknat storlek (TotalBytesPerTabell_NameX × antal rader) per tabell som StorlekPerTabell_NameX
--	Summerat TotalBytesPerTabell_NameX som TotalBytesSchema
--	Lagt till 30% för indexering: (TotalBytesSchema * 1.3) = TotalBytesSchemaWithIndex

--	Loggfilsstorlek:
--  Loggen bör vara ca 1/4 av databasens initiala storlek.
--  T.ex. om databasen sätts till 800 MB, bör loggen vara 200 MB

--	Autogrow:
--  Autogrow-inställningen sätts lämpligen till hälften av databasen
--  T.ex. om databasen sätts till 800 MB, bör Autogrow vara 400 MB.


-- Innan jag börjat med att designa denna databas har jag tagit fram alla tabeller, kolumner och datatyper etc. i databasen WideWorldImporters, 
-- för att bilda mig en uppfattning om vad som finns var i källdatabasen:

/*
USE WideWorldImporters
GO

SELECT 
    t.TABLE_SCHEMA + '.' + t.TABLE_NAME AS TableName,
    c.COLUMN_NAME,
    c.DATA_TYPE,
    c.CHARACTER_MAXIMUM_LENGTH,
    c.NUMERIC_PRECISION,
    c.NUMERIC_SCALE
FROM INFORMATION_SCHEMA.COLUMNS c
JOIN INFORMATION_SCHEMA.TABLES t
    ON c.TABLE_NAME = t.TABLE_NAME
    AND c.TABLE_SCHEMA = t.TABLE_SCHEMA
WHERE t.TABLE_TYPE = 'BASE TABLE'
ORDER BY t.TABLE_SCHEMA, t.TABLE_NAME, c.ORDINAL_POSITION
*/

-----------------------------------------------------------------------------------------------------------------
-- 1. -- Skapar databasen ---------------------------------------------------------------------------------------
CREATE DATABASE WWI_DW
GO

-- Använder databasen WWI_DW
USE WWI_DW
GO

-----------------------------------------------------------------------------------------------------------------
-- 2. -- Skapar DimDate -----------------------------------------------------------------------------------------

-- Tabell och procedur hämtad från föreläsning och scriptet "Skapa och fyll DimDate.sql".


-- Struktur för DimDate (alla datatyper så små som det går, typ Month kan bara vara 1-12 = tinyint)
create table DimDate
(
	DateKey int primary key,
	[Date] date, 
	FullDate varchar(25), 
	DayOfWeekName varchar(8), 
	DayOfWeekShort char(3), 
	DayOfWeekNumber tinyint, 
	DayNumberInMonth tinyint, 
	DayNumberInYear smallint, 
	[Week] tinyint,
	[MonthName] varchar(10),
	[MonthNameShort] char(3),
	[MonthNumber] tinyint,
	[Year-Month] char(7), 
	QuarterName char(2),
	QuarterNumber tinyint,
	[Year-QuarterName] char(7), 
	[Year-QuarterNumber] char(6), 
	[Year] smallint, 
	[Weekday] tinyint
)
go 

-- Lär känna data
/*
use WideWorldImporters
go

	SELECT MIN(OrderDate) FROM [Sales].[Orders]
	--FörstaOrder: 2013-01-01, här ska vårt DimDate starta.

	SELECT MAX(OrderDate) FROM [Sales].[Orders]
	--SistaOrder: 2016-05-31
*/


	--deklarera variabler
	-- declare @StartDate date = '2013-01-01'	 -- Första ordern är lagd 2013-01-01. 
									           	 --	Eftersom vi kör DimDate inuti en procedur med parameter, ska vi inte deklarera @StartDate här (den skickas in utifrån)

	declare @CurrentDate date = '2013-01-01'	 -- Loopen startar på första orderdatumet
	declare @EndDate date = '2025-12-31'		 -- Bra praxis är att ha @EndDate 10 år fram från @StartDate. Vi sätter @EndDate till 2025-12-31 istället för 2023-01-01
												 -- För att visa att DimDate ska täcka framtida transaktioner också. Vi kan alltid fylla på med "usp_FillDimDate" sedan
go 

-- Procedur för att fylla DimDate, den blir mer dynamisk då ( slipper skriva om koden varje gång)
-- drop proc usp_FillDimDate 
create proc usp_FillDimDate @StartDate date, @EndDate date 
as 
begin
	-- kontrollera att @datumen är rimliga 
	if @StartDate < '1950-01-01' 
	begin
		select 'Orimligt startdatum' as 'FEL'
		return
	end

	if @EndDate > dateadd(year, 25, getdate())
	begin
		select 'Orimligt slutdatum' as 'FEL'
		return
	end

	-- utgå från Currentdate 
	declare @CurrentDate date 
	set @CurrentDate = @StartDate

	-- växla till svenska
	set language svenska
	
	-- stäng av räknaren
	set nocount on 

	-- select 
	while @CurrentDate <= @EndDate		-- loop från startdatum till slutdatum
	begin
		insert into DimDate
			select 
				cast(format(@CurrentDate, 'yyyyMMdd') as int) as 'DateKey',		
				@CurrentDate as 'Date',			
				cast(format(@CurrentDate, 'D', 'sv-se') as varchar(25)) as 'FullDate', 
				DATENAME(weekday, @CurrentDate) as 'DayOfWeekName',
				LEFT(DATENAME(weekday, @CurrentDate), 3) as 'DayOfWeekShort',
				DATEPART(weekday, @CurrentDate) as 'DayOfWeekNumber',
				DAY(@CurrentDate) as 'DayNumberInMonth',
				DATEPART(dayofyear, @CurrentDate) as 'DayNumberInYear',
				DATEPART(iso_week, @CurrentDate) as 'Week',
				DATENAME(month, @CurrentDate) as 'MonthName',
				LEFT(DATENAME(month, @CurrentDate), 3) as 'MonthNameShort',
				MONTH(@CurrentDate ) as 'MonthNumber',
				format(@CurrentDate, 'yyyy-MM') as 'Year-Month',
				'Q' + DATENAME(QUARTER, @CurrentDate) as 'QuarterName',
				DATEPART(QUARTER, @CurrentDate) as 'QuarterNumber',
				CAST(YEAR(@CurrentDate) as char(4)) + '-Q' + DATENAME(QUARTER, @CurrentDate) as 'Year-QuarterName',
				CAST(YEAR(@CurrentDate) as char(4)) + '-' + DATENAME(QUARTER, @CurrentDate)  as 'Year-QuarterNumber',
				year(@CurrentDate ) as 'Year',    
				case 
					when DATEPART(weekday, @CurrentDate) <= 5 then 1			-- mån-fre = returnera 1
					else 0	-- lör-sön = returnera 0
					end as 'WeekDay'
				where cast(format(@CurrentDate, 'yyyyMMdd') as int) not in		-- kontroll att datumet inte finns sedan tidigare
					(
					select DateKey from DimDate
					)
	
		-- växla @CurrentDate till nästa dag
		set @CurrentDate = dateadd(day, 1, @CurrentDate)
	end


	-- växla tillbaka till engelska
	set language english

	-- slå på räknaren igen
	set nocount off 

end
go 

-----------------------------------------------------------------------------------------------------------------
-- 3. Dataoptimeringsanalys för DimCustomer ---------------------------------------------------------------------
/* 
use WideWorldImporters
go

	SELECT MAX(CustomerID) AS MaxCustomerID FROM Sales.Customers	--Letar fram maxlängd på befintligt CustomerID
	--Maxlängd CustomerID:1061

	SELECT TOP 1 CustomerName, LEN(CustomerName) AS NameLength		--Letar fram maxlängd på befintliga kunder
		FROM Sales.Customers
		ORDER BY LEN(CustomerName) DESC
	--Maxlängd CustomerName:38 char

	SELECT TOP 1 CustomerCategoryName, LEN(CustomerCategoryName) AS NameLength		--Letar fram maxlängd på CustomerCategoryName
		FROM Sales.CustomerCategories
		ORDER BY LEN(CustomerCategoryName) DESC
	--Maxlängd CustomerCategoryName: 16 char
*/

-- Skapar DimCustomer --
CREATE TABLE DimCustomer (
    CustomerKey SMALLINT IDENTITY(1,1) PRIMARY KEY NOT NULL,		    -- Surrogatnyckel, SMALLINT räcker då max CustomerID i källan = 1061, , därmed blir det SMALLINT på på övriga heltal i tabellen
    CustomerID SMALLINT NOT NULL,						    
    CustomerName NVARCHAR(50) NOT NULL,									-- Max var 38 i källan (+ marginal för framtida variationer)
    CustomerCategoryName NVARCHAR(50)									-- Max var 16 i källan (+ marginal för framtida variationer), NULL tillåts då det kan finnas kunder utan kategori i framtiden
)
-----------------------------------------------------------------------------------------------------------------
-- 4. Dataoptimeringsanalys för DimSalesPerson ------------------------------------------------------------------
/* 
use WideWorldImporters
go

	SELECT MAX(SalespersonPersonID) AS MaxSalespersonID FROM Sales.Orders	--Letar fram maxlängd på befintligt SalespersonPersonID
	--Maxlängd SalespersonPersonID:20

	SELECT TOP 1 FullName, LEN(FullName) AS NameLength		-- Letar fram maxlängd på CustomerCategoryName
	FROM Application.People
	ORDER BY LEN(FullName) DESC
	--Maxlängd FullName:29 char
*/

-- Skapar DimSalesPerson --
CREATE TABLE DimSalesPerson (
    SalespersonKey TINYINT IDENTITY(1,1) PRIMARY KEY NOT NULL,		-- Surrogatnyckel, TINYINT räcker (gräns = 255), , därmed blir det TINYINT på på övriga heltal i tabellen
    SalespersonPersonID TINYINT NOT NULL,					
    Lastname NVARCHAR(30)  NOT NULL,								-- 2/3 av Fullname
    Fullname NVARCHAR(50)  NOT NULL									-- Samma logik som CustomerName
)
-----------------------------------------------------------------------------------------------------------------
-- 5. Dataoptimeringsanalys för DimProduct ----------------------------------------------------------------------
/* use WideWorldImporters
go

	SELECT MAX(StockItemID) AS MaxProductID FROM Warehouse.StockItems
	--Maxlängd ProductID:227


	SELECT TOP 1 StockItemName, LEN(StockItemName) AS NameLength
	FROM Warehouse.StockItems
	ORDER BY LEN(StockItemName) DESC
	--Maxlängd StockItemName:85 char
*/

-- Skapar DimProduct --
CREATE TABLE DimProduct (
    ProductKey SMALLINT IDENTITY(1,1) PRIMARY KEY NOT NULL,			-- Surrogatnyckel, SMALLINT räcker då max StockItemID i källan = 227, , därmed blir det SMALLINT på på övriga heltal i tabellen (gräns = 32 767 )					    
    SKUNumber SMALLINT NOT NULL,								    -- Laddas sedan in från StockItemID i WWI, fungerar som "ProductID"
    ProductName NVARCHAR(100) NOT NULL								-- rimligt då max i källan är 85 (+ marginal för framtida variationer)
)

-----------------------------------------------------------------------------------------------------------------
-- 6. Dataoptimeringsanalys för FactSales -----------------------------------------------------------------------
/* use WideWorldImporters
go

	SELECT COUNT(*) AS AntalRader FROM Sales.OrderLines
	--Antal försäljningar: 231 412

		SELECT MAX(Quantity) AS Quantity FROM Sales.OrderLines
	--Max Quantity: 360

*/

-- Skapar FactSales --
CREATE TABLE FactSales (
    SalesKey INT IDENTITY(1,1) PRIMARY KEY NOT NULL,		-- Surrogatnyckel, INT är ett klokt val med tanke på att antal befintliga försäljningar är 230K+ och vi räknar med att ETL-processen kommer fylla på ytterligare i Script 3. 
    CustomerKey SMALLINT NOT NULL,							-- Matchar datatypen i DimCustomer
    SalespersonKey TINYINT NOT NULL,						-- Matchar datatypen i DimSalesPerson
    ProductKey SMALLINT NOT NULL,							-- Matchar datatypen i DimProduct
    OrderDateKey INT NOT NULL,								-- Matchar DimDate, formatet yyyyMMdd kräver minst 8 siffror (INT är nödvändigt)
    Quantity SMALLINT NOT NULL,								-- Maxvärde i källan är 360. SMALLINT (gräns 32 767) bedöms rimligt
    UnitPrice DECIMAL(10,2) NOT NULL,						-- Priset vill man gärna ha i decimalform och kan avrunda sedan i PowerBI etc.
    Sales AS (Quantity * UnitPrice) PERSISTED NOT NULL,		-- Beräknad kolumn. PERSISTED lagrar värdet fysiskt för bättre prestanda vid läsning
    SourceOrderLineID INT NOT NULL UNIQUE,					-- Källnyckel från källsystemet. Möjliggör snabb och exakt filtrering utan NOT EXISTS. Unik per rad, vilket ger inkrementell ETL utan risk för dubbletter
    FOREIGN KEY (CustomerKey) REFERENCES DimCustomer(CustomerKey),
    FOREIGN KEY (SalespersonKey) REFERENCES DimSalesPerson(SalespersonKey),
    FOREIGN KEY (ProductKey) REFERENCES DimProduct(ProductKey),
    FOREIGN KEY (OrderDateKey) REFERENCES DimDate(DateKey)
)



