import SwiftUI

struct TutorialView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: PortfolioViewModel // <-- NOUVEAU : Requis pour connaître la devise
    let currentTab: AppTab // Le tutoriel s'adapte !
    
    var tutorialContent: (title: String, icon: String, text: String) {
        let sym = AppCurrency(rawValue: viewModel.preferredCurrency)?.symbol ?? "€"
        
        switch currentTab {

        case .overview:
            return (
                "Overview",
                "house.fill",
                """
                **Your Daily Home Base**
                The Overview page answers three questions in a few seconds: *How is my portfolio doing? What is moving today? What do I need to do?* It opens by default when you launch BlueChip. For the detailed breakdown of your holdings, head to Composition.

                **The 8 Key Cards**
                • **Total Portfolio:** market value of your positions plus your cash, in your preferred currency (\(sym)).
                • **Today:** how much your total capital moved since the last value of the previous day, in \(sym) and %.
                • **Unrealized P/L:** your total capital minus what you put in (your Initial Investment, or the cost of your positions if none is set).
                • **YTD Performance:** your return since January 1st, compared with the S&P 500 over the same period.
                • **Dividends (next 12 months):** net dividends your current positions should pay over a year, after your dividend tax.
                • **Annualized Return:** your average yearly return since your first transaction (shown as a total return while you have less than one year of history).
                • **From All-Time High:** how far your performance is below its best level ever. 0% means you are at a new high.
                • **Cash Available:** money not invested yet, and its share of your portfolio.
                **Click any card** to see how it is calculated.

                **Quick Actions & Page Shortcuts**
                The first row lets you add a position, a transaction, an event, a thesis note or a to-do, search a ticker or refresh prices in one click. The second row opens any page of the app directly.

                **The Portfolio Curve**
                Your portfolio history is rebuilt automatically from your **transactions** and Yahoo Finance prices, so it is only as accurate as your transaction list.
                • **Value** shows what your portfolio is worth in \(sym), deposits included: adding money makes the curve go up.
                • **Performance** shows only what your investments earned (time-weighted return, base 100): deposits and withdrawals are neutralised. 117 means +17%. This is the mode to use when comparing yourself with an index.
                • Choose a period from **1D** to **ALL**, or **Custom** dates. 1D and 1W use intraday prices.
                • **Compare** adds market indices (S&P 500, Nasdaq 100, MSCI World…). Click an index in the legend to hide or show it.
                • **Click and drag** on the curve to measure the move between two dates. Use the magnifying glass to open the chart in full screen.

                **Today's Moves**
                Every position with its price, its change since yesterday's close, its **impact** on your portfolio in \(sym) (change × your shares) and its weight. Positions are sorted from the best to the worst contributor. Click a ticker to open its Stock Detail.

                **To Do**
                Your own reminders, like Apple's Reminders app. Type a task and press Return, or use **⌘ + D** to open the full editor with notes, a date and a time. You get a **notification** at the chosen time (or at 9:00 if you only set a date). Overdue tasks turn red. Tick the circle to complete a task, double-click it to edit it, right-click to delete it.

                **Next 30 Days**
                Upcoming events from your Calendar (earnings, dividends, annual results…) with a countdown, plus the net dividends expected this month.

                **Period Analysis**
                Pick a period (1M to ALL) at the top right of the block. Three panels then analyse it:
                • **Contributors:** which positions made or lost you the most money, in \(sym), from price gains whether realized or not (dividends are not included, as they are tracked by month in the Dividends page). Positions you sold appear in grey.
                • **Risk:** volatility (how much the portfolio swings in a year), deepest drop, Sharpe ratio (return for each unit of risk), beta and correlation with the S&P 500, best and worst days. Each line has a simple label (Low / Medium / High…), hover it for an explanation.
                • **Currency Effect:** how much of your result comes from exchange rates rather than from the stocks themselves, how each currency moved, and how much of your portfolio is exposed to it.

                **Monthly Returns**
                A heatmap of your time-weighted return for every month and every year: green months are gains, red months are losses, the stronger the color the bigger the move. The **Avg** row shows your average return for each calendar month.

                **Portfolio Health**
                Four scores, each with its details. Click a block to open the matching page.
                • **Diversification:** how spread out your money is (largest position, top 3, sectors, countries, "effective" number of positions).
                • **Quality:** your Fundamentals scores, weighted by position size.
                • **Valuation:** the share of your money invested in stocks trading below your fair price.
                • **Thesis Coverage:** how complete your investment theses are, and which positions are under review, broken or missing a thesis.

                **AI Copilot Chat**
                Ask the assistant anything about your portfolio at the bottom of the page. It knows your positions, today's moves and your theses. Your conversation is saved until you clear it.

                **Privacy Mode**
                Press **⌘ + K** to blur every amount, percentage and date on the page.
                """
            )

        case .composition:
            return (
                "Composition",
                "chart.pie.fill",
                """
                **The Central Command Center of Your Portfolio**
                The Composition page serves as your high-level dashboard, providing a holistic and comprehensive snapshot of your overall invested capital, available cash, and total unrealized returns.
                
                **The Executive Dashboard**
                At the top of the page, you will find 8 key metric cards. 
                • **Manual Inputs:** You only need to manually update two metrics. Click the pencil icon on the **Cash** card to log your available liquidity, and the **Initial Investment** card to track your total out-of-pocket deposits.
                • **Automated Metrics:** The remaining six cards (Total Value, Unrealized P/L, Positions count, Annual Dividends, etc.) are calculated automatically in real-time based on your holdings and live market data!
                
                **Custom Portfolio Goals**
                Just below the dashboard, you can track your overarching financial objective using the Goal Progress Bar. **Double-click** the bar to configure it. You can choose to track either your *Initial Investment* milestone or your *Total Portfolio Value* objective. Simply enter your target amount, and the progress bar will automatically update as your wealth grows.
                
                **Adding & Managing Assets**
                To register a new holding, click the **+ Add** button at the top right of the application (or use the shortcut **⌘ + N**). You will need to provide:
                • **Asset Information:** Ticker, Name, Country, Sector, and Market Cap. Any Yahoo Finance product works: stocks (AAPL), ETFs (IWDA.AS), funds, crypto (BTC-EUR) or commodities. The search shows the type of each result.
                • **Investment Details:** Your exact Quantity, Average Cost (PRU), and Purchase Date.
                • **Dividend Data (Optional):** Annual Dividend per share, 5Y Growth rate, and payout months.
                
                *(Note: Live pricing and USD/EUR FX rates are fetched automatically based on the ticker!)*
                
                To modify an existing asset, simply **double-click** its row in the main table.
                
                **Interactive Positions Table**
                Your holdings are displayed in a powerful data table. You can dynamically sort your portfolio by clicking on any column header (e.g., sort by P/L %, Total Value, or Ticker). Click the exact same column header again to reverse the sorting order (ascending/descending).
                
                **Visual Analytics & Charts**
                Scroll down to explore 16 institutional-grade diagnostics:
                • **Weight by Position:** A classic donut chart breaking down the exact percentage each individual stock represents in your overall portfolio.
                • **Macro Allocation (Geography, Sector, Market Cap):** Three dedicated donut charts analyzing your structural diversification by country, industry sector, and company size.
                • **Asset Classes:** A donut chart splitting your portfolio into Stocks, ETFs, Funds, Crypto, Commodities and Cash. The type of each line is detected automatically from Yahoo Finance.
                • **Performance by Asset Class:** One bar per asset class showing its unrealized P/L. Hover a bar to see the P/L in % and currency, the value, the invested amount and the weight.
                • **Concentration:** The cumulative weight of your positions, from the largest to the smallest, with a 50% marker. The tiles above show the weight of your Top 1, 3, 5 and 10 positions and your *effective* number of positions (how many equal-sized lines would give the same concentration). Hover the curve for each position's details.
                • **Position Size Distribution:** How many positions fall into each weight range (< 2%, 2–5%, 5–10%, 10–20%, > 20%). Hover a bar to see the share of the portfolio they hold and which tickers they are.
                • **Currency Exposure:** A donut chart revealing your underlying foreign exchange (FX) risk across different currencies, including your available cash.
                • **Estimated Asset Correlation:** A heatmap matrix estimating how your assets move in relation to one another to ensure true structural diversification.
                • **Avg Cost vs Current Price:** A comparative bar chart mapping your Average Cost (PRU) directly against the live Current Price for every holding.
                • **Return on Investment (P/L):** A dual-axis combo chart tracking your unrealized performance in both absolute Currency and percentage terms.
                • **Weight vs Unrealized Performance:** A crucial scatter plot ensuring your heaviest portfolio allocations are actually generating the highest returns.
                • **Capital Status:** A donut chart showing what proportion of your originally invested capital is currently generating a positive return versus running at a loss.
                • **Performance Heatmap:** An interactive treemap scaling your holdings by portfolio weight and dynamically color-coding them by their performance intensity.
                • **Daily P/L by Holding Period:** A bar chart tracking the daily equivalent return for each position based on how long you've held it in your portfolio.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )

            
        case .fundamentals:
            return (
                "Fundamentals",
                "building.2.fill",
                """
                **The Ultimate Stock Quality Screener**
                The Fundamentals page is a powerful, fully customizable screener designed to evaluate the intrinsic quality of your portfolio. Rather than relying on generic external ratings, you build your own scoring engine to rank your stocks based on the financial metrics that matter most to your strategy.
                
                **The Executive Dashboard**
                At the top of the page, the 8-card dashboard is generated **entirely automatically** based on your screener data. It provides an instant snapshot of your portfolio's average quality score, your highest-rated stock, and the specific fundamental categories where your portfolio excels or lags.
                
                **Building Your Scoring Engine**
                Click the **+ Add Criterion** button to create a new metric (e.g., Gross Margin, P/E Ratio, Payout Ratio).
                • **Data Types:** You can flexibly define each criterion to be evaluated as a Boolean (Yes/No condition), a Percentage, or a standard Numeric Value.
                • **Scoring Thresholds:** For numeric and percentage metrics, you define two targets: a Premium Threshold and a Standard Threshold. Meeting these targets awards points to the stock, multiplied by the weight you assign to the metric.
                • **Reference Links:** You can attach a dynamic web link to any criterion. When it's time to enter data for a holding, a built-in shortcut will instantly open your preferred financial website directly to that specific ticker's metrics page.
                • **Custom Sections & Layout:** Group your criteria into logical categories (e.g., *PROFITABILITY, GROWTH, DEBT*) and use the **Reorder Layout** button to seamlessly drag and drop your columns into your preferred order.
                
                **Data Entry & Portfolio Weighted Averages**
                Click on any cell in the spreadsheet to input the financial data for a specific stock. The system will instantly color-code the result (Green for Premium, Blue for Standard, Red for Failed) and recalculate the stock's total score.
                To modify an existing criterion's underlying rules or weight, simply **double-click** its column header in the table.
                At the bottom of the spreadsheet, the **WEIGHTED AVG** row calculates the true fundamental health of your entire portfolio by weighting each stock's score according to its actual capital allocation.
                
                **Visual Analytics & Charts**
                Scroll down to explore 6 dynamic, institutional-grade visualizations:
                • **Quality Score Comparison:** A clear, ranked bar chart of your stocks based on their total fundamental score.
                • **Score Composition Profile:** A stacked bar chart breaking down exactly how each stock earns its points across your custom sections.
                • **Quality Matrix (Score vs Weight):** A crucial scatter plot ensuring your heaviest portfolio weights are correctly allocated to your highest-quality stocks.
                • **Stock Quality by Segment:** A comparative line chart to easily identify which stocks dominate specific fundamental categories.
                • **Weighted Portfolio Scorecard:** A polar area chart summarizing the macro-fundamental health of your overall portfolio.
                • **Stock Radar Profiles:** A classic radar web comparing the multi-dimensional footprint of your individual holdings.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )
        
        case .growth:
            return (
                "Growth",
                "chart.line.uptrend.xyaxis",
                """
                **The Wealth Accumulator Engine**
                The Growth page is your long-term performance tracker. It isolates your out-of-pocket deposits from pure market returns to reveal your true compounding trajectory over time.
                
                **The Executive Dashboard**
                At the top of the page, 8 fully automated metric cards provide a real-time summary of your capital appreciation. You can instantly track your Current Wallet Value, Total Invested Capital, and All-Time Returns. Advanced metrics like your Compound Annual Growth Rate (CAGR), Average Yearly Returns, and Best Year Return are continuously recalculated as your portfolio evolves.
                
                **Custom Annual Targets**
                Just below the dashboard, you can monitor your performance against your personalized annual goal. **Double-click** the progress bar to configure whether you want to target a specific *Percentage Return (%)* or an *Absolute Amount (\(sym))* for the ongoing year.
                
                **Portfolio Structure & Gains**
                Three side-by-side donut charts break down your exact wealth composition:
                • **Cash vs Stocks:** Visualizes your deployment ratio (Dry Powder vs Invested Capital).
                • **Value Source:** Separates your net deposits from your market-generated gains.
                • **Gains Source:** Breaks down your total gains between collected Dividends and pure Capital Appreciation.
                
                **Capital Growth History (The Spreadsheet)**
                This table is the engine of the Growth page. To make it work, you must manually input three values for each past year: **Start Wallet**, **Invested** (Net deposits during the year), and **End Wallet**. The system will automatically calculate your exact Return in \(sym) and % for each year. 
                *(Note: The current year's End Wallet is automatically synced to your live portfolio value!).*
                To adjust the timeline of this table, open your **Preferences (⌘ + ,)** and set your *Investment Start Year*. The table will automatically generate rows from that specific year up to the present day.
                
                **Advanced Growth Analytics**
                Scroll down to explore 6 advanced institutional-grade charts based on your spreadsheet data:
                • **Annual Returns:** A dual-axis combo chart tracking your absolute (\(sym)) and relative (%) performance year-over-year.
                • **Invested vs Portfolio Value:** An area chart visualizing the widening gap between what you put in and what it's worth.
                • **Wealth Accumulation Waterfall:** A clear step-by-step bridge showing exactly how your initial capital grew into your current wealth.
                • **MoIC Trend:** Tracks your *Multiple on Invested Capital* (Money on Money), showing how many times you've multiplied your out-of-pocket cash.
                • **The Tipping Point:** A bar chart comparing your active effort (Contributions) against passive market returns. Watch for the year your money starts working harder than you do!
                • **The Compounding Stack:** A 100% stacked bar chart revealing how investment growth eventually snowballs and overtakes your principal capital.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )

        case .dividends:
            return (
                "Dividends",
                "banknote.fill",
                """
                **The Passive Income Engine**
                The Dividends page is your ultimate cash flow command center. It bridges the gap between your theoretical projected yields and your actual out-of-pocket cash collected, allowing you to master your passive income snowball.
                
                **The Executive Dashboard**
                At the top of the page, 8 fully automated metric cards summarize your cash flow health. You can instantly track your *Total Received (All Time)*, *Projected Annual Income*, and *Projected Portfolio Yield*. The dashboard also monitors your momentum by calculating your *YoY Growth* against last year, your *Avg. Monthly* income, and highlighting your *Best Year* on record.
                
                **Custom Income Targets**
                Set a personalized passive income goal using the progress bar. **Double-click** the bar to toggle your objective: you can either aim for a target *Portfolio Yield (%)* or a flat *Annual Expected Dividends (\(sym))* amount.
                
                **Projected Analytics**
                Two forward-looking charts map out your portfolio's potential:
                • **Expected Monthly Income:** A bar chart comparing your Gross vs Net expected payouts for all 12 months based on your current holdings.
                • **Current Stock Yield:** A visual ranking of your individual stocks by their current dividend yield.
                
                **This Month's Payout Radar**
                A dedicated, interactive tracker for the current ongoing month. The system automatically identifies which stocks are scheduled to pay you and exactly how much you should expect. Use the mini-table to log the actual cash you receive, and watch your monthly progress donut chart fill up to 100%!
                
                **Manual Dividend Tracker (The Spreadsheet)**
                This is your core accounting tool for historical tracking. Simply input the net dividends you receive each month (Jan-Dec) for every year, and the table will automatically calculate your annual totals. 
                *(Note: To adjust the timeline of this table, open your **Preferences (⌘ + ,)** and set your 'Investment Start Year'. The spreadsheet will generate rows from that date up to the current year).*
                
                **Advanced Income Analytics**
                Scroll down to explore 8 advanced visualizations powered by your spreadsheet data:
                • **Received This Year & Annual Received History:** Two bar charts tracking your manual monthly receipts for the current year, and your macro year-over-year progression.
                • **Total Dividends by Position & Yield On Cost (YOC):** Discover which stocks are your biggest cash cows, and track your true YOC (how much your dividend has grown relative to your original purchase price).
                • **All-Time History & Trend:** A majestic area chart mapping your entire dividend journey since inception, complete with an algorithmic trendline.
                • **Dividend Calendar Heatmap:** A visual matrix showing exactly which stocks pay during which months, highlighting payout concentration risks.
                • **Cumulative Monthly Seasonality:** Aggregates your all-time data to reveal your strongest and weakest payout months historically.
                • **Dividend Growth Rate (YoY DGR):** A line chart tracking the crucial year-over-year percentage increase of your total dividends, showing the true speed of your compounding engine.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )
            
        case .valuation:
            return (
                "Valuation",
                "scale.3d",
                """
                **The Intrinsic Value Command Center**
                The Valuation page is your dedicated pricing and risk assessment engine. It empowers you to look beyond daily market noise by evaluating your holdings through strict fundamental pricing models, historical multiples, and cash flow yields.
                
                **The Executive Dashboard**
                At the top of the page, the 8-card dashboard is generated **entirely automatically** based on the data you provide. It delivers an instant macro-snapshot of your portfolio's valuation health, revealing the number of Undervalued Stocks, the Average Fair Price Upside, and comprehensive portfolio-wide multiples such as the Average Current P/E, Historical 10Y P/E, and PEG Ratio.
                
                **Risk Controls & Global Data Links**
                Just below the dashboard, you have total control over your pricing conservatism:
                • **Global Margin of Safety:** Use the slider to enforce a strict discount (adjustable from 0% up to 50%) across all your intrinsic value calculations. A 20% margin means you demand a 20% discount on the fair price before considering a stock undervalued.
                • **Global Data Links:** Configure your preferred financial research websites (e.g., GuruFocus, TipRanks, FinanceCharts). By using the `{ticker}` tag in the URL, the system will automatically generate dynamic shortcuts in the edit menu to instantly pull external valuation data for any specific stock!
                
                **Valuation Spreadsheets**
                Your data is organized into two comprehensive tables. To input or update metrics for any holding, simply **double-click** its row in either table:
                • **Price Valuation Models:** Track the Current Price against Analyst Targets, GuruFocus estimates, and TipRanks consensus to determine your blended Fair Price and ultimate Upside.
                • **Multiples & Yields:** Monitor crucial pricing metrics including Current P/E, Forward P/E, 10-Year Historical P/E, Price-to-FCF, PEG Ratio, Earnings Yield, and FCF Yield.
                
                **Visual Analytics & Charts**
                Scroll down to explore 8 sophisticated, institutional-grade visual diagnostics:
                • **Price vs Analyst Consensus:** A comparative bar chart mapping the current price against your external fair value estimates.
                • **Historical PE Valuation Gauge:** A bullet chart pinpointing where a stock's current P/E sits relative to its 10-Year historical average.
                • **Yield Barometer (Earnings vs Cash):** A direct comparison of Earnings Yield versus Free Cash Flow (FCF) Yield.
                • **Quality Matrix (Cash vs Accounting):** A scatter plot separating true cash-generating machines from paper-profit illusions.
                • **PEG Ratio Matrix (Price vs Growth):** Evaluates if you are overpaying for growth (GARP analysis).
                • **Portfolio Discount Heatmap:** A visual treemap scaling your holdings by portfolio weight and color-coding them by their Margin of Safety upside.
                • **Current vs Target Price:** A visual gap analysis between where the stock trades today and your ultimate price target.
                • **Valuation Range Distribution:** A donut chart classifying your deployed capital into Deep Value, Fairly Valued, and Overvalued territories.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )

        
        case .projection:
            return (
                "Projections",
                "chart.xyaxis.line",
                """
                **The Future Wealth Simulator**
                The Projections page is your financial time machine. It uses your historical portfolio data and advanced compounding algorithms to forecast your future net worth and passive income over a multi-decade horizon.
                
                **The Executive Dashboard**
                At the top of the page, the 8-card dashboard provides an instant **fully automated** comparison between your portfolio today and its projected terminal value. 
                • The top row contrasts your *Current Portfolio Value* against your *Projected Value* at the end of the horizon, displaying the *Portfolio CAGR Used* and the exact *Projected Capital Gain*.
                • The bottom row focuses on cash flow, comparing your *Current Annual Div.* to your *Projected Div.*, alongside your *Weighted 5Y Div Growth* rate and your future *Projected Monthly Div.*
                
                **Projection Parameters & Assumptions**
                You have complete control over the variables that dictate your compounding trajectory:
                • **Time Horizon:** Use the slider to set your forecasting period (from 5 up to 50 years).
                • **Capital CAGR & Dividend Growth:** The system automatically calculates and applies your portfolio's real historical rates. However, you can manually override these to stress-test more conservative or aggressive scenarios.
                • **Monthly Contributions:** Toggle this on to simulate injecting fresh capital into your portfolio every month.
                • **DRIP (Reinvest Dividends):** Toggle this to activate the ultimate snowball effect, where your generated dividends automatically buy more shares to compound your returns.
                • **Adjust for Inflation:** Toggle this to discount your future terminal values by an annual inflation rate, revealing your true "Real" purchasing power rather than just "Nominal" numbers.
                
                **Visual Analytics & Charts**
                Scroll down to explore 4 institutional-grade forecasting models:
                • **Portfolio Capital Growth:** An area chart mapping your portfolio's total projected value alongside pure capital gains over the time horizon.
                • **Annual Dividend Income Growth:** A dual-axis chart tracking the exponential rise of your Gross Annual Dividends and your Monthly Equivalent payouts.
                • **Total Cumulative Dividends Collected:** An area chart visualizing the massive snowball effect of all cash generated and collected throughout the entire period.
                • **Projected Yield On Cost (YOC):** A vital trend line showing how your dividends scale relative to your out-of-pocket invested capital (watch for the 100% line where your portfolio effectively pays for itself!).
                
                **Year-by-Year Projection Schedule**
                At the bottom of the page, a dynamic accounting table automatically generates a detailed row for every single year of your chosen horizon. It provides a transparent, year-by-year breakdown of your projected Portfolio Value, Cumulative Gain, and Expected Income.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )

        case .simulation:
            return (
                "Simulation",
                "slider.horizontal.3",
                """
                **The Ultimate Sandbox Environment**
                The Simulation page is your risk-free testing ground. It creates an isolated, identical clone of your current portfolio, allowing you to test theoretical trades, rebalancing strategies, and cash deployments without ever altering your real accounting data.
                
                **The Executive Dashboard**
                At the top of the page, 8 fully automated metric cards provide a direct, side-by-side comparison between Reality and your Sandbox. Instantly evaluate how your theoretical trades impact your *Total Portfolio Value*, *Available Cash*, *Annual Expected Dividends*, and *Total Portfolio Yield*.
                
                **The Sandbox Workbenches**
                Below the dashboard and the Action Log, you will find two comparative tables:
                • **Current Portfolio (Left):** A read-only snapshot of your actual, real-world holdings and weights.
                • **Simulated Sandbox (Right):** Your interactive testing environment. 
                
                **Executing Simulated Trades**
                Use the control icons above the Sandbox table to manipulate your theoretical portfolio:
                • **Modify Cash (Coin Icon):** Add or remove simulated cash (e.g., simulating a new salary deposit or a major withdrawal).
                • **Add/Edit Position (+ Icon):** Simulate buying a new stock or selling an existing one. Enter the Ticker, click 'Fetch Price' for live data, and input the exact number of shares. You can also specify the *Net Dividend / Share* and *Sector*.
                • **Taxes & Fees Calculator:** The simulation is hyper-realistic. You can input exact *Broker Taxes* and *Country Taxes* (either as a flat \(sym) amount or as a %) to see the true *Net Cash Impact* of your theoretical trade.
                • **Reset (Arrow Icon):** Instantly wipe all theoretical trades and reset the Sandbox to strictly match your current real portfolio.
                
                *Note: Every trade you make is recorded in the **Sandbox Actions Log** just above the tables, complete with a convenient "Undo" button to revert any specific action!*
                
                **Comparative Visual Analytics**
                Scroll down to explore 8 comparative charts showing the before-and-after impact of your decisions:
                • **Weight by Position:** Two side-by-side donuts comparing your current vs simulated stock concentration.
                • **Sector Allocation:** Evaluate how your simulated trades alter your macro sector exposure.
                • **Total Value & Yield Impact:** Two clear bar charts contrasting your absolute Wealth (\(sym)) and your Portfolio Yield (%) before and after the trades.
                • **Simulated Cash Allocation & Dividends:** Two final donuts visualizing exactly where your freshly deployed cash was allocated and which positions are generating your new simulated dividends.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )
            
        case .watchlist:
            return (
                "Watchlist",
                "eye.fill",
                """
                **The Prospective Command Center**
                The Watchlist page is your dedicated scouting environment. It allows you to monitor potential future investments, evaluate their intrinsic value, and strictly compare their fundamental quality against the assets you already own in your portfolio.
                
                **The Executive Dashboard**
                At the top of the page, an 8-card dashboard is generated **entirely automatically** based on your tracked stocks. It provides an instant macro-snapshot of your prospective targets, revealing the number of Undervalued Companies, Average Target Upside, Average PEG Ratio, and highlighting your ultimate 'Top Pick' based on Fair Price upside.
                
                **Risk Controls & Data Sourcing**
                Just below the dashboard, you have total control over your monitoring tools:
                • **Margin of Safety:** Use the slider (adjustable from 0% up to 50%) to enforce a strict discount on your Fair Price calculations across the entire watchlist.
                • **Live Data Fetching:** Click the **Fetch Prices** button to instantly update the current market price of all your tracked stocks.
                • **Global Data Links:** Configure your preferred financial research websites (e.g., GuruFocus, TipRanks). The system uses the `{ticker}` tag to generate dynamic shortcuts, allowing you to open web pages for specific stock metrics with a single click!
                
                **Watchlist Valuation Table**
                Your prospective stocks are organized in a powerful, interactive data table. You can instantly sort the list by any column—such as Fair Price, Forward P/E, PEG, or Upside—to bubble the best bargains to the top. To modify a stock's metrics or target prices, simply **double-click** its row.
                
                **Valuation Visual Analytics**
                Scroll down to explore 4 dedicated chart modules for your prospective stocks:
                • **Valuation & Target Prices Comparison:** A bar chart mapping the current price against your external fair value estimates.
                • **PE Valuation (Current vs Fwd vs 10Y):** Evaluates if the stock is historically cheap and expected to grow.
                • **PEG Ratio Analysis:** A targeted chart hunting for growth at a reasonable price (PEG ≤ 1.0).
                • **Potential Upside %:** Compares the specific percentage gap to your Target Price versus your Fair Price.
                
                **Quality Analysis Laboratory**
                At the bottom of the page lies the Laboratory. This section strictly uses the custom scoring engine and criteria you built on the **Fundamentals** page to analyze a prospective stock!
                • **Strengths (+) & Weaknesses (-):** Select a watchlist stock from the dropdown. The system will automatically compare its fundamental metrics against the *weighted average of your actual portfolio*, generating a clear list of fundamental strengths and weaknesses.
                • **Analyzed Stock vs Portfolio Avg:** A direct bar chart comparing the total quality score of the prospective stock against your current portfolio's average score.
                • **Stock Radar Profile:** A stunning spider web chart contrasting the multi-dimensional fundamental footprint of the targeted stock against your existing holdings.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )
            
        case .exposure:
            return (
                "Exposure",
                "globe.europe.africa.fill",
                """
                **The Global Risk Command Center**
                The Exposure page is your macroeconomic risk manager. Instead of simply looking at where a company is headquartered, it dives deep into actual geographic revenue streams to reveal your true geopolitical footprint and foreign exchange (FX) risks.
                
                **The Executive Dashboard**
                At the top of the page, 8 fully automated metric cards instantly quantify your global diversification. The dashboard automatically calculates your *Weighted USA Exposure* versus *Rest of World (ROW)*, tracks the percentage of *Unassigned Revenue* in your portfolio, and estimates your overall *FX Risk* (non-USA exposure). It also monitors your data quality by tracking how many stocks are *Fully Mapped* to 100%.
                
                **Macro Rankings & FX Matrices**
                Just below the dashboard, two automated modules summarize your risk concentrations:
                • **Top Dominant Markets:** Ranks your absolute highest regional exposures across your entire portfolio.
                • **FX Risk Matrix:** Automatically groups your global revenues into major currency zones (USD/Americas, EUR-GBP/EMEA, JPY-CNY/Asia, and Emerging Markets) to highlight potential currency headwinds or tailwinds.
                
                **Revenue Segmentation Table & Data Sourcing**
                Your stocks are listed in a massive, interactive geographic matrix. To map a stock's revenue, **double-click** its row.
                • Inside the editor, a convenient **Safari icon** dynamically links you to the stock's GuruFocus summary page to easily fetch geographic revenue data.
                • Add specific *Revenue Segments* (e.g., "China", "Europe") with their exact percentage, and toggle whether they classify as "USA" or "ROW". A built-in progress bar ensures you never exceed 100% total revenue!
                
                **Visual Analytics & Charts**
                Scroll down to explore 4 institutional-grade geographical diagnostics:
                • **Weighted Portfolio Exposure:** A macro donut chart visualizing your total capital balance between the United States and the Rest of the World.
                • **Detailed Geographic Breakdown:** An interactive 100% stacked bar chart dissecting the regional revenue components of every single stock in your portfolio.
                • **Global Exposure Heatmap (Treemap):** A stunning spatial visualization where block sizes represent your actual portfolio weight, instantly highlighting your most dominant geographic bets.
                • **Sector × Geography Risk Matrix:** A heat-mapped intersection of your industries and regions. It specifically flags dangerous structural concentrations (e.g., having 30% of your portfolio exclusively in Asian Technology) by turning orange for high-risk zones.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )
            
        case .transactions:
            return (
                "Transactions",
                "arrow.left.arrow.right",
                """
                **The Behavioral & Cash Flow Ledger**
                The Transactions page is your centralized accounting book. It provides a complete, chronological audit trail of every deposit, withdrawal, buy, and sell order you execute, allowing you to rigorously track your behavioral metrics and capital deployment.
                
                **The Executive Dashboard**
                At the top of the page, 8 automated metric cards summarize your historic cash flows. You can instantly track your *Total Deposited* versus *Total Withdrawn* to reveal your true *Net Cash Flow*, and compare your *Total Bought* versus *Total Sold* to see your actual *Net Invested* capital. The dashboard also tracks your *Total Fees & Taxes* and the total number of *Transactions Found*.
                
                **Custom Transaction Goals**
                Set a personalized target for the number of transactions you aim to execute using the Goal Progress Bar. **Double-click** the bar to set your desired transaction count.
                
                **Transaction History (The Ledger)**
                Below the progress bar is your interactive transaction history table. 
                - **Adding Transactions:** Click the **+ Add** button (or use the **⌘ + T** shortcut) to log a new transaction. You can record the date, type (Buy, Sell, Deposit, Withdrawal), ticker, quantity, amount in \(sym), and add optional notes.
                - **Custom Columns:** Click the **+ Column** button to add custom tracking fields, such as specific taxes (e.g., TOB) or broker fees.
                - **Filtering & Search:** The table is highly interactive. Use the *Time Filter* dropdown to view transactions from "This Month," "Year to Date," or a "Custom Range." You can also quickly filter by transaction type using the pill buttons (Buy, Sell, Deposit, etc.) or search for specific tickers or notes using the search bar.
                - **Editing:** **Double-click** any transaction row to modify or delete it.
                
                **Yearly Summary**
                A consolidated table breaks down your transaction history year by year. It provides a clean aggregation of your total buys, sells, deposits, and withdrawals, alongside your total invested capital and any custom fee columns you've created.
                
                **Visual Analytics & Charts**
                Scroll down to explore 10 analytical charts that visualize your trading behavior:
                - **Transactions per Year:** A stacked bar chart showing the volume of each transaction type executed annually.
                - **Summary by Type:** A dual-axis chart comparing the total monetary amount (\(sym)) versus the absolute count of each transaction type.
                - **Buys over Time:** A bar chart tracking your historical buy orders, complete with an algorithmic trendline to visualize your capital deployment velocity.
                - **Fees & Taxes Breakdown:** A donut chart illustrating exactly where your frictional costs (custom fee columns) are accumulating.
                - **Deployed Capital Allocation:** A donut chart illustrating how your total invested capital is distributed across your current holdings, grouping all sold assets into a single category.
                - **Days Held per Asset:** A bar chart tracking the holding period (in days) for each stock in your portfolio, sorted from longest to shortest duration.
                - **Trade Balance (Buys vs Sells):** A diverging bar chart comparing your annual accumulation (buys) against distribution (sells) phases to visualize your net trading activity.
                - **Cumulative Capital Injected:** An area chart tracking your "dry powder" by plotting total deposits minus withdrawals over time.
                - **Tax Drag Index (Fees / Volume):** A line chart revealing the percentage of your trading volume lost to frictional costs (broker fees, state taxes) year over year.
                - **Activity Heatmap:** A GitHub-style heatmap displaying your transaction frequency by month and year to identify seasonal trading behaviors.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )


        case .benchmark:
            return (
                "Benchmark",
                "chart.bar.xaxis",
                """
                **The Ultimate Active vs. Passive Test**
                The Benchmark page is where you evaluate your true "Alpha" (outperformance). It answers the most critical question in investing: Is your stock-picking strategy actually beating a simple, passive index fund?
                
                **The Executive Dashboard**
                At the top of the page, an 8-card dashboard is generated **automatically** to compare your portfolio against your benchmarks. It displays your *Current Year Return*, your *Average Return*, and identifies your *Best Index*. Crucially, it instantly calculates whether you are ahead or behind your best benchmark, and translates these percentages into a concrete *10k\(sym) Simulation* to show absolute wealth differences.
                
                **Custom Outperformance Goal (Alpha)**
                Set your personal outperformance target using the Goal Progress Bar. **Double-click** the bar to define the exact Alpha (%) by which you aim to beat your strongest index over time.
                
                **Adding Indices & Data Sourcing**
                To begin, click the **+ Add Index** button. You can name your benchmark (e.g., S&P 500, MSCI World) and optionally attach a *Performance Link* (e.g., a Yahoo Finance URL). 
                Once added, a convenient **Safari icon** will appear next to the index name in the table, allowing you to instantly open your browser and fetch the required historical data with a single click!
                
                **Performance Comparison Table**
                This matrix is where you log your benchmark returns. Simply **click on any empty cell** (—) under an index's column to input its return for a specific year. Your portfolio's return is calculated automatically based on your Growth page data.
                *(Note: To adjust the timeline of this table, open your **Preferences (⌘ + ,)** and set your 'Investment Start Year'. The table will automatically generate rows from that date up to the current year).*
                
                **Visual Analytics & Charts**
                Scroll down to explore 2 core comparative visualizations:
                • **Annual Return (%):** A side-by-side grouped bar chart directly comparing your portfolio's specific percentage return against every tracked index, year after year.
                • **\(sym)10,000 Simulated Growth:** A multi-line compounding chart visualizing the absolute wealth trajectory. It illustrates exactly how a theoretical \(sym)10,000 investment would have grown if deployed in your portfolio versus your chosen passive indices.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )


        case .calendar:
            return (
                "Calendar",
                "calendar",
                """
                **The Investor's Time Management Hub**
                The Calendar page is your forward-looking catalyst tracker. It ensures you never miss a crucial market event, dividend payout, or earnings report by organizing your portfolio's timeline over a rolling 12-month horizon.
                
                **Automated Market & System Events**
                Right out of the box, your calendar is already intelligently pre-populated with critical systemic dates:
                • **US Market Holidays:** Automatically tracks days when the stock market is closed (e.g., Memorial Day, Thanksgiving) so you can anticipate liquidity constraints.
                • **Macro Catalysts:** Flags major market events like *Quadruple Witching Days* (options and futures expiration) which typically inject high volatility into the markets.
                • **Purchase Anniversaries:** Automatically celebrates and logs the holding duration of your active positions.
                
                **Adding & Exporting Events**
                To schedule a manual catalyst, click the **+ Add Event** button at the top right (or use the shortcut **⌘ + E**). You can select a date, link it to a specific stock ticker from your portfolio or watchlist, choose the event type (Earnings, Dividend, Macro, etc.), and add personalized notes.
                • **iCal Export:** Click the **Export .ical** button to instantly generate a standard calendar file. You can import this directly into your personal Apple Calendar, Google Agenda, or Outlook to seamlessly integrate your financial timeline with your daily life.
                
                **Upcoming Events & Advanced Filtering**
                Stay focused on the short-term horizon using the **Next Upcoming Events** stack, which acts as an immediate alert center summarizing your 5 closest catalysts.
                • **Interactive Filters:** Use the robust filtering engine to declutter the calendar. You can search by keyword, filter the entire view to only show a specific stock ticker, or isolate specific event categories (e.g., clicking the 'Earnings' or 'Dividend' pills).
                
                **12-Month Rolling Horizon**
                Scroll down to view a fully expanded, continuous 12-month calendar starting from the current month. Each day cell visually indicates scheduled events with color-coded ticker tags, providing a clear bird's-eye view of your portfolio's upcoming timeline.
                """
            )

        case .wealth:
            return (
                "Wealth",
                "wallet.bifold.fill",
                """
                **The Master Balance Sheet & FIRE Planner**
                The Wealth page is the ultimate culmination of your financial journey. It steps back from daily stock fluctuations to provide a comprehensive, macro-level view of your entire net worth, integrating your brokerage account with external assets and liabilities.
                
                **The Executive Dashboard**
                At the top of the page, 8 automated metric cards summarize your global financial position. You can instantly track your *True Net Worth* (Assets minus Liabilities), your absolute *Net P/L* across all assets, and your *Overall Assets ROI*. Crucially, the dashboard calculates your *Debt-to-Asset Ratio* (color-coding your leverage risk) and tracks your *Brokerage Weight* to show exactly how much of your total wealth is exposed to the stock market.
                
                **Custom Net Worth Goal**
                Set your ultimate financial milestone using the Goal Progress Bar. **Double-click** the bar to define your target *Net Worth*, and watch the gradient fill up as your assets appreciate and your debts diminish.
                
                **Assets & Liabilities Management**
                Below the dashboard, you will find two dedicated accounting sections:
                • **Assets Allocation:** This table automatically imports your stock portfolio (locked) while allowing you to manually add external assets (e.g., Real Estate, Crypto, Cash Savings). Enter the Asset Name, Invested Amount, and Current Value to track their individual P/L.
                • **Liabilities & Debts:** Track your mortgages, loans, and other debts here. Enter the Liability Name, the Initial Amount Borrowed, and the Amount Already Refunded. The system will automatically calculate the remaining *Amount Owed* and your *% of Total Debt*.
                
                *To edit any manual asset or liability, simply **double-click** its row in the tables.*
                
                **Visual Analytics & Charts**
                Scroll down to explore 2 macro-level wealth charts:
                • **Assets Allocation:** A comprehensive donut chart visualizing your total wealth distribution across all asset classes (Brokerage, Real Estate, Crypto, Cash, etc.).
                • **Return on Investment (ROI % by Asset):** A clear bar chart comparing the percentage return of every individual asset class, helping you identify your strongest compounding engines.
                
                **Financial Independence (FIRE) Simulator**
                At the bottom of the page lies the FIRE Simulator. This powerful tool uses your *True Net Worth* to estimate your passive income potential. Use the slider to set your *Safe Withdrawal Rate (SWR)*—the percentage of your wealth you plan to withdraw annually to cover living expenses—and the system will instantly calculate your *Estimated Passive Income* in both yearly and monthly amounts.
                
                *Pro-tip: Click the magnifying glass icon on any chart to open a detailed full-screen view!*
                """
            )
                
        case .thesis:
            return (
                "Investment Thesis",
                "text.book.closed",
                """
                **The Institutional Analyst Desk**
                The Thesis page transforms BlueChip from a mere tracking tool into a professional research environment. This is where qualitative analysis meets conviction. It is designed to force rigorous thinking, document your strategic reasoning, and protect you from emotional decision-making during market volatility.
                
                **Global Event Stream**
                At the top of the page, the *Global Event Stream* acts as your personal news feed. It aggregates all the chronological notes and catalyst events you have logged across every company in your portfolio. You can filter this stream by Ticker, Event Tag (e.g., *Quarterly Earnings*, *Dividend Raise*), or Sentiment to quickly review your recent macro and micro analysis.
                
                **Core Convictions & Deep Dives**
                Below the stream, your entire portfolio is broken down into structured *Company Deep Dives*. Every company features a comprehensive analysis framework divided into 5 critical sections:
                - **Business Anatomy:** Details exactly how the company makes money, its target market, customer concentration, and leadership quality.
                - **Competitive Advantage:** Identifies the structural "Moats" protecting the business (e.g., Network Effects, Switching Costs, Intangibles).
                - **Bear Case Threats:** Documents the fundamental risks that could permanently impair the company's earning power.
                - **Exit Strategy:** Pre-defined, rational rules dictating exactly when you should sell the stock, protecting you from panic selling.
                - **Post-Mortem:** If you sell a stock, this section allows you to write a summary of the lessons learned to improve your future capital allocation.
                
                **Thesis Status & Sentiments**
                Every thesis allows you to set a *Conviction Status* (e.g., Strong Conviction, Under Review, Broken) represented by a color-coded dot next to the ticker. Additionally, when you add a new note to the Event Stream, you can attach an *Event Sentiment* (e.g., Mild Bearish, Strong Bullish) to track how your psychology evolves alongside the stock's price over time.
                
                *To edit a company's thesis, simply **double-click** its card. To add a quick note, click the **Add Thesis Log** button at the top right of the page.*
                """
            )

        default:
            return (
                "Welcome to BlueChip",
                "info.circle.fill",
                "Explore your investment dashboard and discover the tools available to help you analyze and manage your portfolio."
            )
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: tutorialContent.icon)
                .font(.system(size: 60))
                .foregroundColor(.blue)
                .padding(.top, 24)
            
            Text(tutorialContent.title)
                .font(.largeTitle)
                .fontWeight(.bold)
            
            // Ajout d'un ScrollView pour que les textes longs ne soient pas coupés
            ScrollView(.vertical, showsIndicators: true) {
                // L'astuce "inlineOnlyPreservingWhitespace" force SwiftUI à respecter les sauts de ligne !
                if let mdText = try? AttributedString(markdown: tutorialContent.text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                    Text(mdText)
                        .font(.system(size: 15)) // Taille de police confortable
                        .multilineTextAlignment(.leading)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 30)
                        .lineSpacing(6) // Espacement aéré
                } else {
                    Text(tutorialContent.text)
                        .font(.system(size: 15))
                        .multilineTextAlignment(.leading)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 30)
                        .lineSpacing(6)
                }
            }
            .frame(maxHeight: 400) // Laisse le texte prendre beaucoup plus de place
            
            Spacer()
            
            Button("Got it!") { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.bottom, 24)
        }
        .frame(minWidth: 700, idealWidth: 700, minHeight: 480, idealHeight: 600) // Fenêtre globale considérablement agrandie
    }
}
