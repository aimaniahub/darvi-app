-- 1. Enable REPLICA IDENTITY FULL for realtime DELETE/UPDATE payloads
ALTER TABLE public.products REPLICA IDENTITY FULL;
ALTER TABLE public.categories REPLICA IDENTITY FULL;
ALTER TABLE public.product_batches REPLICA IDENTITY FULL;
ALTER TABLE public.stock_movements REPLICA IDENTITY FULL;

-- 2. Ensure stock_movements has all columns used by the app
ALTER TABLE public.stock_movements
  ADD COLUMN IF NOT EXISTS unit_cost double precision,
  ADD COLUMN IF NOT EXISTS batch_number text,
  ADD COLUMN IF NOT EXISTS balance_after integer,
  ADD COLUMN IF NOT EXISTS supplier_id bigint;

-- 3. Create public storage bucket for product images
INSERT INTO storage.buckets (id, name, public)
VALUES ('product-images', 'product-images', true)
ON CONFLICT (id) DO UPDATE SET public = true;

-- 4. Storage RLS policies for product-images bucket
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'product_images_public_read'
  ) THEN
    CREATE POLICY product_images_public_read ON storage.objects
      FOR SELECT TO public
      USING (bucket_id = 'product-images');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'product_images_public_insert'
  ) THEN
    CREATE POLICY product_images_public_insert ON storage.objects
      FOR INSERT TO public
      WITH CHECK (bucket_id = 'product-images');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'product_images_public_update'
  ) THEN
    CREATE POLICY product_images_public_update ON storage.objects
      FOR UPDATE TO public
      USING (bucket_id = 'product-images')
      WITH CHECK (bucket_id = 'product-images');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'product_images_public_delete'
  ) THEN
    CREATE POLICY product_images_public_delete ON storage.objects
      FOR DELETE TO public
      USING (bucket_id = 'product-images');
  END IF;
END $$;
