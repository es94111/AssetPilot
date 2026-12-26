import '../connect/connect_words.dart';

/// 可以逐項打開的查詢，順序就是畫面的順序。伺服器的清單是
/// `server/internal/mcpauth` 的 `ReadToolNames`，要一起改。
const List<ConnectOption> readTools = [
  ('list_ledgers', 'uiAppAiToolLedgers'),
  ('list_transactions', 'uiAppAiToolTransactions'),
  ('get_transactions_summary', 'uiAppAiToolSummary'),
  ('list_accounts', 'uiAppAiToolAccounts'),
  ('list_categories', 'uiAppAiToolCategories'),
  ('list_budgets', 'uiAppAiToolBudgets'),
  ('list_recurring', 'uiAppAiToolRecurring'),
  ('list_stock_holdings', 'uiAppAiToolHoldings'),
  ('list_stock_transactions', 'uiAppAiToolTrades'),
  ('list_stock_dividends', 'uiAppAiToolDividends'),
  ('list_stock_recurring', 'uiAppAiToolStockPlans'),
  ('get_stock_realized_pl', 'uiAppAiToolRealized'),
  ('get_credit_card_repayment_preview', 'uiAppAiToolRepayPreview'),
  ('list_credit_card_repayments', 'uiAppAiToolRepayments'),
  ('list_tags', 'uiAppAiToolTags'),
  ('list_goals', 'uiAppAiToolGoals'),
  ('list_repayment_plans', 'uiAppAiToolLoans'),
];
