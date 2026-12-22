ALTER TABLE public.workspaces
  ADD COLUMN IF NOT EXISTS email text DEFAULT 'darvigroup@gmail.com',
  ADD COLUMN IF NOT EXISTS state text DEFAULT 'Karnataka',
  ADD COLUMN IF NOT EXISTS state_code text DEFAULT '29',
  ADD COLUMN IF NOT EXISTS receipt_slogan text DEFAULT 'Improving Agriculture, Improving lives.',
  ADD COLUMN IF NOT EXISTS receipt_terms text DEFAULT 'Goods once sold will not be taken back or exchanged.',
  ADD COLUMN IF NOT EXISTS invoice_prefix text DEFAULT 'DARVI-',
  ADD COLUMN IF NOT EXISTS logo_path text DEFAULT 'assets/darvi_logo.png',
  ADD COLUMN IF NOT EXISTS paper_width_mm integer DEFAULT 58,
  ADD COLUMN IF NOT EXISTS reprint_count integer DEFAULT 1;

UPDATE public.workspaces
SET
  email = COALESCE(email, 'darvigroup@gmail.com'),
  state = COALESCE(state, 'Karnataka'),
  state_code = COALESCE(state_code, '29'),
  receipt_slogan = COALESCE(receipt_slogan, 'Improving Agriculture, Improving lives.'),
  receipt_terms = COALESCE(receipt_terms, 'Goods once sold will not be taken back or exchanged.'),
  invoice_prefix = COALESCE(invoice_prefix, 'DARVI-'),
  logo_path = COALESCE(logo_path, 'assets/darvi_logo.png'),
  paper_width_mm = COALESCE(paper_width_mm, 58),
  reprint_count = COALESCE(reprint_count, 1)
WHERE id = 1;
