-- YMax migration 006: close the owner-exempt RLS gap on quality_samples.
--
-- Context (OBSERVED 2026-12-21):
--   quality_samples has RLS ENABLED but NOT FORCED, and its owner is the
--   app role `callcenter` (superuser=f, bypassrls=f). Without FORCE, the
--   owner is exempt from RLS => as callcenter with an empty/unset
--   app.tenant_id GUC the role sees ALL tenants' quality samples. The other
--   8 tenant tables are FORCE RLS and correctly return 0 rows in that
--   condition (fail-closed). See QUALITY-SAMPLES-RLS-REMEDIATION.md.
--
-- Execution gate: superuser `postgres`, 0 active calls, after PO approval.
--   DO NOT run as the app role.
--
-- Rollback (data-safe, DDL only):
--   ALTER TABLE quality_samples NO FORCE ROW LEVEL SECURITY;
--   -- optionally: DROP POLICY IF EXISTS tenant_isolation ON quality_samples;
--
-- Verify after apply (as callcenter, fresh connection, no GUC):
--   SET app.tenant_id=''; SELECT count(*) FROM quality_samples;  -- expect 0

ALTER TABLE quality_samples FORCE ROW LEVEL SECURITY;

-- The tenant_isolation policy already exists on this table (OBSERVED).
-- Guard: refuse to proceed silently if it is missing.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename  = 'quality_samples'
      AND policyname = 'tenant_isolation'
  ) THEN
    RAISE EXCEPTION 'tenant_isolation policy missing on quality_samples; aborting 006';
  END IF;
END
$$;

-- Record migration (convention matches rec005.sql)
INSERT INTO migrations (id, filename)
VALUES ((SELECT COALESCE(MAX(id),0)+1 FROM migrations), '006_quality_samples_force_rls.sql')
ON CONFLICT DO NOTHING;
