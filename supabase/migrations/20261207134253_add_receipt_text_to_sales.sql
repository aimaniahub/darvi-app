ALTER TABLE public.sales
  ADD COLUMN IF NOT EXISTS receipt_text TEXT,
  ADD COLUMN IF NOT EXISTS customer_name TEXT;
