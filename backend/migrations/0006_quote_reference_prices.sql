CREATE TABLE quote_reference_prices (
  source TEXT NOT NULL,
  sku TEXT NOT NULL,
  observed_on TEXT NOT NULL,
  amount_fen INTEGER NOT NULL CHECK (amount_fen >= 0),
  currency TEXT NOT NULL CHECK (currency = 'CNY'),
  unit TEXT NOT NULL,
  source_url TEXT NOT NULL,
  tax_basis TEXT NOT NULL CHECK (tax_basis IN ('unknown', 'inclusive', 'exclusive')),
  PRIMARY KEY (source, sku, observed_on)
);
