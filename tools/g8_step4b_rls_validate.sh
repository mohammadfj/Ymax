#!/bin/bash
# G8 step 4b: RLS fail-closed + cross-tenant rejection as the APP ROLE (not superuser).
set -u
export PGPASSWORD=$(grep "^DB_PASS=" /opt/ccstaging/.env | cut -d= -f2)
PSQL="/usr/local/pgsql16/bin/psql -h 127.0.0.1 -p 5433 -U callcenter -d callcenter -At"

echo "== [9a] app role no GUC -> all 8 RLS tables = 0 (fail-closed) =="
$PSQL -c "SELECT 't0_total', (SELECT count(*) FROM public.calls)+(SELECT count(*) FROM public.visitors)+(SELECT count(*) FROM public.chat_messages)+(SELECT count(*) FROM public.surveys)+(SELECT count(*) FROM public.call_events)+(SELECT count(*) FROM public.op_events)+(SELECT count(*) FROM public.callbacks)+(SELECT count(*) FROM public.user_groups);"

echo "== [9b] app role GUC=1 -> tenant1 rows =="
$PSQL -c "SET app.tenant_id='1'; SELECT 't1_calls', count(*) FROM public.calls;"

echo "== [9c] app role GUC=2 -> tenant2 rows (new tenant, expect 0) =="
$PSQL -c "SET app.tenant_id='2'; SELECT 't2_calls', count(*) FROM public.calls;"

echo "== [3] cross-tenant INSERT rejected (GUC=2, attempt tenant_id=1 row) =="
$PSQL <<'SQL' 2>&1
SET app.tenant_id='2';
DO $$ DECLARE rows_ins int; BEGIN
  BEGIN
    INSERT INTO public.calls (tenant_id, unique_id, direction, status) VALUES (1, 'xtest', 'inbound', 'done');
    GET DIAGNOSTICS rows_ins = ROW_COUNT;
    IF rows_ins > 0 THEN
      RAISE NOTICE 'CROSS-TENANT INSERT ALLOWED (BAD, rows=%)', rows_ins;
    ELSE
      RAISE NOTICE 'cross-tenant INSERT filtered (0 rows, WITH CHECK policy applied)';
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'cross-tenant INSERT rejected with error: %', SQLERRM;
  END;
END $$;
SQL

echo "== [3b] cross-tenant UPDATE probe (GUC=2, UPDATE tenant_id=1 row) =="
$PSQL <<'SQL' 2>&1
SET app.tenant_id='2';
DO $$ DECLARE rows_up int; BEGIN
  UPDATE public.calls SET notes='xtest-upd' WHERE tenant_id=1;
  GET DIAGNOSTICS rows_up = ROW_COUNT;
  RAISE NOTICE 'cross-tenant UPDATE affected rows = % (expect 0 under RLS filter)', rows_up;
END $$;
SQL

echo "== [3c] verify RLS filter on UPDATE: app role sees tenant-1 rows? =="
$PSQL -c "SET app.tenant_id='2'; SELECT 't1_visible_under_guc2', count(*) FROM public.calls WHERE tenant_id=1;"
$PSQL -c "SET app.tenant_id='1'; SELECT 't1_visible_under_guc1', count(*) FROM public.calls WHERE tenant_id=1;"
