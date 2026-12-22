CREATE TABLE IF NOT EXISTS public.payment_transactions (
  id BIGSERIAL PRIMARY KEY,
  txnid TEXT NOT NULL UNIQUE,
  invoice_no TEXT,
  amount NUMERIC(12,2) NOT NULL,
  payment_method TEXT NOT NULL DEFAULT 'upi',
  status TEXT NOT NULL DEFAULT 'pending',
  provider TEXT NOT NULL DEFAULT 'payu',
  provider_mode TEXT,
  qr_string TEXT,
  payment_url TEXT,
  mihpayid TEXT,
  bank_ref_num TEXT,
  customer_name TEXT,
  customer_phone TEXT,
  raw_response JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.payment_transactions ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'payment_transactions' AND policyname = 'Allow anon read write payment_transactions'
  ) THEN
    CREATE POLICY "Allow anon read write payment_transactions"
      ON public.payment_transactions
      FOR ALL
      TO anon, authenticated
      USING (true)
      WITH CHECK (true);
  END IF;
END $$;

ALTER PUBLICATION supabase_realtime ADD TABLE public.payment_transactions;
