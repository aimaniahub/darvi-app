-- Stage 2.7: Storage Buckets & Workspace-Scoped Policies + rls_auto_enable Hardening

-- 1. Clear Security Advisor lint on public.rls_auto_enable()
REVOKE ALL ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated;

-- 2. Harden existing product-images bucket
UPDATE storage.buckets
SET public = true,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp']
WHERE id = 'product-images';

DROP POLICY IF EXISTS "product_images_public_read" ON storage.objects;
DROP POLICY IF EXISTS "product_images_public_insert" ON storage.objects;
DROP POLICY IF EXISTS "product_images_public_update" ON storage.objects;
DROP POLICY IF EXISTS "product_images_public_delete" ON storage.objects;

CREATE POLICY product_images_read ON storage.objects
  FOR SELECT TO public
  USING (bucket_id = 'product-images');

CREATE POLICY product_images_insert_ws ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'product-images'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND (private.has_permission('products', 'create') OR private.has_permission('products', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY product_images_update_ws ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'product-images'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND (private.has_permission('products', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    bucket_id = 'product-images'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
  );

CREATE POLICY product_images_delete_admin ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'product-images'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND private.current_employee_role() = 'admin'
  );

-- 3. Create business-logos bucket (public read, admin write per workspace)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'business-logos',
  'business-logos',
  true,
  2097152,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/svg+xml']
)
ON CONFLICT (id) DO UPDATE
SET public = true,
    file_size_limit = 2097152,
    allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/svg+xml'];

DROP POLICY IF EXISTS "business_logos_read" ON storage.objects;
DROP POLICY IF EXISTS "business_logos_insert_admin" ON storage.objects;
DROP POLICY IF EXISTS "business_logos_update_admin" ON storage.objects;
DROP POLICY IF EXISTS "business_logos_delete_admin" ON storage.objects;

CREATE POLICY business_logos_read ON storage.objects
  FOR SELECT TO public
  USING (bucket_id = 'business-logos');

CREATE POLICY business_logos_insert_admin ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'business-logos'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND private.current_employee_role() = 'admin'
  );

CREATE POLICY business_logos_update_admin ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'business-logos'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND private.current_employee_role() = 'admin'
  )
  WITH CHECK (
    bucket_id = 'business-logos'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND private.current_employee_role() = 'admin'
  );

CREATE POLICY business_logos_delete_admin ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'business-logos'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND private.current_employee_role() = 'admin'
  );

-- 4. Create private crm-documents bucket (signed URLs, CRM-authorized staff per workspace)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'crm-documents',
  'crm-documents',
  false,
  10485760,
  ARRAY['application/pdf', 'image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = false,
    file_size_limit = 10485760,
    allowed_mime_types = ARRAY['application/pdf', 'image/jpeg', 'image/png', 'image/webp'];

DROP POLICY IF EXISTS "crm_documents_select_ws" ON storage.objects;
DROP POLICY IF EXISTS "crm_documents_insert_ws" ON storage.objects;
DROP POLICY IF EXISTS "crm_documents_delete_mgr" ON storage.objects;

CREATE POLICY crm_documents_select_ws ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'crm-documents'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND (private.has_permission('crm', 'view') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_documents_insert_ws ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'crm-documents'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND (private.has_permission('crm', 'create') OR private.current_employee_role() IN ('admin', 'manager', 'field_officer', 'agronomist'))
  );

CREATE POLICY crm_documents_delete_mgr ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'crm-documents'
    AND (storage.foldername(name))[1] = private.current_workspace_id()::text
    AND private.current_employee_role() IN ('admin', 'manager')
  );
